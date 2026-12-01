// Behavior comparison (not timing): runs the same scenarios on every
// library and prints a markdown table.
//
//   dart run bin/correctness.dart
import 'dart:async';

import 'package:orvo_benchmarks/libs.dart';

typedef Check = Future<String> Function(ReactiveLib lib);

/// Errors that reached the zone the library was created in. Each library is
/// created inside its own guarded zone, because some (riverpod) report
/// listener errors to the zone captured at construction.
final List<Object> zoneErrors = [];

/// The join of a diamond is computed once per write, and listeners never see
/// a mixed state.
Future<String> glitchFree(ReactiveLib lib) async {
  final a = lib.source(1);
  final b = lib.derived((read) => read(a) + 1);
  final c = lib.derived((read) => read(a) * 10);
  var joins = 0;
  final d = lib.derived((read) {
    joins++;
    return read(b) + read(c);
  });
  final seen = <int>[];
  lib.listen(d, seen.add);
  joins = 0;
  for (var i = 2; i <= 11; i++) {
    lib.write(a, i);
    await lib.settle();
  }
  final consistent = seen.every((v) {
    // v = (x + 1) + 10x = 11x + 1 for some x.
    return (v - 1) % 11 == 0;
  });
  return joins == 10 && consistent
      ? '✅ 1 join per write'
      : '❌ joins=$joins, consistent=$consistent';
}

/// A derived node whose result does not change does not notify.
Future<String> noSpuriousNotification(ReactiveLib lib) async {
  final a = lib.source(1);
  final positive = lib.derived((read) => read(a) > 0 ? 1 : 0);
  var calls = 0;
  lib.listen(positive, (_) => calls++);
  lib.write(a, 2);
  await lib.settle();
  return calls == 0 ? '✅' : '❌ $calls notifications';
}

/// Writing A -> B -> A before anyone looks is not a change.
Future<String> abaNoChange(ReactiveLib lib) async {
  final a = lib.source(1);
  var calls = 0;
  lib.listen(a, (_) => calls++);
  lib.batch(() {
    lib.write(a, 2);
    lib.write(a, 1);
  });
  await lib.settle();
  final how = lib.hasBatch ? 'in a batch' : 'same turn (no batch API)';
  return calls == 0 ? '✅ $how' : '❌ $calls notifications $how';
}

/// A throwing listener does not stop other listeners or later updates
/// (riverpod #4808 scenario).
Future<String> listenerErrorIsolated(ReactiveLib lib) async {
  final a = lib.source(0);
  final seen = <int>[];
  final errors = <Object>[];
  await runZonedGuarded(() async {
    lib.listen(a, (value) {
      if (value == 1) throw StateError('listener failed');
    });
    lib.listen(a, seen.add);
    try {
      lib.write(a, 1);
    } on Object catch (e) {
      errors.add(e);
    }
    await lib.settle();
    try {
      lib.write(a, 2);
    } on Object catch (e) {
      errors.add(e);
    }
    await lib.settle();
  }, (error, _) => errors.add(error));
  final delivered = seen.contains(1) && seen.contains(2);
  final reported = errors.isNotEmpty || zoneErrors.isNotEmpty;
  return delivered && reported
      ? '✅ error reported, others and later updates delivered'
      : '❌ seen=$seen, errors=${errors.length + zoneErrors.length}';
}

/// The riverpod #4808 scenario: a listener of a derived node synchronously
/// writes state that another, already updated node depends on. Afterwards an
/// unrelated update must still be delivered and every node must stay
/// readable and consistent.
Future<String> listenerWritesMidUpdate(ReactiveLib lib) async {
  final a = lib.source(0);
  final d = lib.source(0);
  final unrelated = lib.source(0);
  final b = lib.derived((read) => read(a));
  final e = lib.derived((read) => read(a) + read(d));
  final f = lib.derived((read) => read(unrelated));
  lib.listen(e, (_) {});
  lib.listen(b, (_) => lib.write(d, lib.read(d) + 1));
  var fNotifications = 0;
  lib.listen(f, (_) => fNotifications++);

  try {
    lib.write(a, 1);
  } on Object {
    // Reported below through the delivered/consistency checks.
  }
  await lib.settle();
  try {
    lib.write(unrelated, 1);
  } on Object {
    // Same.
  }
  await lib.settle();
  await lib.settle();

  String readable;
  try {
    final eValue = lib.read(e);
    final consistent = eValue == lib.read(a) + lib.read(d);
    readable = consistent ? 'consistent' : 'inconsistent ($eValue)';
  } on Object catch (error) {
    readable = 'read threw ${error.runtimeType}';
  }
  final ok = fNotifications == 1 && readable == 'consistent';
  return ok
      ? '✅ later updates delivered, values consistent'
      : '❌ unrelated listener ran $fNotifications× (expected 1), $readable';
}

/// A cycle is reported as an error, and the graph works again once the cycle
/// is broken.
Future<String> cycleDetectedAndRecovers(ReactiveLib lib) async {
  final close = lib.source(0);
  late Object x;
  final y = lib.derived((read) => read(close) == 1 ? read(x) + 1 : 0);
  x = lib.derived((read) => read(y) + 1);
  if (lib.read(x) != 1) return '❌ wrong initial value';
  lib.write(close, 1);
  Object? error;
  try {
    lib.read(x);
  } on Object catch (e) {
    error = e;
  }
  if (error == null) return '❌ no error';
  lib.write(close, 0);
  try {
    final value = lib.read(x);
    return value == 1
        ? '✅ ${error.runtimeType}, recovers'
        : '❌ recovered with $value';
  } on Object catch (e) {
    return '⚠️ ${error.runtimeType}, does not recover (${e.runtimeType})';
  }
}

Future<void> main() async {
  final checks = <String, Check>{
    'Glitch-free diamond': glitchFree,
    'No notification for an unchanged result': noSpuriousNotification,
    'A → B → A is not a change': abaNoChange,
    'Throwing listener isolated (#4808)': listenerErrorIsolated,
    'Cycle detected, recovers': cycleDetectedAndRecovers,
    'Listener writes mid-update (#4808 scenario)': listenerWritesMidUpdate,
  };
  final libs = allLibs();
  final names = [for (final create in libs) (create()..dispose()).name];
  print('| Check | ${names.join(' | ')} |');
  print('|---|${'---|' * names.length}');
  for (final MapEntry(key: label, value: check) in checks.entries) {
    final cells = <String>[];
    for (final create in libs) {
      zoneErrors.clear();
      final done = Completer<String>();
      await runZonedGuarded(() async {
        final lib = create();
        try {
          done.complete(await check(lib));
        } on Object catch (e) {
          done.complete('❌ threw ${e.runtimeType}');
        } finally {
          try {
            lib.dispose();
          } on Object {
            // Some libraries throw on dispose after an error; not measured.
          }
        }
      }, (error, _) => zoneErrors.add(error));
      cells.add(await done.future);
    }
    print('| $label | ${cells.join(' | ')} |');
  }
}
