// Connects to a running Dart VM (started with --observe) and prints the
// functions with the most exclusive CPU samples.
//
//   dart --observe=8181 --disable-service-auth-codes tool/diamond_loop.dart &
//   dart run tool/profile.dart ws://127.0.0.1:8181/ws 5
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

Future<void> main(List<String> args) async {
  final service = await vmServiceConnectUri(args[0]);
  final seconds = int.parse(args.length > 1 ? args[1] : '5');
  final vm = await service.getVM();
  final isolate = vm.isolates!.first;
  await service.clearCpuSamples(isolate.id!);
  await Future<void>.delayed(Duration(seconds: seconds));
  final samples = await service.getCpuSamples(isolate.id!, 0, ~0 >>> 1);
  final total = samples.sampleCount ?? 0;
  final functions = samples.functions!
    ..sort((a, b) => (b.exclusiveTicks ?? 0).compareTo(a.exclusiveTicks ?? 0));
  print('samples: $total');
  for (final f in functions.take(25)) {
    final fn = f.function;
    final name = fn is FuncRef
        ? '${fn.owner is ClassRef ? '${(fn.owner as ClassRef).name}.' : ''}${fn.name}'
        : (fn is NativeFunction ? fn.name : '$fn');
    final pct = total == 0 ? 0 : 100 * (f.exclusiveTicks ?? 0) / total;
    print(
      '${pct.toStringAsFixed(1).padLeft(5)}%  excl=${f.exclusiveTicks}  incl=${f.inclusiveTicks}  $name',
    );
  }
  await service.dispose();
}
