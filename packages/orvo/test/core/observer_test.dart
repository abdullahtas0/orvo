// Observer API (ADR-0015): events, causes and value privacy.
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/observer.dart';
import 'package:test/test.dart';

final class Recorder implements GraphObserver {
  final List<GraphEvent> events = [];

  @override
  void onEvent(GraphEvent event) => events.add(event);

  List<T> of<T extends GraphEvent>() => events.whereType<T>().toList();

  void clear() => events.clear();
}

void main() {
  late Recorder recorder;
  setUp(() => recorder = Recorder());

  test('every node and effect announces itself with a unique id', () {
    final graph = Graph(observer: recorder);
    final a = graph.source(1, label: 'a');
    final b = graph.derived(() => a.value, label: 'b');
    final e = graph.effect(() => b.value, label: 'e');
    expect(recorder.of<NodeCreated>().map((x) => x.node!.label), [
      'a',
      'b',
      'e',
    ]);
    expect({a.id, b.id, e.id}.length, 3);
    expect(a.ref.kind, 'source');
    expect(b.ref.kind, 'derived');
    expect(e.ref.kind, 'effect');
  });

  group('INV-50: events and causes', () {
    test('a write in a diamond reports write, changes, computations and the '
        'effect, in order', () {
      final graph = Graph(observer: recorder);
      final a = graph.source(1, label: 'a');
      final b = graph.derived(() => a.value + 1, label: 'b');
      final c = graph.derived(() => a.value * 10, label: 'c');
      final d = graph.derived(() => b.value + c.value, label: 'd');
      graph.effect(() => d.value, label: 'e');
      recorder.clear();

      a.value = 2;

      final kinds = [
        for (final event in recorder.events)
          '${event.runtimeType}(${event.node ?? ''})',
      ];
      expect(kinds, [
        'SourceWritten(a)',
        'FlushStarted()',
        'NodeChanged(a)',
        'NodeComputed(b)',
        'NodeChanged(b)',
        'NodeComputed(c)',
        'NodeChanged(c)',
        'NodeComputed(d)',
        'NodeChanged(d)',
        'EffectRan(e)',
        'FlushFinished()',
      ]);
      final written = recorder.of<SourceWritten>().single;
      final dComputed = recorder.of<NodeComputed>().last;
      expect(dComputed.cause.writeId, written.writeId);
      expect(dComputed.cause.changedDependency!.label, 'b');
      expect(recorder.of<FlushFinished>().single.effectsRun, 1);
    });

    test('"why did this effect run?" can be answered from the events', () {
      final graph = Graph(observer: recorder);
      final price = graph.source(10, label: 'price');
      final qty = graph.source(1, label: 'qty');
      final total = graph.derived(
        () => price.value * qty.value,
        label: 'total',
      );
      final label = graph.derived(
        () => 'Total: ${total.value}',
        label: 'label',
      );
      graph.effect(() => label.value, label: 'render');
      recorder.clear();

      qty.value = 3;

      // Walk causes backwards from the effect run to the write.
      final changedBy = {
        for (final event in recorder.of<NodeComputed>())
          event.node!.label: event.cause.changedDependency?.label,
      };
      final effect = recorder.of<EffectRan>().single;
      final chain = <String>[effect.node!.label];
      String? current = effect.cause.changedDependency?.label;
      while (current != null) {
        chain.add(current);
        current = changedBy[current];
      }
      final write = recorder.of<SourceWritten>().single;
      expect(chain, ['render', 'label', 'total', 'qty']);
      expect(write.node!.label, 'qty');
      expect(effect.cause.writeId, write.writeId);
    });

    test('a computation whose result is unchanged reports changed: false and '
        'no NodeChanged', () {
      final graph = Graph(observer: recorder);
      final a = graph.source(1, label: 'a');
      final positive = graph.derived(() => a.value > 0, label: 'positive');
      graph.effect(() => positive.value);
      recorder.clear();

      a.value = 2;

      final computed = recorder.of<NodeComputed>().single;
      expect(computed.node!.label, 'positive');
      expect(computed.changed, isFalse);
      expect(recorder.of<NodeChanged>().map((e) => e.node!.label), ['a']);
      expect(recorder.of<EffectRan>(), isEmpty);
    });

    test('A -> B -> A inside a batch reports two writes and no change', () {
      final graph = Graph(observer: recorder);
      final a = graph.source(1, label: 'a');
      graph.effect(() => a.value);
      recorder.clear();

      graph.batch(() {
        a.value = 2;
        a.value = 1;
      });

      expect(recorder.of<SourceWritten>(), hasLength(2));
      expect(recorder.of<NodeChanged>(), isEmpty);
      expect(recorder.of<EffectRan>(), isEmpty);
    });

    test('failures are reported before they propagate', () {
      final graph = Graph(observer: recorder);
      final a = graph.source(0, label: 'a');
      final inverse = graph.derived(() {
        if (a.value == 0) throw ArgumentError('zero');
        return 1 / a.value;
      }, label: 'inverse');
      expect(() => inverse.value, throwsArgumentError);
      final failed = recorder.of<ComputationFailed>().single;
      expect(failed.node!.label, 'inverse');
      expect(failed.error, isArgumentError);

      recorder.clear();
      graph.effect(() {
        if (a.value == 1) throw StateError('effect failed');
      }, label: 'fx');
      expect(() => a.value = 1, throwsStateError);
      expect(recorder.of<ComputationFailed>().map((e) => e.node!.label), [
        'fx',
      ]);
    });

    test('disposals are reported once', () {
      final graph = Graph(observer: recorder);
      final a = graph.source(1, label: 'a');
      final b = graph.derived(() => a.value, label: 'b');
      final e = graph.effect(() => b.value, label: 'e');
      e
        ..dispose()
        ..dispose();
      b.dispose();
      a.dispose();
      expect(recorder.of<NodeDisposed>().map((x) => x.node!.label), [
        'e',
        'b',
        'a',
      ]);
    });
  });

  group('INV-51: value privacy', () {
    test('by default events show the type, not the value', () {
      final graph = Graph(observer: recorder);
      final password = graph.source('secret', label: 'password');
      password.value = 'hunter2';
      final written = recorder.of<SourceWritten>().single;
      expect(written.value, '<String>');
      expect(
        recorder.events.map((e) => e.toString()).join(),
        isNot(contains('hunter2')),
      );
    });

    test('values can be shown when the graph opts in', () {
      final graph = Graph(
        observer: recorder,
        describeValue: (value) => '$value',
      );
      final count = graph.source(0, label: 'count');
      count.value = 42;
      expect(recorder.of<SourceWritten>().single.value, '42');
    });

    test('sensitive nodes are redacted even when values are shown', () {
      final graph = Graph(
        observer: recorder,
        describeValue: (value) => '$value',
      );
      final token = graph.source('t0', label: 'token', sensitive: true);
      final header = graph.derived(
        () => 'Bearer ${token.value}',
        label: 'header',
        sensitive: true,
      );
      graph.effect(() => header.value);
      token.value = 'abc123';

      expect(recorder.of<SourceWritten>().single.value, redactedValue);
      expect(recorder.of<NodeChanged>().map((e) => e.value).toSet(), {
        redactedValue,
      });
    });
  });

  group('ADR-0015: writes made because of other writes', () {
    test('a write made by an effect records the write that ran it', () {
      final graph = Graph(observer: recorder);
      final query = graph.source('', label: 'query');
      final results = graph.source(0, label: 'results');
      final effect = graph.effect(
        () => results.value = query.value.length,
        label: 'search',
      );
      recorder.clear();

      query.value = 'abc';

      final writes = recorder.of<SourceWritten>();
      expect(writes.map((w) => w.node!.label), ['query', 'results']);
      expect(writes[0].causedBy, isNull);
      expect(writes[0].writer, isNull);
      expect(writes[1].causedBy, writes[0].writeId);
      expect(writes[1].writer, effect.ref);
    });

    test("an effect's first run is caused by no write", () {
      final graph = Graph(observer: recorder);
      final results = graph.source(0, label: 'results');
      final effect = graph.effect(() => results.value = 1, label: 'init');

      final write = recorder.of<SourceWritten>().single;
      expect(write.causedBy, isNull);
      expect(write.writer, effect.ref);
    });

    test('a write after an await is attributed through the context the '
        'effect captured', () {
      final graph = Graph(observer: recorder);
      final id = graph.source(1, label: 'id');
      final user = graph.source('', label: 'user');
      WriteContext? captured;
      final effect = graph.effect(() {
        id.value;
        captured = graph.currentWriteContext;
      }, label: 'load');
      id.value = 2;
      final trigger = recorder.of<SourceWritten>().last;
      recorder.clear();

      // Later, outside the run: the result is written with that context.
      graph.runWithWriteContext(captured, () => user.value = 'user 2');

      final write = recorder.of<SourceWritten>().single;
      expect(write.causedBy, trigger.writeId);
      expect(write.writer, effect.ref);
      // The context ends with the body.
      user.value = 'later';
      expect(recorder.of<SourceWritten>().last.causedBy, isNull);
    });

    test('without an observer no context is captured', () {
      final graph = Graph();
      final a = graph.source(0);
      WriteContext? captured;
      graph.effect(() {
        a.value;
        captured = graph.currentWriteContext;
      });
      a.value = 1;
      expect(captured, isNull);
    });
  });
}
