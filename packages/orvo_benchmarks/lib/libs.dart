// One interface over orvo, riverpod, preact_signals and MobX, so every workload is
// written once and runs unchanged on each library. Each adapter uses the
// library's idiomatic API.
//
// Phase 0: orvo has no public API yet, so the core is used directly.
// ignore_for_file: implementation_imports
library;

import 'package:alien_signals/alien_signals.dart' as alien;
import 'package:alien_signals/preset.dart' as alien_preset;
import 'package:mobx/mobx.dart' as mobx;
import 'package:orvo/src/core/graph.dart' as orvo;
import 'package:orvo/src/core/scheduler.dart' as orvo;
import 'package:preact_signals/preact_signals.dart' as sig;
import 'package:riverpod/legacy.dart' as rp_legacy;
import 'package:riverpod/misc.dart' as rp_misc;
import 'package:riverpod/riverpod.dart' as rp;

/// Reads a node inside a derived computation (and tracks it).
typedef Reader = int Function(Object node);

abstract class ReactiveLib {
  String get name;

  /// Whether [batch] really defers notifications.
  bool get hasBatch;

  Object source(int initial);
  Object derived(int Function(Reader read) compute);

  /// Calls [onChange] with the new value whenever [node] changes. Calls made
  /// during setup are not counted by the benchmarks.
  void listen(Object node, void Function(int value) onChange);

  void write(Object node, int value);
  int read(Object node);
  void batch(void Function() body);

  /// Waits until every pending notification has been delivered.
  Future<void> settle();
  void dispose();
}

final class OrvoLib implements ReactiveLib {
  OrvoLib({this.microtask = false})
    : graph = orvo.Graph(
        scheduler: microtask
            ? const orvo.MicrotaskScheduler()
            : const orvo.SyncScheduler(),
      );

  final bool microtask;
  final orvo.Graph graph;
  final List<orvo.EffectNode> _effects = [];

  @override
  String get name => microtask ? 'orvo (microtask)' : 'orvo (sync)';

  @override
  bool get hasBatch => true;

  @override
  Object source(int initial) => graph.source(initial);

  @override
  Object derived(int Function(Reader read) compute) =>
      graph.derived(() => compute((node) => (node as orvo.Node<int>).value));

  @override
  void listen(Object node, void Function(int value) onChange) {
    final n = node as orvo.Node<int>;
    var first = true;
    _effects.add(
      graph.effect(() {
        final value = n.value;
        if (first) {
          first = false;
        } else {
          onChange(value);
        }
      }),
    );
  }

  @override
  void write(Object node, int value) =>
      (node as orvo.SourceNode<int>).value = value;

  @override
  int read(Object node) => (node as orvo.Node<int>).peek();

  @override
  void batch(void Function() body) => graph.batch(body);

  @override
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  @override
  void dispose() {
    for (final effect in _effects) {
      effect.dispose();
    }
  }
}

final class SignalsLib implements ReactiveLib {
  final List<void Function()> _disposers = [];

  @override
  String get name => 'preact_signals 7.0.0';

  @override
  bool get hasBatch => true;

  @override
  Object source(int initial) => sig.signal(initial);

  @override
  Object derived(int Function(Reader read) compute) => sig.computed(
    () => compute((node) => (node as sig.ReadonlySignal<int>).value),
  );

  @override
  void listen(Object node, void Function(int value) onChange) {
    final n = node as sig.ReadonlySignal<int>;
    var first = true;
    _disposers.add(
      sig.effect(() {
        final value = n.value;
        if (first) {
          first = false;
        } else {
          onChange(value);
        }
      }),
    );
  }

  @override
  void write(Object node, int value) => (node as sig.Signal<int>).value = value;

  @override
  int read(Object node) => (node as sig.ReadonlySignal<int>).peek();

  @override
  void batch(void Function() body) => sig.batch(body);

  @override
  Future<void> settle() async {}

  @override
  void dispose() {
    for (final dispose in _disposers) {
      dispose();
    }
  }
}

/// alien_signals 2.5.0, the fastest Dart signals library in the community
/// reactivity benchmark (ADR-0024), with its own API: `signal`, `computed`,
/// `effect`, `startBatch`/`endBatch`. An untracked read clears the active
/// subscriber around the read, as the library's own `untracked` helpers do.
final class AlienLib implements ReactiveLib {
  final List<alien.Effect> _effects = [];

  @override
  String get name => 'alien_signals 2.5.0';

  @override
  bool get hasBatch => true;

  @override
  Object source(int initial) => alien.signal(initial);

  @override
  Object derived(int Function(Reader read) compute) =>
      alien.computed<int>((_) => compute(_read));

  static int _read(Object node) => (node as alien.Signal<int>)();

  @override
  void listen(Object node, void Function(int value) onChange) {
    final n = node as alien.Signal<int>;
    var first = true;
    _effects.add(
      alien.effect(() {
        final value = n();
        if (first) {
          first = false;
        } else {
          onChange(value);
        }
      }),
    );
  }

  @override
  void write(Object node, int value) =>
      (node as alien.WritableSignal<int>).set(value);

  @override
  int read(Object node) {
    final previous = alien_preset.setActiveSub();
    try {
      return (node as alien.Signal<int>)();
    } finally {
      alien_preset.setActiveSub(previous);
    }
  }

  @override
  void batch(void Function() body) {
    alien.startBatch();
    try {
      body();
    } finally {
      alien.endBatch();
    }
  }

  @override
  Future<void> settle() async {}

  @override
  void dispose() {
    for (final stop in _effects) {
      stop();
    }
  }
}

final class RiverpodLib implements ReactiveLib {
  final rp.ProviderContainer container = rp.ProviderContainer();

  @override
  String get name => 'riverpod 3.5.0';

  @override
  bool get hasBatch => false;

  @override
  Object source(int initial) => rp_legacy.StateProvider<int>((ref) => initial);

  @override
  Object derived(int Function(Reader read) compute) => rp.Provider<int>(
    (ref) =>
        compute((node) => ref.watch(node as rp_misc.ProviderListenable<int>)),
  );

  @override
  void listen(Object node, void Function(int value) onChange) {
    container.listen<int>(
      node as rp_misc.ProviderListenable<int>,
      (previous, next) => onChange(next),
    );
  }

  @override
  void write(Object node, int value) =>
      container.read((node as rp_legacy.StateProvider<int>).notifier).state =
          value;

  @override
  int read(Object node) =>
      container.read(node as rp_misc.ProviderListenable<int>);

  /// Riverpod has no batch; the body runs as is.
  @override
  void batch(void Function() body) => body();

  @override
  Future<void> settle() => container.pump();

  @override
  void dispose() => container.dispose();
}

/// Fresh instances of every library under test.
List<ReactiveLib Function()> allLibs() => [
  OrvoLib.new,
  () => OrvoLib(microtask: true),
  SignalsLib.new,
  AlienLib.new,
  RiverpodLib.new,
  MobxLib.new,
];

/// MobX 2.7.0 with its idiomatic API: `Observable`, `Computed`, `reaction`,
/// writes in `runInAction`. Computed values use `keepAlive: true`: by
/// default MobX does not cache a computed value that nothing observes and
/// recomputes it on every read, while the other libraries cache it. Without
/// it the read-after-write workloads would measure that difference only.
final class MobxLib implements ReactiveLib {
  final List<mobx.ReactionDisposer> _disposers = [];

  @override
  String get name => 'mobx 2.7.0';

  @override
  bool get hasBatch => true;

  @override
  Object source(int initial) => mobx.Observable<int>(initial);

  @override
  Object derived(int Function(Reader read) compute) =>
      mobx.Computed<int>(() => compute(_read), keepAlive: true);

  static int _read(Object node) => switch (node) {
    mobx.Observable<int>() => node.value,
    mobx.Computed<int>() => node.value,
    _ => throw ArgumentError(node),
  };

  @override
  void listen(Object node, void Function(int value) onChange) {
    _disposers.add(mobx.reaction<int>((_) => _read(node), onChange));
  }

  @override
  void write(Object node, int value) =>
      mobx.runInAction(() => (node as mobx.Observable<int>).value = value);

  @override
  int read(Object node) => _read(node);

  @override
  void batch(void Function() body) => mobx.runInAction(body);

  @override
  Future<void> settle() async {}

  @override
  void dispose() {
    for (final dispose in _disposers) {
      dispose();
    }
  }
}
