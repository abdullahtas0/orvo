// ignore_for_file: non_constant_identifier_names
// The rules, against a small stand-in for package:orvo.
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:orvo_lint/src/rules.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(WatchInEventHandlerTest);
    defineReflectiveTests(DefinitionInBuildTest);
    defineReflectiveTests(MissingCancelSignalTest);
    defineReflectiveTests(AsyncDataOnlySwitchTest);
    defineReflectiveTests(InlineSelectTest);
    defineReflectiveTests(RefreshWithoutWaitTest);
    defineReflectiveTests(SideEffectInDerivedTest);
    defineReflectiveTests(WatchFieldInLoadTest);
    defineReflectiveTests(ActionWithoutPolicyTest);
  });
}

const _orvo = r'''
import 'dart:async';
abstract class NodeDef<T> {}
class Def<T> extends NodeDef<T> {
  StateWrite<T> to(T value) => StateWrite<T>();
}
class StateWrite<T> {}
class CancelSignal {}
abstract interface class Ref {
  T watch<T>(NodeDef<T> def);
  T read<T>(NodeDef<T> def);
  void set(StateWrite<Object?> write);
  void update<T>(NodeDef<T> def, T Function(T current) update);
  Future<T?> run<A, T>(ActionDef<A, T> action, A argument);
  Future<T> runOrThrow<A, T>(ActionDef<A, T> action, A argument);
}
abstract interface class AsyncRef implements Ref {
  CancelSignal get cancelSignal;
}
abstract interface class ActionRef implements Ref {
  CancelSignal get cancelSignal;
}
Def<T> state<T>(T Function(Ref ref) initial) => Def<T>();
Def<T> derived<T>(T Function(Ref ref) compute) => Def<T>();
Def<T> asyncDerived<T>(Future<T> Function(AsyncRef ref) compute) => Def<T>();
class ActionDef<A, T> extends Def<AsyncValue<T>> {}
class Concurrency {
  const Concurrency();
  static const concurrent = Concurrency();
  static const drop = Concurrency();
}
ActionDef<A, T> action<A, T>(
  FutureOr<T> Function(ActionRef ref, A argument) body, {
  Concurrency concurrency = Concurrency.concurrent,
  String? name,
}) => ActionDef<A, T>();
ActionDef<Null, T> task<T>(
  FutureOr<T> Function(ActionRef ref) body, {
  Concurrency concurrency = Concurrency.concurrent,
}) => ActionDef<Null, T>();
Def<T> query<T>(Future<T> Function(AsyncRef ref) load) => Def<T>();
extension ActionControls on Ref {
  Future<T?> trigger<T>(ActionDef<Null, T> action) async => null;
  Future<T> triggerOrThrow<T>(ActionDef<Null, T> action) => throw StateError('');
  Future<Object?> attempt<A, T>(ActionDef<A, T> action, A argument) async => null;
  Future<Object?> attemptTrigger<T>(ActionDef<Null, T> action) async => null;
}
extension QueryData on Ref {
  bool setData<T>(NodeDef<Object?> def, T Function(T current) update) => false;
}
extension RefListen on Ref {
  void Function() listen<T>(
    NodeDef<T> def,
    void Function(T? previous, T next) listener,
  ) => () {};
}
extension AsyncControls on Ref {
  void invalidate(NodeDef<Object?> target) {}
  Future<Object?> refresh<T>(NodeDef<T> def) async => null;
}
extension NodeDefSelect<T> on NodeDef<T> {
  Def<R> select<R>(R Function(T value) selector) => Def<R>();
}
sealed class AsyncValue<T> {
  const AsyncValue();
  bool get hasValue => false;
  bool get isLoading => false;
  Object? get error => null;
  T get requireValue => throw StateError('none');
  T? get valueOrNull => null;
}
final class AsyncData<T> extends AsyncValue<T> {
  const AsyncData(this.value);
  final T value;
}
final class AsyncLoading<T> extends AsyncValue<T> {
  const AsyncLoading({this.previous});
  final AsyncData<T>? previous;
}
final class AsyncError<T> extends AsyncValue<T> {
  const AsyncError(this.error);
  @override
  final Object error;
}
final class AsyncIdle<T> extends AsyncValue<T> {
  const AsyncIdle();
}
''';

const _dio = r'''
class CancelToken {
  void cancel() {}
}
class Dio {
  Future<int> get(String path, {CancelToken? cancelToken}) async => 1;
}
''';

const _http = r'''
class AbortableRequest {
  AbortableRequest(String method, Uri url, {Future<void>? abortTrigger});
}
''';

/// The offset of [needle] in [source].
int at(String source, String needle) {
  final i = source.indexOf(needle);
  if (i < 0) throw ArgumentError('$needle not in source');
  return i;
}

abstract class _OrvoTest extends AnalysisRuleTest {
  @override
  void setUp() {
    newPackage('orvo').addFile('lib/orvo.dart', _orvo);
    newPackage('dio').addFile('lib/dio.dart', _dio);
    newPackage('http').addFile('lib/http.dart', _http);
    super.setUp();
  }
}

@reflectiveTest
class WatchInEventHandlerTest extends _OrvoTest {
  @override
  void setUp() {
    rule = WatchInEventHandler();
    super.setUp();
  }

  Future<void> test_watch_in_on_pressed() async {
    const source = r'''
import 'package:orvo/orvo.dart';
final count = state((ref) => 0);
void button({void Function()? onPressed}) {}
void build(Ref ref) {
  button(onPressed: () => ref.watch(count));
}
''';
    await assertDiagnostics(source, [lint(at(source, 'watch(count)'), 5)]);
  }

  Future<void> test_watch_in_build_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
final count = state((ref) => 0);
void text(Object? value) {}
void build(Ref ref) {
  text(ref.watch(count));
}
''');
  }

  Future<void> test_read_in_on_pressed_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
final count = state((ref) => 0);
void button({void Function()? onPressed}) {}
void build(Ref ref) {
  button(onPressed: () => ref.read(count));
}
''');
  }

  Future<void> test_another_watch_method_is_not_orvo() async {
    await assertNoDiagnostics(r'''
class Stopwatch { void watch() {} }
void button({void Function()? onPressed}) {}
void build(Stopwatch s) {
  button(onPressed: () => s.watch());
}
''');
  }
}

@reflectiveTest
class DefinitionInBuildTest extends _OrvoTest {
  @override
  void setUp() {
    rule = DefinitionInBuild();
    super.setUp();
  }

  Future<void> test_state_in_build() async {
    const source = r'''
import 'package:orvo/orvo.dart';
class Page {
  Object build() {
    final local = state((ref) => 0);
    return local;
  }
}
''';
    await assertDiagnostics(source, [lint(at(source, 'state(('), 5)]);
  }

  Future<void> test_top_level_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
final count = state((ref) => 0);
class Page {
  Object build() => count;
}
''');
  }

  Future<void> test_other_methods_are_fine() async {
    // Tests and factories create definitions in functions on purpose.
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
class Setup {
  Object create() => state((ref) => 0);
}
''');
  }
}

@reflectiveTest
class MissingCancelSignalTest extends _OrvoTest {
  @override
  void setUp() {
    rule = MissingCancelSignal();
    super.setUp();
  }

  Future<void> test_missing_in_async_derived() async {
    const source = r'''
import 'package:orvo/orvo.dart';
class Api {
  Future<int> load({CancelSignal? cancel}) async => 1;
}
final api = Api();
final value = asyncDerived((ref) async => api.load());
''';
    await assertDiagnostics(source, [lint(at(source, 'load()'), 4)]);
  }

  Future<void> test_passing_null_on_purpose_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
class Api {
  Future<int> load({CancelSignal? cancel}) async => 1;
}
final api = Api();
final value = asyncDerived((ref) => api.load(cancel: null));
''');
  }

  Future<void> test_given_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
class Api {
  Future<int> load({CancelSignal? cancel}) async => 1;
}
final api = Api();
final value = asyncDerived((ref) => api.load(cancel: ref.cancelSignal));
''');
  }

  Future<void> test_in_action() async {
    const source = r'''
import 'package:orvo/orvo.dart';
class Api {
  Future<int> save(int n, {CancelSignal? cancel}) async => n;
}
final api = Api();
final save = action((ref, int n) => api.save(n));
''';
    await assertDiagnostics(source, [lint(at(source, 'save(n)'), 4)]);
  }

  Future<void> test_dio_cancel_token() async {
    const source = r'''
import 'package:orvo/orvo.dart';
import 'package:dio/dio.dart';
final dio = Dio();
final value = asyncDerived((ref) => dio.get('/bookings'));
''';
    await assertDiagnostics(source, [lint(at(source, 'get('), 3)]);
  }

  Future<void> test_dio_with_token_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
import 'package:dio/dio.dart';
final dio = Dio();
final value = asyncDerived((ref) {
  final token = CancelToken();
  return dio.get('/bookings', cancelToken: token);
});
''');
  }

  Future<void> test_http_abort_trigger() async {
    const source = r'''
import 'package:orvo/orvo.dart';
import 'package:http/http.dart';
final send = action((ref, Uri url) async {
  AbortableRequest('GET', url);
});
''';
    await assertDiagnostics(source, [
      lint(at(source, 'AbortableRequest('), 16),
    ]);
  }

  Future<void> test_an_own_abort_trigger_parameter_is_not_http() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
class Api {
  Future<int> load({Future<void>? abortTrigger}) async => 1;
}
final api = Api();
final value = asyncDerived((ref) => api.load());
''');
  }

  Future<void> test_in_task() async {
    const source = r'''
import 'package:orvo/orvo.dart';
class Api {
  Future<void> signOut({CancelSignal? cancel}) async {}
}
final api = Api();
final signOut = task((ref) => api.signOut());
''';
    await assertDiagnostics(source, [lint(at(source, 'signOut()'), 7)]);
  }

  Future<void> test_outside_orvo_callbacks_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
class Api {
  Future<int> load({CancelSignal? cancel}) async => 1;
}
Future<int> f(Api api) => api.load();
''');
  }
}

@reflectiveTest
class AsyncDataOnlySwitchTest extends _OrvoTest {
  @override
  void setUp() {
    rule = AsyncDataOnlySwitch();
    super.setUp();
  }

  Future<void> test_data_only_expression() async {
    const source = r'''
import 'package:orvo/orvo.dart';
String show(AsyncValue<int> v) => switch (v) {
  AsyncData(:final value) => '$value',
  AsyncError() => 'error',
  _ => 'spinner',
};
''';
    await assertDiagnostics(source, [lint(at(source, 'switch'), 6)]);
  }

  Future<void> test_data_only_statement() async {
    const source = r'''
import 'package:orvo/orvo.dart';
String show(AsyncValue<int> v) {
  switch (v) {
    case AsyncData(:final value):
      return '$value';
    case AsyncLoading():
      return 'spinner';
    default:
      return 'error';
  }
}
''';
    await assertDiagnostics(source, [lint(at(source, 'switch'), 6)]);
  }

  Future<void> test_has_value_first_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
String show(AsyncValue<int> v) => switch (v) {
  AsyncValue(hasValue: true, :final requireValue) => '$requireValue',
  AsyncError() => 'error',
  _ => 'spinner',
};
''');
  }

  Future<void> test_previous_in_loading_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
String show(AsyncValue<int> v) => switch (v) {
  AsyncData(:final value) => '$value',
  AsyncLoading(:final previous?) => '${previous.value}',
  _ => 'spinner',
};
''');
  }

  Future<void> test_value_or_null_in_a_body_is_fine() async {
    await assertNoDiagnostics(r'''
import 'package:orvo/orvo.dart';
String show(AsyncValue<int> v) => switch (v) {
  AsyncData(:final value) => '$value',
  _ => '${v.valueOrNull ?? 'spinner'}',
};
''');
  }

  Future<void> test_other_types_are_fine() async {
    await assertNoDiagnostics(r'''
sealed class Result {}
class AsyncData extends Result {}
class Other extends Result {}
String show(Result r) => switch (r) {
  AsyncData() => 'data',
  _ => 'other',
};
''');
  }
}

@reflectiveTest
class InlineSelectTest extends _OrvoTest {
  @override
  void setUp() {
    rule = InlineSelect();
    super.setUp();
  }

  Future<void> test_inline_in_derived() async {
    const source = r"""
import 'package:orvo/orvo.dart';
final source = state((ref) => 0);
final reader = derived((ref) => ref.watch(source.select((v) => v + 1)));
""";
    await assertDiagnostics(source, [lint(at(source, '(v) => v + 1'), 12)]);
  }

  Future<void> test_inline_in_build() async {
    const source = r"""
import 'package:orvo/orvo.dart';
final source = state((ref) => 0);
class Screen {
  int build(Ref ref) => ref.watch(source.select((v) => v + 1));
}
""";
    await assertDiagnostics(source, [lint(at(source, '(v) => v + 1'), 12)]);
  }

  Future<void> test_tear_off_is_fine() async {
    await assertNoDiagnostics(r"""
import 'package:orvo/orvo.dart';
final source = state((ref) => 0);
int next(int v) => v + 1;
final reader = derived((ref) => ref.watch(source.select(next)));
""");
  }

  Future<void> test_once_at_the_top_level_is_fine() async {
    await assertNoDiagnostics(r"""
import 'package:orvo/orvo.dart';
final source = state((ref) => 0);
final next = source.select((v) => v + 1);
""");
  }

  Future<void> test_another_select_is_not_orvo() async {
    await assertNoDiagnostics(r"""
import 'package:orvo/orvo.dart';
class Picker { int select(int Function(int) f) => f(0); }
final reader = derived((ref) => Picker().select((v) => v + 1));
""");
  }
}

@reflectiveTest
class RefreshWithoutWaitTest extends _OrvoTest {
  @override
  void setUp() {
    rule = RefreshWithoutWait();
    super.setUp();
  }

  static const _setup = r"""
import 'package:orvo/orvo.dart';
final cases = asyncDerived((ref) async => 1);
class RefreshIndicator {
  RefreshIndicator({required Future<void> Function() onRefresh});
}
""";

  Future<void> test_async_arrow() async {
    const source =
        '$_setup'
        'f(Ref ref) => RefreshIndicator(onRefresh: () async => ref.invalidate(cases));\n';
    const closure = '() async => ref.invalidate(cases)';
    await assertDiagnostics(source, [
      lint(at(source, closure), closure.length),
    ]);
  }

  Future<void> test_async_block() async {
    const source =
        '$_setup'
        'f(Ref ref) => RefreshIndicator(onRefresh: () async {\n'
        '  ref.invalidate(cases);\n'
        '});\n';
    const closure = '() async {\n  ref.invalidate(cases);\n}';
    await assertDiagnostics(source, [
      lint(at(source, closure), closure.length),
    ]);
  }

  Future<void> test_refresh_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'f(Ref ref) => RefreshIndicator(onRefresh: () => ref.refresh(cases));\n',
    );
  }

  Future<void> test_invalidate_and_more_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'f(Ref ref) => RefreshIndicator(onRefresh: () async {\n'
      '  ref.invalidate(cases);\n'
      '  await ref.refresh(cases);\n'
      '});\n',
    );
  }
}

@reflectiveTest
class SideEffectInDerivedTest extends _OrvoTest {
  @override
  void setUp() {
    rule = SideEffectInDerived();
    super.setUp();
  }

  static const _setup = r"""
import 'package:orvo/orvo.dart';
final count = state((ref) => 0);
final save = action((ActionRef ref, int n) async => n);
final sync = task((ref) async => 0);
void later(void Function() f) {}
""";

  Future<void> test_set() async {
    const source =
        '$_setup'
        'final d = derived((ref) {\n'
        '  ref.set(count.to(1));\n'
        '  return 0;\n'
        '});\n';
    await assertDiagnostics(source, [lint(at(source, 'set(count'), 3)]);
  }

  Future<void> test_update_in_arrow() async {
    const source =
        '$_setup'
        'final d = derived((ref) => ref.update(count, (c) => c + 1));\n';
    await assertDiagnostics(source, [lint(at(source, 'update('), 6)]);
  }

  Future<void> test_run() async {
    const source =
        '$_setup'
        'final d = derived((ref) {\n'
        '  ref.run(save, 1);\n'
        '  return 0;\n'
        '});\n';
    await assertDiagnostics(source, [lint(at(source, 'run(save'), 3)]);
  }

  Future<void> test_trigger() async {
    const source =
        '$_setup'
        'final d = derived((ref) {\n'
        '  ref.trigger(sync);\n'
        '  return 0;\n'
        '});\n';
    await assertDiagnostics(source, [lint(at(source, 'trigger(sync'), 7)]);
  }

  Future<void> test_listen() async {
    const source =
        '$_setup'
        'final d = derived((ref) {\n'
        '  ref.listen(count, (a, b) {});\n'
        '  return 0;\n'
        '});\n';
    await assertDiagnostics(source, [lint(at(source, 'listen(count'), 6)]);
  }

  Future<void> test_in_action_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final a = action((ActionRef ref, int n) async => ref.set(count.to(n)));\n',
    );
  }

  Future<void> test_set_data() async {
    const source =
        '$_setup'
        'final q = asyncDerived((ref) async => 0);\n'
        'final d = derived((ref) {\n'
        '  ref.setData(q, (int c) => c + 1);\n'
        '  return 0;\n'
        '});\n';
    await assertDiagnostics(source, [lint(at(source, 'setData(q'), 7)]);
  }

  Future<void> test_set_data_in_action_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = asyncDerived((ref) async => 0);\n'
      'final a = action((ActionRef ref, int n) async {\n'
      '  ref.setData(q, (int c) => c + n);\n'
      '});\n',
    );
  }

  Future<void> test_prefixed_import() async {
    const source = r'''
import 'package:orvo/orvo.dart' as orvo;
final count = orvo.state((ref) => 0);
final d = orvo.derived((ref) {
  ref.set(count.to(1));
  return 0;
});
''';
    await assertDiagnostics(source, [lint(at(source, 'set(count'), 3)]);
  }

  Future<void> test_in_async_derived_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final a = asyncDerived((ref) async {\n'
      '  ref.set(count.to(1));\n'
      '  return 0;\n'
      '});\n',
    );
  }

  Future<void> test_in_nested_closure_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final d = derived((ref) {\n'
      '  later(() => ref.set(count.to(1)));\n'
      '  return 0;\n'
      '});\n',
    );
  }

  Future<void> test_invalidate_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final d = derived((ref) {\n'
      '  ref.invalidate(count);\n'
      '  return 0;\n'
      '});\n',
    );
  }

  Future<void> test_another_set_is_not_orvo() async {
    await assertNoDiagnostics(
      '$_setup'
      'class My { void set(Object o) {} }\n'
      'final d = derived((ref) {\n'
      '  My().set(1);\n'
      '  return 0;\n'
      '});\n',
    );
  }
}

@reflectiveTest
class WatchFieldInLoadTest extends _OrvoTest {
  @override
  void setUp() {
    rule = WatchFieldInLoad();
    super.setUp();
  }

  static const _setup = r"""
import 'package:orvo/orvo.dart';
class Me {
  Me(this.id);
  final String id;
}
class Equal {
  Equal(this.id);
  final String id;
  @override
  bool operator ==(Object other) => other is Equal && other.id == id;
  @override
  int get hashCode => id.hashCode;
}
class Todos {
  Future<String> list() async => '';
  String get path => '';
}
class V1 {
  final todos = Todos();
}
class Api {
  final todos = Todos();
  final Todos? maybeTodos = null;
  final v1 = V1();
  final equal = Equal('a');
  final base = 'a';
  Future<String> fetch() async => '';
}
enum Mode { a, b }
String pickId(Me m) => m.id;
final me = state((ref) => Me('a'));
final maybe = state<Me?>((ref) => null);
final equal = state((ref) => Equal('a'));
final api = state((ref) => Api());
final name = state((ref) => 'a');
final mode = state((ref) => Mode.a);
final loaded = state<AsyncValue<int>>((ref) => const AsyncIdle());
""";

  Future<void> test_field_in_query() async {
    const source =
        '$_setup'
        'final q = query((ref) async => ref.watch(me).id);\n';
    const access = 'ref.watch(me).id';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_null_aware_field() async {
    const source =
        '$_setup'
        'final q = query((ref) async => ref.watch(maybe)?.id);\n';
    const access = 'ref.watch(maybe)?.id';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_field_in_async_derived() async {
    const source =
        '$_setup'
        'final q = asyncDerived((ref) async {\n'
        '  final id = ref.watch(me).id;\n'
        '  return id;\n'
        '});\n';
    const access = 'ref.watch(me).id';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_type_with_equals_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(equal).id);\n',
    );
  }

  Future<void> test_method_call_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) => ref.watch(api).fetch());\n',
    );
  }

  Future<void> test_method_on_a_field_without_equals_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(api).todos.list());\n',
    );
  }

  Future<void> test_method_on_a_nullable_field_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(api).maybeTodos!.list());\n',
    );
  }

  Future<void> test_null_aware_method_on_a_field_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(api).maybeTodos?.list());\n',
    );
  }

  Future<void> test_method_on_a_nested_field_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(api).v1.todos.list());\n',
    );
  }

  Future<void> test_method_on_a_parenthesized_field_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => (ref.watch(api).todos).list());\n',
    );
  }

  Future<void> test_method_on_a_field_with_equals() async {
    const source =
        '$_setup'
        'final q = query((ref) async => ref.watch(api).equal.toString());\n';
    const access = 'ref.watch(api).equal';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_method_on_a_string_field() async {
    const source =
        '$_setup'
        'final q = query((ref) async => ref.watch(api).base.toLowerCase());\n';
    const access = 'ref.watch(api).base';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_data_read_through_a_field() async {
    const source =
        '$_setup'
        'final q = query((ref) async => ref.watch(api).todos.path);\n';
    const access = 'ref.watch(api).todos';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_method_on_data_of_a_nested_field() async {
    const source =
        '$_setup'
        'final q = query((ref) async => ref.watch(api).todos.path.toLowerCase());\n';
    const access = 'ref.watch(api).todos';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_field_passed_as_an_argument() async {
    const source =
        '$_setup'
        'final q = query((ref) async => [].contains(ref.watch(api).todos));\n';
    const access = 'ref.watch(api).todos';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_select_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(me.select(pickId)));\n',
    );
  }

  Future<void> test_in_derived_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final d = derived((ref) => ref.watch(me).id);\n',
    );
  }

  Future<void> test_in_build_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'class Screen {\n'
      '  String build(Ref ref) => ref.watch(me).id;\n'
      '}\n',
    );
  }

  Future<void> test_in_action_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final a = action((ActionRef ref, int n) async => ref.watch(me).id);\n',
    );
  }

  Future<void> test_action_inside_a_load_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((outer) async =>\n'
      '    action((ActionRef ref, int n) async => ref.watch(me).id));\n',
    );
  }

  Future<void> test_plain_closure_inside_a_load() async {
    const source =
        '$_setup'
        'final q = query((ref) async => [1].map((_) => ref.watch(me).id));\n';
    const access = 'ref.watch(me).id';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_prefixed_import() async {
    const source = r'''
import 'package:orvo/orvo.dart' as orvo;
class Me {
  Me(this.id);
  final String id;
}
final me = orvo.state((ref) => Me('a'));
final q = orvo.query((ref) async => ref.watch(me).id);
''';
    const access = 'ref.watch(me).id';
    await assertDiagnostics(source, [lint(at(source, access), access.length)]);
  }

  Future<void> test_core_and_enum_types_are_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(name).length);\n'
      'final r = query((ref) async => ref.watch(mode).index);\n',
    );
  }

  Future<void> test_async_value_is_fine() async {
    await assertNoDiagnostics(
      '$_setup'
      'final q = query((ref) async => ref.watch(loaded).hasValue);\n',
    );
  }
}

@reflectiveTest
class ActionWithoutPolicyTest extends _OrvoTest {
  @override
  void setUp() {
    rule = ActionWithoutPolicy();
    super.setUp();
  }

  static const _use = r'''
void button({
  void Function()? onPressed,
  void Function()? onCreate,
  void Function(String)? onChanged,
}) {}
Future<void> send(int amount) async {}
bool isBusy(void state) => false;
void build(Ref ref, bool valid) {
''';

  /// [definition] of `pay`, and [body] of a build method that uses it.
  String app(String definition, String body) =>
      "import 'package:orvo/orvo.dart';\n$definition\n$_use  $body\n}\n";

  static const _pay = 'final pay = action((ref, int a) async => send(a));';

  Future<void> reports(String definition, String body) {
    final source = app(definition, body);
    final call = source.indexOf('pay', source.indexOf(_use) + _use.length);
    return assertDiagnostics(source, [lint(call, 3)]);
  }

  Future<void> silent(String definition, String body) =>
      assertNoDiagnostics(app(definition, body));

  Future<void> test_async_action_started_by_a_tap() =>
      reports(_pay, 'button(onPressed: () => ref.run(pay, 1));');

  // One analysis per test: a second one in the same test sees the first
  // file's content.
  Future<void> test_run_or_throw() =>
      reports(_pay, 'button(onPressed: () => ref.runOrThrow(pay, 1));');

  Future<void> test_attempt() =>
      reports(_pay, 'button(onPressed: () => ref.attempt(pay, 1));');

  Future<void> test_task() => reports(
    'final pay = task((ref) async => send(1));',
    'button(onPressed: () { ref.trigger(pay); });',
  );

  Future<void> test_returns_a_future_without_async() => reports(
    'final pay = action((ref, int a) => send(a));',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_typing() =>
      reports(_pay, 'button(onChanged: (text) => ref.run(pay, 1));');

  Future<void> test_policy_drop() => silent(
    'final pay = action((ref, int a) async => send(a), '
        'concurrency: Concurrency.drop);',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_policy_concurrent() => silent(
    'final pay = action((ref, int a) async => send(a), '
        'concurrency: Concurrency.concurrent);',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_synchronous_write() => silent(
    'final count = state((ref) => 0);\n'
        'final pay = action((ref, int a) => ref.set(count.to(a)));',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_synchronous_block() => silent(
    'final count = state((ref) => 0);\n'
        'final pay = action((ref, int a) { ref.set(count.to(a)); });',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_synchronous_early_return() => silent(
    'final count = state((ref) => 0);\n'
        'final pay = action((ref, int a) { if (a == 0) return; ref.set(count.to(a)); });',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_synchronous_cascade() => silent(
    'final count = state((ref) => 0);\n'
        'final pay = action((ref, int a) => ref\n'
        '  ..set(count.to(a))\n'
        '  ..update(count, (n) => n + 1));',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_on_create_runs_once() =>
      silent(_pay, 'button(onCreate: () => ref.run(pay, 1));');

  Future<void> test_not_started_by_an_event() =>
      silent(_pay, 'ref.run(pay, 1);');

  Future<void> test_button_disabled_while_it_runs() => silent(
    _pay,
    'button(onPressed: isBusy(ref.watch(pay)) ? null : '
    '() => ref.run(pay, 1));',
  );

  Future<void> test_button_disabled_through_variables() => silent(
    _pay,
    'final state = ref.watch(pay);\n'
    '  final busy = isBusy(state);\n'
    '  button(onPressed: valid && !busy ? () => ref.run(pay, 1) : null);',
  );

  Future<void> test_button_disabled_through_an_assignment() => silent(
    _pay,
    'late final bool busy;\n'
    '  busy = isBusy(ref.watch(pay));\n'
    '  button(onPressed: busy ? null : () => ref.run(pay, 1));',
  );

  Future<void> test_variable_assigned_something_else_last() {
    const body =
        'var busy = isBusy(ref.watch(pay));\n'
        '  busy = !valid;\n'
        '  button(onPressed: busy ? null : () => ref.run(pay, 1));';
    final source = app(_pay, body);
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  Future<void> test_variable_assigned_after_the_button() => silent(
    _pay,
    'var busy = isBusy(ref.watch(pay));\n'
    '  button(onPressed: busy ? null : () => ref.run(pay, 1));\n'
    '  busy = !valid;',
  );

  Future<void> test_variable_assigned_in_the_condition() => silent(
    _pay,
    'var busy = false;\n'
    '  button(onPressed: (busy = isBusy(ref.watch(pay))) ? null : '
    '() => ref.run(pay, 1));\n'
    '  isBusy(busy);',
  );

  Future<void> test_parenthesized_definition() => reports(
    'final pay = (action((ref, int a) async => send(a)));',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_parenthesized_result() => silent(
    'final pay = action((ref, int a) => (true));',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_button_disabled_for_another_reason() =>
      reports(_pay, 'button(onPressed: valid ? () => ref.run(pay, 1) : null);');

  /// Watched for a progress indicator only: the button stays on.
  Future<void> test_watched_but_disabled_for_another_reason() {
    const body =
        'isBusy(ref.watch(pay));\n'
        '  button(onPressed: valid ? () => ref.run(pay, 1) : null);';
    final source = app(_pay, body);
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  Future<void> test_named_argument_first() => silent(
    'final count = state((ref) => 0);\n'
        "final pay = action(name: 'pay', (ref, int a) => ref.set(count.to(a)));",
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_factory_class() => silent(
    'abstract final class Make {\n'
        '  static ActionDef<Null, void> task(Future<void> Function(Ref) f) =>\n'
        '      ActionDef();\n'
        '}\n'
        'final pay = Make.task((ref) async {});',
    'button(onPressed: () => ref.trigger(pay));',
  );

  Future<void> test_own_action_function() => silent(
    'ActionDef<int, void> action(Future<void> Function(Ref, int) f) =>\n'
        '    ActionDef();\n'
        'final pay = action((ref, int a) async => send(a));',
    'button(onPressed: () => ref.run(pay, 1));',
  );

  Future<void> test_function_passed_as_handler() => reports(
    _pay,
    'void start() { ref.run(pay, 1); }\n'
    '  button(onPressed: start);',
  );

  Future<void> test_function_passed_under_another_condition() => reports(
    _pay,
    'void start() { ref.run(pay, 1); }\n'
    '  button(onPressed: valid ? start : null);',
  );

  Future<void> test_function_called_by_a_handler() => reports(
    _pay,
    'void start(Ref ref) => ref.run(pay, 1);\n'
    '  button(onPressed: () => start(ref));',
  );

  Future<void> test_function_not_started_by_an_event() => silent(
    _pay,
    'void start() { ref.run(pay, 1); }\n'
    '  start();\n'
    '  button(onCreate: start);',
  );

  Future<void> test_function_disabled_while_it_runs() => silent(
    _pay,
    'void start() { ref.run(pay, 1); }\n'
    '  button(onPressed: isBusy(ref.watch(pay)) ? null : start);',
  );

  Future<void> test_function_disabled_at_one_of_two_buttons() => reports(
    _pay,
    'void start() { ref.run(pay, 1); }\n'
    '  button(onPressed: isBusy(ref.watch(pay)) ? null : start);\n'
    '  button(onPressed: start);',
  );

  Future<void> test_method_passed_as_handler() {
    final source =
        "import 'package:orvo/orvo.dart';\n$_pay\n$_use}\n"
        'class Page {\n'
        '  Page(this.ref);\n'
        '  final Ref ref;\n'
        '  void _first() => ref.run(pay, 1);\n'
        '  void _second() => ref.run(pay, 2);\n'
        '  void other() => ref.run(pay, 3);\n'
        '  void build() {\n'
        '    button(onPressed: _first);\n'
        '    button(onPressed: this._second);\n'
        '  }\n'
        '}\n';
    return assertDiagnostics(source, [
      lint(at(source, 'pay, 1'), 3),
      lint(at(source, 'pay, 2'), 3),
    ]);
  }

  /// The handler itself does nothing while the action runs.
  Future<void> test_returns_early_while_it_runs() => silent(
    _pay,
    'button(onPressed: () {\n'
    '    if (isBusy(ref.read(pay))) return;\n'
    '    ref.run(pay, 1);\n'
    '  });',
  );

  Future<void> test_function_returns_early_while_it_runs() => silent(
    _pay,
    'void start() {\n'
    '    final busy = isBusy(ref.read(pay));\n'
    '    if (busy) return;\n'
    '    ref.run(pay, 1);\n'
    '  }\n'
    '  button(onPressed: start);',
  );

  Future<void> test_runs_only_when_not_running() => silent(
    _pay,
    'button(onPressed: () { if (!isBusy(ref.read(pay))) ref.run(pay, 1); });',
  );

  Future<void> test_checks_the_state_after_the_start() {
    const body =
        'button(onPressed: () {\n'
        '    ref.run(pay, 1);\n'
        '    if (isBusy(ref.read(pay))) return;\n'
        '  });';
    final source = app(_pay, body);
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  /// [body] of a handler, in which the action does not start twice.
  Future<void> handlerSilent(String body) =>
      silent(_pay, 'button(onPressed: () async { $body });');

  /// [body] of a handler, in which it can.
  Future<void> handlerReports(String body) {
    final source = app(_pay, 'button(onPressed: () async { $body });');
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  Future<void> test_handler_returns_while_loading() =>
      handlerSilent('if (ref.read(pay).isLoading) return; ref.run(pay, 1);');

  Future<void> test_handler_starts_if_not_loading() =>
      handlerSilent('if (!ref.read(pay).isLoading) ref.run(pay, 1);');

  Future<void> test_handler_starts_in_else_of_loading() => handlerSilent(
    'if (ref.read(pay).isLoading) { send(1); } else { ref.run(pay, 1); }',
  );

  Future<void> test_handler_state_in_a_local() => handlerSilent(
    'final now = ref.read(pay); if (now.isLoading) return; ref.run(pay, 1);',
  );

  Future<void> test_handler_starts_if_idle_and_valid() =>
      handlerSilent('if (valid && !ref.read(pay).isLoading) ref.run(pay, 1);');

  Future<void> test_handler_returns_if_invalid_or_loading() => handlerSilent(
    'if (!valid || ref.read(pay).isLoading) return; ref.run(pay, 1);',
  );

  Future<void> test_handler_returns_if_type_is_loading() => handlerSilent(
    'if (ref.read(pay) is AsyncLoading) return; ref.run(pay, 1);',
  );

  Future<void> test_handler_starts_if_type_is_idle() =>
      handlerSilent('if (ref.read(pay) is AsyncIdle) ref.run(pay, 1);');

  Future<void> test_handler_waits_before_the_check() => handlerSilent(
    'await send(1); if (ref.read(pay).isLoading) return; await ref.run(pay, 1);',
  );

  Future<void> test_handler_another_closure_waits() => handlerSilent(
    'if (ref.read(pay).isLoading) return; void later() async { await send(1); } later(); ref.run(pay, 1);',
  );

  Future<void> test_handler_starts_only_while_loading() =>
      handlerReports('if (ref.read(pay).isLoading) ref.run(pay, 1);');

  Future<void> test_handler_starts_in_else_of_not_loading() => handlerReports(
    'if (!ref.read(pay).isLoading) { send(1); } else { ref.run(pay, 1); }',
  );

  Future<void> test_handler_checks_another_part_of_the_state() =>
      handlerReports(
        'if (ref.read(pay).error != null) return; ref.run(pay, 1);',
      );

  Future<void> test_handler_starts_if_idle_or_valid() =>
      handlerReports('if (valid || !ref.read(pay).isLoading) ref.run(pay, 1);');

  Future<void> test_handler_returns_if_invalid_and_loading() => handlerReports(
    'if (!valid && ref.read(pay).isLoading) return; ref.run(pay, 1);',
  );

  Future<void> test_handler_starts_if_type_is_loading() =>
      handlerReports('if (ref.read(pay) is AsyncLoading) ref.run(pay, 1);');

  Future<void> test_handler_waits_after_the_check() => handlerReports(
    'if (ref.read(pay).isLoading) return; await send(1); ref.run(pay, 1);',
  );

  Future<void> test_handler_waits_after_the_read() => handlerReports(
    'final busy = ref.read(pay).isLoading; await send(1); if (busy) return; ref.run(pay, 1);',
  );

  Future<void> test_handler_waits_in_the_argument() => handlerReports(
    'if (ref.read(pay).isLoading) return; ref.run(pay, 1 + await Future.value(1));',
  );

  /// Read when the button was built: the second tap sees the same value.
  Future<void> test_handler_checks_a_read_of_the_build() {
    final source = app(
      _pay,
      'final busy = ref.read(pay).isLoading;\n'
      '  button(onPressed: () { if (busy) return; ref.run(pay, 1); });',
    );
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  /// The watch builds the button again when the action starts.
  Future<void> test_handler_checks_a_watch_of_the_build() => silent(
    _pay,
    'final busy = ref.watch(pay).isLoading;\n'
    '  button(onPressed: () { if (busy) return; ref.run(pay, 1); });',
  );

  Future<void> test_handler_starts_later_in_a_callback() => handlerReports(
    'if (ref.read(pay).isLoading) return; Future.delayed(Duration.zero, () { ref.run(pay, 1); });',
  );

  Future<void> test_handler_reads_before_a_callback() => handlerReports(
    'final now = ref.read(pay); Future.delayed(Duration.zero, () { if (now.isLoading) return; ref.run(pay, 1); });',
  );

  Future<void> test_handler_assigns_the_check_in_a_branch() => handlerReports(
    'var busy = false; if (valid) busy = ref.read(pay).isLoading; if (busy) return; ref.run(pay, 1);',
  );

  Future<void> test_handler_assigns_from_itself() => handlerReports(
    'var busy = false; busy = busy || ref.read(pay).isLoading; if (busy) return; ref.run(pay, 1);',
  );

  Future<void> test_handler_checks_in_the_callback() => handlerSilent(
    'Future.delayed(Duration.zero, () { '
    'if (ref.read(pay).isLoading) return; ref.run(pay, 1); });',
  );

  Future<void> test_caller_checks_and_the_function_starts_later() => reports(
    _pay,
    'void start(Ref ref) { Future.delayed(Duration.zero, () { '
    'ref.run(pay, 1); }); }\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(ref);\n'
    '  });',
  );

  /// Not in a function declaration, and no handler.
  Future<void> test_guard_in_a_top_level_callback() => silent(
    '$_pay\n'
        'final again = action((ref, bool stop) async {\n'
        '  if (stop) return;\n'
        '  await ref.run(pay, 1);\n'
        '});',
    '',
  );

  Future<void> test_handler_starts_again_in_a_loop() => handlerReports(
    'final busy = ref.read(pay).isLoading; '
    'for (var i = 0; i < 2; i++) { if (busy) return; ref.run(pay, 1); }',
  );

  Future<void> test_handler_checks_in_the_loop() => handlerSilent(
    'for (var i = 0; i < 2; i++) { '
    'if (ref.read(pay).isLoading) return; ref.run(pay, 1); }',
  );

  Future<void> test_handler_checks_a_watch_of_the_build_and_waits() {
    final source = app(
      _pay,
      'final busy = ref.watch(pay).isLoading;\n'
      '  button(onPressed: () async {\n'
      '    await send(1); if (busy) return; ref.run(pay, 1);\n'
      '  });',
    );
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  static const _jobs =
      'class Job { final pay = action((ref, int a) async => send(a)); }\n'
      'final left = Job();\nfinal right = Job();';

  Future<void> test_handler_checks_the_action_of_another_object() {
    final source = app(
      _jobs,
      'button(onPressed: () {\n'
      '    if (ref.read(left.pay).isLoading) return;\n'
      '    ref.run(right.pay, 1);\n'
      '  });',
    );
    return assertDiagnostics(source, [lint(at(source, 'right.pay, 1'), 9)]);
  }

  Future<void> test_handler_checks_the_action_of_the_object() => silent(
    _jobs,
    'button(onPressed: () {\n'
    '    if (ref.read(left.pay).isLoading) return;\n'
    '    ref.run(left.pay, 1);\n'
    '  });',
  );

  Future<void> test_handler_checks_through_another_ref() {
    final source = app(
      _pay,
      'final Ref other = ref;\n'
      '  button(onPressed: () {\n'
      '    if (other.read(pay).isLoading) return;\n'
      '    ref.run(pay, 1);\n'
      '  });',
    );
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  Future<void> test_caller_gives_the_ref_it_checked() => silent(
    _pay,
    'void start(Ref r) => r.run(pay, 1);\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(ref);\n'
    '  });',
  );

  Future<void> test_caller_checks_the_second_ref_it_gives() => silent(
    _pay,
    'void start(Ref a, Ref b) => b.run(pay, 1);\n'
    '  final Ref other = ref;\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(other, ref);\n'
    '  });',
  );

  Future<void> test_caller_checks_a_ref_that_does_not_start_it() => reports(
    _pay,
    'void start(Ref a, Ref b) => b.run(pay, 1);\n'
    '  final Ref other = ref;\n'
    '  button(onPressed: () {\n'
    '    if (other.read(pay).isLoading) return;\n'
    '    start(other, ref);\n'
    '  });',
  );

  Future<void> test_caller_checks_the_named_ref_it_gives() => silent(
    _pay,
    'void start(Ref a, {required Ref b}) => b.run(pay, 1);\n'
    '  final Ref other = ref;\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(other, b: ref);\n'
    '  });',
  );

  Future<void> test_caller_checks_another_than_the_named_ref() => reports(
    _pay,
    'void start(Ref a, {required Ref b}) => b.run(pay, 1);\n'
    '  final Ref other = ref;\n'
    '  button(onPressed: () {\n'
    '    if (other.read(pay).isLoading) return;\n'
    '    start(other, b: ref);\n'
    '  });',
  );

  Future<void> test_caller_checks_the_ref_the_function_captured() => silent(
    _pay,
    'void start(Ref a) => ref.run(pay, 1);\n'
    '  final Ref other = ref;\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(other);\n'
    '  });',
  );

  Future<void> test_caller_gives_a_ref_the_function_does_not_start_with() =>
      reports(
        _pay,
        'void start(Ref a) => ref.run(pay, 1);\n'
        '  final Ref other = ref;\n'
        '  button(onPressed: () {\n'
        '    if (other.read(pay).isLoading) return;\n'
        '    start(other);\n'
        '  });',
      );

  Future<void> test_handler_names_the_ref_in_two_ways() => silent(
    '$_pay\n'
        'class Screen {\n'
        '  Screen(this.ref);\n'
        '  final Ref ref;\n'
        '  void build() => button(onPressed: () {\n'
        '    if ((this.ref).read(pay).isLoading) return;\n'
        '    ref.run(pay, 1);\n'
        '  });\n'
        '}',
    '',
  );

  Future<void> test_handler_waits_and_starts_in_finally() => handlerReports(
    'if (ref.read(pay).isLoading) return; '
    'try { if (valid) { await send(1); return; } } '
    'finally { ref.run(pay, 1); }',
  );

  Future<void> test_handler_waits_and_starts_in_catch() => handlerReports(
    'if (ref.read(pay).isLoading) return; '
    'try { if (valid) { await send(1); return; } } '
    'catch (_) { ref.run(pay, 1); }',
  );

  Future<void> test_handler_waits_and_starts_after_a_catch() => handlerReports(
    'if (ref.read(pay).isLoading) return; '
    'try { if (valid) { await send(1); return; } } catch (_) {} '
    'ref.run(pay, 1);',
  );

  Future<void> test_handler_returns_in_the_try_that_starts() => handlerSilent(
    'if (ref.read(pay).isLoading) return; '
    'try { if (valid) { await send(1); return; } ref.run(pay, 1); } '
    'catch (_) {}',
  );

  Future<void> test_handler_starts_twice_after_one_check() {
    final source = app(
      _pay,
      'button(onPressed: () {\n'
      '    if (ref.read(pay).isLoading) return;\n'
      '    ref.run(pay, 1);\n'
      '    ref.run(pay, 2);\n'
      '  });',
    );
    return assertDiagnostics(source, [lint(at(source, 'pay, 2'), 3)]);
  }

  Future<void> test_caller_calls_twice_after_one_check() => reports(
    _pay,
    'void start(Ref ref) => ref.run(pay, 1);\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(ref);\n'
    '    start(ref);\n'
    '  });',
  );

  Future<void> test_handler_checks_before_each_start() => handlerSilent(
    'if (ref.read(pay).isLoading) return; ref.run(pay, 1); '
    'if (ref.read(pay).isLoading) return; ref.run(pay, 2);',
  );

  Future<void> test_handler_starts_in_one_of_two_branches() => handlerSilent(
    'if (ref.read(pay).isLoading) return; '
    'if (valid) { ref.run(pay, 1); } else { ref.run(pay, 2); }',
  );

  Future<void> test_handler_starts_or_waits_in_a_branch_that_returns() =>
      handlerSilent(
        'if (ref.read(pay).isLoading) return; '
        'if (valid) { await send(1); ref.read(pay); return; } '
        'ref.run(pay, 2);',
      );

  Future<void> test_caller_checks_before_it_calls() => silent(
    _pay,
    'void start(Ref ref) => ref.run(pay, 1);\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(ref);\n'
    '  });',
  );

  Future<void> test_one_of_two_callers_checks() => reports(
    _pay,
    'void start(Ref ref) => ref.run(pay, 1);\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(ref);\n'
    '  });\n'
    '  button(onPressed: () => start(ref));',
  );

  Future<void> test_caller_checks_and_the_function_waits() => reports(
    _pay,
    'Future<void> start(Ref ref) async { await send(1); ref.run(pay, 1); }\n'
    '  button(onPressed: () {\n'
    '    if (ref.read(pay).isLoading) return;\n'
    '    start(ref);\n'
    '  });',
  );

  /// Not reactive: the button does not turn off when the action starts.
  Future<void> test_button_condition_only_reads() {
    const body =
        'button(onPressed: isBusy(ref.read(pay)) ? null : '
        '() => ref.run(pay, 1));';
    final source = app(_pay, body);
    return assertDiagnostics(source, [lint(at(source, 'pay, 1'), 3)]);
  }

  Future<void> test_definition_in_another_file() async {
    newFile('$testPackageLibPath/actions.dart', '''
import 'package:orvo/orvo.dart' as orvo;
Future<void> send(int amount) async {}
final pay = orvo.action((ref, int a) async => send(a));
abstract final class Cart {
  static final safe = orvo.action(
    (ref, int a) async => send(a),
    concurrency: orvo.Concurrency.drop,
  );
  static final clear = orvo.task((ref) async => send(0));
}
''');
    const source = '''
import 'package:orvo/orvo.dart';
import 'actions.dart';
void button({void Function()? onPressed}) {}
void build(Ref ref) {
  button(onPressed: () => ref.run(pay, 1));
  button(onPressed: () => ref.run(Cart.safe, 1));
  button(onPressed: () => ref.trigger(Cart.clear));
}
''';
    await assertDiagnostics(source, [
      lint(at(source, 'pay, 1'), 3),
      lint(at(source, 'Cart.clear'), 10),
    ]);
  }
}
