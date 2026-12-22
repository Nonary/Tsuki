import unittest

from fixed_handoff_replay import project, score, single_pending


class Handoff(unittest.TestCase):
    def test_collision_replaces_only_local_picture(self):
        self.assertEqual(single_pending([1, 2, 3, 12], [10, 20, 30, 40], 1), [0, 2, 3, 3])

    def test_just_missed_cutoff_waits_until_next_refresh(self):
        self.assertEqual(single_pending([9, 19.1], [10, 20, 30], 1), [0, 0, 1])

    def test_score_counts_repeat_and_superseded_separately(self):
        result = score([0, 0, 2], [1000, 2000, 3000], [0, 100, 500], 1, 3)
        self.assertEqual(result, (1, 1, 2.5, 2.5))

    def test_only_whole_locked_slot_steps(self):
        def row(target):
            return dict(target_us=target, submitted_us=target-50, epoch=1, immediate=0, result=0)
        self.assertEqual(project([row(2000), row(8000)], 3000), ([3000, 6000, 9000], [0, 0, 1]))
        with self.assertRaises(ValueError):
            project([row(2000), row(6600)], 3000)
