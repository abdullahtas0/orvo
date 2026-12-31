import 'package:riverpod/riverpod.dart';

import '../spec.dart';

final _api = Provider<PayApi>((ref) => throw StateError('set below'));

typedef _State = ({bool paying, String? receipt, Object? error});

class _PayNotifier extends Notifier<_State> {
  @override
  _State build() => (paying: false, receipt: null, error: null);

  Future<void> pay(int cents) async {
    if (state.paying) return;
    state = (paying: true, receipt: null, error: null);
    try {
      final receipt = await ref.read(_api).pay(cents);
      if (!ref.mounted) return;
      state = (paying: false, receipt: receipt, error: null);
    } on Object catch (error) {
      if (!ref.mounted) return;
      state = (paying: false, receipt: null, error: error);
    }
  }
}

final _pay = NotifierProvider<_PayNotifier, _State>(_PayNotifier.new);

PayFeature createFeature(PayApi api) => _Pay(api);

class _Pay implements PayFeature {
  _Pay(PayApi api)
    : _c = ProviderContainer(overrides: [_api.overrideWithValue(api)]);

  final ProviderContainer _c;

  @override
  void tapPay(int cents) => _c.read(_pay.notifier).pay(cents);

  @override
  bool get paying => _c.read(_pay).paying;

  @override
  String? get receipt => _c.read(_pay).receipt;

  @override
  Object? get error => _c.read(_pay).error;

  @override
  void dispose() => _c.dispose();
}
