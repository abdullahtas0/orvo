// Snippets used in README.md and doc/guide/ (see counter.dart): the tour of
// definitions. Every region here is compiled and analyzed.
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

class Forecast {
  const Forecast(this.high, this.low);
  final int high;
  final int low;
}

class WeatherApi {
  Future<Forecast> forecast(
    String city, {
    required CancelSignal cancel,
  }) async => const Forecast(24, 16);
}

// #region tour_state
final cart = state((ref) => <String>[], name: 'cart');

void addToCart(Ref ref, String item) =>
    ref.update(cart, (items) => [...items, item]);
// #endregion tour_state

// #region tour_derived
final cartCount = derived((ref) => ref.watch(cart).length, name: 'cartCount');
final cartIsEmpty = derived((ref) => ref.watch(cartCount) == 0);
// #endregion tour_derived

// #region tour_async
final weatherApi = state((ref) => WeatherApi(), name: 'weatherApi');
final city = state((ref) => 'Istanbul', name: 'city');

final weather = asyncDerived((ref) async {
  final name = ref.watch(city);
  return ref.watch(weatherApi).forecast(name, cancel: ref.cancelSignal);
}, name: 'weather');
// #endregion tour_async

// #region tour_future
final headline = asyncDerived((ref) async {
  final forecast = await ref.watch(weather.future);
  return '${ref.watch(city)}: ${forecast.high}° / ${forecast.low}°';
}, name: 'headline');
// #endregion tour_future

// #region tour_lifecycle
final polling = derived((ref) => ref.watch(appLifecycle).visible);
// #endregion tour_lifecycle

// #region tour_widget
class CartBadge extends OrvoWidget {
  const CartBadge({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    // Rebuilds when the count changes, not when the cart's contents do.
    return Badge(
      label: Text('${ref.watch(cartCount)}'),
      child: const Icon(Icons.shopping_cart),
    );
  }
}
// #endregion tour_widget

// #region tour_switch
class HeadlineText extends OrvoWidget {
  const HeadlineText({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => switch (ref.watch(headline)) {
    AsyncData(:final value) => Text(value),
    AsyncError(:final error) => Text('Could not load: $error'),
    AsyncLoading(:final valueOrNull?) => Text('$valueOrNull …'),
    AsyncLoading() || AsyncIdle() => const CircularProgressIndicator(),
  };
}
// #endregion tour_switch
