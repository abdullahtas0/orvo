// ADR-0032: history (undo/redo). Scenario tests, and a property test for
// INV-52: after any sequence of writes, undos and redos, the states have
// the values a model undo stack gives.
import 'package:fake_async/fake_async.dart';
import 'package:orvo/core.dart';
import 'package:orvo/history.dart';
import 'package:test/test.dart';

import '../support/property.dart';

void main() {
  late FakeAsync async;

  void run(void Function(OrvoContainer c) body) {
    FakeAsync().run((a) {
      async = a;
      final c = OrvoContainer();
      body(c);
      c.dispose();
      a.flushMicrotasks();
    });
  }

  test('undo and redo one change', () {
    run((c) {
      final title = state((ref) => '', name: 'title');
      final h = history([title]);
      expect(c.read(h.canUndo), isFalse);
      c.set(title.to('a'));
      async.flushMicrotasks();
      expect(c.read(h.canUndo), isTrue);
      c.undo(h);
      expect(c.read(title), '');
      expect(c.read(h.canRedo), isTrue);
      c.redo(h);
      expect(c.read(title), 'a');
    });
  });

  test('changes in one event are one step', () {
    run((c) {
      final title = state((ref) => '', name: 'title');
      final body = state((ref) => '', name: 'body');
      final h = history([title, body]);
      c.read(h.canUndo);
      c
        ..set(title.to('t'))
        ..set(body.to('b'))
        ..set(title.to('t2'));
      async.flushMicrotasks();
      c.set(body.to('b2'));
      async.flushMicrotasks();
      c.undo(h);
      expect((c.read(title), c.read(body)), ('t2', 'b'));
      c.undo(h);
      expect((c.read(title), c.read(body)), ('', ''));
      expect(c.read(h.canUndo), isFalse);
    });
  });

  test('a change after an undo drops the redo', () {
    run((c) {
      final n = state((ref) => 0);
      final h = history([n]);
      c.read(h.canUndo);
      c.set(n.to(1));
      async.flushMicrotasks();
      c.undo(h);
      c.set(n.to(5));
      async.flushMicrotasks();
      expect(c.read(h.canRedo), isFalse);
      c.undo(h);
      expect(c.read(n), 0);
    });
  });

  test('the limit drops the oldest steps', () {
    run((c) {
      final n = state((ref) => 0);
      final h = history([n], limit: 2);
      c.read(h.canUndo);
      for (var i = 1; i <= 4; i++) {
        c.set(n.to(i));
        async.flushMicrotasks();
      }
      c
        ..undo(h)
        ..undo(h)
        ..undo(h);
      expect(c.read(n), 2);
    });
  });

  test('a change that is undone within its event is no step', () {
    run((c) {
      final n = state((ref) => 0);
      final h = history([n]);
      c.read(h.canUndo);
      c
        ..set(n.to(1))
        ..set(n.to(0));
      async.flushMicrotasks();
      expect(c.read(h.canUndo), isFalse);
    });
  });

  test('clearHistory forgets every step', () {
    run((c) {
      final n = state((ref) => 0);
      final h = history([n]);
      c.read(h.canUndo);
      c.set(n.to(1));
      async.flushMicrotasks();
      c.clearHistory(h);
      expect(c.read(h.canUndo), isFalse);
      expect(c.read(n), 1);
    });
  });

  test('an action writing two states is undone at once', () {
    run((c) {
      final a = state((ref) => 0);
      final b = state((ref) => 0);
      final h = history([a, b]);
      final both = action((ref, int v) {
        ref
          ..set(a.to(v))
          ..set(b.to(v));
      });
      c.read(h.canUndo);
      c.run(both, 3);
      async.flushMicrotasks();
      c.undo(h);
      expect((c.read(a), c.read(b)), (0, 0));
    });
  });

  test('with a deferred scheduler', () {
    FakeAsync().run((a) {
      final c = OrvoContainer(scheduler: const MicrotaskScheduler());
      final n = state((ref) => 0);
      final h = history([n]);
      c.read(h.canUndo);
      c
        ..set(n.to(1))
        ..set(n.to(2));
      a.flushMicrotasks();
      c.set(n.to(3));
      a.flushMicrotasks();
      c.undo(h);
      a.flushMicrotasks();
      expect(c.read(n), 2);
      c.undo(h);
      a.flushMicrotasks();
      expect(c.read(n), 0);
      c.redo(h);
      a.flushMicrotasks();
      expect(c.read(n), 2);
      expect(c.read(h.canRedo), isTrue);
      c.dispose();
    });
  });

  property('INV-52: undo and redo follow a model stack', (random, describe) {
    FakeAsync().run((a) {
      final scheduler = random.nextBool()
          ? const SyncScheduler()
          : const MicrotaskScheduler() as FlushScheduler;
      final c = OrvoContainer(scheduler: scheduler);
      final states = [for (var i = 0; i < 3; i++) state((ref) => 0)];
      final limit = 1 + random.nextInt(5);
      final h = history(states, limit: limit);
      c.read(h.canUndo);
      List<int> values() => [for (final s in states) c.read(s)];
      // The model: snapshots of every value.
      final undo = <List<int>>[];
      final redo = <List<int>>[];
      var current = values();
      final steps = <String>[];
      try {
        for (var step = 0; step < 40; step++) {
          switch (random.nextInt(4)) {
            case 0 || 1:
              // One event: one to three writes.
              final before = current;
              for (var w = 0; w < 1 + random.nextInt(3); w++) {
                c.set(states[random.nextInt(3)].to(random.nextInt(4)));
              }
              a.flushMicrotasks();
              final after = values();
              steps.add('write -> $after');
              if (after.join() != before.join()) {
                undo.add(before);
                if (undo.length > limit) undo.removeAt(0);
                redo.clear();
              }
              current = after;
            case 2:
              c.undo(h);
              a.flushMicrotasks();
              steps.add('undo');
              if (undo.isNotEmpty) {
                redo.add(current);
                current = undo.removeLast();
              }
            default:
              c.redo(h);
              a.flushMicrotasks();
              steps.add('redo');
              if (redo.isNotEmpty) {
                undo.add(current);
                current = redo.removeLast();
              }
          }
          expect(values(), current, reason: steps.join('\n'));
          expect(c.read(h.canUndo), undo.isNotEmpty, reason: steps.join('\n'));
          expect(c.read(h.canRedo), redo.isNotEmpty, reason: steps.join('\n'));
        }
      } on Object {
        describe(steps.join('\n'));
        rethrow;
      } finally {
        c.dispose();
        a.flushMicrotasks();
      }
    });
  });
}
