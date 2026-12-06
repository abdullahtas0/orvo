// ADR-0043: select. Scenario tests, and a property test for INV-63: a
// watcher of a selection reruns exactly when the selected part changes, and
// always sees the selection of the current value.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

import '../support/property.dart';

/// A generated class without `==`, like an API model.
final class Me {
  Me(this.id, this.name);
  final String id;
  final String name;
}

void main() {
  test('reruns only when the selected part changes', () {
    final me = state<Me?>((ref) => Me('1', 'Ada'));
    var runs = 0;
    final owner = derived((ref) {
      runs++;
      return ref.watch(me.select((m) => m?.id));
    });
    final c = OrvoContainer();
    c.listen(owner, (_, _) {});
    expect(c.read(owner), '1');
    c.set(me.to(Me('1', 'Ada Lovelace'))); // a new object, same id
    expect(runs, 1);
    c.set(me.to(Me('2', 'Grace')));
    expect(c.read(owner), '2');
    expect(runs, 2);
    c.set(me.to(null));
    expect(c.read(owner), isNull);
    expect(runs, 3);
    c.dispose();
  });

  test('a query reloads only when the account changes', () {
    FakeAsync().run((async) {
      final me = state((ref) => Me('1', 'Ada'));
      final requests = <String>[];
      final sessions = query((ref) async {
        final owner = ref.watch(me.select((m) => m.id));
        requests.add(owner);
        return 'sessions of $owner';
      });
      final c = OrvoContainer(retry: RetryPolicy.none);
      c.listen(sessions, (_, _) {});
      async.flushMicrotasks();
      c.set(me.to(Me('1', 'renamed')));
      async.flushMicrotasks();
      c.set(me.to(Me('2', 'Grace')));
      async.flushMicrotasks();
      expect(requests, ['1', '2']);
      c.dispose();
    });
  });

  test('in a widget-like watcher: listen to a selection', () {
    final me = state((ref) => Me('1', 'Ada'));
    final c = OrvoContainer();
    final names = <String>[];
    c.listen(me.select((m) => m.name), (_, next) => names.add(next));
    c
      ..set(me.to(Me('2', 'Ada')))
      ..set(me.to(Me('2', 'Grace')));
    expect(names, ['Grace']);
    c.dispose();
  });

  group('selector identity (issue #55)', () {
    ({int id, int other}) initial(Ref ref) => (id: 1, other: 0);

    test('INV-63: a tear-off keeps one selection across unrelated reruns', () {
      final source = state<({int id, int other})>(initial);
      final bump = state((ref) => 0);
      var calls = 0;
      int pick(({int id, int other}) v) {
        calls++;
        return v.id;
      }

      final reader = derived<int>((ref) {
        ref.watch(bump);
        return ref.watch(source.select(pick));
      });
      final c = OrvoContainer();
      c.listen(reader, (_, _) {});
      for (var i = 1; i <= 3; i++) {
        c.set(bump.to(i));
        expect(c.read(reader), 1);
      }
      expect(calls, 1);
      c.dispose();
    });

    test('INV-63: an inline selector is a new selection on every rerun, '
        'and still correct', () {
      final source = state<({int id, int other})>(initial);
      final bump = state((ref) => 0);
      var calls = 0;
      final reader = derived<int>((ref) {
        ref.watch(bump);
        return ref.watch(
          source.select((v) {
            calls++;
            return v.id;
          }),
        );
      });
      final c = OrvoContainer();
      c.listen(reader, (_, _) {});
      for (var i = 1; i <= 3; i++) {
        c.set(bump.to(i));
        expect(c.read(reader), 1);
      }
      expect(calls, 4);
      c.dispose();
    });
  });

  test('a record of several fields; custom equality', () {
    final me = state((ref) => Me('1', 'Ada'));
    var runs = 0;
    final reader = derived((ref) {
      runs++;
      return ref.watch(me.select((m) => (m.id, m.name.length)));
    });
    final caseless = derived(
      (ref) => ref.watch(
        me.select(
          (m) => m.name,
          equals: (a, b) => a.toLowerCase() == b.toLowerCase(),
        ),
      ),
    );
    final c = OrvoContainer();
    c
      ..listen(reader, (_, _) {})
      ..listen(caseless, (_, _) {});
    c.set(me.to(Me('1', 'Bob'))); // same id, same length
    expect(runs, 1);
    c.set(me.to(Me('1', 'BOB')));
    expect(c.read(caseless), 'Bob');
    c.dispose();
  });

  test('of a family key, and of an async value', () {
    FakeAsync().run((async) {
      final user = family((int id) => state((ref) => Me('$id', 'user $id')));
      final profile = asyncDerived((ref) async => Me('9', 'Nine'));
      final c = OrvoContainer();
      expect(c.read(user(3).select((m) => m.name)), 'user 3');
      final id = profile.select((v) => v.valueOrNull?.id);
      c.listen(id, (_, _) {});
      expect(c.read(id), isNull);
      async.flushMicrotasks();
      expect(c.read(id), '9');
      c.dispose();
    });
  });

  test('selections nobody watches are released', () {
    FakeAsync().run((async) {
      final me = state((ref) => Me('1', 'Ada'));
      var computes = 0;
      final c = OrvoContainer();
      String pick(Me m) {
        computes++;
        return m.id;
      }

      // The same tear-off is the same selection.
      c.listen(me.select(pick), (_, _) {});
      c.read(me.select(pick));
      expect(computes, 1);
      async.elapse(Duration.zero);
      c.dispose();
    });
  });

  test('a scope that overrides the source selects from its value', () {
    final me = state((ref) => Me('1', 'Ada'));
    final c = OrvoContainer();
    final scope = c.scope(overrides: [me.overrideWithValue(Me('7', 'Seven'))]);
    final id = derived((ref) => ref.watch(me.select((m) => m.id)));
    expect(c.read(id), '1');
    expect(scope.read(id), '7');
    c.dispose();
  });

  property('INV-63: a selection reruns its watcher exactly when the '
      'selected part changes', (random, describe) {
    final source = state((ref) => (a: 0, b: 0));
    var runs = 0;
    final watcher = derived((ref) {
      runs++;
      return ref.watch(source.select((v) => v.a));
    });
    final c = OrvoContainer();
    c.listen(watcher, (_, _) {});
    var expectedRuns = 1;
    var current = (a: 0, b: 0);
    final steps = <String>[];
    for (var step = 0; step < 40; step++) {
      final next = random.nextBool()
          ? (a: random.nextInt(3), b: current.b)
          : (a: current.a, b: random.nextInt(100));
      steps.add('$next');
      if (next.a != current.a) expectedRuns++;
      current = next;
      c.set(source.to(next));
      describe(steps.join(', '));
      expect(c.read(watcher), current.a);
      expect(runs, expectedRuns);
    }
    c.dispose();
  });

  test('a selection made in a computation is the one of its run', () async {
    // The selector captures a variable; a rerun with a new value selects
    // with it.
    final key = state((ref) => 'a');
    final data = state((ref) => {'a': 1, 'b': 2});
    final picked = derived((ref) {
      final k = ref.watch(key);
      return ref.watch(data.select((m) => m[k]));
    });
    final c = OrvoContainer();
    c.listen(picked, (_, _) {});
    expect(c.read(picked), 1);
    c.set(key.to('b'));
    expect(c.read(picked), 2);
    c.dispose();
    await Future<void>.delayed(Duration.zero);
  });
}
