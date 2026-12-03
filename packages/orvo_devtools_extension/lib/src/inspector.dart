// The inspector screen: toolbar, dependency graph, node details, event
// timeline and the cause of the selected event.
//
// This uses package:flutter/material.dart rather than material_ui: the
// DevTools host theme (devtools_app_shared) is built on it, and material_ui
// has separate Theme types, so its widgets would not pick up the theme.
import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:orvo/orvo.dart';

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
        length: 2,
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
              ],
            ),
            Divider(height: 1),
            Expanded(child: _TabBody(children: [GraphTab(), HistoryPanel()])),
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
        Text('${node.kind} · ${node.state} · version ${node.version}'),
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
