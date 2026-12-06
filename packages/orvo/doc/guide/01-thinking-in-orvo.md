# Thinking in orvo

Three ideas carry the whole package. Once they click, the rest is details.

## 1. A definition is a recipe, not a value

`state`, `derived`, `asyncDerived`, `action` and `family` do not create anything. They describe a value: how to start it, what it depends on, how it may change. They are top-level `final`s, and they are cheap.

The value lives in a **container**. Each container builds, on first use, one node per definition it is asked about, and keeps it to itself:

```dart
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
```

In an app, `OrvoScope` creates the container for you, connects it to Flutter's frames and the app lifecycle, and disposes it with the widget tree. In tests you create one per test. That is why tests never leak state into each other, and why overriding a definition (`overrideWithValue`, `overrideWith`) affects one container only.

## 2. One reading rule

There is one way to read and depend on a value, `ref.watch`, and one way to read without depending, `ref.read`. The same `Ref` is used everywhere: in `derived`, in `asyncDerived`, in actions, in widgets.

```dart
final total = derived((ref) {
  final items = ref.watch(prices); // a dependency: total follows it
  final rate = ref.read(taxRate); // read once, not followed
  return items.fold(0.0, (sum, p) => sum + p) * (1 + rate);
});
```

- **Inside `derived` and `asyncDerived`**, `watch` records a dependency. When it changes, the value is recomputed. In `asyncDerived`, reads after an `await` count too, as long as that run is still the latest.
- **Inside a widget's `build`**, `watch` makes the widget rebuild when the value changes.
- **In callbacks and actions**, use `read`: a tap handler has nothing to recompute.

Writing is just as uniform: `ref.set(def.to(value))` and `ref.update(def, (old) => next)`. A derived computation is not allowed to write (OV003): it describes a value, it does not cause effects.

### Watching one part of a value

`ref.watch(def)` reruns when the value changes by `==`. To rerun only when one part changes (an id, a locale), watch a selection:

```dart
// A top-level function: the same selection on every run.
String? accountId(Me? m) => m?.id;

final sessions = asyncDerived((ref) async {
  // Reloads when the account changes, not on every profile refresh.
  final owner = ref.watch(me.select(accountId));
  return ref.read(sessionsApi).sessions(owner, cancel: ref.cancelSignal);
}, name: 'sessions');
```

The selected value is what is compared, by `==` or by the `equals:` you pass. No extra definition to declare, and a selection nobody watches is released. The selection itself is keyed by the selector function, so pass a top-level or static function, or a tear-off: a function literal written in a `derived`, a query or a `build` is a new function on every run, and makes a new selection each time (the value stays right, but the selector runs again). [orvo_lint](https://pub.dev/packages/orvo_lint) points these out.

## 3. A change travels through a graph, once

Definitions that watch each other form a graph. Here is the smallest graph that breaks naive implementations:

```dart
final first = state((ref) => 'Ada');
final last = state((ref) => 'Lovelace');
final full = derived((ref) => '${ref.watch(first)} ${ref.watch(last)}');
final initials = derived(
  (ref) => '${ref.watch(first)[0]}${ref.watch(last)[0]}',
);
final card = derived((ref) => '${ref.watch(full)} (${ref.watch(initials)})');
```

`card` depends on `first` twice, through `full` and through `initials`. When `first` changes, a naive push model recomputes `card` twice, and the first time with a new `full` and an old `initials`: a glitch, a value that never existed. orvo marks what might be stale first, then recomputes on demand, in order. Each value is computed once per change, from consistent inputs, and only if someone needs it. If `full` recomputes to the same string, nothing below it runs at all.

This is checked, not hoped for: a property test builds thousands of random graphs, writes to them at random, and compares every observable value with a reference model ([graph property tests](../../test/core/graph_property_test.dart)).

## What orvo does not do

- **No code generation, no reflection.** What you read is what runs ([ADR-0003](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0003-codegen-yok.md)).
- **No `BuildContext` for state.** Dialogs, new routes and services read the same way widgets do.
- **No platform branches in your code.** The same definitions run on Android, iOS, the web (JS and Wasm), macOS, Windows and Linux; where platforms differ (the lifecycle, isolates), orvo hides the difference behind one behavior ([platform contract](https://github.com/abdullahtas0/orvo/blob/main/docs/PLATFORMS.md)).

Next: [Async data](02-async.md).
