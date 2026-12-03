// A pure Dart app for protocol_test.dart: one container attached to the
// DevTools bridge, and a test-only service extension that writes to it.
import 'dart:convert';
import 'dart:developer';
import 'dart:isolate';

import 'package:orvo/core.dart';
import 'package:orvo/src/devtools/bridge.dart';

final count = state((ref) => 0, name: 'count');
final doubled = derived((ref) => ref.watch(count) * 2, name: 'doubled');
final token = state((ref) => 'abc', name: 'token', sensitive: true);

void main() {
  final bridge = DevToolsBridge.instance;
  final observer = bridge.observer();
  final container = OrvoContainer(observer: observer);
  bridge.attach(observer, container, name: 'fixture');
  container.listen(doubled, (_, _) {});
  container.read(token);

  registerExtension('ext.orvoTest.bump', (_, _) async {
    container.update(count, (c) => c + 1);
    return ServiceExtensionResponse.result(
      jsonEncode({'count': container.read(count)}),
    );
  });
  registerExtension(
    'ext.orvoTest.read',
    (_, _) async => ServiceExtensionResponse.result(
      jsonEncode({'count': container.read(count)}),
    ),
  );
  // An open port keeps the isolate alive until the test kills the process.
  ReceivePort();
  // The test waits for this line on stdout.
  // ignore: avoid_print
  print('orvo-fixture-ready');
}
