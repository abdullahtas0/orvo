// The client used inside DevTools: service extensions and the Extension
// event stream through DevTools' service manager. Web only.
import 'package:devtools_extensions/devtools_extensions.dart';
import 'package:flutter/foundation.dart';

import 'client.dart';
import 'model.dart';

/// The client used inside DevTools.
final class VmInspectorClient implements InspectorClient {
  @override
  Future<ContainerList> containers() async =>
      parseContainers(await _call('ext.orvo.containers'));

  @override
  Future<GraphData> snapshot(int id) async => GraphData.fromJson(
    await _call('ext.orvo.snapshot', {'container': '$id'}),
  );

  @override
  Future<void> setStreaming(bool enabled) =>
      _call('ext.orvo.setStreaming', {'enabled': '$enabled'});

  @override
  Future<HistoryData> history(int id) async =>
      parseHistory(await _call('ext.orvo.history', {'container': '$id'}));

  @override
  Future<HistoryData> travel(int id, int? to) async => parseHistory(
    await _call('ext.orvo.travel', {
      'container': '$id',
      'to': to == null ? 'now' : '$to',
    }),
  );

  @override
  Stream<Map<String, Object?>> get batches async* {
    // The page builds before DevTools has connected: wait for the service.
    final service = await serviceManager.onServiceAvailable;
    yield* service.onExtensionEvent
        .where((e) => e.extensionKind == 'orvo:events')
        .map((e) => e.extensionData!.data.cast<String, Object?>());
  }

  @override
  Listenable get restarts => serviceManager.isolateManager.mainIsolate;

  Future<Map<String, Object?>> _call(
    String method, [
    Map<String, String>? args,
  ]) async {
    await serviceManager.onServiceAvailable;
    final response = await serviceManager.callServiceExtensionOnMainIsolate(
      method,
      args: args,
    );
    return response.json!.cast<String, Object?>();
  }
}
