// ADR-0026: paged lists. One test per decision, and INV-39.
import 'dart:async';

import 'package:orvo/collection.dart';
import 'package:orvo/core.dart';
import 'package:test/test.dart';

/// Lets microtasks run.
Future<void> settle() => Future<void>.delayed(Duration.zero);

/// A backend whose pages answer when the test says so. Pages hold 3 items;
/// the cursor is an offset; [total] items exist.
final class Backend {
  Backend({this.total = 9});

  int total;
  final List<({String term, int offset, Completer<PageResult<int, String>> c})>
  calls = [];
  final List<int> cancelled = [];

  Future<PageResult<int, String>> fetch(
    String term,
    int offset, [
    CancelSignal? cancel,
  ]) {
    final c = Completer<PageResult<int, String>>();
    calls.add((term: term, offset: offset, c: c));
    cancel?.onCancel(() => cancelled.add(offset));
    return c.future;
  }

  /// Answers the oldest unanswered call.
  void answer({Object? error}) {
    final call = calls.firstWhere((call) => !call.c.isCompleted);
    if (error != null) {
      call.c.completeError(error);
      return;
    }
    final end = (call.offset + 3).clamp(0, total);
    call.c.complete(
      PageResult([
        for (var i = call.offset; i < end; i++) '${call.term}$i',
      ], next: end < total ? end : null),
    );
  }

  List<int> get offsets => [for (final call in calls) call.offset];
}

void main() {
  late OrvoContainer container;
  late Backend backend;
  final term = state((ref) => 'a', name: 'term');
  late AsyncDerivedDef<PagedList<String>> list;

  setUp(() {
    container = OrvoContainer();
    backend = Backend();
    list = paged<int, String>(
      (ref, offset) => backend.fetch(ref.watch(term), offset, ref.cancelSignal),
      first: 0,
      name: 'list',
    );
  });
  tearDown(() => container.dispose());

  PagedList<String> data() =>
      (container.read(list) as AsyncData<PagedList<String>>).value;

  test('the first page loads into an AsyncData list', () async {
    container.listen(list, (_, _) {});
    expect(container.read(list), isA<AsyncLoading<PagedList<String>>>());
    backend.answer();
    await settle();
    expect(data().items, ['a0', 'a1', 'a2']);
    expect(data().pageCount, 1);
    expect(data().hasMore, isTrue);
    expect(data().isLoadingMore, isFalse);
  });

  test('loadMore appends pages in order until the end', () async {
    container.listen(list, (_, _) {});
    backend.answer();
    await settle();
    final more = container.loadMore(list);
    expect(data().isLoadingMore, isTrue);
    backend.answer();
    await more;
    expect(data().items, ['a0', 'a1', 'a2', 'a3', 'a4', 'a5']);
    expect(data().isLoadingMore, isFalse);
    final last = container.loadMore(list);
    backend.answer();
    await last;
    expect(data().items, hasLength(9));
    expect(data().pageCount, 3);
    expect(data().hasMore, isFalse);
    await container.loadMore(list);
    expect(backend.offsets, [0, 3, 6], reason: 'nothing after the end');
  });

  test('INV-39: loadMore while a page loads asks for nothing more', () async {
    container.listen(list, (_, _) {});
    backend.answer();
    await settle();
    unawaited(container.loadMore(list));
    unawaited(container.loadMore(list));
    unawaited(container.loadMore(list));
    expect(backend.offsets, [0, 3]);
  });

  test('loadMore before the first page does nothing', () async {
    container.listen(list, (_, _) {});
    await container.loadMore(list);
    expect(backend.offsets, [0]);
  });

  test('loadMore on a list nobody read starts its first page only', () async {
    await container.loadMore(list);
    expect(backend.offsets, [0]);
  });

  test(
    'a failed page keeps the list; loadMore tries the same page again',
    () async {
      container.listen(list, (_, _) {});
      backend.answer();
      await settle();
      final failing = container.loadMore(list);
      backend.answer(error: StateError('offline'));
      await failing;
      final failed = container.read(list);
      expect(failed, isA<AsyncData<PagedList<String>>>());
      expect(data().items, ['a0', 'a1', 'a2']);
      expect(data().loadMoreError, isA<StateError>());
      expect(data().isLoadingMore, isFalse);
      final retry = container.loadMore(list);
      expect(data().loadMoreError, isNull);
      backend.answer();
      await retry;
      expect(data().items, hasLength(6));
      expect(backend.offsets, [0, 3, 3]);
    },
  );

  test('a failed first page is an AsyncError', () async {
    container.listen(list, (_, _) {});
    backend.answer(error: StateError('down'));
    await settle();
    expect(container.read(list), isA<AsyncError<PagedList<String>>>());
  });

  test('INV-39: a watched value changing starts again from the first page; '
      'the page in flight is cancelled and its result ignored', () async {
    container.listen(list, (_, _) {});
    backend.answer();
    await settle();
    unawaited(container.loadMore(list)); // offset 3 for 'a', in flight
    container.set(term.to('b'));
    expect(backend.cancelled, contains(3));
    // The old page answers late: ignored.
    backend.answer();
    await settle();
    final loading = container.read(list);
    expect(loading, isA<AsyncLoading<PagedList<String>>>());
    backend.answer(); // first page of 'b'
    await settle();
    expect(data().items, ['b0', 'b1', 'b2']);
    expect(data().pageCount, 1);
  });

  test('INV-39: refresh keeps the old pages until the new first page, then '
      'starts from it', () async {
    container.listen(list, (_, _) {});
    backend.answer();
    await settle();
    final more = container.loadMore(list);
    backend.answer();
    await more;
    backend.total = 4;
    unawaited(container.refresh(list));
    final refreshing = container.read(list) as AsyncLoading<PagedList<String>>;
    expect(refreshing.previous!.value.items, hasLength(6));
    expect(refreshing.previous!.value.isLoadingMore, isFalse);
    backend.answer();
    await settle();
    expect(data().items, ['a0', 'a1', 'a2']);
    expect(data().hasMore, isTrue);
  });

  test('refresh during a page load cancels it; the previous list shows no '
      'load in progress', () async {
    container.listen(list, (_, _) {});
    backend.answer();
    await settle();
    unawaited(container.loadMore(list));
    unawaited(container.refresh(list));
    expect(backend.cancelled, contains(3));
    final refreshing = container.read(list) as AsyncLoading<PagedList<String>>;
    expect(refreshing.previous!.value.isLoadingMore, isFalse);
  });

  test('nothing watching any more cancels the page load', () async {
    final stop = container.listen(list, (_, _) {});
    backend.answer();
    await settle();
    unawaited(container.loadMore(list));
    stop();
    await settle();
    expect(backend.cancelled, contains(3));
    expect(data().isLoadingMore, isFalse);
    backend.answer(); // late answer: ignored
    await settle();
    expect(data().items, hasLength(3));
  });

  test('a keyed list (family) has its own pages per key, and releasing a '
      'key cancels its page load', () async {
    final results = family(
      (String q) => paged<int, String>(
        (ref, offset) => backend.fetch(q, offset, ref.cancelSignal),
        first: 0,
      ),
    );
    final stopX = container.listen(results('x'), (_, _) {});
    container.listen(results('y'), (_, _) {});
    backend
      ..answer()
      ..answer();
    await settle();
    unawaited(container.loadMore(results('x')));
    stopX();
    await settle();
    expect(backend.cancelled, contains(3));
    final y =
        (container.read(results('y')) as AsyncData<PagedList<String>>).value;
    expect(y.items, ['y0', 'y1', 'y2']);
  });

  test('an override replaces the first page', () async {
    final c = OrvoContainer(
      overrides: [
        list.overrideWith(
          (ref) async => throw UnsupportedError('fake first page'),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(list, (_, _) {});
    await settle();
    expect(c.read(list), isA<AsyncError<PagedList<String>>>());
  });

  test('a later page does not depend on what it watches: a change keeps '
      'the pages', () async {
    final version = state((ref) => 0, name: 'version');
    final pages = paged<int, String>((ref, offset) {
      if (offset > 0) ref.watch(version); // item data, say
      return backend.fetch(ref.watch(term), offset, ref.cancelSignal);
    }, first: 0);
    container.listen(pages, (_, _) {});
    backend.answer();
    await settle();
    final more = container.loadMore(pages);
    backend.answer();
    await more;
    container.set(version.to(1));
    await settle();
    final value = container.read(pages) as AsyncData<PagedList<String>>;
    expect(value.value.pageCount, 2);
    expect(backend.offsets, [0, 3]);
  });

  test('items are unmodifiable', () async {
    container.listen(list, (_, _) {});
    backend.answer();
    await settle();
    expect(() => data().items.add('x'), throwsUnsupportedError);
  });
}
