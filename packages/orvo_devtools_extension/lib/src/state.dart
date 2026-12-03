// The extension's own state, built with orvo.
import 'package:orvo/orvo.dart';

import 'client.dart';
import 'model.dart';

/// Most events kept; older ones are discarded.
const int maxEvents = 5000;

/// Replaced with an override: the real client in DevTools, a fake in tests.
final client = state<InspectorClient>(
  (ref) => throw StateError('client must be overridden'),
  name: 'client',
);

/// Bumped when the app restarts, so everything is fetched again.
final restartTick = state((ref) => 0, name: 'restartTick');

final containers = asyncDerived((ref) {
  ref.watch(restartTick);
  return ref.watch(client).containers();
}, name: 'containers');

/// The container picked in the toolbar, if any.
final pickedContainer = state<int?>((ref) => null, name: 'pickedContainer');

/// The container shown: the picked one while it exists, else the first.
final shownContainer = derived<int?>((ref) {
  final list = ref.watch(containers).valueOrNull?.containers ?? const [];
  final picked = ref.watch(pickedContainer);
  if (picked != null && list.any((c) => c.id == picked)) return picked;
  return list.isEmpty ? null : list.first.id;
}, name: 'shownContainer');

/// Bumped to fetch a new snapshot.
final snapshotTick = state((ref) => 0, name: 'snapshotTick');

final graph = asyncDerived((ref) {
  final id = ref.watch(shownContainer);
  ref.watch(snapshotTick);
  ref.watch(restartTick);
  return id == null
      ? Future.value(GraphData.empty)
      : ref.watch(client).snapshot(id);
}, name: 'graph');

/// Lays out the last loaded graph; keeps the old one while refreshing.
final layout = derived((ref) {
  final data = ref.watch(graph).valueOrNull ?? GraphData.empty;
  return (graph: data, slots: layoutGraph(data));
}, name: 'layout');

/// Bumped to fetch the state history again.
final historyTick = state((ref) => 0, name: 'historyTick');

/// The recorded state writes of the shown container (ADR-0032).
final history = asyncDerived((ref) {
  final id = ref.watch(shownContainer);
  ref.watch(historyTick);
  ref.watch(restartTick);
  return id == null
      ? Future.value(emptyHistory)
      : ref.watch(client).history(id);
}, name: 'history');

/// Takes the app back to a recorded state write, or to now (null).
final travelTo = action(
  (ref, int? to) async {
    final id = ref.read(shownContainer);
    if (id == null) return;
    await ref.read(client).travel(id, to);
    ref
      ..update(historyTick, (t) => t + 1)
      ..update(snapshotTick, (t) => t + 1);
  },
  concurrency: Concurrency.queue,
  name: 'travelTo',
);

/// Bumped to fetch the query inspector again.
final queriesTick = state((ref) => 0, name: 'queriesTick');

/// The async nodes and offline queues of the shown container (ADR-0033).
final queryList = asyncDerived((ref) {
  final id = ref.watch(shownContainer);
  ref.watch(queriesTick);
  ref.watch(restartTick);
  return id == null
      ? Future.value(emptyQueries)
      : ref.watch(client).queries(id);
}, name: 'queryList');

/// Runs a query inspector action, then refreshes the list.
final inspectorAction = action(
  (ref, Future<Object?> Function(InspectorClient app, int id) run) async {
    final id = ref.read(shownContainer);
    if (id == null) return;
    await run(ref.read(client), id);
    ref.update(queriesTick, (t) => t + 1);
  },
  concurrency: Concurrency.queue,
  name: 'inspectorAction',
);

/// Computations and effect runs of the shown container, from the recorded
/// events, most total time first.
final costList = derived((ref) {
  final container = ref.watch(shownContainer);
  return costs([
    for (final e in ref.watch(events))
      if (e.container == container) e,
  ]);
}, name: 'costList');

/// Widgets of the shown container, most builds first (from the graph).
final rebuildList = derived((ref) {
  final watchers = [
    for (final n in ref.watch(layout).graph.nodes)
      if (n.kind == 'watcher') n,
  ]..sort((a, b) => b.runs.compareTo(a.runs));
  return watchers;
}, name: 'rebuildList');

/// Whether the app is streaming events to us.
final recording = state((ref) => false, name: 'recording');

/// Recorded events, oldest first, at most [maxEvents].
final events = state<List<EventData>>((ref) => const [], name: 'events');

/// Events the app dropped because a batch was full.
final droppedEvents = state((ref) => 0, name: 'droppedEvents');

final selectedNode = state<int?>((ref) => null, name: 'selectedNode');
final selectedEvent = state<EventData?>((ref) => null, name: 'selectedEvent');

/// Show only events of the selected node.
final onlySelected = state((ref) => false, name: 'onlySelected');

/// Events of the shown container, filtered by the selection if asked.
final visibleEvents = derived((ref) {
  final container = ref.watch(shownContainer);
  final node = ref.watch(onlySelected) ? ref.watch(selectedNode) : null;
  return [
    for (final e in ref.watch(events))
      if (e.container == container && (node == null || e.nodeId == node)) e,
  ];
}, name: 'visibleEvents');

/// Why the selected event happened, oldest first.
final selectedCause = derived<List<EventData>>((ref) {
  final event = ref.watch(selectedEvent);
  return event == null ? const [] : causeChain(event, ref.watch(events));
}, name: 'selectedCause');

final setRecording = action(
  (ref, bool on) async {
    await ref.read(client).setStreaming(on);
    ref.set(recording.to(on));
  },
  concurrency: Concurrency.queue,
  name: 'setRecording',
);

/// Fetches a new snapshot once events stop arriving for a moment.
final refreshSnapshot = action(
  (ref, Object? _) => ref
    ..update(snapshotTick, (t) => t + 1)
    ..update(historyTick, (t) => t + 1)
    ..update(queriesTick, (t) => t + 1),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 250)),
  name: 'refreshSnapshot',
);

/// Adds a batch from the app and schedules a snapshot refresh.
final receiveBatch = action((ref, Map<String, Object?> data) {
  final (batch, dropped) = parseBatch(data);
  if (batch.isEmpty && dropped == 0) return;
  ref.update(events, (old) {
    final all = [...old, ...batch];
    return all.length > maxEvents ? all.sublist(all.length - maxEvents) : all;
  });
  if (dropped > 0) ref.update(droppedEvents, (d) => d + dropped);
  ref.run(refreshSnapshot, null);
}, name: 'receiveBatch');

final clearEvents = action((ref, Object? _) {
  ref.set(events.to(const []));
  ref.set(droppedEvents.to(0));
  ref.set(selectedEvent.to(null));
}, name: 'clearEvents');

/// After a hot restart the app has new containers and streaming is off.
final restarted = action(
  (ref, Object? _) async {
    final wasRecording = ref.read(recording);
    ref.set(recording.to(false));
    ref.set(selectedNode.to(null));
    ref.set(selectedEvent.to(null));
    ref.update(restartTick, (t) => t + 1);
    if (wasRecording) await ref.run(setRecording, true);
  },
  concurrency: Concurrency.queue,
  name: 'restarted',
);
