import Foundation

// Compiled with the production VPN.swift by test.sh. Uses only Command Line Tools.
@main
struct StateTests {
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw ControlError(message) }
    }

    static func main() async throws {
        let off = try StatusParser.warp(Data(#"{"status":"Disconnected","reason":{"Manual":null}}"#.utf8))
        try expect(off.state == .disconnected, "Structured disconnect reason must be accepted")
        let misleading = try StatusParser.warp(Data(#"{"status":"Disconnected","reason":"ConnectedToTrustedNetwork"}"#.utf8))
        try expect(misleading.state == .disconnected, "Reason must not determine state")
        let unknown = try StatusParser.warp(Data(#"{"status":"FutureState"}"#.utf8))
        try expect(unknown.state == .unavailable, "Unknown states must fail closed")
        do {
            _ = try StatusParser.warp(Data("not json".utf8))
            throw ControlError("Invalid JSON was accepted")
        } catch is DecodingError {}
        let connecting = try StatusParser.warp(Data(#"{"status":"Connecting","reason":"NetworkHealthy"}"#.utf8))
        try expect(!connecting.state.isConnected && connecting.state.isChanging, "Connecting is not connected")
        print("PASS  WARP status parsing, unknown and malformed responses")

        let missingSocket = StatusParser.warpResult(.init(output: Data(#"{"code":"FailedToConnectToDaemon","error":"No such file or directory (os error 2)"}"#.utf8), status: 1))
        try expect(missingSocket.issue == .missingControlSocket && missingSocket.label == "Needs Repair" && missingSocket.canRepairWARP, "Missing socket must offer repair rather than pretend the VPN is off")
        let refused = StatusParser.warpResult(.init(output: Data(#"{"code":"FailedToConnectToDaemon","error":"Connection refused"}"#.utf8), status: 1))
        try expect(refused.canRepairWARP && refused.issue == .serviceUnavailable, "An unreachable daemon should offer a restart")
        let malformed = StatusParser.warpResult(.init(output: Data("nonsense".utf8), status: 0))
        try expect(malformed.issue == .invalidResponse && !malformed.canRepairWARP, "Unreadable status must not be misdiagnosed as a missing socket")
        print("PASS  Missing-socket diagnosis and repair eligibility")

        for state in [ConnectionState.disconnected, .connecting, .disconnecting, .reasserting, .unavailable] {
            let readings: [VPN: VPNReading] = [.warp: .init(state: .connected), .csl: .init(state: state)]
            try expect(!StatusParser.mayDisconnect(.warp, readings: readings, keepOneOn: true), "Safety allowed disconnect with other state \(state)")
        }
        try expect(!StatusParser.mayDisconnect(.warp, readings: [:], keepOneOn: true), "Missing state cannot authorize disconnect")
        try expect(StatusParser.mayDisconnect(.warp, readings: [.csl: .init(state: .connected)], keepOneOn: true), "Connected backup should authorize disconnect")
        try expect(StatusParser.mayDisconnect(.warp, readings: [:], keepOneOn: false), "Safety can be explicitly disabled")
        print("PASS  Last-VPN protection, including changing and unavailable states")

        let changing = FakeVPN(states: [.connecting, .connected])
        let reached = try await changing.wait(.warp, connected: true, timeout: 2)
        let count = await changing.readCount
        try expect(reached.state == .connected && count == 2, "Command acceptance is not connection success")
        let missing = FakeVPN(states: [.unavailable])
        do {
            _ = try await missing.wait(.csl, connected: false, timeout: 1)
            throw ControlError("Unavailable was treated as disconnected")
        } catch let error as ControlError {
            try expect(error.message.contains("unavailable"), "Wrong unavailable error")
        }
        let stalled = FakeVPN(states: [.connecting])
        do {
            _ = try await stalled.wait(.csl, connected: true, timeout: 0.1)
            throw ControlError("A stalled transition was accepted")
        } catch let error as ControlError {
            try expect(error.message.contains("didn’t finish"), "Wrong timeout error")
        }
        print("PASS  Connection confirmation, unavailable service and transition timeout")

        let result = try await CommandRunner.run("/bin/sleep", ["10"], timeout: 0.1)
        try expect(result.status != 0, "Stalled child command was not terminated")
        print("PASS  Child-process deadline")
    }
}

private actor FakeVPN: VPNControlling {
    var states: [ConnectionState]
    var readCount = 0
    init(states: [ConnectionState]) { self.states = states }
    func read(_ vpn: VPN) async -> VPNReading {
        readCount += 1
        return VPNReading(state: states.count > 1 ? states.removeFirst() : states[0])
    }
    func set(_ vpn: VPN, connected: Bool) async throws {}
}
