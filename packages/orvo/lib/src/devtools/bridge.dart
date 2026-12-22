/// The link between containers and the orvo DevTools extension
/// (ADR-0015).
///
/// The extension talks to the app over the VM service:
/// - `ext.orvo.containers` lists the attached containers.
/// - `ext.orvo.snapshot?container=<id>` returns the container's graph:
///   every node, effect and widget watcher with its edges and summarized
///   value (`OrvoContainer.inspect`).
/// - `ext.orvo.setStreaming?enabled=true|false` starts or stops event
///   streaming. Until the extension turns it on, observed events are
///   dropped after a single check, and nothing is sent.
/// - While streaming, graph events are posted in batches as `orvo:events`
///   extension events (one batch per microtask), and state writes are
///   recorded for time travel (ADR-0032).
/// - `ext.orvo.history?container=<id>` lists the recorded state writes.
/// - `ext.orvo.travel?container=<id>&to=<index>|now` sets every recorded
///   state to its value right after that write, or back to the latest.
/// - `ext.orvo.queries?container=<id>` lists the async nodes (queries,
///   paged lists) with freshness and cache time, the offline queues, and
///   whether the app is online (ADR-0033).
/// - `ext.orvo.queryAction?container=<id>&id=<node>&action=<a>`:
///   `invalidate`, `refetch`, `failNext`, `delayNext:<ms>`, `clearFault`.
/// - `ext.orvo.toolAction?container=<id>&id=<tool>&action=<a>`: `retry` or
///   `discardHead` on an offline queue.
/// - `ext.orvo.setOnline?container=<id>&online=true|false` simulates the
///   connection.
///
/// Values are described exactly as for any observer: type only by default,
/// sensitive nodes redacted (INV-51).
///
/// Pure Dart: `dart:developer` exists on every platform, including the web.
/// This library must not import Flutter (ADR-0004).
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;

import '../api/container.dart';
import '../api/defs.dart' show online;
import '../core/observer.dart';
import 'time_travel.dart';

/// Protocol version, bumped on incompatible changes. The extension checks
/// it and asks the user to update when it differs.
const int devToolsProtocolVersion = 1;

/// The extension event kind carrying a batch of graph events.
const String devToolsEventKind = 'orvo:events';

/// Most events kept in one batch; older ones are dropped and counted.
const int maxEventsPerBatch = 2000;

/// Connects containers to the DevTools extension. One per isolate.
final class DevToolsBridge {
  DevToolsBridge._();

  /// The bridge of this isolate. Registers the service extensions on first
  /// use.
  static final DevToolsBridge instance = DevToolsBridge._().._register();

  final Map<int, _Attached> _containers = {};
  int _nextId = 0;
  bool _streaming = false;
  final List<Map<String, Object?>> _batch = [];
  int _dropped = 0;
  bool _postScheduled = false;

  /// Errors thrown by sensitive nodes, by identity. The same error object
  /// is rethrown to everything that reads the node (derived nodes, effects,
  /// widget watchers), which are not sensitive themselves; their failure
  /// events must not reveal it either (INV-51). Bounded: the oldest are
  /// forgotten.
  final Set<Object> _sensitiveErrors = LinkedHashSet.identity();

  /// Most sensitive errors remembered.
  static const int _maxSensitiveErrors = 256;

  /// Replaces [developer.postEvent], for tests.
  void Function(String kind, Map<String, Object?> data) post =
      developer.postEvent;

  /// Whether events are being sent to DevTools.
  bool get streaming => _streaming;

  /// Ids of the attached containers.
  Iterable<int> get containerIds => _containers.keys;

  /// Creates an observer that forwards events of one container, also to
  /// [next] if given. Call [attach] once the container exists.
  DevToolsObserver observer({GraphObserver? next}) =>
      DevToolsObserver._(this, ++_nextId, next);

  /// Makes [container], created with [observer], visible to DevTools under
  /// [name]. Undo with [detach].
  void attach(
    DevToolsObserver observer,
    OrvoContainer container, {
    String? name,
  }) {
    final attached = _containers[observer.containerId] = _Attached(
      container,
      name ?? 'container #${observer.containerId}',
    );
    if (_streaming) attached.startRecording();
  }

  /// Hides the container of [observer] from DevTools.
  void detach(DevToolsObserver observer) =>
      _containers.remove(observer.containerId)?.travel?.stop();

  void _register() {
    _registerExtension('containers', (_) => listContainers());
    _registerExtension('snapshot', (params) {
      final id = int.tryParse(params['container'] ?? '');
      return id == null
          ? throw ArgumentError('container must be an id')
          : snapshot(id);
    });
    _registerExtension(
      'setStreaming',
      (params) => setStreaming(params['enabled'] == 'true'),
    );
    _registerExtension('history', (params) => history(_id(params)));
    _registerExtension('queries', (params) => queries(_id(params)));
    _registerExtension('queryAction', (params) {
      final node = int.tryParse(params['id'] ?? '');
      final action = params['action'];
      if (node == null || action == null) {
        throw ArgumentError('id and action are required');
      }
      return queryAction(_id(params), node, action);
    });
    _registerExtension('toolAction', (params) {
      final tool = params['id'];
      final action = params['action'];
      if (tool == null || action == null) {
        throw ArgumentError('id and action are required');
      }
      return toolAction(_id(params), tool, action);
    });
    _registerExtension(
      'setOnline',
      (params) => setOnline(_id(params), params['online'] == 'true'),
    );
    _registerExtension('travel', (params) {
      final to = params['to'];
      final index = to == 'now' ? null : int.tryParse(to ?? '');
      if (to != 'now' && index == null) {
        throw ArgumentError('to must be an index or now');
      }
      return travel(_id(params), index);
    });
  }

  /// The `ext.orvo.queries` response for container [id] (ADR-0033).
  Map<String, Object?> queries(int id) {
    final container = _attached(id).container;
    final describe = container.graph.describeValue;
    return {
      'protocol': devToolsProtocolVersion,
      'container': id,
      // Not read: reading would create the node (DevTools changes nothing
      // by looking). Without a node it has its initial value, true.
      'online': container.peekIfCreated(online) ?? true,
      'queries': container.debugQueries(describe),
      'tools': container.debugTools(describe),
    };
  }

  /// The `ext.orvo.queryAction` response: runs [action] on async node
  /// [node] of container [id].
  Map<String, Object?> queryAction(int id, int node, String action) {
    if (!_attached(id).container.debugQueryAction(node, action)) {
      throw ArgumentError('no async node $node');
    }
    return queries(id);
  }

  /// The `ext.orvo.toolAction` response: runs [action] on helper [tool].
  Map<String, Object?> toolAction(int id, String tool, String action) {
    if (!_attached(id).container.debugToolAction(tool, action)) {
      throw ArgumentError('no tool $tool');
    }
    return queries(id);
  }

  /// The `ext.orvo.setOnline` response: sets `online` in container [id].
  Map<String, Object?> setOnline(int id, bool value) {
    _attached(id).container.set(online.to(value));
    return queries(id);
  }

  static int _id(Map<String, String> params) =>
      int.tryParse(params['container'] ?? '') ??
      (throw ArgumentError('container must be an id'));

  _Attached _attached(int id) =>
      _containers[id] ?? (throw ArgumentError('no container $id'));

  /// The `ext.orvo.history` response for container [id].
  Map<String, Object?> history(int id) {
    final attached = _attached(id);
    final travel = attached.travel;
    return {
      'protocol': devToolsProtocolVersion,
      'container': id,
      ...?travel?.toJson(attached.container.graph.describeValue),
      if (travel == null) 'entries': const <Object?>[],
    };
  }

  /// The `ext.orvo.travel` response: travels container [id] to entry
  /// [index], or back to the latest state when it is null.
  Map<String, Object?> travel(int id, int? index) {
    final attached = _attached(id);
    final travel = attached.travel;
    if (travel == null) throw ArgumentError('nothing recorded');
    try {
      travel.travelTo(index);
    } on ArgumentError catch (e) {
      throw ArgumentError('${e.message}');
    }
    return history(id);
  }

  static void _registerExtension(
    String method,
    Map<String, Object?> Function(Map<String, String> params) handler,
  ) {
    try {
      developer.registerExtension('ext.orvo.$method', (_, params) async {
        try {
          return developer.ServiceExtensionResponse.result(
            jsonEncode(handler(params)),
          );
        } on ArgumentError catch (e) {
          return developer.ServiceExtensionResponse.error(
            developer.ServiceExtensionResponse.invalidParams,
            '${e.message}',
          );
        }
      });
    } on ArgumentError {
      // Already registered in this isolate (for example by a test that
      // created the bridge before). The registered handler stays.
    }
  }

  /// The `ext.orvo.containers` response.
  Map<String, Object?> listContainers() => {
    'protocol': devToolsProtocolVersion,
    'streaming': _streaming,
    'containers': [
      for (final MapEntry(:key, :value) in _containers.entries)
        {'id': key, 'name': value.name},
    ],
  };

  /// The `ext.orvo.snapshot` response for container [id].
  Map<String, Object?> snapshot(int id) {
    final attached = _containers[id];
    if (attached == null) throw ArgumentError('no container $id');
    return {
      'protocol': devToolsProtocolVersion,
      'container': id,
      'nodes': [
        for (final n in attached.container.inspect().nodes) _encodeSnapshot(n),
      ],
    };
  }

  /// The `ext.orvo.setStreaming` response.
  Map<String, Object?> setStreaming(bool enabled) {
    _streaming = enabled;
    for (final attached in _containers.values) {
      if (enabled) {
        attached.startRecording();
      } else {
        attached.travel?.stop();
      }
    }
    if (!enabled) {
      _batch.clear();
      _dropped = 0;
    }
    return {'streaming': _streaming};
  }

  void _add(int containerId, GraphEvent event) {
    if (_batch.length >= maxEventsPerBatch) {
      _batch.removeAt(0);
      _dropped++;
    }
    var redactError = false;
    if (event is ComputationFailed) {
      if (event.node?.sensitive ?? false) {
        _sensitiveErrors.add(event.error);
        if (_sensitiveErrors.length > _maxSensitiveErrors) {
          _sensitiveErrors.remove(_sensitiveErrors.first);
        }
      }
      redactError = _sensitiveErrors.contains(event.error);
    }
    _batch.add(encodeEvent(containerId, event, redactError: redactError));
    if (!_postScheduled) {
      _postScheduled = true;
      scheduleMicrotask(flushEvents);
    }
  }

  /// Sends the pending batch now. Normally called from a microtask.
  void flushEvents() {
    _postScheduled = false;
    if (_batch.isEmpty) return;
    final events = List.of(_batch);
    final dropped = _dropped;
    _batch.clear();
    _dropped = 0;
    post(devToolsEventKind, {'events': events, 'dropped': dropped});
  }
}

final class _Attached {
  _Attached(this.container, this.name);

  final OrvoContainer container;
  final String name;

  /// State writes recorded while streaming (ADR-0032).
  TimeTravel? travel;

  void startRecording() {
    final travel = this.travel;
    if (travel == null) {
      this.travel = TimeTravel(container);
    } else {
      travel.resume();
    }
  }
}

/// Forwards one container's events to the [DevToolsBridge] while DevTools
/// is streaming, and always to the observer it wraps.
final class DevToolsObserver implements GraphObserver {
  DevToolsObserver._(this._bridge, this.containerId, this._next);

  final DevToolsBridge _bridge;
  final GraphObserver? _next;

  /// The id DevTools uses for the container.
  final int containerId;

  @override
  void onEvent(GraphEvent event) {
    _next?.onEvent(event);
    if (_bridge._streaming) _bridge._add(containerId, event);
  }
}

Map<String, Object?> _ref(NodeRef ref) => {
  'id': ref.id,
  'label': ref.label,
  'kind': ref.kind,
  if (ref.sensitive) 'sensitive': true,
};

Map<String, Object?> _cause(Cause cause) => {
  'writeId': cause.writeId,
  'changed': cause.changedDependency?.id,
};

Map<String, Object?> _encodeSnapshot(NodeSnapshot n) => {
  ..._ref(n.node),
  'version': n.version,
  'state': n.state,
  'value': n.value,
  'error': n.error,
  'runs': n.runs,
  'deps': [for (final d in n.dependencies) d.id],
  'dependents': [for (final d in n.dependents) d.id],
};

/// Encodes [event] of container [containerId] as JSON for DevTools. `t` is
/// the event type, `ts` the time in microseconds (monotonic, from the
/// timeline clock). The error of a [ComputationFailed] is replaced with
/// [redactedValue] when the node is sensitive or [redactError] is set.
Map<String, Object?> encodeEvent(
  int containerId,
  GraphEvent event, {
  bool redactError = false,
}) {
  final node = event.node;
  return {
    'c': containerId,
    'ts': developer.Timeline.now,
    if (node != null) 'node': _ref(node),
    ...switch (event) {
      NodeCreated() => {'t': 'created'},
      SourceWritten(
        :final writeId,
        :final value,
        :final causedBy,
        :final writer,
      ) =>
        {
          't': 'written',
          'writeId': writeId,
          'value': value,
          'causedBy': ?causedBy,
          if (writer != null) 'writer': _ref(writer),
        },
      NodeChanged(:final version, :final value, :final cause) => {
        't': 'changed',
        'version': version,
        'value': value,
        'cause': _cause(cause),
      },
      NodeComputed(:final cause, :final changed, :final elapsed) => {
        't': 'computed',
        'cause': _cause(cause),
        'changed': changed,
        'us': elapsed.inMicroseconds,
      },
      EffectRan(:final cause, :final elapsed) => {
        't': 'effect',
        'cause': _cause(cause),
        'us': elapsed.inMicroseconds,
      },
      ComputationFailed(
        :final error,
        :final source,
        :final willRetry,
        :final retryCount,
      ) =>
        {
          't': 'failed',
          'error': redactError || (node?.sensitive ?? false)
              ? redactedValue
              : '${error.runtimeType}: $error',
          if (source != FailureSource.computation) 'source': source.name,
          if (willRetry) 'willRetry': true,
          if (retryCount > 0) 'retryCount': retryCount,
        },
      NodeDisposed() => {'t': 'disposed'},
      FlushStarted(:final pendingEffects) => {
        't': 'flushStarted',
        'pending': pendingEffects,
      },
      FlushFinished(:final effectsRun, :final passes) => {
        't': 'flushFinished',
        'effects': effectsRun,
        'passes': passes,
      },
    },
  };
}
