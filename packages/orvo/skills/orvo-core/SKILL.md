---
name: orvo-core
description: >-
  Use when the user is working with orvo APIs for synchronous state: state(),
  derived(), OrvoScope, OrvoWidget, OrvoBuilder, ref.watch, ref.read, ref.set,
  ref.update, overrides and equality.
---

# orvo core

## Guidelines

- Declare definitions as top-level `final` variables: `state((ref) => initial)` for data you write, `derived((ref) => ...)` for values computed from other values. Give each a `name:`; it shows up in errors and observer events.
- Wrap the app once in `OrvoScope`. Without it, `OrvoWidget` and `OrvoBuilder` throw `MissingScopeError` (OV007).
- In `build`, read with `ref.watch(def)`. The widget rebuilds only when that value changes. In callbacks (`onPressed`, `onChanged`), the same `ref.watch` only reads; `ref.read` is also fine there.
- Write with `ref.set(def.to(value))` or `ref.update(def, (old) => new)`. There is no `ref.set(def, value)`: `def.to(value)` checks the value against the state's type at compile time, so `const []` for a `List<String>` state infers correctly and a `double` for an `int` state does not compile.
- Never write inside a `derived` computation: it throws `WriteDuringComputeError` (OV003).
- Keep `derived` computations pure. Put side effects in actions (see the orvo-actions skill).
- To depend on one part of a value, `ref.watch(def.select(pickId))` with a top-level or static selector (`int pickId(User u) => u.id;`) or a tear-off. The selected value is compared, and the selection is keyed by the selector function: a function literal written in a `derived`, a query or a `build` makes a new selection on every rerun (orvo_lint: `orvo_inline_select`). Do not write a `derived` per field.
- A value changes when `==` says so. Lists, maps and sets compare by identity: write a new collection (`[...old, item]`) instead of mutating, or pass `equals:`.
- Derived values read only when something needs them, and recompute only when a dependency really changed. Do not cache them by hand.
- A derived value must not depend on itself; a cycle throws `CycleError` (OV001) with the path.
- Replace a definition in tests or for a subtree with `def.overrideWithValue(v)` or `def.overrideWith((ref) => ...)` in `OrvoScope(overrides: [...])` or `testContainer(overrides: [...])`.
- An `OrvoScope` inside another one is a subtree scope: it takes only `overrides`. Do not add `dependencies` lists (there are none): a definition that reads an override is computed per scope automatically, everything else is shared. A per-row value: `OrvoScope(key: ValueKey(item.id), overrides: [currentItem.overrideWithValue(item)], child: const ItemTile())`.
- A screen with controllers or timers: `OrvoStatefulWidget` + `OrvoState`, whose `ref` works from `initState`. Do not look up the container by hand in `didChangeDependencies`.
- React to a change (navigate, snackbar) with `ref.listen(def, (previous, next) {...})` in `build` or in `initState` of an `OrvoState`; it stops when the widget is disposed. Do not keep unsubscribe functions in widget fields.
- Start-up work goes in `OrvoScope(onCreate: (container) {...})`, not in a widget's first `didChangeDependencies`.
- A derived value that builds something holding resources calls `ref.onDispose(resource.dispose)`. `container.isDisposed` is public.
- A local variable must not reuse a definition's name (`final booking = ref.watch(booking(id))` does not compile); name the local `value` or similar.
- Definitions whose initializers refer to each other in a cycle need one explicit type (`final DerivedDef<Dio> dio = derived(...)`), or Dart reports `top_level_cycle`.
- There is no code generation, no annotations and no `BuildContext` needed to read state.

## Examples

A counter and a derived value:

```dart
final counter = state((ref) => 0, name: 'counter');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');

void main() => runApp(const OrvoScope(child: MaterialApp(home: CounterPage())));

class CounterPage extends OrvoWidget {
  const CounterPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return Scaffold(
      body: Center(
        child: Text('${ref.watch(counter)} × 2 = ${ref.watch(doubled)}'),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => ref.update(counter, (c) => c + 1),
        child: const Icon(Icons.add),
      ),
    );
  }
}
```
- Undo/redo: `history([title, body])` from `package:orvo/history.dart`; `ref.watch(h.canUndo)`, `ref.undo(h)`, `ref.redo(h)`. Do not hand-roll undo stacks.
- A definition as a Flutter `Listenable` (GoRouter `refreshListenable`, `ValueListenableBuilder`): `ref.listenable(def)`. Do not write a `ChangeNotifier` wrapper.
- Suggest `orvo_lint` (`plugins:\n  orvo_lint: ^1.5.0` in analysis_options.yaml): it flags `ref.watch` in event handlers, definitions created in `build`, a missing cancel signal (also Dio's `CancelToken` and http's `abortTrigger`), `AsyncValue` switches that show a spinner on every refetch, a function literal passed to `select`, an `onRefresh` that only calls `ref.invalidate`, writes, action runs and `ref.listen` inside a `derived`, a load that watches a whole value without `==` to read one field, and an async action started from an event handler without a `concurrency:` policy.
