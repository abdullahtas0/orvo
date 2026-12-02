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
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_news/src/api.dart';
import 'package:orvo_news/src/fake_api.dart';
import 'package:orvo_news/src/state.dart';
import 'package:orvo_news/src/storage.dart';
import 'package:orvo_news/src/ui.dart';

Future<void> sendLifecycle(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(state.toString()),
      (_) {},
    );

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Text entry in profile and release builds (flutter/flutter#161417).
  binding.testTextInput.register();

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
    await tester.pumpAndSettle();
    expect(find.text('Story 1'), findsOneWidget);

    // Scrolling to the end loads the next page; the first stays.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('story-1030')),
      400,
      scrollable: find.descendant(
        of: find.byKey(const Key('feed-list')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(feedStories).valueOrNull!.stories.length,
      greaterThanOrEqualTo(40),
    );

    // Switching feed starts from the top of the new feed.
    await tester.tap(find.byKey(const Key('feed-best')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feed-end')), findsOneWidget);
    expect(find.byType(StoryTile), findsNWidgets(5));

    // Story page: comments, then replies on demand.
    await tester.tap(find.text('Story 3 about Flutter'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('comment-5030')), findsOneWidget);
    expect(
      find.textContaining('Comment 5030 with markup & entities'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('replies-5030')));
    await tester.pumpAndSettle();
    expect(find.text('Reply 50300'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The opened story is shown as read; bookmark it.
    await tester.tap(find.byKey(const Key('bookmark-1003')));
    await tester.pumpAndSettle();
    expect(container.read(readIds), contains(1003));

    // Search, debounced, then open a result.
    await tester.tap(find.byKey(const Key('nav-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-field')), 'flutter');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hit-1003')), findsOneWidget);
    expect(fake.requests.where((r) => r.startsWith('search/')), [
      'search/flutter',
    ]);

    // Saved tab shows the bookmark; the theme toggles and is saved.
    await tester.tap(find.byKey(const Key('nav-saved')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('story-1003')), findsOneWidget);
    await tester.tap(find.byKey(const Key('theme')));
    await tester.pumpAndSettle();
    expect(kv.values['theme.v1'], 'light');
    expect(kv.values['bookmarks.v1'], contains('Story 3 about Flutter'));

    // Offline: pull to refresh fails, the stories stay, retry recovers.
    await tester.tap(find.byKey(const Key('nav-feed')));
    await tester.pumpAndSettle();
    fake.failNext(const HnApiException('You are offline'), count: 1000);
    await tester.fling(
      find.byKey(const Key('feed-list')),
      const Offset(0, 500),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.byType(StoryTile), findsNWidgets(5), reason: 'kept');
    expect(container.read(feedStories).error, isA<HnApiException>());
    fake.failNext(const HnApiException('You are offline'), count: 0);

    // Hidden for longer than staleAfter: the feed reloads on return.
    final before = fake.requests.length;
    await sendLifecycle(tester, AppLifecycleState.inactive);
    await sendLifecycle(tester, AppLifecycleState.hidden);
    now = now.add(staleAfter + const Duration(minutes: 1));
    await sendLifecycle(tester, AppLifecycleState.inactive);
    await sendLifecycle(tester, AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(fake.requests.skip(before), contains('feed/best'));
    expect(container.read(feedStories), isA<AsyncData<Object?>>());
  });
}
