# Widgets

Three widgets read definitions: `OrvoWidget` (stateless), `OrvoBuilder` (a function), and `OrvoStatefulWidget` with its `OrvoState`. All three give a `ref` that watches, reads, writes, runs actions and listens.

## A screen with state

Controllers, timers and focus nodes need a `State`. `OrvoState` has a `ref` from `initState` to `dispose`:

{{guide_stateful}}

`ref.watch` in `build` rebuilds the widget when the value changes, at most once per frame. `ref.listen` in `initState` (or in an event handler) keeps listening until the widget is disposed: there is nothing to cancel by hand.

## Reacting to a change

Navigation, a snackbar, a haptic: things to do when a value changes, not to draw. `ref.listen` in `build` works too, in any of the three widgets:

{{guide_listen_build}}

While each build makes the same call, there is one subscription, and the latest callback runs (with the latest `context`). A build that stops making the call stops the listener.

## Start-up work

`OrvoScope(onCreate:)` runs once, with the scope's container, before anything below it builds: restore the session, check a version, bind lifecycle hooks.

{{guide_on_create}}

Prefer it to creating the container yourself with `OrvoScope.withContainer`: the scope keeps owning the container, and it stays visible in DevTools.

## Releasing what a value built

A derived value that builds a service holding resources (a stream controller, a socket, a plugin subscription) releases them with `ref.onDispose`:

{{guide_on_dispose}}

The callback runs before the value is computed again, and when its node is released or the container is disposed. In async work it runs when the next run starts; in an action, when the run ends; in a widget, when the widget is disposed. Code that holds a container outside widgets (a reconnect timer) can check `container.isDisposed`.

## Work after `dispose`

Some work ends after the widget is gone: an async teardown, a post-frame callback scheduled from `dispose`, a disconnect handler that fires after the screen closed. `ref` stays usable for it: `ref.read`, `ref.set`, `ref.run` and `ref.container` keep working as long as the scope's container lives, so there is no need to keep the container in a field. `ref.watch` and `ref.listen` throw there: nothing would rebuild, and a listener would never be cancelled. To listen past the widget, use `ref.container.listen` and cancel it yourself.

## Writing from `initState` and `dispose`

Writing a state (`ref.set`, `ref.run`) from `initState`, `dispose` or `build` is safe: under `OrvoScope`, the widgets that depend on it rebuild after the current frame, never during it ([INV-10](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

## Naming

A definition is a top-level variable, so a local variable with the same name hides it, and `final booking = ref.watch(booking(id));` does not compile (`referenced_before_declaration`). Name definitions as what they hold and locals as what you have: `booking` (or `bookingById`) for the family, `value` or `current` for the local.

## Definitions that refer to each other

When definitions form a cycle in their initializers, for example an HTTP client whose interceptor runs an action that reads the client again, Dart cannot infer their types and reports `top_level_cycle`. Write the type of one of them:

{{guide_typed_cycle}}

---

Back to the [README](../../README.md).
