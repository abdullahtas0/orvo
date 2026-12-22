# DevTools and debugging

## The orvo tab

In debug builds, every `OrvoScope` appears in the **orvo** tab of Flutter DevTools:

- **Graph:** every node, its dependencies and dependents, and which widgets watch what.
- **Values:** each node's value, version, and for async values, freshness.
- **Timeline:** recomputations, effect runs and writes. Select one to see its **cause chain**: which write, through which dependency, made it run. The chain continues across `await`: the result of an async load links back to the change that started the load ([ADR-0015](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0015-gozlemci-api-cekirdekle-birlikte.md)).

Nothing is recorded until you press **Record events**, and release and profile builds contain none of this code.

## Time travel

The **History** tab lists every state write while recording: which state, its value before and after, when. Click one and the app goes back to the moment right after it: every recorded state takes the value it had then, and everything computed from them follows. **Back to now** returns to the latest state. A change made in the app while you are in the past drops the writes after it, as undo does in an editor ([ADR-0032](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0032-zamanda-gezinme-ve-history.md)).

States are what travels; computed and async values are computed again from them. For undo and redo inside your app, see [History](13-history.md).

## Queries

The **Queries** tab shows every `query`, `paged` list and async value: loading, refreshing, data or error; fresh for how long, or stale; when a released key will be dropped; retries, optimistic changes, the current value. Per query: **Invalidate**, **Refetch**, and fault injection:

- **Fail next:** the next load fails, so you see your error screen and your retry policy at work, without touching the server.
- **Delay next 3 s:** the next result arrives late, so you see your loading and refreshing states.
- **Simulate offline:** the app sees the connection drop; refetch on reconnect and offline queues react as on a device.

Offline queues are listed with their pending calls, **Retry** and **Discard head** ([ADR-0033](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0033-query-inspector.md)).

## Why did this rebuild?

Select a widget, effect or derived value in the graph: **Why it rebuilt** follows its latest change back to the write that started it (`count written: 21 → doubled changed to 42 → label changed → CounterText`). The **Performance** tab lists the most expensive computations and effects of the recording (runs, total, average and slowest time) and the most rebuilt widgets; a click selects it in the graph ([ADR-0035](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0035-neden-yeniden-cizildi-ve-performans.md)).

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

## Why did my query reload?

Extra requests do not show on screen, only in an HTTP profile. An observer tells which change ran each async value or query: its first load, the dependency that changed, or `refresh(name)`, which is a refresh, an invalidate, a refetch trigger (the app became visible, the connection came back), polling or a retry.

```dart
/// Prints why each async value or query ran: its first load, a dependency
/// that changed, or `refresh(name)` (a refresh, an invalidate, a refetch
/// trigger, polling or a retry).
final class WhyReload implements GraphObserver {
  @override
  void onEvent(GraphEvent event) {
    if (event case EffectRan(:final node?, :final cause)
        when node.label.startsWith('async(')) {
      final by = cause.changedDependency?.label ?? 'its first load';
      debugPrint('${node.label} ran because of $by');
    }
  }
}

// OrvoScope(observer: WhyReload(), child: const App())
```

A query that reloads because of a dependency you did not expect often reads a whole object where it needs one field: `ref.watch(me.select(accountId))`, with `String? accountId(Me? m) => m?.id;` at the top level, reloads it only when the id changes.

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

A failure is a `ComputationFailed` event: a `derived` value or an effect that threw, a failed load of a `query`, `asyncDerived`, `stream` or `paged` list, a failed next page, and an action that failed. Its `source` tells which. A query load that will be retried has `willRetry: true`, so a crash reporter can report the last attempt only; cancelled and replaced runs are not reported ([ADR-0047](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0047-async-hatalar-gozlemcide.md)):

```dart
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
```

The error of a `sensitive` node reaches your observer (it is your code), but DevTools shows it as redacted.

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
| OV010 | `NestedScopeError` | a nested `OrvoScope` set a root-only option |

Each has a page with the cause and the fix: [error reference](https://github.com/abdullahtas0/orvo/blob/main/docs/errors.md).

Next: [Recipes](08-recipes.md).
