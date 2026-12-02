// A dependent that re-runs and awaits something slow before watching keyed
// nodes again keeps them for that time (INV-34): in 1.0 they looked
// unwatched in between, were released, and loaded again. Found by the
// dogfood app while moving it to `query` (ADR-0023).
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:test/test.dart';

void main() {
  test('keyed async nodes read after an await survive the re-run', () {
    FakeAsync().run((async) {
      final c = OrvoContainer(scheduler: const MicrotaskScheduler());
      final calls = <String>[];
      Future<String> get(String key) {
        calls.add(key);
        return Future.delayed(const Duration(milliseconds: 100), () => key);
      }

      final ids = asyncDerived((ref) => get('ids'));
      final item = family((int id) => asyncDerived((ref) => get('item$id')));
      final feed = asyncDerived((ref) async {
        await ref.watch(ids.future);
        return Future.wait([
          for (var i = 0; i < 3; i++) ref.watch(item(i).future),
        ]);
      });
      c.listen(feed, (_, _) {});
      async.elapse(const Duration(seconds: 1));
      calls.clear();
      c.refresh(ids);
      async.elapse(const Duration(seconds: 1));
      expect(calls, ['ids']);
      expect(c.read(feed).valueOrNull, ['item0', 'item1', 'item2']);
      c.dispose();
      async.flushMicrotasks();
    });
  });
}
