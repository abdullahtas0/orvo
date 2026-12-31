import 'dart:async';

/// The server.
abstract interface class PayApi {
  /// Charges the customer and returns the receipt.
  Future<String> pay(int cents);
}

/// What the checkout screen needs.
abstract interface class PayFeature {
  void tapPay(int cents);
  bool get paying;
  String? get receipt;
  Object? get error;
  FutureOr<void> dispose();
}
