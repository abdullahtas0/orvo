// The GoRouter, Dio and http snippets, run as real tests.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orvo/orvo.dart';
import 'package:orvo_example/snippets/integrations.dart';

void main() {
  testWidgets('signing in and out moves the user', (tester) async {
    await tester.pumpWidget(const OrvoScope(child: RouterApp()));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome, ada'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });

  test('a cancelled query aborts its http request', () async {
    final aborted = Completer<void>();
    final client = MockClient.streaming((request, _) async {
      await (request as http.Abortable).abortTrigger;
      aborted.complete();
      throw http.RequestAbortedException(request.url);
    });
    final container = OrvoContainer(
      overrides: [httpClient.overrideWithValue(client)],
    );
    final stop = container.listen(userByIdHttp(1), (_, _) {});
    await Future<void>.delayed(Duration.zero);
    stop();
    await aborted.future.timeout(const Duration(seconds: 2));
    container.dispose();
  });

  test('a cancelled query cancels its Dio request', () async {
    final cancelled = Completer<void>();
    final client = Dio()..httpClientAdapter = _HangingAdapter(cancelled);
    final container = OrvoContainer(overrides: [dio.overrideWithValue(client)]);
    final stop = container.listen(userById(1), (_, _) {});
    await Future<void>.delayed(Duration.zero);
    stop();
    await cancelled.future.timeout(const Duration(seconds: 2));
    container.dispose();
  });
}

/// Never answers; completes [cancelled] when the request is cancelled.
final class _HangingAdapter implements HttpClientAdapter {
  _HangingAdapter(this.cancelled);
  final Completer<void> cancelled;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await cancelFuture;
    cancelled.complete();
    throw DioException.requestCancelled(
      requestOptions: options,
      reason: 'cancelled',
    );
  }

  @override
  void close({bool force = false}) {}
}
