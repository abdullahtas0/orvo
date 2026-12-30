// INV-70, ADR-0049: with keepPrevious: false, a widget never builds with the
// data of old inputs, also when they changed while nothing watched the value
// or only a hidden widget did (#85).
@Tags(['flutter'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';

void main() {
  late List<String> builds;
  late StateDef<String> user;
  late OrvoContainer container;

  AsyncDerivedDef<String> mailOf({required bool keepPrevious}) =>
      query<String>((ref) async {
        final name = ref.watch(user);
        await Future<void>.delayed(const Duration(seconds: 1));
        return 'mail of $name';
      }, keepPrevious: keepPrevious);

  setUp(() {
    builds = [];
    user = state((ref) => 'ann');
  });

  Widget app(AsyncDerivedDef<String> mail, {bool open = true, bool on = true}) {
    return OrvoScope(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (context) {
            container = OrvoScope.containerOf(context);
            return TickerMode(
              enabled: on,
              child: open ? _Mail(mail, user, builds) : const SizedBox(),
            );
          },
        ),
      ),
    );
  }

  testWidgets('a widget mounted after the input changed while nothing watched '
      'does not build with the old data', (tester) async {
    final mail = mailOf(keepPrevious: false);
    await tester.pumpWidget(app(mail));
    await tester.pump(const Duration(seconds: 2));
    expect(builds.last, 'ann: mail of ann');

    await tester.pumpWidget(app(mail, open: false));
    await tester.pump();
    builds.clear();
    container.set(user.to('bob'));
    await tester.pumpWidget(app(mail));
    expect(builds.first, 'bob: null');
    await tester.pump(const Duration(seconds: 2));
    expect(builds.last, 'bob: mail of bob');
    expect(builds, isNot(contains('bob: mail of ann')));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  });

  testWidgets('a hidden widget shown after the input changed does not build '
      'with the old data', (tester) async {
    final mail = mailOf(keepPrevious: false);
    await tester.pumpWidget(app(mail));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(app(mail, on: false));
    await tester.pump();
    builds.clear();
    container.set(user.to('bob'));
    await tester.pump();
    await tester.pumpWidget(app(mail));
    await tester.pump(const Duration(seconds: 2));
    expect(builds.last, 'bob: mail of bob');
    expect(builds, isNot(contains('bob: mail of ann')));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  });

  testWidgets('by default the old data stays while the new loads (INV-30)', (
    tester,
  ) async {
    final mail = mailOf(keepPrevious: true);
    await tester.pumpWidget(app(mail));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(app(mail, open: false));
    await tester.pump();
    builds.clear();
    container.set(user.to('bob'));
    await tester.pumpWidget(app(mail));
    expect(builds.first, 'bob: mail of ann');
    await tester.pump(const Duration(seconds: 2));
    expect(builds.last, 'bob: mail of bob');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  });
}

class _Mail extends OrvoWidget {
  const _Mail(this.mail, this.user, this.builds);
  final AsyncDerivedDef<String> mail;
  final StateDef<String> user;
  final List<String> builds;

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(mail);
    final line = '${ref.read(user)}: ${value.valueOrNull}';
    builds.add(line);
    return Text(line);
  }
}
