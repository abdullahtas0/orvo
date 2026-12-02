# DevTools and debugging

## The orvo tab

In debug builds, every `OrvoScope` appears in the **orvo** tab of Flutter DevTools:

- **Graph:** every node, its dependencies and dependents, and which widgets watch what.
- **Values:** each node's value, version, and for async values, freshness.
- **Timeline:** recomputations, effect runs and writes. Select one to see its **cause chain**: which write, through which dependency, made it run. The chain continues across `await`: the result of an async load links back to the change that started the load ([ADR-0015](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0015-gozlemci-api-cekirdekle-birlikte.md)).

Nothing is recorded until you press **Record events**, and release and profile builds contain none of this code.

```dart
void runDebuggable(Widget app) => runApp(
  OrvoScope(
    name: 'shop',
    // Show values in DevTools (debug builds only); the default shows types.
    describeValue: (value) => '$value',
    child: app,
  ),
);
```

## Privacy

By default DevTools and observers see only the **type** of a value. `describeValue` opts in to more. A node created with `sensitive: true` is always redacted, whatever `describeValue` does, including in error messages and snapshots:

```dart
final authToken = state<String?>((ref) => null, sensitive: true, name: 'token');
```

A property test writes random secrets into random sensitive nodes and checks that no event and no snapshot ever contains them ([INV-51](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

## Observers

The same events DevTools uses are available to your code, for logging or analytics:

```dart
final class PrintWrites implements GraphObserver {
  @override
  void onEvent(GraphEvent event) {
    if (event is SourceWritten) {
      debugPrint('${event.node?.label} = ${event.value}');
    }
  }
}
```

Pass it as `OrvoScope(observer: PrintWrites())`. `container.inspect()` returns a snapshot of the whole graph without computing anything.

## Error codes

| Code | Error | Usually means |
|---|---|---|
| OV001 | `CycleError` | two values depend on each other |
| OV002 | `DisposedNodeError` | a node was used after its container was disposed |
| OV003 | `WriteDuringComputeError` | a `derived` computation tried to write |
| OV004 | `EffectLoopError` | effects kept triggering each other |
| OV005 | `EffectErrors` | several effects failed in one flush |
| OV006 | `LifecycleHookErrors` | lifecycle hooks failed |
| OV007 | `MissingScopeError` | a widget needs an `OrvoScope` above it |
| OV008 | `ActionCancelled` | an action did not run (dropped, superseded, debounced, disposed) |
| OV009 | `ActionDuringComputeError` | an action was run inside a computation |
| OV010 | `NestedScopeError` | an `OrvoScope` inside another one |

Each has a page with the cause and the fix: [error reference](https://github.com/abdullahtas0/orvo/blob/main/docs/errors.md).

Next: [Recipes](08-recipes.md).
