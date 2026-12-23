import AppKit
import ServiceManagement
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let backend = VPNBackend()
    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let options = NSMenu()
    private var vpnItems: [VPN: NSMenuItem] = [:]
    private let bothItem = NSMenuItem(title: "Connect Both", action: #selector(connectBoth), keyEquivalent: "b")
    private let repairItem = NSMenuItem(title: "Repair WARP…", action: #selector(repairWARP), keyEquivalent: "")
    private let errorItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var readings: [VPN: VPNReading] = [:]
    private var pending: [VPN: Bool] = [:]
    private var errors: [VPN: String] = [:]
    private var timer: Timer?
    private var refreshing = false
    private var connectingBoth = false
    private var actionInFlight = false
    private var repairingWARP = false
    private var message: String?
    private var shutdown = false
    private var menuHasOpened = false
    private let logger = Logger(subsystem: "dev.shrysjain.Tunnels", category: "Lifecycle")
    private var allowedVendorApps = Set<String>()
    private var launchObserver: NSObjectProtocol?
    private var powerObserver: NSObjectProtocol?
    private let vendorIDs = ["com.cloudflare.1dot1dot1dot1.macos", "com.wireguard.macos"]
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let safetyItem = NSMenuItem(title: "Keep One VPN On", action: #selector(toggleSafety), keyEquivalent: "")
    private let hideItem = NSMenuItem(title: "Hide Other Menu Icons", action: #selector(toggleHide), keyEquivalent: "")

    private var keepOneOn: Bool { defaults.bool(forKey: "keepOneOn") }
    private var hideOthers: Bool { defaults.bool(forKey: "hideOtherApps") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        logger.notice("Initializing menu bar control")
        // Opening a second copy should reveal the original, not create another icon.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) {
            NSApp.terminate(nil)
            return
        }
        defaults.register(defaults: ["keepOneOn": true, "hideOtherApps": true])
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "TunnelsStatusItem"
        statusItem.isVisible = true
        statusItem.button?.setAccessibilityLabel("Tunnels")
        menu.autoenablesItems = false
        menu.delegate = self
        menu.minimumWidth = 240
        for vpn in VPN.allCases {
            let item = NSMenuItem(title: vpn.name, action: #selector(toggleVPN(_:)), keyEquivalent: vpn == .warp ? "1" : "2")
            item.target = self
            item.representedObject = vpn.rawValue
            vpnItems[vpn] = item
            menu.addItem(item)
        }
        repairItem.target = self
        repairItem.isHidden = true
        repairItem.toolTip = "Restart WARP’s background service. macOS will ask for administrator permission."
        menu.addItem(repairItem)
        menu.addItem(.separator())
        bothItem.target = self
        menu.addItem(bothItem)
        errorItem.isHidden = true
        errorItem.isEnabled = false
        menu.addItem(errorItem)
        menu.addItem(.separator())
        let optionsItem = NSMenuItem(title: "Options", action: nil, keyEquivalent: "")
        optionsItem.submenu = options
        options.autoenablesItems = false
        for item in [loginItem, safetyItem, hideItem] { item.target = self; options.addItem(item) }
        hideItem.toolTip = "Closes the WARP and WireGuard interfaces. Their VPN services keep running."
        safetyItem.toolTip = "Connect the other VPN before disconnecting your last active one."
        options.addItem(.separator())
        let openWarp = NSMenuItem(title: "Open WARP", action: #selector(openWARP), keyEquivalent: "")
        openWarp.target = self
        options.addItem(openWarp)
        let openCSL = NSMenuItem(title: "Open WireGuard", action: #selector(openWireGuard), keyEquivalent: "")
        openCSL.target = self
        options.addItem(openCSL)
        menu.addItem(optionsItem)
        let quit = NSMenuItem(title: "Quit Tunnels", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        updateMenu()
        timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        RunLoop.main.add(timer!, forMode: .common)
        let center = NSWorkspace.shared.notificationCenter
        launchObserver = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            Task { @MainActor in self?.hideVendorApp(app) }
        }
        powerObserver = center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.shutdown = true }
        }
        Task {
            await refresh()
            if !defaults.bool(forKey: "hasOpenedMenu") {
                showMenu()
            }
            logMenuPlacement()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMenu()
        return true
    }

    private func showMenu() {
        NSApp.activate()
        statusItem.button?.performClick(nil)
    }

    private func logMenuPlacement() {
        let frame = statusItem.button?.window?.frame ?? .zero
        let validImage = statusItem.button?.image?.isValid == true
        logger.notice("Menu item visible=\(self.statusItem.isVisible) imageValid=\(validImage) frame=\(NSStringFromRect(frame), privacy: .public)")
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuHasOpened = true
        defaults.set(true, forKey: "hasOpenedMenu")
        hideVendorApps()
        updateMenu()
        Task { await refresh() }
    }

    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        async let warp = backend.read(.warp)
        async let csl = backend.read(.csl)
        readings = [.warp: await warp, .csl: await csl]
        refreshing = false
        updateMenu()
    }

    private func updateMenu() {
        for vpn in VPN.allCases {
            guard let item = vpnItems[vpn] else { continue }
            let reading = readings[vpn] ?? .unavailable
            let working = pending[vpn] != nil || reading.state.isChanging
            item.state = working ? .mixed : (reading.state.isConnected ? .on : .off)
            item.subtitle = vpn == .warp && repairingWARP ? "Repairing…" : pending[vpn].map { $0 ? "Connecting…" : "Disconnecting…" } ?? errors[vpn] ?? (readings[vpn] == nil ? "Checking…" : reading.label)
            let protected = reading.state.isConnected && !StatusParser.mayDisconnect(vpn, readings: readings, keepOneOn: keepOneOn)
            item.isEnabled = !working && reading.state != .unavailable && !protected && !connectingBoth && !actionInFlight
            item.toolTip = protected ? "Connect \(vpn.other.name) first, or turn off Keep One VPN On in Options." : (errors[vpn] ?? reading.detail ?? "\(reading.state.isConnected ? "Disconnect" : "Connect") \(vpn.name)")
        }
        repairItem.isHidden = !repairingWARP && readings[.warp]?.canRepairWARP != true
        repairItem.isEnabled = !repairingWARP && !actionInFlight && !connectingBoth
        repairItem.title = repairingWARP ? "Repairing WARP…" : "Repair WARP…"
        bothItem.isEnabled = !connectingBoth && !actionInFlight && !repairingWARP && pending.isEmpty && !VPN.allCases.allSatisfy { readings[$0]?.state == .connected }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        safetyItem.state = keepOneOn ? .on : .off
        hideItem.state = hideOthers ? .on : .off
        errorItem.isHidden = message == nil
        errorItem.title = message ?? ""
        let summary = VPN.allCases.map { "\($0.name) \(readings[$0]?.label.lowercased() ?? "checking")" }.joined(separator: "; ")
        statusItem?.button?.toolTip = summary
        statusItem?.button?.setAccessibilityValue(summary)
        let count = VPN.allCases.filter { readings[$0]?.state.isConnected == true }.count
        let hasError = readings.values.contains { $0.state == .unavailable } && readings.count == 2
        let symbol = hasError ? "exclamationmark.shield" : (count == 2 ? "shield.fill" : (count == 1 ? "shield.lefthalf.filled" : "shield"))
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Tunnels")
        image?.isTemplate = true
        image?.size = NSSize(width: 17, height: 18)
        statusItem?.button?.title = ""
        statusItem?.button?.image = image
        statusItem?.button?.imagePosition = .imageOnly
    }

    @objc private func toggleVPN(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let vpn = VPN(rawValue: raw), pending[vpn] == nil else { return }
        let desired = readings[vpn]?.state.isConnected != true
        Task { await change(vpn, connected: desired) }
    }

    private func change(_ vpn: VPN, connected: Bool) async {
        guard !actionInFlight else { return }
        actionInFlight = true
        updateMenu()
        defer { actionInFlight = false; updateMenu() }
        // Recheck current state at action time; never trust a stale menu checkmark.
        async let currentWarp = backend.read(.warp)
        async let currentCSL = backend.read(.csl)
        readings = [.warp: await currentWarp, .csl: await currentCSL]
        if !connected && !StatusParser.mayDisconnect(vpn, readings: readings, keepOneOn: keepOneOn) {
            message = "Connect \(vpn.other.name) First"
            updateMenu()
            return
        }
        if readings[vpn]?.state == (connected ? .connected : .disconnected) { return }
        pending[vpn] = connected
        errors[vpn] = nil
        message = nil
        updateMenu()
        do {
            try await backend.set(vpn, connected: connected)
            readings[vpn] = try await backend.wait(vpn, connected: connected)
        } catch {
            errors[vpn] = "Couldn’t \(connected ? "Connect" : "Disconnect")"
            message = "Open \(vpn == .warp ? "WARP" : "WireGuard") to Check the Connection"
        }
        pending[vpn] = nil
        await refresh()
    }

    @objc private func connectBoth() {
        guard !connectingBoth else { return }
        connectingBoth = true
        updateMenu()
        Task {
            await change(.warp, connected: true)
            await change(.csl, connected: true)
            connectingBoth = false
            updateMenu()
        }
    }

    @objc private func repairWARP() {
        guard !repairingWARP && !actionInFlight else { return }
        repairingWARP = true
        message = nil
        updateMenu()
        Task {
            do {
                try await backend.repairWARP()
                errors[.warp] = nil
            } catch is CancellationError {
                // Cancelling the administrator prompt leaves the connection alone.
            } catch {
                message = "Open WARP to Check Its Service"
            }
            repairingWARP = false
            await refresh()
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
            message = nil
        } catch {
            message = "Check Login Items in System Settings"
            SMAppService.openSystemSettingsLoginItems()
        }
        updateMenu()
    }

    @objc private func toggleSafety() {
        defaults.set(!keepOneOn, forKey: "keepOneOn")
        message = nil
        updateMenu()
    }

    @objc private func toggleHide() {
        defaults.set(!hideOthers, forKey: "hideOtherApps")
        if hideOthers { allowedVendorApps.removeAll(); hideVendorApps() }
        else { restoreVendorApps() }
        updateMenu()
    }

    private func hideVendorApps() {
        guard hideOthers else { return }
        for id in vendorIDs {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) { hideVendorApp(app) }
        }
    }

    private func hideVendorApp(_ app: NSRunningApplication) {
        guard hideOthers, let id = app.bundleIdentifier, vendorIDs.contains(id), !allowedVendorApps.contains(id),
              menuHasOpened, readings.count == 2, readings.values.allSatisfy({ $0.state != .unavailable }) else { return }
        // Quit only the front-end app; never touch the WARP daemon or WG extension.
        app.terminate()
    }

    private func openVendor(_ id: String) {
        allowedVendorApps.insert(id)
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func openWARP() { openVendor(vendorIDs[0]) }
    @objc private func openWireGuard() { openVendor(vendorIDs[1]) }

    private func restoreVendorApps() { for id in vendorIDs { openVendor(id) } }
    @objc private func quitApp() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        if let launchObserver { NSWorkspace.shared.notificationCenter.removeObserver(launchObserver) }
        if let powerObserver { NSWorkspace.shared.notificationCenter.removeObserver(powerObserver) }
        // Quitting the controls leaves connections untouched and returns the old icons.
        if hideOthers && !shutdown { restoreVendorApps() }
    }
}
