"""Synthetic parser/threshold tests. These fixtures are NOT device data."""

import argparse
import unittest

from foryou_frame_gate import check_budget, compare_budget, load_capture, summarize


def capture(*, count=120, build=1_000, raster=2_000, gap=8_333, seconds=1):
    start = [f'I/flutter: FORYOU_PERF_BEGIN,fixture,{seconds}\n']
    rows = [f'{i},{i * gap},{build},{raster},{build + raster}' for i in range(count)]
    batches = [
        'I/flutter: FORYOU_FRAME,' + ';'.join(rows[i : i + 32]) + '\n'
        for i in range(0, count, 32)
    ]
    return start + batches + [f'I/flutter: FORYOU_PERF_END,fixture,{count}\n']


def args(mode, **kwargs):
    return argparse.Namespace(
        **dict(
            dict(mode=mode, refresh=120, min_frames=100, max_idle_frames=2,
                 expected_fps=None),
            **kwargs,
        ),
    )


class FrameGateTest(unittest.TestCase):
    def test_pipelined_total_span_is_reported_but_not_double_charged(self):
        sample = load_capture(capture(build=6_000, raster=6_000))
        summary = summarize(sample, 120)
        self.assertEqual(summary['distribution']['total'], [12.0] * 4)
        self.assertEqual(summary['over_pct'], 0)
        self.assertEqual(check_budget(sample, summary, args('active')), [])

    def test_active_cadence_detects_missing_frames(self):
        sample = load_capture(capture(count=60, gap=16_666))
        summary = summarize(sample, 120)
        self.assertTrue(check_budget(sample, summary, args('active', min_frames=2)))
        self.assertEqual(check_budget(sample, summary, args('workload', min_frames=2)), [])

    def test_idle_requires_observation_window_and_complete_markers(self):
        empty = load_capture(capture(count=0, seconds=35))
        self.assertEqual(check_budget(empty, summarize(empty, 120), args('idle')), [])
        ticking = load_capture(capture(count=3, seconds=35))
        self.assertTrue(check_budget(ticking, summarize(ticking, 120), args('idle')))
        self.assertRaises(ValueError, load_capture, [])
        self.assertRaises(ValueError, load_capture, capture()[:-1])

    def test_log_loss_and_duplicate_batch_are_not_valid_measurements(self):
        lines = capture()
        self.assertRaises(ValueError, load_capture, lines[:2] + lines[3:])
        self.assertRaises(ValueError, load_capture, lines[:2] + lines[1:])

    def test_baseline_flags_relative_regression(self):
        before = summarize(load_capture(capture(raster=2_000)), 120)
        after = summarize(load_capture(capture(raster=2_600)), 120)
        self.assertEqual(compare_budget(before, before), [])
        self.assertIn('raster p95 regressed by > max(0.5 ms, 15%)',
                      compare_budget(after, before))


if __name__ == '__main__':
    unittest.main()
