// Quick fixes (Alt+Enter on a diagnostic) and an assist (Alt+Enter on a
// widget class). The edits come from edits.dart.
import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/assist/assist.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import 'edits.dart';
import 'orvo_types.dart';
import 'rules.dart';

Future<void> _applyEdits(
  ChangeBuilder builder,
  String file,
  List<Edit> edits, {
  bool importOrvo = false,
}) => builder.addDartFileEdit(file, (b) {
  for (final e in edits) {
    b.addSimpleReplacement(SourceRange(e.offset, e.length), e.text);
  }
  if (importOrvo) b.importLibrary(Uri.parse('package:orvo/orvo.dart'));
});

/// `ref.watch` to `ref.read` in an event handler.
class UseRead extends ResolvedCorrectionProducer {
  static const _kind = FixKind(
    'orvo.fix.useRead',
    DartFixKindPriority.standard,
    "Use 'ref.read'",
  );

  UseRead({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final invocation = node.thisOrAncestorOfType<MethodInvocation>();
    if (invocation == null || invocation.methodName.name != 'watch') return;
    await _applyEdits(builder, file, watchToRead(invocation));
  }
}

/// Passes the ref's `cancelSignal` to the call that takes one.
class PassCancelSignal extends ResolvedCorrectionProducer {
  static const _kind = FixKind(
    'orvo.fix.passCancelSignal',
    DartFixKindPriority.standard,
    "Pass 'ref.cancelSignal'",
  );

  PassCancelSignal({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final call = node.thisOrAncestorMatching(
      (n) => n is MethodInvocation || n is InstanceCreationExpression,
    );
    final (arguments, element) = switch (call) {
      MethodInvocation(:final argumentList, :final methodName) => (
        argumentList,
        methodName.element,
      ),
      InstanceCreationExpression(:final argumentList, :final constructorName) =>
        (argumentList, constructorName.element),
      _ => (null, null),
    };
    if (call == null || arguments == null) return;
    final missing = MissingCancelSignal.missing(
      element is ExecutableElement ? element : null,
      arguments,
    );
    final callback = enclosingOrvoCallback(call, cancellableFactories);
    final ref = callback == null ? null : refName(callback);
    if (missing == null || ref == null) return;
    // Dio's CancelToken needs a helper the app declares: no quick fix.
    final value = switch (missing.kind) {
      CancelKind.signal => '$ref.cancelSignal',
      CancelKind.httpAbort => '$ref.cancelSignal.whenCancelled',
      CancelKind.dioToken => null,
    };
    if (value == null) return;
    await _applyEdits(
      builder,
      file,
      addArgument(arguments, missing.name, value),
    );
  }
}

/// A `StatelessWidget` or riverpod `ConsumerWidget` to an `OrvoWidget`.
class ConvertToOrvoWidget extends ResolvedCorrectionProducer {
  static const _kind = AssistKind(
    'orvo.assist.convertToOrvoWidget',
    30,
    'Convert to OrvoWidget',
  );

  ConvertToOrvoWidget({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  AssistKind get assistKind => _kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final declaration = node.thisOrAncestorOfType<ClassDeclaration>();
    if (declaration == null) return;
    // Offered on the class header, not anywhere in its body.
    final body = declaration.body;
    if (node.offset >= body.offset && node != declaration) return;
    final edits = toOrvoWidget(declaration);
    if (edits == null) return;
    await _applyEdits(builder, file, edits, importOrvo: true);
  }
}

/// Names a concurrency policy where the action is defined, which may be
/// another file.
class AddPolicy extends ResolvedCorrectionProducer {
  static const _kind = FixKind(
    'orvo.fix.addPolicy',
    DartFixKindPriority.standard,
    "Add 'Concurrency.{0}' to the definition",
  );

  AddPolicy({required super.context});

  // Two calls of one action would add the policy twice.
  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => _kind;

  bool _typing = false;

  @override
  List<String> get fixArguments => [_typing ? 'restart' : 'drop'];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final start = node.thisOrAncestorMatching(
      (n) =>
          n is MethodInvocation &&
          ActionWithoutPolicy.starts.contains(n.methodName.name),
    );
    final action = start is MethodInvocation
        ? start.argumentList.arguments.firstOrNull
        : null;
    if (action is! Expression) return;
    final variable = ActionWithoutPolicy.variable(action);
    if (variable == null) return;
    final target = variable.firstFragment.libraryFragment.source.fullName;
    final root = sessionHelper.session.analysisContext.contextRoot;
    if (!root.isAnalyzed(target)) return; // another package
    final definition = ActionWithoutPolicy.definition(variable);
    if (definition == null || ActionWithoutPolicy.hasPolicy(definition)) return;
    if (!ActionWithoutPolicy.policyVisible(variable, definition)) return;
    _typing = ActionWithoutPolicy.eventHandlers(start!)
        .every((use) => use.handler.name.lexeme == 'onChanged');
    await _applyEdits(builder, target, addPolicy(definition, typing: _typing));
  }
}

/// An `onRefresh` that only invalidates to `() => ref.refresh(def)`.
class UseRefresh extends ResolvedCorrectionProducer {
  static const _kind = FixKind(
    'orvo.fix.useRefresh',
    DartFixKindPriority.standard,
    "Use 'ref.refresh'",
  );

  UseRefresh({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _kind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final callback = node.thisOrAncestorOfType<FunctionExpression>();
    if (callback == null) return;
    final invalidate = RefreshWithoutWait.onlyInvalidate(callback);
    if (invalidate == null) return;
    await _applyEdits(builder, file, invalidateToRefresh(callback, invalidate));
  }
}
