// orvo_lint's rules.
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import 'orvo_types.dart';

/// Every rule of the plugin.
List<AnalysisRule> allRules() => [
  WatchInEventHandler(),
  DefinitionInBuild(),
  MissingCancelSignal(),
  AsyncDataOnlySwitch(),
  InlineSelect(),
  RefreshWithoutWait(),
  SideEffectInDerived(),
  WatchFieldInLoad(),
  ActionWithoutPolicy(),
];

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

/// A call inside an async definition or an action that can be cancelled
/// (orvo's `CancelSignal`, Dio's `CancelToken`, package:http's
/// `abortTrigger`) but is not given the ref's cancel signal: the request is
/// not cancelled when the work is replaced or nobody watches it any more.
class MissingCancelSignal extends AnalysisRule {
  static const code = LintCode(
    'orvo_missing_cancel_signal',
    "'{0}' can be cancelled through '{1}', but is not given the ref's cancel "
        'signal.',
    correctionMessage: 'Try passing {2}.',
    severity: DiagnosticSeverity.WARNING,
  );

  MissingCancelSignal()
    : super(
        name: 'orvo_missing_cancel_signal',
        description:
            'Pass ref.cancelSignal (or, for Dio and http, a token or trigger '
            'made from it) to calls that can be cancelled, so replaced or '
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

  /// The cancel parameter [element] takes and [arguments] do not give:
  /// its name and kind, or null.
  static ({String name, CancelKind kind})? missing(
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
      if (!p.isNamed || name == null || given.contains(name)) continue;
      final kind = cancelKindOf(p.type, name, p);
      if (kind != null) return (name: name, kind: kind);
    }
    return null;
  }

  /// The name of the CancelSignal parameter [element] takes and [arguments]
  /// do not give, or null.
  static String? missingParameter(
    ExecutableElement? element,
    ArgumentList arguments,
  ) {
    final m = missing(element, arguments);
    return m != null && m.kind == CancelKind.signal ? m.name : null;
  }

  /// What to pass for [kind], as the correction says it.
  static String suggestion(String name, CancelKind kind) => switch (kind) {
    CancelKind.signal => "'$name: ref.cancelSignal'",
    CancelKind.httpAbort => "'$name: ref.cancelSignal.whenCancelled'",
    CancelKind.dioToken =>
      "a CancelToken that ref.cancelSignal cancels, such as "
          "'$name: cancelTokenFor(ref.cancelSignal)' with the helper from "
          "orvo's Dio recipe",
  };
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
    final missing = MissingCancelSignal.missing(e, args);
    if (missing == null) return;
    if (enclosingOrvoCallback(node, cancellableFactories) == null) return;
    rule.reportAtNode(
      at,
      arguments: [
        callee,
        missing.name,
        MissingCancelSignal.suggestion(missing.name, missing.kind),
      ],
    );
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

/// A `switch` over an `AsyncValue` that shows data only for `AsyncData`:
/// a reload (a refresh, a background refetch) is `AsyncLoading` with the
/// previous data, so the screen flashes its loading arm every time.
class AsyncDataOnlySwitch extends AnalysisRule {
  static const code = LintCode(
    'orvo_async_data_only_switch',
    'This switch shows data only for AsyncData: a reload, which keeps its '
        'data, shows the loading case instead.',
    correctionMessage:
        "Try matching 'AsyncValue(hasValue: true, :final requireValue)' "
        "before the loading case, and 'AsyncError()' before both if a "
        "failed reload should show its error: 'hasValue: true' also "
        'matches an error that kept data.',
    severity: DiagnosticSeverity.INFO,
  );

  AsyncDataOnlySwitch()
    : super(
        name: 'orvo_async_data_only_switch',
        description:
            'A reload is AsyncLoading with the previous data; a switch that '
            'shows data only for AsyncData shows a spinner on every '
            'background refetch.',
      );

  @override
  LintCode get diagnosticCode => code;

  /// Names that show the switch already handles data kept while loading.
  static const _keptData = {
    'hasValue',
    'valueOrNull',
    'requireValue',
    'previous',
    'isRefreshing',
    'refetch',
  };

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _AsyncSwitchVisitor(this);
    registry
      ..addSwitchExpression(this, visitor)
      ..addSwitchStatement(this, visitor);
  }

  /// Whether a switch over [scrutinee] with these [patterns] and [bodies]
  /// shows data only for `AsyncData`.
  static bool dataOnly(
    Expression scrutinee,
    List<DartPattern> patterns,
    List<AstNode> bodies,
  ) {
    if (!isAsyncValue(scrutinee.staticType)) return false;
    var hasData = false;
    for (final pattern in patterns) {
      if (pattern case ObjectPattern(:final type)
          when type.name.lexeme == 'AsyncData') {
        hasData = true;
      }
    }
    if (!hasData) return false;
    final names = _Names();
    for (final node in [...patterns, ...bodies]) {
      node.accept(names);
    }
    return !names.found.any(_keptData.contains);
  }
}

class _Names extends RecursiveAstVisitor<void> {
  final Set<String> found = {};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) => found.add(node.name);

  @override
  void visitPatternField(PatternField node) {
    final name = node.name?.name?.lexeme;
    if (name != null) found.add(name);
    super.visitPatternField(node);
  }

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    found.add(node.name.lexeme);
    super.visitDeclaredVariablePattern(node);
  }
}

class _AsyncSwitchVisitor extends SimpleAstVisitor<void> {
  _AsyncSwitchVisitor(this.rule);
  final AsyncDataOnlySwitch rule;

  @override
  void visitSwitchExpression(SwitchExpression node) {
    if (AsyncDataOnlySwitch.dataOnly(
      node.expression,
      [for (final c in node.cases) c.guardedPattern.pattern],
      [for (final c in node.cases) c.expression],
    )) {
      rule.reportAtToken(node.switchKeyword);
    }
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    final patterns = <DartPattern>[];
    final bodies = <AstNode>[];
    for (final member in node.members) {
      if (member is SwitchPatternCase) {
        patterns.add(member.guardedPattern.pattern);
      }
      bodies.addAll(member.statements);
    }
    if (AsyncDataOnlySwitch.dataOnly(node.expression, patterns, bodies)) {
      rule.reportAtToken(node.switchKeyword);
    }
  }
}

/// A function literal passed to `select` in code that reruns (a computation
/// or a widget's `build`): a selection is keyed by its selector function,
/// and a literal is a new function on every run, so every rerun makes a new
/// selection and runs the selector again.
class InlineSelect extends AnalysisRule {
  static const code = LintCode(
    'orvo_inline_select',
    'An inline selector makes a new selection on every rerun.',
    correctionMessage:
        "Try a top-level or static function, or a tear-off: "
        "'def.select(pick)'.",
    severity: DiagnosticSeverity.WARNING,
  );

  InlineSelect()
    : super(
        name: 'orvo_inline_select',
        description:
            'select is keyed by its selector function; a function literal '
            'in a computation or in build is a new selection on every rerun.',
      );

  @override
  LintCode get diagnosticCode => code;

  /// The definitions whose callback runs again (a family's runs once per
  /// key, so it is left out).
  static final _rerunning = definitionFactories.difference({'family'});

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _SelectVisitor(this));
  }

  /// Whether [node] runs again and again: in a `build` method or in the
  /// callback of a definition.
  static bool reruns(AstNode node) {
    if (enclosingOrvoCallback(node, _rerunning) != null) return true;
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is MethodDeclaration) return n.name.lexeme == 'build';
    }
    return false;
  }
}

class _SelectVisitor extends SimpleAstVisitor<void> {
  _SelectVisitor(this.rule);
  final InlineSelect rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name != 'select') return;
    if (!isFromOrvo(node.methodName.element)) return;
    final args = node.argumentList.arguments;
    if (args.isEmpty) return;
    final selector = args.first;
    if (selector is! FunctionExpression) return;
    if (InlineSelect.reruns(node)) rule.reportAtNode(selector);
  }
}

/// A `RefreshIndicator.onRefresh` (or any `onRefresh`) callback that only
/// invalidates: it completes at once, so the spinner stops before the
/// reload has started. `ref.refresh` completes when the load settles.
class RefreshWithoutWait extends AnalysisRule {
  static const code = LintCode(
    'orvo_refresh_without_wait',
    "This 'onRefresh' completes before the reload starts.",
    correctionMessage:
        "Try '() => ref.refresh(def)', which completes when the load "
        'settles.',
    severity: DiagnosticSeverity.WARNING,
  );

  RefreshWithoutWait()
    : super(
        name: 'orvo_refresh_without_wait',
        description:
            'An onRefresh that only calls ref.invalidate ends the refresh '
            'indicator at once; return ref.refresh(def) instead.',
      );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addNamedArgument(this, _RefreshVisitor(this));
  }

  /// The orvo `invalidate` call that is all [callback] does, or null.
  static MethodInvocation? onlyInvalidate(FunctionExpression callback) {
    final expression = switch (callback.body) {
      ExpressionFunctionBody(:final expression) => expression,
      BlockFunctionBody(:final block)
          when block.statements.length == 1 &&
              block.statements.single is ExpressionStatement =>
        (block.statements.single as ExpressionStatement).expression,
      _ => null,
    };
    if (expression is! MethodInvocation) return null;
    if (expression.methodName.name != 'invalidate') return null;
    if (!isFromOrvo(expression.methodName.element)) return null;
    if (expression.argumentList.arguments.isEmpty) return null;
    return expression;
  }
}

class _RefreshVisitor extends SimpleAstVisitor<void> {
  _RefreshVisitor(this.rule);
  final RefreshWithoutWait rule;

  @override
  void visitNamedArgument(NamedArgument node) {
    if (node.name.lexeme != 'onRefresh') return;
    final callback = node.argumentExpression;
    if (callback is! FunctionExpression) return;
    if (RefreshWithoutWait.onlyInvalidate(callback) == null) return;
    rule.reportAtNode(callback);
  }
}

/// A write, an action run or a `ref.listen` in a `derived` computation:
/// derived values must be pure, so orvo throws at runtime (OV003 for a
/// write, OV009 for an action, a `StateError` for `listen`).
class SideEffectInDerived extends AnalysisRule {
  static const code = LintCode(
    'orvo_side_effect_in_derived',
    "'ref.{0}' in a derived computation throws at runtime.",
    correctionMessage:
        'Derived values must be pure; try moving it into an action, an '
        'event handler or ref.listen.',
    severity: DiagnosticSeverity.WARNING,
  );

  SideEffectInDerived()
    : super(
        name: 'orvo_side_effect_in_derived',
        description:
            'ref.set, ref.update, ref.setData, ref.run (and trigger, '
            'attempt) and ref.listen throw inside a derived computation '
            '(OV003, OV009, StateError).',
      );

  @override
  LintCode get diagnosticCode => code;

  /// The ref methods that throw while a derived value computes.
  static const sideEffects = {
    'set',
    'update',
    'run',
    'runOrThrow',
    'trigger',
    'triggerOrThrow',
    'attempt',
    'attemptTrigger',
    'listen',
    'setData',
  };

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _SideEffectVisitor(this));
  }

  /// Whether [node] runs while a `derived` computes: its nearest enclosing
  /// closure is the one passed to `derived`, not one that may run later.
  static bool inDerivedBody(AstNode node) {
    final callback = enclosingOrvoCallback(node, const {'derived'});
    if (callback == null) return false;
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is FunctionExpression) return identical(n, callback);
    }
    return false;
  }
}

class _SideEffectVisitor extends SimpleAstVisitor<void> {
  _SideEffectVisitor(this.rule);
  final SideEffectInDerived rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (!SideEffectInDerived.sideEffects.contains(name)) return;
    if (!isFromOrvo(node.methodName.element)) return;
    if (!isOrvoRef(node.realTarget?.staticType)) return;
    if (SideEffectInDerived.inDerivedBody(node)) {
      rule.reportAtNode(node.methodName, arguments: [name]);
    }
  }
}

/// A load (`query`, `asyncDerived`, `stream`, `paged`) that watches a whole
/// value only to read one field of it, when the value's type has no `==`:
/// every new value, even with the same field, is a change, so the load runs
/// again and sends its request again (orvo issue #48).
///
/// A field that is only a service to call a method on, such as
/// `ref.watch(api).todos.list()`, is left out when its type has no `==`
/// either: a new `api` has a new `todos`, so selecting it reruns the load
/// just as often (issue #84).
class WatchFieldInLoad extends AnalysisRule {
  static const code = LintCode(
    'orvo_watch_field_in_load',
    "'{0}' has no '==', so every new value reruns this load, even when "
        "'{1}' is the same.",
    correctionMessage:
        "Try 'ref.watch(def.select(pick))' with a top-level selector, so "
        "only a change of '{1}' reruns it.",
    severity: DiagnosticSeverity.INFO,
  );

  WatchFieldInLoad()
    : super(
        name: 'orvo_watch_field_in_load',
        description:
            'A load that watches a value without == to read one field runs '
            'again on every new value; select the field instead.',
      );

  @override
  LintCode get diagnosticCode => code;

  /// The definitions whose callback loads again when a watched value
  /// changes.
  static const loads = {'query', 'asyncDerived', 'stream', 'paged'};

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addPropertyAccess(this, _WatchFieldVisitor(this));
  }

  /// Whether two values of [type] are equal only when identical: a class
  /// whose `==`, declared or inherited, is `Object`'s. dart:core's types,
  /// enums, `AsyncValue` and non-class types (records, functions) are left
  /// out.
  static bool identityOnly(DartType? type) {
    if (type is! InterfaceType) return false;
    final element = type.element;
    if (element is EnumElement || isAsyncValue(type)) return false;
    // dart:core's types (String, num, bool, ...) declare their own ==.
    final library = element.library;
    if (library.isDartCore) return false;
    final equals = type.lookUpMethod('==', library);
    final owner = equals?.enclosingElement;
    return owner is ClassElement && owner.isDartCoreObject;
  }

  /// Whether [node] is only a step to the target of a method call, and it
  /// and every field after it have a type without `==`.
  static bool isCalledService(Expression node) {
    var current = node;
    while (true) {
      final parent = current.parent;
      if (parent is ParenthesizedExpression ||
          parent is PostfixExpression &&
              parent.operator.type == TokenType.BANG) {
        current = parent! as Expression;
        continue;
      }
      if (!identityOnly(current.staticType)) return false;
      if (parent is MethodInvocation) return parent.target == current;
      if (parent is! PropertyAccess) return false;
      current = parent;
    }
  }
}

class _WatchFieldVisitor extends SimpleAstVisitor<void> {
  _WatchFieldVisitor(this.rule);
  final WatchFieldInLoad rule;

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final watch = node.target;
    if (watch is! MethodInvocation || watch.methodName.name != 'watch') return;
    if (!isOrvoRef(watch.realTarget?.staticType)) return;
    if (node.propertyName.element is! GetterElement) return;
    final type = watch.staticType;
    if (!WatchFieldInLoad.identityOnly(type)) return;
    if (WatchFieldInLoad.isCalledService(node)) return;
    if (!WatchFieldInLoad.loads.contains(nearestOrvoDefinition(node))) return;
    rule.reportAtNode(
      node,
      arguments: [
        (type as InterfaceType).element.name ?? '$type',
        node.propertyName.name,
      ],
    );
  }
}

/// An `action` or `task` with asynchronous work that an event handler starts
/// and whose definition names no `concurrency:` policy: a double tap runs it
/// twice (ADR-0052).
class ActionWithoutPolicy extends AnalysisRule {
  static const code = LintCode(
    'orvo_action_without_policy',
    "A second event starts '{0}' again while it is still running.",
    correctionMessage:
        "Try naming a policy where it is defined, such as 'concurrency: "
        "Concurrency.drop', or 'Concurrency.concurrent' if running twice is "
        'fine.',
    severity: DiagnosticSeverity.INFO,
  );

  ActionWithoutPolicy()
    : super(
        name: 'orvo_action_without_policy',
        description:
            'An asynchronous action started from onPressed, onTap or another '
            'event handler runs twice on a double tap unless its definition '
            'names a concurrency policy.',
      );

  @override
  LintCode get diagnosticCode => code;

  /// The ref methods that start an action.
  static const starts = {
    'run',
    'runOrThrow',
    'trigger',
    'triggerOrThrow',
    'attempt',
    'attemptTrigger',
  };

  /// Callbacks that run once and not because of the user.
  static const _setup = {'onCreate', 'onInit'};

  /// The ref methods that only write: an action that returns one of these is
  /// done when it returns.
  static const _writes = {'set', 'update', 'setData', 'invalidate', 'reset'};

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodInvocation(this, _PolicyVisitor(this));
  }

  /// The `on...` argument whose closure contains [node], or null.
  static NamedArgument? eventHandler(AstNode node) {
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n is FunctionExpression) {
        if (argumentOf(n) case final argument?) return argument;
      }
      if (n is MethodDeclaration || n is FunctionDeclaration) return null;
    }
    return null;
  }

  /// The `on...` arguments that run [start], a call that starts an action:
  /// the one whose closure contains it, or those that are given the function
  /// it is in (`onPressed: _pay`), or call it, in the same file.
  static List<HandlerUse> eventHandlers(AstNode start) {
    final direct = eventHandler(start);
    if (direct != null) return [(handler: direct, call: null)];
    final function = start.thisOrAncestorMatching(
      (n) => n is MethodDeclaration || n is FunctionDeclaration,
    );
    final element = switch (function) {
      MethodDeclaration(:final declaredFragment?) => declaredFragment.element,
      FunctionDeclaration(:final declaredFragment?) => declaredFragment.element,
      _ => null,
    };
    if (element == null) return const [];
    final uses = _HandlerUses(element);
    function!.root.accept(uses);
    return uses.handlers;
  }

  /// The `on...` argument that [value] is given to, also as one side of a
  /// condition, or null.
  static NamedArgument? argumentOf(Expression value) {
    AstNode node = value;
    var parent = node.parent;
    while (parent is ParenthesizedExpression ||
        parent is ConditionalExpression && parent.condition != node) {
      node = parent!;
      parent = node.parent;
    }
    return parent is NamedArgument &&
            RegExp(r'^on[A-Z]').hasMatch(parent.name.lexeme) &&
            !_setup.contains(parent.name.lexeme)
        ? parent
        : null;
  }

  /// The variable an action is declared as, or null for anything else (a
  /// parameter).
  static PropertyInducingElement? variable(Expression action) {
    final element = switch (action) {
      SimpleIdentifier(:final element) => element,
      PrefixedIdentifier(:final identifier) => identifier.element,
      PropertyAccess(:final propertyName) => propertyName.element,
      _ => null,
    };
    return element is GetterElement ? element.variable : null;
  }

  /// The `action(...)` or `task(...)` call that defines [variable], from the
  /// syntax of its file: resolved code of another file is not available to
  /// a rule.
  static MethodInvocation? definition(PropertyInducingElement variable) {
    final library = variable.library;
    final parsed = library.session.getParsedLibraryByElement(library);
    if (parsed is! ParsedLibraryResult) return null;
    final node = parsed.getFragmentDeclaration(variable.firstFragment)?.node;
    final value = node is VariableDeclaration
        ? node.initializer?.unParenthesized
        : null;
    if (value is! MethodInvocation) return null;
    final name = value.methodName.name;
    if (name != 'action' && name != 'task') return null;
    return isFromOrvo(_lookup(variable, value, name)) ? value : null;
  }

  /// What [name] means where [variable] is defined by [call], behind the same
  /// import prefix as the call. Null if it is not visible there.
  static Element? _lookup(
    PropertyInducingElement variable,
    MethodInvocation call,
    String name,
  ) {
    final scope = variable.firstFragment.libraryFragment.scope;
    final target = call.target;
    if (target == null) return scope.lookup(name).getter;
    final prefix = target is SimpleIdentifier
        ? scope.lookup(target.name).getter
        : null;
    return prefix is PrefixElement ? prefix.scope.lookup(name).getter : null;
  }

  /// Whether `Concurrency` can be written in the [definition] of [variable]
  /// without a new import.
  static bool policyVisible(
    PropertyInducingElement variable,
    MethodInvocation definition,
  ) => isFromOrvo(_lookup(variable, definition, 'Concurrency'));

  /// Whether [definition] names a policy.
  static bool hasPolicy(MethodInvocation definition) => definition
      .argumentList
      .arguments
      .any((a) => a is NamedArgument && a.name.lexeme == 'concurrency');

  /// Whether the callback of [definition] can still be running after it
  /// returned. Seen from syntax alone: `async`, or a returned value that is
  /// not a plain write.
  static bool canOverlap(MethodInvocation definition) {
    final callback = definition.argumentList.arguments
        .where((a) => a is! NamedArgument)
        .firstOrNull;
    if (callback is! FunctionExpression) return callback != null;
    if (callback.body.isAsynchronous) return true;
    final ref = callback.parameters?.parameters.firstOrNull?.name?.lexeme;
    bool isWrite(Expression e) =>
        e is Literal ||
        e is MethodInvocation &&
            e.target?.toSource() == ref &&
            _writes.contains(e.methodName.name) ||
        e is CascadeExpression &&
            e.target.toSource() == ref &&
            e.cascadeSections.every(
              (s) =>
                  s is MethodInvocation && _writes.contains(s.methodName.name),
            );
    final returned = _Returned();
    callback.body.accept(returned);
    return returned.values.any((e) => !isWrite(e.unParenthesized));
  }
}

/// An `on...` argument that starts an action, and the call in it if it goes
/// through a function of the file.
typedef HandlerUse = ({NamedArgument handler, AstNode? call});

/// Where [function] is given to an `on...` argument, or called by one.
class _HandlerUses extends RecursiveAstVisitor<void> {
  _HandlerUses(this.function);
  final Element function;
  final List<HandlerUse> handlers = [];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element?.baseElement != function) return;
    final parent = node.parent;
    final handler = switch (parent) {
      MethodInvocation(:final methodName) when methodName == node =>
        ActionWithoutPolicy.eventHandler(parent),
      // this._pay
      PropertyAccess() => ActionWithoutPolicy.argumentOf(parent),
      PrefixedIdentifier() => ActionWithoutPolicy.argumentOf(parent),
      _ => ActionWithoutPolicy.argumentOf(node),
    };
    if (handler == null) return;
    final isCall = parent is MethodInvocation && parent.methodName == node;
    handlers.add((handler: handler, call: isCall ? parent : null));
  }
}

/// What a function returns, leaving out the functions inside it.
class _Returned extends RecursiveAstVisitor<void> {
  final List<Expression> values = [];

  @override
  void visitExpressionFunctionBody(ExpressionFunctionBody node) =>
      values.add(node.expression);

  @override
  void visitReturnStatement(ReturnStatement node) {
    final value = node.expression;
    if (value != null) values.add(value);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {}
}

class _PolicyVisitor extends SimpleAstVisitor<void> {
  _PolicyVisitor(this.rule);
  final ActionWithoutPolicy rule;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (!ActionWithoutPolicy.starts.contains(node.methodName.name)) return;
    if (!isOrvoRef(node.realTarget?.staticType)) return;
    final action = node.argumentList.arguments.firstOrNull;
    if (action is! Expression) return;
    final variable = ActionWithoutPolicy.variable(action);
    if (variable == null || !isActionDef(variable.type)) return;
    final handlers = ActionWithoutPolicy.eventHandlers(node);
    if (handlers.isEmpty) return;
    if (_Guards(variable, node, node).isChecked) return;
    bool isSafe(HandlerUse use) =>
        _disabledWhileRunning(use.handler, variable) ||
        // The caller's check is old if the function waits before the start.
        use.call != null &&
            !_Guards.startsLater(node, variable) &&
            _Guards(variable, node, use.call!).isChecked;
    if (handlers.every(isSafe)) return;
    final definition = ActionWithoutPolicy.definition(variable);
    if (definition == null || ActionWithoutPolicy.hasPolicy(definition)) return;
    if (!ActionWithoutPolicy.canOverlap(definition)) return;
    rule.reportAtNode(action, arguments: [variable.name ?? action.toSource()]);
  }

  /// Whether [handler] is given under a condition that depends on the
  /// watched state of [variable], as in `busy ? null : () => ...`: the button
  /// is off while the action runs.
  bool _disabledWhileRunning(
    NamedArgument handler,
    PropertyInducingElement variable,
  ) {
    final value = handler.argumentExpression.unParenthesized;
    if (value is! ConditionalExpression) return false;
    final method = handler.thisOrAncestorMatching(
      (n) => n is MethodDeclaration || n is FunctionDeclaration,
    );
    final state = _StateOf(variable, before: value.condition.end);
    method?.accept(state);
    return state.isIn(value.condition);
  }
}

/// Whether a handler starts an action only when it is not running, because it
/// looked at the action's state just before: `if (ref.read(pay).isLoading)
/// return;`.
class _Guards {
  _Guards(this.action, this._run, this.start);
  final PropertyInducingElement action;

  /// The `ref.run(pay, ...)` itself.
  final MethodInvocation _run;

  /// The action as it is named there: `left.pay` is not `right.pay`.
  late final Expression _written =
      _run.argumentList.arguments.first as Expression;

  /// The ref that starts it, as the function with [start] knows it: another
  /// one can belong to another container, with a state of its own. Null when
  /// that is not known.
  late final Object? _ref = _startingRef();

  Object? _startingRef() {
    final target = _run.realTarget?.unParenthesized;
    final call = start;
    if (target is! SimpleIdentifier ||
        call is! MethodInvocation ||
        call == _run) {
      return _identity(target);
    }
    final parameter = target.element?.baseElement;
    if (parameter is! FormalParameterElement ||
        parameter.enclosingElement != call.methodName.element?.baseElement) {
      return _identity(target);
    }
    // A parameter of the called function: what the call gives for it.
    for (final argument in call.argumentList.arguments) {
      if (argument.correspondingParameter?.baseElement == parameter) {
        return _identity(argument.argumentExpression);
      }
    }
    return null;
  }

  /// The same for two expressions that name the same ref: `ref`, `(ref)` and
  /// `this.ref`.
  static Object? _identity(Expression? ref) {
    final e = ref?.unParenthesized;
    return switch (e) {
      SimpleIdentifier() => e.element?.baseElement,
      PropertyAccess(target: ThisExpression()) =>
        e.propertyName.element?.baseElement,
      _ => e?.toSource(),
    };
  }

  /// The call that starts the action, or that calls the function that does.
  final AstNode start;

  /// The function [start] is in. A check outside it is an old one: a closure
  /// can run later, when another tap has passed the same check.
  late final AstNode? _function = _functionOf(start);

  static AstNode? _functionOf(AstNode start) => start.thisOrAncestorMatching(
    (n) => n is MethodDeclaration || n is FunctionExpression,
  );

  /// Whether [start] does not run as soon as the method or function
  /// declaration around it is called: it waits first, or is in a closure.
  static bool startsLater(AstNode start, PropertyInducingElement action) {
    final function = _functionOf(start);
    if (function == null) return true;
    if (function is FunctionExpression &&
        function.parent is! FunctionDeclaration) {
      return true;
    }
    return _Outdated.between(function, function.offset, start, action);
  }

  bool get isChecked {
    if (_function == null) return false;
    for (AstNode n = start; n != _function; n = n.parent!) {
      final parent = n.parent;
      switch (parent) {
        case null:
          return false;
        case IfStatement(:final expression) when expression != n:
          if (_excludes(expression, value: n == parent.thenStatement)) {
            return true;
          }
        case ConditionalExpression(:final condition) when condition != n:
          if (_excludes(condition, value: n == parent.thenExpression)) {
            return true;
          }
        case Block(:final statements):
          for (final statement in statements.takeWhile((s) => s != n)) {
            if (statement is IfStatement &&
                _leaves(statement.thenStatement) &&
                _excludes(statement.expression, value: false)) {
              return true;
            }
          }
        default:
      }
    }
    return false;
  }

  /// Whether [condition] can only be [value] while the action does not run,
  /// and that still holds at [start].
  bool _excludes(Expression condition, {required bool value}) =>
      !_Outdated.between(_function!, condition.offset, start, action) &&
      _idleWhen(condition, value: value);

  bool _idleWhen(Expression expression, {required bool value}) {
    final e = expression.unParenthesized;
    switch (e) {
      case PrefixExpression(:final operand)
          when e.operator.type == TokenType.BANG:
        return _idleWhen(operand, value: !value);
      case BinaryExpression(:final leftOperand, :final rightOperand)
          when e.operator.type == TokenType.AMPERSAND_AMPERSAND ||
              e.operator.type == TokenType.BAR_BAR:
        final left = _idleWhen(leftOperand, value: value);
        final right = _idleWhen(rightOperand, value: value);
        // Both sides have the value of a true `&&` and of a false `||`.
        return (e.operator.type == TokenType.AMPERSAND_AMPERSAND) == value
            ? left || right
            : left && right;
      case PrefixedIdentifier(:final prefix, :final identifier):
        return !value && identifier.name == 'isLoading' && _isState(prefix);
      case PropertyAccess(:final target?, :final propertyName):
        return !value && propertyName.name == 'isLoading' && _isState(target);
      case IsExpression(:final expression, :final type, :final notOperator):
        final name = type is NamedType ? type.name.lexeme : null;
        final isType = value == (notOperator == null);
        return _isState(expression) &&
            (name == 'AsyncLoading' ? !isType : isType) &&
            const {
              'AsyncLoading',
              'AsyncIdle',
              'AsyncData',
              'AsyncError',
            }.contains(name);
      // A function given the state: taken as "is it busy?".
      case InvocationExpression(:final argumentList):
        return !value &&
            argumentList.arguments.any((a) => a is Expression && _isState(a));
      case SimpleIdentifier():
        final assigned = _valueOf(e);
        return assigned != null && _idleWhen(assigned, value: value);
      default:
        return false;
    }
  }

  /// Whether [expression] is the state of [action], and not an old one.
  bool _isState(Expression expression) {
    final e = expression.unParenthesized;
    if (e is SimpleIdentifier) {
      final assigned = _valueOf(e);
      return assigned != null && _isState(assigned);
    }
    if (e is! MethodInvocation ||
        !isOrvoRef(e.realTarget?.staticType) ||
        _ref == null ||
        _identity(e.realTarget) != _ref) {
      return false;
    }
    final read = e.argumentList.arguments.firstOrNull;
    if (read is! Expression ||
        ActionWithoutPolicy.variable(read) != action ||
        !action.isStatic && _nameOf(read) != _nameOf(_written)) {
      return false;
    }
    // From the build around the function, or from the function itself.
    final isInside = _contains(_function!, e);
    final from = isInside ? e.offset : _function.offset;
    if (_Outdated.between(_function, from, start, action) ||
        _isRepeatedAfter(e)) {
      return false;
    }
    return switch (e.methodName.name) {
      // Outside the function the watch builds it again when the state changes.
      'watch' => true,
      // There a read has the state of the last build.
      'read' => isInside,
      _ => false,
    };
  }

  /// The value of a local variable that is assigned nowhere else, or null.
  Expression? _valueOf(SimpleIdentifier use) {
    final variable = use.element;
    if (variable is! LocalVariableElement) return null;
    final value = _OnlyValue(variable);
    use.thisOrAncestorOfType<CompilationUnit>()?.accept(value);
    return value.isAssigned ? null : value.initializer;
  }

  static String _nameOf(Expression action) =>
      action.unParenthesized.toSource().replaceFirst('this.', '');

  /// Whether [start] can run a second time after one [read]: a loop has the
  /// start in it, and not the read.
  bool _isRepeatedAfter(Expression read) {
    for (AstNode n = start; n != _function; n = n.parent!) {
      if ((n is ForStatement || n is WhileStatement || n is DoStatement) &&
          !_contains(n, read)) {
        return true;
      }
    }
    return false;
  }

  static bool _contains(AstNode outer, AstNode inner) =>
      outer.offset <= inner.offset && inner.end <= outer.end;

  static bool _leaves(Statement statement) => switch (statement) {
    ReturnStatement() => true,
    Block(:final statements) => statements.any(_leaves),
    _ => false,
  };
}

/// Finds what makes a check out of date between an offset and a call: an
/// `await`, or another start of the action.
class _Outdated extends RecursiveAstVisitor<void> {
  _Outdated._(this.function, this.from, this.call, this.action);
  final AstNode function;
  final int from;
  final AstNode call;
  final PropertyInducingElement action;
  bool _found = false;

  static bool between(
    AstNode function,
    int from,
    AstNode call,
    PropertyInducingElement action,
  ) {
    final outdated = _Outdated._(function, from, call, action);
    function.accept(outdated);
    return outdated._found;
  }

  void _check(AstNode node) {
    // One around the call comes after it.
    final around = _Guards._contains(node, call);
    if (!around && node.offset >= from && node.end <= call.end) {
      if (!_isOnAnotherPath(node)) _found = true;
    }
  }

  /// Whether the call does not run after [node]: they are in two branches of
  /// one `if`, or the branch with [node] returns.
  bool _isOnAnotherPath(AstNode node) {
    for (
      AstNode? n = node;
      n != null && !_Guards._contains(n, call);
      n = n.parent
    ) {
      final parent = n.parent;
      if (parent is IfStatement && parent.expression != n) {
        final other = n == parent.thenStatement
            ? parent.elseStatement
            : parent.thenStatement;
        if (other != null && _Guards._contains(other, call)) return true;
        if (n is Statement && _Guards._leaves(n) && !_runsAnyway(parent)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Whether the call can still run after [node] returned or failed: in a
  /// `finally`, or where a `catch` goes on.
  bool _runsAnyway(AstNode node) {
    for (AstNode n = node; n != function; n = n.parent!) {
      final parent = n.parent;
      if (parent is! TryStatement || n == parent.finallyBlock) continue;
      final last = parent.finallyBlock;
      if (last != null && _Guards._contains(last, call)) return true;
      if (n == parent.body &&
          parent.catchClauses.isNotEmpty &&
          !_Guards._contains(n, call)) {
        return true;
      }
    }
    return false;
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final call = this.call;
    final started = node.argumentList.arguments.firstOrNull;
    if (ActionWithoutPolicy.starts.contains(node.methodName.name) &&
            started is Expression &&
            ActionWithoutPolicy.variable(started) == action ||
        // The function that starts it, called before.
        call is MethodInvocation &&
            !ActionWithoutPolicy.starts.contains(node.methodName.name) &&
            node.methodName.element != null &&
            node.methodName.element == call.methodName.element) {
      if (node != call) _check(node);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitAwaitExpression(AwaitExpression node) {
    _check(node);
    super.visitAwaitExpression(node);
  }

  @override
  void visitForStatement(ForStatement node) {
    if (node.awaitKeyword != null &&
        node.offset >= from &&
        node.offset <= call.offset) {
      _found = true;
    }
    super.visitForStatement(node);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Another function waits on its own.
    if (node == function) super.visitFunctionExpression(node);
  }
}

/// Finds the initializer of [variable], and whether it gets another value.
class _OnlyValue extends RecursiveAstVisitor<void> {
  _OnlyValue(this.variable);
  final Element variable;
  Expression? initializer;
  bool isAssigned = false;

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.declaredFragment?.element == variable) {
      initializer = node.initializer;
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    if (node.writeElement == variable) isAssigned = true;
    super.visitAssignmentExpression(node);
  }
}

/// Finds the watched state of [action] in an expression: the `ref.watch`
/// itself, or a local variable computed from it.
class _StateOf extends RecursiveAstVisitor<void> {
  _StateOf(this.action, {required this.before});
  final PropertyInducingElement action;

  /// Assignments from this offset on do not change the condition any more.
  final int before;
  final Set<Element> _locals = {};
  bool _found = false;

  bool isIn(Expression expression) {
    _found = false;
    expression.accept(this);
    return _found;
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final value = node.initializer;
    final local = node.declaredFragment?.element;
    if (value != null && local != null && isIn(value)) _locals.add(local);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final local = node.writeElement;
    if (local is! LocalVariableElement || node.offset >= before) return;
    if (isIn(node.rightHandSide)) {
      _locals.add(local);
    } else if (node.operator.type == TokenType.EQ) {
      _locals.remove(local); // the last value counts
    }
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_locals.contains(node.element)) _found = true;
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final watched = node.argumentList.arguments.firstOrNull;
    if (node.methodName.name == 'watch' &&
        isOrvoRef(node.realTarget?.staticType) &&
        watched is Expression &&
        ActionWithoutPolicy.variable(watched) == action) {
      _found = true;
    }
    super.visitMethodInvocation(node);
  }
}
