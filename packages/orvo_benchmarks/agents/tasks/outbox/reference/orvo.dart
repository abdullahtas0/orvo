import 'package:orvo/core.dart';
import 'package:orvo/persist.dart';
import 'package:orvo/query.dart';

import '../spec.dart';

final _api = state<ChatApi>((ref) => throw StateError('set by the feature'));

final _send = action(
  (ref, String message) => ref.read(_api).send(message),
  concurrency: Concurrency.queue,
);

final _outbox = offlineQueue(
  key: 'outbox',
  actions: [_send.queued(id: 'send', codec: PersistCodec.string)],
);

class _Store implements PersistStore {
  _Store(this.store);
  final DeviceStore store;

  @override
  String? read(String key) => store.read(key);

  @override
  Future<void> write(String key, String value) async => store.write(key, value);
}

OutboxFeature createFeature(ChatApi api, DeviceStore store) =>
    _Outbox(api, store);

class _Outbox implements OutboxFeature {
  _Outbox(ChatApi api, DeviceStore store)
    : _c = OrvoContainer(
        overrides: [
          _api.overrideWithValue(api),
          persistStore.overrideWithValue(_Store(store)),
        ],
      ) {
    _c.set(online.to(false));
    _c.listen(_outbox.status, (_, _) {});
  }

  final OrvoContainer _c;

  @override
  void write(String message) => _c.enqueue(_outbox, _send, message);

  @override
  void setOnline(bool value) => _c.set(online.to(value));

  @override
  List<String> get pending => [
    for (final call in _c.read(_outbox.status).pending) call.argument,
  ];

  @override
  void dispose() => _c.dispose();
}
