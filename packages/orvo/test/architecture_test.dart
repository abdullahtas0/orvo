// Architecture guards for the orvo package.
//
// These tests read the source tree, so they only run on the VM.
// They enforce:
// - INV-40 / ADR-0004: nothing in lib/src/core imports package:flutter or
//   dart:ui.
// - INV-41: no public library imports dart:io or dart:isolate
//   unconditionally; platform-specific code lives in lib/src/platform and is
//   selected by conditional imports.
// - PLATFORMS.md §3: `dart.library.html` is never used (it is false under
//   dart2wasm).
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

final _importPattern = RegExp(
  r'''^\s*(import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

List<File> _dartFiles(String dir) {
  final root = Directory(dir);
  if (!root.existsSync()) return const [];
  return root
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();
}

/// Source text with `//` comments removed, so rules match code only.
String _withoutComments(String source) =>
    source.replaceAll(RegExp(r'//[^\n]*'), '');

Iterable<String> _imports(File file) =>
    _importPattern.allMatches(file.readAsStringSync()).map((m) => m.group(2)!);

void main() {
  test('INV-40: lib/src/core does not import Flutter or dart:ui', () {
    final violations = <String>[];
    for (final file in _dartFiles('lib/src/core')) {
      for (final uri in _imports(file)) {
        if (uri.startsWith('package:flutter/') ||
            uri.startsWith('package:flutter_test/') ||
            uri == 'dart:ui') {
          violations.add('${file.path}: $uri');
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('INV-41: dart:io and dart:isolate only inside lib/src/platform', () {
    final violations = <String>[];
    for (final file in _dartFiles('lib')) {
      final inPlatform = file.path.contains('lib/src/platform/');
      for (final uri in _imports(file)) {
        if ((uri == 'dart:io' || uri == 'dart:isolate') && !inPlatform) {
          violations.add('${file.path}: $uri');
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('dart.library.html is never used in conditional imports', () {
    // Only real `if (dart.library.html)` conditions count, not comments
    // that mention the rule.
    final condition = RegExp(
      r'^\s*if\s*\(\s*dart\.library\.html',
      multiLine: true,
    );
    final violations = [
      for (final file in _dartFiles('lib'))
        if (condition.hasMatch(_withoutComments(file.readAsStringSync())))
          file.path,
    ];
    expect(violations, isEmpty);
  });

  test('the testing kit depends on no test framework and no Flutter', () {
    final files = [File('lib/testing.dart'), ..._dartFiles('lib/src/testing')];
    final violations = <String>[];
    for (final file in files) {
      for (final uri in _imports(file)) {
        if (uri.startsWith('package:test/') ||
            uri.startsWith('package:flutter_test/') ||
            uri.startsWith('package:flutter/') ||
            uri == 'dart:ui') {
          violations.add('${file.path}: $uri');
        }
      }
    }
    expect(violations, isEmpty);
  });

  test('INV-42: runtime dependencies are only flutter, meta, collection', () {
    final pubspec = File('pubspec.yaml').readAsLinesSync();
    final start = pubspec.indexOf('dependencies:');
    expect(start, isNot(-1));
    final deps = <String>[];
    for (final line in pubspec.skip(start + 1)) {
      if (line.isNotEmpty && !line.startsWith(' ')) break;
      final match = RegExp(r'^  ([a-z_]+):').firstMatch(line);
      if (match != null) deps.add(match.group(1)!);
    }
    expect(deps.toSet(), {'collection', 'flutter', 'meta'});
  });
}
