import Foundation
import SystemConfiguration

enum VPN: String, CaseIterable, Codable, Sendable {
    case warp, csl
    var name: String { self == .warp ? "WARP" : "CSL" }
    var other: VPN { self == .warp ? .csl : .warp }
}

enum ConnectionState: String, Codable, Sendable {
    case connected, disconnected, connecting, disconnecting, reasserting, unavailable
    var isConnected: Bool { self == .connected || self == .reasserting }
    var isChanging: Bool { [.connecting, .disconnecting, .reasserting].contains(self) }
    var label: String {
        switch self {
        case .connected: "Connected"
        case .disconnected: "Off"
        case .connecting: "Connecting…"
        case .disconnecting: "Disconnecting…"
        case .reasserting: "Reconnecting…"
        case .unavailable: "Unavailable"
        }
    }
}

enum ControlIssue: String, Codable, Sendable {
    case missingControlSocket, serviceUnavailable, invalidResponse, clientMissing
}

struct VPNReading: Codable, Equatable, Sendable {
    var state: ConnectionState
    var detail: String? = nil
    var issue: ControlIssue? = nil
    static let unavailable = VPNReading(state: .unavailable)
    var label: String { issue == .missingControlSocket ? "Needs Repair" : state.label }
    var canRepairWARP: Bool { issue == .missingControlSocket || issue == .serviceUnavailable }
}

struct ControlError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

enum StatusParser {
    static func warpResult(_ result: CommandResult) -> VPNReading {
        struct Failure: Decodable { let code: String; let error: String? }
        if let failure = try? JSONDecoder().decode(Failure.self, from: result.output) {
            if failure.code == "FailedToConnectToDaemon" {
                if failure.error?.contains("No such file or directory") == true {
                    return VPNReading(state: .unavailable,
                        detail: "WARP’s local control socket is missing. Choose Repair WARP to restore its controls.",
                        issue: .missingControlSocket)
                }
                return VPNReading(state: .unavailable,
                    detail: "WARP’s service isn’t responding. Choose Repair WARP to restart it.", issue: .serviceUnavailable)
            }
        }
        guard result.status == 0 else {
            return VPNReading(state: .unavailable, detail: "WARP couldn’t report its status. Open WARP to check its service.", issue: .serviceUnavailable)
        }
        do { return try warp(result.output) }
        catch {
            return VPNReading(state: .unavailable, detail: "WARP returned an unreadable status. Open WARP to check its service.", issue: .invalidResponse)
        }
    }

    static func warp(_ data: Data) throws -> VPNReading {
        // `reason` can be a string or a tagged object, depending on the state.
        // Connection state comes only from `status`, so ignore that varying field.
        struct Payload: Decodable { let status: String }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let normalized = payload.status.lowercased().replacingOccurrences(of: " ", with: "")
        let state: ConnectionState
        switch normalized {
        case "connected": state = .connected
        case "disconnected": state = .disconnected
        case "connecting", "initializing", "registering", "waitingforconnection": state = .connecting
        case "disconnecting": state = .disconnecting
        case "reasserting", "reconnecting": state = .reasserting
        default: state = .unavailable
        }
        return VPNReading(state: state, detail: state == .unavailable ? "Open WARP to check its connection." : nil)
    }

    static func mayDisconnect(_ vpn: VPN, readings: [VPN: VPNReading], keepOneOn: Bool) -> Bool {
        !keepOneOn || readings[vpn.other]?.state == .connected
    }
}

struct CommandResult: Sendable {
    let output: Data
    let status: Int32
}

enum CommandRunner {
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 8) async throws -> CommandResult {
        try await Task.detached(priority: .utility) {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = pipe
            var environment = ProcessInfo.processInfo.environment
            environment["LC_ALL"] = "C"
            process.environment = environment
            try process.run()
            let terminate = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            let kill = DispatchWorkItem {
                if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: terminate)
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout + 1, execute: kill)
            // Read while the child runs, so a full pipe cannot stall it.
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            terminate.cancel()
            kill.cancel()
            return CommandResult(output: output, status: process.terminationStatus)
        }.value
    }
}

protocol VPNControlling: Sendable {
    func read(_ vpn: VPN) async -> VPNReading
    func set(_ vpn: VPN, connected: Bool) async throws
}

extension VPNControlling {
    func wait(_ vpn: VPN, connected: Bool, timeout: TimeInterval = 25) async throws -> VPNReading {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            try Task.checkCancellation()
            let reading = await read(vpn)
            if connected ? reading.state == .connected : reading.state == .disconnected { return reading }
            if reading.state == .unavailable {
                throw ControlError(reading.detail ?? "\(vpn.name) is unavailable. Open its app and try again.")
            }
            try await Task.sleep(for: .milliseconds(500))
        } while Date() < deadline
        throw ControlError("\(vpn.name) didn’t finish \(connected ? "connecting" : "disconnecting"). Open its app to check the connection.")
    }
}

actor VPNBackend: VPNControlling {
    static let warpPath = "/Applications/Cloudflare WARP.app/Contents/Resources/warp-cli"
    static let cslProfileName = "2027sjain"
    static let originalServiceID = "E89352AC-F68C-473A-B54B-B7908F22EAFF"
    static let repairScript = #"do shell script "/bin/launchctl kickstart -k system/com.cloudflare.1dot1dot1dot1.macos.warp.daemon" with administrator privileges with prompt "Tunnels needs to restart WARP’s background service to restore its controls. WARP may briefly reconnect.""#

    func repairWARP() async throws {
        let result = try await CommandRunner.run("/usr/bin/osascript", ["-e", Self.repairScript], timeout: 180)
        guard result.status == 0 else {
            let output = String(decoding: result.output, as: UTF8.self)
            if output.contains("(-128)") { throw CancellationError() }
            throw ControlError("WARP’s service couldn’t restart. Open WARP to check it.")
        }
        let deadline = Date().addingTimeInterval(15)
        repeat {
            let reading = await read(.warp)
            if reading.state != .unavailable { return }
            try await Task.sleep(for: .milliseconds(500))
        } while Date() < deadline
        throw ControlError("WARP’s controls are still unavailable after restarting. Open WARP to check it.")
    }

    private func cslConnection() throws -> SCNetworkConnection {
        guard let prefs = SCPreferencesCreate(nil, "Tunnels" as CFString, nil),
              let services = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] else {
            throw ControlError("Couldn’t read VPN connections. Open WireGuard and try again.")
        }
        // Follow the installed service by ID even if the profile is renamed.
        let service = services.first { (SCNetworkServiceGetServiceID($0) as String?) == Self.originalServiceID }
            ?? services.first { (SCNetworkServiceGetName($0) as String?) == Self.cslProfileName }
        guard let service, let id = SCNetworkServiceGetServiceID(service),
              let connection = SCNetworkConnectionCreateWithServiceID(nil, id, nil, nil) else {
            throw ControlError("CSL’s saved tunnel wasn’t found. Open WireGuard to restore 2027sjain.")
        }
        return connection
    }

    func read(_ vpn: VPN) async -> VPNReading {
        do {
            if vpn == .warp {
                guard FileManager.default.isExecutableFile(atPath: Self.warpPath) else {
                    return VPNReading(state: .unavailable, detail: "Install Cloudflare WARP in Applications to control it here.", issue: .clientMissing)
                }
                let result = try await CommandRunner.run(Self.warpPath, ["--no-ansi", "--json", "status"])
                return StatusParser.warpResult(result)
            }
            let connection = try cslConnection()
            let state: ConnectionState
            switch SCNetworkConnectionGetStatus(connection) {
            case .connected: state = .connected
            case .disconnected: state = .disconnected
            case .connecting: state = .connecting
            case .disconnecting: state = .disconnecting
            case .invalid: state = .unavailable
            @unknown default: state = .unavailable
            }
            return VPNReading(state: state, detail: state == .unavailable ? "Open WireGuard to check CSL’s tunnel." : nil)
        } catch {
            return VPNReading(state: .unavailable, detail: error.localizedDescription)
        }
    }

    func set(_ vpn: VPN, connected: Bool) async throws {
        if vpn == .warp {
            let result = try await CommandRunner.run(Self.warpPath, [connected ? "connect" : "disconnect"])
            guard result.status == 0 else {
                throw ControlError("WARP couldn’t \(connected ? "connect" : "disconnect"). Open WARP and try again.")
            }
        } else {
            let connection = try cslConnection()
            let accepted = connected ? SCNetworkConnectionStart(connection, nil, true) : SCNetworkConnectionStop(connection, true)
            guard accepted else {
                throw ControlError("CSL couldn’t \(connected ? "connect" : "disconnect"). Open WireGuard and try again.")
            }
        }
    }
}
