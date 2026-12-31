// ADR-0054, INV-74: what a queued call changes shows while it is queued.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

import '../support/property.dart';

/// Numbers by key. A write appends to one; reads and writes are answered
/// after [delay].
final class Server {
  final Map<String, List<String>> data = {};
  Duration delay = Duration.zero;
  int reads = 0;
  bool isOnline = true;
  bool reject = false;

  Future<List<String>> read(String key) async {
    reads++;
    await Future<void>.delayed(delay);
    return List.of(data[key] ?? const []);
  }

  Future<void> append(String key, String value) async {
    await Future<void>.delayed(delay);
    if (!isOnline || reject) throw Exception('failed');
    final list = data[key] ??= [];
    if (!list.contains(value)) list.add(value);
  }
}

List<String> add(List<String> list, String value) =>
    list.contains(value) ? list : [...list, value];

void main() {
  late Server server;
  late MemoryPersistStore store;
  late Family<String, AsyncDerivedDef<List<String>>> notes;
  late ActionDef<String, void> append;
  late OfflineQueue queue;

  /// `key:value`.
  (String, String) parse(String text) {
    final [key, value] = text.split(':');
    return (key, value);
  }

  OfflineQueue newQueue({
    bool reload = true,
    bool each = false,
    PersistCodec<String> codec = PersistCodec.string,
  }) => offlineQueue(
    key: 'q',
    actions: [
      append.queued(
        id: 'append',
        codec: codec,
        reload: reload,
        changes: (text) {
          final (key, value) = parse(text);
          return [
            if (each)
              notes.changeEach((list) => add(list, value))
            else
              notes(key).change((list) => add(list, value)),
          ];
        },
      ),
    ],
    retry: RetryPolicy.none,
  );

  setUp(() {
    server = Server();
    store = MemoryPersistStore();
    notes = family(
      (String key) =>
          query((ref) => server.read(key), cacheTime: Duration.zero),
    );
    append = action((ref, String text) {
      final (key, value) = parse(text);
      return server.append(key, value);
    });
    queue = newQueue();
  });

  OrvoContainer open({bool isOnline = false, PersistStore? on}) {
    server.isOnline = isOnline;
    return OrvoContainer(
      overrides: [persistStore.overrideWithValue(on ?? store)],
      retry: RetryPolicy.none,
    )..set(online.to(isOnline));
  }

  void goOnline(OrvoContainer c) {
    server.isOnline = true;
    c.set(online.to(true));
  }

  List<String>? shown(OrvoContainer c, String key) =>
      c.read(notes(key)).valueOrNull;

  void settle(FakeAsync async) => async.elapse(Duration.zero);

  test('INV-74: shown while it waits, on data from later loads too', () {
    fakeAsync((async) {
      server.data['a'] = ['0'];
      final c = open()..listen(notes('a'), (_, _) {});
      settle(async);
      c.enqueue(queue, append, 'a:1');
      settle(async);
      expect(shown(c, 'a'), ['0', '1']);
      server.data['a'] = ['0', 'other'];
      c.refresh(notes('a')).ignore();
      settle(async);
      expect(shown(c, 'a'), ['0', 'other', '1']);
      c.dispose();
    });
  });

  test('INV-74: shown after a restart, on nodes made after it', () {
    fakeAsync((async) {
      final a = open()
        ..enqueue(queue, append, 'a:1')
        ..enqueue(queue, append, 'a:2');
      settle(async);
      a.dispose();
      final b = open()
        ..read(queue.status)
        ..listen(notes('a'), (_, _) {});
      settle(async);
      expect(shown(b, 'a'), ['1', '2']);
      b.listen(notes('b'), (_, _) {});
      settle(async);
      expect(shown(b, 'b'), isEmpty);
      b.dispose();
    });
  });

  test('INV-74: a member released and made again shows it', () {
    fakeAsync((async) {
      final c = open();
      final stop = c.listen(notes('a'), (_, _) {});
      c.enqueue(queue, append, 'a:1');
      settle(async);
      stop();
      settle(async);
      c.listen(notes('a'), (_, _) {});
      expect(shown(c, 'a'), isNull, reason: 'it was released');
      settle(async);
      expect(shown(c, 'a'), ['1']);
      c.dispose();
    });
  });

  test('INV-74: changeEach reaches members made later', () {
    fakeAsync((async) {
      final all = newQueue(each: true);
      final c = open()..listen(notes('a'), (_, _) {});
      c.enqueue(all, append, 'a:1');
      settle(async);
      c.listen(notes('b'), (_, _) {});
      settle(async);
      expect(shown(c, 'a'), ['1']);
      expect(shown(c, 'b'), ['1']);
      c.dispose();
    });
  });

  test('success: the target reloads once and nothing flashes back', () {
    fakeAsync((async) {
      server
        ..data['a'] = ['0']
        ..delay = const Duration(milliseconds: 10);
      final c = open();
      final seen = <String>[];
      c.listen(notes('a'), (_, v) {
        if (v.valueOrNull case final list?) seen.add(list.join());
      });
      async.elapse(const Duration(milliseconds: 10));
      c.enqueue(queue, append, 'a:1');
      async.elapse(const Duration(milliseconds: 10));
      final before = server.reads;
      goOnline(c);
      // `online` may reload it; the change is on top of that data too.
      async.elapse(const Duration(seconds: 1));
      expect(shown(c, 'a'), ['0', '1']);
      expect(seen.skipWhile((s) => s == '0').toSet(), {'01'});
      expect(server.reads - before, lessThanOrEqualTo(2));
      // The change is gone: what the server says is what shows.
      server.data['a'] = ['9'];
      c.refresh(notes('a')).ignore();
      async.elapse(const Duration(seconds: 1));
      expect(shown(c, 'a'), ['9']);
      c.dispose();
    });
  });

  test('reload: false keeps the change without a load', () {
    fakeAsync((async) {
      final keep = newQueue(reload: false);
      final c = open(isOnline: true)..listen(notes('a'), (_, _) {});
      settle(async);
      final before = server.reads;
      c.enqueue(keep, append, 'a:1');
      async.elapse(const Duration(seconds: 1));
      expect(c.read(keep.status).pending, isEmpty);
      expect(shown(c, 'a'), ['1']);
      expect(server.reads, before);
      c.dispose();
    });
  });

  test('a node made after the call succeeded does not get its change', () {
    fakeAsync((async) {
      final c = open(isOnline: true)..enqueue(queue, append, 'a:1');
      settle(async);
      expect(c.read(queue.status).pending, isEmpty);
      server.data['a'] = ['server'];
      c.listen(notes('a'), (_, _) {});
      settle(async);
      expect(shown(c, 'a'), ['server']);
      c.dispose();
    });
  });

  test('a blocked call keeps its change; discardHead removes only that', () {
    fakeAsync((async) {
      server.reject = true;
      final c = open(isOnline: true)..listen(notes('a'), (_, _) {});
      c
        ..enqueue(queue, append, 'a:1')
        ..enqueue(queue, append, 'a:2');
      settle(async);
      expect(c.read(queue.status).isBlocked, isTrue);
      expect(shown(c, 'a'), ['1', '2']);
      c
        ..set(online.to(false))
        ..discardHead(queue);
      expect(shown(c, 'a'), ['2']);
      c.dispose();
    });
  });

  test('an overridden family shows the change', () {
    fakeAsync((async) {
      final c = OrvoContainer(
        overrides: [
          persistStore.overrideWithValue(store),
          notes.overrideWith((key) => query((ref) async => ['fake $key'])),
        ],
      )..set(online.to(false));
      c
        ..listen(notes('a'), (_, _) {})
        ..enqueue(queue, append, 'a:1');
      settle(async);
      expect(shown(c, 'a'), ['fake a', '1']);
      c.dispose();
    });
  });

  test('what a call does not change is not notified', () {
    fakeAsync((async) {
      final c = open();
      var notified = 0;
      c.listen(notes('b'), (_, _) => notified++);
      settle(async);
      c.enqueue(queue, append, 'a:1');
      settle(async);
      expect(notified, 1, reason: 'its first data');
      c.enqueue(queue, append, 'b:1');
      settle(async);
      expect(notified, 2);
      c.enqueue(queue, append, 'a:2');
      settle(async);
      c.discardHead(queue);
      settle(async);
      expect(notified, 2);
      c.dispose();
    });
  });

  test('the queue neither makes nor loads a target', () {
    fakeAsync((async) {
      final c = open()..enqueue(queue, append, 'a:1');
      settle(async);
      expect(server.reads, 0);
      goOnline(c);
      settle(async);
      expect(c.read(queue.status).pending, isEmpty);
      expect(server.reads, 0);
      c.dispose();
    });
  });

  test('changes that throw: enqueue fails and nothing is queued', () {
    fakeAsync((async) {
      final c = open();
      Object? error;
      c.enqueue(queue, append, 'no colon').catchError((Object e) => error = e);
      settle(async);
      expect(error, isA<StateError>());
      expect(c.read(queue.status).pending, isEmpty);
      c.dispose();
    });
  });

  test('stored calls that cannot be decoded, or whose action is gone, '
      'change nothing', () {
    fakeAsync((async) {
      final a = open()..enqueue(queue, append, 'a:1');
      settle(async);
      a.dispose();
      final broken = newQueue(
        codec: PersistCodec(
          encode: (v) => v,
          decode: (_) => throw const FormatException('old format'),
        ),
      );
      for (final q in [broken, offlineQueue(key: 'q', actions: [])]) {
        final b = open(isOnline: true)
          ..read(q.status)
          ..listen(notes('a'), (_, _) {});
        settle(async);
        expect(shown(b, 'a'), isEmpty);
        expect(b.read(q.status).isBlocked, isTrue);
        b.dispose();
      }
    });
  });

  test('stored calls go under the ones queued before they were known', () {
    fakeAsync((async) {
      final a = open()..enqueue(queue, append, 'a:1');
      settle(async);
      a.dispose();
      // A slow store and a slow codec: both ways to learn about it late.
      final slow = newQueue(
        codec: PersistCodec(
          encode: (v) => v,
          decode: (v) =>
              Future.delayed(const Duration(milliseconds: 10), () => v),
        ),
      );
      final b = open(on: _SlowStore(store.values))
        ..listen(notes('a'), (_, _) {})
        ..enqueue(slow, append, 'a:2');
      settle(async);
      expect(shown(b, 'a'), ['2']);
      async.elapse(const Duration(milliseconds: 20));
      expect(shown(b, 'a'), ['1', '2']);
      b.dispose();
    });
  });

  test('a stored call goes under what was written before it was known', () {
    fakeAsync((async) {
      final a = open()..enqueue(queue, append, 'b:1');
      settle(async);
      a.dispose();
      final slow = newQueue(
        codec: PersistCodec(
          encode: (v) => v,
          decode: (v) =>
              Future.delayed(const Duration(milliseconds: 10), () => v),
        ),
      );
      final b = open()
        ..listen(notes('a'), (_, _) {})
        ..listen(notes('b'), (_, _) {});
      settle(async);
      b.enqueue(slow, append, 'a:queued');
      settle(async);
      b
        ..setData(notes('a'), (_) => ['confirmed'])
        ..setData(notes('b'), (_) => ['confirmed']);
      async.elapse(const Duration(milliseconds: 10));
      expect(shown(b, 'a'), ['confirmed'], reason: 'written after the call');
      expect(shown(b, 'b'), ['confirmed', '1'], reason: 'on top of the data');
      b.dispose();
    });
  });

  test('the change is of the argument as it was given', () {
    fakeAsync((async) {
      final sent = <String>[];
      final send = action((ref, List<String> keys) async => sent.addAll(keys));
      final q = offlineQueue(
        key: 'q',
        actions: [
          send.queued(
            id: 'send',
            codec: PersistCodec.json(
              (keys) => keys,
              (json) => (json! as List<Object?>).cast<String>(),
            ),
            changes: (keys) => [
              for (final key in keys) notes(key).change((l) => add(l, 'x')),
            ],
          ),
        ],
      );
      final c = open()
        ..listen(notes('a'), (_, _) {})
        ..listen(notes('b'), (_, _) {});
      settle(async);
      final keys = ['a'];
      c.enqueue(q, send, keys);
      keys[0] = 'b';
      settle(async);
      expect(shown(c, 'a'), ['x']);
      expect(shown(c, 'b'), isEmpty);
      goOnline(c);
      settle(async);
      expect(sent, ['a']);
      c.dispose();
    });
  });

  test('a stored call that succeeds before its changes are known reloads '
      'its target', () {
    fakeAsync((async) {
      final a = open()..enqueue(queue, append, 'a:1');
      settle(async);
      a.dispose();
      var decodes = 0;
      final cached = newQueue(
        codec: PersistCodec(
          encode: (v) => v,
          // The first is slow, the next finds the value in a cache.
          decode: (v) => decodes++ == 0
              ? Future.delayed(const Duration(milliseconds: 50), () => v)
              : v,
        ),
      );
      final b = open(isOnline: true)..listen(notes('a'), (_, _) {});
      settle(async);
      expect(shown(b, 'a'), isEmpty);
      b.read(cached.status);
      async.elapse(const Duration(milliseconds: 60));
      expect(b.read(cached.status).pending, isEmpty);
      expect(shown(b, 'a'), ['1']);
      b.dispose();
    });
  });

  test('a stored call whose changes cannot be decoded does not stop the '
      'queue', () {
    for (final isOnline in [true, false]) {
      final errors = <Object>[];
      runZonedGuarded(() {
        fakeAsync((async) {
          store = MemoryPersistStore();
          server.data.clear();
          final a = open()..enqueue(queue, append, 'a:1');
          settle(async);
          a.dispose();
          var decodes = 0;
          final q = newQueue(
            codec: PersistCodec(
              encode: (v) => v,
              decode: (v) => decodes++ == 0
                  ? Future.delayed(
                      const Duration(milliseconds: 50),
                      () => throw const FormatException('changes'),
                    )
                  : v,
            ),
          );
          final b = open(isOnline: isOnline)..read(q.status);
          async.elapse(const Duration(milliseconds: 60));
          if (!isOnline) goOnline(b);
          settle(async);
          expect(b.read(q.status).pending, isEmpty);
          expect(server.data['a'], ['1']);
          b.enqueue(q, append, 'a:2');
          settle(async);
          expect(server.data['a'], ['1', '2']);
          b.dispose();
        });
      }, (error, _) => errors.add(error));
      expect(errors, isEmpty);
    }
  });

  for (final reload in [true, false]) {
    test('a change that throws is reported once and left out '
        '(reload: $reload)', () {
      final errors = <Object>[];
      runZonedGuarded(() {
        fakeAsync((async) {
          final q = offlineQueue(
            key: 'q',
            actions: [
              append.queued(
                id: 'append',
                codec: PersistCodec.string,
                reload: reload,
                changes: (text) {
                  final (key, value) = parse(text);
                  return [
                    notes(key).change(
                      (list) => value == 'bad'
                          ? throw StateError('update')
                          : add(list, value),
                    ),
                  ];
                },
              ),
            ],
          );
          final c = open()..listen(notes('a'), (_, _) {});
          settle(async);
          var stored = 0;
          c.enqueue(q, append, 'a:bad').then((_) => stored++);
          c.enqueue(q, append, 'a:1').then((_) => stored++);
          settle(async);
          expect(stored, 2);
          expect(c.read(q.status).pending, hasLength(2));
          expect(shown(c, 'a'), ['1']);
          goOnline(c);
          settle(async);
          expect(c.read(q.status).pending, isEmpty);
          expect(server.data['a'], ['bad', '1']);
          c.dispose();
        });
      }, (error, _) => errors.add(error));
      expect(errors, [isStateError]);
    });
  }

  test('the changes of two queues keep their order on a new node', () {
    fakeAsync((async) {
      final other = offlineQueue(
        key: 'other',
        actions: [
          append.queued(
            id: 'append',
            codec: PersistCodec.string,
            changes: (text) {
              final (key, value) = parse(text);
              return [notes(key).change((list) => add(list, value))];
            },
          ),
        ],
      );
      final c = open();
      final stop = c.listen(notes('a'), (_, _) {});
      settle(async);
      c
        ..enqueue(queue, append, 'a:1')
        ..enqueue(other, append, 'a:2')
        ..enqueue(queue, append, 'a:3');
      settle(async);
      expect(shown(c, 'a'), ['1', '2', '3']);
      stop();
      async.elapse(const Duration(hours: 1));
      expect(c.peekIfCreated(notes('a')), isNull);
      c.listen(notes('a'), (_, _) {});
      settle(async);
      expect(shown(c, 'a'), ['1', '2', '3']);
      c.dispose();
    });
  });

  test('a scope that computes the target itself is not changed', () {
    fakeAsync((async) {
      final source = state((ref) => 'root');
      final here = query((ref) async => [ref.watch(source)]);
      final q = offlineQueue(
        key: 'q',
        actions: [
          append.queued(
            id: 'append',
            codec: PersistCodec.string,
            changes: (text) => [here.change((l) => add(l, text))],
          ),
        ],
      );
      final c = open()..listen(here, (_, _) {});
      final own = c.scope(overrides: [source.overrideWithValue('scope')])
        ..listen(here, (_, _) {});
      final shared = c.scope()..listen(here, (_, _) {});
      own.enqueue(q, append, 'a:1');
      settle(async);
      expect(c.read(here).valueOrNull, ['root', 'a:1']);
      expect(shared.read(here).valueOrNull, ['root', 'a:1']);
      expect(own.read(here).valueOrNull, ['scope']);
      own.dispose();
      shared.dispose();
      c.dispose();
    });
  });

  property('INV-74: what shows is the server data with every queued change', (
    random,
    _,
  ) {
    final steps = <String>[];
    FakeAsync().run((async) {
      final server = Server();
      final store = MemoryPersistStore();
      final notes = family(
        (String key) =>
            query((ref) => server.read(key), cacheTime: Duration.zero),
      );
      final append = action((ref, String text) {
        final [key, value] = text.split(':');
        return server.append(key, value);
      });
      final queue = offlineQueue(
        key: 'q',
        actions: [
          append.queued(
            id: 'append',
            codec: PersistCodec.string,
            changes: (text) {
              final [key, value] = text.split(':');
              return [notes(key).change((l) => add(l, value))];
            },
          ),
        ],
        retry: RetryPolicy.none,
      );
      final watching = <String, void Function()>{};
      final discarded = <String>{};
      late OrvoContainer c;
      void open() {
        c = OrvoContainer(
          overrides: [persistStore.overrideWithValue(store)],
          retry: RetryPolicy.none,
        )..set(online.to(server.isOnline));
        c.read(queue.status);
      }

      void check() {
        final pending = [
          for (final p in c.read(queue.status).pending) p.argument,
        ];
        for (final key in watching.keys) {
          final list = c.read(notes(key)).valueOrNull;
          if (list == null) continue;
          final waiting = [
            for (final p in pending)
              if (p.startsWith('$key:')) p.substring(2),
          ];
          // Every queued change is there, in call order after the server's.
          final onServer = server.data[key] ?? const <String>[];
          final expected = [
            for (final v in waiting)
              if (!onServer.contains(v)) v,
          ];
          final got = [
            for (final v in list)
              if (!onServer.contains(v)) v,
          ];
          if (got.join(',') != expected.join(',')) {
            throw StateError(
              '$key shows $list, server $onServer, waiting $waiting; $steps',
            );
          }
          // Nothing the server has is missing, and it comes first.
          if (list.take(onServer.length).join(',') != onServer.join(',')) {
            throw StateError('$key shows $list, server $onServer; $steps');
          }
          if (list.toSet().length != list.length) {
            throw StateError('$key shows twice: $list; $steps');
          }
          for (final v in discarded) {
            if (v.startsWith('$key:') &&
                !onServer.contains(v.substring(2)) &&
                list.contains(v.substring(2))) {
              throw StateError('discarded $v shows: $list; $steps');
            }
          }
        }
      }

      open();
      var next = 0;
      for (var step = 0; step < 40; step++) {
        final key = random.nextBool() ? 'a' : 'b';
        switch (random.nextInt(9)) {
          case 0 || 1:
            steps.add('enqueue $key:$next');
            c.enqueue(queue, append, '$key:${next++}');
          case 2:
            server.isOnline = !server.isOnline;
            steps.add(server.isOnline ? 'online' : 'offline');
            c.set(online.to(server.isOnline));
          case 3:
            server.reject = !server.reject;
            steps.add('reject ${server.reject}');
          case 4:
            final stop = watching.remove(key);
            if (stop != null) {
              steps.add('unwatch $key');
              stop();
            } else {
              steps.add('watch $key');
              watching[key] = c.listen(notes(key), (_, _) {});
            }
          case 5:
            final status = c.read(queue.status);
            if (status.pending.isNotEmpty && !status.isReplaying) {
              steps.add('discard ${status.pending.first.argument}');
              discarded.add(status.pending.first.argument);
              c.discardHead(queue);
            }
          case 6:
            steps.add('retry');
            c.retryQueue(queue);
          case 7:
            steps.add('restart');
            c.dispose();
            async.flushMicrotasks();
            open();
            for (final key in List.of(watching.keys)) {
              watching[key] = c.listen(notes(key), (_, _) {});
            }
          default:
            steps.add('refresh');
            c.invalidate(notes(key));
        }
        async.elapse(Duration.zero);
        async.elapse(const Duration(milliseconds: 1));
        check();
      }
      c.dispose();
    });
  });
}

final class _SlowStore implements PersistStore {
  _SlowStore(this.values);

  final Map<String, String> values;

  @override
  Future<String?> read(String key) =>
      Future.delayed(const Duration(milliseconds: 10), () => values[key]);

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}
