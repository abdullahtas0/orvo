/// The offline queue (ADR-0030).
library;

import 'dart:async';

import 'package:meta/meta.dart';

import '../core/errors.dart' show DisposedNodeError, PersistError;
import '../core/lifecycle.dart' show LifecycleHook, LifecycleTransition;
import '../core/observer.dart' show ValueDescriber;
import 'container.dart';
import 'defs.dart';
import 'persist.dart';

/// An action the queue can replay, with a stable [id] and a [codec] for its
/// argument, so a call stored before a restart finds its action again.
final class QueuedAction<A> {
  const QueuedAction._(
    this.action,
    this.id,
    this.codec,
    this._changes,
    this._reload,
  );

  /// The action.
  final ActionDef<A, Object?> action;

  /// Its stable name in storage. Keep it when you rename the action.
  final String id;

  /// Turns its argument into text and back.
  final PersistCodec<A> codec;

  final List<OptimisticChange<Object?>> Function(A argument)? _changes;
  final bool _reload;

  /// What a call with [argument] changes, or null if the action declares
  /// nothing. [restored]: its place among the calls of an earlier session.
  StandingChanges? _changesOf(Object owner, Object? argument, {int? restored}) {
    final changes = _changes;
    return changes == null
        ? null
        : StandingChanges(owner, changes(argument as A), restored: restored);
  }

  bool get _declaresChanges => _changes != null;

  Future<PendingCall> _encode(Object? argument) async =>
      PendingCall(id, await codec.encode(argument as A));

  Future<void> _run(Ref ref, String argument) async {
    final decoded = await codec.decode(argument);
    await ref.runOrThrow(action, decoded);
  }
}

/// Makes an action replayable by an [offlineQueue] (ADR-0030).
extension QueueableAction<A> on ActionDef<A, Object?> {
  /// This action for [offlineQueue]: [id] names it in storage (keep it when
  /// the action is renamed), [codec] stores its argument.
  ///
  /// An extension, not a function taking the action: the argument type
  /// comes from the action, so [codec]'s functions are typed by it.
  ///
  /// [changes] says what a call changes on screen, so its effect shows while
  /// it is queued, after a restart too (ADR-0054):
  ///
  /// ```dart
  /// sendLike.queued(
  ///   id: 'like',
  ///   codec: PersistCodec.string,
  ///   changes: (id) => [story(id).change((s) => s.liked ? s : s.like())],
  /// )
  /// ```
  ///
  /// - The changes (`def.change`, `family.changeEach`, from
  ///   `package:orvo/query.dart`) are on top of the server's data from
  ///   `ref.enqueue` until the call leaves the queue, in the order of the
  ///   calls. Targets created later show them too. The queue itself never
  ///   creates or loads a target.
  /// - When the call succeeds, its targets reload and the changes stay
  ///   until that data arrives, as with `ref.optimistic`; the action does
  ///   not need to invalidate them. With [reload] false the changes become
  ///   part of the data instead.
  /// - While the queue is blocked they stay. `ref.discardHead` undoes the
  ///   dropped call's changes only.
  /// - After a restart they show once the queue has started: read or watch
  ///   its `status` early.
  /// - A change may be applied to data that has it already, so make it safe
  ///   to repeat. It gets only the call's argument: a time or a new id
  ///   belongs in the argument.
  QueuedAction<A> queued({
    required String id,
    required PersistCodec<A> codec,
    List<OptimisticChange<Object?>> Function(A argument)? changes,
    bool reload = true,
  }) => QueuedAction._(this, id, codec, changes, reload);
}

/// A call waiting in an [OfflineQueue]: the action's id and its encoded
/// argument.
@immutable
final class PendingCall {
  /// A call to the action [action] with the encoded [argument].
  const PendingCall(this.action, this.argument);

  /// The id the action was queued under.
  final String action;

  /// The argument, as its codec encoded it.
  final String argument;

  @override
  bool operator ==(Object other) =>
      other is PendingCall &&
      other.action == action &&
      other.argument == argument;

  @override
  int get hashCode => Object.hash(action, argument);

  @override
  String toString() => 'PendingCall($action, $argument)';
}

/// What an [OfflineQueue] is doing.
@immutable
final class QueueStatus {
  const QueueStatus._(
    this.pending, {
    this.isReplaying = false,
    this.isBlocked = false,
    this.lastError,
  });

  /// The calls not yet done, oldest first.
  final List<PendingCall> pending;

  /// Whether the oldest call is running now.
  final bool isReplaying;

  /// Whether the queue stopped after its retry policy gave up on the oldest
  /// call. `ref.retryQueue` tries it again; `ref.discardHead` drops it.
  ///
  /// Also when it gave up on reading the calls an earlier session stored:
  /// [lastError] is a [PersistError] then, and [pending] does not have them.
  final bool isBlocked;

  /// The last failure of the oldest call, or of reading the stored calls (a
  /// [PersistError]); or null.
  final Object? lastError;

  @override
  String toString() =>
      'QueueStatus(${pending.length} pending'
      '${isReplaying ? ', replaying' : ''}'
      '${isBlocked ? ', blocked' : ''}'
      '${lastError != null ? ', error: $lastError' : ''})';
}

/// Calls made while offline, stored and replayed in order when the device
/// is online (ADR-0030). Made with [offlineQueue].
final class OfflineQueue {
  OfflineQueue._(this.key, List<QueuedAction<Object?>> actions, this.retry)
    : _byId = {for (final a in actions) a.id: a},
      _byAction = {for (final a in actions) a.action: a},
      _declaresChanges = actions.any((a) => a._declaresChanges) {
    if (_byId.length != actions.length) {
      throw ArgumentError('Two queued actions share an id');
    }
  }

  /// The storage key.
  final String key;

  /// How a failure while online is retried.
  final RetryPolicy retry;

  /// Whether any of its actions declares changes (ADR-0054).
  final bool _declaresChanges;

  final Map<String, QueuedAction<Object?>> _byId;
  final Map<ActionDef<Object?, Object?>, QueuedAction<Object?>> _byAction;

  late final StateDef<List<PendingCall>> _calls = persistedLog<PendingCall>(
    // A call queued while offline must survive the app being killed right
    // after: a log is stored at once, and never replaces stored calls that
    // are still being read (ADR-0030).
    key: key,
    codec: PersistCodec.json(
      (calls) => [
        for (final c in calls) {'a': c.action, 'x': c.argument},
      ],
      (json) => [
        for (final c in (json! as List<Object?>).cast<Map<String, Object?>>())
          PendingCall(c['a']! as String, c['x']! as String),
      ],
    ),
    name: '$key (calls)',
  );

  late final StateDef<QueueStatus> _status = state(
    // Starts from the stored calls, so the first read after a restart
    // shows them.
    (ref) => QueueStatus._(List.unmodifiable(ref.read(_calls))),
    name: '$key (status)',
  );

  /// The queue's engine in a container: created on first use, replays
  /// what an earlier session left.
  late final StateDef<_Engine> _engine = state(
    (ref) => _Engine(ref.container, this),
    name: '$key (engine)',
  );

  /// What the queue is doing. Watching it also starts replaying calls left
  /// from an earlier session.
  late final DerivedDef<QueueStatus> status = derived((ref) {
    ref.read(_engine);
    return ref.watch(_status);
  }, name: '$key (queue)');
}

/// Defines an offline queue (ADR-0030).
///
/// ```dart
/// final todoQueue = offlineQueue(
///   key: 'todos.queue',
///   actions: [
///     addTodo.queued(id: 'addTodo', codec: PersistCodec.json(...)),
///     deleteTodo.queued(id: 'deleteTodo', codec: PersistCodec.string),
///   ],
/// );
///
/// // Instead of ref.run(addTodo, todo):
/// await ref.enqueue(todoQueue, addTodo, todo);
/// ```
///
/// - `ref.enqueue` stores the call; it runs at once when online, otherwise
///   when [online] turns true, also after a restart.
/// - Calls run one at a time, in the order they were queued. A failure
///   while offline waits for the connection; a failure while online is
///   retried with [retry]. When [retry] gives up, the queue stops so later
///   calls do not run before the one they may depend on:
///   `ref.retryQueue` tries again, `ref.discardHead` drops the call.
/// - A call leaves the queue only after it succeeded, so a call may run
///   twice if the app dies right after the server applied it: make queued
///   actions safe to repeat (for example, with ids the client creates).
/// - [actions] lists what the queue can replay. [QueuedAction.id] names an
///   action in storage, so keep it when the action is renamed.
/// - The queue is stored with [persistStore] under [key]. With a store that
///   reads asynchronously, no call runs until the stored ones are read; calls
///   queued meanwhile run after them. Stored calls that cannot be read are
///   never written over: reading is retried with [retry], and when it gives
///   up the queue stops as for a call that fails.
OfflineQueue offlineQueue({
  required String key,
  required List<QueuedAction<Object?>> actions,
  RetryPolicy retry = const RetryPolicy.exponential(),
}) => OfflineQueue._(key, actions, retry);

/// Runs one queue in one container.
final class _Engine implements DebugInspectable {
  _Engine(this.container, this.queue) {
    _stopOnline = container.listen<bool>(online, (previous, next) {
      if (next) _pump();
    });
    // A store that was locked in the background can be read now.
    _visible = container.lifecycle.on(LifecycleTransition.visible, () {
      if (_blocked && container.unreadOf(queue._calls) != null) retry();
    });
    container
      ..addDisposer(_dispose)
      ..addInspectable(this);
    // Not during the read that created it: a derived computation may be
    // running, and it may not write.
    scheduleMicrotask(_pump);
  }

  final OrvoContainer container;
  final OfflineQueue queue;
  late final void Function() _stopOnline;
  late final LifecycleHook _visible;
  bool _running = false;
  bool _blocked = false;
  bool _disposed = false;
  int _attempt = 0;
  Object? _lastError;
  Timer? _retryTimer;

  /// The store is still being read: the oldest call is not known yet.
  bool _restoring = false;

  /// Done when every call given to [enqueue] so far is in the queue.
  Future<void>? _adding;

  /// What each queued call changes on screen; null while its argument is
  /// being decoded, and for one that changes nothing.
  final Map<PendingCall, StandingChanges?> _changes = Map.identity();

  /// The calls whose argument is being decoded for [_changes]. Never fails.
  final Map<PendingCall, Future<void>> _decoding = Map.identity();

  /// How many calls of an earlier session were found so far.
  int _restored = 0;

  List<PendingCall> get _calls => container.read(queue._calls);

  void _publish() {
    if (_disposed) return;
    container.batch(() {
      _showChanges();
      container.set(
        queue._status.to(
          QueueStatus._(
            List.unmodifiable(_calls),
            isReplaying: _running,
            isBlocked: _blocked,
            lastError: _lastError,
          ),
        ),
      );
    });
  }

  /// Shows the changes of the calls in the queue, in order (INV-74).
  void _showChanges() {
    if (!queue._declaresChanges) return;
    final calls = _calls;
    final queued = Set<PendingCall>.identity()..addAll(calls);
    _changes.removeWhere((call, _) => !queued.contains(call));
    for (final call in calls) {
      if (!_changes.containsKey(call)) _decodeChanges(call);
    }
    container.showStanding(this, [for (final call in calls) ?_changes[call]]);
  }

  /// Finds what [call], left by an earlier session, changes.
  void _decodeChanges(PendingCall call) {
    _changes[call] = null;
    final restored = _restored++;
    final action = queue._byId[call.action];
    if (action == null || !action._declaresChanges) return;
    void decoded(Object? argument) {
      try {
        _changes[call] = action._changesOf(this, argument, restored: restored);
      } on Object catch (error, stackTrace) {
        // The call itself can still run.
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }

    // One that cannot be decoded blocks the queue when its turn comes, and
    // is reported there.
    try {
      final argument = action.codec.decode(call.argument);
      if (argument is! Future<Object?>) return decoded(argument);
      _decoding[call] = argument.then(
        (value) {
          _decoding.remove(call);
          if (_disposed || !_changes.containsKey(call)) return;
          decoded(value);
          _showChanges();
        },
        onError: (Object _) {
          // Not returned: this future would wait for itself.
          _decoding.remove(call);
        },
      );
    } on Object {
      return;
    }
  }

  Future<void> enqueue(QueuedAction<Object?> action, Object? argument) {
    final added = _add(_adding, action, argument);
    // A call that cannot be encoded does not hold up the next.
    final done = added.then<void>((_) {}, onError: (Object _) {});
    _adding = done;
    done.then((_) {
      if (identical(_adding, done)) _adding = null;
    });
    return added.then((stored) => stored.done);
  }

  /// Appends a call after the ones [before] it. `done` completes when the
  /// call is in the store.
  Future<({Future<void>? done})> _add(
    Future<void>? before,
    QueuedAction<Object?> action,
    Object? argument,
  ) async {
    final encoded = action._encode(argument);
    // Now, like the encoding: the caller may change the argument later. A
    // call whose changes cannot be made is not queued.
    final StandingChanges? changes;
    try {
      changes = action._changesOf(this, argument);
    } on Object {
      encoded.ignore();
      rethrow;
    }
    if (before != null) {
      // Its error is for the caller, after the calls before it.
      encoded.ignore();
      await before;
    }
    final call = await encoded;
    // The call is not stored, and its caller must not think it is.
    if (_disposed) throw DisposedNodeError(queue.key);
    container.batch(() {
      _changes[call] = changes;
      container.update(queue._calls, (calls) => [...calls, call]);
      _publish();
    });
    final saving = container.savingOf(queue._calls);
    _pump();
    return (done: saving);
  }

  void _pump() {
    if (_disposed || _running || _blocked) return;
    _publish();
    if (_restoring) return;
    if (container.unreadOf(queue._calls) != null) {
      // Waiting to read again.
      if (_retryTimer != null) return;
      container.readAgain(queue._calls);
    }
    final restoring = container.restoringOf(queue._calls);
    if (restoring != null) {
      _restoring = true;
      restoring.then((_) {
        _restoring = false;
        if (!_disposed) _read();
      });
      return;
    }
    final calls = _calls;
    if (calls.isEmpty || !container.read(online)) return;
    final head = calls.first;
    final action = queue._byId[head.action];
    _running = true;
    _publish();
    final Future<void> run = action == null
        ? Future.error(StateError('No queued action with id "${head.action}"'))
        : action._run(container, head.argument);
    run.then(
      (_) async {
        // Its changes settle, so they must be known by now.
        final decoding = _decoding[head];
        if (decoding != null) await decoding;
        if (_disposed) return;
        _running = false;
        _attempt = 0;
        _lastError = null;
        // The head may have been discarded meanwhile; remove it only if it
        // is still first.
        final now = _calls;
        if (now.isNotEmpty && identical(now.first, head)) {
          final changes = _changes.remove(head);
          container.batch(() {
            container.set(queue._calls.to(now.sublist(1)));
            if (changes != null) {
              container.settleStanding(changes, reload: action!._reload);
            }
            _publish();
          });
        }
        _pump();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_disposed) return;
        _running = false;
        _lastError = error;
        if (!container.read(online)) {
          // Waits for the connection (the online listener).
          _publish();
          return;
        }
        final delay = action == null
            ? null
            : queue.retry.delayFor(_attempt, error);
        if (delay == null) {
          _blocked = true;
          _publish();
          return;
        }
        _attempt++;
        _publish();
        _retryTimer = Timer(delay, () {
          _retryTimer = null;
          _pump();
        });
      },
    );
  }

  /// The store has answered. Calls it could not read are retried like a
  /// call that failed: none runs before them.
  void _read() {
    final unread = container.unreadOf(queue._calls);
    if (unread == null) {
      if (_lastError is PersistError) {
        _lastError = null;
        _attempt = 0;
      }
      _pump();
      return;
    }
    _lastError = unread;
    final delay = queue.retry.delayFor(_attempt, unread.cause);
    if (delay == null) {
      _blocked = true;
    } else {
      _attempt++;
      _retryTimer = Timer(delay, () {
        _retryTimer = null;
        _pump();
      });
    }
    _publish();
  }

  void retry() {
    _blocked = false;
    _attempt = 0;
    _retryTimer?.cancel();
    _retryTimer = null;
    _pump();
  }

  void discardHead() {
    if (_running || container.restoringOf(queue._calls) != null) return;
    if (container.unreadOf(queue._calls) != null) {
      // Only once the queue stopped: until then they may still be read.
      if (!_blocked) return;
      container.discardUnread(queue._calls);
    } else {
      final calls = _calls;
      if (calls.isNotEmpty) container.set(queue._calls.to(calls.sublist(1)));
    }
    _blocked = false;
    _attempt = 0;
    _lastError = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _pump();
  }

  /// The queue in DevTools (ADR-0033).
  @override
  Map<String, Object?> debugJson(ValueDescriber describe) => {
    'kind': 'offlineQueue',
    'label': queue.key,
    'calls': [for (final c in _calls) c.action],
    'replaying': _running,
    'blocked': _blocked,
    'online': container.peekIfCreated(online) ?? true,
    if (_lastError != null) 'error': '${_lastError.runtimeType}: $_lastError',
  };

  /// `retry` or `discardHead`, from DevTools.
  @override
  void debugAction(String action) => switch (action) {
    'retry' => retry(),
    'discardHead' => discardHead(),
    _ => throw ArgumentError.value(action, 'action'),
  };

  void _dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _stopOnline();
    _visible.cancel();
  }
}

/// Runs actions through an [OfflineQueue] (ADR-0030).
extension OfflineQueueing on Ref {
  /// Adds a call of [action] with [argument] to [queue]. It runs when the
  /// device is online, in order after the calls queued before it.
  ///
  /// Completes once the store has saved the call, which waits until the calls
  /// an earlier session stored can be read. A save that fails is
  /// reported as a [PersistError] and tried again with the next change; the
  /// call is in the queue all the same.
  ///
  /// Throws an [ArgumentError] if [queue] does not list [action]. Fails with
  /// a [DisposedNodeError] if the container is disposed before the call is in
  /// the queue, or while the stored calls cannot be read.
  Future<void> enqueue<A>(
    OfflineQueue queue,
    ActionDef<A, Object?> action,
    A argument,
  ) {
    final queued = queue._byAction[action];
    if (queued == null) {
      throw ArgumentError.value(
        action,
        'action',
        'is not one of the queue\'s actions (action.queued(...))',
      );
    }
    return container.read(queue._engine).enqueue(queued, argument);
  }

  /// After the queue stopped on a call its retry policy gave up on, tries
  /// that call again. Reads the stored calls again if they could not be read.
  void retryQueue(OfflineQueue queue) => container.read(queue._engine).retry();

  /// Drops the oldest call (for example one the server rejects for good)
  /// and goes on with the next. Does nothing while that call is running, or
  /// while the stored calls are still being read.
  ///
  /// If the queue stopped because the stored calls could not be read, gives
  /// those up instead and goes on with the ones queued since.
  void discardHead(OfflineQueue queue) =>
      container.read(queue._engine).discardHead();
}
