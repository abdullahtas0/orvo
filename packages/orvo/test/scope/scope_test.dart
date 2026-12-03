// ADR-0031: subtree scopes. Scenario tests for INV-48 (a scope sees its
// overrides everywhere they matter) and INV-49 (what does not depend on an
// override is shared, and a scope releases only what it created).
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/query.dart';
import 'package:test/test.dart';

void main() {
  group('states', () {
    test('an overridden state is local; the root keeps its own', () {
      final item = state((ref) => 'root', name: 'item');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      expect(scope.read(item), 'scoped');
      expect(root.read(item), 'root');
      scope.set(item.to('changed'));
      expect(scope.read(item), 'changed');
      expect(root.read(item), 'root');
      root.dispose();
    });

    test('a state that is not overridden is shared, both ways', () {
      final count = state((ref) => 0, name: 'count');
      final item = state((ref) => 'root', name: 'item');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      scope.set(count.to(1));
      expect(root.read(count), 1);
      root.set(count.to(2));
      expect(scope.read(count), 2);
      root.dispose();
    });
  });

  group('computed definitions follow their dependencies', () {
    test('a derived reading an override is local to the scope', () {
      final item = state((ref) => 'root', name: 'item');
      final title = derived((ref) => 'title of ${ref.watch(item)}');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      expect(scope.read(title), 'title of scoped');
      expect(root.read(title), 'title of root');
      scope.set(item.to('other'));
      expect(scope.read(title), 'title of other');
      expect(root.read(title), 'title of root');
      root.dispose();
    });

    test('INV-49: a derived that reads no override is computed once', () {
      final item = state((ref) => 'root', name: 'item');
      final count = state((ref) => 1, name: 'count');
      var runs = 0;
      final doubled = derived((ref) {
        runs++;
        return ref.watch(count) * 2;
      }, name: 'doubled');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      expect(root.read(doubled), 2);
      expect(scope.read(doubled), 2);
      expect(runs, 1);
      root.set(count.to(5));
      expect(scope.read(doubled), 10);
      expect(root.read(doubled), 10);
      expect(runs, 2);
      root.dispose();
    });

    test('a derived read first in the scope is shared with the root', () {
      final item = state((ref) => 'root', name: 'item');
      final count = state((ref) => 1, name: 'count');
      var runs = 0;
      final doubled = derived((ref) {
        runs++;
        return ref.watch(count) * 2;
      });
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      expect(scope.read(doubled), 2);
      expect(root.read(doubled), 2);
      expect(runs, 1);
      root.dispose();
    });

    test('a shared derived that starts reading an override turns local', () {
      final item = state((ref) => 'root', name: 'item');
      final flag = state((ref) => false, name: 'flag');
      final shown = derived(
        (ref) => ref.watch(flag) ? ref.watch(item) : 'none',
        name: 'shown',
      );
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      final seen = <String?>[];
      scope.listen<String>(shown, (_, next) => seen.add(next));
      expect(scope.read(shown), 'none');
      root.set(flag.to(true));
      expect(scope.read(shown), 'scoped');
      expect(root.read(shown), 'root');
      expect(seen, ['scoped']);
      root.dispose();
    });

    test('the switch is seen when the root reads first', () {
      final item = state((ref) => 'root', name: 'item');
      final flag = state((ref) => false, name: 'flag');
      final shown = derived(
        (ref) => ref.watch(flag) ? ref.watch(item) : 'none',
        name: 'shown',
      );
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      final seen = <String?>[];
      scope.listen<String>(shown, (_, next) => seen.add(next));
      root.listen<String>(shown, (_, _) {});
      root.set(flag.to(true));
      expect(root.read(shown), 'root');
      expect(scope.read(shown), 'scoped');
      expect(seen, ['scoped']);
      root.dispose();
    });

    test('a listener hears the switch when the shared value is the same', () {
      // Found by the property test: the stand-in turned local while it was
      // validating, and the root's value did not change.
      final item = state((ref) => 'same', name: 'item');
      final flag = state((ref) => false, name: 'flag');
      final shown = derived(
        (ref) => ref.watch(flag) ? ref.watch(item) : 'same',
        name: 'shown',
      );
      final wrapped = derived((ref) => '[${ref.watch(shown)}]');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      final seen = <String?>[];
      scope.listen<String>(wrapped, (_, next) => seen.add(next));
      root.set(flag.to(true));
      expect(seen, ['[scoped]']);
      expect(root.read(wrapped), '[same]');
      root.dispose();
    });

    test('an override reached through a node computed earlier', () {
      final item = state((ref) => 'root', name: 'item');
      final flag = state((ref) => false, name: 'flag');
      final upper = derived((ref) => ref.watch(item).toUpperCase());
      final shown = derived((ref) => ref.watch(flag) ? ref.watch(upper) : '-');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      // The root computes upper, which reads item, before the scope looks.
      expect(root.read(upper), 'ROOT');
      expect(scope.read(shown), '-');
      root.set(flag.to(true));
      expect(scope.read(shown), 'SCOPED');
      expect(root.read(shown), 'ROOT');
      root.dispose();
    });

    test('an error passes through a shared derived', () {
      final item = state((ref) => 'root');
      final fails = state((ref) => false);
      final risky = derived((ref) {
        if (ref.watch(fails)) throw StateError('boom');
        return 1;
      });
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      expect(scope.read(risky), 1);
      root.set(fails.to(true));
      expect(() => scope.read(risky), throwsStateError);
      root.set(fails.to(false));
      expect(scope.read(risky), 1);
      root.dispose();
    });
  });

  group('a definition with no value outside its scope', () {
    // The usual pattern: the initial value throws, every scope that uses
    // it overrides it.
    final current = state<String>(
      (ref) => throw StateError('set by the scope'),
      name: 'current',
    );

    test('a derived reading it is local, though the root has no node', () {
      final title = derived((ref) => 'title of ${ref.watch(current)}');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [current.overrideWithValue('a')]);
      expect(scope.read(title), 'title of a');
      expect(() => root.read(title), throwsStateError);
      root.dispose();
    });

    test('also when the root tried first', () {
      final title = derived((ref) => 'title of ${ref.watch(current)}');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [current.overrideWithValue('a')]);
      expect(() => root.read(title), throwsStateError);
      expect(scope.read(title), 'title of a');
      root.dispose();
    });

    test('an async definition reading it', () async {
      final loaded = asyncDerived(
        (ref) async => 'loaded ${ref.watch(current)}',
      );
      final root = OrvoContainer();
      final scope = root.scope(overrides: [current.overrideWithValue('a')]);
      expect(await scope.read(loaded.future), 'loaded a');
      root.dispose();
    });

    test('a shared derived that starts reading it', () {
      final flag = state((ref) => false);
      final shown = derived(
        (ref) => ref.watch(flag) ? ref.watch(current) : '-',
      );
      final root = OrvoContainer();
      final scope = root.scope(overrides: [current.overrideWithValue('a')]);
      final seen = <String?>[];
      scope.listen<String>(shown, (_, next) => seen.add(next));
      root.set(flag.to(true));
      expect(seen, ['a']);
      expect(() => root.read(shown), throwsStateError);
      root.dispose();
    });
  });

  group('async', () {
    test('an async definition reading an override loads in the scope', () {
      FakeAsync().run((async) {
        final userId = state((ref) => 1, name: 'userId');
        final calls = <int>[];
        final user = asyncDerived((ref) async {
          final id = ref.watch(userId);
          calls.add(id);
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return 'user $id';
        }, name: 'user');
        final root = OrvoContainer();
        final scope = root.scope(overrides: [userId.overrideWithValue(2)]);
        scope.listen<AsyncValue<String>>(user, (_, _) {});
        root.listen<AsyncValue<String>>(user, (_, _) {});
        async.elapse(const Duration(milliseconds: 20));
        expect(scope.read(user).valueOrNull, 'user 2');
        expect(root.read(user).valueOrNull, 'user 1');
        root.dispose();
        async.flushMicrotasks();
      });
    });

    test('INV-49: a query that reads no override is fetched once', () {
      FakeAsync().run((async) {
        final userId = state((ref) => 1, name: 'userId');
        var fetches = 0;
        final countries = query((ref) async {
          fetches++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return ['tr', 'de'];
        }, name: 'countries');
        final root = OrvoContainer(retry: RetryPolicy.none);
        final scope = root.scope(overrides: [userId.overrideWithValue(2)]);
        scope.listen<AsyncValue<List<String>>>(countries, (_, _) {});
        root.listen<AsyncValue<List<String>>>(countries, (_, _) {});
        async.elapse(const Duration(milliseconds: 20));
        expect(fetches, 1);
        expect(scope.read(countries).valueOrNull, ['tr', 'de']);
        // Invalidating from the scope reloads the one shared query.
        scope.invalidate(countries);
        async.elapse(const Duration(milliseconds: 20));
        expect(fetches, 2);
        root.dispose();
        async.flushMicrotasks();
      });
    });

    test('an async definition that reads an override after an await', () {
      FakeAsync().run((async) {
        final userId = state((ref) => 1, name: 'userId');
        final greeting = asyncDerived((ref) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return 'hello ${ref.watch(userId)}';
        }, name: 'greeting');
        final root = OrvoContainer();
        final scope = root.scope(overrides: [userId.overrideWithValue(2)]);
        scope.listen<AsyncValue<String>>(greeting, (_, _) {});
        async.elapse(const Duration(milliseconds: 50));
        expect(scope.read(greeting).valueOrNull, 'hello 2');
        expect(root.read(greeting).valueOrNull, 'hello 1');
        root.dispose();
        async.flushMicrotasks();
      });
    });

    test('deciding where a node lives runs no scheduled async work', () async {
      // The scope reads the root's node to decide; catching up there would
      // run the scheduled reader, which reads the node being created.
      final item = state((ref) => 'root');
      final flag = state((ref) => false);
      final shared = derived((ref) => 'shared');
      final reader = asyncDerived((ref) async {
        final i = ref.watch(item);
        return ref.watch(flag) ? '$i ${ref.watch(shared)}' : i;
      });
      final root = OrvoContainer(scheduler: const MicrotaskScheduler());
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      scope.listen<AsyncValue<String>>(reader, (_, _) {});
      root.read(shared);
      await Future<void>.delayed(Duration.zero);
      root.set(flag.to(true));
      expect(scope.read(shared), 'shared');
      await Future<void>.delayed(Duration.zero);
      expect(scope.read(reader).valueOrNull, 'scoped shared');
      root.dispose();
    });

    test('awaiting .future in a scope sees the scope', () async {
      final userId = state((ref) => 1);
      final user = asyncDerived((ref) async => 'user ${ref.watch(userId)}');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [userId.overrideWithValue(2)]);
      expect(await scope.read(user.future), 'user 2');
      expect(await root.read(user.future), 'user 1');
      root.dispose();
    });
  });

  group('families', () {
    test('a family overridden in the scope', () {
      final label = family((int id) => state((ref) => 'root $id'));
      final root = OrvoContainer();
      final scope = root.scope(
        overrides: [label.overrideWith((id) => state((ref) => 'scoped $id'))],
      );
      expect(scope.read(label(1)), 'scoped 1');
      expect(root.read(label(1)), 'root 1');
      root.dispose();
    });

    test('a keyed derived reading an override is local per key', () {
      final prefix = state((ref) => 'root');
      final label = family(
        (int id) => derived((ref) => '${ref.watch(prefix)} $id'),
      );
      final root = OrvoContainer();
      final scope = root.scope(overrides: [prefix.overrideWithValue('scoped')]);
      expect(scope.read(label(1)), 'scoped 1');
      expect(root.read(label(1)), 'root 1');
      root.dispose();
    });
  });

  group('actions', () {
    test(
      'reads go through the scope that runs it; the state is shared',
      () async {
        final item = state((ref) => 'root', name: 'item');
        final saved = <String>[];
        final save = action((ref, String suffix) {
          saved.add('${ref.read(item)}$suffix');
          return saved.length;
        }, name: 'save');
        final root = OrvoContainer();
        final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
        expect(await scope.run(save, '!'), 1);
        expect(root.read(save).valueOrNull, 1);
        expect(await root.run(save, '?'), 2);
        expect(saved, ['scoped!', 'root?']);
        root.dispose();
      },
    );

    test('writes inside it go to the scope that runs it', () async {
      final item = state((ref) => 'root');
      final rename = action((ref, String name) => ref.set(item.to(name)));
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      await scope.run(rename, 'renamed');
      expect(scope.read(item), 'renamed');
      expect(root.read(item), 'root');
      root.dispose();
    });
  });

  group('nesting', () {
    test('three levels, each with its own override', () {
      final a = state((ref) => 'a0', name: 'a');
      final b = state((ref) => 'b0', name: 'b');
      final both = derived((ref) => '${ref.watch(a)}${ref.watch(b)}');
      final root = OrvoContainer();
      final middle = root.scope(overrides: [a.overrideWithValue('a1')]);
      final inner = middle.scope(overrides: [b.overrideWithValue('b2')]);
      expect(inner.read(both), 'a1b2');
      expect(middle.read(both), 'a1b0');
      expect(root.read(both), 'a0b0');
      middle.set(a.to('a3'));
      expect(inner.read(both), 'a3b2');
      expect(root.read(both), 'a0b0');
      root.dispose();
    });

    test('an inner scope sees what the middle scope made local', () {
      final a = state((ref) => 'a0', name: 'a');
      final b = state((ref) => 'b0', name: 'b');
      final flag = state((ref) => false, name: 'flag');
      final shown = derived(
        (ref) => ref.watch(flag) ? '${ref.watch(a)}${ref.watch(b)}' : '-',
      );
      final root = OrvoContainer();
      final middle = root.scope(overrides: [a.overrideWithValue('a1')]);
      final inner = middle.scope(overrides: [b.overrideWithValue('b2')]);
      expect(inner.read(shown), '-');
      expect(middle.read(shown), '-');
      root.set(flag.to(true));
      expect(inner.read(shown), 'a1b2');
      expect(middle.read(shown), 'a1b0');
      expect(root.read(shown), 'a0b0');
      root.dispose();
    });
  });

  group('INV-49: disposing a scope', () {
    test('releases only what the scope created', () {
      final item = state((ref) => 'root');
      final count = state((ref) => 1);
      final doubled = derived((ref) => ref.watch(count) * 2);
      final title = derived((ref) => ref.watch(item));
      final root = OrvoContainer();
      expect(root.read(doubled), 2);
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      expect(scope.read(doubled), 2);
      expect(scope.read(title), 'scoped');
      scope.dispose();
      expect(root.read(doubled), 2);
      root.set(count.to(2));
      expect(root.read(doubled), 4);
      expect(() => scope.read(title), throwsStateError);
      root.dispose();
    });

    test('a keyed node only the scope watched is released in the root', () {
      FakeAsync().run((async) {
        final item = state((ref) => 'root');
        var created = 0;
        final row = family((int id) {
          return derived((ref) {
            created++;
            return id;
          });
        });
        final root = OrvoContainer();
        final scope = root.scope(overrides: [item.overrideWithValue('x')]);
        final stop = scope.listen<int>(row(1), (_, _) {});
        async.flushTimers();
        expect(created, 1);
        stop();
        scope.dispose();
        async.flushTimers();
        // Released in the root: reading it again creates it again.
        root.read(row(1));
        expect(created, 2);
        root.dispose();
      });
    });

    test('the root disposes its scopes', () {
      final item = state((ref) => 'root');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('scoped')]);
      root.dispose();
      expect(() => scope.read(item), throwsStateError);
    });
  });

  group('updating overrides', () {
    test('a new value reaches the local state and what reads it', () {
      final item = state((ref) => 'root');
      final title = derived((ref) => 'title of ${ref.watch(item)}');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('one')]);
      final seen = <String?>[];
      scope.listen<String>(title, (_, next) => seen.add(next));
      scope.updateOverrides([item.overrideWithValue('two')]);
      expect(scope.read(title), 'title of two');
      expect(seen, ['title of two']);
      // The same value again is not a write.
      scope.set(item.to('local'));
      scope.updateOverrides([item.overrideWithValue('two')]);
      expect(scope.read(item), 'local');
      root.dispose();
    });

    test('a derived value override', () {
      final item = derived((ref) => 'root');
      final title = derived((ref) => 'title of ${ref.watch(item)}');
      final root = OrvoContainer();
      final scope = root.scope(overrides: [item.overrideWithValue('one')]);
      expect(scope.read(title), 'title of one');
      scope.updateOverrides([item.overrideWithValue('two')]);
      expect(scope.read(title), 'title of two');
      root.dispose();
    });

    test('the overridden definitions cannot change', () {
      final a = state((ref) => 0);
      final b = state((ref) => 0);
      final root = OrvoContainer();
      final scope = root.scope(overrides: [a.overrideWithValue(1)]);
      expect(
        () => scope.updateOverrides([b.overrideWithValue(1)]),
        throwsArgumentError,
      );
      root.dispose();
    });
  });
}
