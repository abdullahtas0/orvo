// The DevTools bridge (ADR-0015): service-extension responses, batched event
// streaming that is off until DevTools asks, and privacy (INV-51). Runs on
// every compiler; the VM-service round trip is in protocol_test.dart.
import 'dart:async';

import 'package:orvo/core.dart';
import 'package:orvo/query.dart';
import 'package:orvo/src/devtools/bridge.dart';
import 'package:test/test.dart';

final count = state((ref) => 1, name: 'count');
final doubled = derived((ref) => ref.watch(count) * 2, name: 'doubled');
final secret = derived<int>(
  (ref) => ref.watch(count) > 1 ? throw StateError('pin 1234') : 0,
  name: 'secret',
  sensitive: true,
);

void main() {
  final bridge = DevToolsBridge.instance;
  late List<Map<String, Object?>> posted;
  late DevToolsObserver observer;
  late OrvoContainer container;

  setUp(() {
    posted = [];
    bridge.post = (kind, data) {
      expect(kind, devToolsEventKind);
      posted.add(data);
    };
    observer = bridge.observer();
    container = OrvoContainer(observer: observer);
    bridge.attach(observer, container, name: 'app');
  });

  tearDown(() {
    bridge.setStreaming(false);
    bridge.detach(observer);
    container.dispose();
  });

  List<Map<String, Object?>> events() => [
    for (final batch in posted)
      ...(batch['events']! as List).cast<Map<String, Object?>>(),
  ];

  test('lists attached containers with the protocol version', () {
    final response = bridge.listContainers();
    expect(response['protocol'], devToolsProtocolVersion);
    expect(
      response['containers'],
      contains(equals({'id': observer.containerId, 'name': 'app'})),
    );
    bridge.detach(observer);
    expect(
      (bridge.listContainers()['containers']! as List).map(
        (c) => (c as Map)['id'],
      ),
      isNot(contains(observer.containerId)),
    );
  });

  test('a snapshot encodes nodes with edges by id', () {
    container.listen(doubled, (_, _) {});
    final nodes = (bridge.snapshot(observer.containerId)['nodes']! as List)
        .cast<Map<String, Object?>>();
    final byLabel = {for (final n in nodes) n['label']: n};
    final countId = byLabel['count']!['id'];
    final doubledId = byLabel['doubled']!['id'];
    expect(byLabel['doubled']!['deps'], [countId]);
    expect(byLabel['count']!['dependents'], [doubledId]);
    expect(byLabel['doubled']!['value'], '<int>');
    expect(byLabel['doubled']!['state'], 'clean');
    expect(nodes.where((n) => n['kind'] == 'effect').single['deps'], [
      doubledId,
    ]);
  });

  test('an unknown container is an argument error', () {
    expect(() => bridge.snapshot(-1), throwsArgumentError);
  });

  test('nothing is sent until streaming is turned on', () async {
    container.listen(doubled, (_, _) {});
    container.set(count.to(2));
    await Future<void>.delayed(Duration.zero);
    expect(posted, isEmpty);
  });

  test('while streaming, events of one turn arrive in one batch, with '
      'causes', () async {
    container.listen(doubled, (_, _) {});
    bridge.setStreaming(true);
    container.set(count.to(2));
    container.set(count.to(3));
    expect(posted, isEmpty, reason: 'sent from a microtask, not inline');
    await Future<void>.delayed(Duration.zero);
    expect(posted, hasLength(1));
    expect(posted.single['dropped'], 0);

    final all = events();
    expect(all.every((e) => e['c'] == observer.containerId), isTrue);
    final writes = all.where((e) => e['t'] == 'written').toList();
    expect(writes, hasLength(2));
    final changed = all.where(
      (e) => e['t'] == 'changed' && (e['node']! as Map)['label'] == 'doubled',
    );
    expect(changed, isNotEmpty);
    // The cause links the change back to the write that triggered it.
    final cause = changed.last['cause']! as Map;
    expect(cause['writeId'], writes.last['writeId']);
    expect(all.map((e) => e['ts']).whereType<int>(), hasLength(all.length));
  });

  test('turning streaming off drops what is pending', () async {
    container.listen(doubled, (_, _) {});
    bridge.setStreaming(true);
    container.set(count.to(2));
    bridge.setStreaming(false);
    await Future<void>.delayed(Duration.zero);
    expect(posted, isEmpty);
  });

  test('a batch keeps the newest events and counts the dropped ones', () async {
    container.listen(doubled, (_, _) {});
    bridge.setStreaming(true);
    for (var i = 0; i < maxEventsPerBatch; i++) {
      container.set(count.to(i + 10));
    }
    await Future<void>.delayed(Duration.zero);
    expect(posted, hasLength(1));
    expect((posted.single['events']! as List), hasLength(maxEventsPerBatch));
    expect(posted.single['dropped'] as int, greaterThan(0));
    final last = (posted.single['events']! as List).last as Map;
    expect(last['t'], 'flushFinished');
  });

  test('a failed load is streamed with its source, and redacted when '
      'sensitive (ADR-0047)', () async {
    final plain = query<int>(
      (ref) async => throw const FormatException('offline'),
      name: 'plain',
      retry: RetryPolicy.none,
    );
    final hidden = query<int>(
      (ref) async => throw const FormatException('pin 1234'),
      name: 'hidden',
      sensitive: true,
      retry: RetryPolicy.none,
    );
    bridge.setStreaming(true);
    container
      ..listen(plain, (_, _) {})
      ..listen(hidden, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final failed = {
      for (final e in events().where((e) => e['t'] == 'failed'))
        (e['node']! as Map)['label']: e,
    };
    expect(failed['plain']!['source'], 'load');
    expect(failed['plain']!['error'], contains('offline'));
    expect(failed['hidden']!['error'], redactedValue);
    expect('$posted', isNot(contains('1234')));
  });

  test('errors of sensitive nodes are redacted in events and snapshots '
      '(INV-51)', () async {
    container.listen(secret, (_, _) {});
    bridge.setStreaming(true);
    // The listener's effect fails; the sync scheduler throws to the writer.
    expect(() => container.set(count.to(2)), throwsStateError);
    await Future<void>.delayed(Duration.zero);
    final failed = events().where((e) => e['t'] == 'failed').toList();
    expect(failed, isNotEmpty);
    // The node itself, and the listener the same error propagated to.
    expect(
      failed.map((e) => (e['node']! as Map)['label']),
      containsAll(['secret', 'listen(secret)']),
    );
    for (final e in failed) {
      expect(e['error'], redactedValue);
    }
    final nodes = (bridge.snapshot(observer.containerId)['nodes']! as List)
        .cast<Map<String, Object?>>();
    final node = nodes.singleWhere((n) => n['label'] == 'secret');
    expect(node['error'], redactedValue);
    expect('$posted$nodes', isNot(contains('1234')));
  });

  test('the wrapped observer still gets every event', () {
    final seen = <GraphEvent>[];
    final wrapping = bridge.observer(next: _Collect(seen));
    final c = OrvoContainer(observer: wrapping);
    addTearDown(c.dispose);
    c.set(count.to(5));
    expect(seen.whereType<SourceWritten>(), hasLength(1));
  });

  test('a write made by an effect carries its cause and writer', () {
    const ref = NodeRef(5, 'results', 'source');
    const effect = NodeRef(6, 'search', 'effect');
    final encoded = encodeEvent(
      1,
      const SourceWritten(ref, 12, '<int>', causedBy: 11, writer: effect),
    );
    expect(encoded['causedBy'], 11);
    expect((encoded['writer']! as Map)['id'], 6);
    final direct = encodeEvent(1, const SourceWritten(ref, 13, '<int>'));
    expect(direct.containsKey('causedBy'), isFalse);
    expect(direct.containsKey('writer'), isFalse);
  });
}

final class _Collect implements GraphObserver {
  _Collect(this.events);
  final List<GraphEvent> events;

  @override
  void onEvent(GraphEvent event) => events.add(event);
}
