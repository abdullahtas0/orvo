/// Undo and redo for states (ADR-0032); exported from
/// `package:orvo/history.dart`.
library;

import 'dart:async';

import 'container.dart';
import 'defs.dart';

/// Records changes to [states] so they can be undone and redone:
///
/// ```dart
/// final title = state((ref) => '');
/// final body = state((ref) => '');
/// final editor = history([title, body], limit: 100);
///
/// // In a widget:
/// IconButton(
///   onPressed: ref.watch(editor.canUndo) ? () => ref.undo(editor) : null,
///   icon: const Icon(Icons.undo),
/// );
/// ```
///
/// - States that change in the same event (one flush) are one step: an
///   action that writes both [states] is undone at once.
/// - Undo and redo are not steps themselves. A change after an undo drops
///   what could be redone.
/// - Recording starts the first time the history is used: watching
///   [History.canUndo] or [History.canRedo], or calling `ref.undo`,
///   `ref.redo` or `ref.clearHistory`.
/// - At most [limit] steps are kept; the oldest go first.
History history(
  List<StateDef<Object?>> states, {
  int limit = 100,
  String? name,
}) {
  if (states.isEmpty) throw ArgumentError.value(states, 'states', 'is empty');
  if (limit < 1) throw ArgumentError.value(limit, 'limit', 'must be >= 1');
  return History._(List.unmodifiable(states), limit, name ?? 'history');
}

/// Undo and redo for a set of states. Create it with [history].
final class History {
  History._(this.states, this.limit, this.name);

  /// The states recorded.
  final List<StateDef<Object?>> states;

  /// Most steps kept.
  final int limit;

  /// The name shown in DevTools.
  final String name;

  late final StateDef<_HistoryEngine> _engine = state(
    (ref) => _HistoryEngine(ref.container, this),
    name: '$name (engine)',
  );

  late final StateDef<({int undo, int redo})> _counts = state(
    (ref) => (undo: 0, redo: 0),
    name: '$name (steps)',
  );

  /// Whether there is a step to undo.
  late final DerivedDef<bool> canUndo = derived((ref) {
    ref.read(_engine);
    return ref.watch(_counts).undo > 0;
  }, name: '$name.canUndo');

  /// Whether there is an undone step to redo.
  late final DerivedDef<bool> canRedo = derived((ref) {
    ref.read(_engine);
    return ref.watch(_counts).redo > 0;
  }, name: '$name.canRedo');
}

/// Undo and redo; exported from `package:orvo/history.dart`.
extension HistoryRef on Ref {
  /// Sets every state of the last step back to its value before the step
  /// (INV-52). Does nothing if there is no step.
  void undo(History history) => container.read(history._engine).undo();

  /// Sets every state of the last undone step to its value after the step.
  /// Does nothing if nothing was undone.
  void redo(History history) => container.read(history._engine).redo();

  /// Forgets every step.
  void clearHistory(History history) => container.read(history._engine).clear();
}

/// A change to one state within a step.
typedef _Change = ({Object? before, Object? after});

/// Records one [History] in one container.
final class _HistoryEngine {
  _HistoryEngine(this.container, this.history) {
    for (final def in history.states) {
      _stops.add(
        container.listen<Object?>(
          def,
          (previous, next) => _changed(def, previous, next),
        ),
      );
    }
    container.addDisposer(_dispose);
  }

  final OrvoContainer container;
  final History history;
  final List<void Function()> _stops = [];
  final List<Map<StateDef<Object?>, _Change>> _undo = [];
  final List<Map<StateDef<Object?>, _Change>> _redo = [];

  /// The step being collected: changes of the current event.
  Map<StateDef<Object?>, _Change>? _pending;

  /// Values undo or redo is writing: their listener calls are not changes.
  final Map<StateDef<Object?>, Object?> _applying = Map.identity();

  void _changed(StateDef<Object?> def, Object? previous, Object? next) {
    if (_applying.containsKey(def) && identical(_applying[def], next)) {
      _applying.remove(def);
      return;
    }
    final pending = _pending;
    if (pending == null) {
      _pending = {def: (before: previous, after: next)};
      // Listener calls of one flush run before this microtask.
      scheduleMicrotask(_closeStep);
    } else {
      final earlier = pending[def];
      pending[def] = (
        before: earlier == null ? previous : earlier.before,
        after: next,
      );
    }
  }

  void _closeStep() {
    final step = _pending;
    _pending = null;
    if (step == null || container.isDisposed) return;
    step.removeWhere((_, change) => identical(change.before, change.after));
    if (step.isEmpty) return;
    _undo.add(step);
    if (_undo.length > history.limit) _undo.removeAt(0);
    _redo.clear();
    _publish();
  }

  void undo() {
    _closeStep();
    if (_undo.isEmpty) return;
    final step = _undo.removeLast();
    _apply(step, before: true);
    _redo.add(step);
    _publish();
  }

  void redo() {
    _closeStep();
    if (_redo.isEmpty) return;
    final step = _redo.removeLast();
    _apply(step, before: false);
    _undo.add(step);
    _publish();
  }

  void clear() {
    _pending = null;
    _undo.clear();
    _redo.clear();
    _publish();
  }

  void _apply(Map<StateDef<Object?>, _Change> step, {required bool before}) {
    container.batch(() {
      for (final MapEntry(key: def, value: change) in step.entries) {
        final value = before ? change.before : change.after;
        if (identical(container.read(def), value)) continue;
        _applying[def] = value;
        container.set(def.to(value));
      }
    });
  }

  void _publish() {
    if (container.isDisposed) return;
    container.set(history._counts.to((undo: _undo.length, redo: _redo.length)));
  }

  void _dispose() {
    for (final stop in _stops) {
      stop();
    }
    _stops.clear();
  }
}
