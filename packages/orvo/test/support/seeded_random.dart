// A pseudo-random generator that produces the same sequence on the Dart VM,
// dart2js and dart2wasm.
//
// Property tests depend on "same seed, same input" on every CI target.
// dart:math's Random(seed) happened to produce identical sequences on the VM,
// dart2js and dart2wasm when checked on Flutter 3.50.0 (2026-12-01), but that
// is not a documented guarantee and could change with a compiler update.
// This generator makes it one: xorshift32 uses only shifts, xors and a 32-bit
// mask, which behave identically on 64-bit VM ints and 32-bit JS bitwise ops,
// and test/support_test.dart pins its output on all three targets.
library;

import 'dart:math';

const int _mask32 = 0xFFFFFFFF;

/// 2^32. Written as a literal on purpose: `1 << 32` is 0 on the web, where
/// Dart's bitwise operators work on 32 bits. The literal is exact on JS too
/// (it is below 2^53).
const int _two32 = 0x100000000;

/// Deterministic, platform-independent [Random]. Not cryptographically
/// secure; for tests only.
final class SeededRandom implements Random {
  SeededRandom(int seed) : _state = _initialState(seed) {
    // Discard the first outputs so nearby seeds diverge quickly.
    for (var i = 0; i < 8; i++) {
      _next();
    }
  }

  int _state;

  static int _initialState(int seed) {
    final s = (seed ^ 0x9E3779B9) & _mask32;
    return s == 0 ? 0x6D2B79F5 : s;
  }

  /// Next raw 32-bit unsigned value.
  int _next() {
    var x = _state;
    x = (x ^ (x << 13)) & _mask32;
    x = (x ^ (x >> 17)) & _mask32;
    x = (x ^ (x << 5)) & _mask32;
    return _state = x;
  }

  /// The next raw value; exposed so tests can pin the sequence.
  int nextUint32() => _next();

  @override
  int nextInt(int max) {
    if (max <= 0 || max > _two32) {
      throw RangeError.range(max, 1, _two32, 'max');
    }
    return _next() % max;
  }

  @override
  double nextDouble() => _next() / _two32;

  @override
  bool nextBool() => (_next() & 1) == 1;
}
