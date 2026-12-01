// OrvoScope and DevTools: in debug builds (flutter test runs in debug) a
// scope's own container is attached to the bridge, widget watchers appear
// in its snapshot, the user's observer still gets every event, and the
// container is detached when the scope goes away.
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/src/devtools/bridge.dart';

final count = state((ref) => 0, name: 'count');

class CountText extends OrvoWidget {
  const CountText({super.key});

  @override
  Widget build(BuildContext context, Ref ref) =>
      Text('${ref.watch(count)}', textDirection: TextDirection.ltr);
}

final class Collect implements GraphObserver {
  final List<GraphEvent> events = [];

  @override
  void onEvent(GraphEvent event) => events.add(event);
}

void main() {
  final bridge = DevToolsBridge.instance;

  testWidgets('a scope is attached with its name, and its widgets show up '
      'as watchers', (tester) async {
    final before = bridge.containerIds.toSet();
    final user = Collect();
    await tester.pumpWidget(
      OrvoScope(name: 'main', observer: user, child: const CountText()),
    );
    final added = bridge.containerIds.toSet().difference(before);
    expect(added, hasLength(1));
    final id = added.single;
    final listed = (bridge.listContainers()['containers']! as List)
        .cast<Map<String, Object?>>()
        .singleWhere((c) => c['id'] == id);
    expect(listed['name'], 'main');

    final nodes = (bridge.snapshot(id)['nodes']! as List)
        .cast<Map<String, Object?>>();
    final countNode = nodes.singleWhere((n) => n['label'] == 'count');
    final watcher = nodes.singleWhere((n) => n['kind'] == 'watcher');
    expect(watcher['deps'], [countNode['id']]);
    expect(countNode['dependents'], [watcher['id']]);
    expect(user.events.whereType<NodeCreated>(), isNotEmpty);

    await tester.pumpWidget(const SizedBox());
    expect(bridge.containerIds, isNot(contains(id)));
  });

  testWidgets('a scope around an external container is not attached', (
    tester,
  ) async {
    final before = bridge.containerIds.toSet();
    final container = OrvoContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      OrvoScope.withContainer(container: container, child: const SizedBox()),
    );
    expect(bridge.containerIds.toSet(), before);
  });
}
