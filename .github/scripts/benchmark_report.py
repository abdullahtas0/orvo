"""Builds the public benchmark page from the runs of benchmark.yml.

Usage: benchmark_report.py RUNS_DIR BEHAVIOR_DIR OUT_DIR

RUNS_DIR/run-<n>/ holds one run's output of packages/orvo_flutter_benchmarks
(builds_ and writes_<workload>_<library>.json, one time per frame, and
rebuild_<workload>_<library>.timeline_summary.json). BEHAVIOR_DIR is described
in behavior_report.py. Writes OUT_DIR/README.md and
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

import behavior_report

WORKLOADS = {
    'burst': '100 separate writes per frame',
    'one': 'One cell written per frame',
    'all': 'Every cell written per frame',
}
LIBRARIES = {
    'plain': 'Flutter alone (a `ValueNotifier` per cell)',
    'orvo': 'orvo (a `state` per cell)',
    'riverpodNotifier': 'riverpod (a `Notifier` per cell)',
    'bloc': 'bloc (one `Cubit` with the list, `BlocSelector`)',
    'blocPerCell': 'bloc (a `Cubit` per cell, `BlocBuilder`)',
}


# A difference counts when one library won every run. By chance that happens
# in fewer than 1 of 100 comparisons from 8 runs on (2 / 2^8).
MIN_RUNS = 8


def collect(runs):
    """workload -> library -> the time of a frame (writes + build), in ms."""
    if not runs:
        sys.exit('no runs')
    results = {}
    for workload in WORKLOADS:
        for lib in LIBRARIES:
            means, p90s, collections = [], [], []
            for run in runs:
                name = f'{workload}_{lib}'
                builds = json.loads((run / f'builds_{name}.json').read_text())
                writes = json.loads((run / f'writes_{name}.json').read_text())
                if not builds or len(builds) != len(writes):
                    sys.exit(f'{run.name}: {len(builds)} frames of '
                             f'{len(writes)} for {name}')
                frames = [(b + w) / 1000 for b, w in zip(builds, writes)]
                means.append(statistics.fmean(frames))
                p90s.append(statistics.quantiles(
                    frames, n=10, method='inclusive')[-1])
                collections.append(json.loads(
                    (run / f'rebuild_{name}.timeline_summary.json')
                    .read_text())['new_gen_gc_count'])
            results.setdefault(workload, {})[lib] = {
                'median': statistics.median(means),
                'min': min(means),
                'max': max(means),
                'p90': statistics.median(p90s),
                'collections': statistics.median(collections),
                'runs': means,
            }
    return results


def rows(cells):
    """(library, cell, cost over plain Flutter, comparison with orvo),
    fastest first. Libraries are compared within each run, so a machine that
    is slow for a whole run does not count against anyone."""
    def over_plain(lib):
        if lib == 'plain':
            return '–'
        extra = statistics.median(
            a - b for a, b in zip(cells[lib]['runs'], cells['plain']['runs']))
        return f'{extra:+.2f} ms'

    def against_orvo(lib):
        if lib == 'orvo':
            return '1×'
        pairs = list(zip(cells[lib]['runs'], cells['orvo']['runs']))
        slower = sum(a > b for a, b in pairs)
        faster = sum(a < b for a, b in pairs)
        won = max(slower, faster)
        count = (f"{'slower' if slower >= faster else 'faster'} "
                 f'in {won} of {len(pairs)}')
        if len(pairs) < MIN_RUNS or won < len(pairs):
            return f'no clear difference ({count})'
        ratio = statistics.median(a / b for a, b in pairs)
        return f'{ratio:.2f}× ({count})'

    return [(lib, cell, over_plain(lib), against_orvo(lib)) for lib, cell in
            sorted(cells.items(), key=lambda item: item[1]['median'])]


def locked(lock, package):
    match = re.search(
        rf'^  {package}:\n(?:    .*\n)*?    version: "([^"]+)"', lock, re.M)
    return match[1] if match else sys.exit(f'{package} is not in pubspec.lock')


def page(data):
    """The page of the workflow's run, or of tool/phone.py when [data] has
    `by_hand`: one device on someone's desk, without the behavior part."""
    repo = f"https://github.com/{data['repository']}"
    versions = data['versions']
    by_hand = data.get('by_hand', False)
    run = '' if by_hand else f"[this run]({data['run_url']}), "
    without_flutter = '' if by_hand else (
        f"; without Flutter, riverpod {versions['riverpod']} and bloc "
        f"{versions['bloc']}")
    if by_hand:
        intro = [
            '# orvo, bloc and riverpod: frame cost on a phone',
            '',
            'The same Flutter app, written with each library and measured on '
            'one phone by hand, with '
            '`packages/orvo_flutter_benchmarks/tool/phone.py`.']
    else:
        intro = [
            '# orvo, bloc and riverpod: behavior, code and frame cost',
            '',
            'The same features, written with each library, then tested and '
            "measured on GitHub's machine. This page is written by the "
            f"[`benchmark` workflow]({repo}/actions/workflows/benchmark.yml), "
            'not by hand.']
    behavior = [] if by_hand else [
        *behavior_report.section(data['behavior']), '']
    out = [
        *intro,
        '',
        f"- **Measured:** {data['date']}, {data['run_count']} runs, "
        f"{run}commit [`{data['commit'][:7]}`]({repo}/tree/{data['commit']})",
        f"- **Versions:** orvo {versions['orvo']}, flutter_riverpod "
        f"{versions['flutter_riverpod']}, flutter_bloc "
        f"{versions['flutter_bloc']}, Flutter {data['flutter']}"
        f'{without_flutter}',
        f"- **Machine:** {data['machine']}, {data['platform']}, profile mode",
        '',
        *behavior,
        '## Frame cost',
        '',
        '1000 cells each show their own value. The time is what one frame '
        'costs on the UI thread: the writes, then the frame build, until the '
        'picture goes to the raster thread. Lower is '
        'better, and the fastest is first.',
    ]
    for workload, title in WORKLOADS.items():
        out += ['', f'### {title}', '',
                '| Library | Frame | Fastest and slowest run | Slow frames (p90) '
                '| Added to Flutter | Against orvo |',
                '|---|---|---|---|---|---|']
        for lib, cell, over, note in rows(data['results'][workload]):
            out.append(f"| {LIBRARIES[lib]} | {cell['median']:.2f} ms "
                       f"| {cell['min']:.2f} to {cell['max']:.2f} ms "
                       f"| {cell['p90']:.2f} ms | {over} | {note} |")
    out += [
        '',
        '## How to read it',
        '',
        '- **Frame:** the mean of 120 frames, then the median of the runs. '
        '**Slow frames:** the time that one frame in ten of a run exceeds '
        '(p90), then the median of the runs.',
        '- **Added to Flutter:** the time on top of the same app without a '
        'package. This is what the library itself costs.',
        '- **Against orvo:** "2×" means twice the time of orvo. A ratio is '
        'given only if the same library was faster in every run, and in at '
        f'least {MIN_RUNS} runs. Otherwise there is no clear difference.',
        '- Every run is a new process. Over 10 runs each library takes every '
        'place in the order twice, and follows every other one twice.',
        '- bloc is measured in two ways. One `Cubit` with the whole list '
        'copies it on every change and runs every `BlocSelector`; a `Cubit` '
        'per cell does not.',
        '- After each measurement the test checks that the screen shows the '
        'right values.',
        '',
        '## Limits',
        '',
        "- The features and the benchmark are written by orvo's author. That "
        'is why the code, '
        'the raw results and the workflow are public.',
        '- It measures many small updates on one screen. In most apps the '
        'layout and the network cost far more than the state library.',
    ]
    if by_hand:
        return '\n'.join([
            *out,
            '- It is one phone. Compare the libraries within one table, not the '
            'milliseconds with another device.',
            '- Between frames the benchmark keeps the UI thread busy. A phone '
            'lowers its clock speed when an app has little to do, and the '
            'library that does the least would get the slowest CPU. In an app '
            'that waits between frames, a frame can take longer than here.',
            ''])
    out += [
        '- It runs on a shared Linux machine, not a phone. Compare the '
        'libraries within one table, not the milliseconds with your device '
        'or with another date.',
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
        f"- [The story feed]({repo}/tree/{data['commit']}/packages/"
        'orvo_benchmarks/lib/torture), [its test]'
        f"({repo}/blob/{data['commit']}/packages/orvo_benchmarks/test/"
        'torture_test.dart) and [the checks of the reactive core]'
        f"({repo}/blob/{data['commit']}/packages/orvo_benchmarks/bin/"
        'correctness.dart).',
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


def versions():
    """Of orvo, from its pubspec, and of the others, from the lock file. Run
    from the root of the repository."""
    lock = pathlib.Path('pubspec.lock').read_text()
    pubspec = pathlib.Path('packages/orvo/pubspec.yaml').read_text()
    return {
        'orvo': re.search(r'^version: (\S+)', pubspec, re.M)[1],
        **{name: locked(lock, name)
           for name in ['flutter_riverpod', 'flutter_bloc', 'riverpod', 'bloc']},
    }


def main():
    runs_dir, behavior_dir, out_dir = map(pathlib.Path, sys.argv[1:4])
    runs = sorted(runs_dir.glob('run-*'))
    env = os.environ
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
        'platform': 'Linux desktop',
        'flutter': flutter['frameworkVersion'],
        'versions': versions(),
        'behavior': behavior_report.collect(behavior_dir),
        'results': collect(runs),
    }
    out_dir.mkdir(parents=True, exist_ok=True)
    text = page(data)
    (out_dir / 'README.md').write_text(text)
    (out_dir / 'latest.json').write_text(json.dumps(data, indent=2) + '\n')
    print(text)


if __name__ == '__main__':
    main()
