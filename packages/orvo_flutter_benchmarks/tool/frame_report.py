"""Prints a Markdown table of frame times from the timeline summaries that
test_driver/perf_driver.dart writes (build/rebuild_<lib>.timeline_summary.json).

    python3 tool/frame_report.py [build]

Appends the table to $GITHUB_STEP_SUMMARY when that is set.
"""
import json
import os
import pathlib
import sys

build = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else 'build')
rows = []
for path in sorted(build.glob('rebuild_*.timeline_summary.json')):
    s = json.loads(path.read_text())
    lib = path.name[len('rebuild_'):-len('.timeline_summary.json')]
    rows.append(
        '| {} | {} | {:.2f} | {:.2f} | {:.2f} | {:.2f} |'.format(
            lib,
            s.get('frame_count', 0),
            s.get('average_frame_build_time_millis', 0),
            s.get('90th_percentile_frame_build_time_millis', 0),
            s.get('average_frame_rasterizer_time_millis', 0),
            s.get('90th_percentile_frame_rasterizer_time_millis', 0),
        )
    )
if not rows:
    sys.exit('no timeline summaries in {}'.format(build))
table = '\n'.join(
    [
        '## Frame times, 1000 cells updated per frame (profile)',
        '',
        '| Library | Frames | Build avg (ms) | Build p90 (ms) '
        '| Raster avg (ms) | Raster p90 (ms) |',
        '|---|---|---|---|---|---|',
        *rows,
        '',
    ]
)
print(table)
summary = os.environ.get('GITHUB_STEP_SUMMARY')
if summary:
    with open(summary, 'a') as f:
        f.write(table + '\n')
