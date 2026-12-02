# Data per key

A product page, a chat thread, a row in a list: most apps have values that exist once per id. `family` turns a definition into one definition per key.

```dart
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
```

`product(42)` is an ordinary definition. Watch it, refresh it, await `product(42).future`, override it. Equal keys share one node in a container, so every widget that shows product 42 shows the same value, loaded once ([INV-33](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

```dart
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
```

`ProductRow` watches `inCart(id)`, a boolean for one id, not the whole cart. Adding product 7 to the cart rebuilds the row for product 7 and nothing else. In the dogfood app, moving from "every row watches the set" to "every row watches its own key" took a bookmark tap from 10 row rebuilds to 2.

## Keys

Keys must compare by value: `int`, `String`, enums, records, or classes that implement `==` and `hashCode`.

```dart
final cell = family(
  ((int, int) at) => state((ref) => 0, name: 'cell(${at.$1},${at.$2})'),
);

void paint(Ref ref) => ref.set(cell((3, 4)).to(1));
```

## When keys go away

A keyed node lives while something watches it: a widget, a derived value, an effect, a `listen`. When the last watcher goes away, the node is released after the current event, and a running async computation is cancelled ([INV-34](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)). Scroll a product off screen for good, and its request stops and its memory goes.

Three details make this safe:

- **A re-run does not let go of its keys.** An async value that re-runs watches its keys again only after its own `await`s, which can take a request's time. Until the new run settles, it keeps what the previous run watched after an `await`, so those keys survive the re-run instead of being fetched again. (1.0 let them go during that time; 1.1 fixes it.)
- **"After the current event", not immediately.** A key nothing watches is released at the end of the event, not in a microtask.
- **A key that is only read is released too.** `ref.read(product(1))` in a callback creates the node and lets it go after the event. If you need a key to stay, watch it.
- **An awaited future is honored.** If `ref.read(product(1).future)` is being awaited, the key is kept until that load completes, so the awaiting code gets its result instead of an error.

Global definitions (not keyed) are never released: they live as long as their container.

## Overriding a family

`product.overrideWith((id) => asyncDerived((ref) async => fakeProduct(id)))` replaces every key in one container, which is what tests usually want.

Actions are not keyed (`family` rejects them): an action already takes an argument, so pass the key as the argument.

Next: [The app lifecycle](05-lifecycle.md).
