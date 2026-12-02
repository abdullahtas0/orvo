# Actions

An action is something that happens: a save, a payment, an analytics event. It takes an argument, may be async, and has a **concurrency policy** that decides what happens when it is called again before the previous call finished.

## The five policies

{{guide_policies}}

Picture two calls, `A` then `B`, with `B` arriving while `A` still runs:

```
concurrent   A ━━━━━━━━━━━┫        both run; the action's state shows the latest
             B     ━━━━━━━━━━━┫

drop         A ━━━━━━━━━━━┫        B is ignored (run completes with null)
             B     ✕

restart      A ━━━━━✕              A's cancel signal fires, its result is ignored
             B     ━━━━━━━━━━━┫

queue        A ━━━━━━━━━━━┫        B starts when A ends, in call order
             B             ━━━━━━━━━━━┫

debounce     A ┄┄✕                 only the last call of a burst runs,
             B     ┄┄┄┄━━━━━━━━┫   after the quiet period
```

| Use | Policy |
|---|---|
| Buttons that must not double-submit (pay, send, create) | `drop` |
| "Latest wins" requests (load the selected tab) | `restart` |
| Writes that must keep their order (analytics, sync) | `queue` |
| Reacting to typing or sliders | `debounce` |
| Independent work | `concurrent` (the default) |

bloc offers similar policies for events through bloc_concurrency, but not for Cubit methods, and its `restartable()` cannot abort the superseded handler's I/O. riverpod's mutations have no policy at all. These differences are tested side by side in [async_scenarios_test.dart](https://github.com/abdullahtas0/orvo/blob/main/packages/orvo_benchmarks/test/async_scenarios_test.dart).

## Running an action

`ref.run(action, argument)` returns a `Future<T?>` and **never throws**: an error goes into the action's state, and a call that did not run (dropped, superseded, debounced, or the container is gone) completes with `null`. That makes it safe to call from `onPressed` without `await`.

When the caller needs the outcome, `ref.runOrThrow` completes with the error, or with `ActionCancelled` and the reason it did not run:

{{guide_run_or_throw}}

## Watching an action

`ref.watch(action)` gives the latest call's `AsyncValue`: `AsyncIdle` before the first call, then loading, data or error. A button can disable itself while its action runs, as in the README's `SaveButton`.

Actions are not allowed inside derived computations (OV009): computing a value must not cause effects.

Next: [Data per key](04-keyed-data.md).
