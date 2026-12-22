"""Report fixed V-Sync outcomes from Moonlight 7 frames.csv or exported ZIP."""
import argparse
import csv
import io
from itertools import groupby
from pathlib import Path
import zipfile


FIELDS = ('epoch', 'frame', 'result', 'immediate', 'period_us', 'present_id',
          'receive_us', 'decoded_us', 'prepared_us', 'submitted_us',
          'planned_refresh_us', 'display_us', 'observed_us')


def read_csv(f):
    reader = csv.DictReader(f)
    if not set((*FIELDS, 'fixed_mode')).issubset(reader.fieldnames or ()):
        raise ValueError('recording lacks matched display feedback; CPU submission alone cannot score ULLM')
    for row in reader:
        yield dict(fixed_mode=row['fixed_mode'], **{k: int(row[k]) for k in FIELDS})


def read(path):
    if path.suffix.lower() == '.zip':
        with zipfile.ZipFile(path) as archive, archive.open('frames.csv') as f:
            yield from read_csv(io.TextIOWrapper(f, encoding='utf-8'))
    else:
        with path.open(newline='', encoding='utf-8') as f:
            yield from read_csv(f)


def quantiles(values):
    values.sort()
    n = len(values)
    if not n:
        return 'N/A'
    return f'{values[(n-1)//2]/1000:.3f}/{values[(95*n+99)//100-1]/1000:.3f} ms (n={n})'


def score(mode, rows):
    accepted = skipped = errors = checks = overlap = planned = late = deferred = 0
    receive, decoded, submitted, feedback = [], [], [], []
    previous = None
    for r in rows:
        if r['result']:
            skipped += r['result'] > 0
            errors += r['result'] < 0
            continue
        accepted += 1
        t, d, seen = r['submitted_us'], r['display_us'], r['observed_us']
        if r['immediate'] or not t:
            raise ValueError(f"invalid synchronized submit on frame {r['frame']}")
        # A later submission may only use the confirmation for its actual
        # predecessor. Never bridge an absent present ID or a reset.
        if previous and previous['observed_us'] and previous['present_id'] + 1 == r['present_id']:
            checks += 1
            overlap += previous['observed_us'] > t
        previous = r
        if not d and not seen:
            continue
        if not r['present_id'] or not 0 < r['decoded_us'] <= t <= d <= seen:
            raise ValueError(f"invalid display match on frame {r['frame']}")
        if 0 < r['receive_us'] <= r['decoded_us']:
            receive.append(d-r['receive_us'])
        decoded.append(d-r['decoded_us'])
        submitted.append(d-t)
        feedback.append(seen-d)
        if mode == 'ullm' and r['planned_refresh_us']:
            period, refresh = r['period_us'], r['planned_refresh_us']
            if not period or not 0 < r['prepared_us'] <= t:
                raise ValueError('missing refresh or preparation timing')
            planned += 1
            late += 2*(d-refresh) >= period
            # The margin deliberately passed up the upcoming grid point.
            deferred += refresh-r['prepared_us'] > period
    print(f'  matched {len(decoded)}/{accepted} accepted, skipped {skipped}, failed {errors}')
    print(f'  median/p95 to endpoint from first packet {quantiles(receive)}, '
          f'decoder output {quantiles(decoded)}, submit {quantiles(submitted)}')
    print(f'  endpoint to feedback poll {quantiles(feedback)}')
    if mode == 'ullm':
        print(f'  submitted before predecessor confirmation {overlap}/{checks} checkable pairs')
        print(f'  late for planned refresh {late}/{planned}, '
              f'planned beyond next refresh after preparation {deferred}/{planned}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('recordings', type=Path, nargs='+')
    args = parser.parse_args()
    for path in args.recordings:
        print(path)
        try:
            for (epoch, mode, period), rows in groupby(read(path), lambda r: (
                    r['epoch'], r['fixed_mode'], r['period_us'])):
                if mode not in ('ullm', 'composition_control', 'dxgi_vsync'):
                    print(f"epoch {epoch} {mode or 'outside fixed V-Sync'}: {sum(1 for _ in rows)} excluded")
                    continue
                source = 'DXGI refresh estimate' if mode == 'dxgi_vsync' else 'OS independent flip'
                print(f'epoch {epoch} {mode} ({source}, period {period} us)')
                score(mode, rows)
        except (ValueError, TypeError, OSError, KeyError, zipfile.BadZipFile) as e:
            parser.error(f'{path}: {e}')


if __name__ == '__main__':
    main()
