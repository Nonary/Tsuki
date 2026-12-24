"""Read one Sony gamepad for a local Sooki connection. Only send touch and click."""
import os
from pathlib import Path
import select
import socket
import struct


def touch(report):
    if len(report) == 78 and report[0] == 0x31:
        offset = 2
    elif len(report) == 64 and report[0] == 1:
        offset = 1
    else:
        return None
    return bytes([report[offset + 9] & 2]) + report[offset + 32:offset + 40]


def serve(client):
    client.settimeout(2)
    request = client.recv(4, socket.MSG_WAITALL)
    if len(request) != 4:
        return
    index, = struct.unpack('<I', request)
    name = f'hidraw{index}'
    device = Path('/sys/class/hidraw') / name / 'device'
    root = device.resolve(strict=True)
    props = dict(line.split('=', 1) for line in (root / 'uevent').read_text().splitlines() if '=' in line)
    if props.get('DRIVER') != 'playstation':
        return
    bus, vendor, product = (int(x, 16) for x in props['HID_ID'].split(':'))
    if bus not in (3, 5) or vendor != 0x054c or product not in (0x0ce6, 0x0df2):
        return
    with open('/dev/' + name, 'rb', buffering=0) as pad:
        if device.resolve(strict=True) != root:
            return
        previous = None
        while True:
            ready, _, _ = select.select([client, pad], [], [])
            if client in ready:
                return
            report = pad.read(128)
            if not report:
                return
            current = touch(report)
            if current is not None and current != previous:
                client.sendall(current)
                previous = current


if __name__ == '__main__':
    try:
        with socket.socket(fileno=0) as connection:
            serve(connection)
    except (OSError, KeyError, ValueError):
        pass  # Disconnected or replaced. The viewer reselects on hotplug.
