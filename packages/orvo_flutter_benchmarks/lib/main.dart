// Widget rebuild workload: N cells, each showing its own value; a frame
// updates every cell. The same workload is written with each library's
// idiomatic widget (OrvoBuilder, Consumer, Watch).
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as rp;
import 'package:flutter_riverpod/legacy.dart' as rp_legacy;
import 'package:orvo/orvo.dart' as orvo;
import 'package:signals_flutter/signals_flutter.dart' as sig;

const int cellCount = 1000;

enum Lib { orvo, riverpod, signals }

/// Updates every cell once. Created by the app for the selected library.
typedef UpdateAll = void Function(int round);

final List<orvo.StateDef<int>> orvoCells = [
  for (var i = 0; i < cellCount; i++) orvo.state((ref) => 0),
];
final List<rp_legacy.StateProvider<int>> riverpodCells = [
  for (var i = 0; i < cellCount; i++) rp_legacy.StateProvider<int>((ref) => 0),
];
final List<sig.Signal<int>> signalCells = [
  for (var i = 0; i < cellCount; i++) sig.signal(0),
];

Widget _grid(Widget Function(int i) cell) => Directionality(
  textDirection: TextDirection.ltr,
  child: SingleChildScrollView(
    child: Wrap(children: [for (var i = 0; i < cellCount; i++) cell(i)]),
  ),
);

Widget _text(int value) => SizedBox(
  width: 36,
  height: 16,
  child: Text('$value', style: const TextStyle(fontSize: 10)),
);

/// Builds the benchmark app for [lib] and reports its update function.
Widget buildBenchApp(Lib lib, void Function(UpdateAll update) onReady) {
  switch (lib) {
    case Lib.orvo:
      return orvo.OrvoScope(
        child: Builder(
          builder: (context) {
            final container = orvo.OrvoScope.containerOf(context);
            onReady((round) {
              container.batch(() {
                for (final cell in orvoCells) {
                  container.set(cell.to(round));
                }
              });
            });
            return _grid(
              (i) => orvo.OrvoBuilder(
                builder: (context, ref) => _text(ref.watch(orvoCells[i])),
              ),
            );
          },
        ),
      );
    case Lib.riverpod:
      return rp.ProviderScope(
        child: Builder(
          builder: (context) {
            final container = rp.ProviderScope.containerOf(context);
            onReady((round) {
              for (final cell in riverpodCells) {
                container.read(cell.notifier).state = round;
              }
            });
            return _grid(
              (i) => rp.Consumer(
                builder: (context, ref, _) =>
                    _text(ref.watch(riverpodCells[i])),
              ),
            );
          },
        ),
      );
    case Lib.signals:
      return Builder(
        builder: (context) {
          onReady((round) {
            sig.batch(() {
              for (final cell in signalCells) {
                cell.value = round;
              }
            });
          });
          return _grid(
            (i) => sig.SignalBuilder(
              builder: (context) => _text(signalCells[i].value),
            ),
          );
        },
      );
  }
}

void main() {
  runApp(buildBenchApp(Lib.orvo, (_) {}));
}
