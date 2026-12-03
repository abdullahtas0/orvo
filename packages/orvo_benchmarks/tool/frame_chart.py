"""The Flutter widget benchmark chart (orvo, riverpod, bloc, provider,
signals; RESULTS round 8).

    python3 tool/frame_chart.py RUN_DIR [RUN_DIR ...] [--date YYYY-MM-DD]

Each RUN_DIR holds one run's output of orvo_flutter_benchmarks
(build/rebuild_<workload>_<lib>.timeline_summary.json and
build/writes_<workload>_<lib>.json). Every cell is the median of the runs'
averages. Writes benchmark/latest/frames.json and
doc/benchmarks/flutter-{light,dark}.{svg,png}.
"""
import argparse
import datetime
import json
import pathlib
import statistics

from bench_page import PKG, THEMES, render_png, svg

LIBS = ['orvo', 'riverpod', 'bloc', 'provider', 'signals']
WORKLOADS = [
    ('burst', '100 separate writes per frame', 'writes + frame build'),
    ('all', 'Every cell written per frame', 'writes + frame build'),
    ('one', 'One cell written per frame', 'writes + frame build'),
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('runs', nargs='+')
    ap.add_argument('--date', default=datetime.date.today().isoformat())
    ap.add_argument('--machine', default='Apple M1, macOS, profile mode')
    args = ap.parse_args()

    results = {}
    for workload, _, _ in WORKLOADS:
        for lib in LIBS:
            writes, builds = [], []
            for run in args.runs:
                d = pathlib.Path(run)
                summary = json.loads((d / f'rebuild_{workload}_{lib}.timeline_summary.json').read_text())
                builds.append(summary['average_frame_build_time_millis'])
                times = json.loads((d / f'writes_{workload}_{lib}.json').read_text())
                writes.append(statistics.mean(times) / 1000)
            totals = [w + b for w, b in zip(writes, builds)]
            results.setdefault(workload, {})[lib] = {
                'writes_ms': round(statistics.median(writes), 3),
                'build_ms': round(statistics.median(builds), 3),
                'total_ms': round(statistics.median(totals), 3),
                'runs': len(args.runs),
            }

    latest = PKG / 'benchmark' / 'latest'
    (latest / 'frames.json').write_text(json.dumps(
        {'date': args.date, 'machine': args.machine, 'cells': 1000,
         'results': results}, indent=2) + '\n')

    data = [
        (title, note, [(lib, results[w][lib]['total_ms'], f'{results[w][lib]["total_ms"]:.2f} ms') for lib in LIBS])
        for w, title, note in WORKLOADS
    ]
    subtitle = f'1000 cells · median of {len(args.runs)} runs · {args.machine} · {args.date}'
    charts = PKG / 'doc' / 'benchmarks'
    for theme in THEMES:
        text = svg(
            theme, data, subtitle,
            title='In a Flutter app: orvo, riverpod, bloc, provider',
            footnote='Lower is better. Each library written the way its docs model a list. '
                     'Method: packages/orvo/benchmark/RESULTS.md, round 8.',
        )
        path = charts / f'flutter-{theme}.svg'
        path.write_text(text)
        height = int(text.split('height="', 1)[1].split('"', 1)[0])
        render_png(path, charts / f'flutter-{theme}.png', 1200, height)
    print('wrote benchmark/latest/frames.json, doc/benchmarks/flutter-*')


if __name__ == '__main__':
    main()
