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

  testWidgets('bookmarking one story rebuilds every visible story row '
      '(no per-key nodes, docs/dogfood.md D3)', (tester) async {
    await pumpApp(tester);
    // Rows built so far: on screen and in the list's cache extent.
    final built = find.byType(StoryTile, skipOffstage: false).evaluate().length;
    StoryTile.builds = 0;
    await tester.tap(find.byKey(const Key('bookmark-1001')));
    await tester.pumpAndSettle();
    // Each row watches the whole bookmarkedIds set, so every built row
    // rebuilds, plus the new row on the (offstage) Saved tab. With one node
    // per story it would be the toggled row and the new one: 2.
    expect(StoryTile.builds, built + 1);
    expect(built, greaterThan(1));
  });
}
