# orvo_lint

Lint rules, quick fixes and an assist for [orvo](https://pub.dev/packages/orvo), the Flutter state management package. It is an analysis server plugin: the warnings show in your IDE and in `dart analyze` / `flutter analyze`, and the fixes are one Alt+Enter (⌥⏎ on macOS) away.

## Setup

Add it to `analysis_options.yaml` at the root of your package or workspace, then restart the Dart analysis server:

```yaml
plugins:
  orvo_lint: ^1.5.0
```

No `dev_dependencies` entry is needed. Requires Dart 3.13 or later (analysis server plugins).

## Rules

| Rule | Catches | Quick fix |
|---|---|---|
| `orvo_watch_in_event_handler` | `ref.watch` inside `onPressed`, `onTap` and other `on…` callbacks, where it only reads and the widget does not rebuild | Use `ref.read` |
| `orvo_definition_in_build` | `state`, `derived`, `query` and other definitions created in a `build` method: a new definition, with a new value, on every build | |
| `orvo_missing_cancel_signal` | a call inside `asyncDerived`, `query`, `paged`, an `action` or a `task` that can be cancelled but is not given the ref's cancel signal, so replaced or unwatched work keeps its request running: an orvo `CancelSignal`, Dio's `CancelToken` (`cancelToken:`), or package:http's `abortTrigger` | Pass `ref.cancelSignal`, or `ref.cancelSignal.whenCancelled` for http |
| `orvo_async_data_only_switch` | a `switch` over an `AsyncValue` that shows data only for `AsyncData`: a reload (a refresh, a refetch when the app comes back) keeps its data in `AsyncLoading`, so the screen flashes its loading case | |
| `orvo_inline_select` | a function literal passed to `select` in a computation or in `build`: a selection is keyed by its selector function, so each rerun makes a new selection and runs the selector again | Use a top-level or static function, or a tear-off |
| `orvo_refresh_without_wait` | an `onRefresh` callback that only calls `ref.invalidate`: it completes at once, so a `RefreshIndicator` stops spinning before the reload has started | Use `() => ref.refresh(def)`, which completes when the load settles |
| `orvo_side_effect_in_derived` | `ref.set`, `ref.update`, `ref.setData`, `ref.run` (and `trigger`, `attempt`, `runOrThrow`) or `ref.listen` in a `derived` computation: derived values must be pure, so these throw at runtime: OV003 for a write, OV009 for an action, a `StateError` for `listen` | Move it into an action, an event handler or `ref.listen` from a widget |
| `orvo_watch_field_in_load` | a `query`, `asyncDerived`, `stream` or `paged` load that reads one field of a watched value whose type has no `==` (`ref.watch(me)?.id`): every new value is a change, even with the same field, so the load runs again and sends its request again. A method call on a field without `==` either (`ref.watch(api).todos.list()`) is not reported: selecting it would not help | Watch `def.select(pick)` with a top-level selector |
| `orvo_action_without_policy` | an `action` or `task` with asynchronous work, started from `onPressed`, `onTap` or another `on…` callback, also through a method of the same file (`onPressed: _pay`), whose definition names no `concurrency:` policy: a double tap runs it twice. Not reported: an action that only writes state, a button that is off while the action runs (`busy ? null : …`, with `busy` computed from `ref.watch(action)`), a handler that checks right before the start that the action is not running (`if (ref.read(pay).isLoading) return;`, with no `await` in between), a method that another file passes on, and an action that arrives as a parameter. If the definition has a written type (`final ActionDef<int, void> pay = …`) and is in another file, the hint can stay in the IDE after you add the policy, until the calling file changes; `dart analyze` is right at once | Add `Concurrency.drop` to the definition, or `Concurrency.restart` for `onChanged`. `Concurrency.concurrent` says that twice is fine |

`orvo_async_data_only_switch`, `orvo_watch_field_in_load` and `orvo_action_without_policy` are hints, the others are warnings; all are on by default. Turn one off with `// ignore: orvo_lint/orvo_definition_in_build` on a line (with the plugin's name in front), or in `analysis_options.yaml`:

```yaml
plugins:
  orvo_lint:
    version: ^1.5.0
    diagnostics:
      orvo_definition_in_build: false
```

**When the rules do not run.** The analysis server says nothing when it leaves the plugin out, so clean output can also mean that no rule ran. Seen with Dart 3.14.4:

- A package with its own `analysis_options.yaml` gets the plugin only if that file includes the one that sets it up: `include: ../../analysis_options.yaml`.
- An analysis of a directory that also holds a package outside the `workspace:` list, with options that do not set up the plugin, runs it nowhere. Name the directories instead, one run each: `dart analyze apps/shop`.

In CI, let a file with a known mistake prove that the rules run, as [this repository does](https://github.com/abdullahtas0/orvo/blob/main/.github/scripts/lint_own_code.py).

## Assist

**Convert to OrvoWidget:** on the header of a `StatelessWidget`, or of riverpod's `ConsumerWidget` when you migrate, it changes the superclass to `OrvoWidget`, the `build` method to `build(BuildContext context, Ref ref)`, and adds the orvo import.

## How the rules recognize orvo

By where a type or function is declared, never by name alone: your own `Ref`, `watch` or `state` are not mistaken for orvo's.
