// Widget-level checks of orvo news with the fake API.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_news/src/fake_api.dart';
import 'package:orvo_news/src/state.dart';
import 'package:orvo_news/src/storage.dart';
import 'package:orvo_news/src/ui.dart';

Future<FakeHnApi> pumpApp(WidgetTester tester) async {
  final fake = FakeHnApi(latency: const Duration(milliseconds: 50));
  await tester.pumpWidget(
    OrvoScope(
      overrides: [
        api.overrideWithValue(fake),
        store.overrideWithValue(MemoryStore()),
      ],
      child: const NewsApp(),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  testWidgets('opening another story never shows the previous one', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Story 3 about Flutter'));
    await tester.pumpAndSettle();
    expect(find.text('Comment 5030 with markup & entities'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Story 2'));
    await tester.pump(); // route pushed, thread for story 2 still loading
    await tester.pump(const Duration(milliseconds: 10));
    expect(
      find.textContaining('Comment 5030'),
      findsNothing,
      reason: 'story 3 comments shown on the story 2 page',
    );
    expect(find.byKey(const Key('thread-loading')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.textContaining('Comment 5020'), findsOneWidget);
  });

  testWidgets('bookmarking one story rebuilds only its rows (one node per '
      'story, ADR-0021; it was every built row)', (tester) async {
    await pumpApp(tester);
    StoryTile.builds = 0;
    await tester.tap(find.byKey(const Key('bookmark-1001')));
    await tester.pumpAndSettle();
    // The toggled feed row, and the new row on the (offstage) Saved tab.
    expect(StoryTile.builds, 2);
  });

  testWidgets('pull to refresh reloads the feed and waits for it', (
    tester,
  ) async {
    final fake = await pumpApp(tester);
    final before = fake.requests.where((r) => r == 'feed/top').length;
    await tester.drag(find.byKey(const Key('feed-list')), const Offset(0, 400));
    await tester.pump(); // the drag is released
    await tester.pump(const Duration(seconds: 1)); // indicator arms
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(fake.requests.where((r) => r == 'feed/top').length, before + 1);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });

  testWidgets('replies stay on screen while they reload (#105)', (
    tester,
  ) async {
    final fake = await pumpApp(tester);
    await tester.tap(find.text('Story 3 about Flutter'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('replies-5030')));
    await tester.pumpAndSettle();
    expect(find.text('Reply 50300'), findsOneWidget);

    final requests = fake.requests.length;
    OrvoScope.containerOf(tester.element(find.byKey(const Key('comment-5030'))))
        .invalidate(item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(fake.requests.length, greaterThan(requests), reason: 'reloading');
    expect(find.text('Reply 50300'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Reply 50300'), findsOneWidget);
  });
}
