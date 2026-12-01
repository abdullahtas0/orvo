/// Node definitions: what a piece of state is, independent of where it
/// lives. Values live in an [OrvoContainer]; the same definition has one
/// node per container, created on first use (ADR-0005).
library;

import '../core/graph.dart' show Equality;
import 'container.dart';

/// A definition of a node of type [T].
sealed class NodeDef<T> {
  NodeDef._(this.name, this.equals, this.sensitive);

  /// Used in errors, diagnostics and DevTools.
  final String? name;

  /// Decides whether a new value is a change; defaults to `==`.
  final Equality<T>? equals;

  /// Whether observers must never see this node's value.
  final bool sensitive;

  @override
  String toString() => name ?? '$runtimeType#${identityHashCode(this)}';
}

/// A writable value. Its initial value is computed on first use.
final class StateDef<T> extends NodeDef<T> {
  StateDef._(this.initial, String? name, Equality<T>? equals, bool sensitive)
    : super._(name, equals, sensitive);

  /// Computes the initial value. [Ref.watch] here is a one-time read: the
  /// value is not recomputed when what it read changes.
  final T Function(Ref ref) initial;

  /// Replaces the initial value in one container (tests, scopes).
  Override overrideWithValue(T value) => Override._(this, (_) => value);
}

/// A value computed from other nodes, recomputed only when something it
/// watched changes.
final class DerivedDef<T> extends NodeDef<T> {
  DerivedDef._(this.compute, String? name, Equality<T>? equals, bool sensitive)
    : super._(name, equals, sensitive);

  /// Computes the value; use [Ref.watch] to depend on other nodes.
  final T Function(Ref ref) compute;

  /// Replaces the computation in one container (tests, scopes).
  Override overrideWith(T Function(Ref ref) compute) =>
      Override._(this, compute);

  /// Replaces the value with a constant in one container.
  Override overrideWithValue(T value) => Override._(this, (_) => value);
}

/// Replaces a definition's initial value or computation in one container.
final class Override {
  Override._(this.def, this.create);

  /// The definition being replaced.
  final NodeDef<Object?> def;

  /// Creates the replacement value.
  final Object? Function(Ref ref) create;
}

/// Defines a writable value.
///
/// ```dart
/// final counter = state((ref) => 0, name: 'counter');
/// ```
StateDef<T> state<T>(
  T Function(Ref ref) initial, {
  String? name,
  Equality<T>? equals,
  bool sensitive = false,
}) => StateDef<T>._(initial, name, equals, sensitive);

/// Defines a value computed from other nodes.
///
/// ```dart
/// final doubled = derived((ref) => ref.watch(counter) * 2);
/// ```
DerivedDef<T> derived<T>(
  T Function(Ref ref) compute, {
  String? name,
  Equality<T>? equals,
  bool sensitive = false,
}) => DerivedDef<T>._(compute, name, equals, sensitive);
