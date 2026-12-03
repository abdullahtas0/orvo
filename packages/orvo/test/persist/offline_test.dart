// ADR-0030: the offline queue. One test per decision, in fake time.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

/// A server: calls answer when the test says so, in order.
final class Server {
  final List<String> received = [];
  final List<Completer<void>> answers = [];
  bool autoAnswer = true;
  Object? failWith;

  Future<void> call(String what) {
    received.add(what);
    if (autoAnswer) {
      final error = failWith;
      return error == null ? Future.value() : Future.error(error);
    }
    final c = Completer<void>();
    answers.add(c);
    return c.future;
  }
}

void main() {
  late Server server;
  late MemoryPersistStore store;
  late ActionDef<String, void> add;
  late ActionDef<String, void> edit;
  late OfflineQueue queue;

  final textCodec = PersistCodec.string;

  setUp(() {
    server = Server();
    store = MemoryPersistStore();
    add = action((ref, String id) => server.call('add $id'), name: 'add');
    edit = action((ref, String id) => server.call('edit $id'), name: 'edit');
    queue = offlineQueue(
      key: 'q',
      actions: [
        add.queued(id: 'add', codec: textCodec),
        edit.queued(id: 'edit', codec: textCodec),
      ],
      retry: const RetryPolicy.exponential(maxRetries: 2),
    );
  });

  OrvoContainer newContainer({bool isOnline = true}) {
    final c = OrvoContainer(overrides: [persistStore.overrideWithValue(store)]);
    c.set(online.to(isOnline));
    return c;
  }

  test('online: a queued call runs at once and leaves the queue', () {
    fakeAsync((async) {
      final c = newContainer();
      c.enqueue(queue, add, 'a');
      async.flushMicrotasks();
      expect(server.received, ['add a']);
      expect(c.read(queue.status).pending, isEmpty);
      c.dispose();
    });
  });

  test('INV-47: offline, nothing is sent; online, calls run in order', () {
    fakeAsync((async) {
      final c = newContainer(isOnline: false);
      c
        ..enqueue(queue, add, 'a')
        ..enqueue(queue, edit, 'a')
        ..enqueue(queue, add, 'b');
      async.flushMicrotasks();
      expect(server.received, isEmpty);
      expect(c.read(queue.status).pending, hasLength(3));
      c.set(online.to(true));
      async.flushMicrotasks();
      expect(server.received, ['add a', 'edit a', 'add b']);
      expect(c.read(queue.status).pending, isEmpty);
      c.dispose();
    });
  });

  test('INV-47: one call at a time: the next waits for the previous', () {
    fakeAsync((async) {
      server.autoAnswer = false;
      final c = newContainer();
      c
        ..enqueue(queue, add, 'a')
        ..enqueue(queue, edit, 'a');
      async.flushMicrotasks();
      expect(server.received, ['add a']);
      expect(c.read(queue.status).isReplaying, isTrue);
      server.answers.single.complete();
      async.flushMicrotasks();
      expect(server.received, ['add a', 'edit a']);
      c.dispose();
    });
  });

  test('INV-47: a call is in the store when enqueue completes', () {
    fakeAsync((async) {
      final c = newContainer(isOnline: false);
      var done = false;
      c.enqueue(queue, add, 'a').then((_) => done = true);
      async.flushMicrotasks();
      expect(done, isTrue);
      expect(store.values['q'], contains('"a":"add"'));
      c.dispose();
    });
  });

  test('a failure while online is retried with the retry policy', () {
    fakeAsync((async) {
      server.failWith = Exception('timeout');
      final c = newContainer();
      c.enqueue(queue, add, 'a');
      async.flushMicrotasks();
      expect(server.received, ['add a']);
      expect(c.read(queue.status).lastError, isA<Exception>());
      server.failWith = null;
      async.elapse(const Duration(seconds: 1)); // first backoff
      expect(server.received, ['add a', 'add a']);
      expect(c.read(queue.status).pending, isEmpty);
      c.dispose();
    });
  });

  test('when the policy gives up, the queue stops; later calls wait; '
      'retryQueue tries again', () {
    fakeAsync((async) {
      server.failWith = Exception('rejected');
      final c = newContainer();
      c
        ..enqueue(queue, add, 'a')
        ..enqueue(queue, edit, 'a');
      async.elapse(const Duration(minutes: 1));
      expect(server.received, ['add a', 'add a', 'add a'], reason: '1 + 2');
      expect(c.read(queue.status).isBlocked, isTrue);
      expect(c.read(queue.status).pending, hasLength(2));
      server.failWith = null;
      c.retryQueue(queue);
      async.flushMicrotasks();
      expect(server.received.skip(3), ['add a', 'edit a']);
      expect(c.read(queue.status).isBlocked, isFalse);
      c.dispose();
    });
  });

  test('a programming error (Error) is not retried; discardHead drops the '
      'call and goes on', () {
    fakeAsync((async) {
      server.failWith = StateError('bug');
      final c = newContainer();
      c
        ..enqueue(queue, add, 'a')
        ..enqueue(queue, edit, 'a');
      async.flushMicrotasks();
      expect(server.received, ['add a']);
      expect(c.read(queue.status).isBlocked, isTrue);
      server.failWith = null;
      c.discardHead(queue);
      async.flushMicrotasks();
      expect(server.received, ['add a', 'edit a']);
      expect(c.read(queue.status).pending, isEmpty);
      c.dispose();
    });
  });

  test('a failure while offline waits for the connection', () {
    fakeAsync((async) {
      server.autoAnswer = false;
      final c = newContainer();
      c.enqueue(queue, add, 'a');
      async.flushMicrotasks();
      c.set(online.to(false));
      server.answers.single.completeError(Exception('no network'));
      async.elapse(const Duration(minutes: 1));
      expect(server.received, ['add a'], reason: 'no retry while offline');
      server.autoAnswer = true;
      c.set(online.to(true));
      async.flushMicrotasks();
      expect(server.received, ['add a', 'add a']);
      expect(c.read(queue.status).pending, isEmpty);
      c.dispose();
    });
  });

  test('calls left by an earlier session run when the queue is read', () {
    fakeAsync((async) {
      final first = newContainer(isOnline: false);
      first
        ..enqueue(queue, add, 'a')
        ..enqueue(queue, edit, 'a');
      async.flushMicrotasks();
      first.dispose(); // the app is killed
      async.flushMicrotasks();

      final second = newContainer();
      expect(second.read(queue.status).pending, hasLength(2));
      async.flushMicrotasks();
      expect(server.received, ['add a', 'edit a']);
      second.dispose();
    });
  });

  test('a stored call whose action is gone stops the queue; discardHead '
      'drops it', () {
    fakeAsync((async) {
      store.values['q'] =
          'orvo:v1\n[{"a":"removed","x":"z"},{"a":"add","x":"b"}]';
      final c = newContainer();
      c.read(queue.status);
      async.flushMicrotasks();
      expect(c.read(queue.status).isBlocked, isTrue);
      expect('${c.read(queue.status).lastError}', contains('removed'));
      c.discardHead(queue);
      async.flushMicrotasks();
      expect(server.received, ['add b']);
      c.dispose();
    });
  });

  test('enqueue of an action the queue does not list throws', () {
    final c = newContainer();
    addTearDown(c.dispose);
    final other = action((ref, String s) {}, name: 'other');
    expect(() => c.enqueue(queue, other, 'x'), throwsArgumentError);
  });

  test('two queued actions with one id are rejected', () {
    expect(
      () => offlineQueue(
        key: 'k',
        actions: [
          add.queued(id: 'same', codec: textCodec),
          edit.queued(id: 'same', codec: textCodec),
        ],
      ),
      throwsArgumentError,
    );
  });
}
