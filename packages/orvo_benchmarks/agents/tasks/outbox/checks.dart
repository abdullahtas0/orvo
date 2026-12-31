import 'dart:async';

import '../../check.dart';
import 'spec.dart';

class _Api implements ChatApi {
  final accepted = <String>[];
  bool broken = false;

  /// Messages that are being sent right now.
  int running = 0;
  int mostAtOnce = 0;

  @override
  Future<void> send(String message) async {
    running++;
    if (running > mostAtOnce) mostAtOnce = running;
    await wait(30);
    running--;
    if (broken) throw StateError('no connection');
    accepted.add(message);
  }
}

class _Store implements DeviceStore {
  final values = <String, String>{};

  @override
  String? read(String key) => values[key];

  @override
  void write(String key, String value) => values[key] = value;
}

Checks checks(OutboxFeature Function(ChatApi api, DeviceStore store) create) {
  Future<void> Function() check(
    Future<void> Function(_Api api, _Store store, OutboxFeature f) body,
  ) => () async {
    final api = _Api();
    final store = _Store();
    final feature = create(api, store);
    await wait();
    await body(api, store, feature);
    await feature.dispose();
  };
  return {
    'online: sent at once': check((api, store, f) async {
      f.setOnline(true);
      await wait();
      f.write('a');
      await wait(150);
      expect(api.accepted, ['a'], 'the server has');
      expect(f.pending, <String>[], 'pending');
    }),
    'offline: waits, then is sent in order': check((api, store, f) async {
      f
        ..write('a')
        ..write('b')
        ..write('c');
      await wait(150);
      expect(api.accepted, <String>[], 'the server has');
      expect(f.pending, ['a', 'b', 'c'], 'pending');
      f.setOnline(true);
      await wait(300);
      expect(api.accepted, ['a', 'b', 'c'], 'the server has');
      expect(api.mostAtOnce, 1, 'messages sent at once');
      expect(f.pending, <String>[], 'pending');
    }),
    'survives a restart': check((api, store, f) async {
      f
        ..write('a')
        ..write('b');
      await wait(150);
      final again = create(api, store);
      await wait(150);
      expect(again.pending, ['a', 'b'], 'pending after the restart');
      expect(api.accepted, <String>[], 'the server has');
      again.setOnline(true);
      await wait(250);
      expect(api.accepted, ['a', 'b'], 'the server has');
      await again.dispose();
      final third = create(api, store);
      third.setOnline(true);
      await wait(250);
      expect(api.accepted, ['a', 'b'], 'not sent again after a restart');
      await third.dispose();
    }),
    'a connection that comes and goes sends once': check((api, store, f) async {
      f
        ..write('a')
        ..write('b');
      await wait();
      f.setOnline(true);
      await wait(10);
      f.setOnline(false);
      await wait(5);
      f.setOnline(true);
      await wait(300);
      expect(api.accepted, ['a', 'b'], 'the server has');
    }),
    'a broken connection loses nothing': check((api, store, f) async {
      f
        ..write('a')
        ..write('b');
      await wait();
      api.broken = true;
      f.setOnline(true);
      await wait(10);
      f.setOnline(false);
      await wait(150);
      expect(f.pending, ['a', 'b'], 'pending after the failure');
      api.broken = false;
      f.setOnline(true);
      await wait(400);
      expect(api.accepted, ['a', 'b'], 'the server has');
      expect(f.pending, <String>[], 'pending');
    }),
    'written while others are sent: stays in order': check((
      api,
      store,
      f,
    ) async {
      f
        ..write('a')
        ..write('b');
      await wait();
      f.setOnline(true);
      await wait(10);
      f.write('c');
      await wait(300);
      expect(api.accepted, ['a', 'b', 'c'], 'the server has');
      expect(api.mostAtOnce, 1, 'messages sent at once');
    }),
  };
}
