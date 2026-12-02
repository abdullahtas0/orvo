// End-to-end test of orvo news against an in-memory Hacker News, so it is
// deterministic on every target:
//   flutter test integration_test/app_test.dart -d <device>
//   flutter drive --profile --driver=test_driver/integration_test.dart \
//     --target=integration_test/app_test.dart -d <device>
//
// It walks the whole app as a user would: feed, paging, feed switch, story
// page with lazily loaded replies, search, bookmarks, theme, an offline
// error with retry, and a reload after the app was hidden for a while.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_news/src/api.dart';
import 'package:orvo_news/src/fake_api.dart';
import 'package:orvo_news/src/state.dart';
import 'package:orvo_news/src/storage.dart';
import 'package:orvo_news/src/ui.dart';

import 'support.dart';

Future<void> sendLifecycle(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      (_) {},
    );

/// pumpAndSettle with a 30 s limit; on timeout, fails with what is still
/// animating and the state of every async node, so a hang can be diagnosed
/// from the CI log.
Future<void> settle(WidgetTester tester, OrvoContainer container) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 30),
    );
  } on FlutterError catch (e) {
    fail('${e.message}\n${diagnostics(container)}');
  }
}

/// Pumps until [condition] holds, for at most 30 s. Waiting for frames to
/// stop is not enough: a request can still be pending when no frame is
/// scheduled (and a macOS window that is not in front gets no frames,
/// flutter/flutter#176850).
Future<void> until(
  WidgetTester tester,
  OrvoContainer container,
  String what,
  bool Function() condition,
) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (!condition()) {
    if (DateTime.now().isAfter(end)) {
      fail('timed out waiting for $what\n${diagnostics(container)}');
    }
    await tester.pump(const Duration(milliseconds: 50));
  }
}

String diagnostics(OrvoContainer container) {
  final animating = [
    for (final element
        in find.byWidgetPredicate((w) => w is ProgressIndicator).evaluate())
      '${element.widget.runtimeType}(${element.widget.key})',
  ];
  return 'progress indicators: $animating\n'
      'feedIds: ${container.read(feedIds)}\n'
      'feedStories: ${container.read(feedStories)}\n'
      'searchQuery: "${container.read(searchQuery)}"\n'
      'searchResults: ${container.read(searchResults)}';
}

bool found(Finder finder) => finder.evaluate().isNotEmpty;

void main() {
  initIntegrationTest();

  testWidgets('a full session', (tester) async {
    final fake = FakeHnApi();
    final kv = MemoryStore();
    var now = fake.now;
    final container = OrvoContainer(
      overrides: [api.overrideWithValue(fake), store.overrideWithValue(kv)],
      scheduler: FrameAwareScheduler(),
      clock: () => now,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      OrvoScope.withContainer(container: container, child: const NewsApp()),
    );

    // Feed: a spinner, then the first page.
    expect(find.byKey(const Key('feed-loading')), findsOneWidget);
    await until(
      tester,
      container,
      'the first page',
      () => found(find.text('Story 1')),
    );

    // Scrolling to the end loads the next page; the first stays.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('story-1030')),
      400,
      scrollable: find.descendant(
        of: find.byKey(const Key('feed-list')),
        matching: find.byType(Scrollable),
      ),
    );
    await until(
      tester,
      container,
      'the second page',
      () => (container.read(feedStories).valueOrNull?.items.length ?? 0) >= 40,
    );

    // Switching feed starts from the top of the new feed.
    await tester.tap(find.byKey(const Key('feed-best')));
    await until(tester, container, 'the best feed', () {
      final value = container.read(feedStories);
      return !value.isLoading && value.valueOrNull?.items.length == 5;
    });
    // Checked through the data: how many rows are built depends on the
    // screen height (the CI emulator showed 4 of 5).
    expect(container.read(feedStories).valueOrNull!.items, [
      1001,
      1002,
      1003,
      1004,
      1005,
    ]);
    await tester.scrollUntilVisible(
      find.byKey(const Key('feed-end')),
      200,
      scrollable: find.descendant(
        of: find.byKey(const Key('feed-list')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Story 3 about Flutter'),
      -200,
      scrollable: find.descendant(
        of: find.byKey(const Key('feed-list')),
        matching: find.byType(Scrollable),
      ),
    );

    // Story page: comments, then replies on demand.
    await tester.tap(find.text('Story 3 about Flutter'));
    await until(
      tester,
      container,
      'the comments',
      () => found(find.byKey(const Key('comment-5030'))),
    );
    expect(
      find.textContaining('Comment 5030 with markup & entities'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('replies-5030')));
    await until(
      tester,
      container,
      'the replies',
      () => found(find.text('Reply 50300')),
    );
    await tester.pageBack();
    await settle(tester, container);

    // The opened story is shown as read; bookmark it.
    await tester.tap(find.byKey(const Key('bookmark-1003')));
    await settle(tester, container);
    expect(container.read(readIds), contains(1003));

    // Search, debounced, then open a result.
    await tester.tap(find.byKey(const Key('nav-search')));
    await settle(tester, container);
    await tester.enterText(find.byKey(const Key('search-field')), 'flutter');
    await tester.pump(const Duration(milliseconds: 400));
    await until(
      tester,
      container,
      'the search results',
      () => found(find.byKey(const Key('hit-1003'))),
    );
    expect(fake.requests.where((r) => r.startsWith('search/')), [
      'search/flutter',
    ]);

    // Saved tab shows the bookmark; the theme toggles and is saved.
    await tester.tap(find.byKey(const Key('nav-saved')));
    await settle(tester, container);
    expect(find.byKey(const Key('story-1003')), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme')));
    await settle(tester, container);
    // Saved after the debounce (ADR-0028).
    await until(
      tester,
      container,
      'the theme to be saved',
      () => kv.values['theme.v1'] == 'orvo:v1\nlight',
    );
    expect(kv.values['bookmarks.v1'], contains('Story 3 about Flutter'));

    // Offline: a refresh fails and the stories stay. (Pull to refresh is
    // covered with fake time in test/widget_test.dart; a real-time fling is
    // timing-dependent.)
    await tester.tap(find.byKey(const Key('nav-feed')));
    await settle(tester, container);
    fake.failNext(const HnApiException('You are offline'), count: 1000);
    await tester.tap(find.byKey(const Key('refresh')));
    await until(
      tester,
      container,
      'the refresh to fail',
      () => container.read(feedStories).error is HnApiException,
    );
    expect(
      container.read(feedStories).valueOrNull!.items,
      hasLength(5),
      reason: 'the stories already shown are kept',
    );
    expect(find.byType(StoryTile), findsWidgets);
    fake.failNext(const HnApiException('You are offline'), count: 0);

    // Hidden for longer than staleAfter: the feed reloads on return.
    final before = fake.requests.length;
    await sendLifecycle(tester, AppLifecycleState.inactive);
    await sendLifecycle(tester, AppLifecycleState.hidden);
    now = now.add(staleAfter + const Duration(minutes: 1));
    await sendLifecycle(tester, AppLifecycleState.inactive);
    await sendLifecycle(tester, AppLifecycleState.resumed);
    await until(
      tester,
      container,
      'the reload after returning',
      () =>
          fake.requests.skip(before).contains('feed/best') &&
          container.read(feedStories) is AsyncData<Object?>,
    );
  });
}
