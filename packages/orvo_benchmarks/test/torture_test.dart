// The story feed written with orvo, riverpod and bloc (lib/torture/): the
// same behavior test against all three, then the size of each
// implementation. Reported in packages/orvo/benchmark/RESULTS.md and, by the
// benchmark workflow, on the public page: with FEED_CODE_JSON set, the sizes
// are also written to that file.
import 'dart:convert';
import 'dart:io';

import 'package:orvo_benchmarks/torture/bloc_feed.dart';
import 'package:orvo_benchmarks/torture/orvo_feed.dart';
import 'package:orvo_benchmarks/torture/riverpod_feed.dart';
import 'package:orvo_benchmarks/torture/spec.dart';
import 'package:test/test.dart';

import 'simplicity_test.dart' show measure;

Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

/// Past the debounce and every request in flight (pages, stories, likes).
Future<void> settled() => wait(debounce.inMilliseconds + 400);

final harnesses = <String, FeedHarness Function()>{
  'orvo': OrvoFeed.new,
  'riverpod': RiverpodFeed.new,
  'bloc': BlocFeed.new,
};

/// What an implementation contains code for, because it calls neither the
/// library nor a package for it. Scenario -> library -> what.
const byHand = {
  'search is debounced: one request for the final text': {
    'riverpod': 'a delay, then a check for a newer query',
  },
  'a newer query aborts the one in flight; its result never shows': {
    'riverpod': 'an abort signal completed in `onDispose`',
    'bloc': 'an abort signal per query',
  },
  'infinite scroll: pages, no double load, the end is known': {
    'riverpod': 'the pages, and the guard against a double load',
    'bloc': 'the pages',
  },
  'a like shows at once in the detail and the list row': {
    'riverpod': 'an update of both notifiers',
    'bloc': 'a stream that updates both blocs',
  },
  'a refused like goes back in both places, with the error': {
    'riverpod': 'the rollback',
    'bloc': 'the rollback',
  },
  'offline: the like shows, waits, survives a restart, then is sent': {
    'orvo': 'showing the waiting like',
    'riverpod': 'the queue, and showing the waiting like',
    'bloc': 'the queue, and showing the waiting like',
  },
  'after process death: the same query and the same open story': {
    'riverpod': 'notifiers saved with the experimental `persist`',
    'bloc': 'JSON of each bloc, saved with `hydrated_bloc`',
  },
};

List<String> ids(FeedHarness f) => [for (final r in f.view.items) r.id];
List<String> searches(FeedHarness f) =>
    f.api.requests.where((r) => r.startsWith('search')).toList();

void main() {
  for (final MapEntry(key: name, value: create) in harnesses.entries) {
    group('$name: the story feed', () {
      late FeedHarness f;
      setUp(() => f = create());
      tearDown(() => f.dispose());

      test('search is debounced: one request for the final text', () async {
        f
          ..type('f')
          ..type('fl')
          ..type('flu');
        await settled();
        expect(searches(f), ['search flu 1']);
        expect(ids(f), ['flu-1', 'flu-2', 'flu-3']);
      });

      test(
        'a newer query aborts the one in flight; its result never shows',
        () async {
          f.type('flu');
          await settled();
          f.type('flut');
          await wait(debounce.inMilliseconds + 20); // 'flut' in flight
          f.type('flutter');
          await settled();
          expect(f.api.aborted, contains('search flut 1'));
          expect(ids(f), ['flutter-1', 'flutter-2', 'flutter-3']);
        },
      );

      test(
        'infinite scroll: pages, no double load, the end is known',
        () async {
          f.type('flu');
          await settled();
          expect(f.view.hasMore, isTrue);
          f
            ..loadMore()
            ..loadMore(); // ignored: a page is loading
          await settled();
          expect(ids(f), hasLength(6));
          f.loadMore();
          await settled();
          expect(ids(f), hasLength(7));
          expect(f.view.hasMore, isFalse);
          f.loadMore();
          await settled();
          expect(searches(f), ['search flu 1', 'search flu 2', 'search flu 3']);
        },
      );

      test('a new query starts again from the first page', () async {
        f.type('flu');
        await settled();
        f.loadMore();
        await settled();
        f.type('dart');
        await settled();
        expect(ids(f), ['dart-1', 'dart-2', 'dart-3']);
      });

      test('a like shows at once in the detail and the list row', () async {
        f.type('flu');
        await settled();
        f.open('flu-2');
        await settled();
        f.api.likeLatency = const Duration(milliseconds: 200);
        f.like();
        await wait(20); // the server has not answered yet
        expect(f.view.detail, (id: 'flu-2', likes: 3, liked: true));
        expect(f.view.items[1], (id: 'flu-2', likes: 3, liked: true));
        await settled();
        expect(f.api.liked, {'flu-2'});
        expect(f.view.detail, (id: 'flu-2', likes: 3, liked: true));
        expect(f.view.items[1], (id: 'flu-2', likes: 3, liked: true));
      });

      test('a refused like goes back in both places, with the error', () async {
        f.type('flu');
        await settled();
        f.open('flu-2');
        await settled();
        f.api.failLikes = 1;
        f.like();
        await wait(20);
        expect(f.view.detail?.liked, isTrue);
        await settled();
        expect(f.view.detail, (id: 'flu-2', likes: 2, liked: false));
        expect(f.view.items[1], (id: 'flu-2', likes: 2, liked: false));
        expect(f.view.likeError, isNotNull);
      });

      test(
        'offline: the like shows, waits, survives a restart, then is sent',
        () async {
          f.type('flu');
          await settled();
          f.open('flu-2');
          await settled();
          f.setOnline(false);
          f.like();
          await settled();
          expect(f.view.detail, (id: 'flu-2', likes: 3, liked: true));
          expect(f.view.items[1].liked, isTrue);
          expect(f.api.requests.where((r) => r.startsWith('like')), isEmpty);

          await f.restart(); // the OS killed the app; it opens offline
          f.setOnline(true);
          await settled();
          await settled();
          expect(f.api.liked, {'flu-2'});
          expect(f.view.detail, (id: 'flu-2', likes: 3, liked: true));
          expect(f.view.items[1], (id: 'flu-2', likes: 3, liked: true));
        },
      );

      test(
        'after process death: the same query and the same open story',
        () async {
          f.type('flu');
          await settled();
          f.open('flu-3');
          await settled();
          await f.restart();
          await settled();
          expect(f.view.query, 'flu');
          expect(ids(f), ['flu-1', 'flu-2', 'flu-3']);
          expect(f.view.detail, (id: 'flu-3', likes: 3, liked: false));
        },
      );
    });
  }

  test('size of each implementation (printed for RESULTS.md)', () {
    final rows = <String>[];
    final libraries = <String, Object>{};
    for (final (lib, file) in [
      ('orvo', 'orvo_feed.dart'),
      ('riverpod 3.5.0', 'riverpod_feed.dart'),
      ('bloc 9.2.3', 'bloc_feed.dart'),
    ]) {
      final m = measure(File('lib/torture/$file').readAsStringSync());
      rows.add('| $lib | ${m.lines} | ${m.types} | ${m.packages.length} |');
      libraries[lib.split(' ').first] = {
        'lines': m.lines,
        'types': m.types,
        'packages': m.packages,
      };
    }
    // ignore: avoid_print
    print(
      [
        '| Library | Lines | Types written | Extra packages |',
        '|---|---|---|---|',
        ...rows,
      ].join('\n'),
    );
    if (Platform.environment['FEED_CODE_JSON'] case final path?) {
      File(path).writeAsStringSync(
        jsonEncode({'libraries': libraries, 'byHand': byHand}),
      );
    }
  });
}
