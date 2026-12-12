#!/usr/bin/env python3
"""Summarize one ForYou profile capture; never infers device presentation FPS."""

import argparse
import math
import re
import sys
from dataclasses import dataclass
from pathlib import Path


_RECORD = re.compile(r"\b(FORYOU_(?:PERF_BEGIN|FRAME|PERF_END)),(\S+)")


@dataclass(frozen=True)
class Frame:
    number: int
    vsync_us: int
    build_us: int
    raster_us: int
    total_us: int


@dataclass(frozen=True)
class Capture:
    scene: str
    seconds: int
    frames: tuple[Frame, ...]


def load_capture(lines):
    start = end = None
    frames = []
    for line in lines:
        match = _RECORD.search(line)
        if not match:
            continue
        record, payload = match.groups()
        if end:
            raise ValueError('found records after END; use one capture per file')
        if record == 'FORYOU_PERF_BEGIN':
            if start:
                raise ValueError('found repeated BEGIN; use one capture per file')
            scene, seconds = payload.split(',')
            start = scene, int(seconds)
        elif not start:
            raise ValueError('found frame/END without BEGIN')
        elif record == 'FORYOU_PERF_END':
            scene, count = payload.split(',')
            end = scene, int(count)
        else:
            for row in payload.split(';'):
                cells = row.split(',')
                if len(cells) != 5:
                    raise ValueError('expected frame,vsync_us,build_us,raster_us,total_us')
                values = tuple(map(int, cells))
                frame = Frame(*values)
                if min(values) < 0 or frame.total_us < max(
                    frame.build_us, frame.raster_us
                ):
                    raise ValueError('invalid negative or inconsistent frame timing')
                if frames and (
                    frame.number <= frames[-1].number
                    or frame.vsync_us < frames[-1].vsync_us
                ):
                    raise ValueError('unordered or duplicate frame records')
                frames.append(frame)
    if not start or not end:
        raise ValueError('missing BEGIN/END; an empty log is NOT an idle pass')
    scene, seconds = start
    if not scene or seconds <= 0 or end != (scene, len(frames)):
        raise ValueError('invalid marker or count mismatch; log may be truncated')
    return Capture(scene, seconds, tuple(frames))


def _p(values, percentile):
    return sorted(values)[math.ceil(len(values) * percentile / 100) - 1]


def summarize(capture, refresh):
    frames = capture.frames
    budget = 1_000_000 / refresh
    over = [max(frame.build_us, frame.raster_us) > budget for frame in frames]
    streak = longest = 0
    for flag in over:
        streak = streak + 1 if flag else 0
        longest = max(longest, streak)
    values = {
        'build': [frame.build_us for frame in frames],
        'raster': [frame.raster_us for frame in frames],
        'total': [frame.total_us for frame in frames],
        'vsync_gap': [b.vsync_us - a.vsync_us for a, b in zip(frames, frames[1:])],
    }
    return {
        'fps': len(frames) / capture.seconds,
        'over_pct': 100 * sum(over) / len(frames) if frames else None,
        'longest_over': longest,
        'distribution': {
            name: [_p(metric, p) / 1000 for p in (50, 95, 99, 100)]
            for name, metric in values.items()
            if metric
        },
    }


def display(capture, result, refresh, label):
    print(f'{label}: {capture.scene}, {capture.seconds}s, {len(capture.frames)} frames, '
          f'{result["fps"]:.2f} engine frames/s, budget {1000 / refresh:.3f} ms')
    for name, values in result['distribution'].items():
        print(f'  {name:9s} p50 / p95 / p99 / max (ms): '
              + ' / '.join(f'{value:.3f}' for value in values))
    if result['over_pct'] is not None:
        print(f'  build OR raster over budget: {result["over_pct"]:.2f}%'
              f' (longest run: {result["longest_over"]} captured frames)')


def check_budget(capture, result, args):
    if args.mode == 'idle':
        if capture.seconds < 30:
            return ['idle observation must be at least 30 s']
        if len(capture.frames) > args.max_idle_frames:
            return [f'idle emitted > {args.max_idle_frames} engine frames']
        return []
    if len(capture.frames) < args.min_frames:
        return [f'need at least {args.min_frames} frames (not an idle gate)']
    budget_ms = 1000 / args.refresh
    distribution = result['distribution']
    failures = []
    for axis in ('build', 'raster'):
        if distribution[axis][1] > 0.85 * budget_ms:
            failures.append(f'{axis} p95 > 85% of budget')
        if distribution[axis][2] > budget_ms:
            failures.append(f'{axis} p99 > frame budget')
    if result['over_pct'] > 2:
        failures.append('> 2% of frames over build/raster budget')
    if args.mode == 'active':
        if not (0.95 * args.refresh <= result['fps'] <= 1.05 * args.refresh):
            failures.append('engine frame rate outside ±5% of observed display cadence')
        if distribution['vsync_gap'][1] > 1.5 * budget_ms:
            failures.append('vsync gap p95 > 1.5 × frame budget')
    if args.expected_fps is not None and not (
        0.9 * args.expected_fps <= result['fps'] <= 1.1 * args.expected_fps
    ):
        failures.append('engine frame rate outside ±10% of declared weather cadence')
    return failures


def compare_budget(current, baseline):
    failures = []
    for axis in ('build', 'raster'):
        old = baseline['distribution'][axis][1]
        new = current['distribution'][axis][1]
        if new - old > max(0.5, 0.15 * old):
            failures.append(f'{axis} p95 regressed by > max(0.5 ms, 15%)')
    if current['over_pct'] - baseline['over_pct'] > 1:
        failures.append('over-budget rate regressed by > 1 percentage point')
    return failures


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('capture', type=Path, help='one complete profile log')
    parser.add_argument('--refresh', type=float, required=True, help='observed display Hz')
    parser.add_argument('--mode', choices=('active', 'workload', 'idle'), required=True)
    parser.add_argument('--expected-fps', type=float, help='foreground idle weather target only')
    parser.add_argument('--baseline', type=Path, help='matched A/B capture, not used with idle')
    parser.add_argument('--min-frames', type=int, default=300)
    parser.add_argument('--max-idle-frames', type=int, default=2)
    args = parser.parse_args(argv)
    if not math.isfinite(args.refresh) or args.refresh <= 0:
        parser.error('--refresh must be a positive finite number')
    if args.min_frames < 2 or args.max_idle_frames < 0:
        parser.error('need at least two active frames; the idle limit cannot be negative')
    if args.expected_fps is not None and not (
        args.mode == 'workload' and 0 < args.expected_fps <= args.refresh
    ):
        parser.error('--expected-fps belongs to workload mode and cannot exceed display Hz')
    if args.baseline is not None and args.mode == 'idle':
        parser.error('check idle independently; omit --baseline')
    try:
        with args.capture.open(encoding='utf-8', errors='replace') as source:
            capture = load_capture(source)
        summary = summarize(capture, args.refresh)
        display(capture, summary, args.refresh, 'candidate')
        failures = check_budget(capture, summary, args)
        if args.baseline is not None:
            with args.baseline.open(encoding='utf-8', errors='replace') as source:
                baseline = load_capture(source)
            if (baseline.scene, baseline.seconds) != (capture.scene, capture.seconds):
                raise ValueError('baseline must match scene label and capture window')
            if len(baseline.frames) < args.min_frames:
                raise ValueError('baseline has too few frames for a timing comparison')
            previous = summarize(baseline, args.refresh)
            display(baseline, previous, args.refresh, 'baseline')
            if len(capture.frames) >= args.min_frames:
                failures.extend(compare_budget(summary, previous))
    except (OSError, ValueError) as error:
        print(f'INVALID: {error}', file=sys.stderr)
        return 2
    for failure in failures:
        print(f'FAIL: {failure}')
    if not failures:
        print('PASS: capture gate only, not a device presentation or product verdict')
    return int(bool(failures))


if __name__ == '__main__':
    sys.exit(main())
