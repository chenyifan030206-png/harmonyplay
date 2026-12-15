"""One controlled, non-CarPlay receiver. Standard Python 3, no storage or discovery."""
import argparse
from ipaddress import IPv4Interface, IPv4Address, IPv4Network
import secrets
import socket
import sys
import time

PORT = 32104
PRIVATE = [IPv4Network(item) for item in ('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16')]
PALETTE = bytes.fromhex('ffffff f8d342 19d4df 35b66e c546b4 e94945 3758cd 172c46')
EXPECTED = b'LPF1' + b''.join(PALETTE[i:i+3] * 4 for i in range(0, 24, 3)) * 12


def local_interface(value):
    entry = IPv4Interface(value)
    if (not any(entry.network.subnet_of(net) for net in PRIVATE)
            or entry.network.prefixlen > 30
            or entry.ip in (entry.network.network_address, entry.network.broadcast_address)):
        raise ValueError('private LAN interface required')
    return entry


def receive_one(conn, code):
    deadline = time.monotonic() + 8
    conn.settimeout(8)
    conn.sendall(b'LPH1' + code)
    data = bytearray()
    while len(data) < len(EXPECTED):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            return False
        conn.settimeout(remaining)
        part = conn.recv(len(EXPECTED) - len(data))
        if not part:
            return False
        data.extend(part)
    if data != EXPECTED:
        return False
    conn.sendall(b'LPA1' + code)
    return True


def main():
    cli = argparse.ArgumentParser(description='Local test stand. Use only on your own trusted home LAN.')
    cli.add_argument('wifi_cidr', help='your computer Wi-Fi IPv4/prefix (not the phone, router or vehicle)')
    args = cli.parse_args()
    try:
        local = local_interface(args.wifi_cidr)
        code = f'{secrets.randbelow(100_000_000):08d}'.encode('ascii')
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as server:
            server.bind((str(local.ip), PORT))
            server.listen(1)
            server.settimeout(90)
            print('Own PC:', local.ip, '  One-time test marker:', code.decode(), flush=True)
            client, addr = server.accept()
            with client:
                if IPv4Address(addr[0]) not in local.network or addr[0] == str(local.ip):
                    print('OFF_SUBNET_OR_SELF')
                    return 1
                if receive_one(client, code):
                    print('BENCH_FRAME_VERIFIED: 32 x 12 RGB (not CarPlay)')
                    return 0
    except (ValueError, OSError):
        print('Check Wi-Fi interface, private network, firewall rule and 90-second window.')
    print('BENCH_FRAME_NOT_VERIFIED')
    return 1


if __name__ == '__main__':
    sys.exit(main())
