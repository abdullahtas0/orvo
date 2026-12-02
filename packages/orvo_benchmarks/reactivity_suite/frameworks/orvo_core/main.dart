// orvo's reactive core (the graph the public API is built on), for
// comparison with the public API adapter.
import 'package:orvo/src/core/graph.dart' as orvo;
import 'package:reactivity_benchmark/reactive_framework.dart';
import 'package:reactivity_benchmark/run_framework_bench.dart';
import 'package:reactivity_benchmark/utils/create_computed.dart';
import 'package:reactivity_benchmark/utils/create_signal.dart';

final graph = orvo.Graph();

final class OrvoCore extends ReactiveFramework {
  const OrvoCore() : super('orvo (core graph)');

  @override
  Signal<T> signal<T>(T value) {
    final s = graph.source<T>(value);
    return createSignal(() => s.value, (v) => s.value = v);
  }

  @override
  Computed<T> computed<T>(T Function() fn) {
    final c = graph.derived<T>(fn);
    return createComputed(() => c.value);
  }

  @override
  void effect(void Function() fn) => graph.effect(fn);

  @override
  void withBatch<T>(T Function() fn) => graph.batch(fn);

  @override
  T withBuild<T>(T Function() fn) => fn();
}

void main() => runFrameworkBench(const OrvoCore());
