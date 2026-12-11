// WatcherNode: tracks what a body reads and reports once per change, until
// tracked again. This is what widgets build on (Phase 0.x P1/P2).
import 'package:orvo/src/core/errors.dart';
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/scheduler.dart';
import 'package:test/test.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('reports once per change and stays silent until tracked again', () {
    final graph = Graph();
    final a = graph.source(0);
    var invalidations = 0;
    final watcher = graph.watcher(() => invalidations++);
    expect(watcher.track(() => a.value), 0);

    a.value = 1;
    a.value = 2;
    a.value = 3;
    expect(invalidations, 1, reason: 'one report until re-tracked');

    expect(watcher.track(() => a.value), 3);
    a.value = 4;
    expect(invalidations, 2);
  });

  test('does not report before it is first tracked', () {
    final graph = Graph();
    final a = graph.source(0);
    var invalidations = 0;
    graph.watcher(() => invalidations++);
    a.value = 1;
    expect(invalidations, 0);
  });

  test('re-tracking replaces the dependencies (INV-03)', () {
    final graph = Graph();
    final useLeft = graph.source(true);
    final left = graph.source(1);
    final right = graph.source(2);
    var invalidations = 0;
    final watcher = graph.watcher(() => invalidations++);
    int build() => useLeft.value ? left.value : right.value;

    watcher.track(build);
    expect(watcher.dependencies, [useLeft, left]);
    useLeft.value = false;
    watcher.track(build);
    expect(watcher.dependencies, [useLeft, right]);
    expect(left.observerCount, 0);

    left.value = 100;
    expect(invalidations, 1, reason: 'only the first switch');
  });

  test('a write undone inside a batch is not a change', () {
    final graph = Graph();
    final a = graph.source(1);
    var invalidations = 0;
    final watcher = graph.watcher(() => invalidations++)..track(() => a.value);
    graph.batch(() {
      a.value = 2;
      a.value = 1;
    });
    expect(invalidations, 0);
    expect(watcher.invalidationCount, 0);
  });

  test('a derived value that does not change does not report', () {
    final graph = Graph();
    final a = graph.source(1);
    final positive = graph.derived(() => a.value > 0);
    var invalidations = 0;
    graph.watcher(() => invalidations++).track(() => positive.value);
    a.value = 5;
    expect(invalidations, 0);
  });

  test('INV-20: after dispose it never reports and releases its '
      'dependencies', () {
    final graph = Graph();
    final a = graph.source(0);
    var invalidations = 0;
    final watcher = graph.watcher(() => invalidations++)..track(() => a.value);
    watcher.dispose();
    a.value = 1;
    expect(invalidations, 0);
    expect(a.observerCount, 0);
    expect(
      () => watcher.track(() => a.value),
      throwsA(isA<DisposedNodeError>()),
    );
  });

  test('INV-11: with the microtask scheduler, a burst of writes reports '
      'once, after the burst', () async {
    final graph = Graph(scheduler: const MicrotaskScheduler());
    final a = graph.source(0);
    var invalidations = 0;
    graph.watcher(() => invalidations++).track(() => a.value);
    for (var i = 1; i <= 100; i++) {
      a.value = i;
    }
    expect(invalidations, 0);
    await settle();
    expect(invalidations, 1);
  });

  test('a node changed during the tracked body is reported', () {
    final graph = Graph();
    final a = graph.source(0);
    var invalidations = 0;
    final watcher = graph.watcher(() => invalidations++);
    watcher.track(() {
      a.value; // read 0
      graph.untracked(() => a.value = 1); // changed while tracking
    });
    expect(invalidations, 1);
  });

  group('paused (ADR-0045, INV-66)', () {
    test('a paused watcher keeps a node live but not actively observed', () {
      final graph = Graph();
      final a = graph.source(0);
      final d = graph.derived(() => a.value + 1);
      var invalidations = 0;
      final watcher = graph.watcher(() => invalidations++);
      watcher.track(() => d.value);
      expect(graph.isActivelyObserved(a), isTrue);

      watcher.paused = true;
      expect(a.observerCount, 1, reason: 'still live: not released');
      expect(graph.isActivelyObserved(a), isFalse);
      expect(graph.isActivelyObserved(d), isFalse);

      a.value = 1;
      expect(invalidations, 1, reason: 'still told of changes');
    });

    test('one watcher that is not paused is enough', () {
      final graph = Graph();
      final a = graph.source(0);
      final hidden = graph.watcher(() {})..track(() => a.value);
      final shown = graph.watcher(() {})..track(() => a.value);
      hidden.paused = true;
      expect(graph.isActivelyObserved(a), isTrue);
      shown.paused = true;
      expect(graph.isActivelyObserved(a), isFalse);
      shown.dispose();
      expect(graph.isActivelyObserved(a), isFalse);
      hidden.dispose();
      expect(a.observerCount, 0);
    });

    test('an effect is never paused', () {
      final graph = Graph();
      final a = graph.source(0);
      graph.watcher(() {})
        ..track(() => a.value)
        ..paused = true;
      expect(graph.isActivelyObserved(a), isFalse);
      graph.effect(() => a.value);
      expect(graph.isActivelyObserved(a), isTrue);
    });

    test('resuming reports what it reads, through derived nodes, once', () {
      final graph = Graph();
      final a = graph.source(0);
      final b = graph.source(0);
      final d = graph.derived(() => a.value + b.value);
      final resumed = <Node<Object?>>[];
      graph.onResumed = resumed.add;
      final watcher = graph.watcher(() {})
        ..track(() => d.value + a.value)
        ..paused = true;
      expect(resumed, isEmpty);
      watcher.paused = false;
      expect(resumed, unorderedEquals(<Node<Object?>>[a, b, d]));
      expect(graph.isActivelyObserved(a), isTrue);
    });

    test('a disposed paused watcher no longer counts as paused', () {
      final graph = Graph();
      final a = graph.source(0);
      graph.watcher(() {})
        ..track(() => a.value)
        ..paused = true
        ..dispose();
      final other = graph.watcher(() {})..track(() => a.value);
      expect(graph.isActivelyObserved(a), isTrue);
      other.dispose();
    });
  });
}
