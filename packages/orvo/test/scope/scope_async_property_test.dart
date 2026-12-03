// ADR-0031, property-based, in fake time: async definitions that read
// states before and after awaits and await each other's futures, scopes
// (up to two levels) overriding random states, random writes from any
// container, listeners, time passing. Once everything settles, every
// async definition in every scope has the value an independent container
// with the scope's overrides and state values computes (INV-48).

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';

import '../support/property.dart';

void main() {
  property('INV-48: async values in scopes settle to the oracle', (
    random,
    describe,
  ) {
    final steps = <String>[];
    FakeAsync().run((async) {
      final states = [
        for (var i = 0; i < 4; i++) state((ref) => i, name: 's$i'),
        // No value outside a scope that overrides it.
        state<int>((ref) => throw StateError('sx is scoped'), name: 'sx'),
      ];
      final asyncDefs = <AsyncDerivedDef<int>>[];
      for (var i = 0; i < 2 + random.nextInt(4); i++) {
        final before = states[random.nextInt(states.length)];
        final after = states[random.nextInt(states.length)];
        final awaited = asyncDefs.isEmpty || random.nextBool()
            ? null
            : asyncDefs[random.nextInt(asyncDefs.length)];
        final delay = Duration(milliseconds: 1 + random.nextInt(30));
        steps.add(
          'a$i: watch ${before.name}, await ${awaited?.name}, '
          'then watch ${after.name}',
        );
        asyncDefs.add(
          asyncDerived<int>((ref) async {
            final b = ref.watch(before);
            final other = awaited == null ? 0 : await ref.watch(awaited.future);
            await Future<void>.delayed(delay);
            if (!ref.isCurrent) return -1;
            return b * 100 + ref.watch(after) * 10 + other % 10 + i;
          }, name: 'a$i'),
        );
      }

      // Containers: the model's view of each.
      final root = OrvoContainer();
      final parents = <OrvoContainer, OrvoContainer?>{root: null};
      final overrides = <OrvoContainer, Map<StateDef<int>, int>>{root: {}};
      final owned = <OrvoContainer, Map<StateDef<int>, int>>{
        root: {
          for (final s in states)
            if (s.name != 'sx') s: root.read(s),
        },
      };
      int depth(OrvoContainer c) =>
          parents[c] == null ? 0 : 1 + depth(parents[c]!);
      String chain(OrvoContainer c) => [
        for (OrvoContainer? x = c; x != null; x = parents[x])
          overrides[x]!.entries
              .map((e) => '${e.key.name}=${e.value}')
              .join(','),
      ].join(' < ');
      OrvoContainer ownerOf(OrvoContainer c, StateDef<int> s) =>
          parents[c] == null || overrides[c]!.containsKey(s)
          ? c
          : ownerOf(parents[c]!, s);

      void addScope(OrvoContainer parent) {
        final o = <StateDef<int>, int>{
          for (var i = 0; i < 1 + random.nextInt(2); i++)
            states[random.nextInt(states.length)]: 50 + random.nextInt(40),
        };
        final scope = parent.scope(
          overrides: [
            for (final MapEntry(:key, :value) in o.entries)
              key.overrideWithValue(value),
          ],
        );
        parents[scope] = parent;
        overrides[scope] = o;
        owned[scope] = Map.of(o);
        steps.add(
          'scope under depth ${depth(parent)}: '
          '${o.entries.map((e) => '${e.key.name}=${e.value}').join(', ')}',
        );
      }

      int? expected(OrvoContainer c, AsyncDerivedDef<int> def) {
        final oracle = OrvoContainer(
          overrides: [
            for (final s in states)
              if (owned[ownerOf(c, s)]![s] case final v?)
                s.overrideWithValue(v),
          ],
        );
        int? value;
        oracle
            .read(def.future)
            .then<void>((v) => value = v, onError: (Object _) {});
        async.elapse(const Duration(seconds: 5));
        oracle.dispose();
        return value;
      }

      try {
        addScope(root);
        for (var step = 0; step < 25; step++) {
          final containers = parents.keys.toList();
          final c = containers[random.nextInt(containers.length)];
          switch (random.nextInt(6)) {
            case 0 || 1:
              final s = states[random.nextInt(states.length)];
              if (owned[ownerOf(c, s)]![s] == null) break;
              final v = random.nextInt(9);
              steps.add('write ${s.name}=$v at depth ${depth(c)}');
              c.set(s.to(v));
              owned[ownerOf(c, s)]![s] = v;
            case 2:
              final def = asyncDefs[random.nextInt(asyncDefs.length)];
              steps.add('listen ${def.name} at depth ${depth(c)}');
              c.listen<AsyncValue<int>>(def, (_, _) {});
            case 3:
              final ms = random.nextInt(40);
              steps.add('wait $ms');
              async.elapse(Duration(milliseconds: ms));
            case 4 when depth(c) < 2:
              addScope(c);
            default:
              steps.add('nothing');
          }
          async.flushMicrotasks();
        }
        async.elapse(const Duration(seconds: 5));
        // Awaiting .future without watching: the scope's value.
        final awaited = <(OrvoContainer, AsyncDerivedDef<int>, List<int>)>[];
        for (final c in parents.keys) {
          final def = asyncDefs[random.nextInt(asyncDefs.length)];
          final result = <int>[];
          c.read(def.future).then<void>(result.add, onError: (Object _) {});
          awaited.add((c, def, result));
        }
        async.elapse(const Duration(seconds: 5));
        for (final (c, def, result) in awaited) {
          final want = expected(c, def);
          if (want == null ? result.isNotEmpty : result.singleOrNull != want) {
            throw StateError(
              'awaiting ${def.name}.future in [${chain(c)}] gave '
              '$result, expected $want; its value is ${c.read(def)}',
            );
          }
        }
        // Settle with everything watched everywhere, then compare.
        // A derived reading each async value, created only now.
        final views = [
          for (final def in asyncDefs)
            derived<int?>((ref) => ref.watch(def).valueOrNull),
        ];
        for (final c in parents.keys) {
          for (final def in asyncDefs) {
            c.listen<AsyncValue<int>>(def, (_, _) {});
          }
          for (final view in views) {
            c.listen<int?>(view, (_, _) {});
          }
        }
        async.elapse(const Duration(seconds: 5));
        for (final c in parents.keys) {
          for (final def in asyncDefs) {
            final viewed = c.read(views[asyncDefs.indexOf(def)]);
            final got = c.read(def).valueOrNull;
            if (viewed != got) {
              throw StateError(
                'a derived over ${def.name} at depth ${depth(c)} is $viewed, '
                'the value is $got',
              );
            }
            if (got == null) steps.add('state: ${c.read(def)}');
            final want = expected(c, def);
            if (got != want) {
              throw StateError(
                '${def.name} at depth ${depth(c)} '
                '(${overrides[c]!.keys.map((s) => s.name).toList()}) '
                'is $got, expected $want',
              );
            }
          }
        }
      } on Object catch (e) {
        describe(steps.join('\n'));
        throw StateError('$e');
      } finally {
        root.dispose();
        async.flushMicrotasks();
      }
    });
  });
}
