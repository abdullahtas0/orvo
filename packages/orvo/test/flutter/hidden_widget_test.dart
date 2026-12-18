// A widget in a hidden subtree (TickerMode off: a tab behind another, a
// route under the top one) does not make a trigger load what it watches
// (ADR-0045, INV-66). Issue #63.
@Tags(['flutter'])
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';

class _Tab extends OrvoWidget {
  const _Tab(this.def);

  final AsyncDerivedDef<int> def;

  @override
  Widget build(BuildContext context, Ref ref) =>
      Text('${ref.watch(def).valueOrNull}');
}

class _Listening extends OrvoStatefulWidget {
  const _Listening(this.def);

  final AsyncDerivedDef<int> def;

  @override
  OrvoState<_Listening> createState() => _ListeningState();
}

class _ListeningState extends OrvoState<_Listening> {
  @override
  void initState() {
    super.initState();
    ref.listen(widget.def, (_, _) {});
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  late OrvoContainer container;
  late int loads;
  late AsyncDerivedDef<int> def;

  /// Unmounts the tree and disposes the container, which cancels the
  /// timers the query started when its last watcher left.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  }

  setUp(() {
    loads = 0;
    def = query<int>((ref) async => ++loads, name: 'loads');
    container = OrvoContainer();
  });
  tearDown(() => container.dispose());

  Widget app(Widget child) => OrvoScope.withContainer(
    container: container,
    child: Directionality(textDirection: TextDirection.ltr, child: child),
  );

  Widget tab({required bool visible}) =>
      app(TickerMode(enabled: visible, child: _Tab(def)));

  testWidgets(
    'INV-66: an invalidate while hidden loads when the widget is shown '
    'again, once (issue #63)',
    (tester) async {
      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      expect(loads, 1);

      await tester.pumpWidget(tab(visible: false));
      await tester.pumpAndSettle();
      container
        ..invalidate(def)
        ..invalidate(def);
      await tester.pumpAndSettle();
      expect(loads, 1, reason: 'hidden: no request');
      // A read would load it (INV-67): look at the widget instead.
      expect(find.text('1'), findsOneWidget, reason: 'keeps the value');

      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      expect(loads, 2, reason: 'shown: the skipped load, once');
      expect(find.text('2'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'INV-67: a dependency change while hidden runs it when shown, once',
    (tester) async {
      final source = state<int>((ref) => 0, name: 'source');
      def = asyncDerived<int>((ref) async {
        loads++;
        return ref.watch(source);
      }, name: 'fromSource');
      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      expect(loads, 1);

      await tester.pumpWidget(tab(visible: false));
      await tester.pumpAndSettle();
      container.set(source.to(1));
      await tester.pumpAndSettle();
      container.set(source.to(2));
      await tester.pumpAndSettle();
      expect(loads, 1, reason: 'hidden: does not run');
      expect(find.text('0'), findsOneWidget);

      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      expect(loads, 2, reason: 'shown: the last input, once');
      expect(find.text('2'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'INV-67: a widget mounted on a value that went stale unwatched shows '
    'the new run',
    (tester) async {
      final source = state<int>((ref) => 0, name: 'source');
      def = asyncDerived<int>((ref) async {
        loads++;
        return ref.watch(source);
      }, name: 'fromSource');
      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(const SizedBox()));
      await tester.pumpAndSettle();
      container.set(source.to(7));
      await tester.pumpAndSettle();
      expect(loads, 1, reason: 'unwatched: does not run');

      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(find.text('7'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'a widget mounted on a query invalidated while unwatched shows the new '
    'load (it starts in that build)',
    (tester) async {
      def = query<int>(
        (ref) async => ++loads,
        staleTime: const Duration(hours: 1),
      );
      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(const SizedBox()));
      await tester.pumpAndSettle();
      container.invalidate(def);
      await tester.pumpWidget(tab(visible: true));
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(find.text('2'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'INV-67: a stream that only a hidden widget watches drops its old '
    'subscription when its input changes',
    (tester) async {
      final source = state<int>((ref) => 0, name: 'source');
      final controllers = <int, StreamController<int>>{};
      def = stream<int>((ref) {
        final input = ref.watch(source);
        final controller = controllers[input] = StreamController<int>();
        ref.onDispose(controller.close);
        return controller.stream;
      }, name: 'events');
      await tester.pumpWidget(tab(visible: true));
      await tester.pump();
      controllers[0]!.add(10);
      await tester.pumpAndSettle();
      expect(find.text('10'), findsOneWidget);

      await tester.pumpWidget(tab(visible: false));
      await tester.pump();
      container.set(source.to(1));
      await tester.pump();
      expect(controllers[0]!.hasListener, isFalse, reason: 'old input');
      expect(controllers.containsKey(1), isFalse, reason: 'hidden: waits');

      await tester.pumpWidget(tab(visible: true));
      await tester.pump();
      await tester.pump();
      controllers[1]!.add(11);
      await tester.pumpAndSettle();
      expect(find.text('11'), findsOneWidget);
      await unmount(tester);
      for (final controller in controllers.values) {
        unawaited(controller.close());
      }
    },
  );

  testWidgets(
    'INV-67: a visible widget mounted on a value only a hidden widget kept '
    'runs the change that value waits for',
    (tester) async {
      final source = state<int>((ref) => 0, name: 'source');
      def = asyncDerived<int>((ref) async {
        loads++;
        return ref.watch(source);
      }, name: 'fromSource');
      final hidden = TickerMode(enabled: false, child: _Tab(def));
      await tester.pumpWidget(app(Column(children: [hidden])));
      await tester.pumpAndSettle();
      container.set(source.to(1));
      await tester.pumpAndSettle();
      expect(loads, 1, reason: 'only hidden: does not run');

      await tester.pumpWidget(app(Column(children: [hidden, _Tab(def)])));
      await tester.pumpAndSettle();
      expect(loads, 2);
      // The hidden one rebuilds when it is shown (INV-66).
      expect(find.text('1'), findsOneWidget);
      await unmount(tester);
    },
  );

  testWidgets(
    'INV-67: container.listen on a value only a hidden widget kept runs '
    'the change that value waits for',
    (tester) async {
      final source = state<int>((ref) => 0, name: 'source');
      def = asyncDerived<int>((ref) async {
        loads++;
        return ref.watch(source);
      }, name: 'fromSource');
      await tester.pumpWidget(tab(visible: false));
      await tester.pumpAndSettle();
      container.set(source.to(1));
      await tester.pumpAndSettle();
      expect(loads, 1, reason: 'only hidden: does not run');

      final seen = <int?>[];
      final stop = container.listen(
        def,
        (_, next) => seen.add(next.valueOrNull),
      );
      await tester.pumpAndSettle();
      expect(loads, 2);
      expect(seen.last, 1);
      stop();
      await unmount(tester);
    },
  );

  testWidgets('shown again without an invalidate: no request', (tester) async {
    await tester.pumpWidget(tab(visible: true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(tab(visible: false));
    await tester.pumpAndSettle();
    await tester.pumpWidget(tab(visible: true));
    await tester.pumpAndSettle();
    expect(loads, 1);
    await unmount(tester);
  });

  testWidgets('a hidden widget keeps the query: it is not released', (
    tester,
  ) async {
    def = query<int>(
      (ref) async => ++loads,
      cacheTime: const Duration(seconds: 1),
    );
    await tester.pumpWidget(tab(visible: true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(tab(visible: false));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpWidget(tab(visible: true));
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(find.text('1'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('one visible watcher is enough to load at once', (tester) async {
    await tester.pumpWidget(
      app(
        Column(
          children: [
            TickerMode(enabled: false, child: _Tab(def)),
            _Tab(def),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    container.invalidate(def);
    await tester.pumpAndSettle();
    expect(loads, 2);
    await unmount(tester);
  });

  testWidgets('ref.listen is never paused', (tester) async {
    await tester.pumpWidget(
      app(TickerMode(enabled: false, child: _Listening(def))),
    );
    await tester.pumpAndSettle();
    expect(loads, 1);
    container.invalidate(def);
    await tester.pumpAndSettle();
    expect(loads, 2);
    await unmount(tester);
  });

  testWidgets('a query watched through a select pauses too', (tester) async {
    final even = def.select((v) => v.valueOrNull?.isEven);
    Widget build({required bool visible}) => app(
      TickerMode(
        enabled: visible,
        child: OrvoBuilder(
          builder: (context, ref) => Text('${ref.watch(even)}'),
        ),
      ),
    );
    await tester.pumpWidget(build(visible: true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(build(visible: false));
    await tester.pumpAndSettle();
    container.invalidate(def);
    await tester.pumpAndSettle();
    expect(loads, 1);
    await tester.pumpWidget(build(visible: true));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(find.text('true'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('polling stops while hidden and starts again when shown', (
    tester,
  ) async {
    def = query<int>(
      (ref) async => ++loads,
      refetchInterval: const Duration(seconds: 10),
      staleTime: const Duration(hours: 1),
    );
    await tester.pumpWidget(tab(visible: true));
    await tester.pump(const Duration(seconds: 25)); // 0, 10, 20
    expect(loads, 3);

    await tester.pumpWidget(tab(visible: false));
    await tester.pump(const Duration(minutes: 5));
    expect(loads, 3, reason: 'no polling while hidden');

    await tester.pumpWidget(tab(visible: true));
    await tester.pump();
    await tester.pump(const Duration(seconds: 11));
    expect(loads, 4, reason: 'polling again');

    await unmount(tester);
  });

  // go_router's StatefulShellRoute.indexedStack turns TickerMode off for
  // the branches it does not show; a plain IndexedStack does not.
  testWidgets('tabs in an IndexedStack: only the shown tab reloads', (
    tester,
  ) async {
    var otherLoads = 0;
    final other = query<int>((ref) async => ++otherLoads);
    Widget tabs(int index) => app(
      IndexedStack(
        index: index,
        children: [
          for (final (i, d) in [def, other].indexed)
            TickerMode(enabled: i == index, child: _Tab(d)),
        ],
      ),
    );
    await tester.pumpWidget(tabs(0));
    await tester.pumpAndSettle();
    expect((loads, otherLoads), (1, 1), reason: 'both tabs are built');

    container
      ..invalidate(def)
      ..invalidate(other);
    await tester.pumpAndSettle();
    expect((loads, otherLoads), (2, 1));

    await tester.pumpWidget(tabs(1));
    await tester.pumpAndSettle();
    expect((loads, otherLoads), (2, 2));
    await unmount(tester);
  });
}
