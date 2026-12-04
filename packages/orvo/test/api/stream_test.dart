// ADR-0042: stream definitions. Scenario tests, and a property test for
// INV-62: a stream is subscribed exactly while it is watched (or its first
// event awaited), and its value is the latest event of the subscription in
// force.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:test/test.dart';

import '../support/property.dart';

/// A broadcast source that counts its listeners.
final class Source<T> {
  late final StreamController<T> controller = StreamController<T>.broadcast(
    onListen: () => listens++,
    onCancel: () => cancels++,
  );
  int listens = 0;
  int cancels = 0;
  bool get subscribed => controller.hasListener;
  void add(T value) => controller.add(value);
}

void main() {
  test('loading, then each event; an error keeps the last data', () {
    FakeAsync().run((async) {
      final source = Source<int>();
      final numbers = stream((ref) => source.controller.stream, name: 'n');
      final c = OrvoContainer();
      final seen = <AsyncValue<int>>[];
      c.listen(numbers, (_, next) => seen.add(next), fireImmediately: true);
      expect(seen.single, isA<AsyncLoading<int>>());
      source.add(1);
      async.flushMicrotasks();
      expect(c.read(numbers).valueOrNull, 1);
      source.controller.addError(StateError('x'));
      async.flushMicrotasks();
      expect(c.read(numbers), isA<AsyncError<int>>());
      expect(c.read(numbers).valueOrNull, 1);
      source.add(2);
      async.flushMicrotasks();
      expect(c.read(numbers), isA<AsyncData<int>>());
      expect(c.read(numbers).valueOrNull, 2);
      c.dispose();
      expect(source.subscribed, isFalse);
    });
  });

  test('unsubscribed when the last watcher leaves; the value stays; the '
      'next watcher subscribes again', () {
    FakeAsync().run((async) {
      final source = Source<int>();
      final numbers = stream((ref) => source.controller.stream);
      final c = OrvoContainer();
      final stop = c.listen(numbers, (_, _) {});
      source.add(5);
      async.flushMicrotasks();
      stop();
      async.elapse(Duration.zero);
      expect(source.subscribed, isFalse);
      expect(c.read(numbers).valueOrNull, 5);
      async.elapse(Duration.zero);
      c.listen(numbers, (_, _) {});
      async.flushMicrotasks();
      expect(source.subscribed, isTrue);
      expect(source.listens, 2);
      expect(c.read(numbers).valueOrNull, 5); // kept while resubscribing
      source.add(6);
      async.flushMicrotasks();
      expect(c.read(numbers).valueOrNull, 6);
      c.dispose();
    });
  });

  test('a read nobody watches subscribes only until the end of the event', () {
    FakeAsync().run((async) {
      final source = Source<int>();
      final numbers = stream((ref) => source.controller.stream);
      final c = OrvoContainer();
      c.read(numbers);
      expect(source.subscribed, isTrue);
      async.elapse(Duration.zero);
      expect(source.subscribed, isFalse);
      c.dispose();
    });
  });

  test('.future: the first event, also when only awaited', () {
    FakeAsync().run((async) {
      final source = Source<String>();
      final token = stream((ref) => source.controller.stream);
      final c = OrvoContainer();
      String? got;
      c.read(token.future).then((v) => got = v);
      async.elapse(Duration.zero);
      expect(source.subscribed, isTrue); // someone awaits it
      source.add('abc');
      async.flushMicrotasks();
      expect(got, 'abc');
      async.elapse(Duration.zero);
      expect(source.subscribed, isFalse);
      c.dispose();
    });
  });

  test('a dependency change resubscribes; the old subscription is '
      'cancelled and its events are ignored', () {
    FakeAsync().run((async) {
      final channel = state((ref) => 'a');
      final sources = {'a': Source<String>(), 'b': Source<String>()};
      final messages = stream(
        (ref) => sources[ref.watch(channel)]!.controller.stream,
      );
      final c = OrvoContainer();
      c.listen(messages, (_, _) {});
      sources['a']!.add('a1');
      async.flushMicrotasks();
      c.set(channel.to('b'));
      async.flushMicrotasks();
      expect(sources['a']!.subscribed, isFalse);
      expect(sources['b']!.subscribed, isTrue);
      expect(c.read(messages), isA<AsyncLoading<String>>());
      sources['b']!.add('b1');
      async.flushMicrotasks();
      expect(c.read(messages).valueOrNull, 'b1');
      c.dispose();
    });
  });

  test('a stream that ends keeps its last value; ending without one is an '
      'error', () {
    FakeAsync().run((async) {
      final c = OrvoContainer();
      final some = stream((ref) => Stream.fromIterable([1, 2, 3]));
      final none = stream((ref) => const Stream<int>.empty(), name: 'none');
      c
        ..listen(some, (_, _) {})
        ..listen(none, (_, _) {});
      async.flushMicrotasks();
      expect(c.read(some).valueOrNull, 3);
      expect(c.read(none).error, isStateError);
      c.dispose();
    });
  });

  test('throwing while subscribing is an error value', () {
    FakeAsync().run((async) {
      final c = OrvoContainer();
      final broken = stream<int>((ref) => throw StateError('no plugin'));
      c.listen(broken, (_, _) {});
      async.flushMicrotasks();
      expect(c.read(broken).error, isStateError);
      c.dispose();
    });
  });

  test('keyed: released with its key', () {
    FakeAsync().run((async) {
      final sources = <int, Source<int>>{};
      final ticks = family(
        (int id) =>
            stream((ref) => (sources[id] ??= Source<int>()).controller.stream),
      );
      final c = OrvoContainer();
      final stop = c.listen(ticks(1), (_, _) {});
      expect(sources[1]!.subscribed, isTrue);
      stop();
      async.elapse(Duration.zero);
      expect(sources[1]!.subscribed, isFalse);
      c.dispose();
    });
  });

  test('overrideWithStream and overrideWith', () {
    FakeAsync().run((async) {
      final real = stream<int>((ref) => throw StateError('real'));
      final fake = StreamController<int>();
      final a = OrvoContainer(
        overrides: [real.overrideWithStream((ref) => fake.stream)],
      );
      a.listen(real, (_, _) {});
      fake.add(9);
      async.flushMicrotasks();
      expect(a.read(real).valueOrNull, 9);
      final b = OrvoContainer(overrides: [real.overrideWith((ref) => 4)]);
      b.listen(real, (_, _) {});
      async.flushMicrotasks();
      expect(b.read(real).valueOrNull, 4);
      a.dispose();
      b.dispose();
      unawaited(fake.close());
      expect(
        () =>
            asyncDerived((ref) async => 1)
                .overrideWithStream((ref) => const Stream.empty()),
        throwsArgumentError,
      );
    });
  });

  property('INV-62: subscribed exactly while watched; the value is the '
      'latest event of the subscription in force', (random, describe) {
    FakeAsync().run((async) {
      final source = Source<int>();
      final numbers = stream((ref) => source.controller.stream);
      final c = OrvoContainer();
      final watchers = <void Function()>[];
      int? latest; // the model: last event delivered while subscribed
      var next = 0;
      final steps = <String>[];
      for (var step = 0; step < 30; step++) {
        switch (random.nextInt(4)) {
          case 0:
            steps.add('watch');
            watchers.add(c.listen(numbers, (_, _) {}));
          case 1 when watchers.isNotEmpty:
            steps.add('unwatch');
            watchers.removeAt(random.nextInt(watchers.length))();
          case 2:
            final v = next++;
            steps.add('event $v');
            if (source.subscribed) latest = v;
            source.add(v);
          default:
            steps.add('wait');
        }
        async.elapse(Duration.zero);
        describe(steps.join(', '));
        expect(source.subscribed, watchers.isNotEmpty, reason: 'subscribed');
        expect(c.read(numbers).valueOrNull, latest, reason: 'value');
        async.elapse(Duration.zero); // the read above ends with this event
      }
      c.dispose();
      async.flushMicrotasks();
      expect(source.subscribed, isFalse);
    });
  });
}
