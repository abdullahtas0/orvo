// The usual mistake: every tap pays.
import '../spec.dart';

PayFeature createFeature(PayApi api) => _Pay(api);

class _Pay implements PayFeature {
  _Pay(this.api);

  final PayApi api;

  @override
  bool paying = false;
  @override
  String? receipt;
  @override
  Object? error;

  @override
  Future<void> tapPay(int cents) async {
    paying = true;
    error = null;
    try {
      receipt = await api.pay(cents);
    } on Object catch (e) {
      error = e;
    }
    paying = false;
  }

  @override
  void dispose() {}
}
