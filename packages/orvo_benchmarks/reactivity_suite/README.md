# Reactivity suite

The Dart port of the JS reactivity benchmark,
[medz/dart-reactivity-benchmark](https://github.com/medz/dart-reactivity-benchmark)
(MIT, commit 03663d6, `LICENSE`), with two changes:

- every library at its current version (`frameworks/*/pubspec.yaml`);
- orvo added twice: `orvo_core` (the graph the public API is built on) and
  `orvo_public` (`state` and `derived` in an `OrvoContainer`, what apps
  write).

`lib/` is the suite as published, unchanged.

```sh
python3 run.py --rounds 3          # every library, writes results/
python3 run.py --only alien_signals,orvo_core --rounds 1
```

Each library is compiled to a native executable once. Each round then runs
every library once, in turn, so a slow period of the machine falls on all of
them alike. A cell is the median of the rounds. Run it with nothing else
running: an emulator left in the background once slowed most libraries by
1.5–2.4× (benchmark/RESULTS.md, round 6).

The suite's own README calls it a casual reference rather than a rigorous
comparison. We report it next to our own benchmarks
(`../bin/compare.dart`), not instead of them.
