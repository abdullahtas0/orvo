# orvo_lint

Lint rules, quick fixes and an assist for [orvo](https://pub.dev/packages/orvo), the Flutter state management package. It is an analysis server plugin: the warnings show in your IDE and in `dart analyze` / `flutter analyze`, and the fixes are one Alt+Enter (⌥⏎ on macOS) away.

## Setup

Add it to `analysis_options.yaml` at the root of your package or workspace, then restart the Dart analysis server:

```yaml
plugins:
  orvo_lint: ^1.0.0
```

No `dev_dependencies` entry is needed. Requires Dart 3.13 or later (analysis server plugins).

## Rules

| Rule | Catches | Quick fix |
|---|---|---|
| `orvo_watch_in_event_handler` | `ref.watch` inside `onPressed`, `onTap` and other `on…` callbacks, where it only reads and the widget does not rebuild | Use `ref.read` |
| `orvo_definition_in_build` | `state`, `derived`, `query` and other definitions created in a `build` method: a new definition, with a new value, on every build | |
| `orvo_missing_cancel_signal` | a call inside `asyncDerived`, `query`, `paged` or an `action` that takes a `CancelSignal` but is not given `ref.cancelSignal`, so replaced or unwatched work keeps its request running | Pass `ref.cancelSignal` |

All three are warnings, on by default. Turn one off with `// ignore: orvo_definition_in_build` on a line, or in `analysis_options.yaml`:

```yaml
plugins:
  orvo_lint:
    version: ^1.0.0
    diagnostics:
      orvo_definition_in_build: false
```

## Assist

**Convert to OrvoWidget:** on the header of a `StatelessWidget`, or of riverpod's `ConsumerWidget` when you migrate, it changes the superclass to `OrvoWidget`, the `build` method to `build(BuildContext context, Ref ref)`, and adds the orvo import.

## How the rules recognize orvo

By where a type or function is declared, never by name alone: your own `Ref`, `watch` or `state` are not mistaken for orvo's.
