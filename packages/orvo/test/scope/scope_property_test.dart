// ADR-0031, property-based: random definitions with dynamic dependencies
// (conditional reads, errors, a family), a random tree of scopes up to three
// levels deep with random overrides, and random steps: writes from any
// container, reads, listeners coming and going, scopes created and
// disposed, value overrides updated.
//
// Oracle (INV-48): for every live container, a fresh independent container
// whose overrides are the scope chain's, with every state set to the value
// the scope sees (its own override or the nearest ancestor's). Every value
// read, and the last value every listener heard, must match it.
// INV-49: a computed definition that depends on no override is computed
// once for all containers; disposing a scope leaves its ancestors intact.
import 'dart:math';

import 'package:orvo/core.dart';
import 'package:test/test.dart';

import '../support/property.dart';

/// The definitions of one run.
final class _Defs {
  _Defs(Random random) {
    const stateCount = 4;
    for (var i = 0; i < stateCount; i++) {
      states.add(state((ref) => i, name: 's$i'));
    }
    // No value outside a scope that overrides it.
    states.add(state((ref) => throw StateError('sx is scoped'), name: 'sx'));
    final all = <NodeDef<int>>[...states];
    final derivedCount = 3 + random.nextInt(5);
    for (var i = 0; i < derivedCount; i++) {
      final pool = List.of(all);
      final condition = pool[random.nextInt(pool.length)];
      final whenEven = pool[random.nextInt(pool.length)];
      final whenOdd = pool[random.nextInt(pool.length)];
      final extra = pool[random.nextInt(pool.length)];
      final fails = random.nextInt(4) == 0;
      final def = derived<int>((ref) {
        final int c = ref.watch(condition);
        final int v = c.isEven ? ref.watch(whenEven) : ref.watch(whenOdd);
        final int e = ref.watch(extra);
        if (fails && c % 5 == 3) throw StateError('d$i fails');
        return v + e + i;
      }, name: 'd$i');
      derivedDefs.add(def);
      all.add(def);
    }
    final source = all[random.nextInt(all.length)];
    keyed = family(
      (int key) => derived<int>((ref) => ref.watch(source) * 10 + key),
    );
    readable = [...all, for (var k = 0; k < 3; k++) keyed(k)];
    for (var k = 0; k < 3; k++) {
      names[keyed(k)] = 'keyed($k)';
    }
    keyedSource = source.name!;
  }

  final Map<NodeDef<int>, String> names = Map.identity();
  late final String keyedSource;

  String nameOf(Object def) => def is Family
      ? 'keyed'
      : names[def] ?? (def as NodeDef<Object?>).name ?? '$def';

  final List<StateDef<int>> states = [];
  final List<DerivedDef<int>> derivedDefs = [];
  late final Family<int, DerivedDef<int>> keyed;
  late final List<NodeDef<int>> readable;
}

/// A container in the tree and what the model knows about it.
final class _Scope {
  _Scope(this.container, this.parent, this.overrides);

  final OrvoContainer container;
  final _Scope? parent;

  /// What this scope overrides: a state or derived and its value, or the
  /// family (with a null value).
  final Map<Object, int?> overrides;
  final List<_Scope> children = [];

  /// The model's state values for the states this container owns.
  final Map<StateDef<int>, int> owned = {};

  /// Listeners in this container: the definition and the last value heard
  /// (an error is recorded as null).
  final List<(NodeDef<int>, List<int?>, void Function())> listeners = [];

  bool owns(StateDef<int> def) => parent == null || overrides.containsKey(def);

  _Scope ownerOf(StateDef<int> def) => owns(def) ? this : parent!.ownerOf(def);

  /// The nearest override of [key] in this scope's chain.
  (bool, int?) overrideOf(Object key) {
    for (_Scope? s = this; s != null; s = s.parent) {
      if (s.overrides.containsKey(key)) return (true, s.overrides[key]);
    }
    return (false, null);
  }

  Iterable<_Scope> get tree sync* {
    yield this;
    for (final c in children) {
      yield* c.tree;
    }
  }
}

int? _readOrNull(OrvoContainer c, NodeDef<int> def) {
  try {
    return c.read(def);
  } on StateError {
    return null;
  }
}

void main() {
  property('INV-48/49: every scope sees what an independent container sees', (
    random,
    describe,
  ) {
    final defs = _Defs(random);
    final steps = <String>[];

    Map<Object, int?> randomOverrides() {
      final overrides = <Object, int?>{};
      final count = 1 + random.nextInt(2);
      for (var i = 0; i < count; i++) {
        switch (random.nextInt(5)) {
          case 0 || 1 || 2:
            overrides[defs.states[random.nextInt(defs.states.length)]] =
                100 + random.nextInt(50);
          case 3:
            overrides[defs.derivedDefs[random.nextInt(
                  defs.derivedDefs.length,
                )]] =
                200 + random.nextInt(50);
          default:
            overrides[defs.keyed] = null;
        }
      }
      return overrides;
    }

    List<Override> toOverrides(Map<Object, int?> overrides) => [
      for (final MapEntry(:key, :value) in overrides.entries)
        switch (key) {
          final StateDef<int> s => s.overrideWithValue(value!),
          final DerivedDef<int> d => d.overrideWithValue(value!),
          _ => defs.keyed.overrideWith((k) => derived<int>((ref) => -1000 - k)),
        },
    ];

    final root = _Scope(OrvoContainer(), null, const {});
    for (final s in defs.states) {
      if (s.name != 'sx') root.owned[s] = root.container.read(s);
    }

    int depth(_Scope s) => s.parent == null ? 0 : 1 + depth(s.parent!);

    _Scope addScope(_Scope parent) {
      final overrides = randomOverrides();
      final scope = _Scope(
        parent.container.scope(overrides: toOverrides(overrides)),
        parent,
        overrides,
      );
      for (final MapEntry(:key, :value) in overrides.entries) {
        if (key is StateDef<int>) scope.owned[key] = value!;
      }
      parent.children.add(scope);
      steps.add(
        'scope under depth ${depth(parent)}: '
        '${overrides.entries.map((e) => '${defs.nameOf(e.key)}=${e.value}').join(', ')}',
      );
      return scope;
    }

    /// The value [def] must have in [scope]: computed by a fresh container.
    int? expected(_Scope scope, NodeDef<int> def) {
      final oracle = OrvoContainer(
        overrides: [
          for (final s in defs.states)
            if (scope.ownerOf(s).owned[s] case final v?) s.overrideWithValue(v),
          for (final d in defs.derivedDefs)
            if (scope.overrideOf(d) case (true, final v))
              d.overrideWithValue(v!),
          if (scope.overrideOf(defs.keyed).$1)
            defs.keyed.overrideWith((k) => derived<int>((ref) => -1000 - k)),
        ],
      );
      try {
        return _readOrNull(oracle, def);
      } finally {
        oracle.dispose();
      }
    }

    void check(String when) {
      for (final scope in root.tree) {
        for (final def in defs.readable) {
          final want = expected(scope, def);
          final got = _readOrNull(scope.container, def);
          if (got != want) {
            throw StateError(
              '$when: ${defs.nameOf(def)} in scope at depth ${depth(scope)} '
              '(${scope.overrides.keys.map((k) => k is NodeDef ? k.name : 'keyed').toList()}) '
              'is $got, expected $want',
            );
          }
        }
        for (final (def, heard, _) in scope.listeners) {
          final want = expected(scope, def);
          if (heard.last != want) {
            throw StateError(
              '$when: a listener of ${defs.nameOf(def)} at depth '
              '${depth(scope)} last heard ${heard.last}, expected $want',
            );
          }
        }
      }
    }

    void disposeScope(_Scope scope) {
      scope.container.dispose();
      scope.parent!.children.remove(scope);
    }

    try {
      steps.add('keyed reads ${defs.keyedSource}');
      addScope(root);
      for (var step = 0; step < 30; step++) {
        final scopes = root.tree.toList();
        final scope = scopes[random.nextInt(scopes.length)];
        switch (random.nextInt(9)) {
          case 0 || 1 || 2:
            final s = defs.states[random.nextInt(defs.states.length)];
            if (scope.ownerOf(s).owned[s] == null) {
              steps.add('nothing');
              break;
            }
            final value = random.nextInt(20);
            steps.add('write ${s.name}=$value at depth ${depth(scope)}');
            scope.container.set(s.to(value));
            scope.ownerOf(s).owned[s] = value;
          case 3 || 4:
            final def = defs.readable[random.nextInt(defs.readable.length)];
            steps.add('listen ${defs.nameOf(def)} at depth ${depth(scope)}');
            // Through a definition that turns an error into null: a
            // listener of a failing node would throw.
            final safe = derived<int?>((ref) {
              try {
                return ref.watch(def);
              } on StateError {
                return null;
              }
            });
            final heard = <int?>[scope.container.read(safe)];
            final stop = scope.container.listen<int?>(
              safe,
              (_, next) => heard.add(next),
            );
            scope.listeners.add((def, heard, stop));
          case 5 when scope.listeners.isNotEmpty:
            final i = random.nextInt(scope.listeners.length);
            steps.add('unlisten at depth ${depth(scope)}');
            scope.listeners.removeAt(i).$3();
          case 6 when depth(scope) < 2:
            addScope(scope);
          case 7 when scope.parent != null && scope.children.isEmpty:
            steps.add('dispose scope at depth ${depth(scope)}');
            disposeScope(scope);
          case 8 when scope.parent != null:
            final changed = {
              for (final MapEntry(:key, :value) in scope.overrides.entries)
                key: value == null ? null : 300 + random.nextInt(20),
            };
            steps.add('update overrides at depth ${depth(scope)}');
            scope.container.updateOverrides(toOverrides(changed));
            // Only values that changed are applied; a local state written
            // since keeps its value unless its override value changed.
            for (final MapEntry(:key, :value) in changed.entries) {
              if (value == null || value == scope.overrides[key]) continue;
              if (key is StateDef<int>) scope.owned[key] = value;
            }
            scope.overrides
              ..clear()
              ..addAll(changed);
          default:
            steps.add('read');
        }
        check('after ${steps.last}');
      }
    } on Object catch (e) {
      describe(steps.join('\n'));
      throw StateError('$e');
    } finally {
      root.container.dispose();
    }
  });

  property('INV-49: what depends on no override is computed once', (
    random,
    describe,
  ) {
    final defs = _Defs(random);
    final runs = <String, int>{};
    // A definition reading only states nobody overrides.
    final free = defs.states[3];
    final shared = derived<int>((ref) {
      runs['shared'] = (runs['shared'] ?? 0) + 1;
      return ref.watch(free) + 1;
    });
    final root = OrvoContainer();
    final scopes = <OrvoContainer>[root];
    for (var i = 0; i < 1 + random.nextInt(4); i++) {
      final parent = scopes[random.nextInt(scopes.length)];
      scopes.add(
        parent.scope(
          overrides: [defs.states[random.nextInt(3)].overrideWithValue(7)],
        ),
      );
    }
    for (final c in scopes.reversed) {
      expect(c.read(shared), root.read(free) + 1);
    }
    expect(runs['shared'], 1);
    root.set(free.to(41));
    for (final c in scopes) {
      expect(c.read(shared), 42);
    }
    expect(runs['shared'], 2);
    root.dispose();
  });
}
