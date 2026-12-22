"""Deterministic fixtures; not a benchmark of real display timing."""
from collections import Counter
from dataclasses import replace
from pathlib import Path
import tempfile
import unittest

from forecast_vrr import ENDPOINTS, History, LinearQuantile, Row, WARMUP, evaluate, examples, read_trace


PERIOD = 10000


def trace(n, phase=0, jitter=2000):
    # Alternating delivery jitter, with the same CPU pipeline on each frame.
    for i in range(n):
        at = 300000 + i * PERIOD + ((i + phase) % 2) * jitter
        yield Row(i, i, 0, 1, at, at + 300, at + 400, at + 1200, 0)


class ForecastTests(unittest.TestCase):
    def test_forecasts_use_only_previous_frames(self):
        rows = list(trace(WARMUP + 2))
        def decision():
            history, x, lower, y = next(examples(rows, PERIOD, Counter()))
            return (x, lower, tuple(history.level), tuple(history.gaps[0])), y
        before, old_y = decision()
        last = rows[-1]
        rows[-1] = replace(last, reassembled_us=last.reassembled_us + 400,
                           decode_submit_us=last.decode_submit_us + 400, decoded_us=last.decoded_us + 5000)
        after, new_y = decision()
        self.assertEqual(before, after)
        self.assertNotEqual(old_y, new_y)

    def test_gap_reset_missing_and_already_arriving(self):
        rows = list(trace(100))
        rows[19] = replace(rows[19], receive_us=rows[18].decoded_us)
        rows[25] = replace(rows[25], decoded_us=0)
        del rows[46]
        rows = [replace(r, epoch=int(r.frame >= 70)) for r in rows]
        counts, _ = evaluate(LinearQuantile(), rows, PERIOD)
        self.assertEqual(counts['already arriving'], 1)
        self.assertEqual(counts['missing/ineligible'], 1)
        self.assertEqual(counts['segment starts'], 4)
        self.assertEqual(counts['warmup'], 4 * WARMUP)
        self.assertEqual(sum(v for k, v in counts.items() if k != 'rows'), len(rows))

    def test_frozen_model_and_conditional_signal(self):
        model = LinearQuantile()
        for _, x, _, actual in examples(trace(1500), PERIOD, Counter()):
            model.fit_one(x, actual)
        weights = [w[:] for w in model.weights]
        counts, scores = evaluate(model, trace(800, phase=1), PERIOD)
        self.assertEqual(counts['scored'], 800 - WARMUP - 1)
        self.assertEqual(model.weights, weights)
        for endpoint in ENDPOINTS:
            self.assertLess(scores['frozen linear p95', endpoint][0], scores['rolling p95', endpoint][0])
        flat, scores = evaluate(LinearQuantile(), trace(400, jitter=0), PERIOD)
        for loss, covered, offset in scores.values():
            self.assertEqual((loss, covered, offset), (0, flat['scored'], 0))

    def test_legacy_trace_is_not_mistaken_for_arrival_data(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d, 'frames.csv')
            p.write_text('frame,decoded_us,target_us\n1,100,120\n')
            with self.assertRaisesRegex(ValueError, 'record a new VRR trace'):
                list(read_trace(p))


if __name__ == '__main__':
    unittest.main()
