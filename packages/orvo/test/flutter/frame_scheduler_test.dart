// FrameAwareScheduler in real widget trees (ADR-0007, INV-10..13).
@Tags(['flutter'])
library;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/scheduler.dart';
import 'package:orvo/src/flutter/frame_scheduler.dart';

/// Shows a source's value; an effect calls setState when it changes.
class _Reader extends StatefulWidget {
  const _Reader(this.graph, this.source, {this.onRun});

  final Graph graph;
  final SourceNode<int> source;
  final VoidCallback? onRun;

  @override
  State<_Reader> createState() => _ReaderState();
}

class _ReaderState extends State<_Reader> {
  late EffectNode _effect;
  late int _shown;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _effect = widget.graph.effect(() {
      final value = widget.source.value;
      widget.onRun?.call();
      if (_ready) {
        setState(() => _shown = value);
      } else {
        _shown = value;
      }
    });
    _ready = true;
  }

  @override
  void dispose() {
    _effect.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text('$_shown');
}

/// Writes [value] into [source] while it builds.
class _WriteDuringBuild extends StatelessWidget {
  const _WriteDuringBuild(this.source, this.value);

  final SourceNode<int> source;
  final int value;

  @override
  Widget build(BuildContext context) {
    source.value = value;
    return const SizedBox();
  }
}

Widget _app(List<Widget> children) => Directionality(
  textDirection: TextDirection.ltr,
  child: Column(children: children),
);

void main() {
  group('INV-10: writes during build', () {
    testWidgets('are deferred to the end of the frame with '
        'FrameAwareScheduler', (tester) async {
      final graph = Graph(scheduler: FrameAwareScheduler());
      final source = graph.source(0);

      await tester.pumpWidget(
        _app([_Reader(graph, source), _WriteDuringBuild(source, 42)]),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('0'), findsOneWidget, reason: 'not yet applied');

      await tester.pump();
      expect(find.text('42'), findsOneWidget);
    });

    testWidgets('throw "setState() called during build" with SyncScheduler, '
        'which is why Flutter apps must not use it', (tester) async {
      final graph = Graph();
      final source = graph.source(0);

      // Collect every reported error; the first one is the violation, the
      // rest are consequences of the failed build.
      final errors = <FlutterErrorDetails>[];
      final previousOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await tester.pumpWidget(
          _app([_Reader(graph, source), _WriteDuringBuild(source, 42)]),
        );
      } finally {
        FlutterError.onError = previousOnError;
      }
      expect(errors, isNotEmpty);
      expect(
        errors.first.exceptionAsString(),
        contains('setState() or markNeedsBuild() called during build'),
      );
    });
  });

  testWidgets('INV-11: writes from an event are flushed once, in a '
      'microtask, before the next frame', (tester) async {
    final graph = Graph(scheduler: FrameAwareScheduler());
    final source = graph.source(0);
    var runs = 0;
    await tester.pumpWidget(
      _app([_Reader(graph, source, onRun: () => runs++)]),
    );
    expect(runs, 1);

    // Outside a frame (idle phase), like a tap handler.
    expect(SchedulerBinding.instance.schedulerPhase, SchedulerPhase.idle);
    source.value = 1;
    source.value = 2;
    source.value = 3;
    expect(runs, 1, reason: 'deferred to a microtask');

    // flutter_test's pump() only builds a frame if one was already scheduled
    // and flushes microtasks at the end (flutter_test binding.dart pump). The
    // writes scheduled no frame, so this pump runs the flush, whose setState
    // schedules the frame that the next pump builds.
    await tester.pump();
    expect(runs, 2);
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('writes in a post-frame callback are flushed in a microtask', (
    tester,
  ) async {
    final graph = Graph(scheduler: FrameAwareScheduler());
    final source = graph.source(0);
    await tester.pumpWidget(_app([_Reader(graph, source)]));

    SchedulerPhase? phaseDuringWrite;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      phaseDuringWrite = SchedulerBinding.instance.schedulerPhase;
      source.value = 7;
    });
    // A post-frame callback only runs when a frame runs.
    SchedulerBinding.instance.scheduleFrame();
    await tester.pump(); // Frame: the callback writes; the flush follows.
    expect(phaseDuringWrite, SchedulerPhase.postFrameCallbacks);
    await tester.pump(); // Builds the frame the effect's setState requested.
    expect(tester.takeException(), isNull);
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('INV-12/13: an effect error is reported through FlutterError '
      'and later writes still flush', (tester) async {
    final graph = Graph(scheduler: FrameAwareScheduler());
    final source = graph.source(0);
    graph.effect(() {
      if (source.value == 1) throw StateError('boom');
    });
    await tester.pumpWidget(_app([_Reader(graph, source)]));

    source.value = 1;
    await tester.pump();
    final error = tester.takeException();
    expect(error, isA<StateError>());

    source.value = 2;
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('2'), findsOneWidget);
  });

  test('uses the given binding', () {
    expect(
      FrameAwareScheduler(binding: SchedulerBinding.instance),
      isA<FlushScheduler>(),
    );
  });
}
