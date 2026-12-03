// A probe for state restoration on a real device (ADR-0029, INV-46), driven
// by tool/restore_probe.sh: every start logs the value of a restorable
// counter as the first build sees it, then counts this start. After the OS
// destroys the app in the background and brings it back, the logged values
// must go 0, 1, 2; without restoration they would stay 0.
//
//   flutter build apk --debug -t lib/restore_probe.dart
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/restore.dart';

final starts = restorable<int>(
  (ref) => 0,
  id: 'starts',
  codec: PersistCodec(encode: (n) => '$n', decode: int.parse),
);

void main() => runApp(
  const OrvoScope(
    restorationId: 'probe',
    child: MaterialApp(home: Probe()),
  ),
);

class Probe extends OrvoWidget {
  const Probe({super.key});

  /// Once per process start (statics are reset when the engine restarts).
  static bool _counted = false;

  @override
  Widget build(BuildContext context, Ref ref) {
    final n = ref.watch(starts);
    if (!_counted) {
      _counted = true;
      // The first build's value: restored before the first frame (INV-46).
      // ignore: avoid_print
      print('orvo-restore-probe: first build value=$n');
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref.set(starts.to(n + 1)),
      );
    }
    return Scaffold(body: Center(child: Text('starts before this one: $n')));
  }
}
