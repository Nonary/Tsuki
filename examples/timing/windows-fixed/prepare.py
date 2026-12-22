"""Extract only relative CPU readiness and 90 kHz RTP; do not copy session metadata."""
import csv
import sys


def extract(rows, start=28, end=41):
    origin = first = rtp = None
    for row in rows:
        time = int(row['submitted_us'])
        if origin is None:
            origin = time
        if start * 1e6 <= time - origin < end * 1e6:
            if int(row['result']) or not time:
                raise ValueError('requires accepted frames with a recorded CPU submission boundary')
            if first is None:
                first, rtp = time, int(row['rtp'])
            yield time - first, (int(row['rtp']) - rtp) % (2**32)


if __name__ == '__main__':
    with open(sys.argv[1], newline='') as trace, open(sys.argv[2], 'x') as out:
        for dt, rtp in extract(csv.DictReader(trace), *map(float, sys.argv[3:])):
            out.write(f'{dt} {rtp}\n')
