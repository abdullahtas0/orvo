// Graph snapshots for DevTools (ADR-0015): edges, freshness, privacy, and
// no side effects.
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/observer.dart';
import 'package:orvo/src/core/scheduler.dart';
import 'package:test/test.dart';

final class Recorder implements GraphObserver {
  final List<GraphEvent> events = [];

  @override
  void onEvent(GraphEvent event) => events.add(event);
}

/// Holds the flush until [run] is called.
final class ManualScheduler implements FlushScheduler {
  void Function()? _flush;

  @override
  void schedule(void Function() flush) => _flush = flush;

  void run() {
    final flush = _flush;
    _flush = null;
    flush?.call();
  }
}

NodeSnapshot entry(GraphSnapshot snapshot, String label) =>
    snapshot.nodes.singleWhere((n) => n.node.label == label);

List<String> labels(List<NodeRef> refs) => [for (final r in refs) r.label];

void main() {
  test('reports every reachable node and effect with both edge directions', () {
    final graph = Graph();
    final a = graph.source(1, label: 'a');
    final b = graph.source(2, label: 'b');
    final sum = graph.derived(() => a.value + b.value, label: 'sum');
    final doubled = graph.derived(() => sum.value * 2, label: 'doubled');
    graph.effect(() => doubled.value, label: 'log');

    // Starting from one source finds the whole connected graph.
    final snapshot = inspectGraph([a]);
    expect(snapshot.nodes.map((n) => n.node.label), [
      'a',
      'b',
      'sum',
      'doubled',
      'log',
    ]);
    expect(labels(entry(snapshot, 'sum').dependencies), ['a', 'b']);
    expect(labels(entry(snapshot, 'sum').dependents), ['doubled']);
    expect(labels(entry(snapshot, 'a').dependents), ['sum']);
    expect(labels(entry(snapshot, 'doubled').dependents), ['log']);
    expect(labels(entry(snapshot, 'log').dependencies), ['doubled']);
    expect(entry(snapshot, 'log').node.kind, 'effect');
    for (final n in snapshot.nodes) {
      expect(n.state, 'clean', reason: n.node.label);
    }
  });

  test('a dynamic dependency change is reflected in the edges', () {
    final graph = Graph();
    final useA = graph.source(true, label: 'useA');
    final a = graph.source(1, label: 'a');
    final b = graph.source(2, label: 'b');
    final pick = graph.derived(
      () => useA.value ? a.value : b.value,
      label: 'pick',
    );
    graph.effect(() => pick.value, label: 'e');
    expect(labels(entry(inspectGraph([pick]), 'pick').dependencies), [
      'useA',
      'a',
    ]);

    useA.value = false;
    // `a` is no longer connected to `pick`, so it is passed as a root.
    final snapshot = inspectGraph([pick, a]);
    expect(labels(entry(snapshot, 'pick').dependencies), ['useA', 'b']);
    expect(entry(snapshot, 'a').dependents, isEmpty);
  });

  test('taking a snapshot computes nothing, commits nothing and emits no '
      'events', () {
    final recorder = Recorder();
    final scheduler = ManualScheduler();
    final graph = Graph(observer: recorder, scheduler: scheduler);
    final a = graph.source(1, label: 'a');
    final lonely = graph.source(10, label: 'lonely');
    final d = graph.derived(() => a.value + 1, label: 'd');
    final e = graph.effect(() => d.value, label: 'e');
    scheduler.run();

    a.value = 5; // propagates marks; the effect waits for the flush
    lonely.value = 11; // nobody reads it: stays pending (ADR-0018)
    final computed = d.computeCount;
    final runs = e.runCount;
    recorder.events.clear();

    final snapshot = inspectGraph([a, lonely]);
    expect(recorder.events, isEmpty);
    expect(d.computeCount, computed);
    expect(e.runCount, runs);

    // A source write marks dependents `check` (the write may still be
    // undone, ADR-0018); either way the node is not clean.
    expect(entry(snapshot, 'd').state, isIn(['check', 'dirty']));
    expect(entry(snapshot, 'e').state, isNot('clean'));
    expect(entry(snapshot, 'lonely').state, 'pending');
    expect(entry(snapshot, 'lonely').version, 0);

    // The graph behaves exactly as if no snapshot had been taken.
    scheduler.run();
    expect(d.peek(), 6);
    expect(lonely.peek(), 11);
    expect(entry(inspectGraph([a, lonely]), 'lonely').state, 'clean');
  });

  test('values are described like events: type only by default, sensitive '
      'redacted (INV-51)', () {
    final graph = Graph();
    final email = graph.source('ada@example.com', label: 'email');
    final token = graph.source('secret', label: 'token', sensitive: true);
    final snapshot = inspectGraph([email, token]);
    expect(entry(snapshot, 'email').value, '<String>');
    expect(entry(snapshot, 'token').value, redactedValue);

    final open = Graph(describeValue: (v) => '$v');
    final shown = open.source('ada@example.com', label: 'email');
    final hidden = open.source('secret', label: 'token', sensitive: true);
    final opened = inspectGraph([shown, hidden]);
    expect(entry(opened, 'email').value, 'ada@example.com');
    expect(entry(opened, 'token').value, redactedValue);
  });

  test('a failed computation reports its error; a sensitive one is '
      'redacted', () {
    final graph = Graph();
    final fail = graph.derived<int>(
      () => throw StateError('boom'),
      label: 'fail',
    );
    final secret = graph.derived<int>(
      () => throw StateError('card 4111'),
      label: 'secret',
      sensitive: true,
    );
    expect(() => fail.value, throwsStateError);
    expect(() => secret.value, throwsStateError);
    final snapshot = inspectGraph([fail, secret]);
    expect(entry(snapshot, 'fail').error, 'StateError: Bad state: boom');
    expect(entry(snapshot, 'fail').value, isNull);
    expect(entry(snapshot, 'secret').error, redactedValue);
  });

  test('a never-read derived node has no value; a disposed one says so', () {
    final graph = Graph();
    final a = graph.source(1, label: 'a');
    final unread = graph.derived(() => a.value, label: 'unread');
    final gone = graph.derived(() => a.value, label: 'gone');
    expect(gone.value, 1);
    gone.dispose();
    final snapshot = inspectGraph([unread, gone]);
    expect(entry(snapshot, 'unread').value, isNull);
    expect(entry(snapshot, 'unread').state, 'dirty');
    expect(entry(snapshot, 'gone').state, 'disposed');
  });

  test('cycles in the edges terminate', () {
    final graph = Graph();
    final a = graph.source(1, label: 'a');
    final d = graph.derived(() => a.value, label: 'd');
    final e1 = graph.effect(() => d.value, label: 'e1');
    final e2 = graph.effect(() => d.value + a.value, label: 'e2');
    final snapshot = inspectGraph([a, d, a, d]);
    expect(snapshot.nodes, hasLength(4));
    expect(e1.isDisposed || e2.isDisposed, isFalse);
  });
}
