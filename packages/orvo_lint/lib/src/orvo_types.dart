// Recognizing orvo's API in resolved code: by declaring library, never by
// name alone, so a user's own `Ref` or `state` is not mistaken for orvo's.
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Whether [element] is declared in package:orvo.
bool isFromOrvo(Element? element) =>
    element?.library?.uri.toString().startsWith('package:orvo/') ?? false;

/// Whether [type] is orvo's `Ref`, or a type that implements it.
bool isOrvoRef(DartType? type) {
  if (type is! InterfaceType) return false;
  bool isRef(InterfaceType t) =>
      t.element.name == 'Ref' && isFromOrvo(t.element);
  return isRef(type) || type.allSupertypes.any(isRef);
}

/// Whether [type] is orvo's `CancelSignal`.
bool isCancelSignal(DartType? type) =>
    type is InterfaceType &&
    type.element.name == 'CancelSignal' &&
    isFromOrvo(type.element);

/// Whether [type] is orvo's `ActionDef`.
bool isActionDef(DartType? type) =>
    type is InterfaceType &&
    type.element.name == 'ActionDef' &&
    isFromOrvo(type.element);

/// How a call can be cancelled, and what to pass it from an orvo ref.
enum CancelKind {
  /// orvo's own `CancelSignal`: `ref.cancelSignal`.
  signal,

  /// package:http's `abortTrigger`: `ref.cancelSignal.whenCancelled`.
  httpAbort,

  /// Dio's `CancelToken`: a token cancelled by `ref.cancelSignal`.
  dioToken,
}

/// Whether [element] is declared in [package].
bool isFrom(Element? element, String package) =>
    element?.library?.uri.toString().startsWith('package:$package/') ?? false;

/// How a parameter of [type] named [name] declared by [declaredBy] cancels
/// the call, or null if it does not.
CancelKind? cancelKindOf(DartType? type, String name, Element? declaredBy) {
  if (isCancelSignal(type)) return CancelKind.signal;
  if (type is InterfaceType &&
      type.element.name == 'CancelToken' &&
      isFrom(type.element, 'dio')) {
    return CancelKind.dioToken;
  }
  if (name == 'abortTrigger' && isFrom(declaredBy, 'http')) {
    return CancelKind.httpAbort;
  }
  return null;
}

/// Whether [type] is orvo's `AsyncValue` (or one of its states).
bool isAsyncValue(DartType? type) {
  if (type is! InterfaceType) return false;
  bool isIt(InterfaceType t) =>
      t.element.name == 'AsyncValue' && isFromOrvo(t.element);
  return isIt(type) || type.allSupertypes.any(isIt);
}

/// orvo's functions that create a definition.
const definitionFactories = {
  'task',
  'stream',
  'state',
  'derived',
  'asyncDerived',
  'action',
  'family',
  'query',
  'paged',
  'persisted',
  'restorable',
  'history',
  'offlineQueue',
};

/// orvo's functions whose callback gets a ref with a `cancelSignal`.
const cancellableFactories = {
  'asyncDerived',
  'query',
  'action',
  'task',
  'stream',
  'paged',
};

/// Whether [node] calls one of orvo's top-level functions named in [names],
/// directly or through an import prefix (`orvo.derived(...)`).
bool callsOrvoFunction(MethodInvocation node, Set<String> names) {
  final target = node.target;
  return (target == null ||
          target is SimpleIdentifier && target.element is PrefixElement) &&
      names.contains(node.methodName.name) &&
      isFromOrvo(node.methodName.element);
}

/// The name of the orvo definition whose callback is the nearest one
/// enclosing [node] (`'query'`, `'action'`, ...), or null. Closures that
/// are not an orvo definition's callback (a `map`, a `then`) are passed
/// through; a `family`'s callback, which only makes the definition, is too.
String? nearestOrvoDefinition(AstNode node) {
  for (AstNode? n = node.parent; n != null; n = n.parent) {
    if (n is FunctionExpression) {
      final call = n.parent?.parent;
      if (call is MethodInvocation &&
          n.parent is ArgumentList &&
          call.methodName.name != 'family' &&
          callsOrvoFunction(call, definitionFactories)) {
        return call.methodName.name;
      }
    }
  }
  return null;
}

/// The closure passed to an orvo function in [names] that encloses [node],
/// or null.
FunctionExpression? enclosingOrvoCallback(AstNode node, Set<String> names) {
  for (AstNode? n = node.parent; n != null; n = n.parent) {
    if (n is FunctionExpression) {
      final call = n.parent?.parent;
      if (call is MethodInvocation &&
          n.parent is ArgumentList &&
          callsOrvoFunction(call, names)) {
        return n;
      }
    }
  }
  return null;
}
