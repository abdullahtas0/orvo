// Every adapter must compute the same values and deliver the final value to
// listeners before any benchmark number is trusted.
import 'package:orvo_benchmarks/libs.dart';
import 'package:test/test.dart';

void main() {
  for (final create in allLibs()) {
    final probe = create();
    final name = probe.name;
    probe.dispose();

    group(name, () {
      test('diamond values are correct', () async {
        final lib = create();
        final a = lib.source(1);
        final b = lib.derived((read) => read(a) + 1);
        final c = lib.derived((read) => read(a) * 10);
        final d = lib.derived((read) => read(b) + read(c));
        expect(lib.read(d), 12);
        lib.write(a, 2);
        expect(lib.read(d), 23);
        lib.dispose();
      });

      test('listeners receive the final value', () async {
        final lib = create();
        final a = lib.source(1);
        final doubled = lib.derived((read) => read(a) * 2);
        final seen = <int>[];
        lib.listen(doubled, seen.add);
        lib.write(a, 5);
        await lib.settle();
        expect(seen.last, 10);
        lib.dispose();
      });
    });
  }
}
