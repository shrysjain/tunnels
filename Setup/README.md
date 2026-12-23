# WARP and TJ CSL on this Mac

This setup keeps ordinary Internet traffic in WARP and sends TJ CSL IPv4 traffic through the existing `2027sjain` WireGuard tunnel.

## Verified result

Installation and configuration are complete. Both VPNs were left connected. Checks passed for public traffic through WARP, separate tunnel routes, short and full CSL hostnames returning only IPv4 addresses, and TCP/SSH greetings from `zoidberg` and `borg31` without authenticating. WARP-only mode, WireGuard-only CSL access, WireGuard reconnect, and WARP reconnect were also tested successfully at home. School Wi-Fi and a full reboot have not yet been tested.

## Configuration

- WARP excludes `198.38.16.0/20`, which includes the CSL endpoint `198.38.16.152:1194`.
- WireGuard retains its original IPv4 address, key, peer, and endpoint. Its IPv6 address and IPv6 AllowedIPs entry are removed.
- A local dnsmasq instance listens only on `127.0.0.1:53`. It forwards TJ-domain DNS to `198.38.16.40` and `198.38.16.41`, using the WireGuard source address `198.38.22.29`.
- The helper filters IPv6 answers for TJ domains. It does not log queries or cache responses. Other domain queries are not forwarded by this helper.
- `/etc/resolver/tjhsst.edu` directs TJ-domain lookups to this helper and supplies the `csl.tjhsst.edu` and `tjhsst.edu` search domains.
- The WireGuard profile's `DNS` line has been removed so that it no longer takes over all DNS.

The DNS helper starts automatically at boot. It runs as `nobody` after opening its listening socket. A root-owned copy of the Homebrew executable is installed under `/Library/Application Support/TJCSL VPN`; normal Homebrew upgrades do not silently replace that executable. Re-running the installer updates that copy.

## Reinstall the DNS portion if needed

Homebrew dnsmasq has already been installed. Run:

```sh
sudo /usr/bin/python3 Setup/install-csl-dns.py
```

The `DNS = ...` line has already been removed from the `2027sjain` WireGuard profile. Leave it absent when reinstalling. Leave the existing key, IPv4 routes, endpoint, and IPv4 address unchanged.

## Check both VPNs

Connect WARP, then connect `2027sjain`, and run:

```sh
python3 Setup/check-vpns.py
```

The check resolves both short and full CSL hostnames, verifies IPv4-only answers, checks the two tunnel routes, and reads an SSH greeting without logging in. It also verifies `warp=on` for ordinary Internet traffic.

With WireGuard off, CSL-only names are expected to be unavailable. Ordinary Internet access should continue through WARP. Applications that use their own DNS resolver may need to use system DNS for CSL names.

## Remove the DNS helper

```sh
sudo /usr/bin/python3 Setup/install-csl-dns.py --remove
```

This removes only the local DNS helper and its resolver file. To restore the original WireGuard DNS behavior, put this line back under `[Interface]`:

```ini
DNS = 198.38.16.40, 198.38.16.41, csl.tjhsst.edu, tjhsst.edu
```

To undo the WARP routing change, remove `198.38.16.0/20` from WARP Settings → Split Tunnel. The original profile also contained interface address `2001:468:cc0:2200::127/64` and peer AllowedIPs entry `2001:468:cc0::/48`; both were removed at your request.

## Files installed by the administrator command

- `/Library/Application Support/TJCSL VPN/dnsmasq`
- `/Library/Application Support/TJCSL VPN/dnsmasq.conf`
- `/Library/LaunchDaemons/edu.tjhsst.csl.split-dns.plist`
- `/etc/resolver/tjhsst.edu`
- Startup/error log: `/var/log/tjcsl-split-dns.log`

The installer and verification script contain no VPN private keys.

## WARP control-channel repair

If WARP’s `/tmp/warp_service` control socket disappears, use **Repair WARP…** in the Tunnels menu. The app asks for administrator permission and restarts WARP’s existing service. The source and installed app do not depend on this Codex workspace. Run the commands in this document from the Tunnels source folder.
