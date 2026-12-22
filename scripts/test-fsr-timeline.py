"""Run with python3 scripts/test-fsr-timeline.py."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import runpy
import unittest


timeline = runpy.run_path(str(Path(__file__).with_name("fsr-timeline.py")))


class ProjectionTiming(unittest.TestCase):
    def test_host_processing_matches_sequence_and_stamp_before_queue_drops(self):
        rows, packets, _ = timeline["read_trace"]([
            "[fsr-v1] id=1 kind=original seq=3 rtp=700 capture_client=1000 receive=108610 "
            "assembled=111900 submit=113000 flip=119000 result=original",
            "[fsr-v1] ingress=3 rtp=700 host_processing_us=103000 bytes=90000",
            "[fsr-v1] ingress=4 rtp=1500 host_processing_us=0 bytes=80000",
            "[fsr-v1] packet=4 rtp=1500 action=stale",
            "[fsr-v1] packet=3 rtp=701 action=capacity",
        ])
        timeline["derive"](rows)
        self.assertEqual(rows[0]["header_to_receive_us"], 4610)
        self.assertEqual(packets[0]["encoded_bytes"], 80000)
        self.assertNotIn("host_processing_us", packets[0])
        self.assertNotIn("encoded_bytes", packets[1])

    def test_expired_target_uses_calibration_time(self):
        row = dict(kind="original", seq=1, rtp=1, target=9500, wsi="asap",
                   wsi_before=10000, wsi_after=10002, lead=0)
        timeline["derive"]([row])
        self.assertEqual(row["wsi_target_us"], 10001)
        self.assertEqual(row["wsi_vs_target_us"], 501)

    def test_capture_includes_wait_after_submit_only_for_confirmed_originals(self):
        rows = [dict(kind="original", id=i+1, seq=i, rtp=i*900, capture_client=1000,
                     submit=12000, flip=flip, result=result)
                for i, (flip, result) in enumerate([(20000,"original"), (30000,"original"),
                                                      (40000,"swap"), (50000,"discarded")])]
        timeline["derive"](rows)
        self.assertEqual([r.get("capture_to_flip_us") for r in rows], [19000,29000,None,None])

    def test_capture_budget_separates_endpoint_and_complete_gpu_coverage(self):
        sample = dict(kind="original", result="original", flags=7, capture_client=1000,
                      capture_uncertainty_us=100, receive=7000, assembled=11000, submit=12000,
                      decode_start=12000, decode_end=16000, gpu_start=15500, gpu_end=17000, flip=20900)
        changes = [{}, dict(flags=15, flip=21000, gpu_end=0), dict(flip=21101, assembled=6000),
                   dict(flags=5), dict(advance_ticks=1), dict(lost=1), dict(capture_client=0),
                   dict(result="swap"), dict(result="discarded"), dict(capture_uncertainty_us=-1)]
        rows = [dict(sample, id=i+1, seq=i, rtp=i*900, **override) for i, override in enumerate(changes)]
        timeline["derive"](rows)
        self.assertEqual(rows[0]["capture_to_receive_us"], 6000)
        self.assertEqual(rows[0]["capture_to_assembled_us"], 10000)
        self.assertEqual(rows[0]["capture_to_gpu_end_us"], 16000)
        self.assertEqual(rows[0]["gpu_decode_us"], 4000)
        self.assertEqual(rows[0]["gpu_draw_us"], 1500)
        self.assertNotIn("capture_to_gpu_end_us", rows[1])
        self.assertNotIn("capture_to_assembled_us", rows[2])
        result = StringIO()
        with redirect_stdout(result):
            timeline["capture_budget"](rows, 20000)
        self.assertIn("Timed hardware originals 4 of 8 displayed originals, 1 with packet loss", result.getvalue())
        self.assertIn("3/4 by estimate, 2 within, 1 over, 1 overlap", result.getvalue())
        self.assertIn("Matched pipeline samples 2 of 4", result.getvalue())

    def test_deck_profile_separates_service_phase_and_feedback(self):
        rows = [dict(kind="original", result="original", seq=i, rtp=i*776, receive=t,
                     assembled=t+4000, decode_call=t+4300, drawn=t+4950, submit=t+5200,
                     gpu_end=t+9300, target=t+27000, flip=t+25500, callback=t+26000)
                for i, t in enumerate([10000, 19000, 28000])]
        rows[0]["gpu_end"] = 24000  # 700 us of the next job is queue time.
        rows[2].update(flip=52833, callback=52800)  # Refresh-limited, future stamp.
        timing, cost, environment = timeline["deck_profile"](rows)
        self.assertEqual(timing.splitlines()[-1], "1552 18000 22000 2")
        self.assertEqual(cost.splitlines(), ["9700", "4300", "5000"])
        self.assertEqual(environment.splitlines(), ["300 650 - 500", "300 650 -1500 500", "300 650 - 0"])
        queued = [dict(rows[0], submit=23200), *rows[1:]]
        self.assertEqual(timeline["deck_profile"](queued)[2].splitlines()[1], "100 650 -1500 500")
        # A request that predates GPU completion must not charge the
        # GPU wait again as an offset from the next replay deadline.
        rows[1]["target"] = 21000
        self.assertEqual(timeline["deck_profile"](rows)[2].splitlines()[1], "300 650 - 500 16200")
        for invalid in (dict(seq=8), dict(lost=1), dict(result="discarded"), dict(advance_ticks=1),
                        dict(kind="swap"), dict(gpu_end=0)):
            with self.assertRaises(ValueError):
                timeline["deck_profile"]([rows[0], {**rows[1], **invalid}, rows[2]])

    def sample(self, phase=""):
        lines = [
            "[fsr-v1] session=begin tolerance=500 fps=116",
            "[fsr-v1] id=1 kind=original seq=4294967295 rtp=4294966396 flip=20000 result=original",
            "[fsr-v1] id=2 kind=original seq=0 rtp=450 flip=35000 result=original",
            "[core-slot] prepared_after=2 start=35750 cutoff=38000",
            "[core-slot] selected=3 step=1",
            "[fsr-v1] id=3 result=swap flip=44000",
            "[fsr-v1] id=3 kind=swap anchor=2 step=1 period=9000 visible=35000" + phase,
            "[fsr-v1] session=end records=7 lost=0",
        ]
        rows, _, settings = timeline["read_trace"](lines)
        self.assertEqual(settings["parsed"], settings["records"])
        timeline["derive"](rows)
        self.assertEqual(rows[1]["projection_start"], 35750)
        self.assertEqual(rows[2]["prepared_step"], 1)
        self.assertEqual(rows[2]["interval_error_us"], 0)
        return rows[2]

    def test_on_time_whole_step_can_overshoot(self):
        row = self.sample()
        self.assertEqual(row["projection_error_us"], 6000)
        self.assertEqual(row["swap_phase_error_us"], -6000)

    def test_fractional_phase_with_rtp_and_sequence_wrap(self):
        self.assertEqual(self.sample(" phase_ppm=1600000")["projection_error_us"], 0)

    def test_damaged_offscreen_records_are_not_silently_counted(self):
        selected = "[core-slot] selected=3 step=1"
        for lines in ([selected, selected], ["[core-slot] prepared_after=3"]):
            with self.assertRaises(ValueError):
                timeline["read_trace"](lines)

    def test_pair_advance_is_paid_back_once_including_before_a_projection(self):
        for after in ("kind=original rtp=3060 result=original",
                      "kind=swap anchor=2 step=1 fifo=1 period=9000 result=swap"):
            rows, _, _ = timeline["read_trace"]([
                "[fsr-v1] id=1 kind=original seq=1 rtp=1170 flip=10000 result=original",
                "[fsr-v1] id=2 kind=original seq=2 rtp=2250 advance_ticks=135 flip=20500 result=original",
                "[fsr-v1] id=3 seq=3 flip=31000 " + after,
                "[fsr-v1] id=4 kind=original seq=4 rtp=3960 flip=41000 result=original",
            ])
            timeline["derive"](rows)
            self.assertEqual([r["raw_motion_us"] for r in rows[1:]], [12000, 9000, 10000])
            self.assertEqual([r["motion_us"] for r in rows[1:]], [10500, 10500, 10000])
            self.assertTrue(all(r["interval_error_us"] == 0 for r in rows[1:]))

    def test_render_timeline_preserves_header_and_assembly_relative_to_first_packet(self):
        packets = [
            dict(packet=4294967295, rtp=4294966396, receive=40200, assembled=42500),
            dict(packet=0, rtp=180, receive=52300, assembled=59500),
        ]
        export = timeline["render_timeline"]
        self.assertEqual(export(packets, 4294967295, 2), "0 0 2300\n1080 12100 19300\n")
        for first, count in [(2, 1), (0, 2), (0, 0)]:
            with self.assertRaises(ValueError):
                export(packets, first, count)
        for change in [dict(packet=1), dict(receive=10), dict(assembled=49000)]:
            with self.assertRaises(ValueError):
                export([packets[0], packets[1] | change], 4294967295, 2)

    def test_replay_capture_preserves_each_lead_and_separates_live_latency(self):
        packets = [
            dict(packet=13, rtp=9000, receive=14000, assembled=17000, capture_client=10500),
            dict(packet=14, rtp=9900, receive=24500, assembled=27300, capture_client=20500),
        ]
        export = timeline["render_timeline"]
        self.assertEqual(export(packets, 13, 2, capture=True), "0 0 3000 3500\n900 10500 13300 4000\n")
        for stamp in (0, 14000, 14001):
            with self.assertRaises(ValueError):
                export([packets[0] | dict(capture_client=stamp)], 13, 1, capture=True)
        rows = [dict(result=result, replay_capture=10500, receive=14000, submit=19000, flip=25000)
                for result in ("original", "swap", "discarded")]
        timeline["derive"](rows)
        self.assertEqual(rows[0]["replay_capture_to_flip_us"], 14500)
        self.assertTrue(all("capture_to_flip_us" not in row for row in rows))
        self.assertTrue(all("replay_capture_to_flip_us" not in row for row in rows[1:]))

    def test_source_hitches_remain_in_denominator_after_replacement(self):
        packets = [dict(packet=i, rtp=900*i, action="superseded" if i == 4 else "decode") for i in range(6)]
        packets.append(dict(packet=6, rtp=6300))
        rows, _, _ = timeline["read_trace"]([
            "[fsr-v1] id=1 kind=original seq=5 rtp=4500 flip=10000 result=original",
            "[fsr-v1] id=2 kind=swap seq=6 anchor=1 step=1 fifo=1 period=10000 gap_us=20000 result=swap flip=20000",
            "[fsr-v1] id=3 kind=original seq=6 rtp=6300 flip=30000 result=original",
        ])
        timeline["derive"](rows)
        gaps = timeline["packet_gaps"]
        self.assertEqual(list(gaps(rows, packets, 120)), [(6, 20000, (rows[1], rows[2]))])
        self.assertEqual(list(gaps(rows[:2], packets, 120)), [(6, 20000, None)])
        self.assertEqual(list(gaps(rows, packets[1:], 120)), [])

    def test_display_pass_uses_only_recorded_intervals_and_expires_at_five_seconds(self):
        rows = [dict(result="original", flip=10000),
                dict(result="original", flip=18600, pacing_interval_us=8600),
                dict(result="original", flip=28800, pacing_interval_us=10200),
                dict(result="swap", flip=39300, pacing_interval_us=10000),
                dict(result="original", flip=48899, pacing_interval_us=10100),
                dict(result="original", flip=5008600, pacing_interval_us=0),
                dict(result="original", flip=5018600, pacing_interval_us=10000)]
        timeline["derive"](rows)
        self.assertEqual([miss for _, miss in timeline["display_votes"](rows, 500)],
                         [False, False, False, True, False])
        severity = list(timeline["display_severity"](rows, 500, 5_000_000))
        self.assertEqual(severity[:3], [100., 100., 100.])
        self.assertAlmostEqual(severity[3], 100*(1 - 9599/10100/38899))
        self.assertAlmostEqual(severity[4], 100*(1 - 9599/10100/40299))
        windows = timeline["display_pass_windows"]
        self.assertEqual(list(windows(rows, 500)), [(1,0),(2,0),(3,0),(4,1),(4,1)])
        for row in rows:
            row.pop("pacing_interval_us", None)
        self.assertEqual(list(windows(rows, 500)), [])

    def test_raw_pacing_includes_swaps_and_never_bridges_missing_feedback(self):
        score = timeline["raw_flip_pacing"]
        rows = [dict(result="original", flip=10000*i) for i in range(1, 202)]
        rows.append(dict(result="swap", flip=2020501))
        n, failed, dwell = score(rows, 500, 120000000)
        self.assertEqual((n, failed, dwell[9950]), (200, 1, 1))
        rows.extend([dict(result="discarded"), dict(result="original", flip=2050000),
                     dict(result="original", flip=2060000), dict(decision_result="expired"),
                     dict(result="swap", flip=2070500)])
        n, failed, dwell = score(rows, 500, 20000)
        self.assertEqual((n, failed, dwell[10000]), (201, 1, 200))

    def test_count_sustained_alternation_once_and_keep_long_holds(self):
        rows = [dict(result="original", flip=i+1, interval_us=ms*1000)
                for i, ms in enumerate([9, 12, 9, 12, 9, 12, 9, 9, 21, 10])]
        holds, swings, runs = timeline["display_variation"](rows)
        self.assertEqual((max(holds), len(swings), runs), (21000, 9, 1))
        del rows[2]["interval_us"]
        self.assertEqual(timeline["display_variation"](rows)[2], 0)

    def test_silence_needs_every_intermediate_flip_and_the_real_return(self):
        packets = [dict(packet=i, rtp=i*900) for i in range(1, 7)]
        packets.append(dict(packet=7, rtp=10800))
        lines = [f"[fsr-v1] id={i} kind=original seq={i} rtp={i*900} flip={i*10000} result=original"
                 for i in range(1, 7)]
        lines += [f"[fsr-v1] id={6+i} kind=swap anchor=6 seq=7 fifo=1 step={i} period=15000 "
                  f"span={i*15000} pair_us=10000 phase_ppm={1000000+1500000*i} "
                  f"pending_gap={int(i < 3)} gap_us={60000 if i == 3 else 0} "
                  f"result=swap flip={60000+15000*i}" for i in range(1, 4)]
        lines.append("[fsr-v1] id=10 kind=original seq=7 rtp=10800 result=original flip=120000")
        rows, _, _ = timeline["read_trace"](lines)
        timeline["derive"](rows)
        gaps = timeline["packet_gaps"]
        group = tuple(rows[-4:])
        self.assertEqual(list(gaps(rows, packets, 120)), [(7, 60000, group)])
        self.assertEqual(list(timeline["source_gaps"](rows, 120, True)), [(rows[-1], group[:-1])])
        self.assertEqual(timeline["replacement_stats"](rows, packets)[1], 0)
        self.assertEqual([r["interval_error_us"] for r in group], [0]*4)
        self.assertEqual(list(gaps(rows[:-1], packets, 120)), [(7, 60000, None)])
        for index, old, new in [(7, "result=swap", "result=discarded"), (7, "step=2", "step=3"),
                                (6, "pending_gap=1", "pending_gap=0"), (7, "seq=7", "seq=8"),
                                (7, "pair_us=10000", "pair_us=15000"), (7, "span=30000", "span=60000"),
                                (8, "gap_us=60000", "gap_us=45000"), (9, "seq=7", "seq=8")]:
            changed = lines.copy()
            changed[index] = changed[index].replace(old, new)
            broken, _, _ = timeline["read_trace"](changed)
            timeline["derive"](broken)
            self.assertEqual(list(gaps(broken, packets, 120)), [(7, 60000, None)], new)

    def test_replay_retains_missing_arrival_as_sequence_break(self):
        packets = [dict(packet=42, rtp=2**32-900, receive=5000, assembled=6000),
                   dict(packet=43, rtp=0, receive=0, assembled=0),
                   dict(packet=44, rtp=900, receive=25000, assembled=27000)]
        self.assertEqual(timeline["stall_timeline"](packets), ("0 0 1000 42\n1800 20000 22000 44\n", 1))

    def test_fifo_feedback_before_previous_visible(self):
        rows, _, _ = timeline["read_trace"]([
            "[fsr-v1] id=1 kind=original seq=1 rtp=900 flip=10000 result=original",
            "[fsr-v1] id=2 kind=original seq=2 rtp=1800 flip=20000 result=original",
            "[fsr-v1] id=3 kind=swap seq=3 anchor=2 step=1 period=10000 span=10000 fifo=1 visible=0",
            "[fsr-v1] id=4 kind=swap seq=4 anchor=2 step=2 period=15000 span=25000 fifo=1 visible=0 phase_ppm=3500000",
            "[fsr-v1] id=3 result=swap flip=30000",
            "[fsr-v1] id=5 kind=original seq=5 rtp=4950 flip=55000 result=original",
            "[fsr-v1] id=4 result=swap flip=45000",
        ])
        timeline["derive"](rows)
        self.assertEqual([row["interval_error_us"] for row in rows[1:]], [0]*4)
        self.assertEqual(rows[3]["projection_error_us"], 0)
        self.assertEqual(rows[4]["pair"], "recovery")
        # The original was shown 1 ms early. The first prediction
        # compensated that advance but landed 4 ms late. The second
        # interval matches exactly, retaining the entire phase error.
        rows[1]["advance_ticks"] = 90
        rows[2]["flip"] = 35000
        rows[3]["flip"] = 50000
        timeline["derive"](rows)
        self.assertEqual(rows[3]["interval_error_us"], 0)
        self.assertEqual([r["swap_phase_error_us"] for r in rows[2:4]], [4000, 4000])

    def test_inserted_flip_splits_motion_but_keeps_the_original_source_gap(self):
        originals = [f"[fsr-v1] id={i} kind=original seq={i} rtp={i*900} flip={i*10000} result=original"
                     for i in range(1, 7)]
        real = "[fsr-v1] id=8 kind=original seq=7 rtp=7200 flip=80000 result=original"
        insert = ("[fsr-v1] id=7 kind=swap anchor=6 seq=7 fifo=1 step=1 period=10000 "
                  "span=10000 gap_us=20000 result=swap flip=70000")
        for middle in [[], [insert], [insert.replace("result=swap", "result=discarded")]]:
            rows, _, _ = timeline["read_trace"](originals + middle + [real])
            timeline["derive"](rows)
            [(end, mid)] = timeline["source_gaps"](rows, 120)
            self.assertEqual(end["source_pair_us"], 20000)
            self.assertEqual(timeline["replacement_stats"](rows, [])[1], 0)
            if middle == [insert]:
                self.assertEqual(mid["id"], 7)
                self.assertEqual((mid["interval_error_us"], end["interval_error_us"]), (0, 0))
                self.assertEqual(end["motion_us"], 10000)
            else:
                self.assertIsNone(mid)

    def test_replacement_cost_tracks_confirmed_flips_and_exact_packet_receipts(self):
        rows = [{"id": 1, "result": "original", "flip": 1000}]
        for i, outcome in enumerate(("swap", "swap", "timeout"), 2):
            rows.append(dict(id=i, result=outcome, flip=i*1000, seq=0, step=i-1,
                             gpu_deadline=i*1000-300, render_est=200))
        packets = [dict(packet=0, preceding_id=i, assembled=t, action="superseded")
                   for i, t in [(2, 1500), (3, 2501), (4, 3400), (5, 4500)]]
        packets.append(dict(packets[0], packet=1, assembled=1501))
        self.assertEqual(timeline["replacement_stats"](rows, packets), (3, 2, 1, 2, 1))

    def test_swap_and_return_direction_ignore_unconfirmed_attempts(self):
        rows, _, settings = timeline["read_trace"]([
            "[fsr-v1] id=1 kind=original seq=1 rtp=900 flip=10000 result=original",
            "[fsr-v1] id=1 motion_start=11200 motion_cutoff=14700",
            "[fsr-v1] id=2 kind=swap seq=2 anchor=1 step=1 staged=1 fifo=1 period=10000 result=swap flip=21500",
            "[fsr-v1] id=3 kind=swap decision_result=expired",
            "[fsr-v1] id=4 kind=original seq=3 rtp=2700 flip=30000 result=original",
            "[fsr-v1] id=5 kind=swap seq=4 anchor=4 step=1 fifo=1 period=10000 gap_us=20000 result=swap flip=39000",
            "[fsr-v1] id=6 kind=original seq=4 rtp=4500 flip=49000 result=original",
            "[fsr-v1] session=end records=7 lost=0",
        ])
        self.assertEqual(settings["parsed"], settings["records"])
        timeline["derive"](rows)
        self.assertEqual(rows[0]["motion_start"], 11200)
        stats = timeline["swap_timing"](rows, 500)
        self.assertEqual(stats["replacement"], {"into": 1, "into_late": 1, "return": 1, "return_early": 1, "opposite": 1})
        self.assertEqual(stats["gap insertion"], {"into": 1, "into_early": 1, "return": 1})


if __name__ == "__main__":
    unittest.main()
