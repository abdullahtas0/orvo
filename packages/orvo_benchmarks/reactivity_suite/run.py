"""Runs the reactivity suite for every library and writes a report.

  python3 run.py [--rounds N] [--only lib1,lib2] [--out DIR]

Each library is compiled to a native executable once. Then each round runs
every library once, in turn, so that slow periods of the machine fall on
all of them alike. A cell is the median of the rounds. Results: DIR/report.md
and DIR/results.json (every round's time per library and test).
"""
import argparse, json, os, re, statistics, subprocess, sys, time

here = os.path.dirname(os.path.abspath(__file__))
parser = argparse.ArgumentParser()
parser.add_argument('--rounds', type=int, default=5)
parser.add_argument('--only', default='')
parser.add_argument('--out', default=os.path.join(here, 'results'))
args = parser.parse_args()

libs = sorted(d for d in os.listdir(os.path.join(here, 'frameworks'))
              if os.path.isdir(os.path.join(here, 'frameworks', d)))
if args.only:
    libs = [l for l in libs if l in args.only.split(',')]
os.makedirs(args.out, exist_ok=True)
bins = {}
for lib in libs:
    d = os.path.join(here, 'frameworks', lib)
    subprocess.run(['dart', 'pub', 'get'], cwd=d, check=True, capture_output=True)
    exe = os.path.join(args.out, f'bench_{lib}')
    subprocess.run(['dart', 'compile', 'exe', 'main.dart', '-o', exe], cwd=d,
                   check=True, capture_output=True)
    bins[lib] = exe
    print(f'compiled {lib}', file=sys.stderr)

row = re.compile(r'^\| (.+?) \| (.+?) \| (\d+) \|$')
times = {lib: {} for lib in libs}  # lib -> test -> [µs per round]
failed = {lib: set() for lib in libs}
for r in range(args.rounds):
    for lib in libs:
        out = subprocess.run([bins[lib]], capture_output=True, text=True,
                             timeout=1800).stdout
        for line in out.splitlines():
            m = row.match(line.strip())
            if not m:
                continue
            test = m.group(2)
            status = re.search(r' \((\w+)\)$', test)
            if status:
                test = test[:status.start()]
                if status.group(1) != 'success':
                    failed[lib].add(test)
            times[lib].setdefault(test, []).append(int(m.group(3)))
        print(f'round {r + 1}/{args.rounds}: {lib}', file=sys.stderr)

tests = list(times[libs[0]].keys())
med = {lib: {t: statistics.median(v) for t, v in times[lib].items()} for lib in libs}
total = {lib: sum(med[lib].values()) for lib in libs}
ranked = sorted(libs, key=lambda l: total[l])
best = total[ranked[0]]

def fmt(us):
    return f'{us / 1000:.2f} ms' if us >= 1000 else f'{us:.0f} µs'

lines = [f'Median of {args.rounds} rounds, AOT, {time.strftime("%Y-%m-%d")}.', '',
         '| Rank | Library | Total | vs fastest | Failed tests |', '|---|---|---|---|---|']
for i, lib in enumerate(ranked, 1):
    lines.append(f'| {i} | {lib} | {fmt(total[lib])} | {total[lib] / best:.2f}× | '
                 f'{len(failed[lib]) or ""} |')
lines += ['', '| Test | ' + ' | '.join(ranked) + ' |', '|---|' + '---|' * len(ranked)]
for t in tests:
    vals = [med[l].get(t) for l in ranked]
    low = min(v for v in vals if v is not None)
    cells = [('**' + fmt(v) + '**' if v == low else fmt(v)) if v is not None else '–'
             for v in vals]
    lines.append(f'| {t} | ' + ' | '.join(cells) + ' |')
open(os.path.join(args.out, 'report.md'), 'w').write('\n'.join(lines) + '\n')
json.dump({'rounds': args.rounds, 'times': times,
           'failed': {k: sorted(v) for k, v in failed.items()}},
          open(os.path.join(args.out, 'results.json'), 'w'), indent=1)
print('\n'.join(lines[:4 + len(ranked)]))
