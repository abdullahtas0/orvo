// INV-73: with a `concurrencyKey` the policy applies per key (ADR-0053).
import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:test/test.dart';

const _policies = [
  Concurrency.concurrent,
  Concurrency.drop,
  Concurrency.restart,
  Concurrency.queue,
  Concurrency.debounce(Duration(milliseconds: 30)),
];

typedef _Call = ({int key, int id});

/// Runs the calls of [seed] and returns, per key, what happened and when.
/// Either one action with a key, or one action per key.
Map<int, List<String>> _log(
  int seed,
  Concurrency policy, {
  required bool keyed,
}) {
  final log = <int, List<String>>{};
  fakeAsync((async) {
    final random = Random(seed);
    final container = OrvoContainer(clock: () => DateTime.utc(2026));
    void note(int key, String what) =>
        (log[key] ??= []).add('${async.elapsed.inMilliseconds} $what');

    ActionDef<_Call, int> build({required bool keyed}) => action(
      (ref, _Call call) async {
        note(call.key, 'start ${call.id}');
        ref.cancelSignal.onCancel(() => note(call.key, 'cancel ${call.id}'));
        // By call, not from [random]: both variants see the same durations.
        await Future<void>.delayed(
          Duration(milliseconds: Random(seed * 1000 + call.id).nextInt(60)),
        );
        if (call.id % 5 == 0) throw StateError('refused');
        return call.id;
      },
      concurrency: policy,
      concurrencyKey: keyed ? (call) => call.key : null,
    );

    final one = build(keyed: true);
    final each = {for (var key = 0; key < 3; key++) key: build(keyed: false)};
    for (var id = 1; id <= 25; id++) {
      final call = (key: random.nextInt(3), id: id);
      unawaited(
        container
            .runOrThrow(keyed ? one : each[call.key]!, call)
            .then(
              (value) => note(call.key, 'done $value'),
              onError: (Object e) => note(
                call.key,
                '${e is ActionCancelled ? e.reason : 'failed'} $id',
              ),
            ),
      );
      async.elapse(Duration(milliseconds: random.nextInt(25)));
    }
    async.elapse(const Duration(seconds: 5));
    container.dispose();
  });
  return log;
}

void main() {
  for (final policy in _policies) {
    test('$policy: one keyed action behaves like one action per key', () {
      for (var seed = 0; seed < 200; seed++) {
        expect(
          _log(seed, policy, keyed: true),
          _log(seed, policy, keyed: false),
          reason: 'seed $seed',
        );
      }
    });
  }

  group('a like button', () {
    late OrvoContainer container;
    late List<({String post, bool liked, Completer<void> answer})> requests;
    late Set<String> server;
    final shown = state((ref) => const <String>{});

    setUp(() {
      container = OrvoContainer();
      requests = [];
      server = {};
    });
    tearDown(() => container.dispose());

    ActionDef<String, void> like() => action(
      (ref, post) async {
        final liked = ref.read(shown).contains(post);
        final request = (post: post, liked: liked, answer: Completer<void>());
        requests.add(request);
        await request.answer.future;
        liked ? server.add(post) : server.remove(post);
      },
      concurrency: Concurrency.queue,
      concurrencyKey: (post) => post,
    );

    void tap(ActionDef<String, void> action, String post) {
      container.update(
        shown,
        (s) => s.contains(post) ? ({...s}..remove(post)) : {...s, post},
      );
      unawaited(container.run(action, post));
    }

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('two posts are sent at once, two taps on one post in order', () async {
      final send = like();
      tap(send, 'a');
      tap(send, 'b');
      await settle();
      expect([for (final r in requests) r.post], ['a', 'b']);
      tap(send, 'a');
      await settle();
      expect(requests, hasLength(2), reason: 'waits for the first tap on a');
      requests[0].answer.complete();
      await settle();
      expect(requests[2].liked, isFalse);
      requests[2].answer.complete();
      requests[1].answer.complete();
      await settle();
      expect(server, {'b'});
      expect(server, container.read(shown));
    });

    test('a failure lets the next call of the key run', () async {
      final send = like();
      tap(send, 'a');
      tap(send, 'a');
      await settle();
      requests[0].answer.completeError(StateError('refused'));
      await settle();
      expect(requests, hasLength(2));
      requests[1].answer.complete();
    });
  });

  test('the state shows the run started last, of any key', () async {
    final container = OrvoContainer();
    addTearDown(container.dispose);
    final gates = <String, Completer<String>>{};
    final send = action(
      (ref, String key) => (gates[key] = Completer<String>()).future,
      concurrency: Concurrency.restart,
      concurrencyKey: (String key) => key,
    );
    final a = container.run(send, 'a');
    final b = container.run(send, 'b');
    gates['b']!.complete('b');
    expect(await b, 'b');
    gates['a']!.complete('a');
    expect(await a, 'a', reason: 'not superseded by another key');
    expect(container.read(send).valueOrNull, 'b');
  });

  test('dispose ends the running and the waiting calls of every key', () async {
    final container = OrvoContainer();
    for (final policy in _policies) {
      final work = action(
        (ref, int key) => Completer<int>().future,
        concurrency: policy,
        concurrencyKey: (int key) => key % 2,
      );
      for (var i = 0; i < 6; i++) {
        unawaited(container.run(work, i));
      }
    }
    final last = action(
      (ref, int key) => Completer<int>().future,
      concurrency: Concurrency.queue,
      concurrencyKey: (int key) => key % 2,
    );
    final calls = [for (var i = 0; i < 6; i++) container.run(last, i)];
    container.dispose();
    expect(await Future.wait(calls), everyElement(isNull));
  });

  test('a key with nothing left to do is not kept', () async {
    final container = OrvoContainer();
    addTearDown(container.dispose);
    for (final policy in _policies) {
      final work = action(
        (ref, int key) async => key.isEven ? key : throw StateError('odd'),
        concurrency: policy,
        concurrencyKey: (int key) => key,
      );
      await Future.wait([
        for (var i = 0; i < 50; i++) container.run(work, i),
        for (var i = 0; i < 50; i++) container.run(work, i),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(container.debugActionKeyCount(work), 0, reason: '$policy');
    }
  });
}
