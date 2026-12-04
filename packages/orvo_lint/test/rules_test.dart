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
  });
}

const _orvo = r'''
abstract class NodeDef<T> {}
class Def<T> extends NodeDef<T> {}
class CancelSignal {}
abstract interface class Ref {
  T watch<T>(NodeDef<T> def);
  T read<T>(NodeDef<T> def);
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
Def<T> action<A, T>(Future<T> Function(ActionRef ref, A argument) body) =>
    Def<T>();
Def<T> task<T>(Future<T> Function(ActionRef ref) body) => Def<T>();
sealed class AsyncValue<T> {
  const AsyncValue();
  bool get hasValue => false;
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
