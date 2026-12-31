"""The behavior part of the public benchmark page (benchmark_report.py).

Reads the output of benchmark.yml's behavior job:

- feed.jsonl           test/torture_test.dart, from the JSON test reporter
- feed_code.json       the size of each implementation and what is by hand
- checks_release.json, checks_debug.json    bin/correctness.dart

A failed scenario is a result and is shown, whoever fails it. A missing one is
an error. Design: specs/002-correct-by-default.
"""
import json
import re
import sys

NAME = re.compile(r'^(\w+): the story feed (.+)$')


def feed(lines):
    """scenario -> library -> passed, from the JSON test reporter. None: it
    was skipped or did not finish."""
    started, results = {}, {}
    for event in map(json.loads, lines):
        if event['type'] == 'testStart':
            match = NAME.match(event['test']['name'])
            if match:
                started[event['test']['id']] = match
                results.setdefault(match[2], {})[match[1]] = None
        elif event['type'] == 'testDone' and not event['skipped']:
            match = started.get(event['testID'])
            if match:
                results[match[2]][match[1]] = event['result'] == 'success'
    return results


def collect(root):
    def load(name):
        return json.loads((root / name).read_text())

    code = load('feed_code.json')
    libraries = code['libraries']
    passed = feed((root / 'feed.jsonl').read_text().splitlines())
    if not passed:
        sys.exit('No scenario ran')
    for scenario, results in passed.items():
        ran = {lib for lib, result in results.items() if result is not None}
        if ran != set(libraries):
            sys.exit(f'{scenario}: results of {sorted(ran)} only')
    for scenario, notes in code['byHand'].items():
        if scenario not in passed or not set(notes) <= set(libraries):
            sys.exit(f'byHand names an unknown scenario or library: {scenario}')
    release, debug = load('checks_release.json'), load('checks_debug.json')
    if (release['libraries'] != debug['libraries']
            or list(release['checks']) != list(debug['checks'])):
        sys.exit('The debug and release checks are not the same')
    return {
        'libraries': libraries,
        'scenarios': {
            scenario: {lib: {'passed': results[lib],
                             'by_hand': code['byHand'].get(scenario, {}).get(lib)}
                       for lib in libraries}
            for scenario, results in passed.items()},
        'checks': {'release': release, 'debug': debug},
    }


def cell(text):
    return ' '.join(text.split()).replace('|', '\\|')


def table(head, rows):
    return ['| ' + ' | '.join(row) + ' |'
            for row in [head, ['---'] * len(head), *rows]]


def section(data):
    libraries, scenarios = data['libraries'], data['scenarios']
    release, debug = data['checks']['release'], data['checks']['debug']

    def packages(names):
        listed = ', '.join(f'`{name}`' for name in names)
        return f'{len(names)} ({listed})' if names else 'none'

    def outcome(result):
        mark = '✅' if result['passed'] else '❌'
        by_hand = result['by_hand']
        return f'{mark} by hand: {cell(by_hand)}' if by_hand else mark

    def check(name, lib):
        shipped = cell(release['checks'][name][lib])
        in_debug = cell(debug['checks'][name][lib])
        return (shipped if shipped == in_debug
                else f'{shipped}<br>debug: {in_debug}')

    return [
        '## One feature, three libraries',
        '',
        'A story feed with search, infinite scroll, likes, offline use and '
        'restoration, written with each library and checked by the same test.',
        '',
        *table(['Library', 'Scenarios passed', 'Lines', 'Types written',
                'Extra packages'],
               [[lib,
                 f"{sum(s[lib]['passed'] for s in scenarios.values())} of "
                 f'{len(scenarios)}',
                 str(code['lines']), str(code['types']),
                 packages(code['packages'])]
                for lib, code in libraries.items()]),
        '',
        *table(['Scenario', *libraries],
               [[cell(name[0].upper() + name[1:]),
                 *(outcome(results[lib]) for lib in libraries)]
                for name, results in scenarios.items()]),
        '',
        '**By hand** is not a failure: the feature works, but this '
        'implementation contains the code for it instead of calling the '
        'library or a package.',
        '',
        '## The reactive core',
        '',
        'What the libraries do in the hard cases, in a release build. A '
        'second line shows a debug build that behaves differently. bloc is '
        'not here: it has no derived values to check.',
        '',
        *table(['Check', *release['libraries']],
               [[cell(name), *(check(name, lib) for lib in release['libraries'])]
                for name in release['checks']]),
    ]
