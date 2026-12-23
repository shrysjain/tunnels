import AppKit
import Foundation

@main
struct TunnelsMain {
    @MainActor
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if !args.isEmpty {
            Task.detached { await runCommand(args); exit(0) }
            dispatchMain()
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    // A small headless interface exercises exactly the service layer used by the menu.
    // It never launches or automates vendor UIs, and never reads VPN credentials.
    private static func runCommand(_ args: [String]) async {
        let backend = VPNBackend()
        do {
            if args == ["--status"] {
                // Read only.
            } else if args == ["--connect-both"] {
                for vpn in VPN.allCases {
                    try await backend.set(vpn, connected: true)
                    _ = try await backend.wait(vpn, connected: true)
                }
            } else if args.count == 3, args[0] == "--set", let vpn = VPN(rawValue: args[1]), ["on", "off"].contains(args[2]) {
                let connected = args[2] == "on"
                if !connected {
                    let other = await backend.read(vpn.other)
                    guard other.state == .connected else { throw ControlError("Connect \(vpn.other.name) before disconnecting \(vpn.name).") }
                }
                try await backend.set(vpn, connected: connected)
                _ = try await backend.wait(vpn, connected: connected)
            } else {
                throw ControlError("Usage: Tunnels --status | --connect-both | --set warp|csl on|off")
            }
            var status: [String: VPNReading] = [:]
            for vpn in VPN.allCases { status[vpn.rawValue] = await backend.read(vpn) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            print(String(decoding: try encoder.encode(status), as: UTF8.self))
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
