"""Turns benchmark results into the pages people read.

    python3 tool/bench_page.py <results-dir> [--date YYYY-MM-DD] [--machine NAME]

<results-dir> holds compare.json, keyed_async.json and memory.json, as
written by `dart run tool/ci_bench.dart --out=<dir>`. Writes, under
packages/orvo:

- benchmark/latest/*.json      the results the pages are built from
- doc/benchmarks/overview-{light,dark}.{svg,png}   the overview chart
- benchmark/README.md          the benchmark page (GitHub)
- benchmark/latest/summary.md  the short version the package README
                               includes (pub.dev)

Chart design (dataviz method): small multiples, one panel per workload, each
with its own linear scale; horizontal bars, lower is better; emphasis
encoding: orvo in the accent, every other library in a de-emphasis gray,
names and values labeled directly in text ink. Palette validated with the
dataviz validator: light #E8590C / #8A94A3, dark #E8590C / #7C8794 (3:1
contrast on both surfaces, CVD ΔE 13-16).
"""
import argparse
import datetime
import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]  # packages/
PKG = ROOT / 'orvo'
REPO_RAW = 'https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo'

LIBS = ['orvo', 'preact_signals', 'mobx', 'riverpod']
SHORT = {
    'orvo': 'orvo',
    'orvo (sync)': 'orvo',
    'preact_signals': 'preact_signals',
    'mobx': 'MobX',
    'riverpod': 'riverpod',
}
THEMES = {
    'light': dict(bg='#FFFFFF', panel='#F6F8FA', border='#D0D7DE', ink='#1F2328',
                  sub='#59636E', accent='#E8590C', gray='#8A94A3'),
    'dark': dict(bg='#0D1117', panel='#161B22', border='#30363D', ink='#E6EDF3',
                 sub='#8B949E', accent='#E8590C', gray='#7C8794'),
}


def load(results):
    compare = json.loads((results / 'compare.json').read_text())
    keyed = json.loads((results / 'keyed_async.json').read_text())
    memory = json.loads((results / 'memory.json').read_text())
    for data in (compare, keyed):
        data['results'] = {workload: without_versions(cells)
                           for workload, cells in data['results'].items()}
    return compare, keyed, memory


def without_versions(cells):
    """'mobx 2.8.1' -> 'mobx': the pages read results of any version."""
    return {re.sub(r' \d+\.\d+\.\d+\S*$', '', lib): cell
            for lib, cell in cells.items()}


def fmt_us(us):
    if us >= 10000:
        return f'{us / 1000:.1f} ms'
    if us >= 1000:
        return f'{us / 1000:.2f} ms'
    return f'{us} µs'


def panels(compare, keyed, memory):
    """(title, unit note, [(library, value, label)])"""
    c = compare['results']
    k = keyed['results']

    def times(table, workload, libs):
        out = []
        for lib in libs:
            if lib in table[workload]:
                us = table[workload][lib]['median_us']
                out.append((SHORT.get(lib, lib), us, fmt_us(us)))
        return out

    core = ['orvo (sync)', 'preact_signals', 'mobx', 'riverpod']
    mem = memory['bytes_per_node']
    return [
        ('Diamond', '100k write + read', times(c, 'Diamond (10 middles), 100k write+read', core)),
        ('Chain of 1000', '2k write + read', times(c, 'Chain of 1000, 2k write+read', core)),
        ('Create 20k nodes', '10k sources + 10k derived', times(c, 'Create + read 10k sources and 10k derived', core)),
        ('Memory per node', 'peak RSS, 20k nodes', [
            (SHORT[n], mem[key], f'{mem[key]} B')
            for n, key in [('orvo', 'orvo'), ('preact_signals', 'preact_signals'),
                           ('mobx', 'mobx'), ('riverpod', 'riverpod')]
            if key in mem
        ]),
        ('Release 10k keys', 'family vs Provider.family', times(k, 'Stop watching 10k keys, until released', ['orvo', 'riverpod'])),
        ('Async chain of 3', '2000 updates awaited', times(k, 'Async chain of 3, 2000 updates awaited', ['orvo', 'riverpod'])),
    ]


def esc(text):
    return text.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')


def svg(theme, data, subtitle, title='orvo next to the alternatives',
        footnote='Lower is better. MobX runs with keepAlive computed values. '
                 'Method and every number: packages/orvo/benchmark.'):
    t = THEMES[theme]
    W, cols = 1200, 3
    rows = (len(data) + cols - 1) // cols
    pad, gap, top = 32, 20, 104
    pw = (W - 2 * pad - (cols - 1) * gap) / cols
    # Room for the panel with the most bars (20 px bars, 14 px gaps).
    ph = max(224, 80 + max(len(bars) for _, _, bars in data) * 34 + 6)
    H = top + rows * ph + (rows - 1) * gap + 52
    font = "-apple-system, 'Segoe UI', Helvetica, Arial, sans-serif"
    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H:.0f}" viewBox="0 0 {W} {H:.0f}" role="img" aria-label="{esc(title)}">',
        f'<title>{esc(title)}: {esc(subtitle)}</title>',
        f'<rect width="100%" height="100%" fill="{t["bg"]}"/>',
        f'<text x="{pad}" y="50" font-family="{font}" font-size="26" font-weight="700" fill="{t["ink"]}">{esc(title)}</text>',
        f'<text x="{pad}" y="80" font-family="{font}" font-size="15" fill="{t["sub"]}">{esc(subtitle)}</text>',
    ]
    for i, (title, note, bars) in enumerate(data):
        col, row = i % cols, i // cols
        x0 = pad + col * (pw + gap)
        y0 = top + row * (ph + gap)
        out.append(f'<rect x="{x0:.1f}" y="{y0}" width="{pw:.1f}" height="{ph}" rx="12" fill="{t["panel"]}" stroke="{t["border"]}"/>')
        out.append(f'<text x="{x0 + 20:.1f}" y="{y0 + 34}" font-family="{font}" font-size="17" font-weight="600" fill="{t["ink"]}">{esc(title)}</text>')
        out.append(f'<text x="{x0 + 20:.1f}" y="{y0 + 56}" font-family="{font}" font-size="13" fill="{t["sub"]}">{esc(note)}</text>')
        label_w, value_w = 104, 78
        bar_x = x0 + 20 + label_w
        bar_max = pw - 40 - label_w - value_w
        vmax = max(v for _, v, _ in bars) or 1
        bh, bgap = 20, 14
        by = y0 + 80
        for name, value, label in bars:
            is_orvo = name == 'orvo'
            w = max(3.0, bar_max * value / vmax)
            color = t['accent'] if is_orvo else t['gray']
            weight = '700' if is_orvo else '400'
            out.append(f'<text x="{bar_x - 10:.1f}" y="{by + 15}" text-anchor="end" font-family="{font}" font-size="14" font-weight="{weight}" fill="{t["ink"]}">{esc(name)}</text>')
            # 4px rounded data end, square at the baseline.
            r = min(4.0, w / 2)
            out.append(
                f'<path d="M{bar_x:.1f},{by} h{w - r:.1f} a{r},{r} 0 0 1 {r},{r} v{bh - 2 * r} a{r},{r} 0 0 1 -{r},{r} h-{w - r:.1f} z" fill="{color}"/>'
            )
            out.append(f'<text x="{bar_x + w + 8:.1f}" y="{by + 15}" font-family="{font}" font-size="14" font-weight="{weight}" fill="{t["ink"]}">{esc(label)}</text>')
            by += bh + bgap
    out.append(
        f'<text x="{pad}" y="{H - 20:.0f}" font-family="{font}" font-size="13" fill="{t["sub"]}">'
        f'{esc(footnote)}</text>'
    )
    out.append('</svg>')
    return '\n'.join(out) + '\n'


def render_png(svg_path, png_path, width, height):
    chrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
    if not os.path.exists(chrome):
        chrome = shutil.which('google-chrome') or shutil.which('chromium')
    with tempfile.TemporaryDirectory() as tmp:
        html = pathlib.Path(tmp) / 'page.html'
        html.write_text(
            f'<html><body style="margin:0"><img src="file://{svg_path}" '
            f'width="{width}" height="{height}" style="display:block"></body></html>'
        )
        subprocess.run(
            [chrome, '--headless=new', '--disable-gpu', '--hide-scrollbars',
             '--allow-file-access-from-files', '--force-device-scale-factor=2',
             f'--window-size={width},{height}', f'--screenshot={png_path}',
             f'file://{html}'],
            check=True, capture_output=True,
        )


def ratio(a, b):
    return a / b


def page(compare, keyed, memory, date, machine):
    c = compare['results']
    k = keyed['results']
    env = compare['environment']
    mem = memory['bytes_per_node']

    def med(table, w, lib):
        return table[w][lib]['median_us']

    dia = 'Diamond (10 middles), 100k write+read'
    chain = 'Chain of 1000, 2k write+read'
    create = 'Create + read 10k sources and 10k derived'
    rel = 'Stop watching 10k keys, until released'
    asy = 'Async chain of 3, 2000 updates awaited'
    o = 'orvo (sync)'
    p = 'preact_signals'
    dia_p = ratio(med(c, dia, o), med(c, dia, p))
    chain_p = ratio(med(c, chain, o), med(c, chain, p))
    create_p = ratio(med(c, create, o), med(c, create, p))

    def span(lib, digits):
        # Low to high over the two workloads.
        a, b = sorted([ratio(med(c, dia, lib), med(c, dia, o)),
                       ratio(med(c, chain, lib), med(c, chain, o))])
        low, high = f'{a:.{digits}f}', f'{b:.{digits}f}'
        return low if low == high else f'{low}–{high}'

    def versus(r, what):
        # Worded from the measured ratio, never fixed text: "level" only
        # within 5%.
        if r < 0.95:
            return f'{what} {1 / r:.2f}× faster'
        if r <= 1.05:
            return f'{what} level ({r:.2f}× its time)'
        return f'{what} {r:.2f}× its time'

    headline = [
        f'- **Write + read against preact_signals**: {versus(dia_p, "diamond")}, {versus(chain_p, "chain of 1000")}; '
        f'{span("mobx", 1)}× faster than MobX, '
        f'{span("riverpod", 0)}× faster than riverpod.',
        f'- **Keyed data**: releasing 10k watched keys takes {fmt_us(med(k, rel, "orvo"))}, {ratio(med(k, rel, "riverpod"), med(k, rel, "orvo")):.0f}× less than riverpod; a chain of three async values that wait for each other updates {ratio(med(k, asy, "riverpod"), med(k, asy, "orvo")):.1f}× faster.',
    ]

    def table(results, libs, label_map=None):
        names = [SHORT.get(l, l) for l in libs]
        rows = ['| Workload | ' + ' | '.join(names) + ' |', '|---|' + '---|' * len(libs)]
        for workload, cells in results.items():
            row = []
            for lib in libs:
                if lib not in cells:
                    row.append('n/a' if 'batch' in workload else '–')
                    continue
                s = cells[lib]
                spread = (s['max_us'] - s['min_us']) * 100 / s['median_us'] if s['median_us'] else 0
                text = f'{fmt_us(s["median_us"])} <sub>±{spread:.0f}%</sub>'
                if 'listener_calls' in s:
                    text += f'<br><sub>{s["listener_calls"]:,} listener calls</sub>'
                if lib.startswith('orvo'):
                    text = f'**{text}**' if '<br>' not in text else text
                row.append(text)
            rows.append(f'| {workload} | ' + ' | '.join(row) + ' |')
        return '\n'.join(rows)

    core_libs = ['orvo (sync)', 'orvo (microtask)', 'preact_signals', 'mobx', 'riverpod']
    picture = (
        '<picture>\n'
        f'  <source media="(prefers-color-scheme: dark)" srcset="{REPO_RAW}/doc/benchmarks/overview-dark.png">\n'
        f'  <img alt="Benchmark overview: orvo next to preact_signals, MobX and riverpod" src="{REPO_RAW}/doc/benchmarks/overview-light.png" width="100%">\n'
        '</picture>'
    )
    env_line = f'{machine}, {env["os"]}, Dart {env["dart"]}, AOT, median of {compare["rounds"]} rounds after a warm-up, {date}'

    def flutter_section():
        # From benchmark/latest/frames.json, written by tool/frame_chart.py.
        path = PKG / 'benchmark' / 'latest' / 'frames.json'
        if not path.exists():
            return ''
        f = json.loads(path.read_text())
        libs = ['orvo', 'riverpod', 'bloc', 'provider', 'signals']
        names = {'burst': '100 separate writes per frame', 'all': 'Every cell written per frame', 'one': 'One cell written per frame'}
        rows = ['| Workload | ' + ' | '.join(libs) + ' |', '|---|' + '---|' * len(libs)]
        for w in ['burst', 'all', 'one']:
            cells = []
            for lib in libs:
                v = f['results'][w][lib]
                text = f'{v["total_ms"]:.2f} ms<br><sub>writes {v["writes_ms"]:.2f} · build {v["build_ms"]:.2f}</sub>'
                cells.append(text)
            rows.append(f'| {names[w]} | ' + ' | '.join(cells) + ' |')
        return (
            '## In a Flutter app: bloc and provider\n\n'
            '<picture>\n'
            f'  <source media="(prefers-color-scheme: dark)" srcset="{REPO_RAW}/doc/benchmarks/flutter-dark.png">\n'
            f'  <img alt="Flutter benchmark: orvo next to riverpod, bloc, provider and signals" src="{REPO_RAW}/doc/benchmarks/flutter-light.png" width="100%">\n'
            '</picture>\n\n'
            + '\n'.join(rows) + '\n\n'
            f'{f["cells"]} cells, each library written the way its docs model a list: orvo, riverpod and signals give each cell its own state; '
            'bloc keeps one `Cubit<List<int>>` with a `BlocSelector` per cell, provider one `ChangeNotifier` with a `Selector` per cell. '
            'Writes: the update call and the microtasks it queued, before each frame. Build: the frame build on the UI thread. '
            f'{f["machine"]}, median of {f["results"]["burst"]["orvo"]["runs"]} runs, {f["date"]}. '
            'Method and analysis: [RESULTS.md, round 8](RESULTS.md#round-8-2026-12-03-flutter-widgets-with-bloc-and-provider); '
            'code: `packages/orvo_flutter_benchmarks`; chart: `tool/frame_chart.py`.\n\n'
        )

    full = f'''# Benchmarks

{picture}

{chr(10).join(headline)}

{env_line}. Each cell shows the median and, in small type, the spread of the rounds, (max − min) / median: a large spread marks a noisy measurement.

## Core: write, read, create

{table(c, core_libs)}

riverpod has no batch API (n/a). `orvo (microtask)` delivers effects in a microtask, as the frame-aware scheduler of `OrvoScope` does in apps; that is why it makes 100 listener calls in a write storm where the libraries that notify synchronously make 1,000,000.

## Memory

| Library | Bytes per node |
|---|---|
''' + '\n'.join(f'| {SHORT.get(n, n)} | {"**" if n == "orvo" else ""}{v}{"**" if n == "orvo" else ""} |' for n, v in [('orvo', mem['orvo']), ('preact_signals', mem['preact_signals']), ('mobx', mem['mobx']), ('riverpod', mem['riverpod'])]) + f'''

Peak resident memory of a process that builds and reads 10k sources and 10k derived nodes, minus a baseline process, divided by 20k.

## Keyed data and async chains

{table(k, ['orvo', 'riverpod'])}

Through each library's public API: orvo's `family` and `def.future`, riverpod's `Provider.autoDispose.family` and `FutureProvider` with `ref.watch(provider.future)`. preact_signals and MobX have no equivalent of either. riverpod recomputes lazily, so its update step also reads every key.

{flutter_section()}## Fairness

- Each library uses its idiomatic API; the adapters are checked to compute the same values before any number is trusted ([adapters_test.dart](../../orvo_benchmarks/test/adapters_test.dart)).
- MobX computed values use `keepAlive: true`: by default MobX does not cache a computed value nothing observes, while the others cache it.
- One machine, AOT builds, a warm-up round, then {compare["rounds"]} rounds; every round builds fresh instances.
- CI runs the same benchmarks on every pull request that changes orvo, and fails if orvo falls far behind preact_signals (time 1.6×, memory 2×) or riverpod (keyed release and async chain) measured on the same machine. Absolute CI times are noisy and only reported.

## Reproduce

```sh
cd packages/orvo_benchmarks
dart run tool/ci_bench.dart --out=/tmp/orvo_bench   # all of the above, with the guards
python3 tool/bench_page.py /tmp/orvo_bench          # this page and the charts
```

The history of every measurement round, with profiling notes and the regressions found along the way, is in [RESULTS.md](RESULTS.md).
'''

    summary = f'''{picture}

{chr(10).join(headline)}

<sub>{env_line}. All tables, the method and how to reproduce them: [benchmark page](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo/benchmark).</sub>'''
    return full, summary


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('results')
    ap.add_argument('--date', default=datetime.date.today().isoformat())
    ap.add_argument('--machine', default='Apple M1 (8 cores)')
    args = ap.parse_args()
    results = pathlib.Path(args.results)
    compare, keyed, memory = load(results)

    latest = PKG / 'benchmark' / 'latest'
    latest.mkdir(parents=True, exist_ok=True)
    for name in ['compare.json', 'keyed_async.json', 'memory.json']:
        shutil.copy(results / name, latest / name)

    charts = PKG / 'doc' / 'benchmarks'
    charts.mkdir(parents=True, exist_ok=True)
    env = compare['environment']
    subtitle = f'Median of {compare["rounds"]} rounds · AOT · {args.machine} · Dart {env["dart"]} · {args.date}'
    data = panels(compare, keyed, memory)
    for theme in THEMES:
        text = svg(theme, data, subtitle)
        path = charts / f'overview-{theme}.svg'
        path.write_text(text)
        height = int(text.split('height="', 1)[1].split('"', 1)[0])
        render_png(path, charts / f'overview-{theme}.png', 1200, height)

    full, summary = page(compare, keyed, memory, args.date, args.machine)
    (PKG / 'benchmark' / 'README.md').write_text(full)
    (latest / 'summary.md').write_text(summary + '\n')
    print('wrote benchmark/README.md, benchmark/latest/, doc/benchmarks/overview-*')


if __name__ == '__main__':
    main()
