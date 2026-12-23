#!/usr/bin/env python3
"""Check the intended WARP + IPv4 CSL setup without changing any settings."""
import re
import socket
import subprocess
import sys

failures = []


def command(args):
    result = subprocess.run(args, text=True, capture_output=True, timeout=15)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or result.stdout.strip())
    return result.stdout


def check(label, action):
    try:
        detail = action()
        print('PASS  ' + label + ': ' + str(detail))
    except Exception as error:
        failures.append(label)
        print('FAIL  ' + label + ': ' + str(error))


def warp():
    output = command(['/usr/bin/curl', '--max-time', '12', '-fsS', 'https://www.cloudflare.com/cdn-cgi/trace'])
    if 'warp=on' not in output.splitlines():
        raise RuntimeError('public traffic does not report warp=on')
    return 'warp=on'


def wireguard():
    status = command(['/usr/sbin/scutil', '--nc', 'status', '2027sjain'])
    if status.splitlines()[0] != 'Connected':
        raise RuntimeError(status.splitlines()[0])
    return '2027sjain connected'


def resolve_ipv4(host):
    results = socket.getaddrinfo(host, 22, type=socket.SOCK_STREAM)
    if any(row[0] != socket.AF_INET for row in results):
        raise RuntimeError('an IPv6 address was returned')
    addresses = sorted({row[4][0] for row in results})
    if not addresses or not all(ip.startswith('198.38.') for ip in addresses):
        raise RuntimeError('unexpected addresses: ' + repr(addresses))
    return ', '.join(addresses)


def ssh_banner(host):
    with socket.create_connection((host, 22), timeout=5) as connection:
        connection.settimeout(5)
        banner = connection.recv(256).decode(errors='replace').strip()
        if not banner.startswith('SSH-'):
            raise RuntimeError('SSH greeting not received')
        return 'IPv4 SSH service reached; no login attempted'


def routes():
    csl = command(['/sbin/route', '-n', 'get', '198.38.16.40'])
    internet = command(['/sbin/route', '-n', 'get', '1.1.1.1'])
    endpoint = command(['/sbin/route', '-n', 'get', '198.38.16.152'])
    interfaces = [re.search(r'interface:\s*(\S+)', text).group(1) for text in (csl, internet, endpoint)]
    if not interfaces[0].startswith('utun') or not interfaces[1].startswith('utun') or interfaces[0] == interfaces[1]:
        raise RuntimeError('CSL and public traffic are not on distinct tunnels: ' + repr(interfaces))
    if interfaces[2].startswith('utun'):
        raise RuntimeError('CSL endpoint is still routed through a VPN: ' + interfaces[2])
    return 'CSL={}, WARP={}, endpoint={}'.format(*interfaces)


check('Public Internet through WARP', warp)
check('CSL tunnel active', wireguard)
check('Traffic split between tunnels', routes)
for name in ('zoidberg', 'borg31', 'zoidberg.csl.tjhsst.edu', 'borg31.csl.tjhsst.edu'):
    check('IPv4 DNS for ' + name, lambda host=name: resolve_ipv4(host))
check('CSL SSH reachability', lambda: ssh_banner('zoidberg'))
sys.exit(bool(failures))
