// ADR-0019: writes are checked against the state's type at compile time.
// Runs the analyzer on code that must not compile, and on code that must.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:test/test.dart';

const _probe = '''
import 'package:orvo/core.dart';

final count = state((ref) => 0);
final names = state((ref) => <String>[]);

void good(Ref ref) {
  ref.set(count.to(2));
  ref.set(names.to(const [])); // infers List<String>
  ref.set(names.to([]));
  ref.update(count, (c) => c + 1);
}

void bad(Ref ref) {
  ref.set(count.to(1.5)); // BAD_DOUBLE
  ref.set(count.to('x')); // BAD_STRING
  ref.update(count, (c) => c + 0.5); // BAD_UPDATE
  ref.set(names.to(<int>[])); // BAD_LIST
}
''';

void main() {
  test('wrong value types are compile errors; correct ones are not', () {
    // Inside the package so package:orvo resolves; removed afterwards.
    final file = File('test/api/zz_static_typing_probe.dart')
      ..writeAsStringSync(_probe);
    addTearDown(file.deleteSync);
    final result = Process.runSync('dart', [
      'analyze',
      '--format=machine',
      file.path,
    ]);
    final errors = [
      for (final line in '${result.stdout}${result.stderr}'.split('\n'))
        if (line.startsWith('ERROR|')) line,
    ];
    final lines = _probe.split('\n');
    int lineOf(String marker) =>
        lines.indexWhere((l) => l.contains(marker)) + 1;
    final errorLines = {for (final e in errors) int.parse(e.split('|')[4])};
    for (final marker in [
      'BAD_DOUBLE',
      'BAD_STRING',
      'BAD_UPDATE',
      'BAD_LIST',
    ]) {
      expect(errorLines, contains(lineOf(marker)), reason: '$marker\n$errors');
    }
    final goodEnd = lineOf('void bad');
    expect(
      errorLines.where((l) => l < goodEnd),
      isEmpty,
      reason: 'correct writes must compile:\n$errors',
    );
  });
}
