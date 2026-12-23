# Tunnels — design notes

## Direction

A quiet macOS utility for one person: see and change two VPN connections without managing two menu bar apps. The reference is WireGuard’s native menu, with network ranges, account identifiers, import actions, and branding removed from the everyday view.

```
   ✓ WARP                   ⌘1
     Connected
   ✓ CSL                    ⌘2
     Connected
   ───────────────────────────
     Connect Both           ⌘B
   ───────────────────────────
     Options                 ›
     Quit Tunnels           ⌘Q
```

The same menu handles compact and wide displays. AppKit sizes it to its content, with a 240-point minimum width; it is not a fixed-size panel. Connection transitions replace the subtitle and checkmark with a mixed state. No decorative animation or custom blur is added.

## Native tokens

The app uses `NSMenu`, `NSMenuItem`, standard subtitles, separators, and the menu’s standard system font. It does not override native font size, backgrounds, focus, selection, or text colors. These are resolved by macOS, including Dark Mode, Increase Contrast, and Reduce Transparency. A hard-coded light/dark hex palette would override the user’s platform settings; there is deliberately no app-owned palette. Contrast cannot be assigned a single accurate ratio to a system-translucent menu against arbitrary wallpaper.

The one app-owned visual is a 17 × 18-point monochrome template SF Symbol. An outline shield means neither connection is on; a half-filled shield means one; a filled shield means both. Text, checkmarks, and an accessibility value communicate the same information, so no state relies only on shape or color.

## Guidelines applied

- `the-menu-bar.md › Desktop (macOS) › Menu bar extras`: “Display a menu — not a popover — when people click your menu bar extra.” This app uses a real menu.
- `menus.md › Toggled items`: “Consider using a checkmark to show that an attribute is currently in effect.” The top two rows are independent checked items.
- `menus.md › Organization`: “Prefer listing important or frequently used menu items first.” VPN controls come first, secondary options last.
- `accessibility.md › Vision`: “Convey information with more than color alone.” Status is expressed in words and native checked/mixed states.
- `color.md › Best practices` and `accessibility.md › Vision`: system-defined colors adapt to platform appearance and accessibility settings.
- `typography.md › Using system fonts`: the standard native menu font and subtitle hierarchy are retained.
- `layout.md › Visual hierarchy`: related commands are grouped and aligned; infrequent settings are disclosed in one submenu.
- `sf-symbols.md › Rendering modes`: one monochrome symbol, with no accent palette competing with system status items.
- `feedback.md › Best practices`: “Consider integrating status feedback into your interface.” The connection’s subtitle shows progress and failure in place.
- `settings.md › Best practices`: “Minimize the number of settings you offer.” Only launch behavior, the last-VPN guard, and closing the original menu apps are exposed.
- `designing-for-macos.md`: native menu controls retain macOS keyboard and pointer behavior.

## Craft review

The point of view is restraint: two familiar names and their actual connection states. The filled/half-filled shield is useful at a glance rather than decorative. There is no dashboard, welcome screen, marketing copy, traffic chart, footer badge, custom switch, or redundant app title inside the menu. The secondary Options submenu is the one level of progressive disclosure.

The keyboard path is native menu navigation, with Command–1 and Command–2 for the VPN rows when the menu is active, Command–B for both, and Command–Q for quitting. The menu bar button has an accessibility label and an accessibility value describing both connection states. Animated feedback is unnecessary; transitions use text. Native AppKit handles reduced transparency and selection contrast.

The Finder/Spotlight app icon uses original code-drawn artwork: a white shield with two tunnel openings on blue. `Tools/MakeIcon.swift` is the editable source; `Assets/AppIcon.png` and `Assets/AppIcon.icns` are reproducible assets. It adds no detail to the monochrome menu bar icon. `app-icons.md › Design` recommends a simple core idea with a minimal number of shapes; this icon uses three foreground shapes and no text.

WARP control-channel failures show **Needs Repair**, with a **Repair WARP…** command only when a service restart can address the diagnosed issue. The ellipsis signals that administrator input is required. Restarting is never automatic, and cancelling the system prompt leaves the connection alone.

Status describes the VPN services, not a promise that every remote host is reachable. Commands wait for confirmed connection state; they do not optimistically tick a checkbox merely because a command was accepted.
