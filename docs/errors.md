# Error reference

Every error orvo raises extends `OrvoError` and has a stable `code`. Search for the code to find this page.

## OV001: Dependency cycle detected (`CycleError`)

**Cause:** a derived value reads itself, directly or through other values. `path` lists the cycle, for example `a -> b -> a`.

**Fix:** break the cycle. If two values depend on each other conditionally, check the branch that closes the loop. The graph recovers as soon as the cycle is gone; no restart is needed.

## OV002: Node used after it was disposed (`DisposedNodeError`)

**Cause:** a value was read or written after its container (or the node itself) was disposed. This usually means a callback outlived its widget or test.

**Fix:** stop listening when the owner goes away (`OrvoWidget` does this for you), and don't keep containers around after `dispose()`.

## OV003: Write during a derived computation (`WriteDuringComputeError`)

**Cause:** a `derived` computation called `ref.set` or `ref.update`. Derived values must be pure; a write would make the result depend on evaluation order.

**Fix:** move the write into an action, an event handler or an effect.

## OV004: Effects did not settle (`EffectLoopError`)

**Cause:** an effect keeps writing a value that triggers itself again, so the flush never ends. It is stopped after 100 passes.

**Fix:** make the write conditional, or derive the value instead of writing it from an effect.

## OV005: Several effects failed in the same flush (`EffectErrors`)

**Cause:** more than one listener or effect threw during one flush. All of them ran; `errors` holds each error with its stack trace.

**Fix:** handle the individual errors listed in the message.

## OV006: Lifecycle hooks failed (`LifecycleHookErrors`)

**Cause:** more than one lifecycle hook threw during one transition. Every hook still ran, so one failing save does not stop the others.

**Fix:** handle the individual errors listed in the message.

## OV007: No OrvoScope found (`MissingScopeError`)

**Cause:** an `OrvoWidget` or `OrvoBuilder` was built without an `OrvoScope` above it.

**Fix:** wrap the app: `runApp(const OrvoScope(child: MyApp()));`

## OV008: Action did not complete (`ActionCancelled`)

**Cause:** thrown by `runOrThrow` only, when the call did not run to a result. `reason` says why:
- `dropped`: a run was already in progress (`Concurrency.drop`).
- `superseded`: a newer call replaced it (`Concurrency.restart`).
- `debounced`: a later call came within the quiet period (`Concurrency.debounce`).
- `disposed`: the container was disposed.

**Fix:** usually nothing; this is the policy working. Use `run` instead of `runOrThrow` if you don't need to know.

## OV009: Action run inside a derived computation (`ActionDuringComputeError`)

**Cause:** a `derived` computation called `ref.run`. Derived values must not have side effects.

**Fix:** run the action from an event handler, an effect or another action.

## OV010: A nested OrvoScope with a root option (`NestedScopeError`)

**Cause:** an `OrvoScope` below another `OrvoScope` set `observer`, `name`, `retry`, `describeValue` or `restorationId`. A nested scope is a subtree scope of the one above (ADR-0031): it shares the root's graph, observer, lifecycle and restoration data, and only takes `overrides`. Before 1.4, any nested `OrvoScope` was this error (ADR-0022), so that subtree scopes could be added without changing what an existing app does.

**Fix:** set these options on the root `OrvoScope`. If a subtree needs a separate, isolated container (for example an embedded tool with its own state and observer), create the container yourself and use `OrvoScope.withContainer`; it does not inherit anything from the outer scope, and you dispose it.


## OV011: Persisted state without a store (`MissingPersistStoreError`)

**Cause:** a `persisted` state was read, but `persistStore` was not overridden. orvo does not pick a storage for you, and storing in memory silently would lose the data in production.

**Fix:** override `persistStore` with your store when you create the container: `OrvoScope(overrides: [persistStore.overrideWithValue(myStore)], child: MyApp())`. In tests, use `MemoryPersistStore()`.

## OV012: Persisted state not restored or saved (`PersistError`)

**Cause:** reading, decoding or migrating the stored value failed (`saving: false`), or saving it failed (`saving: true`). Common reasons: the stored text was written by a newer version of the app, a migration step is missing, or the codec throws on the stored data.

**What happens:**
- **Restore failed:** the state keeps its initial value. The stored text is not overwritten until the value changes, so a fix in the next version can still read it.
- **Save failed:** the next change tries again.

The error goes to the `onError` of `persisted`, or to the zone's error handler (in Flutter, `PlatformDispatcher.instance.onError`).

**Fix:** add the missing `migrate` step, or make the codec accept the stored data. `cause` holds the original error.
