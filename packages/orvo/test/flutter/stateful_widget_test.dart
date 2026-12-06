// ADR-0038: OrvoStatefulWidget/OrvoState, ref.listen from widgets, and
// OrvoScope.onCreate. Scenario tests, and a property test for INV-58: a
// widget's listeners follow the widget (kept while called, stopped on
// dispose) and always call the latest callback.
@Tags(['flutter'])
library;

import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

import '../support/property.dart' show baseSeed, propertyRuns;
import '../support/seeded_random.dart';

final count = state((ref) => 0, name: 'count');
final other = state((ref) => 0, name: 'other');

Widget app(Widget child, {void Function(OrvoContainer)? onCreate}) => OrvoScope(
  onCreate: onCreate,
  child: Directionality(textDirection: TextDirection.ltr, child: child),
);

class Counter extends OrvoStatefulWidget {
  const Counter({required this.log, super.key});

  final List<String> log;

  @override
  OrvoState<Counter> createState() => _CounterState();
}

class _CounterState extends OrvoState<Counter> {
  late final int initial;
  int builds = 0;

  @override
  void initState() {
    super.initState();
    initial = ref.read(count);
    ref.listen(count, (previous, next) => widget.log.add('$previous->$next'));
  }

  @override
  Widget build(BuildContext context) {
    builds++;
    return Text('${ref.watch(count)} from $initial, builds $builds');
  }
}

/// Listens in build while [listening] is true, with a callback that says
/// which build made it.
class BuildListener extends OrvoWidget {
  const BuildListener({
    required this.listening,
    required this.log,
    this.label = '',
    super.key,
  });

  final bool listening;
  final List<String> log;
  final String label;

  @override
  Widget build(BuildContext context, Ref ref) {
    if (listening) {
      ref.listen(count, (previous, next) => log.add('$label $next'));
    }
    return Text('$listening $label');
  }
}

final bumpCount = action((ref, int by) => ref.update(count, (c) => c + by));

/// Saves what its ref does after [State.dispose]: async teardown, a
/// post-frame callback, a handler that fires after the screen closed.
class Teardown extends OrvoStatefulWidget {
  const Teardown({required this.log, super.key});

  final List<String> log;

  @override
  OrvoState<Teardown> createState() => _TeardownState();
}

class _TeardownState extends OrvoState<Teardown> {
  void _try(String what, Object? Function() body) {
    try {
      body();
      widget.log.add('$what ok');
    } on StateError {
      widget.log.add('$what StateError');
    }
  }

  @override
  void dispose() {
    super.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _try('frame set', () => ref.set(count.to(5)));
      _try('frame container', () => ref.container.isDisposed);
    });
    Future(() {
      widget.log.add('read ${ref.read(count)}');
      _try('run', () => ref.run(bumpCount, 1));
      _try('watch', () => ref.watch(count));
      _try(
        'listen',
        () => ref.listen(count, (_, _) => widget.log.add('fired')),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('INV-65: after dispose, ref reads, writes and runs actions; '
      'watch and listen throw (issue #58)', (tester) async {
    final c = OrvoContainer();
    addTearDown(c.dispose);
    final log = <String>[];
    await tester.pumpWidget(
      OrvoScope.withContainer(
        container: c,
        child: Teardown(log: log),
      ),
    );
    await tester.pumpWidget(
      OrvoScope.withContainer(container: c, child: const SizedBox()),
    );
    await tester.pump(const Duration(milliseconds: 10));
    c.set(count.to(100));
    await tester.pump();
    expect(log, [
      'frame set ok',
      'frame container ok',
      'read 5',
      'run ok',
      'watch StateError',
      'listen StateError',
    ]);
    expect(c.read(count), 100);
  });

  group('OrvoStatefulWidget', () {
    testWidgets(
      'ref works in initState; watch rebuilds; listen in initState fires',
      (tester) async {
        final log = <String>[];
        late OrvoContainer container;
        await tester.pumpWidget(
          app(
            Counter(log: log),
            onCreate: (c) => container = c..set(count.to(3)),
          ),
        );
        expect(find.text('3 from 3, builds 1'), findsOneWidget);

        container.set(count.to(4));
        await tester.pump();
        await tester.pump();
        expect(find.text('4 from 3, builds 2'), findsOneWidget);
        expect(log, ['3->4']);
      },
    );

    testWidgets('the listener stops when the widget goes, the scope stays', (
      tester,
    ) async {
      final log = <String>[];
      final show = ValueNotifier(true);
      late OrvoContainer container;
      await tester.pumpWidget(
        app(
          ValueListenableBuilder<bool>(
            valueListenable: show,
            builder: (context, visible, _) =>
                visible ? Counter(log: log) : const SizedBox(),
          ),
          onCreate: (c) => container = c,
        ),
      );
      container.set(count.to(1));
      await tester.pump();
      expect(log, ['0->1']);
      show.value = false;
      await tester.pump();
      container.set(count.to(2));
      await tester.pump();
      expect(log, ['0->1']);
    });

    testWidgets('without a scope: MissingScopeError', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Counter(log: const []),
        ),
      );
      expect(tester.takeException(), isA<MissingScopeError>());
    });
  });

  group('ref.listen in build', () {
    testWidgets('one subscription across builds, the latest callback, '
        'stopped when no longer called', (tester) async {
      final log = <String>[];
      late OrvoContainer container;
      Future<void> show(bool listening, String label) => tester.pumpWidget(
        app(
          BuildListener(listening: listening, log: log, label: label),
          onCreate: (c) => container = c,
        ),
      );
      await show(true, 'a');
      await show(true, 'b'); // rebuilt with a new callback
      container.set(count.to(1));
      await tester.pump();
      expect(log, ['b 1']); // once, from the latest build

      await show(false, 'c');
      container.set(count.to(2));
      await tester.pump();
      expect(log, ['b 1']);

      await show(true, 'd');
      container.set(count.to(3));
      await tester.pump();
      expect(log, ['b 1', 'd 3']);
    });

    testWidgets('OrvoBuilder too, and a listener can show something', (
      tester,
    ) async {
      late OrvoContainer container;
      final seen = <int>[];
      await tester.pumpWidget(
        app(
          OrvoBuilder(
            builder: (context, ref) {
              ref.listen(count, (_, next) => seen.add(next));
              return const SizedBox();
            },
          ),
          onCreate: (c) => container = c,
        ),
      );
      container.set(count.to(5));
      await tester.pump();
      expect(seen, [5]);
    });
  });

  testWidgets('ref.onDispose in a widget runs when the widget goes', (
    tester,
  ) async {
    final log = <String>[];
    await tester.pumpWidget(
      app(
        OrvoBuilder(
          builder: (context, ref) {
            if (log.isEmpty) ref.onDispose(() => log.add('gone'));
            log.add('built');
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpWidget(app(const SizedBox()));
    expect(log, ['built', 'gone']);
  });

  group('OrvoScope.onCreate', () {
    testWidgets('runs once, before the children build', (tester) async {
      var calls = 0;
      final log = <String>[];
      Widget tree() => app(
        Counter(log: log),
        onCreate: (c) {
          calls++;
          c.set(count.to(9));
        },
      );
      await tester.pumpWidget(tree());
      await tester.pumpWidget(tree());
      expect(calls, 1);
      // The first build already saw the value written in onCreate.
      expect(find.textContaining('9 from 9'), findsOneWidget);
    });

    testWidgets('a nested scope gets its subtree scope', (tester) async {
      OrvoContainer? root, nested;
      await tester.pumpWidget(
        OrvoScope(
          onCreate: (c) => root = c,
          child: OrvoScope(
            overrides: [other.overrideWithValue(1)],
            onCreate: (c) => nested = c,
            child: const SizedBox(),
          ),
        ),
      );
      expect(root, isNotNull);
      expect(nested, isNotNull);
      expect(identical(root, nested), isFalse);
      expect(nested!.read(other), 1);
      expect(root!.read(other), 0);
    });
  });

  group('ref.listen outside widgets', () {
    test('in a derived computation: an error', () {
      final c = OrvoContainer();
      addTearDown(c.dispose);
      final bad = derived((ref) {
        ref.listen(count, (_, _) {});
        return 0;
      });
      expect(() => c.read(bad), throwsStateError);
    });

    test('from an action: listens until stopped', () async {
      final c = OrvoContainer();
      addTearDown(c.dispose);
      final seen = <int>[];
      void Function()? stop;
      final start = task((ref) {
        stop = ref.listen(count, (_, next) => seen.add(next));
      });
      await c.trigger(start);
      c.set(count.to(1));
      stop!();
      c.set(count.to(2));
      expect(seen, [1]);
    });
  });

  testWidgets('INV-58: widget listeners follow the widget and call the '
      'latest callback', (tester) async {
    for (var seed = baseSeed; seed < baseSeed + propertyRuns ~/ 4; seed++) {
      final Random random = SeededRandom(seed);
      final log = <String>[];
      final steps = <String>[];
      late OrvoContainer container;
      var value = 0;
      // Model: whether the widget is mounted and listening, and the label
      // of the build that last made the call.
      var mounted = true, listening = true;
      var label = 'b0';
      final expected = <String>[];
      Future<void> pump() => tester.pumpWidget(
        OrvoScope(
          key: ValueKey(seed),
          onCreate: (c) => container = c,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: mounted
                ? BuildListener(listening: listening, log: log, label: label)
                : const SizedBox(),
          ),
        ),
      );
      await pump();
      for (var step = 0; step < 15; step++) {
        switch (random.nextInt(4)) {
          case 0:
            value++;
            steps.add('set $value');
            container.set(count.to(value));
            if (mounted && listening) expected.add('$label $value');
          case 1:
            listening = random.nextBool();
            label = 'b$step';
            steps.add('build listening=$listening label=$label');
          case 2:
            mounted = !mounted;
            if (mounted) label = 'b$step';
            steps.add(mounted ? 'mount' : 'unmount');
          default:
            steps.add('rebuild');
            label = 'b$step';
        }
        await pump();
        await tester.pump();
        expect(log, expected, reason: 'seed $seed: ${steps.join(', ')}');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });
}
