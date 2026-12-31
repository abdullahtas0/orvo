// The search feature written with orvo, riverpod and bloc (lib/simplicity/):
// first the same behavior test against all three, then the size of each
// implementation. The numbers are reported in
// packages/orvo/benchmark/RESULTS.md ("Simplicity").
import 'dart:io';

import 'package:orvo_benchmarks/simplicity/bloc_search.dart';
import 'package:orvo_benchmarks/simplicity/orvo_search.dart';
import 'package:orvo_benchmarks/simplicity/riverpod_search.dart';
import 'package:orvo_benchmarks/simplicity/spec.dart';
import 'package:test/test.dart';

Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

/// Waits past the debounce and until the request in flight has finished.
Future<void> settled() => wait(debounce.inMilliseconds + 250);

final harnesses = <String, SearchHarness Function()>{
  'orvo': OrvoSearch.new,
  'riverpod': RiverpodSearch.new,
  'bloc': BlocSearch.new,
};

void main() {
  for (final MapEntry(key: name, value: create) in harnesses.entries) {
    group('$name: the search feature', () {
      late SearchHarness search;
      setUp(() => search = create());
      tearDown(() => search.dispose());

      test('typing is debounced: one request for the final text', () async {
        search
          ..type('f')
          ..type('fl')
          ..type('flu');
        await settled();
        expect(search.api.requests, ['flu']);
        expect(search.view.results, ['flu-1', 'flu-2']);
        expect(search.view.loading, isFalse);
      });

      test('a newer query aborts the request in flight; earlier results stay '
          'visible while loading', () async {
        search.type('flu');
        await settled();
        search.type('flut');
        await wait(debounce.inMilliseconds + 20); // 'flut' in flight
        expect(search.view.loading, isTrue);
        expect(search.view.results, ['flu-1', 'flu-2']);
        search.type('flutter');
        await settled();
        expect(search.api.aborted, ['flut']);
        expect(search.view.results, ['flutter-1', 'flutter-2']);
      });

      test('an error is shown and earlier results stay', () async {
        search.type('flu');
        await settled();
        search.type('boom');
        await settled();
        expect(search.view.error, isNotNull);
        expect(search.view.results, ['flu-1', 'flu-2']);
      });

      test('an empty query shows nothing and sends no request', () async {
        search.type('flu');
        await settled();
        search.type('');
        await settled();
        expect(search.view.results, isEmpty);
        expect(search.api.requests, ['flu']);
      });
    });
  }

  test('size of each implementation (printed for RESULTS.md)', () {
    final rows = <String>[];
    for (final (lib, file) in [
      ('orvo', 'orvo_search.dart'),
      ('riverpod 3.5.0', 'riverpod_search.dart'),
      ('bloc 9.2.3', 'bloc_search.dart'),
    ]) {
      final m = measure(File('lib/simplicity/$file').readAsStringSync());
      rows.add('| $lib | ${m.lines} | ${m.types} | ${m.packages.length} |');
    }
    // ignore: avoid_print
    print(
      [
        '| Library | Lines | Types written | Extra packages |',
        '|---|---|---|---|',
        ...rows,
      ].join('\n'),
    );
  });
}

/// Size of the feature region of an implementation file: non-blank,
/// non-comment lines, classes the user declares, and imported packages besides the library itself and dart: libraries.
({int lines, int types, List<String> packages}) measure(String source) {
  final region = source
      .split('// #region feature\n')[1]
      .split('// #endregion feature')[0];
  final lines = [
    for (final line in region.split('\n'))
      if (line.trim().isNotEmpty && !line.trim().startsWith('//')) line,
  ];
  final types = lines
      .where((l) => RegExp(r'^(final |abstract |sealed )?class ').hasMatch(l))
      .length;
  final packages = RegExp(r"^import 'package:(\w+)/", multiLine: true)
      .allMatches(source)
      .map((m) => m.group(1)!)
      .where(
        (p) =>
            !const {'orvo', 'riverpod', 'bloc', 'orvo_benchmarks'}.contains(p),
      )
      .toSet()
      .toList();
  return (lines: lines.length, types: types, packages: packages);
}
