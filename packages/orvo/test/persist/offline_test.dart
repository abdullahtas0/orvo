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

/// A store that answers `read` after [delay], like a file or secure storage.
final class SlowStore implements PersistStore {
  SlowStore(this.values);

  final Map<String, String> values;
  final Duration delay = const Duration(milliseconds: 20);
  Object? failWith;
  Duration writeDelay = Duration.zero;
  bool failWrites = false;

  @override
  Future<String?> read(String key) {
    // What was there when the read started, whatever is written meanwhile.
    final value = values[key];
    return Future.delayed(delay, () {
      final error = failWith;
      if (error != null) throw error;
      return value;
    });
  }

  @override
  Future<void> write(String key, String value) async {
    if (writeDelay > Duration.zero) await Future<void>.delayed(writeDelay);
    if (failWrites) throw Exception('full');
    values[key] = value;
  }
}

/// A synchronous store whose next [failures] reads fail.
final class _FlakyStore implements PersistStore {
  final Map<String, String> values = {};
  int failures = 0;

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  String? read(String key) {
    if (failures-- > 0) throw Exception('locked');
    return values[key];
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

  group('INV-47: a store that reads asynchronously (#119)', () {
    late SlowStore slow;

    /// Leaves `add old` and `edit old` in the store, as an earlier session
    /// would.
    void leaveCalls(FakeAsync async) {
      final c = newContainer(isOnline: false)
        ..enqueue(queue, add, 'old')
        ..enqueue(queue, edit, 'old');
      async.flushMicrotasks();
      c.dispose();
      async.flushMicrotasks();
      slow = SlowStore({...store.values});
    }

    OrvoContainer open() =>
        OrvoContainer(overrides: [persistStore.overrideWithValue(slow)]);

    List<String> storedCalls() {
      // What a session on a synchronous store finds.
      final c = OrvoContainer(
        overrides: [
          persistStore.overrideWithValue(MemoryPersistStore(slow.values)),
        ],
      )..set(online.to(false));
      final calls = [
        for (final p in c.read(queue.status).pending)
          '${p.action} ${p.argument}',
      ];
      c.dispose();
      return calls;
    }

    test('stored calls run once they are read', () {
      fakeAsync((async) {
        leaveCalls(async);
        final c = open()..read(queue.status);
        async.elapse(const Duration(milliseconds: 19));
        expect(server.received, isEmpty);
        async.elapse(const Duration(milliseconds: 1));
        expect(server.received, ['add old', 'edit old']);
        expect(c.read(queue.status).pending, isEmpty);
        expect(storedCalls(), isEmpty);
        c.dispose();
      });
    });

    test('offline, the status shows them once they are read', () {
      fakeAsync((async) {
        leaveCalls(async);
        final c = open()..set(online.to(false));
        final lengths = <int>[];
        c.listen(queue.status, (_, s) => lengths.add(s.pending.length));
        async.elapse(const Duration(milliseconds: 20));
        expect(lengths.last, 2);
        expect(server.received, isEmpty);
        c.dispose();
      });
    });

    test('calls queued before the read answers run after the stored ones', () {
      fakeAsync((async) {
        leaveCalls(async);
        final c = open();
        var done = 0;
        c.enqueue(queue, add, 'new').then((_) => done++);
        c.enqueue(queue, edit, 'new').then((_) => done++);
        async.flushMicrotasks();
        // Shown at once, but neither sent nor reported as stored yet.
        expect(c.read(queue.status).pending, hasLength(2));
        expect(server.received, isEmpty);
        expect(done, 0);
        expect(storedCalls(), ['add old', 'edit old']);
        async.elapse(const Duration(milliseconds: 20));
        expect(done, 2);
        expect(server.received, ['add old', 'edit old', 'add new', 'edit new']);
        expect(storedCalls(), isEmpty);
        c.dispose();
      });
    });

    test('a container disposed before the read answers keeps both', () {
      fakeAsync((async) {
        leaveCalls(async);
        final c = open()..enqueue(queue, add, 'new');
        async.flushMicrotasks();
        c.dispose();
        async.elapse(const Duration(milliseconds: 20));
        expect(storedCalls(), ['add old', 'edit old', 'add new']);
        expect(server.received, isEmpty);
      });
    });

    for (final (name, read, write) in [
      ('reading', Duration.zero, Duration.zero),
      ('writing', const Duration(seconds: 1), const Duration(seconds: 1)),
    ]) {
      test('a container opened while the last one is still $name gets its '
          'calls', () {
        fakeAsync((async) {
          leaveCalls(async);
          slow.writeDelay = write;
          final a = open()..set(online.to(false));
          if (read > Duration.zero) {
            a.read(queue.status);
            async.elapse(read);
          }
          a.enqueue(queue, add, 'a');
          async.flushMicrotasks();
          a.dispose();
          final b = open()
            ..set(online.to(false))
            ..enqueue(queue, add, 'b');
          async.elapse(const Duration(seconds: 5));
          expect(storedCalls(), ['add old', 'edit old', 'add a', 'add b']);
          expect(b.read(queue.status).pending, hasLength(4));
          b.dispose();
          async.elapse(const Duration(seconds: 5));
        });
      });
    }

    for (final reads in [true, false]) {
      test('enqueue completes when a slow write has finished'
          '${reads ? ', after the read' : ''}', () {
        fakeAsync((async) {
          slow = SlowStore({})..writeDelay = const Duration(seconds: 1);
          final c = open()..set(online.to(false));
          c.read(queue.status);
          if (!reads) async.elapse(const Duration(milliseconds: 20));
          final done = <String>[];
          for (final call in ['a', 'b']) {
            c.enqueue(queue, add, call).then((_) {
              expect(slow.values['q'], contains(call));
              done.add(call);
            });
          }
          async.elapse(const Duration(milliseconds: 900));
          expect(done, isEmpty);
          async.elapse(const Duration(seconds: 2));
          expect(done, ['a', 'b']);
          c.dispose();
        });
      });
    }

    test('enqueue does not wait for the write of a later call', () {
      fakeAsync((async) {
        slow = SlowStore({})..writeDelay = const Duration(seconds: 1);
        final c = open()..set(online.to(false));
        c.read(queue.status);
        async.elapse(const Duration(milliseconds: 20));
        final done = <String>[];
        c.enqueue(queue, add, 'a').then((_) => done.add('a'));
        async.elapse(const Duration(milliseconds: 500));
        for (final call in ['b', 'c']) {
          c.enqueue(queue, add, call).then((_) => done.add(call));
        }
        async.elapse(const Duration(milliseconds: 600));
        expect(done, ['a']);
        async.elapse(const Duration(seconds: 1));
        expect(done, ['a', 'b', 'c']);
        c.dispose();
      });
    });

    test('a write that fails is reported; enqueue completes, and the next '
        'change writes the call', () {
      fakeAsync((async) {
        slow = SlowStore({})..failWrites = true;
        final errors = <Object>[];
        var done = 0;
        runZonedGuarded(() {
          final c = open()..set(online.to(false));
          c.enqueue(queue, add, 'a').then((_) => done++);
          async.elapse(const Duration(milliseconds: 20));
          expect(done, 1);
          slow.failWrites = false;
          c.enqueue(queue, add, 'b').then((_) => done++);
          async.flushMicrotasks();
          expect(done, 2);
          c.dispose();
        }, (e, _) => errors.add(e));
        expect(errors, [isA<PersistError>()]);
        expect(storedCalls(), ['add a', 'add b']);
      });
    });

    test('discardHead does nothing before the oldest call is known', () {
      fakeAsync((async) {
        leaveCalls(async);
        final c = open()
          ..set(online.to(false))
          ..enqueue(queue, add, 'new');
        async.flushMicrotasks();
        c.discardHead(queue);
        async.elapse(const Duration(milliseconds: 20));
        expect(storedCalls(), ['add old', 'edit old', 'add new']);
        c.discardHead(queue);
        async.flushMicrotasks();
        expect(storedCalls(), ['edit old', 'add new']);
        c.dispose();
      });
    });

    test('an empty store: a call queued before the answer runs', () {
      fakeAsync((async) {
        slow = SlowStore({});
        final c = open()..enqueue(queue, add, 'new');
        async.elapse(const Duration(milliseconds: 20));
        expect(server.received, ['add new']);
        expect(storedCalls(), isEmpty);
        c.dispose();
      });
    });

    group('a read that fails', () {
      late List<Object> errors;
      setUp(() => errors = []);

      /// Runs [body] with calls left in the store, and collects what is
      /// reported.
      void failing(void Function(FakeAsync async) body) => fakeAsync((async) {
        leaveCalls(async);
        slow.failWith = Exception('locked');
        runZonedGuarded(() => body(async), (e, _) => errors.add(e));
      });

      test('is tried again; nothing is lost, sent or written meanwhile', () {
        failing((async) {
          final c = open();
          var done = 0;
          c.enqueue(queue, add, 'new').then((_) => done++);
          async.elapse(const Duration(milliseconds: 100));
          expect(c.read(queue.status).lastError, isA<PersistError>());
          expect(c.read(queue.status).isBlocked, isFalse);
          // Neither goes past the calls that are not known yet.
          c.enqueue(queue, edit, 'new').then((_) => done++);
          c
            ..set(online.to(false))
            ..set(online.to(true));
          async.elapse(const Duration(milliseconds: 100));
          expect(server.received, isEmpty);
          expect(storedCalls(), ['add old', 'edit old']);
          expect(c.read(queue.status).pending, hasLength(2));
          expect(done, 0);
          slow.failWith = null;
          async.elapse(const Duration(seconds: 1));
          expect(server.received, [
            'add old',
            'edit old',
            'add new',
            'edit new',
          ]);
          expect(done, 2);
          expect(storedCalls(), isEmpty);
          expect(c.read(queue.status).lastError, isNull);
          c.dispose();
        });
        expect(errors, [isA<PersistError>()]);
      });

      test('stops the queue when the policy gives up; retryQueue reads', () {
        failing((async) {
          final c = open()..enqueue(queue, add, 'new');
          async.elapse(const Duration(minutes: 1));
          expect(c.read(queue.status).isBlocked, isTrue);
          expect(c.read(queue.status).lastError, isA<PersistError>());
          c.enqueue(queue, edit, 'new');
          async.elapse(const Duration(minutes: 1));
          expect(storedCalls(), ['add old', 'edit old']);
          expect(server.received, isEmpty);
          slow.failWith = null;
          c.retryQueue(queue);
          async.elapse(const Duration(milliseconds: 20));
          expect(server.received, hasLength(4));
          expect(c.read(queue.status).isBlocked, isFalse);
          c.dispose();
        });
        expect(errors, [isA<PersistError>()]);
      });

      test('is tried again when the app is visible again', () {
        failing((async) {
          final c = open()..read(queue.status);
          async.elapse(const Duration(minutes: 1));
          expect(c.read(queue.status).isBlocked, isTrue);
          c.lifecycle.handle(RawLifecycleState.hidden);
          slow.failWith = null;
          c.lifecycle.handle(RawLifecycleState.resumed);
          async.elapse(const Duration(milliseconds: 20));
          expect(server.received, ['add old', 'edit old']);
          c.dispose();
        });
      });

      test('discardHead gives the unread calls up, only when stopped', () {
        failing((async) {
          final c = open()
            ..set(online.to(false))
            ..enqueue(queue, add, 'new');
          async.elapse(const Duration(milliseconds: 100));
          c.discardHead(queue);
          async.flushMicrotasks();
          expect(storedCalls(), ['add old', 'edit old']);
          async.elapse(const Duration(minutes: 1));
          c.discardHead(queue);
          async.flushMicrotasks();
          expect(storedCalls(), ['add new']);
          expect(c.read(queue.status).pending, hasLength(1));
          expect(c.read(queue.status).isBlocked, isFalse);
          c.set(online.to(true));
          async.flushMicrotasks();
          expect(server.received, ['add new']);
          c.dispose();
        });
      });

      test('discardHead with no new calls leaves an empty queue', () {
        failing((async) {
          final c = open()..read(queue.status);
          async.elapse(const Duration(minutes: 1));
          c.discardHead(queue);
          async.flushMicrotasks();
          expect(storedCalls(), isEmpty);
          c.dispose();
        });
      });

      for (final after in [Duration.zero, const Duration(minutes: 1)]) {
        test('a container disposed ${after.inMinutes} min later reads once '
            'more', () {
          failing((async) {
            final c = open()..enqueue(queue, add, 'new');
            async.elapse(after);
            c.dispose();
            if (after == Duration.zero) {
              async.elapse(const Duration(milliseconds: 20));
            }
            slow.failWith = null;
            final next = open()
              ..set(online.to(false))
              ..read(queue.status);
            async.elapse(const Duration(milliseconds: 60));
            expect(storedCalls(), ['add old', 'edit old', 'add new']);
            expect(next.read(queue.status).pending, hasLength(3));
            next.dispose();
          });
          expect(errors, [isA<PersistError>()]);
        });
      }

      test('whose report disposes the container keeps the stored calls', () {
        fakeAsync((async) {
          leaveCalls(async);
          slow.failWith = Exception('locked');
          late OrvoContainer c;
          runZonedGuarded(
            () {
              c = open()..enqueue(queue, add, 'new');
              async.elapse(const Duration(milliseconds: 20));
            },
            (e, _) {
              errors.add(e);
              slow.failWith = null;
              c.dispose();
            },
          );
          async.elapse(const Duration(milliseconds: 20));
          expect(storedCalls(), ['add old', 'edit old', 'add new']);
        });
        expect(errors, [isA<PersistError>()]);
      });

      test('enqueue fails if the container is disposed and it still fails', () {
        Object? error;
        failing((async) {
          final c = open();
          c.enqueue(queue, add, 'new').catchError((Object e) => error = e);
          async.elapse(const Duration(seconds: 1));
          c.dispose();
          async.elapse(const Duration(seconds: 1));
          expect(storedCalls(), ['add old', 'edit old']);
        });
        expect(error, isA<DisposedNodeError>());
        expect(errors, [isA<PersistError>()]);
      });

      test('of a synchronous store is tried again too', () {
        fakeAsync((async) {
          final flaky = _FlakyStore();
          final a = OrvoContainer(
            overrides: [persistStore.overrideWithValue(flaky)],
          )..set(online.to(false));
          a.enqueue(queue, add, 'old');
          async.flushMicrotasks();
          a.dispose();
          flaky.failures = 1;
          runZonedGuarded(() {
            final c = OrvoContainer(
              overrides: [persistStore.overrideWithValue(flaky)],
            )..enqueue(queue, add, 'new');
            async.elapse(const Duration(seconds: 2));
            expect(server.received, ['add old', 'add new']);
            c.dispose();
          }, (e, _) => errors.add(e));
        });
        expect(errors, [isA<PersistError>()]);
      });

      test('because the text is broken stops the queue and keeps it', () {
        fakeAsync((async) {
          slow = SlowStore({'q': 'orvo:v1\nnot json'});
          runZonedGuarded(() {
            final c = open()..enqueue(queue, add, 'new');
            async.elapse(const Duration(minutes: 1));
            expect(c.read(queue.status).isBlocked, isTrue);
            expect(slow.values['q'], 'orvo:v1\nnot json');
            expect(server.received, isEmpty);
            c.discardHead(queue);
            async.flushMicrotasks();
            expect(server.received, ['add new']);
            c.dispose();
          }, (e, _) => errors.add(e));
        });
        expect(errors, [isA<PersistError>()]);
      });
    });
  });

  test('INV-47: enqueue fails if the container is disposed before the call '
      'is queued', () {
    fakeAsync((async) {
      final q = offlineQueue(
        key: 'q2',
        actions: [
          add.queued(
            id: 'add',
            codec: PersistCodec(
              encode: (v) => v == 'slow'
                  ? Future.delayed(const Duration(milliseconds: 10), () => v)
                  : v,
              decode: (v) => v,
            ),
          ),
        ],
      );
      final c = newContainer();
      final errors = <Object>[];
      for (final call in ['slow', 'fast']) {
        c.enqueue(q, add, call).catchError(errors.add);
      }
      async.flushMicrotasks();
      c.dispose();
      async.elapse(const Duration(milliseconds: 10));
      expect(errors, [isA<DisposedNodeError>(), isA<DisposedNodeError>()]);
      expect(store.values, isEmpty);
    });
  });

  test('INV-47: a codec that encodes slowly does not change the order', () {
    fakeAsync((async) {
      final c0 = PersistCodec<String>(
        encode: (v) => v == 'slow'
            ? Future.delayed(const Duration(milliseconds: 10), () => v)
            : v == 'bad'
            ? Future.error(const FormatException('bad'))
            : v,
        decode: (v) => v,
      );
      final q = offlineQueue(
        key: 'q2',
        actions: [add.queued(id: 'add', codec: c0)],
      );
      final c = newContainer();
      Object? error;
      c.enqueue(q, add, 'slow');
      c.enqueue(q, add, 'bad').catchError((Object e) => error = e);
      c.enqueue(q, add, 'fast');
      async.elapse(const Duration(milliseconds: 10));
      expect(server.received, ['add slow', 'add fast']);
      expect(error, isFormatException);
      c.dispose();
    });
  });
}
