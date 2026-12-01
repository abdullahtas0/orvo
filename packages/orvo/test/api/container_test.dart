// The public definitions and container API (Phase 0.x P1), through the
// public import only.
import 'package:orvo/core.dart';
import 'package:test/test.dart';

final counter = state((ref) => 0, name: 'counter');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');
final label = derived((ref) => 'Count: ${ref.watch(counter)}', name: 'label');

void main() {
  late OrvoContainer container;
  setUp(() => container = OrvoContainer());
  tearDown(() => container.dispose());

  test('nodes are created lazily, one per definition per container', () {
    expect(container.read(doubled), 0);
    expect(
      identical(container.nodeOf(counter), container.nodeOf(counter)),
      isTrue,
    );
    final other = OrvoContainer();
    addTearDown(other.dispose);
    container.set(counter.to(5));
    expect(container.read(doubled), 10);
    expect(other.read(doubled), 0, reason: 'containers are isolated');
  });

  test('derived values update; read does not depend, watch does', () {
    var computes = 0;
    final readOnly = derived((ref) {
      computes++;
      return ref.read(counter);
    });
    expect(container.read(readOnly), 0);
    container.set(counter.to(1));
    expect(container.read(readOnly), 0, reason: 'read() records no dependency');
    expect(computes, 1);
    expect(container.read(label), 'Count: 1');
  });

  test('update writes from the current value', () {
    container
      ..update(counter, (c) => c + 1)
      ..update(counter, (c) => c + 1);
    expect(container.read(counter), 2);
  });

  test('the initial value may read other nodes once', () {
    final base = state((ref) => 10);
    final copy = state((ref) => ref.watch(base) + 1);
    expect(container.read(copy), 11);
    container.set(base.to(20));
    expect(container.read(copy), 11, reason: 'initial is computed once');
  });

  test('nodes keep their definition\'s type when a call site infers a '
      'supertype', () {
    final intState = state((ref) => 1);
    final intDerived = derived((ref) => ref.watch(intState) + 1);
    // `num total = ...` makes the call site infer watch<num>.
    final num total =
        container.read<num>(intState) + container.read<num>(intDerived);
    expect(total, 3);
    // The nodes were created as int nodes, so int reads still work.
    container.set(intState.to(5));
    expect(container.read(intDerived), 6);
  });

  group('listen', () {
    test('reports previous and next values', () {
      final seen = <(int?, int)>[];
      container.listen(doubled, (previous, next) => seen.add((previous, next)));
      container.set(counter.to(1));
      container.set(counter.to(2));
      expect(seen, [(0, 2), (2, 4)]);
    });

    test('fireImmediately reports the current value with a null previous', () {
      final seen = <(int?, int)>[];
      container.listen(
        doubled,
        (previous, next) => seen.add((previous, next)),
        fireImmediately: true,
      );
      expect(seen, [(null, 0)]);
    });

    test('the returned function stops listening', () {
      var calls = 0;
      final stop = container.listen(counter, (_, _) => calls++);
      container.set(counter.to(1));
      stop();
      container.set(counter.to(2));
      expect(calls, 1);
    });

    test('batch delivers once', () {
      final seen = <int>[];
      container.listen(doubled, (_, next) => seen.add(next));
      container.batch(() {
        container.set(counter.to(1));
        container.set(counter.to(2));
      });
      expect(seen, [4]);
    });
  });

  group('overrides', () {
    test('a state override replaces the initial value', () {
      final c = OrvoContainer(overrides: [counter.overrideWithValue(7)]);
      addTearDown(c.dispose);
      expect(c.read(doubled), 14);
    });

    test('a derived override replaces the computation', () {
      final c = OrvoContainer(
        overrides: [doubled.overrideWith((ref) => ref.watch(counter) * 100)],
      );
      addTearDown(c.dispose);
      c.set(counter.to(2));
      expect(c.read(doubled), 200);
      expect(container.read(doubled), 0, reason: 'only in that container');
    });
  });

  group('errors from the core reach the caller', () {
    test('a cycle between definitions throws OV001', () {
      late DerivedDef<int> b;
      final a = derived((ref) => ref.watch(b) + 1, name: 'a');
      b = derived((ref) => ref.watch(a) + 1, name: 'b');
      expect(
        () => container.read(a),
        throwsA(
          isA<CycleError>().having((e) => e.path, 'path', ['a', 'b', 'a']),
        ),
      );
    });

    test('writing inside a derived computation throws OV003', () {
      final bad = derived((ref) {
        ref.set(counter.to(1));
        return 0;
      }, name: 'bad');
      expect(
        () => container.read(bad),
        throwsA(isA<WriteDuringComputeError>()),
      );
    });
  });

  test('dispose stops listeners and releases nodes', () {
    var calls = 0;
    container.listen(counter, (_, _) => calls++);
    final node = container.nodeOf(counter);
    container.dispose();
    expect(node.isDisposed, isTrue);
    expect(calls, 0);
    expect(() => container.read(counter), throwsStateError);
  });
}
