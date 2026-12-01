// The platform offloader (ADR-0016) on every compiler: isolate on the VM,
// main thread on dart2js / dart2wasm / DDC.
import 'package:orvo/src/platform/offload.dart';
import 'package:orvo/src/platform/visibility.dart';
import 'package:test/test.dart';

/// True when compiled with dart:io (native).
const bool hasIo = bool.fromEnvironment('dart.library.io');

/// Mutated by computations: in a separate isolate the change is not visible
/// here, on the main thread it is. A portable proof of where code ran.
int marker = 0;

int setMarkerAndSum() {
  marker = 42;
  var sum = 0;
  for (var i = 0; i < 1000; i++) {
    sum += i;
  }
  return sum;
}

Never failing() => throw StateError('failed in offloaded code');

void main() {
  setUp(() => marker = 0);

  test('the platform picks an isolate with dart:io and the main thread '
      'without it', () {
    expect(createOffloader().isParallel, hasIo);
  });

  test('returns the result', () async {
    expect(await createOffloader().run(setMarkerAndSum), 499500);
  });

  test('really runs in another isolate on native, on the main thread on the '
      'web', () async {
    final offloader = createOffloader();
    await offloader.run(setMarkerAndSum);
    expect(
      marker,
      offloader.isParallel ? 0 : 42,
      reason: offloader.isParallel
          ? 'an isolate does not share memory with the caller'
          : 'the main thread shares it',
    );
  });

  test('errors reach the caller', () async {
    await expectLater(createOffloader().run(failing), throwsA(isA<Error>()));
  });

  test('web: main-thread runs are reported with their duration', () async {
    final reports = <(String?, Duration)>[];
    final offloader = createOffloader(
      onMainThreadFallback: (label, elapsed) => reports.add((label, elapsed)),
    );
    await offloader.run(setMarkerAndSum, debugLabel: 'decode');
    if (offloader.isParallel) {
      expect(reports, isEmpty);
    } else {
      expect(reports.single.$1, 'decode');
    }
  });

  test('document visibility is readable on the web only', () {
    final hidden = isDocumentHidden();
    if (hasIo) {
      expect(hidden, isNull);
    } else {
      expect(hidden, isA<bool>());
    }
  });
}
