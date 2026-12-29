"""Offline next-frame timing forecast benchmark. No access to the live pacer."""
import argparse
from collections import Counter, deque
import csv
import json
from dataclasses import dataclass
import math
from pathlib import Path


Q = 0.95
WARMUP = 16
FEATURES = ('bias', 'assembly_gap', 'output_gap', 'assembly_span', 'decode_queue',
            'decode_to_output', 'previous_loss')
ENDPOINTS = ('reassembled', 'decoder output')


@dataclass(frozen=True)
class Row:
    frame: int
    sequence: int
    epoch: int
    adaptive_eligible: int
    receive_us: int
    reassembled_us: int
    decode_submit_us: int
    decoded_us: int
    lost_packets: int

    def valid(self):
        return (self.adaptive_eligible == 1 and
                0 < self.receive_us <= self.reassembled_us <= self.decode_submit_us <= self.decoded_us)

    def follows(self, prev):
        return (self.epoch == prev.epoch and self.frame == prev.frame + 1 and
                self.sequence == (prev.sequence + 1) % 2**32 and
                self.reassembled_us >= prev.reassembled_us and self.decoded_us >= prev.decoded_us)


def read_trace(path):
    with path.open(newline='', encoding='utf-8') as f:
        reader = csv.DictReader(f)
        fields = Row.__dataclass_fields__
        missing = fields.keys() - set(reader.fieldnames or [])
        if missing:
            raise ValueError(f'{path}: missing {", ".join(sorted(missing))}; record a new VRR trace')
        for row in reader:
            try:
                yield Row(*(int(row[k]) for k in fields))
            except (TypeError, ValueError) as e:
                raise ValueError(f'{path}:{reader.line_num}: invalid timing row') from e


def quantile(values):
    return sorted(values)[math.ceil(Q * len(values)) - 1]


class History:
    """Only observations available by the preceding frame's decoder output."""
    def __init__(self):
        self.gaps = [deque(maxlen=64), deque(maxlen=64)]
        self.innovations = [deque(maxlen=64), deque(maxlen=64)]
        self.level = [0., 0.]
        self.variance = 1.

    def observe(self, actual):
        # Scalar local-level Kalman filter per endpoint, fixed process noise
        # relative to measurement noise. Calibrate its upper tail on past errors.
        prior = self.variance + .04
        gain = prior / (prior + 1.)
        self.variance = (1. - gain) * prior
        for k, value in enumerate(actual):
            err = value - self.level[k]
            self.innovations[k].append(err)
            self.level[k] += gain * err
            self.gaps[k].append(value)

    def features(self, prev, period):
        return (1., *(max(-4., min(4., v)) for v in (
            self.gaps[0][-1], self.gaps[1][-1], (prev.reassembled_us - prev.receive_us) / period,
            (prev.decode_submit_us - prev.reassembled_us) / period,
            (prev.decoded_us - prev.decode_submit_us) / period)), float(prev.lost_packets != 0))


def examples(rows, period, counts):
    """Both labels are (next measured interval / nominal period) - 1. No future RTP."""
    prev = None
    h = History()
    for row in rows:
        counts['rows'] += 1
        if not row.valid():
            counts['missing/ineligible'] += 1
            prev, h = None, History()
            continue
        if prev is None or not row.follows(prev):
            counts['segment starts'] += 1
            h = History()
        else:
            actual = ((row.reassembled_us - prev.reassembled_us) / period - 1.,
                      (row.decoded_us - prev.decoded_us) / period - 1.)
            if row.receive_us <= prev.decoded_us:
                counts['already arriving'] += 1
            elif len(h.gaps[0]) < WARMUP:
                counts['warmup'] += 1
            else:
                counts['scored'] += 1
                # Issue at prev.decoded_us. Don't forecast an arrival in the
                # past. Neither row's target, present result nor submit time is
                # an input. Skipped presents still have valid producer labels.
                lower = ((prev.decoded_us - prev.reassembled_us) / period - 1., -1.)
                yield h, h.features(prev, period), lower, actual
            h.observe(actual)
        prev = row


class LinearQuantile:
    """Fit two conditional p95s by pinball-loss SGD on training sessions only."""
    def __init__(self):
        self.weights = [[0.] * len(FEATURES) for _ in ENDPOINTS]
        self.seen = 0

    def predict(self, x):
        return [sum(w * v for w, v in zip(weights, x)) for weights in self.weights]

    def fit_one(self, x, actual):
        self.seen += 1
        rate = .05 / math.sqrt(1 + self.seen / 1000) / sum(v * v for v in x)
        for weights, pred, target in zip(self.weights, self.predict(x), actual):
            step = rate * (Q - (target < pred)) if target != pred else 0.
            for i, value in enumerate(x):
                weights[i] += step * value


def evaluate(model, rows, period):
    counts, scores = Counter(), {}
    for h, x, lower, actual in examples(rows, period, counts):
        predictions = {
            'nominal cadence': (0., 0.),
            'rolling p95': [quantile(g) for g in h.gaps],
            'Kalman + tail': [v + quantile(e) for v, e in zip(h.level, h.innovations)],
            'frozen linear p95': model.predict(x),
        }
        for name, pred in predictions.items():
            for k, y in enumerate(actual):
                forecast = max(lower[k], pred[k])
                error_us = (y - forecast) * period
                score = scores.setdefault((name, ENDPOINTS[k]), [0., 0, 0.])
                score[0] += max(Q * error_us, (Q - 1) * error_us)
                score[1] += error_us <= 0.
                score[2] += forecast * period  # signed forecast offset, NOT an applied delay
    return counts, scores


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fps', required=True, type=int, help='negotiated stream FPS for all files')
    parser.add_argument('--train', nargs='+', required=True, type=Path, help='complete training sessions')
    parser.add_argument('--test', nargs='+', required=True, type=Path, help='separate held-out sessions')
    parser.add_argument('--save-model', type=Path, metavar='NEW.json',
                        help='save frozen coefficients for research (never read by the viewer)')
    args = parser.parse_args()
    if not 10 <= args.fps <= 9999:
        parser.error('expected negotiated FPS between 10 and 9999')
    try:
        paths = args.train + args.test
        if any(p.samefile(q) for i, p in enumerate(paths) for q in paths[:i]):
            parser.error('use distinct sessions for training and evaluation')
        period = 1e6 / args.fps
        model = LinearQuantile()
        for path in args.train:
            counts = Counter()
            for _, x, _, actual in examples(read_trace(path), period, counts):
                model.fit_one(x, actual)
            print(f'Train {path}: {dict(counts)}')
            if not counts['scored']:
                parser.error(f'{path}: no eligible training examples')
        for path in args.test:
            counts, scores = evaluate(model, read_trace(path), period)
            print(f'Test {path}: {dict(counts)}')
            n = counts['scored']
            if not n:
                parser.error(f'{path}: no eligible evaluation examples')
            print('Endpoint       Forecaster           p95 loss (us)   coverage   offset vs nominal (us)')
            for (name, endpoint), (loss, covered, offset) in scores.items():
                print(f'{endpoint:14} {name:19} {loss/n:12.1f} {covered/n:9.1%} {offset/n:23.1f}')
        if args.save_model:
            with args.save_model.open('x', encoding='utf-8') as out:
                json.dump(dict(contract='streaming-next-frame-quantile/1', fps=args.fps, quantile=Q,
                               features=FEATURES, endpoints=ENDPOINTS, weights=model.weights,
                               training_pairs=model.seen), out, indent=2, allow_nan=False)
                out.write('\n')
    except (OSError, ValueError, csv.Error) as e:
        parser.error(str(e))


if __name__ == '__main__':
    main()
