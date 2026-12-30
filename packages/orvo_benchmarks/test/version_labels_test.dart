// Results name the version they measured ('mobx 2.8.1'). A dependency update
// must change those labels too, or new results name the wrong version.
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('version labels match pubspec.lock', () {
    final locked = {
      for (final m in RegExp(
        r'^  (\w+):\n(?:    .*\n)*?    version: "([^"]+)"',
        multiLine: true,
      ).allMatches(File('../../pubspec.lock').readAsStringSync()))
        m[1]!: m[2]!,
    };
    // In string literals only: a comment may cite the source of an older
    // version it was checked against.
    final label = RegExp(r"'[^'\n]*?\b([a-z]\w*) (\d+\.\d+\.\d+)[^'\n]*'");
    final wrong = <String>[];
    var checked = 0;
    for (final dir in ['bin', 'lib', 'test']) {
      for (final file in Directory(dir).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        for (final line in file.readAsLinesSync()) {
          if (line.trimLeft().startsWith('//')) continue;
          for (final m in label.allMatches(line)) {
            final version = locked[m[1]];
            if (version == null) continue;
            checked++;
            if (version != m[2]) {
              wrong.add('${file.path}: ${m[1]} ${m[2]}, locked $version');
            }
          }
        }
      }
    }
    expect(checked, greaterThan(5));
    expect(wrong, isEmpty);
  });
}
