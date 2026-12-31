"""Builds the public benchmark page from the runs of benchmark.yml.

Usage: benchmark_report.py RUNS_DIR OUT_DIR

RUNS_DIR/run-<n>/ holds one run's output of packages/orvo_flutter_benchmarks
(rebuild_<workload>_<library>.timeline_summary.json and
writes_<workload>_<library>.json). Writes OUT_DIR/README.md and
OUT_DIR/latest.json. A missing result is an error: no page is better than a
page with a hole. Design: specs/001-public-benchmark.
"""
import datetime
import json
import os
import pathlib
import platform
import re
import statistics
import subprocess
import sys

WORKLOADS = {
    'burst': '100 separate writes per frame',
    'one': 'One cell written per frame',
    'all': 'Every cell written per frame',
}
LIBRARIES = {
    'orvo': 'orvo (a `state` per cell)',
    'riverpodNotifier': 'riverpod (a `Notifier` per cell)',
    'bloc': 'bloc (one `Cubit` with the list, `BlocSelector`)',
    'blocPerCell': 'bloc (a `Cubit` per cell, `BlocBuilder`)',
}


def collect(runs):
    """workload -> library -> median, min, max and every run, in ms."""
    if not runs:
        sys.exit('no runs')
    results = {}
    for workload in WORKLOADS:
        for lib in LIBRARIES:
            totals, frames = [], []
            for run in runs:
                name = f'{workload}_{lib}'
                summary = json.loads(
                    (run / f'rebuild_{name}.timeline_summary.json').read_text())
                writes = json.loads((run / f'writes_{name}.json').read_text())
                if not summary['frame_count'] or not writes:
                    sys.exit(f'{run.name}: no frames for {name}')
                totals.append(statistics.mean(writes) / 1000
                              + summary['average_frame_build_time_millis'])
                frames.append(summary['frame_count'])
            results.setdefault(workload, {})[lib] = {
                'median': round(statistics.median(totals), 3),
                'min': round(min(totals), 3),
                'max': round(max(totals), 3),
                'runs': [round(t, 3) for t in totals],
                'frames': frames,
            }
    return results


def rows(cells):
    """(library, cell, comparison with orvo), fastest first."""
    orvo = cells['orvo']

    def note(lib, cell):
        if lib == 'orvo':
            return '1×'
        apart = cell['min'] > orvo['max'] or cell['max'] < orvo['min']
        if len(cell['runs']) < 2 or not apart:
            return 'no clear difference'
        return f"{cell['median'] / orvo['median']:.2f}×"

    return [(lib, cell, note(lib, cell)) for lib, cell in
            sorted(cells.items(), key=lambda item: item[1]['median'])]


def locked(lock, package):
    match = re.search(
        rf'^  {package}:\n(?:    .*\n)*?    version: "([^"]+)"', lock, re.M)
    return match[1] if match else sys.exit(f'{package} is not in pubspec.lock')


def page(data):
    repo = f"https://github.com/{data['repository']}"
    versions = data['versions']
    out = [
        '# orvo, bloc and riverpod: frame cost',
        '',
        'The same Flutter app, written with each library and measured on '
        "GitHub's machine. This page is written by the "
        f"[`benchmark` workflow]({repo}/actions/workflows/benchmark.yml), "
        'not by hand.',
        '',
        f"- **Measured:** {data['date']}, {data['run_count']} runs, "
        f"[this run]({data['run_url']}), commit "
        f"[`{data['commit'][:7]}`]({repo}/tree/{data['commit']})",
        f"- **Versions:** orvo {versions['orvo']}, flutter_riverpod "
        f"{versions['flutter_riverpod']}, flutter_bloc "
        f"{versions['flutter_bloc']}, Flutter {data['flutter']}",
        f"- **Machine:** {data['machine']}, Linux desktop, profile mode",
        '',
        '1000 cells each show their own value. The time is what one frame '
        'costs on the UI thread: the writes, then the frame build. Lower is '
        'better, and the fastest is first.',
    ]
    for workload, title in WORKLOADS.items():
        out += ['', f'## {title}', '',
                '| Library | Median | Slowest and fastest run | Against orvo |',
                '|---|---|---|---|']
        for lib, cell, note in rows(data['results'][workload]):
            out.append(f"| {LIBRARIES[lib]} | {cell['median']:.2f} ms "
                       f"| {cell['max']:.2f} and {cell['min']:.2f} ms "
                       f'| {note} |')
    out += [
        '',
        '## How to read it',
        '',
        '- "2×" means twice the time of orvo. "No clear difference" means '
        'that the runs of the two overlap.',
        '- Every run is a new process, and the order of the libraries changes '
        'from run to run.',
        '- bloc is measured in two ways. One `Cubit` with the whole list '
        'copies it on every change and runs every `BlocSelector`; a `Cubit` '
        'per cell does not.',
        '- After each measurement the test checks that the screen shows the '
        'right values.',
        '',
        '## Limits',
        '',
        "- The benchmark is written by orvo's author. That is why the code, "
        'the raw results and the workflow are public.',
        '- It runs on a shared Linux machine, not a phone. Compare the '
        'libraries within one table, not the milliseconds with your device '
        'or with another date.',
        '- It measures many small updates on one screen. In most apps the '
        'layout and the network cost far more than the state library.',
        '',
        '## Run it yourself',
        '',
        'Fork the repository, open **Actions**, choose **benchmark** and '
        'press **Run workflow**. The result appears in the `benchmark-results` '
        'branch of your fork.',
        '',
        f"- [The app]({repo}/blob/{data['commit']}/packages/"
        'orvo_flutter_benchmarks/lib/main.dart). If a library can be written '
        'better, a pull request is welcome.',
        '- The method is the one in '
        "[Flutter's documentation](https://docs.flutter.dev/cookbook/testing/"
        'integration/profiling): an integration test with `traceAction`, in '
        'profile mode.',
        '- [`latest.json`](latest.json) has every run of this measurement, '
        'and [`runs/`](runs) the earlier ones.',
        '',
    ]
    return '\n'.join(out)


def machine():
    cpuinfo = pathlib.Path('/proc/cpuinfo')
    match = cpuinfo.exists() and re.search(
        r'^model name\s*: (.+)$', cpuinfo.read_text(), re.M)
    name = match[1].strip() if match else platform.machine()
    return f'{name} ({os.cpu_count()} cores)'


def main():
    runs_dir, out_dir = map(pathlib.Path, sys.argv[1:3])
    runs = sorted(runs_dir.glob('run-*'))
    env = os.environ
    lock = pathlib.Path('pubspec.lock').read_text()
    pubspec = pathlib.Path('packages/orvo/pubspec.yaml').read_text()
    repository = env.get('GITHUB_REPOSITORY', 'abdullahtas0/orvo')
    flutter = json.loads(subprocess.run(
        ['flutter', '--version', '--machine'],
        check=True, capture_output=True, text=True).stdout)
    data = {
        'date': datetime.datetime.now(datetime.timezone.utc).date().isoformat(),
        'commit': subprocess.run(
            ['git', 'rev-parse', 'HEAD'],
            check=True, capture_output=True, text=True).stdout.strip(),
        'repository': repository,
        'run_url': f'https://github.com/{repository}/actions/runs/'
                   f"{env.get('GITHUB_RUN_ID', '')}",
        'run_count': len(runs),
        'machine': machine(),
        'flutter': flutter['frameworkVersion'],
        'versions': {
            'orvo': re.search(r'^version: (\S+)', pubspec, re.M)[1],
            'flutter_riverpod': locked(lock, 'flutter_riverpod'),
            'flutter_bloc': locked(lock, 'flutter_bloc'),
        },
        'results': collect(runs),
    }
    out_dir.mkdir(parents=True, exist_ok=True)
    text = page(data)
    (out_dir / 'README.md').write_text(text)
    (out_dir / 'latest.json').write_text(json.dumps(data, indent=2) + '\n')
    print(text)


if __name__ == '__main__':
    main()
