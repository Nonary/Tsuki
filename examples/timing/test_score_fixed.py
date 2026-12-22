import contextlib
import io
import unittest

from score_fixed import read_csv, score


def record(i, submit, display, planned, **kw):
    row = dict(frame=i, present_id=i, submitted_us=submit, decoded_us=submit-1000,
               display_us=display, observed_us=display+100 if display else 0,
               prepared_us=submit-50, planned_refresh_us=planned,
               period_us=8333, receive_us=0, result=0, immediate=0)
    row.update(kw)
    return row


class FixedScore(unittest.TestCase):
    def test_late_vs_deferred_and_missing(self):
        rows = [
            record(1, 2000, 8000, 8000),
            record(2, 15500, 24666, 24666),  # planned past the next refresh
            record(3, 27000, 41332, 32999),  # actual missed deadline
            record(4, 0, 0, 0, result=1),
            record(5, 45000, 0, 49665),
        ]
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            score('ullm', rows)
        self.assertIn('matched 3/4 accepted, skipped 1', out.getvalue())
        self.assertIn('before predecessor confirmation 0/2', out.getvalue())
        self.assertIn('late for planned refresh 1/3', out.getvalue())
        self.assertIn('beyond next refresh after preparation 1/3', out.getvalue())

    def test_overlap_and_no_clock(self):
        rows = [record(1, 2000, 8000, 8000), record(2, 8050, 16333, 16333)]
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            score('ullm', rows)
        self.assertIn('before predecessor confirmation 1/1', out.getvalue())
        self.assertIn('first packet N/A', out.getvalue())

    def test_rejects_unqualified_evidence(self):
        with self.assertRaises(ValueError):
            list(read_csv(io.StringIO('epoch,submitted_us\n1,123\n')))
        with self.assertRaises(ValueError):
            score('ullm', [record(1, 3000, 2000, 2000)])


if __name__ == '__main__':
    unittest.main()
