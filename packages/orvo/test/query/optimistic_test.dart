// ADR-0027: optimistic updates of server data. One test per decision.
import 'dart:async';

import 'package:orvo/core.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

/// A server holding a list of ints; reads and writes answer when told.
final class Server {
  List<int> data = [1, 2, 3];
  final List<Completer<List<int>>> reads = [];

  Future<List<int>> read() {
    final c = Completer<List<int>>();
    reads.add(c);
    return c.future;
  }

  /// Answers every open read with the current data.
  void answerReads() {
    for (final c in reads) {
      if (!c.isCompleted) c.complete(List.of(data));
    }
  }
}

void main() {
  late OrvoContainer container;
  late Server server;
  late AsyncDerivedDef<List<int>> list;

  setUp(() {
    container = OrvoContainer(retry: RetryPolicy.none);
    server = Server();
    list = query((ref) => server.read(), name: 'list');
  });
  tearDown(() => container.dispose());

  List<int>? shown() => container.read(list).valueOrNull;

  Future<void> loaded() async {
    container.listen(list, (_, _) {});
    server.answerReads();
    await settle();
  }

  test('the change shows at once', () async {
    await loaded();
    final write = Completer<void>();
    unawaited(container.optimistic(list, (l) => [...l, 4], () => write.future));
    expect(shown(), [1, 2, 3, 4]);
  });

  test('a failure undoes only its own change and rethrows', () async {
    await loaded();
    final first = Completer<void>();
    final second = Completer<void>();
    final a = container.optimistic(list, (l) => [...l, 4], () => first.future);
    unawaited(
      container.optimistic(list, (l) => [...l, 5], () => second.future),
    );
    expect(shown(), [1, 2, 3, 4, 5]);
    first.completeError(StateError('rejected'));
    await expectLater(a, throwsStateError);
    expect(shown(), [1, 2, 3, 5], reason: 'the other change stays');
  });

  test('success reloads; the change stays until the reload arrives, so the '
      'old value never flashes back', () async {
    await loaded();
    final write = Completer<void>();
    final done = container.optimistic(list, (l) => [...l, 4], () async {
      await write.future;
      server.data = [1, 2, 3, 4];
    });
    write.complete();
    await done;
    expect(server.reads, hasLength(2), reason: 'invalidated: reloading');
    expect(shown(), [1, 2, 3, 4], reason: 'still the change, not [1, 2, 3]');
    server.answerReads();
    await settle();
    expect(shown(), [1, 2, 3, 4], reason: 'the server data, once');
  });

  test('data from the server arriving during the request keeps the change '
      'on top', () async {
    await loaded();
    final write = Completer<void>();
    unawaited(container.optimistic(list, (l) => [...l, 4], () => write.future));
    server.data = [1, 2, 3, 9];
    unawaited(container.refresh(list));
    server.answerReads();
    await settle();
    expect(shown(), [1, 2, 3, 9, 4]);
  });

  test('a reload that started before the request finished does not remove '
      'the change', () async {
    await loaded();
    final write = Completer<void>();
    final done = container.optimistic(list, (l) => [...l, 4], () async {
      await write.future;
      server.data = [1, 2, 3, 4];
    });
    unawaited(container.refresh(list)); // started before the write finishes
    final early = server.reads.last;
    write.complete();
    await done;
    early.complete([1, 2, 3]); // old data, from before the write
    await settle();
    expect(shown(), [1, 2, 3, 4], reason: 'old data with the change on top');
  });

  test('without data yet, the change waits for it', () async {
    container.listen(list, (_, _) {});
    final write = Completer<void>();
    unawaited(container.optimistic(list, (l) => [...l, 4], () => write.future));
    expect(container.read(list), isA<AsyncLoading<List<int>>>());
    server.answerReads();
    await settle();
    expect(shown(), [1, 2, 3, 4]);
  });

  test('while refreshing, the previous data shows the change too', () async {
    await loaded();
    final write = Completer<void>();
    unawaited(container.optimistic(list, (l) => [...l, 4], () => write.future));
    unawaited(container.refresh(list));
    final value = container.read(list) as AsyncLoading<List<int>>;
    expect(value.previous!.value, [1, 2, 3, 4]);
  });

  test('nothing watching: success removes the change at once', () async {
    final stop = container.listen(list, (_, _) {});
    server.answerReads();
    await settle();
    stop();
    await settle();
    await container.optimistic(list, (l) => [...l, 4], () async {});
    expect(server.reads, hasLength(1), reason: 'unwatched: no reload');
    // The next read loads it (INV-67), over the data without the change.
    final value = container.read(list);
    expect(value, isA<AsyncLoading<List<int>>>());
    expect(value.valueOrNull, [1, 2, 3]);
    expect(server.reads, hasLength(2));
  });

  test('in an action, a failure lands in the action state', () async {
    await loaded();
    final add = action(
      (ActionRef ref, int n) => ref.optimistic(
        list,
        (l) => [...l, n],
        () async => throw StateError('rejected'),
      ),
    );
    await container.run(add, 4);
    expect(container.read(add), isA<AsyncError<void>>());
    expect(shown(), [1, 2, 3]);
  });

  test('a keyed query works per key', () async {
    final item = family(
      (int id) => query((ref) async => id * 10, name: 'item($id)'),
    );
    container
      ..listen(item(1), (_, _) {})
      ..listen(item(2), (_, _) {});
    await settle();
    final write = Completer<void>();
    unawaited(container.optimistic(item(1), (v) => v + 1, () => write.future));
    expect(container.read(item(1)).valueOrNull, 11);
    expect(container.read(item(2)).valueOrNull, 20);
  });
}
