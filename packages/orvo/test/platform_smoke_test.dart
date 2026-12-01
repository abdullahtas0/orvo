// Runs on every CI target (VM, Chrome JS, Chrome Wasm) to prove the package
// compiles and loads there. It also checks that the compile-time platform
// constants match the target we think we are on.
@Tags(['flutter'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
// The library has no public API yet; importing it forces it into the
// compilation for this target.
// ignore: unused_import
import 'package:orvo/orvo.dart';

void main() {
  test('platform constants are consistent', () {
    if (kIsWasm) {
      expect(kIsWeb, isTrue, reason: 'Wasm builds are always web builds');
    }
  });
}
