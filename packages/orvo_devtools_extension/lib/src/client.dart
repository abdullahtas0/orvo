// How the extension talks to the app. The real client (vm_client.dart)
// goes through DevTools' service manager; tests use the bridge directly.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'model.dart';

/// The app side of the protocol.
abstract interface class InspectorClient {
  /// Attached containers, and the app's protocol version.
  Future<ContainerList> containers();

  /// The current graph of container [id].
  Future<GraphData> snapshot(int id);

  /// Starts or stops event streaming (and state history) in the app.
  Future<void> setStreaming(bool enabled);

  /// The recorded state writes of container [id] (ADR-0032).
  Future<HistoryData> history(int id);

  /// Takes container [id] back to entry [to], or to the latest state when
  /// it is null.
  Future<HistoryData> travel(int id, int? to);

  /// `orvo:events` batches as they arrive.
  Stream<Map<String, Object?>> get batches;

  /// Fires when the app's main isolate changes (hot restart): containers,
  /// snapshots and streaming must be set up again.
  Listenable get restarts;
}
