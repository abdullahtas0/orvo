// What each fix and assist changes, as plain edits computed from the
// syntax tree: tested directly (test/edits_test.dart), and applied by the
// correction producers in fixes.dart.
import 'package:analyzer/dart/ast/ast.dart';

/// Replace [length] characters at [offset] with [text].
typedef Edit = ({int offset, int length, String text});

/// `ref.watch(x)` to `ref.read(x)`.
List<Edit> watchToRead(MethodInvocation invocation) => [
  (
    offset: invocation.methodName.offset,
    length: invocation.methodName.length,
    text: 'read',
  ),
];

/// Adds `parameter: ref.cancelSignal` to [arguments].
List<Edit> addCancelSignal(
  ArgumentList arguments,
  String parameter,
  String ref,
) => addArgument(arguments, parameter, '$ref.cancelSignal');

/// Adds `parameter: value` to [arguments].
List<Edit> addArgument(ArgumentList arguments, String parameter, String value) {
  final argument = '$parameter: $value';
  final close = arguments.rightParenthesis;
  if (arguments.arguments.isEmpty) {
    return [(offset: close.offset, length: 0, text: argument)];
  }
  final trailingComma = close.previous?.lexeme == ',';
  return [
    (
      offset: close.offset,
      length: 0,
      text: trailingComma ? '$argument, ' : ', $argument',
    ),
  ];
}

/// Adds a `concurrency:` policy to the `action` or `task` call [definition]:
/// for [typing] the newest call wins, otherwise a second one is ignored.
List<Edit> addPolicy(MethodInvocation definition, {required bool typing}) {
  final target = definition.target;
  final prefix = target == null ? '' : '${target.toSource()}.';
  final policy = typing ? 'restart' : 'drop';
  return addArgument(
    definition.argumentList,
    'concurrency',
    '${prefix}Concurrency.$policy',
  );
}

/// The name of the ref parameter of [callback] (the first one), or null.
String? refName(FunctionExpression callback) {
  final first = callback.parameters?.parameters.firstOrNull;
  return first?.name?.lexeme;
}

/// The widget classes [toOrvoWidget] converts.
const convertibleWidgets = {'StatelessWidget', 'ConsumerWidget'};

/// A `StatelessWidget` (or riverpod's `ConsumerWidget`) to an `OrvoWidget`:
/// the superclass, and `build(context)` / `build(context, WidgetRef ref)` to
/// `build(context, Ref ref)`. Null if [node] is not such a class.
List<Edit>? toOrvoWidget(ClassDeclaration node) {
  final superclass = node.extendsClause?.superclass;
  if (superclass == null ||
      !convertibleWidgets.contains(superclass.name.lexeme)) {
    return null;
  }
  final edits = <Edit>[
    (
      offset: superclass.name.offset,
      length: superclass.name.length,
      text: 'OrvoWidget',
    ),
  ];
  for (final member in node.body.members) {
    if (member is! MethodDeclaration || member.name.lexeme != 'build') {
      continue;
    }
    final params = member.parameters;
    if (params == null) continue;
    final list = params.parameters;
    if (list.length == 1) {
      edits.add((offset: list.first.end, length: 0, text: ', Ref ref'));
    } else if (list.length == 2) {
      final type = list[1].type;
      if (type != null) {
        edits.add((offset: type.offset, length: type.length, text: 'Ref'));
      }
    }
  }
  return edits;
}

/// Applies [edits] to [source] (for tests and previews).
String apply(String source, List<Edit> edits) {
  final sorted = [...edits]..sort((a, b) => b.offset.compareTo(a.offset));
  var out = source;
  for (final e in sorted) {
    out = out.replaceRange(e.offset, e.offset + e.length, e.text);
  }
  return out;
}

/// An `onRefresh` [callback] that only calls [invalidate] to
/// `() => ref.refresh(def)`.
List<Edit> invalidateToRefresh(
  FunctionExpression callback,
  MethodInvocation invalidate,
) {
  final target = invalidate.target;
  final def = invalidate.argumentList.arguments.first.toSource();
  final call = target == null ? 'refresh($def)' : '$target.refresh($def)';
  return [
    (offset: callback.offset, length: callback.length, text: '() => $call'),
  ];
}
