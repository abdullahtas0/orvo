// orvo_lint's rules.
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import 'orvo_types.dart';

/// `ref.watch` in an event handler (`onPressed`, `onTap`, ...): there it
/// only reads, and the widget does not rebuild when the value changes.
class WatchInEventHandler extends AnalysisRule {
  static const code = LintCode(
    'orvo_watch_in_event_handler',
    "'ref.watch' in an event handler only reads the value.",
    correctionMessage: "Try 'ref.read' instead.",
    severity: DiagnosticSeverity.WARNING,
  );

  WatchInEventHandler()
    : super(
        name: 'orvo_watch_in_event_handler',
        description:
            'ref.watch in onPressed, onTap and other event handlers does not '
            'track anything; use ref.read.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _WatchVisitor(this));
  }

  /// Whether [node] is inside a closure passed as an `on...` argument.
  static bool inEventHandler(AstNode node) {
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is FunctionExpression) {
        final arg = n.parent;
        if (arg is NamedArgument &&
            RegExp(r'^on[A-Z]').hasMatch(arg.name.lexeme)) {
          return true;
        }
      }
      if (n is MethodDeclaration || n is FunctionDeclaration) return false;
    }
    return false;
  }
}

class _WatchVisitor extends SimpleAstVisitor<void> {
  _WatchVisitor(this.rule);
  final WatchInEventHandler rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name != 'watch') return;
    if (!isOrvoRef(node.realTarget?.staticType)) return;
    if (WatchInEventHandler.inEventHandler(node)) {
      rule.reportAtNode(node.methodName);
    }
  }
}

/// A definition (`state`, `derived`, ...) created in a `build` method: a
/// new definition on every build, so its value starts over each time.
class DefinitionInBuild extends AnalysisRule {
  static const code = LintCode(
    'orvo_definition_in_build',
    "'{0}' creates a new definition on every build.",
    correctionMessage:
        'Try declaring it once, as a top-level or static final variable.',
    severity: DiagnosticSeverity.WARNING,
  );

  DefinitionInBuild()
    : super(
        name: 'orvo_definition_in_build',
        description:
            'orvo definitions are created once, at the top level; one created '
            'in build is a new definition, with a new value, on every build.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _DefinitionVisitor(this));
  }
}

class _DefinitionVisitor extends SimpleAstVisitor<void> {
  _DefinitionVisitor(this.rule);
  final DefinitionInBuild rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (!callsOrvoFunction(node, definitionFactories)) return;
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is MethodDeclaration) {
        if (n.name.lexeme == 'build') {
          rule.reportAtNode(node.methodName, arguments: [node.methodName.name]);
        }
        return;
      }
    }
  }
}

/// A call inside an async definition or an action that takes a
/// `CancelSignal` but is not given the ref's: the request is not cancelled
/// when the work is replaced or nobody watches it any more.
class MissingCancelSignal extends AnalysisRule {
  static const code = LintCode(
    'orvo_missing_cancel_signal',
    "'{0}' takes a CancelSignal ('{1}') but is not given 'ref.cancelSignal'.",
    correctionMessage: "Try passing '{1}: ref.cancelSignal'.",
    severity: DiagnosticSeverity.WARNING,
  );

  MissingCancelSignal()
    : super(
        name: 'orvo_missing_cancel_signal',
        description:
            'Pass ref.cancelSignal to calls that accept one, so replaced or '
            'unwatched work stops its I/O.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _CancelVisitor(this);
    registry
      ..addMethodInvocation(this, visitor)
      ..addInstanceCreationExpression(this, visitor);
  }

  /// The name of the CancelSignal parameter [element] takes and [arguments]
  /// do not give, or null.
  static String? missingParameter(
    ExecutableElement? element,
    ArgumentList arguments,
  ) {
    if (element == null) return null;
    final given = {
      for (final a in arguments.arguments)
        if (a is NamedArgument) a.name.lexeme,
    };
    for (final p in element.formalParameters) {
      final name = p.name;
      if (p.isNamed &&
          name != null &&
          isCancelSignal(p.type) &&
          !given.contains(name)) {
        return name;
      }
    }
    return null;
  }
}

class _CancelVisitor extends SimpleAstVisitor<void> {
  _CancelVisitor(this.rule);
  final MissingCancelSignal rule;

  void _check(
    AstNode node,
    AstNode at,
    String callee,
    ExecutableElement? e,
    ArgumentList args,
  ) {
    final missing = MissingCancelSignal.missingParameter(e, args);
    if (missing == null) return;
    if (enclosingOrvoCallback(node, cancellableFactories) == null) return;
    rule.reportAtNode(at, arguments: [callee, missing]);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final element = node.methodName.element;
    _check(
      node,
      node.methodName,
      node.methodName.name,
      element is ExecutableElement ? element : null,
      node.argumentList,
    );
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _check(
      node,
      node.constructorName,
      node.constructorName.type.name.lexeme,
      node.constructorName.element,
      node.argumentList,
    );
  }
}
