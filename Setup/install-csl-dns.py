#!/usr/bin/env python3
"""Install or remove the local, IPv4-only TJ CSL DNS resolver. No VPN keys used."""
import argparse
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import time

LABEL = 'edu.tjhsst.csl.split-dns'
SUPPORT = Path('/Library/Application Support/TJCSL VPN')
CONFIG = SUPPORT / 'dnsmasq.conf'
BINARY = SUPPORT / 'dnsmasq'
PLIST = Path('/Library/LaunchDaemons') / (LABEL + '.plist')
RESOLVER = Path('/etc/resolver/tjhsst.edu')
MARKER = '# Managed by TJCSL split DNS setup.\n'
DNS_CONFIG = '''# TJ-only resolver; normal Internet DNS stays with WARP/macOS.
listen-address=127.0.0.1
bind-interfaces
port=53
no-resolv
no-hosts
cache-size=0
filter-AAAA
server=/tjhsst.edu/198.38.16.40@198.38.22.29
server=/tjhsst.edu/198.38.16.41@198.38.22.29
local=/#/
pid-file=
user=nobody
group=nobody
'''
RESOLVER_CONFIG = MARKER + '''domain tjhsst.edu
nameserver 127.0.0.1
port 53
search csl.tjhsst.edu tjhsst.edu
timeout 3
'''


def run(args, check=True):
    return subprocess.run(args, text=True, capture_output=True, check=check)


def root_write(path, contents):
    path.write_bytes(contents if isinstance(contents, bytes) else contents.encode())
    os.chown(path, 0, 0)
    path.chmod(0o644)


def flush_dns():
    run(['/usr/bin/dscacheutil', '-flushcache'], check=False)
    run(['/usr/bin/killall', '-HUP', 'mDNSResponder'], check=False)


def remove():
    if RESOLVER.exists() and not RESOLVER.read_text().startswith(MARKER):
        sys.exit('Refusing removal: resolver file was replaced by another configuration.')
    run(['/bin/launchctl', 'bootout', 'system/' + LABEL], check=False)
    RESOLVER.unlink(missing_ok=True)
    PLIST.unlink(missing_ok=True)
    for file in (CONFIG, BINARY):
        file.unlink(missing_ok=True)
    if SUPPORT.exists():
        try:
            SUPPORT.rmdir()
        except OSError:
            pass
    flush_dns()
    print('Removed the CSL DNS helper and resolver override. WARP and WireGuard profiles were not changed.')


def install():
    source = Path('/opt/homebrew/opt/dnsmasq/sbin/dnsmasq')
    if not source.is_file():
        sys.exit('Install Homebrew dnsmasq first: brew install dnsmasq')
    if RESOLVER.exists() and not RESOLVER.read_text().startswith(MARKER):
        sys.exit('An existing /etc/resolver/tjhsst.edu was found; no files changed.')
    # Test both TCP and UDP binds before touching the system configuration.
    if not PLIST.exists():
        import socket
        for kind in (socket.SOCK_STREAM, socket.SOCK_DGRAM):
            with socket.socket(socket.AF_INET, kind) as sock:
                try:
                    sock.bind(('127.0.0.1', 53))
                except OSError as error:
                    sys.exit('127.0.0.1:53 is occupied; no files changed: ' + str(error))
    SUPPORT.mkdir(mode=0o755, parents=True, exist_ok=True)
    os.chown(SUPPORT, 0, 0)
    SUPPORT.chmod(0o755)
    run(['/bin/launchctl', 'bootout', 'system/' + LABEL], check=False)
    # Copy the verified Homebrew executable to a root-owned directory so the
    # startup service never executes a user-writable Homebrew binary as root.
    shutil.copyfile(source, BINARY)
    os.chown(BINARY, 0, 0)
    BINARY.chmod(0o755)
    root_write(CONFIG, DNS_CONFIG)
    run([str(BINARY), '--test', '--conf-file=' + str(CONFIG)])
    service = {
        'Label': LABEL,
        'ProgramArguments': [str(BINARY), '--keep-in-foreground', '--conf-file=' + str(CONFIG)],
        'RunAtLoad': True,
        'KeepAlive': True,
        'ThrottleInterval': 5,
        'StandardOutPath': '/var/log/tjcsl-split-dns.log',
        'StandardErrorPath': '/var/log/tjcsl-split-dns.log',
    }
    root_write(PLIST, plistlib.dumps(service))
    run(['/bin/launchctl', 'bootstrap', 'system', str(PLIST)])
    time.sleep(1)
    result = run(['/bin/launchctl', 'print', 'system/' + LABEL])
    if 'state = running' not in result.stdout:
        sys.exit('DNS helper did not start; resolver override was not installed. Check /var/log/tjcsl-split-dns.log.')
    RESOLVER.parent.mkdir(mode=0o755, exist_ok=True)
    root_write(RESOLVER, RESOLVER_CONFIG)
    flush_dns()
    print('Installed TJ-only DNS on 127.0.0.1:53 with IPv6 answers filtered.')
    print('CSL DNS uses the WireGuard source address 198.38.22.29. No query logging or DNS caching is enabled.')
    print('Next: remove the DNS line from the WireGuard profile, then verify short names and public WARP traffic.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--remove', action='store_true', help='remove only files installed by this script')
    args = parser.parse_args()
    if os.geteuid() != 0:
        sys.exit('Run this script with sudo; do not send your password in chat.')
    if args.remove:
        remove()
    else:
        install()


if __name__ == '__main__':
    main()
