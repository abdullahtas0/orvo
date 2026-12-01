// Example and end-to-end test app for orvo.
//
// Phase 0: orvo has no public API yet, so this app uses the core directly
// (lib/src). It exercises the graph, the frame-aware scheduler and the
// lifecycle binding on every platform, and grows into the dogfood app in
// Phase 0.x.
//
// Phase 0 only: the public API does not exist yet.
// ignore_for_file: implementation_imports
import 'package:material_ui/material_ui.dart';
import 'package:orvo/src/core/graph.dart';
import 'package:orvo/src/core/lifecycle.dart';
import 'package:orvo/src/flutter/frame_scheduler.dart';
import 'package:orvo/src/flutter/lifecycle_binding.dart';

void main() {
  runApp(OrvoExampleApp(store: CounterStore()));
}

/// A counter whose value is saved when the app is hidden.
final class CounterStore {
  CounterStore() {
    lifecycle.on(LifecycleTransition.hidden, () {
      saved.value = count.peek();
    });
  }

  final Graph graph = Graph(scheduler: FrameAwareScheduler());
  late final LifecycleController lifecycle = LifecycleController(graph);
  late final SourceNode<int> count = graph.source(0, label: 'count');
  late final DerivedNode<int> doubled = graph.derived(
    () => count.value * 2,
    label: 'doubled',
  );

  /// The last value saved by the hidden hook, or null.
  late final SourceNode<int?> saved = graph.source(null, label: 'saved');
}

class OrvoExampleApp extends StatelessWidget {
  const OrvoExampleApp({required this.store, super.key});

  final CounterStore store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'orvo example',
      home: CounterPage(store: store),
    );
  }
}

class CounterPage extends StatefulWidget {
  const CounterPage({required this.store, super.key});

  final CounterStore store;

  @override
  State<CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<CounterPage> {
  late final FlutterLifecycleBinding _lifecycleBinding;
  late final EffectNode _render;
  late int _count;
  late int _doubled;
  late int? _saved;
  var _ready = false;

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    _lifecycleBinding = FlutterLifecycleBinding(store.lifecycle);
    _render = store.graph.effect(() {
      final count = store.count.value;
      final doubled = store.doubled.value;
      final saved = store.saved.value;
      void apply() {
        _count = count;
        _doubled = doubled;
        _saved = saved;
      }

      _ready ? setState(apply) : apply();
    }, label: 'render');
    _ready = true;
  }

  @override
  void dispose() {
    _render.dispose();
    _lifecycleBinding.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('count: $_count', key: const Key('count')),
            Text('doubled: $_doubled', key: const Key('doubled')),
            Text('saved: ${_saved ?? '-'}', key: const Key('saved')),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('increment'),
        onPressed: () => widget.store.count.value++,
        child: const Icon(Icons.add),
      ),
    );
  }
}
