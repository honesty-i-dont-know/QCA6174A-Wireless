"""Extract and check the exact Dell API-2 record from Ath10kMac's board catalog."""
from hashlib import sha256
from pathlib import Path
import struct
import sys

directory = Path(__file__).resolve().parents[1] / 'firmware/ath10k/QCA6174/hw3.0'
key = b'bus=pci,vendor=168c,device=003e,subsystem-vendor=1028,subsystem-device=0310'
board = directory / 'board-1028-0310.bin'
board_hash = '7b01edabe0fc9071abe4d20c7f336fc5e4dc6e2ed4803df54487eef155b16862'
fw_hash = '04d3bad5efa3f9fbe3ba53fd3e25fa9b0585ed227eea8111303b4e08861f979d'

def records(data):
    pos = 0
    while pos < len(data):
        tag, size = struct.unpack_from('<II', data, pos)
        pos += 8
        end = pos + size
        next_pos = (end + 3) & ~3
        if next_pos > len(data):
            raise ValueError('truncated record')
        yield tag, data[pos:end]
        pos = next_pos

def extract(blob):
    if not blob.startswith(b'QCA-ATH10K-BOARD\0'):
        raise ValueError('bad board magic')
    matches = []
    for tag, payload in records(blob[20:]):
        if tag != 0:
            continue
        name = None
        for field, value in records(payload):
            if field == 0:
                name = value
            elif field == 1 and name == key:
                matches.append(value)
    if len(matches) != 1:
        raise ValueError('expected exactly one unqualified Dell record')
    return matches[0]

def verify(data):
    if len(data) != 8124 or sha256(data).hexdigest() != board_hash:
        raise ValueError('unexpected calibration')
    firmware = (directory / 'firmware-6.bin').read_bytes()
    if sha256(firmware).hexdigest() != fw_hash:
        raise ValueError('unexpected firmware')
    fields = dict(records(firmware[12:]))
    if len(fields[3]) != 681821 or not fields[4] or not fields[2][0] & 128:
        raise ValueError('invalid image, OTP or feature flags')
    print('Dell 1028:0310 calibration and QCA6174 firmware verified')

if __name__ == '__main__':
    if len(sys.argv) == 2:
        data = extract(Path(sys.argv[1]).read_bytes())
        verify(data)
        board.write_bytes(data)
    else:
        verify(board.read_bytes())
