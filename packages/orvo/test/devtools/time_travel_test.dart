// ADR-0032: time travel. Scenario tests, and a property test for INV-53:
// after travelling to write n, every recorded state has the value it had
// right after write n in the real run; travelling to now restores the
// latest values.
import 'package:orvo/core.dart';
// ignore: implementation_imports
import 'package:orvo/src/devtools/time_travel.dart';
import 'package:test/test.dart';

import '../support/property.dart';

void main() {
  test('travelling back and to now', () {
    final a = state((ref) => 0, name: 'a');
    final b = state((ref) => 'x', name: 'b');
    final sum = derived((ref) => '${ref.watch(a)}${ref.watch(b)}');
    final container = OrvoContainer();
    final travel = TimeTravel(container);
    container
      ..set(a.to(1)) // 0
      ..set(b.to('y')) // 1
      ..set(a.to(2)); // 2
    expect(travel.entries.map((e) => e.index), [0, 1, 2]);
    travel.travelTo(0);
    expect(container.read(sum), '1x');
    expect(travel.cursor, 0);
    travel.travelTo(1);
    expect(container.read(sum), '1y');
    travel.travelTo(null);
    expect(container.read(sum), '2y');
    expect(travel.cursor, isNull);
    container.dispose();
  });

  test('travelling is not recorded; a new write drops the future', () {
    final a = state((ref) => 0, name: 'a');
    final container = OrvoContainer();
    final travel = TimeTravel(container);
    container
      ..set(a.to(1))
      ..set(a.to(2))
      ..set(a.to(3));
    travel.travelTo(0);
    expect(travel.entries, hasLength(3));
    container.set(a.to(10));
    expect(travel.entries.map((e) => e.next), [1, 10]);
    expect(travel.cursor, isNull);
    container.dispose();
  });

  test('a write equal to the current value is not recorded', () {
    final a = state((ref) => 0, name: 'a');
    final container = OrvoContainer();
    final travel = TimeTravel(container);
    container
      ..set(a.to(0))
      ..update(a, (v) => v);
    expect(travel.entries, isEmpty);
    container.dispose();
  });

  test('a scope-local state travels in its scope', () {
    final item = state((ref) => 'root', name: 'item');
    final root = OrvoContainer();
    final scope = root.scope(overrides: [item.overrideWithValue('s0')]);
    final travel = TimeTravel(root);
    scope.set(item.to('s1'));
    root.set(item.to('r1'));
    travel.travelTo(0);
    expect(scope.read(item), 's1');
    expect(root.read(item), 'root');
    travel.travelTo(null);
    expect(root.read(item), 'r1');
    root.dispose();
  });

  test('older entries are dropped past the limit', () {
    final a = state((ref) => 0, name: 'a');
    final container = OrvoContainer();
    final travel = TimeTravel(container, limit: 2);
    for (var i = 1; i <= 4; i++) {
      container.set(a.to(i));
    }
    expect(travel.entries.map((e) => e.index), [2, 3]);
    travel.travelTo(2);
    expect(container.read(a), 3);
    expect(() => travel.travelTo(0), throwsArgumentError);
    container.dispose();
  });

  test('sensitive states are redacted in the history', () {
    final secret = state((ref) => 'a', name: 'secret', sensitive: true);
    final container = OrvoContainer(describeValue: (v) => '$v');
    final travel = TimeTravel(container);
    container.set(secret.to('b'));
    final json = travel.toJson(container.graph.describeValue);
    final entry = (json['entries']! as List<Object?>).single! as Map;
    expect(entry['next'], redactedValue);
    container.dispose();
  });

  property('INV-53: travelling to write n restores the values after it', (
    random,
    describe,
  ) {
    final states = [for (var i = 0; i < 4; i++) state((ref) => 0, name: 's$i')];
    final overridden = states[random.nextInt(states.length)];
    final root = OrvoContainer();
    final scope = root.scope(overrides: [overridden.overrideWithValue(-1)]);
    final travel = TimeTravel(root, limit: 1000);
    // What every state was, in each container, right after each write.
    final truth = <int, List<Object?>>{};
    List<Object?> now() => [
      for (final s in states) root.read(s),
      for (final s in states) scope.read(s),
    ];
    final steps = <String>[];
    try {
      for (var step = 0; step < 40; step++) {
        if (random.nextInt(4) == 0 && travel.entries.isNotEmpty) {
          final pick = travel.entries[random.nextInt(travel.entries.length)];
          steps.add('travel ${pick.index}');
          travel.travelTo(pick.index);
          expect(now(), truth[pick.index], reason: steps.join('\n'));
          continue;
        }
        final c = random.nextBool() ? root : scope;
        final s = states[random.nextInt(states.length)];
        final v = random.nextInt(5);
        final before = travel.entries.length;
        c.set(s.to(v));
        steps.add(
          'write ${s.name}=$v in ${identical(c, root) ? 'root' : 'scope'}',
        );
        if (travel.entries.length > before ||
            (travel.entries.isNotEmpty &&
                !truth.containsKey(travel.entries.last.index))) {
          // Writes after a travel dropped the future; drop it from truth.
          final kept = {for (final e in travel.entries) e.index};
          truth.removeWhere((k, _) => !kept.contains(k));
          truth[travel.entries.last.index] = now();
        }
      }
      travel.travelTo(null);
      if (travel.entries.isNotEmpty) {
        expect(now(), truth[travel.entries.last.index]);
      }
    } on Object {
      describe(steps.join('\n'));
      rethrow;
    } finally {
      root.dispose();
    }
  });
}
