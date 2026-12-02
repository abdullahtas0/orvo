// orvo through its public API only: definitions (`state`, `derived`) read in
// an `OrvoContainer`, which is also the `Ref` every computation receives.
// The suite reads signals without a ref; `container.watch(def)` is exactly
// `ref.watch(def)` inside a computation and a plain read outside one, so it
// stands for both.
import 'package:orvo/core.dart' as orvo;
import 'package:reactivity_benchmark/reactive_framework.dart';
import 'package:reactivity_benchmark/run_framework_bench.dart';
import 'package:reactivity_benchmark/utils/create_computed.dart';
import 'package:reactivity_benchmark/utils/create_signal.dart';

final container = orvo.OrvoContainer();

final class OrvoPublic extends ReactiveFramework {
  const OrvoPublic() : super('orvo (public API)');

  @override
  Signal<T> signal<T>(T value) {
    final def = orvo.state<T>((ref) => value);
    return createSignal(
      () => container.watch(def),
      (v) => container.set(def.to(v)),
    );
  }

  @override
  Computed<T> computed<T>(T Function() fn) {
    final def = orvo.derived<T>((ref) => fn());
    return createComputed(() => container.watch(def));
  }

  /// An effect is a derived value that runs [fn], kept alive by a listener:
  /// `container.listen` is how code outside widgets reacts to changes.
  @override
  void effect(void Function() fn) {
    var runs = 0;
    final def = orvo.derived<int>((ref) {
      fn();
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
