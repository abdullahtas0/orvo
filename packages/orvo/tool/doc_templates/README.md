<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/brand/logo-dark.png">
    <img alt="orvo" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/brand/logo-light.png" width="340">
  </picture>
</p>

<h3 align="center">State that tells the truth.</h3>

<p align="center">
  Reactive state, async data, actions and the app lifecycle for Flutter,<br>
  correct at every moment, on every platform Flutter runs on.
</p>

<p align="center">
  <a href="https://pub.dev/packages/orvo"><img alt="pub" src="https://img.shields.io/pub/v/orvo?color=FF6B35&label=pub.dev"></a>
  <a href="https://github.com/abdullahtas0/orvo/actions/workflows/ci.yml"><img alt="ci" src="https://github.com/abdullahtas0/orvo/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/abdullahtas0/orvo/actions/workflows/e2e.yml"><img alt="e2e" src="https://github.com/abdullahtas0/orvo/actions/workflows/e2e.yml/badge.svg"></a>
  <img alt="platforms" src="https://img.shields.io/badge/Android%20·%20iOS%20·%20web%20·%20Wasm%20·%20macOS%20·%20Windows%20·%20Linux-14B8A6">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-1B1F2A">
</p>

---

Most state bugs are not logic bugs. They are **timing** bugs:

- the total that is wrong for one frame, because half of what it depends on has updated and half has not ([test](test/core/graph_property_test.dart));
- the search results for *"flu"* that arrive after the results for *"flutter"*, and win ([test](test/api/async_property_test.dart));
- the payment that runs twice because the button was tapped twice ([test](test/api/action_test.dart));
- the `setState()` called during build ([test](test/flutter/build_property_test.dart));
- the draft that was never saved, because the app was closed from the task switcher and `paused` never came ([test](test/core/lifecycle_test.dart)).

You can write each of these correctly by hand, every time, in every screen. orvo's job is to make the correct version **the only one you can write**. Each line above links to the test that holds orvo to it.

```sh
flutter pub add orvo
```

## Thirty seconds

{{counter}}

Three things to notice. There is no class for the state, and no code generation. `ref.watch` works in `build` without a `BuildContext` lookup chain. And `doubled` is not stored anywhere: it is computed when someone reads it, and recomputed only when `counter` changes.

## The whole language

orvo has one way to declare things and one way to read them. Everything else is a consequence.

### `state`: a fact you can change

{{tour_state}}

Writes are checked against the type at compile time: `cart.to(42)` does not compile.

### `derived`: a fact that follows

{{tour_derived}}

A derived value recomputes only when something it read has changed, and each affected value recomputes **once** per change, never with half-updated inputs. That is the glitch from the list above, gone ([property tests on thousands of random graphs](test/core/graph_property_test.dart)).

{{tour_widget}}

A widget rebuilds when a value it watched changes, and only then. `CartBadge` above does not rebuild when an item is renamed, because the count did not change.

### `asyncDerived`: a fact that arrives

{{tour_async}}

Change `city` while a request is in flight and the old request receives a cancel signal, and its result is ignored even if it arrives last ([race tests](test/api/async_property_test.dart)). The value is an `AsyncValue`, a sealed type with four states that a `switch` covers completely:

{{tour_switch}}

Loading and error states keep the previous data (`valueOrNull`), so a refresh never blanks the screen.

### `stream`: a fact that keeps arriving

`stream((ref) => connectivity.onChanged)` is an async value fed by a `Stream`: subscribed while watched, the last value kept when nobody watches ([guide](doc/guide/02-async.md#6-values-that-arrive-as-a-stream)).

### `.future`: a fact that waits for another

{{tour_future}}

`headline` reloads when `weather` reloads, keeps its previous text meanwhile, and its future always completes, even if the run it was waiting for was replaced ([ADR-0020](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0020-async-node-beklemek.md)).

### `family`: a fact per id

{{keyed}}

Each key is its own node. The page for story 2 never shows story 1 while it loads. When nothing watches a key any more, it is released after the current event and its request is cancelled.

### `query`: a fact from a server

{{query_keyed}}

A `query` is an async definition that knows how old its data may be. Fresh data is never fetched again; stale data stays on screen and reloads when the screen comes back, when the app becomes visible, and when the device comes back online. Failures retry with backoff, and `ref.invalidate(todo)` after a write reloads what is on screen. It comes from `package:orvo/query.dart` ([guide](doc/guide/09-query.md)).

When one tap changes several places (the list, the item's detail, a counter), `ref.optimisticAll` shows them all at once and undoes them all together if the request fails:

{{query_optimistic_all}}

### `paged`: a list that grows

{{paged_basic}}

`paged` loads a list one page at a time. `ref.loadMore` asks for the next page and does nothing while one loads or at the end, so it is safe to call on every scroll event. A failed page keeps the list on screen with `loadMoreError`, and calling `loadMore` again retries it. When a value the first page watched changes, or on `refresh`, the list starts again from the first page, and the old pages stay on screen until it arrives. It comes from `package:orvo/collection.dart` ([guide](doc/guide/10-paged.md)).

### `persisted`: a fact that survives a restart

{{persist_basic}}

A `persisted` state is saved after it changes and restored when the app starts. Every save is debounced, and pending saves run at once when the app is hidden. The stored value carries its version, and `migrate` brings old data up to date. If stored data cannot be read, the state starts from its initial value and the data is kept until the user changes something, so a bug in a new version does not erase it. You bring the storage (shared_preferences, hive, a file) through a two-method interface. It comes from `package:orvo/persist.dart` ([guide](doc/guide/11-persist.md)). Its sibling `restorable` brings back where the user was after Android or iOS killed the app in the background, which none of riverpod, bloc or provider support.

### `OrvoScope`: a different fact for one part of the tree

{{scope_row}}

An `OrvoScope` inside another one replaces definitions for the widgets below it. You do not list what belongs to the scope: orvo follows what each definition reads. `isSelected` and `author` read the row's todo, so each row computes its own; `todos` reads nothing a row overrides, so all rows share one request and one cache; `selectedId` is not overridden, so a row writes the app's. When a definition starts reading an override later (a branch flips, an `await` returns), it moves into the scope before the scope sees a wrong value. riverpod needs a hand-kept `dependencies` list on every provider in that chain for the same thing. With 1000 row scopes, keeping every row current through 100 selection changes took 17.5 ms in orvo and 558 ms with riverpod 3.5.0's scoped providers ([benchmark](benchmark/RESULTS.md), [guide](doc/guide/12-scopes.md)).

### `history`: a fact you can take back

{{history_editor}}

Changes made in the same event are one step; undo and redo are not steps; a new change drops the redo. It works on any `state`, several at once, from `package:orvo/history.dart` ([guide](doc/guide/13-history.md)).

### `action`: a thing that happens

{{actions}}

The policy is part of the definition, not of every call site:

| Policy | What a second call does while the first runs |
|---|---|
| `Concurrency.concurrent` | runs as well (the default) |
| `Concurrency.drop` | is ignored: a double tap pays once |
| `Concurrency.restart` | cancels the first: its cancel signal fires, its result is ignored |
| `Concurrency.queue` | waits its turn |
| `Concurrency.debounce(d)` | replaces the first, until calls pause for `d` |

`ref.run` never throws, so it is safe in `onPressed`; the error is in the action's state. `ref.attempt` tells done, failed and skipped (a dropped double tap) apart when you want the outcome. `task` defines an action without an argument (`ref.trigger(signOut)`), and `ref.reset` clears an outcome when a screen opens again.

### The app's own weather

React to the lifecycle like any other value: `polling` is true while the app is visible.

{{tour_lifecycle}}

Or act on a transition, synchronously, the moment it happens:

{{lifecycle}}

The lifecycle is normalized across platforms, because the platforms do not agree. `paused` never arrives on desktop or the web; `detached` is not guaranteed anywhere. `hidden` is the one signal that arrives everywhere before the app can disappear, so that is where saving belongs ([the platform contract, with sources](https://github.com/abdullahtas0/orvo/blob/main/docs/PLATFORMS.md)).

## Less code, same behavior

The same feature, a debounced search where a newer query aborts the request in flight, written with each library in the idiom its own documentation recommends, and checked by **one behavior test that runs against all three**:

{{orvo_search_feature}}

| | Lines | Types you write | Extra packages |
|---|---|---|---|
| **orvo** | **13** | **0** | **0** |
| riverpod 3.5.0 | 22 | 1 | 0 |
| bloc 9.2.3 | 41 | 3 | 1 |

Counted by the test on 2026-12-31. The two other implementations follow riverpod's debounce recipe and bloc's search example, both cited by commit. The comparison, its limits, and the code: [benchmark/RESULTS.md](benchmark/RESULTS.md#simplicity-one-feature-in-three-libraries-2026-12-02).

### A whole feature from a real app

A story feed with everything production apps need at once: debounced search where a newer query aborts the one in flight, infinite scroll, a like that shows at once in the detail and in the list and goes back if the server refuses, likes made offline that are stored and sent when the connection returns (also after the app was killed), and the app reopening where the user left it after the OS killed it. Written three times, each in its library's documented idiom, and checked by **one behavior test of eight scenarios that runs against all three**; all three pass:

| | Lines | Types you write | Extra packages |
|---|---|---|---|
| **orvo** | **57** | **0** | **0** |
| riverpod 3.5.0 | 181 | 7 | 0 |
| bloc 9.2.3 | 223 | 12 | 3 (`hydrated_bloc`, `bloc_concurrency`, `stream_transform`) |

Counted by the test on 2026-12-31. The offline queue and "where the user was" exist in neither riverpod nor bloc, so those parts are written by hand there; in orvo they are `offlineQueue` and `restorable`. The code: [`orvo_benchmarks/lib/torture`](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo_benchmarks/lib/torture).

## What it costs

Speed is not the reason to choose orvo; the behavior above is. This is what it costs. Every number comes from a benchmark in this repository, on the machine and date given with it.

The same Flutter app, 1000 cells that each show their own value, on GitHub's machine:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-dark.png">
  <img alt="Time per frame: Flutter alone, orvo, bloc written in two ways, and riverpod" src="https://raw.githubusercontent.com/abdullahtas0/orvo/main/packages/orvo/doc/benchmarks/flutter-light.png" width="100%">
</picture>

{{include:benchmark/latest/flutter.md}}

- **orvo and bloc with a `Cubit` per cell are level.** One `Cubit` that holds the whole list costs more: every change copies the list and runs every `BlocSelector`.
- **riverpod** takes longer when every cell changes at once. With 100 cells per frame it was about half a millisecond slower, in 9 of these 10 runs and in all 10 of [the next measurement](https://github.com/abdullahtas0/orvo/actions/runs/52959893167). With one cell there is no clear difference.
- **On a phone** (Huawei P40 Pro, Android 10) every cell at once gives the same picture: orvo adds 0.5 ms to a frame of 38 ms, bloc 1.1 ms with a `Cubit` per cell and 3.1 ms with one list, riverpod 5.1 ms. [All phone results](https://github.com/abdullahtas0/orvo/tree/main/packages/orvo/benchmark/phone).

[The latest measurement](https://github.com/abdullahtas0/orvo/tree/benchmark-results) is repeated every week, with every run and the steps to repeat it in your own fork.

Without Flutter, the reactive core next to other Dart libraries:

{{include:benchmark/latest/summary.md}}

Every pull request that changes orvo runs the benchmarks again, and CI fails if orvo falls far behind preact_signals or riverpod measured on the same machine.

## Tested like it matters

- **Every behavioural invariant** of the core (glitch-freedom, laziness, cancellation, lifecycle order, privacy, releasing unused nodes, …) has a scenario test and a **property test**: random inputs, thousands of seeds, checked against a model ([invariants](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md), [coverage table](https://github.com/abdullahtas0/orvo/blob/main/docs/TESTING.md)). Each property test was checked to fail when its rule is broken on purpose.
- **Every platform:** end-to-end tests on Android, iOS, macOS, Windows, Linux, and in Chrome, Firefox and Safari, in debug and in AOT builds (the iOS simulator runs debug only), for an example app and for a real app.
- **The real app** is [orvo news](https://github.com/abdullahtas0/orvo/tree/main/apps/orvo_news), a Hacker News reader against the live API. Every module is used there first.
- **Every code block** in this README and in the guides is compiled and analyzed in CI.

## Testing your code

{{testing}}

`package:orvo/testing.dart` has no dependency on `flutter_test`, so the same tests run on the VM, in Chrome with dart2js, and with dart2wasm. It also has a fake clock, an event recorder and the lifecycle sequences of each platform. [Testing guide](doc/guide/06-testing.md).

## See it think

In debug builds every `OrvoScope` appears in the **orvo** tab of Flutter DevTools:

- **Graph:** the live dependency graph, including which widgets watch what, and each value.
- **Why it rebuilt:** select a widget and follow its last rebuild back to the write that caused it, even across an `await`.
- **History:** every state write; click one to take the app back to that moment, then back to now.
- **Queries:** every query and paged list, fresh or stale, when it will be released; invalidate, refetch, and inject a failure, a delay or a lost connection to see your error and loading screens without touching the server.
- **Performance:** the most expensive computations and the most rebuilt widgets.

Values show only their type unless you ask for more, nodes marked `sensitive` are always redacted, and release builds contain none of it. [DevTools guide](doc/guide/07-devtools.md).

## Errors that teach

Every error orvo throws has a stable code, `OV001` to `OV010`, and a page that explains why it happened and what to do ([error reference](https://github.com/abdullahtas0/orvo/blob/main/docs/errors.md)).

## Guides

1. [Thinking in orvo](doc/guide/01-thinking-in-orvo.md): definitions, containers, the one reading rule, `select`
2. [Async data](doc/guide/02-async.md): cancellation, `.future`, refresh, reloading without a spinner, combining sources, streams
3. [Actions](doc/guide/03-actions.md): the five policies, `attempt`, actions without an argument, `reset`
4. [Data per key](doc/guide/04-keyed-data.md): `family` and when keys are released
5. [The app lifecycle](doc/guide/05-lifecycle.md): saving on time, on every platform
6. [Testing](doc/guide/06-testing.md)
7. [DevTools and debugging](doc/guide/07-devtools.md)
8. [Recipes](doc/guide/08-recipes.md): search, settings, optimistic updates of local state, GoRouter, cancelling Dio and http requests, pull to refresh
9. [Server data with `query`](doc/guide/09-query.md): freshness, cache time, refetch on return and reconnect, retry, invalidation
10. [Lists that grow with `paged`](doc/guide/10-paged.md): pages, loading more, starting over, items that change on their own
11. [Saved state with `persisted`](doc/guide/11-persist.md): stores, codecs, versions and migrations, failures, and `restorable` after the OS killed the app
12. [Scopes](doc/guide/12-scopes.md): a value per list row, a preview with fake data, what a scope shares and what it computes
13. [Undo and redo with `history`](doc/guide/13-history.md)
14. [Widgets](doc/guide/14-widgets.md): stateful screens, `ref.listen`, start-up work, releasing resources, naming

Coming from provider, riverpod or bloc? The [migration guide](https://github.com/abdullahtas0/orvo/blob/main/docs/migration.md) maps every concept. orvo works next to them, so you can move one screen at a time.

## Lints and quick fixes

[`orvo_lint`](https://pub.dev/packages/orvo_lint) warns while you type about the mistakes that compile but do not work: `ref.watch` in an `onPressed` (it only reads there), a definition created in `build` (a new one on every build), a request inside a query or an action that is not given the ref's cancel signal (orvo's `CancelSignal`, Dio's `CancelToken`, http's `abortTrigger`), a `switch` that shows a spinner on every background refetch, a selector written inline where it makes a new selection on every rerun, an `onRefresh` that ends before the reload starts, a write or an action run inside a `derived` (it throws at runtime), a query that watches a whole value without `==` to read one field (it reloads on every new value), and an asynchronous action that a tap starts without a concurrency policy (a double tap runs it twice). Alt+Enter fixes the first, the cancel signal, the `onRefresh` and the policy, and converts a `StatelessWidget` or riverpod `ConsumerWidget` to an `OrvoWidget`. Add it to `analysis_options.yaml`:

```yaml
plugins:
  orvo_lint: ^1.5.0
```

## With an AI coding agent

Give your agent one link, and it has the whole of orvo: API, guides, migration and rules.

- **Everything in one file:** `https://raw.githubusercontent.com/abdullahtas0/orvo/main/llms-full.txt`
- **An index of the documents** ([llms.txt](https://llmstxt.org) standard): `https://raw.githubusercontent.com/abdullahtas0/orvo/main/llms.txt`
- **Skills in your project:** `dart run skills@ get` installs orvo's rules for agents (core, async, actions, migration, testing).

For example: *"Read https://raw.githubusercontent.com/abdullahtas0/orvo/main/llms-full.txt, then migrate the search feature in lib/search from bloc to orvo, one feature at a time, and move its tests."*

## What 1.x is, and is not

1.0 is the core, with a public API that only grows from here ([what is frozen](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0022-1.0-api-dondurma.md)). 1.1 adds `query`; 1.2 adds `paged`, `optimistic` and `persisted`; 1.3 adds `restorable` and `offlineQueue`; 1.4 adds scopes that override definitions for a subtree; 1.5 adds time travel, a query inspector and a performance view in DevTools, `history` for undo and redo, `optimisticAll`, and `ref.listenable`; 1.6 adds `orvo_lint`; 1.7 adds `OrvoStatefulWidget`, `ref.listen` in widgets, `ref.onDispose`, `attempt`, `task` and `reset` for actions, `ref.refresh`, and preloaded persistence; 1.8 adds `stream` and `select`; 1.9 adds `ref.attemptTrigger`. Next on the [roadmap](https://github.com/abdullahtas0/orvo/blob/main/docs/ROADMAP.md). Each addition is optional and comes with its own design record.

## Contributing

Issues and pull requests are welcome. Read [CONTRIBUTING.md](https://github.com/abdullahtas0/orvo/blob/main/CONTRIBUTING.md) first: decisions go through design records, behavior through tests, and performance claims through benchmarks. MIT licensed.
