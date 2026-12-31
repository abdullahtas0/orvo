// Snippets used in doc/guide/ (see counter.dart). Every region is compiled
// and analyzed; test/docs_snippets_test.dart checks that each ```dart block
// in the guides appears here verbatim.
import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

// --- Mental model -----------------------------------------------------------

// #region guide_container
final greeting = state((ref) => 'hello', name: 'greeting');
final shout = derived((ref) => ref.watch(greeting).toUpperCase());

List<String> twoContainers() {
  final a = OrvoContainer();
  final b = OrvoContainer();
  a.set(greeting.to('hi'));
  final seen = [a.read(shout), b.read(shout)]; // ['HI', 'HELLO']
  a.dispose();
  b.dispose();
  return seen;
}
// #endregion guide_container

// #region guide_read_rule
final total = derived((ref) {
  final items = ref.watch(prices); // a dependency: total follows it
  final rate = ref.read(taxRate); // read once, not followed
  return items.fold(0.0, (sum, p) => sum + p) * (1 + rate);
});
// #endregion guide_read_rule

final prices = state((ref) => <double>[10, 20]);
final taxRate = state((ref) => 0.2);

// #region guide_diamond
final first = state((ref) => 'Ada');
final last = state((ref) => 'Lovelace');
final full = derived((ref) => '${ref.watch(first)} ${ref.watch(last)}');
final initials = derived(
  (ref) => '${ref.watch(first)[0]}${ref.watch(last)[0]}',
);
final card = derived((ref) => '${ref.watch(full)} (${ref.watch(initials)})');
// #endregion guide_diamond

// --- Async ------------------------------------------------------------------

class Profile {
  const Profile(this.name, this.avatarUrl);
  final String name;
  final String avatarUrl;
}

class Http {
  Future<String> get(Uri uri, {required Future<void> abort}) async => '{}';
}

final http = state((ref) => Http(), name: 'http');
final userId = state((ref) => 7, name: 'userId');

// #region guide_cancel
final profile = asyncDerived((ref) async {
  final id = ref.watch(userId);
  final body = await ref
      .watch(http)
      .get(
        Uri.parse('https://api.example.com/users/$id'),
        // A newer run (or the container going away) aborts this request.
        abort: ref.cancelSignal.whenCancelled,
      );
  final json = jsonDecode(body) as Map<String, Object?>;
  return Profile('${json['name']}', '${json['avatar']}');
}, name: 'profile');
// #endregion guide_cancel

// #region guide_combine
final dashboard = asyncDerived((ref) async {
  final (who, forecast) = await (
    ref.watch(profile.future),
    ref.watch(weatherFor.future),
  ).wait;
  return '${who.name}, it is ${forecast.high}° today';
}, name: 'dashboard');
// #endregion guide_combine

class Forecast {
  const Forecast(this.high);
  final int high;
}

final weatherFor = asyncDerived((ref) async => const Forecast(23));

// #region guide_refresh
class ProfileScreen extends OrvoWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(profile);
    return RefreshIndicator(
      // Completes when the new load ends; earlier data stays on screen.
      onRefresh: () => ref.refresh(profile),
      child: ListView(
        children: [
          if (value.valueOrNull case final p?) Text(p.name),
          if (value case AsyncError(:final error)) Text('Error: $error'),
        ],
      ),
    );
  }
}
// #endregion guide_refresh

// --- Actions ----------------------------------------------------------------

class Payments {
  Future<String> pay(int cents, {required Future<void> abort}) async => 'ok';
  Future<void> track(String event) async {}
}

final payments = state((ref) => Payments(), name: 'payments');

// #region guide_policies
// A double tap pays once.
final pay = action(
  (ref, int cents) =>
      ref.read(payments).pay(cents, abort: ref.cancelSignal.whenCancelled),
  concurrency: Concurrency.drop,
  name: 'pay',
);

// Every event is sent, one after another, in order.
final track = action(
  (ref, String event) => ref.read(payments).track(event),
  concurrency: Concurrency.queue,
  name: 'track',
);

// Only what the user typed last, after a pause.
final rename = action(
  (ref, String name) => ref.set(displayName.to(name)),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 400)),
  name: 'rename',
);
// #endregion guide_policies

final displayName = state((ref) => '', name: 'displayName');

// #region guide_concurrency_key
final favorites = state((ref) => const <int>{}, name: 'favorites');

// Two products at the same time; one product's taps in order.
final sendFavorite = action(
  (ref, int id) {
    final on = ref.read(favorites).contains(id); // what the screen shows now
    return ref.read(payments).track('favorite $id: $on');
  },
  concurrency: Concurrency.queue,
  concurrencyKey: (int id) => id,
  name: 'sendFavorite',
);

void tapFavorite(Ref ref, int id) {
  ref.update(
    favorites,
    (ids) => ids.contains(id) ? ({...ids}..remove(id)) : {...ids, id},
  );
  ref.run(sendFavorite, id);
}
// #endregion guide_concurrency_key

// #region guide_run_or_throw
Future<void> checkout(BuildContext context, Ref ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.runOrThrow(pay, 4990);
    messenger.showSnackBar(const SnackBar(content: Text('Paid')));
  } on ActionCancelled catch (e) {
    // dropped, superseded, debounced or disposed: nothing to report
    debugPrint('pay did not run: ${e.reason.name}');
  } on Object catch (error) {
    messenger.showSnackBar(SnackBar(content: Text('Payment failed: $error')));
  }
}
// #endregion guide_run_or_throw

// --- Keyed data -------------------------------------------------------------

class Product {
  const Product(this.id, this.name, this.price);
  final int id;
  final String name;
  final int price;
}

class Catalog {
  Future<Product> product(int id, {required Future<void> abort}) async =>
      Product(id, 'Product $id', 100 * id);
}

final catalog = state((ref) => Catalog(), name: 'catalog');

// #region guide_family
final product = family(
  (int id) => asyncDerived(
    (ref) =>
        ref.watch(catalog).product(id, abort: ref.cancelSignal.whenCancelled),
    name: 'product($id)',
  ),
  name: 'product',
);

// Keyed definitions compose like any other.
final inCart = family(
  (int id) =>
      derived((ref) => ref.watch(cartIds).contains(id), name: 'inCart($id)'),
  name: 'inCart',
);
// #endregion guide_family

final cartIds = state((ref) => <int>{}, name: 'cartIds');

// #region guide_family_widget
class ProductRow extends OrvoWidget {
  const ProductRow(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context, Ref ref) {
    final item = ref.watch(product(id)).valueOrNull;
    // Only this row rebuilds when this product enters or leaves the cart.
    final added = ref.watch(inCart(id));
    return ListTile(
      title: Text(item?.name ?? '…'),
      trailing: Icon(added ? Icons.check_circle : Icons.add_circle_outline),
    );
  }
}
// #endregion guide_family_widget

// #region guide_record_keys
final cell = family(
  ((int, int) at) => state((ref) => 0, name: 'cell(${at.$1},${at.$2})'),
);

void paint(Ref ref) => ref.set(cell((3, 4)).to(1));
// #endregion guide_record_keys

// --- Lifecycle --------------------------------------------------------------

class Storage {
  void write(String key, String value) {}
}

final storage = state((ref) => Storage(), name: 'storage');
final draft = state((ref) => '', name: 'draft');

// #region guide_hooks
void Function() bindDraftSaving(OrvoContainer container) {
  final hook = container.lifecycle.on(LifecycleTransition.hidden, () {
    // Synchronous on purpose: on some platforms this is the last moment.
    container.read(storage).write('draft', container.read(draft));
  });
  return hook.cancel;
}
// #endregion guide_hooks

// #region guide_lifecycle_widget
class LiveClock extends OrvoWidget {
  const LiveClock({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final visible = ref.watch(appLifecycle).visible;
    return Text(visible ? 'live' : 'paused while hidden');
  }
}
// #endregion guide_lifecycle_widget

// --- DevTools and debugging -------------------------------------------------

// #region guide_scope_debug
void runDebuggable(Widget app) => runApp(
  OrvoScope(
    name: 'shop',
    // Show values in DevTools (debug builds only); the default shows types.
    describeValue: (value) => '$value',
    child: app,
  ),
);
// #endregion guide_scope_debug

// #region guide_sensitive
final authToken = state<String?>((ref) => null, sensitive: true, name: 'token');
// #endregion guide_sensitive

// #region guide_observer
final class PrintWrites implements GraphObserver {
  @override
  void onEvent(GraphEvent event) {
    if (event is SourceWritten) {
      debugPrint('${event.node?.label} = ${event.value}');
    }
  }
}
// #endregion guide_observer

void reportToCrashService(Object error, StackTrace stackTrace) {}

// #region guide_crash_reporter
final class CrashReporter implements GraphObserver {
  @override
  void onEvent(GraphEvent event) {
    // Failed derived values, loads, next pages and actions. A load that
    // will be retried has willRetry: true; report the last attempt only.
    if (event case ComputationFailed(
      :final error,
      :final stackTrace,
      willRetry: false,
    )) {
      reportToCrashService(error, stackTrace);
    }
  }
}
// #endregion guide_crash_reporter

// --- Recipes ----------------------------------------------------------------

class SearchApi {
  Future<List<String>> search(String q, {required Future<void> abort}) async =>
      [q];
}

final searchApi = state((ref) => SearchApi(), name: 'searchApi');

// #region recipe_search
final query = state((ref) => '', name: 'query');

final typeQuery = action(
  (ref, String text) => ref.set(query.to(text.trim())),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 300)),
  name: 'typeQuery',
);

final results = asyncDerived((ref) async {
  final text = ref.watch(query);
  if (text.isEmpty) return const <String>[];
  return ref
      .watch(searchApi)
      .search(text, abort: ref.cancelSignal.whenCancelled);
}, name: 'results');
// #endregion recipe_search

class FeedApi {
  Future<List<int>> ids({required Future<void> abort}) async =>
      List.generate(100, (i) => i);
}

final feedApi = state((ref) => FeedApi(), name: 'feedApi');
const pageSize = 20;

// #region recipe_pagination
final feedIds = asyncDerived(
  (ref) => ref.watch(feedApi).ids(abort: ref.cancelSignal.whenCancelled),
  name: 'feedIds',
);
final shown = state((ref) => pageSize, name: 'shown');

final page = asyncDerived((ref) async {
  final count = ref.watch(shown);
  final ids = await ref.watch(feedIds.future);
  // One node per item: loading the next page keeps the items already
  // loaded; items the page stops showing (another feed, new ids after a
  // refresh) are released.
  return Future.wait([
    for (final id in ids.take(count)) ref.watch(product(id).future),
  ]);
}, name: 'page');

void loadMore(Ref ref) {
  if (ref.read(page).isLoading) return;
  ref.update(shown, (n) => n + pageSize);
}
// #endregion recipe_pagination

// #region recipe_persist
final themeMode = state((ref) => ThemeMode.system, name: 'themeMode');

void Function() persistTheme(
  OrvoContainer container,
  void Function(String) save,
) => container.listen(themeMode, (_, mode) => save(mode.name));
// #endregion recipe_persist

// #region recipe_optimistic
final likes = family((int postId) => state((ref) => 0, name: 'likes($postId)'));

final like = action((ref, int postId) async {
  ref.update(likes(postId), (n) => n + 1); // show it now
  try {
    await ref.read(payments).track('like $postId');
  } catch (_) {
    ref.update(likes(postId), (n) => n - 1); // roll back
    rethrow;
  }
}, name: 'like');
// #endregion recipe_optimistic

// Keeps unused-element lints quiet for helpers that only exist to give the
// snippets something to call.
final Object guideAnchors = [twoContainers, total, card, dashboard, unawaited];
