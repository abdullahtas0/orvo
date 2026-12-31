// The inspector screen: toolbar, dependency graph, node details, event
// timeline and the cause of the selected event.
//
// This uses material_ui, like the DevTools host (devtools_extensions 0.6):
// package:flutter/material.dart has separate Theme and MaterialLocalizations
// types, so its widgets would not find the host's.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

import 'client.dart';
import 'model.dart';
import 'state.dart';

/// The whole extension screen. Connects to the app on start.
class InspectorPage extends StatefulWidget {
  const InspectorPage({super.key});

  @override
  State<InspectorPage> createState() => _InspectorPageState();
}

class _InspectorPageState extends State<InspectorPage> {
  StreamSubscription<Map<String, Object?>>? _batches;
  Listenable? _restarts;
  OrvoContainer? _container;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final container = OrvoScope.containerOf(context);
    if (identical(container, _container)) return;
    _container = container;
    unawaited(_batches?.cancel());
    _restarts?.removeListener(_onRestart);
    final app = container.read(client);
    _batches = app.batches.listen((data) => container.run(receiveBatch, data));
    _restarts = app.restarts..addListener(_onRestart);
  }

  void _onRestart() => _container?.run(restarted, null);

  @override
  void dispose() {
    unawaited(_batches?.cancel());
    _restarts?.removeListener(_onRestart);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const Material(
      child: DefaultTabController(
        length: 4,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Toolbar(),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(key: Key('tabGraph'), text: 'Graph'),
                Tab(key: Key('tabHistory'), text: 'History'),
                Tab(key: Key('tabQueries'), text: 'Queries'),
                Tab(key: Key('tabPerformance'), text: 'Performance'),
              ],
            ),
            Divider(height: 1),
            Expanded(
              child: _TabBody(
                children: [
                  GraphTab(),
                  HistoryPanel(),
                  QueriesPanel(),
                  PerformancePanel(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The selected tab's page. Not a TabBarView: that is a page view, which
/// scrolling into view inside a page would move sideways.
class _TabBody extends StatelessWidget {
  const _TabBody({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final controller = DefaultTabController.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) =>
          IndexedStack(index: controller.index, children: children),
    );
  }
}

/// Queries, paged lists and other async nodes with their freshness and
/// cache time, offline queues, and tools to invalidate, refetch and inject
/// failures, delays or a lost connection (ADR-0033).
class QueriesPanel extends StatefulWidget {
  const QueriesPanel({super.key});

  /// Its tab, for refreshing only while it is shown.
  static const int tabIndex = 2;

  @override
  State<QueriesPanel> createState() => _QueriesPanelState();
}

class _QueriesPanelState extends State<QueriesPanel> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Countdowns move: refresh every second while the tab is shown.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final tabs = DefaultTabController.maybeOf(context);
      if (tabs != null && tabs.index != QueriesPanel.tabIndex) return;
      OrvoScope.containerOf(context).update(queriesTick, (t) => t + 1);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const _QueriesView();
}

class _QueriesView extends OrvoWidget {
  const _QueriesView();

  @override
  Widget build(BuildContext context, Ref ref) {
    final data = ref.watch(queryList).valueOrNull ?? emptyQueries;
    void act(Future<Object?> Function(InspectorClient app, int id) run) =>
        ref.run(inspectorAction, run);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Text('${data.queries.length} async nodes'),
              const Spacer(),
              const Text('Simulate offline'),
              Switch(
                key: const Key('offline'),
                value: !data.online,
                onChanged: (offline) =>
                    act((app, id) => app.setOnline(id, !offline)),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: data.queries.isEmpty && data.tools.isEmpty
              ? const Center(child: Text('No queries or async values yet.'))
              : ListView(
                  children: [
                    for (final q in data.queries)
                      _QueryTile(query: q, act: act),
                    for (final t in data.tools) _ToolTile(tool: t, act: act),
                  ],
                ),
        ),
      ],
    );
  }
}

typedef _Act = void Function(
  Future<Object?> Function(InspectorClient app, int id) run,
);

class _QueryTile extends StatelessWidget {
  const _QueryTile({required this.query, required this.act});

  final QueryInfo query;
  final _Act act;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final q = query;
    final color = switch (q.status) {
      'error' => scheme.error,
      'loading' || 'refreshing' => Colors.orange,
      _ when q.freshness == 'stale' => scheme.outline,
      _ => Colors.green,
    };
    final facts = [
      q.kind,
      if (q.freshness != null) q.freshness!,
      if (q.cacheEndsInMs != null)
        'released in ${formatDuration(q.cacheEndsInMs!)}',
      q.watched ? 'watched' : 'not watched',
      if (q.retryCount > 0) 'retry ${q.retryCount}',
      if (q.optimisticLayers > 0) '${q.optimisticLayers} optimistic',
      if (q.scoped) 'in a scope',
      if (q.fault != null) q.fault!,
    ];
    void run(String action) =>
        act((app, id) => app.queryAction(id, q.id, action));
    return Card(
      key: Key('query-${q.id}'),
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.circle, size: 10, color: color),
                const SizedBox(width: 6),
                Text(
                  '${q.label}${q.key == null ? '' : '(${q.key})'}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 8),
                Text(q.status, key: Key('status-${q.id}')),
              ],
            ),
            Text(facts.join(' · '), style: TextStyle(color: scheme.outline)),
            if (q.error != null)
              Text(q.error!, style: TextStyle(color: scheme.error)),
            if (q.value != null)
              Text(q.value!, maxLines: 2, overflow: TextOverflow.ellipsis),
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  key: Key('invalidate-${q.id}'),
                  onPressed: () => run('invalidate'),
                  child: const Text('Invalidate'),
                ),
                TextButton(
                  key: Key('refetch-${q.id}'),
                  onPressed: () => run('refetch'),
                  child: const Text('Refetch'),
                ),
                TextButton(
                  key: Key('failNext-${q.id}'),
                  onPressed: () => run('failNext'),
                  child: const Text('Fail next'),
                ),
                TextButton(
                  key: Key('delayNext-${q.id}'),
                  onPressed: () => run('delayNext:3000'),
                  child: const Text('Delay next 3 s'),
                ),
                if (q.fault != null)
                  TextButton(
                    onPressed: () => run('clearFault'),
                    child: const Text('Clear fault'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.tool, required this.act});

  final ToolInfo tool;
  final _Act act;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = tool;
    void run(String action) =>
        act((app, id) => app.toolAction(id, t.id, action));
    return Card(
      key: Key('tool-${t.id}'),
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Offline queue ${t.label}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              [
                '${t.calls.length} pending',
                if (t.replaying) 'replaying',
                if (t.blocked) 'blocked',
              ].join(' · '),
              style: TextStyle(color: scheme.outline),
            ),
            if (t.calls.isNotEmpty) Text(t.calls.join(' → ')),
            if (t.error != null)
              Text(t.error!, style: TextStyle(color: scheme.error)),
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: () => run('retry'),
                  child: const Text('Retry'),
                ),
                TextButton(
                  key: Key('discardHead-${t.id}'),
                  onPressed: t.calls.isEmpty ? null : () => run('discardHead'),
                  child: const Text('Discard head'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Where the time goes: the most expensive computations and effects in the
/// recorded events, and the most rebuilt widgets.
class PerformancePanel extends OrvoWidget {
  const PerformancePanel({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final theme = Theme.of(context);
    final work = ref.watch(costList);
    final widgets = ref.watch(rebuildList);
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    return ListView(
      key: const Key('performance'),
      children: [
        header('Computations and effects (recorded events)'),
        if (work.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Record events, then use the app.'),
          ),
        for (final c in work.take(50))
          ListTile(
            key: Key('cost-${c.id}'),
            dense: true,
            title: Text('${c.label} (${c.kind})'),
            subtitle: Text(
              '${c.runs} runs · ${c.micros} µs total · '
              '${c.average.toStringAsFixed(0)} µs average · '
              '${c.maxMicros} µs slowest',
            ),
            onTap: () => ref.set(selectedNode.to(c.id)),
          ),
        header('Widgets, most builds first'),
        for (final w in widgets.take(50))
          ListTile(
            key: Key('rebuilds-${w.id}'),
            dense: true,
            title: Text(w.label),
            subtitle: Text('built ${w.runs}×'),
            onTap: () => ref.set(selectedNode.to(w.id)),
          ),
      ],
    );
  }
}

/// The dependency graph with node details, the event timeline and the
/// cause of the selected event.
class GraphTab extends StatelessWidget {
  const GraphTab({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        flex: 3,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: GraphView()),
            VerticalDivider(width: 1),
            SizedBox(width: 320, child: NodeDetails()),
          ],
        ),
      ),
      Divider(height: 1),
      Expanded(
        flex: 2,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: Timeline()),
            VerticalDivider(width: 1),
            SizedBox(width: 320, child: CausePanel()),
          ],
        ),
      ),
    ],
  );
}

/// Every recorded state write; click one to take the app back to it
/// (ADR-0032).
class HistoryPanel extends OrvoWidget {
  const HistoryPanel({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final data = ref.watch(history).valueOrNull ?? emptyHistory;
    final cursor = data.cursor;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  cursor == null
                      ? 'Showing the latest state. Click a write to go back '
                            'to the moment right after it.'
                      : 'Showing the app right after write #$cursor. A new '
                            'change in the app drops the writes after it.',
                ),
              ),
              FilledButton.tonalIcon(
                key: const Key('travelNow'),
                onPressed: cursor == null
                    ? null
                    : () => ref.run(travelTo, null),
                icon: const Icon(Icons.fast_forward),
                label: const Text('Back to now'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: data.entries.isEmpty
              ? const Center(
                  child: Text(
                    'No state writes yet. Press Record events, then use the '
                    'app.',
                  ),
                )
              : ListView.builder(
                  itemCount: data.entries.length,
                  itemBuilder: (context, i) {
                    final e = data.entries[i];
                    final isCursor = e.index == cursor;
                    final isFuture = cursor != null && e.index > cursor;
                    return ListTile(
                      key: Key('history-${e.index}'),
                      dense: true,
                      selected: isCursor,
                      selectedTileColor: scheme.primaryContainer,
                      leading: Text('#${e.index}'),
                      title: Text(
                        '${e.label}${e.scoped ? ' (scope)' : ''}: '
                        '${e.previous} → ${e.next}',
                        style: isFuture
                            ? TextStyle(color: scheme.outline)
                            : null,
                      ),
                      subtitle: Text(_time(e.at)),
                      onTap: () => ref.run(travelTo, e.index),
                    );
                  },
                ),
        ),
      ],
    );
  }

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}.'
      '${t.millisecond.toString().padLeft(3, '0')}';
}

/// Container picker, record and refresh buttons, and counts.
class Toolbar extends OrvoWidget {
  const Toolbar({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final info = ref.watch(containers);
    final shown = ref.watch(shownContainer);
    final isRecording = ref.watch(recording);
    final nodeCount = ref.watch(layout).graph.nodes.length;
    final eventCount = ref.watch(visibleEvents).length;
    final dropped = ref.watch(droppedEvents);
    final list = info.valueOrNull?.containers ?? const <ContainerInfo>[];
    final protocol = info.valueOrNull?.protocol;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (list.isEmpty)
            // Loading again means that the app restarted: what is known about
            // the old one does not hold any more.
            // ignore: orvo_lint/orvo_async_data_only_switch
            Text(switch (info) {
              AsyncError(:final error) => 'Not connected: $error',
              AsyncData() =>
                'No OrvoScope in this app yet (DevTools shows scopes '
                    'created in debug builds).',
              _ => 'Connecting…',
            }, key: const Key('status'))
          else
            DropdownButton<int>(
              key: const Key('containerPicker'),
              value: shown,
              items: [
                for (final c in list)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (id) => ref.set(pickedContainer.to(id)),
            ),
          FilledButton.tonalIcon(
            key: const Key('record'),
            onPressed: list.isEmpty
                ? null
                : () => ref.run(setRecording, !isRecording),
            icon: Icon(
              isRecording ? Icons.stop : Icons.fiber_manual_record,
              color: isRecording ? null : Colors.red,
            ),
            label: Text(isRecording ? 'Stop' : 'Record events'),
          ),
          IconButton(
            key: const Key('refresh'),
            tooltip: 'Refresh graph',
            onPressed: () => ref.update(snapshotTick, (t) => t + 1),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            key: const Key('clear'),
            tooltip: 'Clear events',
            onPressed: () => ref.run(clearEvents, null),
            icon: const Icon(Icons.block),
          ),
          Text('$nodeCount nodes · $eventCount events'),
          if (dropped > 0)
            Text(
              '$dropped events dropped by the app (batch full)',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (protocol != null && protocol != supportedProtocol)
            Text(
              'The app uses protocol $protocol; this extension understands '
              '$supportedProtocol. Update orvo or DevTools.',
              key: const Key('protocolMismatch'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }
}

const double _nodeWidth = 170;
const double _nodeHeight = 44;
const double _columnGap = 70;
const double _rowGap = 14;
const double _margin = 16;

Offset _origin(Slot slot) => Offset(
  _margin + slot.column * (_nodeWidth + _columnGap),
  _margin + slot.row * (_nodeHeight + _rowGap),
);

Color kindColor(String kind, ColorScheme scheme) => switch (kind) {
  'source' => Colors.blue,
  'derived' => Colors.purple,
  'effect' => Colors.orange,
  'watcher' => Colors.teal,
  _ => scheme.outline,
};

/// The dependency graph, left to right: sources first.
class GraphView extends OrvoWidget {
  const GraphView({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final (:graph, :slots) = ref.watch(layout);
    final selected = ref.watch(selectedNode);
    if (graph.nodes.isEmpty) {
      return const Center(child: Text('No nodes yet.'));
    }
    final columns = slots.values.fold(0, (m, s) => math.max(m, s.column + 1));
    final rows = slots.values.fold(0, (m, s) => math.max(m, s.row + 1));
    final size = Size(
      2 * _margin + columns * _nodeWidth + (columns - 1) * _columnGap,
      2 * _margin + rows * _nodeHeight + (rows - 1) * _rowGap,
    );
    final scheme = Theme.of(context).colorScheme;
    final related = <int>{
      if (selected != null) ...?graph.byId[selected]?.deps,
      if (selected != null) ...?graph.byId[selected]?.dependents,
    };

    return InteractiveViewer(
      constrained: false,
      boundaryMargin: const EdgeInsets.all(200),
      minScale: 0.2,
      maxScale: 2,
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _EdgePainter(
                  graph,
                  slots,
                  selected,
                  scheme.outlineVariant,
                  scheme.primary,
                ),
              ),
            ),
            for (final node in graph.nodes)
              if (slots[node.id] case final slot?)
                Positioned(
                  left: _origin(slot).dx,
                  top: _origin(slot).dy,
                  width: _nodeWidth,
                  height: _nodeHeight,
                  child: _NodeChip(
                    node: node,
                    selected: node.id == selected,
                    related: related.contains(node.id),
                    onTap: () => ref.set(
                      selectedNode.to(node.id == selected ? null : node.id),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _NodeChip extends StatelessWidget {
  const _NodeChip({
    required this.node,
    required this.selected,
    required this.related,
    required this.onTap,
  });

  final NodeData node;
  final bool selected;
  final bool related;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = kindColor(node.kind, scheme);
    final stale = node.state != 'clean';
    return Material(
      key: ValueKey('node-${node.id}'),
      color: selected
          ? color.withValues(alpha: 0.30)
          : color.withValues(alpha: related ? 0.18 : 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: selected ? scheme.primary : color,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      node.error != null ? 'error' : node.value ?? node.kind,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: node.error != null
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (stale)
                Tooltip(
                  message: node.state,
                  child: Icon(Icons.circle, size: 8, color: scheme.tertiary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  _EdgePainter(this.graph, this.slots, this.selected, this.color, this.accent);

  final GraphData graph;
  final Map<int, Slot> slots;
  final int? selected;
  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    for (final node in graph.nodes) {
      final to = slots[node.id];
      if (to == null) continue;
      for (final depId in node.deps) {
        final from = slots[depId];
        if (from == null) continue;
        final start = _origin(from) + const Offset(_nodeWidth, _nodeHeight / 2);
        final end = _origin(to) + const Offset(0, _nodeHeight / 2);
        final dx = math.max(30.0, (end.dx - start.dx) / 2);
        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(
            start.dx + dx,
            start.dy,
            end.dx - dx,
            end.dy,
            end.dx,
            end.dy,
          );
        final highlighted = selected == node.id || selected == depId;
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = highlighted ? 2 : 1
            ..color = highlighted ? accent : color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) =>
      old.graph != graph || old.selected != selected || old.color != color;
}

/// Everything about the selected node.
/// Why a widget rebuilt (or an effect or derived node ran last): the latest
/// recorded change among its dependencies, back to the write that started
/// it.
class _WhyRan extends OrvoWidget {
  const _WhyRan({required this.node});

  final NodeData node;

  @override
  Widget build(BuildContext context, Ref ref) {
    final theme = Theme.of(context);
    final chain = lastRunCause(node, ref.watch(events));
    final title = node.kind == 'watcher' ? 'Why it rebuilt' : 'Why it ran last';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        key: const Key('whyRan'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.labelLarge),
          if (chain.isEmpty)
            const Text('Record events, then change something in the app.')
          else
            for (final (i, e) in chain.indexed)
              Text(
                '${i == 0 ? '' : '→ '}${e.nodeLabel} ${e.summary}',
                key: Key('why-$i'),
              ),
          if (chain.isNotEmpty)
            Text('→ ${node.label}', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class NodeDetails extends OrvoWidget {
  const NodeDetails({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final graph = ref.watch(layout).graph;
    final id = ref.watch(selectedNode);
    final node = id == null ? null : graph.byId[id];
    if (node == null) {
      return const Center(child: Text('Select a node in the graph.'));
    }
    final theme = Theme.of(context);
    Widget links(String title, List<int> ids) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.labelLarge),
        if (ids.isEmpty) const Text('none'),
        for (final other in ids)
          TextButton(
            onPressed: () => ref.set(selectedNode.to(other)),
            child: Text(graph.byId[other]?.label ?? '#$other'),
          ),
      ],
    );
    return ListView(
      key: const Key('details'),
      padding: const EdgeInsets.all(12),
      children: [
        Text(node.label, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          [
            node.kind,
            node.state,
            if (node.kind != 'watcher' && node.kind != 'effect')
              'version ${node.version}',
            if (node.runs > 0)
              switch (node.kind) {
                'watcher' => 'built ${node.runs}×',
                'effect' => 'ran ${node.runs}×',
                _ => 'computed ${node.runs}×',
              },
          ].join(' · '),
        ),
        if (node.kind != 'source') _WhyRan(node: node),
        const SizedBox(height: 8),
        if (node.value != null) SelectableText('Value: ${node.value}'),
        if (node.value == '<redacted>')
          const Text('Created with sensitive: true; never shown.'),
        if (node.value != null &&
            node.value!.startsWith('<') &&
            node.value != '<redacted>')
          Text(
            'Only types are shown. Pass describeValue to OrvoScope to see '
            'values in debug builds.',
            style: theme.textTheme.bodySmall,
          ),
        if (node.error != null)
          SelectableText(
            'Error: ${node.error}',
            style: TextStyle(color: theme.colorScheme.error),
          ),
        const SizedBox(height: 8),
        links('Depends on', node.deps),
        const SizedBox(height: 8),
        links('Used by', node.dependents),
        const SizedBox(height: 8),
        SwitchListTile(
          key: const Key('onlySelected'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Only this node in the timeline'),
          value: ref.watch(onlySelected),
          onChanged: (v) => ref.set(onlySelected.to(v)),
        ),
      ],
    );
  }
}

/// Recorded events, newest at the top.
class Timeline extends OrvoWidget {
  const Timeline({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final list = ref.watch(visibleEvents);
    final chosen = ref.watch(selectedEvent);
    if (list.isEmpty) {
      return Center(
        child: Text(
          ref.watch(recording)
              ? 'Recording. Use the app to see events.'
              : 'Press "Record events" to see what changes and why.',
        ),
      );
    }
    final start = list.first.timestamp;
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      key: const Key('timeline'),
      itemCount: list.length,
      itemExtent: 28,
      itemBuilder: (context, i) {
        final e = list[list.length - 1 - i];
        final ms = ((e.timestamp - start) / 1000).toStringAsFixed(1);
        return InkWell(
          onTap: () {
            ref.set(selectedEvent.to(e));
            if (e.nodeId != null) ref.set(selectedNode.to(e.nodeId));
          },
          child: Container(
            color: identical(e, chosen) ? scheme.primaryContainer : null,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '+$ms ms  ',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  if (e.nodeLabel != null)
                    TextSpan(
                      text: '${e.nodeLabel}  ',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: kindColor(e.nodeKind ?? '', scheme),
                      ),
                    ),
                  TextSpan(text: e.summary),
                ],
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      },
    );
  }
}

/// Why the selected event happened: from the write to the event.
class CausePanel extends OrvoWidget {
  const CausePanel({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final chain = ref.watch(selectedCause);
    final theme = Theme.of(context);
    if (chain.isEmpty) {
      return const Center(child: Text('Select an event to see its cause.'));
    }
    final first = chain.first;
    // Complete when it starts at a write, or at a first computation.
    final complete = first.type == 'written' || first.causeWriteId == null;
    return ListView(
      key: const Key('cause'),
      padding: const EdgeInsets.all(12),
      children: [
        Text('Why', style: theme.textTheme.titleMedium),
        if (!complete)
          const Text(
            'The start of this chain was not recorded (dropped, or before '
            'recording started).',
          ),
        for (final (i, e) in chain.indexed) ...[
          if (i > 0) const Icon(Icons.arrow_downward, size: 16),
          Text('${e.nodeLabel ?? ''} ${e.summary}', key: ValueKey('cause-$i')),
        ],
      ],
    );
  }
}
