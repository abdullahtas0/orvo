// How a task is checked: named checks that throw when the feature is wrong.
// Copied next to the code of an agent, which never sees it.
import 'dart:async';
import 'dart:convert';

typedef Checks = Map<String, Future<void> Function()>;

/// Lets pending timers and microtasks up to [milliseconds] run.
Future<void> wait([int milliseconds = 20]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void expect(Object? actual, Object? expected, String what) {
  final a = jsonEncode(actual), e = jsonEncode(expected);
  if (a != e) throw StateError('$what: $a, expected $e');
}

/// Runs [checks] one after another: name -> null, or why it failed. An error
/// that nobody handles fails the check too, and so does one that never ends.
Future<Map<String, String?>> runChecks(Checks checks) async {
  final results = <String, String?>{};
  for (final MapEntry(key: name, value: check) in checks.entries) {
    final done = Completer<String?>();
    void fail(Object error, StackTrace _) {
      if (!done.isCompleted) done.complete('$error');
    }

    unawaited(
      runZonedGuarded(() async {
        try {
          await check();
          if (!done.isCompleted) done.complete(null);
        } on Object catch (error, stack) {
          fail(error, stack);
        }
      }, fail),
    );
    results[name] = await done.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => 'did not finish',
    );
  }
  return results;
}
