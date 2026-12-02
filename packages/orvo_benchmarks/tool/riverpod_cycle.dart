// Minimal riverpod 3.5.0 repro: a dependency cycle that appears at runtime.
// JIT (`dart run`): reading `x` reports the cycle. AOT (`dart compile exe`):
// see what happens.
import 'dart:async';

import 'package:riverpod/legacy.dart';
import 'package:riverpod/riverpod.dart';

final close = StateProvider<int>((ref) => 0);
late final Provider<int> x;
final y = Provider<int>((ref) => ref.watch(close) == 1 ? ref.watch(x) + 1 : 0);

Future<void> main() async {
  x = Provider<int>((ref) => ref.watch(y) + 1);
  final container = ProviderContainer();
  container.listen(x, (_, _) {});
  print('x = ${container.read(x)}');
  container.read(close.notifier).state = 1;
  try {
    print('after closing the cycle: x = ${container.read(x)}');
  } on Object catch (e) {
    print('read threw ${e.runtimeType}');
  }
  await Future<void>.delayed(const Duration(milliseconds: 50));
  print('still alive');
  container.dispose();
}
