// What the quick fixes and the assist change, on parsed code.
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:orvo_lint/src/edits.dart';
import 'package:test/test.dart';

/// The first node of type [T] in [source] that passes [where].
T first<T extends AstNode>(String source, [bool Function(T)? where]) {
  final unit = parseString(content: source).unit;
  T? found;
  unit.accept(
    _Finder<T>((n) {
      if (where == null || where(n)) found ??= n;
    }),
  );
  return found!;
}

/// The call to [name] in [source].
MethodInvocation call(String source, String name) =>
    first<MethodInvocation>(source, (m) => m.methodName.name == name);

class _Finder<T extends AstNode> extends GeneralizingAstVisitor<void> {
  _Finder(this.onFound);
  final void Function(T) onFound;

  @override
  void visitNode(AstNode node) {
    if (node is T) onFound(node);
    super.visitNode(node);
  }
}

void main() {
  test('addPolicy: drop for a tap, restart for typing, with the prefix', () {
    String fixed(String source, {required bool typing}) =>
        apply(source, addPolicy(call(source, 'action'), typing: typing));
    expect(
      fixed('final a = action((ref, int x) async {});', typing: false),
      'final a = action((ref, int x) async {}, '
      'concurrency: Concurrency.drop);',
    );
    expect(
      fixed("final a = o.action(f, name: 'a');", typing: true),
      "final a = o.action(f, name: 'a', "
      'concurrency: o.Concurrency.restart);',
    );
  });

  group('use read', () {
    test('watch becomes read', () {
      const source = 'f() => button(onPressed: () => ref.watch(count));';
      expect(
        apply(source, watchToRead(call(source, 'watch'))),
        'f() => button(onPressed: () => ref.read(count));',
      );
    });
  });

  test('pass the abort trigger to an http request', () {
    const source = "final v = action((ref, Uri u) => send('GET', u));";
    expect(
      apply(
        source,
        addArgument(
          call(source, 'send').argumentList,
          'abortTrigger',
          'ref.cancelSignal.whenCancelled',
        ),
      ),
      "final v = action((ref, Uri u) => send('GET', u, "
      'abortTrigger: ref.cancelSignal.whenCancelled));',
    );
  });

  group('pass cancelSignal', () {
    String fix(String source) => apply(
      source,
      addCancelSignal(call(source, 'load').argumentList, 'cancel', 'ref'),
    );

    test('no arguments', () {
      expect(
        fix('final v = asyncDerived((ref) => api.load());'),
        'final v = asyncDerived((ref) => api.load(cancel: ref.cancelSignal));',
      );
    });

    test('after other arguments', () {
      expect(
        fix('final v = asyncDerived((ref) => api.load(1, page: 2));'),
        'final v = asyncDerived((ref) => api.load(1, page: 2, cancel: ref.cancelSignal));',
      );
    });

    test('with a trailing comma', () {
      expect(
        fix('final v = asyncDerived((ref) => api.load(\n  1,\n));'),
        'final v = asyncDerived((ref) => api.load(\n  1,\ncancel: ref.cancelSignal, ));',
      );
    });

    test('the callback names its ref', () {
      final callback = first<FunctionExpression>(
        'final v = asyncDerived((r) => api.load());',
      );
      expect(refName(callback), 'r');
    });
  });

  group('convert to OrvoWidget', () {
    test('a StatelessWidget', () {
      const source = '''
class Title extends StatelessWidget {
  const Title({super.key});

  @override
  Widget build(BuildContext context) => const Text('hi');
}
''';
      expect(apply(source, toOrvoWidget(first<ClassDeclaration>(source))!), '''
class Title extends OrvoWidget {
  const Title({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => const Text('hi');
}
''');
    });

    test("a riverpod ConsumerWidget", () {
      const source = '''
class Title extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) => Text(ref.watch(name));
}
''';
      expect(apply(source, toOrvoWidget(first<ClassDeclaration>(source))!), '''
class Title extends OrvoWidget {
  @override
  Widget build(BuildContext context, Ref ref) => Text(ref.watch(name));
}
''');
    });

    test('other classes are not offered', () {
      expect(
        toOrvoWidget(
          first<ClassDeclaration>('class A extends StatefulWidget {}'),
        ),
        isNull,
      );
      expect(toOrvoWidget(first<ClassDeclaration>('class A {}')), isNull);
    });
  });

  group('invalidate to refresh', () {
    test('an async arrow', () {
      const source =
          'f() => x(onRefresh: () async => ref.invalidate(cases), child: c);';
      final f = first<FunctionExpression>(source, (f) => f.body.isAsynchronous);
      expect(
        apply(source, invalidateToRefresh(f, call(source, 'invalidate'))),
        'f() => x(onRefresh: () => ref.refresh(cases), child: c);',
      );
    });

    test('a block', () {
      const source = 'f() => x(onRefresh: () async { ref.invalidate(a(1)); });';
      final f = first<FunctionExpression>(source, (f) => f.body.isAsynchronous);
      expect(
        apply(source, invalidateToRefresh(f, call(source, 'invalidate'))),
        'f() => x(onRefresh: () => ref.refresh(a(1)));',
      );
    });
  });
}
