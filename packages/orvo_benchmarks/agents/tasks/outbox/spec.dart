import 'dart:async';

/// The server.
abstract interface class ChatApi {
  Future<void> send(String message);
}

/// The device's storage. What is written survives a restart.
abstract interface class DeviceStore {
  String? read(String key);
  void write(String key, String value);
}

/// What the chat screen needs.
abstract interface class OutboxFeature {
  void write(String message);
  void setOnline(bool online);
  List<String> get pending;
  FutureOr<void> dispose();
}
