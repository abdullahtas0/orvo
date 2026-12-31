"""The Flutter frame costs in the README and on the benchmark page (orvo,
bloc, riverpod and Flutter alone; RESULTS round 16).

    python3 tool/frame_chart.py REPORT.json

REPORT.json is a result of the public benchmark: latest.json or a file of
runs/ on the benchmark-results branch, for example

    git show origin/benchmark-results:latest.json > /tmp/report.json

Writes, under packages/orvo:

- benchmark/latest/frames.json                     the numbers used
- benchmark/latest/flutter.md                      the table in both pages
- doc/benchmarks/flutter-{light,dark}.{svg,png}    the chart

Then run tool/bench_page.py and packages/orvo/tool/gen_docs.py.
"""
import json
import pathlib
import sys

from bench_page import PKG, THEMES, render_png, svg

sys.path.insert(0, str(PKG.parents[1] / '.github' / 'scripts'))
from benchmark_report import LIBRARIES, WORKLOADS, rows  # noqa: E402

# In the order of the chart and the table: (key, label in the chart).
LIBS = [
    ('plain', 'Flutter alone'),
    ('orvo', 'orvo'),
    ('blocPerCell', 'bloc, cells'),
    ('riverpodNotifier', 'riverpod'),
    ('bloc', 'bloc, one list'),
]


def frames(report):
    """The part of a report that the pages show."""
    results = {}
    for workload, cells in report['results'].items():
        results[workload] = {
            lib: {'frame_ms': round(cell['median'], 2), 'added': over,
                  'against_orvo': note}
            for lib, cell, over, note in rows(cells)}
    keys = ['date', 'machine', 'flutter', 'versions', 'run_count', 'run_url']
    return {**{key: report[key] for key in keys}, 'results': results}


def source(data):
    v = data['versions']
    return (f"{data['machine']}, Linux desktop, profile mode, Flutter "
            f"{data['flutter']}, orvo {v['orvo']}, flutter_bloc "
            f"{v['flutter_bloc']}, flutter_riverpod {v['flutter_riverpod']}, "
            f"median of {data['run_count']} runs, {data['date']}")


def table(data):
    out = ['| Time per frame | ' + ' | '.join(WORKLOADS.values()) + ' |',
           '|---|' + '---|' * len(WORKLOADS)]
    for lib, _ in LIBS:
        cells = []
        for workload in WORKLOADS:
            cell = data['results'][workload][lib]
            text = f"{cell['frame_ms']:.2f} ms"
            if lib != 'plain':
                text += f"<br><sub>{cell['added']}</sub>"
            cells.append(text)
        out.append(f'| {LIBRARIES[lib]} | ' + ' | '.join(cells) + ' |')
    out += ['', '<sub>Small: the time added to Flutter alone, compared within each '
            'run, then the median. It can differ from the difference of the '
            'two medians shown. '
            f"{source(data)} ([run]({data['run_url']})).</sub>", '']
    return '\n'.join(out)


def main():
    data = frames(json.loads(pathlib.Path(sys.argv[1]).read_text()))
    latest = PKG / 'benchmark' / 'latest'
    (latest / 'frames.json').write_text(json.dumps(data, indent=2) + '\n')
    (latest / 'flutter.md').write_text(table(data))

    panels = [
        (title, 'writes + frame build', [
            (label, data['results'][workload][lib]['frame_ms'],
             f"{data['results'][workload][lib]['frame_ms']:.2f} ms")
            for lib, label in LIBS])
        for workload, title in WORKLOADS.items()
    ]
    charts = PKG / 'doc' / 'benchmarks'
    for theme in THEMES:
        text = svg(
            theme, panels,
            f"1000 cells · median of {data['run_count']} runs · "
            f"{data['machine']} · {data['date']}",
            title='Time per frame: Flutter alone, orvo, bloc, riverpod',
            footnote='Lower is better. "bloc, cells": a Cubit per cell. "bloc, one list": one Cubit '
                     'with the list. Method: packages/orvo/benchmark/RESULTS.md, round 16.',
        )
        path = charts / f'flutter-{theme}.svg'
        path.write_text(text)
        height = int(text.split('height="', 1)[1].split('"', 1)[0])
        render_png(path, charts / f'flutter-{theme}.png', 1200, height)
    print('wrote benchmark/latest/{frames.json,flutter.md}, doc/benchmarks/flutter-*')


if __name__ == '__main__':
    main()
