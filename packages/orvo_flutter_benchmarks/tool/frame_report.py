"""Prints a Markdown table of frame times from the timeline summaries that
test_driver/perf_driver.dart writes
(build/rebuild_<workload>_<lib>.timeline_summary.json).

    python3 tool/frame_report.py [build]

Appends the table to $GITHUB_STEP_SUMMARY when that is set.
"""
import json
import os
import pathlib
import statistics
import sys

build = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else 'build')
TITLES = {
    'all': 'every cell written per frame',
    'one': 'one cell written per frame',
    'burst': '100 separate writes per frame',
}
rows = []
for path in sorted(build.glob('rebuild_*.timeline_summary.json')):
    s = json.loads(path.read_text())
    workload, lib = path.name[len('rebuild_'):-len('.timeline_summary.json')].split('_', 1)
    writes_path = build / 'writes_{}_{}.json'.format(workload, lib)
    writes = json.loads(writes_path.read_text()) if writes_path.exists() else []
    writes_ms = statistics.mean(writes) / 1000 if writes else 0.0
    build_ms = s.get('average_frame_build_time_millis', 0)
    rows.append(
        '| {} | {} | {} | {:.2f} | {:.2f} | {:.2f} | {:.2f} | {:.2f} |'.format(
            TITLES.get(workload, workload),
            lib,
            s.get('frame_count', 0),
            writes_ms,
            build_ms,
            writes_ms + build_ms,
            s.get('90th_percentile_frame_build_time_millis', 0),
            s.get('average_frame_rasterizer_time_millis', 0),
        )
    )
if not rows:
    sys.exit('no timeline summaries in {}'.format(build))
table = '\n'.join(
    [
        '## Frame times, 1000 cells (profile)',
        '',
        'Writes: the update call and the microtasks it queued, before each '
        'frame. Build: the frame build on the UI thread.',
        '',
        '| Workload | Library | Frames | Writes avg (ms) | Build avg (ms) '
        '| Writes + build (ms) | Build p90 (ms) | Raster avg (ms) |',
        '|---|---|---|---|---|---|---|---|',
        *rows,
        '',
    ]
)
print(table)
summary = os.environ.get('GITHUB_STEP_SUMMARY')
if summary:
    with open(summary, 'a') as f:
        f.write(table + '\n')
