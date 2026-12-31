// The usual mistakes: every connection starts another send loop, and a new
// message overtakes those that wait.
import 'dart:convert';

import '../spec.dart';

OutboxFeature createFeature(ChatApi api, DeviceStore store) =>
    _Outbox(api, store);

class _Outbox implements OutboxFeature {
  _Outbox(this.api, this.store) {
    final saved = store.read('outbox');
    if (saved != null) {
      pending = (jsonDecode(saved) as List<Object?>).cast<String>();
    }
  }

  final ChatApi api;
  final DeviceStore store;
  bool _online = false;

  @override
  List<String> pending = [];

  void _save() => store.write('outbox', jsonEncode(pending));

  @override
  Future<void> write(String message) async {
    pending.add(message);
    _save();
    if (!_online) return;
    await api.send(message);
    pending.remove(message);
    _save();
  }

  @override
  Future<void> setOnline(bool online) async {
    _online = online;
    if (!online) return;
    for (final message in [...pending]) {
      await api.send(message);
      pending.remove(message);
      _save();
    }
  }

  @override
  void dispose() {}
}
