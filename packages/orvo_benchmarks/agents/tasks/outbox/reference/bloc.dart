import 'dart:convert';

import 'package:bloc/bloc.dart';

import '../spec.dart';

List<String> _load(DeviceStore store) {
  final saved = store.read('outbox');
  return saved == null
      ? const []
      : (jsonDecode(saved) as List<Object?>).cast<String>();
}

class _OutboxCubit extends Cubit<List<String>> {
  _OutboxCubit(this.api, this.store) : super(_load(store));

  final ChatApi api;
  final DeviceStore store;
  bool _online = false;
  bool _sending = false;

  void _set(List<String> messages) {
    emit(messages);
    store.write('outbox', jsonEncode(messages));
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
        await api.send(state.first);
        if (isClosed) return;
        _set(state.sublist(1));
      }
    } on Object {
      // Stays first; sent again with the next connection.
    } finally {
      _sending = false;
    }
  }
}

OutboxFeature createFeature(ChatApi api, DeviceStore store) =>
    _Outbox(api, store);

class _Outbox implements OutboxFeature {
  _Outbox(ChatApi api, DeviceStore store) : _cubit = _OutboxCubit(api, store);

  final _OutboxCubit _cubit;

  @override
  void write(String message) => _cubit.write(message);

  @override
  void setOnline(bool online) => _cubit.setOnline(online);

  @override
  List<String> get pending => _cubit.state;

  @override
  Future<void> dispose() => _cubit.close();
}
