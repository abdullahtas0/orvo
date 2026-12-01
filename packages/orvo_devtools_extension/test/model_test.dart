import 'package:flutter_test/flutter_test.dart';
import 'package:orvo_devtools_extension/src/model.dart';

NodeData node(int id, {List<int> deps = const [], String kind = 'derived'}) =>
    NodeData(id: id, label: 'n$id', kind: kind, state: 'clean', deps: deps);

EventData ev(
  String type,
  int node, {
  int? writeId,
  int? causeWrite,
  int? causeNode,
  int container = 1,
}) => EventData(
  container: container,
  type: type,
  timestamp: 0,
  nodeId: node,
  nodeLabel: 'n$node',
  writeId: writeId,
  causeWriteId: causeWrite,
  causeNodeId: causeNode,
);

void main() {
  group('layoutGraph', () {
    test('columns follow the longest dependency path', () {
      // 1 -> 2 -> 4, 1 -> 4, 3 -> 4
      final graph = GraphData([
        node(1, kind: 'source'),
        node(2, deps: [1]),
        node(3, kind: 'source'),
        node(4, deps: [2, 1, 3]),
      ]);
      final slots = layoutGraph(graph);
      expect(slots[1], (column: 0, row: 0));
      expect(slots[3], (column: 0, row: 1));
      expect(slots[2], (column: 1, row: 0));
      expect(slots[4], (column: 2, row: 0));
    });

    test('edges outside the snapshot and cycles do not break it', () {
      final graph = GraphData([
        node(1, deps: [2]),
        node(2, deps: [1]),
        node(3, deps: [99]),
      ]);
      final slots = layoutGraph(graph);
      expect(slots.keys, unorderedEquals([1, 2, 3]));
      expect(slots[3]!.column, 0);
    });
  });

  group('causeChain', () {
    // write #7 to source 1 -> 1 changed -> derived 2 changed -> effect 3 ran
    final events = [
      ev('written', 1, writeId: 7),
      ev('changed', 1, causeWrite: 7),
      ev('computed', 2, causeWrite: 7, causeNode: 1),
      ev('changed', 2, causeWrite: 7, causeNode: 1),
      ev('effect', 3, causeWrite: 7, causeNode: 2),
    ];

    test('walks from the effect back to the write', () {
      final chain = causeChain(events.last, events);
      expect(chain.map((e) => '${e.type} n${e.nodeId}'), [
        'written n1',
        'changed n1',
        'changed n2',
        'effect n3',
      ]);
    });

    test('a write is its own cause; a first run has no cause', () {
      expect(causeChain(events.first, events), [events.first]);
      final first = ev('computed', 2);
      expect(causeChain(first, [...events, first]), [first]);
    });

    test('stops where events are missing', () {
      final partial = events.sublist(3);
      final chain = causeChain(partial.last, partial);
      expect(chain.map((e) => e.type), ['changed', 'effect']);
    });

    test('ignores other containers and other writes', () {
      final noisy = [
        events[0],
        events[1],
        ev('changed', 2, causeWrite: 7, causeNode: 1, container: 2),
        ev('changed', 2, causeWrite: 6, causeNode: 1),
        events[3],
        events[4],
      ];
      final chain = causeChain(noisy.last, noisy);
      expect(chain, [events[0], events[1], events[3], events[4]]);
    });
  });

  test('parseBatch reads events and the dropped count', () {
    final (list, dropped) = parseBatch({
      'events': [
        {
          'c': 1,
          'ts': 5,
          't': 'changed',
          'node': {'id': 2, 'label': 'b', 'kind': 'derived'},
          'version': 3,
          'value': '<int>',
          'cause': {'writeId': 9, 'changed': 1},
        },
      ],
      'dropped': 4,
    });
    expect(dropped, 4);
    final e = list.single;
    expect(
      (e.type, e.nodeLabel, e.version, e.causeWriteId, e.causeNodeId),
      ('changed', 'b', 3, 9, 1),
    );
    expect(e.summary, 'changed to <int> (v3)');
  });
}
