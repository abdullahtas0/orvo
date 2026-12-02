// Primitive operations, orvo core against preact_signals, to locate where
// a composite gap comes from (F0.8). Compile AOT:
//
//   dart compile exe tool/primitives.dart -o /tmp/primitives && /tmp/primitives
import 'package:orvo/src/core/graph.dart' as o;
import 'package:preact_signals/preact_signals.dart' as s;

const n = 5000000;

int time(String name, int Function() body) {
  body();
  final sw = Stopwatch()..start();
  final r = body();
  print('$name: ${sw.elapsedMilliseconds} ms');
  return r;
}

void main() {
  // 1. Writes to an unobserved source.
  time('orvo write', () {
    final g = o.Graph();
    final a = g.source(0);
    for (var i = 1; i <= n; i++) {
      a.value = i;
    }
    return a.peek();
  });
  time('sig  write', () {
    final a = s.signal(0);
    for (var i = 1; i <= n; i++) {
      a.value = i;
    }
    return a.peek();
  });
  // 2. Reads of a clean derived (untracked).
  time('orvo clean read', () {
    final g = o.Graph();
    final a = g.source(1);
    final d = g.derived(() => a.value + 1);
    var x = 0;
    for (var i = 0; i < n; i++) {
      x += d.peek();
    }
    return x;
  });
  time('sig  clean read', () {
    final a = s.signal(1);
    final d = s.computed(() => a.value + 1);
    var x = 0;
    for (var i = 0; i < n; i++) {
      x += d.peek();
    }
    return x;
  });
  // 3. Write + read of one derived.
  time('orvo w+r 1', () {
    final g = o.Graph();
    final a = g.source(0);
    final d = g.derived(() => a.value + 1);
    var x = 0;
    for (var i = 1; i <= n; i++) {
      a.value = i;
      x += d.peek();
    }
    return x;
  });
  time('sig  w+r 1', () {
    final a = s.signal(0);
    final d = s.computed(() => a.value + 1);
    var x = 0;
    for (var i = 1; i <= n; i++) {
      a.value = i;
      x += d.peek();
    }
    return x;
  });
  // 4. Derived reading 10 sources, one written.
  time('orvo w+r fan-in 10', () {
    final g = o.Graph();
    final src = [for (var i = 0; i < 10; i++) g.source(i)];
    final d = g.derived(() {
      var t = 0;
      for (final x in src) {
        t += x.value;
      }
      return t;
    });
    var x = 0;
    for (var i = 1; i <= n ~/ 5; i++) {
      src[0].value = i;
      x += d.peek();
    }
    return x;
  });
  time('sig  w+r fan-in 10', () {
    final src = [for (var i = 0; i < 10; i++) s.signal(i)];
    final d = s.computed(() {
      var t = 0;
      for (final x in src) {
        t += x.value;
      }
      return t;
    });
    var x = 0;
    for (var i = 1; i <= n ~/ 5; i++) {
      src[0].value = i;
      x += d.peek();
    }
    return x;
  });
  // 5. Write + read with an observing effect (push path).
  time('orvo w+r observed', () {
    final g = o.Graph();
    final a = g.source(0);
    final d = g.derived(() => a.value + 1);
    var x = 0;
    g.effect(() {
      x += d.value;
    });
    for (var i = 1; i <= n; i++) {
      a.value = i;
    }
    return x;
  });
  time('sig  w+r observed', () {
    final a = s.signal(0);
    final d = s.computed(() => a.value + 1);
    var x = 0;
    s.effect(() {
      x += d.value;
    });
    for (var i = 1; i <= n; i++) {
      a.value = i;
    }
    return x;
  });
}
