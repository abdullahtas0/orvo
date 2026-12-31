// Widget rebuild workloads: N cells, each showing its own value. The same
// app is written with each library's idiomatic widgets:
//
// - orvo: a `state` per cell, `OrvoBuilder` with `ref.watch`.
// - riverpod: a `StateProvider` per cell, `Consumer` with `ref.watch`.
// - signals: a `signal` per cell, `SignalBuilder`.
// - bloc: one `Cubit<List<int>>` with immutable list states, a
//   `BlocSelector` per cell (the bloc docs' way to rebuild one part of a
//   state).
// - provider: one `ChangeNotifier` holding the list, a `Selector` per cell
//   (provider's way to rebuild on one value of a model).
//
// bloc and provider keep a collection in one model and select from it; the
// others give each cell its own state. Each is how its docs model a list.
//
// The public benchmark (.github/workflows/benchmark.yml) adds three:
//
// - plain: no package, a `ValueNotifier` per cell with a
//   `ValueListenableBuilder`. The cost every library is compared with.
// - riverpodNotifier: a `NotifierProvider` per cell, riverpod's current API.
// - blocPerCell: a `Cubit<int>` per cell with a `BlocBuilder`, which avoids
//   the list copy and the selectors.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart' as bloc;
import 'package:flutter_riverpod/flutter_riverpod.dart' as rp;
import 'package:flutter_riverpod/legacy.dart' as rp_legacy;
import 'package:orvo/orvo.dart' as orvo;
import 'package:provider/provider.dart' as provider;
import 'package:signals_flutter/signals_flutter.dart' as sig;

const int cellCount = 1000;

enum Lib {
  orvo,
  riverpod,
  signals,
  bloc,
  provider,
  riverpodNotifier,
  blocPerCell,
  plain,
}

enum Workload {
  /// Every frame writes every cell, batched where the library can.
  all,

  /// Every frame writes one cell: cell `round % cellCount` gets `round`.
  one,

  /// Every frame makes [burstSize] separate writes to different cells, like
  /// events arriving one by one (not batched): cell
  /// `(round * burstSize + k) % cellCount` gets `round`.
  burst,
}

const int burstSize = 100;

/// Runs one frame's writes. Created by the app for the selected library.
typedef Update = void Function(int round);

/// A library's two write operations; the workloads are built from them.
typedef Writes = ({
  void Function(int value) setAll,
  void Function(int index, int value) setOne,
});

Update _updateFor(Workload workload, Writes writes) => switch (workload) {
  Workload.all => writes.setAll,
  Workload.one => (round) => writes.setOne(round % cellCount, round),
  Workload.burst => (round) {
    for (var k = 0; k < burstSize; k++) {
      writes.setOne((round * burstSize + k) % cellCount, round);
    }
  },
};

final List<orvo.StateDef<int>> orvoCells = [
  for (var i = 0; i < cellCount; i++) orvo.state((ref) => 0),
];
final List<rp_legacy.StateProvider<int>> riverpodCells = [
  for (var i = 0; i < cellCount; i++) rp_legacy.StateProvider<int>((ref) => 0),
];

/// riverpod: one cell with the current API.
final class CellNotifier extends rp.Notifier<int> {
  @override
  int build() => 0;

  void set(int value) => state = value;
}

final List<rp.NotifierProvider<CellNotifier, int>> riverpodNotifierCells = [
  for (var i = 0; i < cellCount; i++)
    rp.NotifierProvider<CellNotifier, int>(CellNotifier.new),
];
final List<sig.Signal<int>> signalCells = [
  for (var i = 0; i < cellCount; i++) sig.signal(0),
];

/// bloc: the cells as one immutable list state.
final class CellsCubit extends bloc.Cubit<List<int>> {
  CellsCubit() : super(List.filled(cellCount, 0));

  void setAll(int value) => emit(List.filled(cellCount, value));

  void setOne(int index, int value) => emit(List.of(state)..[index] = value);
}

/// bloc: one cell.
final class CellCubit extends bloc.Cubit<int> {
  CellCubit() : super(0);

  void set(int value) => emit(value);
}

/// Owns a [CellCubit] per cell and closes them.
class _CubitPerCell extends StatefulWidget {
  const _CubitPerCell({required this.onReady});

  final void Function(Writes writes) onReady;

  @override
  State<_CubitPerCell> createState() => _CubitPerCellState();
}

class _CubitPerCellState extends State<_CubitPerCell> {
  final List<CellCubit> cubits = [
    for (var i = 0; i < cellCount; i++) CellCubit(),
  ];

  @override
  void initState() {
    super.initState();
    widget.onReady((
      setAll: (value) {
        for (final cubit in cubits) {
          cubit.set(value);
        }
      },
      setOne: (index, value) => cubits[index].set(value),
    ));
  }

  @override
  void dispose() {
    for (final cubit in cubits) {
      unawaited(cubit.close());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _grid(
    (i) => bloc.BlocBuilder<CellCubit, int>(
      bloc: cubits[i],
      builder: (context, value) => _text(value),
    ),
  );
}

/// Flutter alone: owns a [ValueNotifier] per cell.
class _PlainCells extends StatefulWidget {
  const _PlainCells({required this.onReady});

  final void Function(Writes writes) onReady;

  @override
  State<_PlainCells> createState() => _PlainCellsState();
}

class _PlainCellsState extends State<_PlainCells> {
  final List<ValueNotifier<int>> cells = [
    for (var i = 0; i < cellCount; i++) ValueNotifier(0),
  ];

  @override
  void initState() {
    super.initState();
    widget.onReady((
      setAll: (value) {
        for (final cell in cells) {
          cell.value = value;
        }
      },
      setOne: (index, value) => cells[index].value = value,
    ));
  }

  @override
  void dispose() {
    for (final cell in cells) {
      cell.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _grid(
    (i) => ValueListenableBuilder<int>(
      valueListenable: cells[i],
      builder: (context, value, _) => _text(value),
    ),
  );
}

/// provider: the cells as one mutable model.
final class CellsModel extends ChangeNotifier {
  final List<int> values = List.filled(cellCount, 0);

  void setAll(int value) {
    values.fillRange(0, cellCount, value);
    notifyListeners();
  }

  void setOne(int index, int value) {
    values[index] = value;
    notifyListeners();
  }
}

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

/// Builds the benchmark app for [lib] and reports its update function for
/// [workload].
Widget buildBenchApp(
  Lib lib,
  Workload workload,
  void Function(Update update) onReady,
) {
  void ready(Writes writes) => onReady(_updateFor(workload, writes));
  switch (lib) {
    case Lib.orvo:
      return orvo.OrvoScope(
        child: Builder(
          builder: (context) {
            final container = orvo.OrvoScope.containerOf(context);
            ready((
              setAll: (value) => container.batch(() {
                for (final cell in orvoCells) {
                  container.set(cell.to(value));
                }
              }),
              setOne: (index, value) =>
                  container.set(orvoCells[index].to(value)),
            ));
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
            ready((
              // riverpod has no batch; its listeners are notified once per
              // frame anyway.
              setAll: (value) {
                for (final cell in riverpodCells) {
                  container.read(cell.notifier).state = value;
                }
              },
              setOne: (index, value) =>
                  container.read(riverpodCells[index].notifier).state = value,
            ));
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
      // Signals are global: start every app from zero, like the others.
      for (final cell in signalCells) {
        cell.value = 0;
      }
      return Builder(
        builder: (context) {
          ready((
            setAll: (value) => sig.batch(() {
              for (final cell in signalCells) {
                cell.value = value;
              }
            }),
            setOne: (index, value) => signalCells[index].value = value,
          ));
          return _grid(
            (i) => sig.SignalBuilder(
              builder: (context) => _text(signalCells[i].value),
            ),
          );
        },
      );
    case Lib.bloc:
      return bloc.BlocProvider(
        create: (_) => CellsCubit(),
        child: Builder(
          builder: (context) {
            final cubit = context.read<CellsCubit>();
            ready((setAll: cubit.setAll, setOne: cubit.setOne));
            return _grid(
              (i) => bloc.BlocSelector<CellsCubit, List<int>, int>(
                selector: (state) => state[i],
                builder: (context, value) => _text(value),
              ),
            );
          },
        ),
      );
    case Lib.plain:
      return _PlainCells(onReady: ready);
    case Lib.blocPerCell:
      return _CubitPerCell(onReady: ready);
    case Lib.riverpodNotifier:
      return rp.ProviderScope(
        child: Builder(
          builder: (context) {
            final container = rp.ProviderScope.containerOf(context);
            ready((
              setAll: (value) {
                for (final cell in riverpodNotifierCells) {
                  container.read(cell.notifier).set(value);
                }
              },
              setOne: (index, value) => container
                  .read(riverpodNotifierCells[index].notifier)
                  .set(value),
            ));
            return _grid(
              (i) => rp.Consumer(
                builder: (context, ref, _) =>
                    _text(ref.watch(riverpodNotifierCells[i])),
              ),
            );
          },
        ),
      );
    case Lib.provider:
      return provider.ChangeNotifierProvider(
        create: (_) => CellsModel(),
        child: Builder(
          builder: (context) {
            final model = context.read<CellsModel>();
            ready((setAll: model.setAll, setOne: model.setOne));
            return _grid(
              (i) => provider.Selector<CellsModel, int>(
                selector: (_, model) => model.values[i],
                builder: (context, value, _) => _text(value),
              ),
            );
          },
        ),
      );
  }
}

void main() {
  runApp(buildBenchApp(Lib.orvo, Workload.all, (_) {}));
}
