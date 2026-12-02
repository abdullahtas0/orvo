// orvo through its public API: definitions read in a container. The suite
// reads signals implicitly (no ref), so reads go through the ref of the
// computation that is running, which is what `ref.watch` is in orvo.
import 'package:orvo/core.dart' as orvo;
import 'package:reactivity_benchmark/reactive_framework.dart';
import 'package:reactivity_benchmark/run_framework_bench.dart';
import 'package:reactivity_benchmark/utils/create_computed.dart';
import 'package:reactivity_benchmark/utils/create_signal.dart';

final container = orvo.OrvoContainer();
orvo.Ref? current;

T _run<T>(orvo.Ref ref, T Function() fn) {
  final previous = current;
  current = ref;
  try {
    return fn();
  } finally {
    current = previous;
  }
}

final class OrvoPublic extends ReactiveFramework {
  const OrvoPublic() : super('orvo (public API)');

  @override
  Signal<T> signal<T>(T value) {
    final def = orvo.state<T>((ref) => value);
    return createSignal(
      () => current?.watch(def) ?? container.read(def),
      (v) => container.set(def.to(v)),
    );
  }

  @override
  Computed<T> computed<T>(T Function() fn) {
    final def = orvo.derived<T>((ref) => _run(ref, fn));
    return createComputed(() => current?.watch(def) ?? container.read(def));
  }

  @override
  void effect(void Function() fn) {
    var runs = 0;
    final def = orvo.derived<int>((ref) {
      _run(ref, fn);
      return runs++;
    });
    container.listen(def, (_, _) {});
  }

  @override
  void withBatch<T>(T Function() fn) => container.batch(fn);

  @override
  T withBuild<T>(T Function() fn) => fn();
}

void main() => runFrameworkBench(const OrvoPublic());
