// The DevTools protocol end to end over a real VM service: a separate Dart
// process runs an app with the bridge, and this test talks to it the way
// the DevTools extension does (service extensions + Extension stream).
@TestOn('vm')
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

void main() {
  late Process process;
  late VmService service;
  late String isolateId;

  setUpAll(() async {
    // `dart` from PATH: under `flutter test` the resolved executable is
    // flutter_tester, which cannot run a script.
    process = await Process.start('dart', [
      'run',
      '--enable-vm-service=0',
      '--disable-service-auth-codes',
      'test/devtools/fixtures/devtools_app.dart',
    ]);
    final uri = Completer<Uri>();
    final ready = Completer<void>();
    final output = StringBuffer();
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          output.writeln(line);
          final match = RegExp(r'(http://\S+)').firstMatch(line);
          if (match != null && !uri.isCompleted) {
            uri.complete(Uri.parse(match.group(1)!));
          }
          if (line.contains('orvo-fixture-ready') && !ready.isCompleted) {
            ready.complete();
          }
        });
    process.stderr.transform(utf8.decoder).listen(output.write);
    unawaited(
      process.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError('fixture exited ($code):\n$output');
        }
      }),
    );
    await ready.future.timeout(const Duration(seconds: 60));
    final http = await uri.future;
    final ws = http.replace(scheme: 'ws', path: '${http.path}ws');
    service = await vmServiceConnectUri(ws.toString());
    final vm = await service.getVM();
    isolateId = vm.isolates!.first.id!;
    // Extensions are registered by the time the ready line is printed.
    final isolate = await service.getIsolate(isolateId);
    expect(
      isolate.extensionRPCs,
      containsAll([
        'ext.orvo.containers',
        'ext.orvo.snapshot',
        'ext.orvo.setStreaming',
        'ext.orvo.history',
        'ext.orvo.travel',
      ]),
    );
  });

  tearDownAll(() async {
    await service.dispose();
    process.kill();
    await process.exitCode;
  });

  Future<Map<String, Object?>> call(
    String method, [
    Map<String, String>? args,
  ]) async {
    final response = await service.callServiceExtension(
      method,
      isolateId: isolateId,
      args: args,
    );
    return response.json!;
  }

  test('containers, snapshot and streamed events', () async {
    final list = await call('ext.orvo.containers');
    expect(list['protocol'], 1);
    final containers = (list['containers']! as List)
        .cast<Map<String, Object?>>();
    expect(containers.single['name'], 'fixture');
    final id = '${containers.single['id']}';

    final snapshot = await call('ext.orvo.snapshot', {'container': id});
    final nodes = (snapshot['nodes']! as List).cast<Map<String, Object?>>();
    final byLabel = {for (final n in nodes) n['label']: n};
    expect(
      byLabel.keys,
      containsAll(['count', 'doubled', 'token', 'listen(doubled)']),
    );
    expect(byLabel['doubled']!['deps'], [byLabel['count']!['id']]);
    expect(byLabel['token']!['value'], '<redacted>');

    await service.streamListen(EventStreams.kExtension);
    final batches = <Map<String, Object?>>[];
    final sub = service.onExtensionEvent.listen((event) {
      if (event.extensionKind == 'orvo:events') {
        batches.add(event.extensionData!.data.cast());
      }
    });
    addTearDown(sub.cancel);

    // Off by default: a write sends nothing.
    await call('ext.orvoTest.bump');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(batches, isEmpty);

    final on = await call('ext.orvo.setStreaming', {'enabled': 'true'});
    expect(on['streaming'], isTrue);
    expect((await call('ext.orvo.containers'))['streaming'], isTrue);

    final bumped = await call('ext.orvoTest.bump');
    expect(bumped['count'], 2);
    await _waitFor(() => batches.isNotEmpty);
    final events = [
      for (final b in batches)
        ...(b['events']! as List).cast<Map<String, Object?>>(),
    ];
    final write = events.singleWhere((e) => e['t'] == 'written');
    expect((write['node']! as Map)['label'], 'count');
    final change = events.singleWhere(
      (e) => e['t'] == 'changed' && (e['node']! as Map)['label'] == 'doubled',
    );
    expect((change['cause']! as Map)['writeId'], write['writeId']);
    expect(events.any((e) => e['t'] == 'effect'), isTrue);
    expect(events.last['t'], 'flushFinished');

    // Off again: nothing more arrives.
    await call('ext.orvo.setStreaming', {'enabled': 'false'});
    final before = batches.length;
    await call('ext.orvoTest.bump');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(batches, hasLength(before));
  });

  test('history and time travel (ADR-0032)', () async {
    final list = await call('ext.orvo.containers');
    final id = '${((list['containers']! as List).single as Map)['id']}';
    await call('ext.orvo.setStreaming', {'enabled': 'true'});
    final start = (await call('ext.orvoTest.bump'))['count']! as int;
    await call('ext.orvoTest.bump');
    final history = await call('ext.orvo.history', {'container': id});
    final entries = (history['entries']! as List).cast<Map<String, Object?>>();
    expect(entries.length, greaterThanOrEqualTo(2));
    expect(entries.last['label'], 'count');
    final first = entries[entries.length - 2]['index'];
    final travelled = await call('ext.orvo.travel', {
      'container': id,
      'to': '$first',
    });
    expect(travelled['cursor'], first);
    expect((await call('ext.orvoTest.read'))['count'], start);
    await call('ext.orvo.travel', {'container': id, 'to': 'now'});
    expect((await call('ext.orvoTest.read'))['count'], start + 1);
    await call('ext.orvo.setStreaming', {'enabled': 'false'});
  });

  test('a bad container id is an invalid-params error', () async {
    await expectLater(
      call('ext.orvo.snapshot', {'container': 'nope'}),
      throwsA(
        isA<RPCError>().having(
          (e) => e.code,
          'code',
          RPCErrorKind.kInvalidParams.code,
        ),
      ),
    );
  });
}

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
