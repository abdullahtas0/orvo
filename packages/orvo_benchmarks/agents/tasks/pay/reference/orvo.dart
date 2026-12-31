import 'package:orvo/core.dart';

import '../spec.dart';

final _api = state<PayApi>((ref) => throw StateError('set by the feature'));

final _pay = action(
  (ref, int cents) => ref.read(_api).pay(cents),
  concurrency: Concurrency.drop,
);

PayFeature createFeature(PayApi api) => _Pay(api);

class _Pay implements PayFeature {
  _Pay(PayApi api)
    : _c = OrvoContainer(overrides: [_api.overrideWithValue(api)]);

  final OrvoContainer _c;

  @override
  void tapPay(int cents) => _c.run(_pay, cents);

  @override
  bool get paying => _c.read(_pay).isLoading;

  @override
  String? get receipt => _c.read(_pay).valueOrNull;

  @override
  Object? get error => _c.read(_pay).error;

  @override
  void dispose() => _c.dispose();
}
