import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo_flutter_benchmarks/main.dart';
import 'package:orvo_flutter_benchmarks/writes.dart';

void main() {
  for (final workload in Workload.values) {
    for (final lib in Lib.values) {
      testWidgets('${workload.name}, ${lib.name}: no work is left when the '
          'writes are timed', (tester) async {
        var waiting = 0;
        await runZoned(
          () async {
            late Update update;
            await tester.pumpWidget(
              buildBenchApp(lib, workload, (u) => update = u),
            );
            await tester.pumpAndSettle();
            update(1);
            await writesDelivered();
            expect(waiting, 0);
            await tester.pumpWidget(const SizedBox());
          },
          zoneSpecification: ZoneSpecification(
            scheduleMicrotask: (self, parent, zone, task) {
              waiting++;
              parent.scheduleMicrotask(zone, () {
                waiting--;
                task();
              });
            },
          ),
        );
      });
    }
  }
}
