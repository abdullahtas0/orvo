# Testing

State that lives in definitions is easy to test: create a container, override what talks to the outside world, write, read, assert. `package:orvo/testing.dart` adds the few helpers that make the async and time-dependent parts as easy, and it does not depend on `flutter_test`, so your state tests run with `package:test` on the VM, with dart2js and with dart2wasm.

## Containers and overrides

`testContainer()` is an `OrvoContainer` with synchronous effects: a listener sees a write before `set` returns. Override the edges, never the logic:

{{guide_test_async}}

Await `def.future` to wait for an async value. For other async work, `settle()` lets pending microtasks and zero-delay timers run.

## Time

Pass a `FakeClock` and move it by hand. `AsyncData.updatedAt` comes from the container's clock, so "is this data stale?" is testable without waiting:

{{guide_test_clock}}

## The lifecycle, per platform

`LifecycleScript` holds the raw sequences each platform delivers; `simulateLifecycle` feeds them to a container:

{{guide_test_lifecycle}}

## Why something happened

An `EventRecorder` captures graph events: writes, recomputations, effect runs, each with its cause. Assert on behavior, not just on results:

{{guide_test_causes}}

## Recording values over time

`record(container, def)` collects every value a definition takes, which turns "it updated in this order" into one assertion. The README's testing example uses it.

## Widget tests

Widgets are tested with `flutter_test` as usual, wrapped in an `OrvoScope` with overrides. Two flutter_test details matter:

- After a write, `pump()` twice: the first runs the scheduled flush (which marks widgets dirty), the second builds the frame.
- Keyed nodes are released by a zero-duration timer, which flutter_test runs only when time advances: use `pump(Duration.zero)` to see a release.

Next: [DevTools and debugging](07-devtools.md).
