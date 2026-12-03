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

  /// The async nodes and offline queues of container [id] (ADR-0033).
  Future<QueriesData> queries(int id);

  /// Runs [action] on async node [node]: `invalidate`, `refetch`,
  /// `failNext`, `delayNext:<ms>` or `clearFault`.
  Future<QueriesData> queryAction(int id, int node, String action);

  /// Runs [action] (`retry`, `discardHead`) on offline queue [tool].
  Future<QueriesData> toolAction(int id, String tool, String action);

  /// Simulates the connection of container [id].
  Future<QueriesData> setOnline(int id, bool online);

  /// `orvo:events` batches as they arrive.
  Stream<Map<String, Object?>> get batches;

  /// Fires when the app's main isolate changes (hot restart): containers,
  /// snapshots and streaming must be set up again.
  Listenable get restarts;
}
