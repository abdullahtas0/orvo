#!/usr/bin/env python3
"""Gives the same features to a coding agent for orvo, riverpod and bloc, and
checks the code it writes with checks it never sees.

    python3 agents/run.py OUT --runs 5
    python3 agents/run.py OUT --references   # grade our own solutions
    python3 agents/run.py OUT --grade        # check the stored code again
    python3 agents/run.py OUT --report       # only write OUT/README.md

It runs by hand: a model costs money or has a limit. Every run gets a new
project, an empty home directory (no instructions or login of the person who
runs it) and only `dart analyze` as a command. A run that is already in OUT
is not repeated, so an interrupted measurement goes on where it stopped. When
the service reports a usage limit, no further run starts, and the script ends
with exit code 75 and the time to wait: start it again after that.
"""
import argparse
import collections
import concurrent.futures
import json
import os
import pathlib
import random
import re
import shutil
import statistics
import subprocess
import sys
import threading
import time

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parents[2]
TASKS = ['search', 'pay', 'like', 'outbox']
PACKAGES = {
    'orvo': {'orvo': '1.13.0'},
    'riverpod': {'riverpod': '3.5.0'},
    'bloc': {
        'bloc': '9.2.3',
        'bloc_concurrency': '0.3.2',
        'hydrated_bloc': '11.0.2',
        'stream_transform': '2.1.2',
    },
}
# name -> library, and whether the project has the library's llms-full.txt
SETUPS = {
    'orvo + docs': ('orvo', True),
    'orvo': ('orvo', False),
    'riverpod': ('riverpod', False),
    'bloc': ('bloc', False),
}
TIMEOUT = 15 * 60
# The last rule that matches wins.
CONFIG = {
    '$schema': 'https://opencode.ai/config.json',
    'permission': {
        'read': {'*': 'allow', '*.dart_tool*': 'deny'},
        'edit': 'allow',
        'bash': {'*': 'deny', 'dart analyze*': 'allow'},
        'external_directory': 'deny',
        'webfetch': 'deny',
        'websearch': 'deny',
        'question': 'deny',
        'task': 'deny',
    },
}
MAIN = '''import 'dart:convert';

import 'package:app/feature.dart';
import 'package:flutter_test/flutter_test.dart' show test;

import 'check.dart';
import 'checks.dart';

void main() {
  test('checks', () async {
    final results = await runChecks(checks(createFeature));
    // ignore: avoid_print
    print('RESULTS ${jsonEncode(results)}');
  }, timeout: .none);
}
'''
grading = threading.Lock()
limit = {}  # 'until': the time the service told us to wait for


def prompt(task, library, docs):
    create = '(ChatApi api, DeviceStore store)' if task == 'outbox' else (
        f'({task.capitalize()}Api api)')
    others = [p for p in PACKAGES[library] if p != library]
    return '\n'.join([
        (HERE / 'tasks' / task / 'PROMPT.md').read_text().strip(),
        '',
        'The interfaces are in `lib/spec.dart`; do not change that file. '
        f'Write `lib/feature.dart` with the function '
        f'`{task.capitalize()}Feature createFeature{create}`, which returns '
        'your implementation.',
        '',
        f'Manage the state with the Dart package `{library}`, which is '
        'installed'
        + (f' (so are {", ".join(f"`{o}`" for o in others)})' if others else '')
        + '. The project is a Flutter app; this file has no widgets.'
        + (' The documentation of the package is in `llms-full.txt`: read what '
           'you need from it before you write code.' if docs else ''),
        '',
        'The only command you can run is `dart analyze`. Finish when it finds '
        'no errors and the feature does everything described above.',
    ])


def dart_sdk():
    flutter = pathlib.Path(shutil.which('flutter')).resolve().parent
    return flutter / 'cache' / 'dart-sdk' / 'bin'


def template(work, library):
    """A project with the packages resolved, to copy for every run."""
    path = work / 'templates' / library
    if (path / '.dart_tool' / 'package_config.json').exists():
        return path
    (path / 'lib').mkdir(parents=True, exist_ok=True)
    (path / 'pubspec.yaml').write_text(
        'name: app\npublish_to: none\nenvironment:\n  sdk: ^3.12.0\n'
        'dependencies:\n  flutter:\n    sdk: flutter\n'
        + ''.join(f'  {n}: {v}\n' for n, v in PACKAGES[library].items())
        + 'dev_dependencies:\n  flutter_test:\n    sdk: flutter\n')
    # The packages are not taken from the usual cache: its path has the name
    # of the user in it, and errors of the analyzer can show paths.
    subprocess.run(['flutter', 'pub', 'get'], cwd=path, check=True,
                   stdout=subprocess.DEVNULL,
                   env={**os.environ, 'PUB_CACHE': str(work / 'pub-cache')})
    return path


def project(work, name, task, library, docs):
    path = work / 'runs' / name / 'app'
    shutil.rmtree(path.parent, ignore_errors=True)
    shutil.copytree(template(work, library), path)
    shutil.copy(HERE / 'tasks' / task / 'spec.dart', path / 'lib')
    if docs:
        shutil.copy(REPO / 'llms-full.txt', path)
    (path / 'opencode.json').write_text(json.dumps(CONFIG, indent=2))
    return path


def ask(path, model, text):
    """Lets the agent work in [path]; returns what it did."""
    home = path.parent / 'home'
    home.mkdir(exist_ok=True)
    path_env = [dart_sdk(), pathlib.Path(shutil.which('opencode')).parent,
                '/usr/bin', '/bin']
    log = path.parent / 'events.jsonl'
    start = time.time()
    timed_out = False
    with log.open('w') as out:
        process = subprocess.Popen(
            ['opencode', 'run', '--standalone', '--auto', '--format', 'json',
             '-m', model, text],
            cwd=path, stdout=out, stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL, start_new_session=True,
            env={'PATH': ':'.join(map(str, path_env)), 'HOME': str(home),
                 'PWD': str(path), 'TERM': 'dumb', 'LANG': 'en_US.UTF-8'})
        try:
            process.wait(TIMEOUT)
        except subprocess.TimeoutExpired:
            timed_out = True
            os.killpg(process.pid, 9)
            process.wait()
    shutil.rmtree(home, ignore_errors=True)
    done = {'seconds': round(time.time() - start), 'timedOut': timed_out,
            'steps': 0, 'input': 0, 'output': 0, 'cost': 0, 'errors': []}
    finished = False
    for line in log.read_text().splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        part = event.get('part') or {}
        if event.get('type') == 'step_finish':
            tokens = part.get('tokens') or {}
            done['steps'] += 1
            done['input'] += (tokens.get('input') or 0) + (
                (tokens.get('cache') or {}).get('read') or 0)
            done['output'] += (tokens.get('output') or 0) + (
                tokens.get('reasoning') or 0)
            done['cost'] += part.get('cost') or 0
            finished = part.get('reason') == 'stop'
        elif event.get('type') == 'error':
            error = event.get('error') or {}
            done['errors'].append(json.dumps(error)[:500])
            if '"status": 429' in json.dumps(error):
                wait = re.search(r'"retryAfterMs": (\d+)', json.dumps(error))
                seconds = int(wait[1]) / 1000 if wait else 3600
                limit['until'] = max(limit.get('until', 0),
                                     time.time() + seconds)
    # The service failed, not the agent: such a run says nothing.
    done['broken'] = not finished and not timed_out
    return done


def code_of(path):
    return {str(f.relative_to(path / 'lib')): f.read_text()
            for f in sorted((path / 'lib').rglob('*.dart'))
            if f.name != 'spec.dart'}


def grade(work, name, task, library, code):
    """Runs the checks on [code] in a new project."""
    if 'feature.dart' not in code:
        return {'problem': 'no feature.dart', 'checks': {}}
    path = project(work, f'{name}-grade', task, library, False)
    for file, text in code.items():
        (path / 'lib' / file).parent.mkdir(parents=True, exist_ok=True)
        (path / 'lib' / file).write_text(text)
    check = path / 'test'
    check.mkdir()
    shutil.copy(HERE / 'check.dart', check)
    checks = (HERE / 'tasks' / task / 'checks.dart').read_text()
    (check / 'checks.dart').write_text(
        checks.replace("'../../check.dart'", "'check.dart'")
        .replace("'spec.dart'", "'package:app/spec.dart'"))
    (check / 'main_test.dart').write_text(MAIN)
    # One at a time: the checks wait for real timers.
    with grading:
        try:
            run = subprocess.run(
                ['flutter', 'test', '--no-pub', 'test/main_test.dart'],
                cwd=path, capture_output=True, text=True, timeout=240,
                env={**os.environ, 'PUB_CACHE': str(work / 'pub-cache')})
            output = run.stdout + run.stderr
        except subprocess.TimeoutExpired:
            output = 'the checks did not finish'
    shutil.rmtree(path.parent, ignore_errors=True)
    found = re.search(r'^RESULTS (.*)$', output, re.M)
    if not found:
        return {'problem': 'does not run: ' + output.strip()[:800],
                'checks': {}}
    used = any(re.search(rf"package:({'|'.join(PACKAGES[library])})/", text)
               for text in code.values())
    return {'problem': None if used else f'does not use {library}',
            'checks': json.loads(found.group(1))}


def passed(run):
    return not run['problem'] and bool(run['checks']) and not any(
        run['checks'].values())


def one(args, task, setup, number):
    library, docs = SETUPS[setup]
    name = f'{task}-{setup.replace(" + ", "-")}-{number}'
    file = args.out / 'runs' / f'{name}.json'
    if file.exists():
        return
    text = prompt(task, library, docs)
    for attempt in range(4):
        if limit:
            return
        path = project(args.work, name, task, library, docs)
        agent = ask(path, args.model, text)
        if not agent['broken']:
            break
        if limit:
            return
        print(f'{name}: no answer, attempt {attempt + 1}: '
              f'{agent["errors"][:1]}', flush=True)
        time.sleep(60 * (attempt + 1))
    else:
        return
    code = code_of(path)
    shutil.copy(path.parent / 'events.jsonl',
                args.out / 'events' / f'{name}.jsonl')
    run = {'task': task, 'setup': setup, 'run': number, 'model': args.model,
           'opencode': args.opencode, 'packages': PACKAGES[library],
           'date': time.strftime('%Y-%m-%d'), 'prompt': text, 'agent': agent,
           **grade(args.work, name, task, library, code), 'code': code}
    shutil.rmtree(path.parent, ignore_errors=True)
    file.write_text(json.dumps(run, indent=1))
    failed = [k for k, v in run['checks'].items() if v]
    print(f'{name}: ' + ('passes' if passed(run) else
                         f'{(run["problem"] or "")[:200]} {failed}')
          + f' ({agent["seconds"]} s, {agent["steps"]} steps)', flush=True)


def report(runs):
    count = collections.defaultdict(lambda: [0, 0])
    why = collections.Counter()
    size = collections.Counter()
    for run in runs:
        for key in ((run['setup'], run['task']), (run['setup'], None)):
            count[key][0] += passed(run)
            count[key][1] += 1
        size[run['setup'], run['task']] += 1
        if run['problem']:
            why[run['setup'], run['task'],
                run['problem'].split(':')[0]] += 1
        for check, reason in run['checks'].items():
            if reason:
                why[run['setup'], run['task'], check] += 1
    effort = collections.defaultdict(list)
    for run in runs:
        effort[run['setup']].append(run['agent'])
    def median(setup, key):
        values = [a[key] for a in effort[setup]]
        return round(statistics.median(values)) if values else '–'
    models = sorted({(r['model'], r['opencode']) for r in runs})
    lines = [
        '# Coding agents', '',
        'Runs that pass every hidden check, of all runs.', '',
        '| | ' + ' | '.join(TASKS) + ' | all |',
        '|---|' + '---|' * (len(TASKS) + 1)]
    for setup in SETUPS:
        cells = ['{} of {}'.format(*count[setup, task])
                 for task in [*TASKS, None]]
        lines.append(f'| {setup} | ' + ' | '.join(cells) + ' |')
    lines += ['', 'What it took, the median of the runs:', '',
              '| | steps | tokens read | tokens written |', '|---|---|---|---|']
    lines += [f'| {s} | {median(s, "steps")} | {median(s, "input")} | '
              f'{median(s, "output")} |' for s in SETUPS]
    lines += ['', 'What failed:', '', '| | task | check | runs |',
              '|---|---|---|---|']
    order = list(SETUPS)
    for (setup, task, check), n in sorted(
            why.items(), key=lambda i: (order.index(i[0][0]), i[0][1], -i[1])):
        lines.append(f'| {setup} | {task} | {check} | {n} of '
                     f'{size[setup, task]} |')
    lines += ['', 'Model: ' + ', '.join(f'`{m}` with {o}' for m, o in models)
              + '. Dates: ' + ', '.join(sorted({r['date'] for r in runs}))
              + f'. Runs: {len(runs)}.', '']
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=pathlib.Path)
    parser.add_argument('--runs', type=int, default=5)
    parser.add_argument('--jobs', type=int, default=3)
    parser.add_argument('--model', default='opencode/deepseek-v4.1-flash-free')
    parser.add_argument('--tasks', nargs='+', default=TASKS, choices=TASKS)
    parser.add_argument('--setups', nargs='+', default=list(SETUPS),
                        choices=list(SETUPS))
    parser.add_argument('--work', type=pathlib.Path,
                        default=pathlib.Path('/tmp/orvo-agents'))
    parser.add_argument('--references', action='store_true')
    parser.add_argument('--report', action='store_true')
    parser.add_argument('--grade', action='store_true',
                        help='check the code that is in OUT once more')
    args = parser.parse_args()
    args.out = args.out.resolve()
    for folder in ('runs', 'events'):
        (args.out / folder).mkdir(parents=True, exist_ok=True)
    if args.references:
        wrong = 0
        for library in PACKAGES:
            for task in args.tasks:
                code = (HERE / 'tasks' / task / 'reference' /
                        f'{library}.dart').read_text()
                result = grade(args.work, f'{task}-{library}', task, library,
                               {'feature.dart': code.replace(
                                   "'../spec.dart'", "'spec.dart'")})
                wrong += not passed(result)
                print(task, library,
                      'passes' if passed(result) else result, flush=True)
        sys.exit(wrong and 1)
    if args.grade:
        for file in sorted((args.out / 'runs').glob('*.json')):
            run = json.loads(file.read_text())
            before = run['problem'], run['checks']
            run.update(grade(args.work, file.stem, run['task'],
                             SETUPS[run['setup']][0], run['code']))
            file.write_text(json.dumps(run, indent=1))
            print(file.stem, 'the same' if before == (
                run['problem'], run['checks']) else
                f'was {before}, is {run["problem"], run["checks"]}', flush=True)
    elif not args.report:
        args.opencode = subprocess.run(
            ['opencode', '--version'], capture_output=True,
            text=True).stdout.strip()
        for library in PACKAGES:
            template(args.work, library)
        cells = []
        for number in range(1, args.runs + 1):
            block = [(t, s, number) for t in args.tasks for s in args.setups]
            random.Random(number).shuffle(block)
            cells += block
        with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
            for future in [pool.submit(one, args, *cell) for cell in cells]:
                future.result()
    runs = [json.loads(f.read_text())
            for f in sorted((args.out / 'runs').glob('*.json'))]
    (args.out / 'README.md').write_text(report(runs))
    print(report(runs))
    if limit:
        wait = max(0, round(limit['until'] - time.time()))
        print(f'usage limit: start again in {wait} s', flush=True)
        (args.out / 'wait').write_text(str(wait))
        sys.exit(75)


if __name__ == '__main__':
    main()
