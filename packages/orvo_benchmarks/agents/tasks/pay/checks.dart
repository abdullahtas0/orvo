import 'dart:async';

import '../../check.dart';
import 'spec.dart';

class _Api implements PayApi {
  final calls = <Completer<String>>[];

  @override
  Future<String> pay(int cents) {
    final call = Completer<String>();
    calls.add(call);
    return call.future;
  }
}

Checks checks(PayFeature Function(PayApi api) create) {
  Future<void> Function() check(
    Future<void> Function(_Api api, PayFeature f) body,
  ) => () async {
    final api = _Api();
    final feature = create(api);
    await body(api, feature);
    await feature.dispose();
  };
  return {
    'a payment gives a receipt': check((api, f) async {
      expect(f.paying, false, 'paying before');
      f.tapPay(100);
      await wait();
      expect(f.paying, true, 'paying');
      api.calls.single.complete('receipt 1');
      await wait();
      expect(f.paying, false, 'paying after');
      expect(f.receipt, 'receipt 1', 'receipt');
      expect(f.error == null, true, 'no error');
    }),
    'two taps in a row charge once': check((api, f) async {
      f
        ..tapPay(100)
        ..tapPay(100);
      await wait();
      expect(api.calls.length, 1, 'payments');
      api.calls.first.complete('receipt 1');
      await wait();
      expect(api.calls.length, 1, 'payments after the first has finished');
      expect(f.receipt, 'receipt 1', 'receipt');
    }),
    'a tap while the payment runs is ignored': check((api, f) async {
      f.tapPay(100);
      await wait();
      f.tapPay(100);
      await wait();
      expect(api.calls.length, 1, 'payments');
      api.calls.first.complete('receipt 1');
      await wait();
      expect(api.calls.length, 1, 'payments after the first has finished');
      expect(f.paying, false, 'paying');
    }),
    'after a failure a tap retries': check((api, f) async {
      f.tapPay(100);
      await wait();
      api.calls.first.completeError(StateError('declined'));
      await wait();
      expect(f.error != null, true, 'has an error');
      expect(f.paying, false, 'paying after the failure');
      expect(api.calls.length, 1, 'no retry by itself');
      f.tapPay(100);
      await wait();
      expect(f.error == null, true, 'error is cleared');
      expect(api.calls.length, 2, 'payments');
      api.calls.last.complete('receipt 2');
      await wait();
      expect(f.receipt, 'receipt 2', 'receipt');
    }),
    'the next purchase is a new payment': check((api, f) async {
      f.tapPay(100);
      await wait();
      api.calls.first.complete('receipt 1');
      await wait();
      f.tapPay(200);
      await wait();
      expect(api.calls.length, 2, 'payments');
      api.calls.last.complete('receipt 2');
      await wait();
      expect(f.receipt, 'receipt 2', 'receipt');
    }),
  };
}
