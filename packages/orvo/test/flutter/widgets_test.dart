// OrvoScope, OrvoWidget and OrvoBuilder (Phase 0.x P2), through the public
// import.
@Tags(['flutter'])
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

final counter = state((ref) => 0, name: 'counter');
final other = state((ref) => 0, name: 'other');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');

/// flutter_test's pump() builds only an already scheduled frame and flushes
/// microtasks at the end. A write outside a frame is flushed by the first
/// pump (whose setState schedules a frame), and the second pump builds it.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Widget app(Widget child, {List<Override> overrides = const []}) => OrvoScope(
  overrides: overrides,
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

/// Counts its builds.
class CountingText extends OrvoWidget {
  const CountingText(this.def, this.builds, {super.key});

  final NodeDef<int> def;
  final List<int> builds;

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(def);
    builds.add(value);
    return Text('$value');
  }
}

void main() {
  testWidgets('shows the value and rebuilds when it changes', (tester) async {
    late Ref captured;
    await tester.pumpWidget(
      app(
        OrvoBuilder(
          builder: (context, ref) {
            captured = ref;
            return Text('${ref.watch(doubled)}');
          },
        ),
      ),
    );
    expect(find.text('0'), findsOneWidget);
    captured.set(counter.to(21));
    await settle(tester);
    expect(find.text('42'), findsOneWidget);
  });

  testWidgets('only the widget whose node changed rebuilds', (tester) async {
    final counterBuilds = <int>[];
    final otherBuilds = <int>[];
    await tester.pumpWidget(
      app(
        Column(
          children: [
            CountingText(counter, counterBuilds),
            CountingText(other, otherBuilds),
          ],
        ),
      ),
    );
    final container = OrvoScope.containerOf(
      tester.element(find.byType(Column)),
    );
    container.set(counter.to(1));
    await settle(tester);
    expect(counterBuilds, [0, 1]);
    expect(otherBuilds, [0], reason: 'not rebuilt');
  });

  testWidgets('INV-11: several writes in one event rebuild once', (
    tester,
  ) async {
    final builds = <int>[];
    await tester.pumpWidget(app(CountingText(counter, builds)));
    final container = OrvoScope.containerOf(
      tester.element(find.byType(CountingText)),
    );
    for (var i = 1; i <= 10; i++) {
      container.set(counter.to(i));
    }
    await tester.pump();
    await tester.pump();
    expect(builds, [0, 10]);
  });

  testWidgets('INV-10: a write during another widget\'s build is applied in '
      'the next frame without errors', (tester) async {
    final builds = <int>[];
    await tester.pumpWidget(
      app(
        Column(
          children: [
            CountingText(counter, builds),
            OrvoBuilder(
              builder: (context, ref) {
                ref.set(counter.to(5));
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(builds.last, 5);
  });

  testWidgets('with TickerMode disabled, rebuilds wait until it is enabled '
      'again, then happen once', (tester) async {
    final builds = <int>[];
    // The same child instance is reused, so toggling TickerMode does not
    // rebuild it as a parent update; only orvo can rebuild it.
    final child = CountingText(counter, builds);
    Widget tree(bool enabled) =>
        app(TickerMode(enabled: enabled, child: child));
    await tester.pumpWidget(tree(true));
    final container = OrvoScope.containerOf(
      tester.element(find.byType(CountingText)),
    );

    await tester.pumpWidget(tree(false));
    expect(builds, [0]);
    container.set(counter.to(1));
    await settle(tester);
    container.set(counter.to(2));
    await settle(tester);
    expect(builds, [0], reason: 'muted: no rebuild');

    await tester.pumpWidget(tree(true));
    await settle(tester);
    expect(builds, [0, 2], reason: 'one rebuild, with the latest value');
  });

  testWidgets('ref.watch inside a LayoutBuilder callback is tracked', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        OrvoBuilder(
          builder: (context, ref) => LayoutBuilder(
            builder: (context, constraints) => Text('${ref.watch(counter)}'),
          ),
        ),
      ),
    );
    expect(find.text('0'), findsOneWidget);
    final container = OrvoScope.containerOf(
      tester.element(find.byType(LayoutBuilder)),
    );
    container.set(counter.to(3));
    await tester.pump();
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('ref.watch in an event handler reads without subscribing', (
    tester,
  ) async {
    final builds = <int>[];
    late Ref captured;
    await tester.pumpWidget(
      app(
        OrvoBuilder(
          builder: (context, ref) {
            captured = ref;
            builds.add(0);
            return const SizedBox();
          },
        ),
      ),
    );
    // Like inside onPressed: idle phase, not building.
    expect(captured.watch(counter), 0);
    captured.set(counter.to(1));
    await tester.pump();
    await tester.pump();
    expect(builds, [0], reason: 'the handler read did not subscribe');
  });

  testWidgets('an action run from a handler shows loading, then data', (
    tester,
  ) async {
    final gate = Completer<String>();
    final save = action((ref, String text) => gate.future, name: 'save');
    late Ref captured;
    await tester.pumpWidget(
      app(
        OrvoBuilder(
          builder: (context, ref) {
            captured = ref;
            return Text(switch (ref.watch(save)) {
              AsyncIdle() => 'idle',
              AsyncLoading() => 'saving',
              AsyncData(:final value) => 'saved $value',
              AsyncError() => 'failed',
            });
          },
        ),
      ),
    );
    expect(find.text('idle'), findsOneWidget);
    unawaited(captured.run(save, 'note')); // like onPressed
    await settle(tester);
    expect(find.text('saving'), findsOneWidget);
    gate.complete('note');
    await settle(tester);
    expect(find.text('saved note'), findsOneWidget);
  });

  testWidgets('without an OrvoScope, a clear error (OV007)', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: OrvoBuilder(builder: (context, ref) => const SizedBox()),
      ),
    );
    final error = tester.takeException();
    expect(error, isA<MissingScopeError>());
    expect((error as MissingScopeError).code, 'OV007');
  });

  testWidgets('overrides apply to the scope\'s container', (tester) async {
    await tester.pumpWidget(
      app(
        OrvoBuilder(builder: (context, ref) => Text('${ref.watch(doubled)}')),
        overrides: [counter.overrideWithValue(4)],
      ),
    );
    expect(find.text('8'), findsOneWidget);
  });

  testWidgets('removing the scope disposes its container and widgets stop '
      'listening', (tester) async {
    await tester.pumpWidget(app(CountingText(counter, [])));
    final container = OrvoScope.containerOf(
      tester.element(find.byType(CountingText)),
    );
    final node = container.nodeOf(counter);
    expect(node.observerCount, 1);
    await tester.pumpWidget(const SizedBox());
    expect(node.isDisposed, isTrue);
  });

  testWidgets('a disposed widget releases its subscriptions', (tester) async {
    await tester.pumpWidget(app(CountingText(counter, [])));
    final container = OrvoScope.containerOf(
      tester.element(find.byType(CountingText)),
    );
    final node = container.nodeOf(counter);
    await tester.pumpWidget(app(const SizedBox()));
    expect(node.observerCount, 0);
  });

  testWidgets('the scope connects the app lifecycle', (tester) async {
    await tester.pumpWidget(app(const SizedBox()));
    final container = OrvoScope.containerOf(
      tester.element(find.byType(SizedBox)),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(
        AppLifecycleState.hidden.toString(),
      ),
      (_) {},
    );
    expect(container.lifecycle.state.peek().visible, isFalse);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(
        AppLifecycleState.resumed.toString(),
      ),
      (_) {},
    );
  });
}
