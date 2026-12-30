// The extension against the real orvo bridge, in one process: an "app"
// container attached to DevToolsBridge, and a client that calls the bridge
// directly and receives its posted batches as JSON (the same encoding as
// over the VM service). This checks that the extension understands what the
// app actually sends.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
// The host's MaterialApp (devtools_extensions): with Flutter's own, a widget
// that does not work in DevTools would pass here.
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';
import 'package:orvo/src/devtools/bridge.dart';
import 'package:orvo_devtools_extension/src/client.dart';
import 'package:orvo_devtools_extension/src/inspector.dart';
import 'package:orvo_devtools_extension/src/model.dart';
import 'package:orvo_devtools_extension/src/state.dart';

Map<String, Object?> roundTrip(Map<String, Object?> json) =>
    (jsonDecode(jsonEncode(json)) as Map).cast<String, Object?>();

final class LoopbackClient implements InspectorClient {
  LoopbackClient() {
    bridge.post = (kind, data) {
      if (kind == devToolsEventKind) _batches.add(roundTrip(data));
    };
  }

  final DevToolsBridge bridge = DevToolsBridge.instance;
  final _batches = StreamController<Map<String, Object?>>.broadcast();
  final ValueNotifier<int> restartNotifier = ValueNotifier(0);
  int snapshots = 0;
  final List<bool> streamingCalls = [];

  @override
  Future<ContainerList> containers() async =>
      parseContainers(roundTrip(bridge.listContainers()));

  @override
  Future<GraphData> snapshot(int id) async {
    snapshots++;
    return GraphData.fromJson(roundTrip(bridge.snapshot(id)));
  }

  @override
  Future<void> setStreaming(bool enabled) async {
    streamingCalls.add(enabled);
    bridge.setStreaming(enabled);
  }

  @override
  Future<HistoryData> history(int id) async =>
      parseHistory(roundTrip(bridge.history(id)));

  @override
  Future<HistoryData> travel(int id, int? to) async =>
      parseHistory(roundTrip(bridge.travel(id, to)));

  @override
  Future<QueriesData> queries(int id) async =>
      parseQueries(roundTrip(bridge.queries(id)));

  @override
  Future<QueriesData> queryAction(int id, int node, String action) async {
    bridge.queryAction(id, node, action);
    return queries(id);
  }

  @override
  Future<QueriesData> toolAction(int id, String tool, String action) async {
    bridge.toolAction(id, tool, action);
    return queries(id);
  }

  @override
  Future<QueriesData> setOnline(int id, bool online) async {
    bridge.setOnline(id, online);
    return queries(id);
  }

  @override
  Stream<Map<String, Object?>> get batches => _batches.stream;

  @override
  Listenable get restarts => restartNotifier;
}

// The "app" under inspection.
final count = state((ref) => 0, name: 'count');
final doubled = derived((ref) => ref.watch(count) * 2, name: 'doubled');
final label = derived((ref) => 'x${ref.watch(doubled)}', name: 'label');
final pin = state((ref) => '1234', name: 'pin', sensitive: true);

void main() {
  late OrvoContainer app;
  late DevToolsObserver appObserver;
  late LoopbackClient loopback;
  late OrvoContainer extension;

  setUp(() {
    final bridge = DevToolsBridge.instance;
    // Other tests in this isolate may have left containers attached.
    for (final id in bridge.containerIds.toList()) {
      expect(id, isNot(0));
    }
    appObserver = bridge.observer();
    app = OrvoContainer(observer: appObserver, describeValue: (v) => '$v');
    bridge.attach(appObserver, app, name: 'app');
    app.listen(label, (_, _) {});
    app.read(pin);
    loopback = LoopbackClient();
    extension = OrvoContainer(overrides: [client.overrideWithValue(loopback)]);
  });

  tearDown(() {
    DevToolsBridge.instance
      ..setStreaming(false)
      ..detach(appObserver);
    extension.dispose();
    app.dispose();
  });

  Future<void> pumpInspector(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // withContainer: the extension's own container is not attached to the
    // bridge, so it does not inspect itself (in DevTools it is a separate,
    // release-built app anyway).
    await tester.pumpWidget(
      MaterialApp(
        home: OrvoScope.withContainer(
          container: extension,
          child: const InspectorPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder nodeChip(String text) =>
      find.descendant(of: find.byType(GraphView), matching: find.text(text));

  testWidgets('shows the app graph, and node details with links', (
    tester,
  ) async {
    await pumpInspector(tester);
    for (final name in ['count', 'doubled', 'label', 'pin', 'listen(label)']) {
      expect(nodeChip(name), findsOneWidget, reason: name);
    }
    // describeValue is on in this app, except for the sensitive node.
    expect(nodeChip('x0'), findsOneWidget);
    expect(nodeChip('<redacted>'), findsOneWidget);
    expect(find.text('5 nodes · 0 events'), findsOneWidget);

    await tester.tap(nodeChip('doubled'));
    await tester.pumpAndSettle();
    final details = find.byKey(const Key('details'));
    expect(
      find.descendant(
        of: details,
        matching: find.text('derived · clean · version 1 · computed 1×'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: details, matching: find.text('count')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: details, matching: find.text('label')),
      findsOneWidget,
    );

    // Following a link selects the other node.
    await tester.tap(
      find.descendant(of: details, matching: find.text('label')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: details, matching: find.text('Value: x0')),
      findsOneWidget,
    );
  });

  testWidgets('records events, refreshes the graph, and explains a change '
      'back to the write', (tester) async {
    await pumpInspector(tester);
    expect(
      find.text('Press "Record events" to see what changes and why.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('record')));
    await tester.pumpAndSettle();
    expect(loopback.streamingCalls, [true]);
    expect(find.text('Stop'), findsOneWidget);

    final snapshotsBefore = loopback.snapshots;
    app.set(count.to(21));
    await tester.pump(); // the bridge posts from a microtask
    await tester.pump(const Duration(milliseconds: 300)); // debounced refresh
    await tester.pumpAndSettle();

    expect(loopback.snapshots, snapshotsBefore + 1);
    expect(nodeChip('x42'), findsOneWidget, reason: 'graph refreshed');
    final timeline = find.byKey(const Key('timeline'));
    expect(timeline, findsOneWidget);
    expect(
      find.descendant(
        of: timeline,
        matching: find.textContaining('written: 21'),
      ),
      findsOneWidget,
    );

    // The label's change, traced back through doubled and count to the write.
    await tester.tap(
      find.descendant(
        of: timeline,
        matching: find.textContaining('changed to x42'),
      ),
    );
    await tester.pumpAndSettle();
    final cause = find.byKey(const Key('cause'));
    final steps = tester
        .widgetList<Text>(
          find.descendant(
            of: cause,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  (w.key as ValueKey?)?.value.toString().startsWith('cause-') ==
                      true,
            ),
          ),
        )
        .map((t) => t.data!)
        .toList();
    expect(steps, hasLength(4));
    expect(steps.first, startsWith('count written: 21'));
    expect(steps[1], startsWith('count changed to 21'));
    expect(steps[2], startsWith('doubled changed to 42'));
    expect(steps.last, startsWith('label changed to x42'));
    expect(find.textContaining('was not recorded'), findsNothing);

    // Selecting the event selected its node; filter the timeline to it.
    await tester.ensureVisible(find.byKey(const Key('onlySelected')));
    await tester.tap(find.byKey(const Key('onlySelected')));
    await tester.pumpAndSettle();
    final rows = tester
        .widgetList<Text>(
          find.descendant(of: timeline, matching: find.byType(Text)),
        )
        .map((t) => t.textSpan!.toPlainText())
        .toList();
    expect(rows, isNotEmpty);
    expect(rows.every((r) => r.contains('label')), isTrue, reason: '$rows');

    // Stop: nothing more arrives.
    await tester.tap(find.byKey(const Key('record')));
    await tester.pumpAndSettle();
    expect(loopback.streamingCalls, [true, false]);
    final before = extension.read(events).length;
    app.set(count.to(1));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(extension.read(events), hasLength(before));
  });

  testWidgets('a hot restart refetches and resumes recording', (tester) async {
    await pumpInspector(tester);
    await tester.tap(find.byKey(const Key('record')));
    await tester.pumpAndSettle();
    loopback.restartNotifier.value++;
    await tester.pumpAndSettle();
    expect(loopback.streamingCalls, [true, true]);
    expect(extension.read(recording), isTrue);
  });

  testWidgets('clear empties the timeline', (tester) async {
    await pumpInspector(tester);
    await tester.tap(find.byKey(const Key('record')));
    await tester.pumpAndSettle();
    app.set(count.to(3));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(extension.read(events), isNotEmpty);
    await tester.tap(find.byKey(const Key('clear')));
    await tester.pumpAndSettle();
    debugPrint(
      'AFTER CLEAR: ${extension.read(events).map((e) => '${e.type}:${e.nodeLabel}').toList()} sel=${extension.read(selectedEvent)}',
    );
    expect(extension.read(events), isEmpty);
    expect(find.byKey(const Key('timeline')), findsNothing);
  });

  testWidgets('History: travels back to a write and back to now', (
    tester,
  ) async {
    await pumpInspector(tester);
    await tester.tap(find.byKey(const Key('record')));
    await tester.pumpAndSettle();
    app
      ..set(count.to(1))
      ..set(count.to(2));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.tap(find.byKey(const Key('tabHistory')));
    extension.update(historyTick, (t) => t + 1);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-0')), findsOneWidget);
    expect(find.text('count: 0 → 1'), findsOneWidget);
    expect(find.text('count: 1 → 2'), findsOneWidget);

    await tester.tap(find.byKey(const Key('history-0')));
    await tester.pumpAndSettle();
    expect(app.read(count), 1);
    expect(app.read(label), 'x2');

    await tester.tap(find.byKey(const Key('travelNow')));
    await tester.pumpAndSettle();
    expect(app.read(count), 2);
  });

  testWidgets('Queries: shows a query, injects a failure, goes offline', (
    tester,
  ) async {
    final user = query(
      (ref) async => 'ada',
      name: 'user',
      retry: RetryPolicy.none,
    );
    app.listen(user, (_, _) {});
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await pumpInspector(tester);
    await tester.tap(find.byKey(const Key('tabQueries')));
    extension.update(queriesTick, (t) => t + 1);
    await tester.pumpAndSettle();
    final node = DevToolsBridge.instance
        .queries(appObserver.containerId)['queries']
        .let((list) => (list! as List).cast<Map<String, Object?>>())
        .singleWhere((q) => q['label'] == 'user')['id']!;
    expect(find.byKey(Key('query-$node')), findsOneWidget);
    expect(find.text('ada'), findsOneWidget);

    await tester.tap(find.byKey(Key('failNext-$node')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('refetch-$node')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    extension.update(queriesTick, (t) => t + 1);
    await tester.pumpAndSettle();
    expect(app.read(user), isA<AsyncError<String>>());
    expect(tester.widget<Text>(find.byKey(Key('status-$node'))).data, 'error');

    await tester.tap(find.byKey(const Key('offline')));
    await tester.pumpAndSettle();
    expect(app.read(online), isFalse);
  });

  testWidgets('Performance and why it ran: back to the write', (tester) async {
    await pumpInspector(tester);
    await tester.tap(find.byKey(const Key('record')));
    await tester.pumpAndSettle();
    app.set(count.to(21));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();

    // The listener effect of label: why did it run?
    final effect = extension
        .read(layout)
        .graph
        .nodes
        .singleWhere((n) => n.label == 'listen(label)');
    extension.set(selectedNode.to(effect.id));
    await tester.pumpAndSettle();
    final why = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const Key('whyRan')),
            matching: find.byWidgetPredicate(
              (w) => w is Text && '${w.key}'.contains('why-'),
            ),
          ),
        )
        .map((t) => t.data!)
        .toList();
    expect(why.first, startsWith('count written: 21'));
    expect(why.last, startsWith('→ label changed to x42'));

    await tester.tap(find.byKey(const Key('tabPerformance')));
    await tester.pumpAndSettle();
    final doubledId = extension
        .read(layout)
        .graph
        .nodes
        .singleWhere((n) => n.label == 'doubled')
        .id;
    expect(find.byKey(Key('cost-$doubledId')), findsOneWidget);
  });
}

extension<T> on T {
  R let<R>(R Function(T it) f) => f(this);
}
