// The rules on our own apps, packages and tests, where a rule that throws
// fails. `dart analyze` says nothing about one: it drops what the plugin
// found in that library and exits with 0 (#125).
//
// What the rules report here is not checked: `.github/scripts/
// lint_own_code.py` does that, with the plugin in the analysis server.

// The analysis server runs plugin rules with these; there is no public way.
// ignore_for_file: implementation_imports
@Tags(['own-code'])
library;

import 'dart:io';

import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer/error/error.dart';
import 'package:analyzer/error/listener.dart';
import 'package:analyzer/src/analysis_rule/rule_context.dart';
import 'package:analyzer/src/dart/element/type_system.dart';
import 'package:analyzer/src/lint/linter_visitor.dart';
import 'package:orvo_lint/src/rules.dart';
import 'package:test/test.dart';

/// Resolved by `flutter pub get` in the root of the repository.
const _directories = [
  'apps/orvo_news/lib',
  'packages/orvo/example/lib',
  'packages/orvo/lib',
  'packages/orvo/test',
  'packages/orvo_benchmarks/lib',
  'packages/orvo_devtools_extension/lib',
  'packages/orvo_flutter_benchmarks/lib',
];

void main() {
  final root = Directory.current.parent.parent.path;
  final contexts = AnalysisContextCollection(
    includedPaths: [for (final d in _directories) '$root/$d'],
  );
  tearDownAll(contexts.dispose);

  for (final directory in _directories) {
    test('no rule throws in $directory', () async {
      final libraries = await _resolve(contexts, '$root/$directory');
      expect(libraries, isNotEmpty);
      // Without its imports a file has no orvo types, and no rule looks at it.
      expect([
        for (final library in libraries)
          for (final unit in library.units)
            for (final d in unit.diagnostics)
              if (d.severity == Severity.error) '${unit.path}: ${d.message}',
      ], isEmpty);
      expect([
        for (final library in libraries)
          for (final rule in allRules()) ..._failures(rule, library),
      ], isEmpty);
    });
  }

  test('a rule that throws is found', () async {
    final libraries = await _resolve(contexts, '$root/${_directories.first}');
    expect(
      _failures(_Throwing(), libraries.first),
      contains(contains('Bad state: broken rule')),
    );
  });
}

Future<List<ResolvedLibraryResult>> _resolve(
  AnalysisContextCollection contexts,
  String directory,
) async {
  final libraries = <ResolvedLibraryResult>[];
  for (final context in contexts.contexts) {
    for (final path in context.contextRoot.analyzedFiles()) {
      if (!path.startsWith('$directory/') || !path.endsWith('.dart')) continue;
      final library = await context.currentSession.getResolvedLibrary(path);
      // Null for a part: it comes with its library.
      if (library is ResolvedLibraryResult) libraries.add(library);
    }
  }
  return libraries;
}

/// Runs [rule] on [library] as the analysis server does, and returns what it
/// throws.
List<String> _failures(AnalysisRule rule, ResolvedLibraryResult library) {
  final units = [
    for (final unit in library.units)
      RuleContextUnit(
        file: unit.file,
        content: unit.content,
        diagnosticReporter: DiagnosticReporter(
          RecordingDiagnosticListener(),
          unit.libraryFragment.source,
        ),
        unit: unit.unit,
      ),
  ];
  final context = RuleContextWithResolvedResults(
    units,
    units.first,
    library.element.typeProvider,
    library.element.typeSystem as TypeSystemImpl,
    null,
  );
  final registry = RuleVisitorRegistryImpl(enableTiming: false);
  rule.registerNodeProcessors(registry, context);
  final failures = <String>[];
  for (final unit in units) {
    rule.reporter = unit.diagnosticReporter;
    context.currentUnit = unit;
    try {
      unit.unit.accept(
        AnalysisRuleVisitor(registry, shouldPropagateExceptions: true),
      );
    } on Object catch (error, stackTrace) {
      failures.add('${rule.name} in ${unit.file.path}: $error\n$stackTrace');
    }
  }
  return failures;
}

class _Throwing extends AnalysisRule {
  _Throwing() : super(name: 'throwing', description: 'Throws.');

  @override
  DiagnosticCode get diagnosticCode => DefinitionInBuild.code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) => registry.addCompilationUnit(this, _ThrowingVisitor());
}

class _ThrowingVisitor extends SimpleAstVisitor<void> {
  @override
  void visitCompilationUnit(CompilationUnit node) =>
      throw StateError('broken rule');
}
