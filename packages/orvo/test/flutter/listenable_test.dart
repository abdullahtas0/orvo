// ADR-0036: a definition as a ValueListenable.
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';

void main() {
  test('value reads; listeners hear changes; nothing watched without them', () {
    final count = state((ref) => 0);
    var created = 0;
    final doubled = family((int k) {
      created++;
      return derived((ref) => ref.watch(count) * k);
    });
    final c = OrvoContainer();
    final listenable = c.listenable(doubled(2));
    expect(listenable.value, 0);
    var heard = 0;
    void listener() => heard++;
    listenable.addListener(listener);
    c.set(count.to(3));
    expect(heard, 1);
    expect(listenable.value, 6);
    listenable.removeListener(listener);
    c.set(count.to(4));
    expect(heard, 1);
    expect(created, 1);
    c.dispose();
  });

  testWidgets('ValueListenableBuilder rebuilds', (tester) async {
    final name = state((ref) => 'ada');
    late OrvoContainer container;
    await tester.pumpWidget(
      OrvoScope(
        child: Builder(
          builder: (context) {
            container = OrvoScope.containerOf(context);
            return ValueListenableBuilder<String>(
              valueListenable: container.listenable(name),
              builder: (context, value, _) =>
                  Text(value, textDirection: TextDirection.ltr),
            );
          },
        ),
      ),
    );
    expect(find.text('ada'), findsOneWidget);
    container.set(name.to('grace'));
    await tester.pump();
    await tester.pump();
    expect(find.text('grace'), findsOneWidget);
  });
}
