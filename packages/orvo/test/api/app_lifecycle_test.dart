// `appLifecycle`: the normalized app lifecycle as a definition that widgets,
// derived values and listeners watch like any other (API review before
// 1.0; LifecycleController.state is internal).
import 'package:orvo/core.dart';
import 'package:test/test.dart';

void main() {
  test('appLifecycle follows the container lifecycle', () {
    final container = OrvoContainer();
    addTearDown(container.dispose);
    expect(container.read(appLifecycle), AppLifecycle.running);
    final seen = <bool>[];
    container.listen(appLifecycle, (_, next) => seen.add(next.visible));
    container.lifecycle.handle(RawLifecycleState.hidden);
    container.lifecycle.handle(RawLifecycleState.resumed);
    expect(seen, [false, true]);
  });

  test('a derived value reacts to it', () {
    final container = OrvoContainer();
    addTearDown(container.dispose);
    final pollingEnabled = derived((ref) => ref.watch(appLifecycle).visible);
    container.listen(pollingEnabled, (_, _) {});
    expect(container.read(pollingEnabled), isTrue);
    container.lifecycle.handle(RawLifecycleState.paused);
    expect(container.read(pollingEnabled), isFalse);
  });
}
