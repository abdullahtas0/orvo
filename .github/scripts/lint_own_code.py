"""Analyzes our own apps and the documented snippets with the orvo_lint of
this repository.

Usage: python3 .github/scripts/lint_own_code.py   (from the root)

`flutter analyze` on the root does not do this: the analysis server turns a
plugin off for everything when one package outside the workspace has options
that do not name it, and says nothing. A silent plugin looks like clean code,
so every directory gets a file with a known mistake, and the check fails if
that mistake is not reported.

Every directory has its own run: with several in one run, `dart analyze` ended
before all reports of the plugin had arrived (Dart 3.14.4).

A rule that throws is not seen here: the server drops what the plugin found in
that library, and says nothing. packages/orvo_lint/test/own_code_test.dart
finds it.
"""
import pathlib
import subprocess
import sys

DIRECTORIES = ['apps/orvo_news/lib', 'packages/orvo/example/lib',
               'packages/orvo_devtools_extension/lib']
# The first and the last file, in case a run ends too early.
CANARIES = ['a_lint_canary.dart', 'z_lint_canary.dart']
CANARY_RULE = 'ORVO_DEFINITION_IN_BUILD'
CANARY_CODE = '''import 'package:flutter/widgets.dart';
import 'package:orvo/orvo.dart';

class LintCanary extends OrvoWidget {
  const LintCanary({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final count = state((ref) => 0);
    return Text('${ref.watch(count)}');
  }
}
'''


def problems(output, canaries, exit_code=2):
    """What is wrong in the machine [output] of `dart analyze`."""
    found, missing = [], set(canaries)
    for line in output.splitlines():
        fields = line.split('|')
        if len(fields) < 8:
            continue
        rule, file = fields[2].upper(), fields[3]
        if file in missing and rule == CANARY_RULE:
            missing.discard(file)
        elif file not in canaries:
            found.append(f'{file}:{fields[4]}: {fields[2].lower()}: '
                         + '|'.join(fields[7:]))
    # 0 to 3 say how severe the reports are. Anything else is a crash or a
    # kill, and the reports before it may not be all.
    if exit_code not in range(4):
        found.append(f'dart analyze ended with exit code {exit_code}')
    return found + [f'{file}: orvo_lint did not report the mistake in this '
                    'file, so it did not run here' for file in sorted(missing)]


def check(directory):
    canaries = [pathlib.Path(directory).resolve() / name for name in CANARIES]
    try:
        for file in canaries:
            file.write_text(CANARY_CODE)
        run = subprocess.run(
            ['dart', 'analyze', '--format=machine', directory],
            capture_output=True, text=True)
    finally:
        for file in canaries:
            file.unlink(missing_ok=True)
    return problems(run.stdout + run.stderr, [str(f) for f in canaries],
                    run.returncode)


def main():
    wrong = [problem for directory in DIRECTORIES
             for problem in check(directory)]
    print('\n'.join(wrong) or 'orvo_lint: no problems in '
          + ', '.join(DIRECTORIES))
    sys.exit(bool(wrong))


if __name__ == '__main__':
    main()
