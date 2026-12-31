// Data the extension receives from the app (see package:orvo
// lib/src/devtools/bridge.dart for the protocol), and what it derives from
// it: graph layout and cause chains.

/// The protocol version this extension understands.
const int supportedProtocol = 1;

/// A container attached in the app.
final class ContainerInfo {
  const ContainerInfo(this.id, this.name);

  factory ContainerInfo.fromJson(Map<String, Object?> json) =>
      ContainerInfo(json['id']! as int, json['name']! as String);

  final int id;
  final String name;

  @override
  bool operator ==(Object other) => other is ContainerInfo && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The `ext.orvo.containers` response.
typedef ContainerList = ({int protocol, List<ContainerInfo> containers});

/// Parses the `ext.orvo.containers` response.
ContainerList parseContainers(Map<String, Object?> json) => (
  protocol: json['protocol'] as int? ?? 0,
  containers: [
    for (final c
        in (json['containers'] as List? ?? const [])
            .cast<Map<dynamic, dynamic>>())
      ContainerInfo.fromJson(c.cast<String, Object?>()),
  ],
);

/// A node, effect or widget watcher in a snapshot.
final class NodeData {
  const NodeData({
    required this.id,
    required this.label,
    required this.kind,
    required this.state,
    this.version = 0,
    this.value,
    this.error,
    this.sensitive = false,
    this.deps = const [],
    this.dependents = const [],
    this.runs = 0,
  });

  factory NodeData.fromJson(Map<String, Object?> json) => NodeData(
    id: json['id']! as int,
    label: json['label']! as String,
    kind: json['kind']! as String,
    state: json['state']! as String,
    version: json['version'] as int? ?? 0,
    value: json['value'] as String?,
    error: json['error'] as String?,
    sensitive: json['sensitive'] as bool? ?? false,
    deps: (json['deps'] as List? ?? const []).cast<int>(),
    dependents: (json['dependents'] as List? ?? const []).cast<int>(),
    runs: json['runs'] as int? ?? 0,
  );

  final int id;
  final String label;

  /// `source`, `derived`, `effect` or `watcher`.
  final String kind;

  /// `clean`, `check`, `dirty`, `pending` or `disposed`.
  final String state;
  final int version;
  final String? value;
  final String? error;
  final bool sensitive;
  final List<int> deps;
  final List<int> dependents;

  /// Computations of a derived node, runs of an effect, builds of a widget.
  final int runs;
}

/// A container's graph at one moment.
final class GraphData {
  GraphData(List<NodeData> nodes)
    : nodes = List.unmodifiable(nodes),
      byId = {for (final n in nodes) n.id: n};

  factory GraphData.fromJson(Map<String, Object?> json) => GraphData([
    for (final n in (json['nodes']! as List).cast<Map<String, Object?>>())
      NodeData.fromJson(n),
  ]);

  static final GraphData empty = GraphData(const []);

  final List<NodeData> nodes;
  final Map<int, NodeData> byId;
}

/// One graph event from the app.
final class EventData {
  const EventData({
    required this.container,
    required this.type,
    required this.timestamp,
    this.nodeId,
    this.nodeLabel,
    this.nodeKind,
    this.writeId,
    this.value,
    this.version,
    this.causeWriteId,
    this.causeNodeId,
    this.causedBy,
    this.writerId,
    this.writerLabel,
    this.changed,
    this.micros,
    this.error,
    this.count,
  });

  factory EventData.fromJson(Map<String, Object?> json) {
    final node = json['node'] as Map<String, Object?>?;
    final cause = json['cause'] as Map<String, Object?>?;
    final writer = json['writer'] as Map<String, Object?>?;
    return EventData(
      container: json['c']! as int,
      type: json['t']! as String,
      timestamp: json['ts'] as int? ?? 0,
      nodeId: node?['id'] as int?,
      nodeLabel: node?['label'] as String?,
      nodeKind: node?['kind'] as String?,
      writeId: json['writeId'] as int?,
      value: json['value'] as String?,
      version: json['version'] as int?,
      causeWriteId: cause?['writeId'] as int?,
      causeNodeId: cause?['changed'] as int?,
      causedBy: json['causedBy'] as int?,
      writerId: writer?['id'] as int?,
      writerLabel: writer?['label'] as String?,
      changed: json['changed'] as bool?,
      micros: json['us'] as int?,
      error: json['error'] as String?,
      count: (json['pending'] ?? json['effects']) as int?,
    );
  }

  final int container;

  /// `created`, `written`, `changed`, `computed`, `effect`, `failed`,
  /// `disposed`, `flushStarted` or `flushFinished`.
  final String type;

  /// Microseconds on the app's timeline clock.
  final int timestamp;
  final int? nodeId;
  final String? nodeLabel;
  final String? nodeKind;

  /// For `written`: the id of this write.
  final int? writeId;
  final String? value;
  final int? version;

  /// For `changed`, `computed` and `effect`: the write that caused it, and
  /// the dependency whose change made it run. Both null for a first run.
  final int? causeWriteId;
  final int? causeNodeId;

  /// For `written` by an effect: the write that scheduled the effect's run
  /// (null for its first run), and the effect. The write may come after an
  /// `await` in work the run started.
  final int? causedBy;
  final int? writerId;
  final String? writerLabel;

  /// For `computed`: whether the result differed.
  final bool? changed;

  /// For `computed` and `effect`: how long it took.
  final int? micros;
  final String? error;

  /// For flush events: effects pending at the start, or run in total.
  final int? count;

  /// One line describing the event, for the timeline.
  String get summary => switch (type) {
    'created' => 'created',
    'written' =>
      'written: ${value ?? ''} (write #$writeId'
          '${writerLabel == null ? '' : ', by $writerLabel'})',
    'changed' => 'changed to ${value ?? ''} (v$version)',
    'computed' =>
      'computed${changed == true ? '' : ', unchanged'} in $micros µs',
    'effect' => 'ran in $micros µs',
    'failed' => 'failed: ${error ?? ''}',
    'disposed' => 'disposed',
    'flushStarted' => 'flush started, $count pending',
    'flushFinished' => 'flush finished, $count runs',
    _ => type,
  };
}

/// Parses an `orvo:events` batch. Returns the events and how many the app
/// dropped because the batch was full.
(List<EventData>, int) parseBatch(Map<String, Object?> data) => (
  [
    for (final e
        in (data['events'] as List? ?? const []).cast<Map<dynamic, dynamic>>())
      EventData.fromJson(e.cast<String, Object?>()),
  ],
  data['dropped'] as int? ?? 0,
);

/// A node's place in the layered layout: column by depth, row within it.
typedef Slot = ({int column, int row});

/// Lays the graph out left to right: sources in column 0, each other node
/// one column right of its deepest dependency. Rows keep id order. Edges
/// to nodes outside the snapshot are ignored; a cycle (impossible in a
/// healthy graph) cannot loop forever.
Map<int, Slot> layoutGraph(GraphData graph) {
  final depth = <int, int>{};
  final visiting = <int>{};

  int depthOf(int id) {
    final known = depth[id];
    if (known != null) return known;
    if (!visiting.add(id)) return 0;
    var d = 0;
    for (final dep in graph.byId[id]?.deps ?? const <int>[]) {
      if (graph.byId.containsKey(dep)) {
        final candidate = depthOf(dep) + 1;
        if (candidate > d) d = candidate;
      }
    }
    visiting.remove(id);
    return depth[id] = d;
  }

  final rows = <int, int>{};
  final slots = <int, Slot>{};
  final ids = graph.nodes.map((n) => n.id).toList()..sort();
  for (final id in ids) {
    final column = depthOf(id);
    final row = rows[column] ?? 0;
    rows[column] = row + 1;
    slots[id] = (column: column, row: row);
  }
  return slots;
}

/// Why [event] happened: the chain of events from the write that started it
/// to [event] itself, oldest first. For a write, the chain is the write
/// alone; for a first computation, the event alone.
///
/// Each step follows the event's changed dependency to that node's `changed`
/// event for the same write, until it reaches the `written` event. Events
/// missing from [events] (dropped, or before recording started) end the
/// chain early.
List<EventData> causeChain(EventData event, List<EventData> events) {
  final chain = <EventData>[event];
  var current = event;
  final seen = <EventData>{event};
  while (true) {
    final previous = _causeOf(current, event.container, events);
    if (previous == null || !seen.add(previous)) break;
    chain.add(previous);
    current = previous;
  }
  return chain.reversed.toList();
}

/// The event that directly caused [event], or null.
EventData? _causeOf(EventData event, int container, List<EventData> events) {
  final bool Function(EventData) matches;
  if (event.type == 'written') {
    // A write made directly has no cause. One made by an effect points at
    // the effect's run that was scheduled by the same write.
    final writer = event.writerId;
    if (writer == null) return null;
    matches = (e) =>
        e.type == 'effect' &&
        e.nodeId == writer &&
        e.causeWriteId == event.causedBy;
  } else {
    final writeId = event.causeWriteId;
    if (writeId == null) return null;
    // A derived node or effect points at the dependency that changed; a
    // source's own change (committed when first read) points at its write.
    final nodeId = event.causeNodeId ?? event.nodeId;
    matches = (e) =>
        e.nodeId == nodeId &&
        ((e.type == 'changed' && e.causeWriteId == writeId) ||
            (e.type == 'written' && e.writeId == writeId));
  }
  final index = events.indexOf(event);
  for (var i = (index < 0 ? events.length : index) - 1; i >= 0; i--) {
    final e = events[i];
    if (e.container == container && matches(e)) return e;
  }
  return null;
}

/// One recorded state write (`ext.orvo.history`, ADR-0032).
final class HistoryEntry {
  const HistoryEntry({
    required this.index,
    required this.label,
    required this.at,
    this.previous,
    this.next,
    this.scoped = false,
  });

  factory HistoryEntry.fromJson(Map<String, Object?> json) => HistoryEntry(
    index: json['index']! as int,
    label: json['label']! as String,
    at: DateTime.parse(json['at']! as String),
    previous: json['previous'] as String?,
    next: json['next'] as String?,
    scoped: json['scoped'] as bool? ?? false,
  );

  final int index;
  final String label;
  final DateTime at;
  final String? previous;
  final String? next;

  /// Written in a subtree scope, not in the container itself.
  final bool scoped;
}

/// The `ext.orvo.history` response: the entries, oldest first, and the
/// entry the app was taken back to (null: the latest state).
typedef HistoryData = ({int? cursor, List<HistoryEntry> entries});

/// No history yet.
const HistoryData emptyHistory = (cursor: null, entries: <HistoryEntry>[]);

/// Parses the `ext.orvo.history` and `ext.orvo.travel` responses.
HistoryData parseHistory(Map<String, Object?> json) => (
  cursor: json['cursor'] as int?,
  entries: [
    for (final e
        in (json['entries'] as List? ?? const []).cast<Map<dynamic, dynamic>>())
      HistoryEntry.fromJson(e.cast<String, Object?>()),
  ],
);

/// An async node in the query inspector (`ext.orvo.queries`, ADR-0033).
final class QueryInfo {
  const QueryInfo(this.json);

  final Map<String, Object?> json;

  int get id => json['id']! as int;
  String get label => json['label']! as String;

  /// `query`, `paged` or `async`.
  String get kind => json['kind']! as String;
  String? get key => json['key'] as String?;
  bool get scoped => json['scoped'] as bool? ?? false;

  /// `loading`, `refreshing`, `data`, `error` or `idle`.
  String get status => json['status']! as String;
  bool get watched => json['watched'] as bool? ?? false;
  int? get staleInMs => json['staleInMs'] as int?;
  int? get cacheEndsInMs => json['cacheEndsInMs'] as int?;
  bool get invalidated => json['invalidated'] as bool? ?? false;
  int get retryCount => json['retryCount'] as int? ?? 0;
  String? get error => json['error'] as String?;
  String? get value => json['value'] as String?;
  int get optimisticLayers => json['optimisticLayers'] as int? ?? 0;
  String? get fault => json['fault'] as String?;

  /// Fresh, stale or neither (not a query, or no data yet).
  String? get freshness {
    final ms = staleInMs;
    if (ms == null) return null;
    if (invalidated || ms <= 0) return 'stale';
    return 'fresh for ${formatDuration(ms)}';
  }
}

/// A helper in the query inspector: an offline queue.
final class ToolInfo {
  const ToolInfo(this.json);

  final Map<String, Object?> json;

  String get id => json['id']! as String;
  String get kind => json['kind']! as String;
  String get label => json['label']! as String;
  List<String> get calls => (json['calls'] as List? ?? const []).cast();
  bool get replaying => json['replaying'] as bool? ?? false;
  bool get blocked => json['blocked'] as bool? ?? false;
  String? get error => json['error'] as String?;
}

/// The `ext.orvo.queries` response.
typedef QueriesData = ({
  bool online,
  List<QueryInfo> queries,
  List<ToolInfo> tools,
});

const QueriesData emptyQueries = (
  online: true,
  queries: <QueryInfo>[],
  tools: <ToolInfo>[],
);

/// Parses the `ext.orvo.queries` response (and the action responses).
QueriesData parseQueries(Map<String, Object?> json) => (
  online: json['online'] as bool? ?? true,
  queries: [
    for (final q
        in (json['queries'] as List? ?? const []).cast<Map<dynamic, dynamic>>())
      QueryInfo(q.cast<String, Object?>()),
  ],
  tools: [
    for (final t
        in (json['tools'] as List? ?? const []).cast<Map<dynamic, dynamic>>())
      ToolInfo(t.cast<String, Object?>()),
  ],
);

/// `4 s`, `2 min 5 s`.
String formatDuration(int ms) {
  final s = (ms / 1000).ceil();
  if (s < 60) return '$s s';
  final m = s ~/ 60;
  return s % 60 == 0 ? '$m min' : '$m min ${s % 60} s';
}

/// Why [node] (a widget watcher, an effect or a derived node) last ran: the
/// most recent change, among the recorded [events], of a node it depends
/// on, with that change's cause chain, oldest first. Empty if no such
/// change was recorded.
List<EventData> lastRunCause(NodeData node, List<EventData> events) {
  final deps = node.deps.toSet();
  for (final e in events.reversed) {
    if (e.type == 'changed' && deps.contains(e.nodeId)) {
      return causeChain(e, events);
    }
  }
  return const [];
}

/// Recorded work of one node, for the performance view.
final class NodeCost {
  NodeCost(this.id, this.label, this.kind);

  final int id;
  final String label;
  final String kind;
  int runs = 0;
  int micros = 0;
  int maxMicros = 0;

  /// Average time per run, in microseconds.
  double get average => runs == 0 ? 0 : micros / runs;
}

/// Computations and effect runs per node in [events], most total time
/// first.
List<NodeCost> costs(List<EventData> events) {
  final byNode = <int, NodeCost>{};
  for (final e in events) {
    if (e.type != 'computed' && e.type != 'effect') continue;
    final id = e.nodeId;
    if (id == null) continue;
    final cost = byNode[id] ??= NodeCost(
      id,
      e.nodeLabel ?? '#$id',
      e.nodeKind ?? e.type,
    );
    final us = e.micros ?? 0;
    cost
      ..runs += 1
      ..micros += us
      ..maxMicros = us > cost.maxMicros ? us : cost.maxMicros;
  }
  return byNode.values.toList()..sort((a, b) => b.micros.compareTo(a.micros));
}
