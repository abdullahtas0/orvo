// Documentation guards. Every ```dart block in README.md and skills/ must
// appear verbatim in a compiled, analyzed snippet file under example/, so
// the docs cannot drift from code that works. Links in those files and in
// llms.txt must resolve (relative ones and ones into this repository),
// and skills must follow the package-skills layout
// (dart.dev/tools/pub/package-skills).
//
// Regenerate skills after editing a snippet:
//   python3 tool/gen_docs.py tool/skill_templates
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

final _dartBlock = RegExp(r'```dart\n(.*?)```', dotAll: true);
final _repoUrl = RegExp(
  r'https://github.com/abdullahtas0/orvo/(blob|tree)/main/',
);
final _link = RegExp(r'\]\(([^)#\s]+)(#[^)]*)?\)');

List<File> _docs() => [
  File('README.md'),
  for (final f in Directory('doc/guide').listSync())
    if (f is File && f.path.endsWith('.md')) f,
  File('../../llms.txt'),
  for (final dir in Directory('skills').listSync().whereType<Directory>())
    File('${dir.path}/SKILL.md'),
];

String _snippetSources() =>
    [
          ...Directory('example/lib/snippets').listSync(),
          ...Directory('example/test').listSync(),
          // The search feature written with orvo, riverpod and bloc.
          ...Directory('../orvo_benchmarks/lib/simplicity').listSync(),
        ]
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .map((f) => f.readAsStringSync())
        .join('\n');

void main() {
  test('every error code has an entry in the error reference, and every '
      'entry is a code still in use', () {
    final code = RegExp(r'OV\d{3}');
    final used = {
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final m in code.allMatches(f.readAsStringSync())) m[0]!,
    };
    final documented = {
      for (final m in RegExp(
        r'^## (OV\d{3}):',
        multiLine: true,
      ).allMatches(File('../../docs/errors.md').readAsStringSync()))
        m[1]!,
    };
    expect(used, isNotEmpty);
    expect(documented, used);
  });

  test('docs exist', () {
    expect(_docs(), hasLength(greaterThanOrEqualTo(6)));
    for (final doc in _docs()) {
      expect(doc.existsSync(), isTrue, reason: doc.path);
    }
  });

  test('every dart block is compiled snippet code', () {
    final sources = _snippetSources();
    for (final doc in _docs()) {
      final blocks = _dartBlock.allMatches(doc.readAsStringSync());
      for (final block in blocks) {
        expect(
          sources.contains(block.group(1)!),
          isTrue,
          reason:
              '${doc.path}: this block is not in example/lib/snippets or '
              'example/test:\n${block.group(1)}',
        );
      }
    }
  });

  test('relative links resolve', () {
    for (final doc in _docs()) {
      for (final match in _link.allMatches(doc.readAsStringSync())) {
        final target = match.group(1)!;
        final String path;
        final repo = _repoUrl.matchAsPrefix(target);
        if (repo != null) {
          // Links into this repository (pub.dev needs absolute URLs).
          path = '../../${target.substring(repo.end)}';
        } else if (target.contains('://') || target.startsWith('mailto:')) {
          continue;
        } else {
          path = '${doc.parent.path}/$target';
        }
        expect(
          FileSystemEntity.typeSync(path),
          isNot(FileSystemEntityType.notFound),
          reason: '${doc.path} links to missing $target',
        );
      }
    }
  });

  test('llms.txt lists every guide and llms-full.txt is current', () {
    final index = File('../../llms.txt').readAsStringSync();
    final full = File('../../llms-full.txt').readAsStringSync();
    final guides = Directory('doc/guide')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.md'));
    for (final guide in guides) {
      final name = guide.uri.pathSegments.last;
      expect(index, contains('doc/guide/$name'), reason: name);
      expect(
        full,
        contains(guide.readAsStringSync().trim()),
        reason:
            '$name changed: run python3 tool/gen_docs.py tool/doc_templates',
      );
    }
    expect(full, contains(File('README.md').readAsStringSync().trim()));
  });

  test('skills follow the package-skills layout', () {
    final frontmatter = RegExp(
      r'^---\nname: (\S+)\ndescription: >-\n((?:  .+\n)+)---\n',
    );
    for (final dir in Directory('skills').listSync().whereType<Directory>()) {
      final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      expect(
        name,
        startsWith('orvo-'),
        reason: 'skill dirs need the package prefix',
      );
      final text = File('${dir.path}/SKILL.md').readAsStringSync();
      final match = frontmatter.firstMatch(text);
      expect(match, isNotNull, reason: '$name: frontmatter');
      expect(
        match!.group(1),
        name,
        reason: '$name: name must match the directory',
      );
      expect(match.group(2)!.trim(), startsWith('Use when'), reason: name);
      expect(text, contains('## Guidelines'), reason: name);
      expect(text, contains('## Examples'), reason: name);
      expect(text.split('\n').length, lessThan(500), reason: name);
    }
  });
}
