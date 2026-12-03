/// Time travel for the DevTools extension (ADR-0032): the state writes of a
/// container and its scopes, and going back to any of them.
///
/// Pure Dart (ADR-0004).
library;

import 'package:meta/meta.dart';

import '../api/container.dart';
import '../api/defs.dart';
import '../core/observer.dart';

/// One recorded state write.
final class StateWriteEntry {
  StateWriteEntry._(
    this.index,
    this.owner,
    this.def,
    this.previous,
    this.next,
    this.at,
  );

  /// Position since recording started; stays the same when older entries
  /// are dropped.
  final int index;

  /// The container whose state was written.
  final OrvoContainer owner;

  /// The state written.
  final StateDef<Object?> def;

  /// Its value before the write.
  final Object? previous;

  /// Its value after the write.
  final Object? next;

  /// When it was written.
  final DateTime at;
}

/// Records the state writes of one container (and its scopes) and travels
/// back to any of them (INV-53).
@internal
final class TimeTravel {
  /// Starts recording [container]'s state writes. At most [limit] entries
  /// are kept.
  TimeTravel(this.container, {this.limit = 500, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    container.stateWriteRecorder = _record;
  }

  /// The container recorded, with its scopes.
  final OrvoContainer container;

  /// Most entries kept.
  final int limit;
  final DateTime Function() _clock;
  final List<StateWriteEntry> _entries = [];
  int _nextIndex = 0;

  /// The index of the entry the app shows, or null for the latest state.
  int? _cursor;

  /// The entries kept, oldest first.
  List<StateWriteEntry> get entries => List.unmodifiable(_entries);

  /// The index travelled to, or null when showing the latest state.
  int? get cursor => _cursor;

  /// Stops recording; travelling still works on what was recorded.
  void stop() {
    container.stateWriteRecorder = null;
  }

  /// Records again after [stop].
  void resume() {
    container.stateWriteRecorder = _record;
  }

  void _record(
    OrvoContainer owner,
    StateDef<Object?> def,
    Object? previous,
    Object? next,
  ) {
    final cursor = _cursor;
    if (cursor != null) {
      // A new write while in the past: the future is gone, as in an
      // editor's undo. What the app shows now is the new present.
      _entries.removeWhere((e) => e.index > cursor);
      _cursor = null;
    }
    _entries.add(
      StateWriteEntry._(_nextIndex++, owner, def, previous, next, _clock()),
    );
    if (_entries.length > limit) _entries.removeAt(0);
  }

  /// Sets every recorded state to its value right after entry [index]
  /// (INV-53), or to its latest value if [index] is null.
  void travelTo(int? index) {
    if (index != null && !_entries.any((e) => e.index == index)) {
      throw ArgumentError.value(index, 'index', 'no such entry');
    }
    final target = index ?? (_entries.isEmpty ? -1 : _entries.last.index);
    // Per (owner, state): the last write at or before the target, else the
    // value before the first write after it.
    final values = <(OrvoContainer, StateDef<Object?>), Object?>{};
    for (final e in _entries) {
      final key = (e.owner, e.def);
      if (e.index <= target) {
        values[key] = e.next;
      } else if (!values.containsKey(key)) {
        values[key] = e.previous;
      }
    }
    // restoreState bypasses the recorder: travelling is not a write.
    container.batch(() {
      for (final MapEntry(key: (owner, def), :value) in values.entries) {
        owner.restoreState(def, value);
      }
    });
    _cursor = index == null || _isLast(index) ? null : index;
  }

  bool _isLast(int index) =>
      _entries.isNotEmpty && _entries.last.index == index;

  /// The `ext.orvo.history` response: entries described like observer
  /// events (type only by default, sensitive states redacted, INV-51).
  Map<String, Object?> toJson(ValueDescriber describe) => {
    'cursor': _cursor,
    'entries': [
      for (final e in _entries)
        {
          'index': e.index,
          'label': e.def.name ?? 'state',
          'at': e.at.toIso8601String(),
          'previous': e.def.sensitive ? redactedValue : describe(e.previous),
          'next': e.def.sensitive ? redactedValue : describe(e.next),
          if (!identical(e.owner, container)) 'scoped': true,
        },
    ],
  };
}
