# Tunnels

A native menu bar controller for this Mac’s Cloudflare WARP and saved CSL WireGuard tunnel.

<img src="Assets/AppIcon.png" width="96" height="96" alt="Tunnels app icon">

The installed app lives at `/Applications/Tunnels.app`. This source folder is self-contained and can be moved or cloned anywhere.

## Use

- Click **WARP** or **CSL** to change that connection. A checkmark means connected; the subtitle shows its current state.
- **Connect Both** connects WARP first, then CSL.
- **Keep One VPN On** is enabled by default. Connect the other VPN before switching the last active connection off. Turn this option off at home if you want both off.
- **Hide Other Menu Icons** is enabled by default. Tunnels closes only the original graphical apps, leaving the WARP service and WireGuard network extension running. **Open WARP** and **Open WireGuard** let you return to their full interfaces.
- **Quit Tunnels** leaves the connections as they are and reopens the original apps when their menu icons were hidden.
- **Launch at Login** is optional. Enable it from Options after installing the app in Applications.
- If WARP says **Needs Repair**, choose **Repair WARP…**. macOS asks for administrator permission to restart WARP’s existing service. Cancelling leaves it alone; the repair does not change your VPN profile or request that either VPN connect.

The app reads and controls the existing services. It does not read VPN keys, import or rewrite profiles, alter DNS, install a privileged service, use Accessibility automation, or send telemetry. The optional repair action invokes only a fixed restart command for WARP’s existing daemon through the system administrator prompt; it does not store administrator credentials. The CSL DNS helper configured earlier remains responsible for CSL names and IPv4 answers. Its installer, checks and rollback instructions are preserved in [Setup](Setup/README.md).

## Build

Requires macOS 15 or later and Apple’s Swift Command Line Tools. No package dependencies or Xcode project are needed.

```sh
bash build.sh
bash test.sh
```

`build.sh` creates `dist/Tunnels.app` and signs it locally with an ad-hoc signature. All build products, compiler caches and test executables stay in `.build/`; `.gitignore` excludes these and `dist/`. Both folders can be deleted after installing the app. `test.sh` compiles the production service code with a standalone test harness, so full Xcode/XCTest is not required.

The original app icon is drawn by [Tools/MakeIcon.swift](Tools/MakeIcon.swift). Its PNG preview and compiled ICNS resource are checked in under `Assets`. The build regenerates them if the drawing source changes.

## Service control

- WARP: the official `warp-cli` shipped inside `/Applications/Cloudflare WARP.app`.
- CSL: public SystemConfiguration APIs controlling the existing service ID, with the saved profile name `2027sjain` as a fallback.
- No shell command is assembled from user input. Child processes have a deadline and use fixed executable paths.
- Connection state is refreshed while the menu is open as well as when it is closed. A command is considered complete only after the service confirms its target state.
- VPN changes are serialized so two rapid clicks cannot defeat the last-VPN guard.

The executable also has a small diagnostic interface using the same service layer as the menu:

```sh
dist/Tunnels.app/Contents/MacOS/Tunnels --status
dist/Tunnels.app/Contents/MacOS/Tunnels --connect-both
dist/Tunnels.app/Contents/MacOS/Tunnels --set csl off
```

The diagnostic interface always protects the last connected VPN. It is intended for local verification, not as a replacement for the menu.

WARP can keep running after its Unix control socket `/tmp/warp_service` disappears. Tunnels then cannot determine or change its state, even though the daemon process exists. This is a control-channel failure, not proof that traffic is connected or disconnected. Tunnels now identifies that specific failure and offers **Repair WARP…**. Repair restarts only `com.cloudflare.1dot1dot1dot1.macos.warp.daemon` with macOS administrator authorization, then checks that the official CLI responds again. Nothing is restarted automatically.

## Pelmet

Pelmet is configured to keep this app visible. For the icon to remain recognized, run the installed copy from `/Applications`. Development copies elsewhere may be hidden by Pelmet’s rules. Keep only one installed copy to avoid duplicate launcher results.
