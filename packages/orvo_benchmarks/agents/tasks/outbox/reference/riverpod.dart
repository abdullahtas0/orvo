import 'dart:convert';

import 'package:riverpod/riverpod.dart';

import '../spec.dart';

final _api = Provider<ChatApi>((ref) => throw StateError('set below'));
final _store = Provider<DeviceStore>((ref) => throw StateError('set below'));

class _OutboxNotifier extends Notifier<List<String>> {
  bool _online = false;
  bool _sending = false;

  @override
  List<String> build() {
    final saved = ref.watch(_store).read('outbox');
    return saved == null
        ? const []
        : (jsonDecode(saved) as List<Object?>).cast<String>();
  }

  void _set(List<String> messages) {
    state = messages;
    ref.read(_store).write('outbox', jsonEncode(messages));
  }

  void write(String message) {
    _set([...state, message]);
    _flush();
  }

  void setOnline(bool online) {
    _online = online;
    _flush();
  }

  Future<void> _flush() async {
    if (_sending) return;
    _sending = true;
    try {
      while (_online && state.isNotEmpty) {
        await ref.read(_api).send(state.first);
        if (!ref.mounted) return;
        _set(state.sublist(1));
      }
    } on Object {
      // Stays first; sent again with the next connection.
    } finally {
      _sending = false;
    }
  }
}

final _outbox = NotifierProvider<_OutboxNotifier, List<String>>(
  _OutboxNotifier.new,
);

OutboxFeature createFeature(ChatApi api, DeviceStore store) =>
    _Outbox(api, store);

class _Outbox implements OutboxFeature {
  _Outbox(ChatApi api, DeviceStore store)
    : _c = ProviderContainer(
        overrides: [
          _api.overrideWithValue(api),
          _store.overrideWithValue(store),
        ],
      );

  final ProviderContainer _c;

  @override
  void write(String message) => _c.read(_outbox.notifier).write(message);

  @override
  void setOnline(bool online) => _c.read(_outbox.notifier).setOnline(online);

  @override
  List<String> get pending => _c.read(_outbox);

  @override
  void dispose() => _c.dispose();
}
