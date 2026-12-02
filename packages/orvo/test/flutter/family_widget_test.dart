// ADR-0021 in widgets: keyed nodes live while a widget watches them.
@Tags(['flutter'])
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

final cancelled = <int>[];
final started = <int>[];
final gates = <int, Completer<String>>{};

final story = family(
  (int id) => asyncDerived((ref) {
    started.add(id);
    ref.cancelSignal.onCancel(() => cancelled.add(id));
    return (gates[id] = Completer<String>()).future;
  }, name: 'story($id)'),
);

class StoryText extends OrvoWidget {
  const StoryText(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context, Ref ref) => Text(
    ref.watch(story(id)).valueOrNull ?? 'loading $id',
    textDirection: TextDirection.ltr,
  );
}

Widget app(List<int> ids) =>
    OrvoScope(child: Column(children: [for (final id in ids) StoryText(id)]));

void main() {
  setUp(() {
    cancelled.clear();
    started.clear();
    gates.clear();
  });

  testWidgets('two widgets on one key share its node', (tester) async {
    await tester.pumpWidget(app([1, 1]));
    expect(started, [1]);
    gates[1]!.complete('story one');
    await tester.pump();
    await tester.pump();
    expect(find.text('story one'), findsNWidgets(2));
  });

  testWidgets('unmounting the last widget releases the key and cancels its '
      'load; mounting it again loads again', (tester) async {
    await tester.pumpWidget(app([1, 2]));
    expect(started, [1, 2]);
    await tester.pumpWidget(app([1]));
    // Released after the current event: a zero-duration timer, which
    // flutter_test runs only when time advances (pump() alone does not).
    await tester.pump(Duration.zero);
    expect(cancelled, [2]);
    await tester.pumpWidget(app([1, 2]));
    expect(started, [1, 2, 2]);
    expect(find.text('loading 2'), findsOneWidget);
  });

  testWidgets('a widget switching keys never shows the previous key '
      '(dogfood D3)', (tester) async {
    await tester.pumpWidget(app([1]));
    gates[1]!.complete('story one');
    await tester.pump();
    await tester.pump();
    expect(find.text('story one'), findsOneWidget);
    await tester.pumpWidget(app([2]));
    expect(find.text('story one'), findsNothing);
    expect(find.text('loading 2'), findsOneWidget);
  });
}
