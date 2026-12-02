// Snippets used in README.md and doc/guide/10-paged.md (see counter.dart).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
// #region paged_import
import 'package:orvo/collection.dart';
// #endregion paged_import
import 'package:orvo/orvo.dart';
import 'package:orvo/query.dart';

class Product {
  const Product(this.id, this.name);
  final int id;
  final String name;
}

class ShopApi {
  Future<List<Product>> search(
    String term, {
    required int offset,
    required CancelSignal cancel,
  }) async => [
    for (var i = offset; i < math.min(offset + 20, 95); i++)
      Product(i, '$term $i'),
  ];
  Future<List<int>> productIds({required CancelSignal cancel}) async => [
    for (var i = 0; i < 95; i++) i,
  ];
  Future<Product> product(int id, {required CancelSignal cancel}) async =>
      Product(id, 'product $id');
}

final shopApi = state((ref) => ShopApi(), name: 'shopApi');

// #region paged_basic
final results = family(
  (String term) => paged<int, Product>(
    (ref, offset) async {
      final page = await ref
          .watch(shopApi)
          .search(term, offset: offset, cancel: ref.cancelSignal);
      return PageResult(page, next: page.length < 20 ? null : offset + 20);
    },
    first: 0,
    name: 'results($term)',
  ),
);

class Results extends OrvoWidget {
  const Results(this.term, {super.key});

  final String term;

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(results(term));
    final list = value.valueOrNull; // kept while a new search loads
    if (list == null) {
      return value is AsyncError
          ? Text('Could not search: ${value.error}')
          : const CircularProgressIndicator();
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 500) ref.loadMore(results(term));
        return false;
      },
      child: ListView(
        children: [
          for (final product in list.items) Text(product.name),
          if (list.isLoadingMore) const LinearProgressIndicator(),
          if (list.loadMoreError != null)
            TextButton(
              onPressed: () => ref.loadMore(results(term)),
              child: const Text('Could not load more. Retry'),
            ),
        ],
      ),
    );
  }
}
// #endregion paged_basic

// #region paged_keys
final product = family(
  (int id) => query(
    (ref) => ref.watch(shopApi).product(id, cancel: ref.cancelSignal),
    staleTime: const Duration(minutes: 5),
    name: 'product($id)',
  ),
);

final productIds = query(
  (ref) => ref.watch(shopApi).productIds(cancel: ref.cancelSignal),
  name: 'productIds',
);

/// The list holds ids; each row watches its product, so a product that
/// reloads anywhere updates in the list too.
final catalog = paged<int, int>(
  (ref, offset) async {
    final ids = await ref.watch(productIds.future);
    final end = math.min(offset + 20, ids.length);
    final page = ids.sublist(offset, end);
    // Load the page's products before it is shown. Read, not watched: one
    // product reloading must not send the list back to its first page.
    await Future.wait([for (final id in page) ref.read(product(id).future)]);
    return PageResult(page, next: end < ids.length ? end : null);
  },
  first: 0,
  name: 'catalog',
);

class CatalogRow extends OrvoWidget {
  const CatalogRow(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context, Ref ref) =>
      Text(ref.watch(product(id)).valueOrNull?.name ?? '…');
}
// #endregion paged_keys

class FakeShopApi extends ShopApi {}

// #region paged_test
final container = OrvoContainer(
  overrides: [shopApi.overrideWithValue(FakeShopApi())],
);
// #endregion paged_test
