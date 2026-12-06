# Widgets

Three widgets read definitions: `OrvoWidget` (stateless), `OrvoBuilder` (a function), and `OrvoStatefulWidget` with its `OrvoState`. All three give a `ref` that watches, reads, writes, runs actions and listens.

## A screen with state

Controllers, timers and focus nodes need a `State`. `OrvoState` has a `ref` from `initState` to `dispose`:

```dart
class SignInScreen extends OrvoStatefulWidget {
  const SignInScreen({super.key});

  @override
  OrvoState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends OrvoState<SignInScreen> {
  final email = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Stops by itself when the screen is disposed.
    ref.listen(session, (previous, next) {
      if (previous == null && next != null) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(signIn).isLoading;
    return Column(
      children: [
        TextField(controller: email, enabled: !busy),
        ElevatedButton(
          onPressed: busy ? null : () => ref.run(signIn, email.text),
          child: const Text('Sign in'),
        ),
      ],
    );
  }
}
```

`ref.watch` in `build` rebuilds the widget when the value changes, at most once per frame. `ref.listen` in `initState` (or in an event handler) keeps listening until the widget is disposed: there is nothing to cancel by hand.

## Reacting to a change

Navigation, a snackbar, a haptic: things to do when a value changes, not to draw. `ref.listen` in `build` works too, in any of the three widgets:

```dart
class SignInErrors extends OrvoWidget {
  const SignInErrors({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, Ref ref) {
    // One subscription while the widget keeps making this call; the
    // latest callback runs.
    ref.listen(signIn, (previous, next) {
      if (next case AsyncError(:final error)) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    });
    return child;
  }
}
```

While each build makes the same call, there is one subscription, and the latest callback runs (with the latest `context`). A build that stops making the call stops the listener.

## Start-up work

`OrvoScope(onCreate:)` runs once, with the scope's container, before anything below it builds: restore the session, check a version, bind lifecycle hooks.

```dart
void main() {
  runApp(
    OrvoScope(
      name: 'app',
      onCreate: (container) => container.trigger(restoreSession),
      child: const App(),
    ),
  );
}
```

Prefer it to creating the container yourself with `OrvoScope.withContainer`: the scope keeps owning the container, and it stays visible in DevTools.

## Releasing what a value built

A derived value that builds a service holding resources (a stream controller, a socket, a plugin subscription) releases them with `ref.onDispose`:

```dart
final pushService = derived((ref) {
  final service = PushService(ref.watch(authApi));
  // Before the next computation, and when the container goes.
  ref.onDispose(service.dispose);
  return service;
}, name: 'pushService');
```

The callback runs before the value is computed again, and when its node is released or the container is disposed. In async work it runs when the next run starts; in an action, when the run ends; in a widget, when the widget is disposed. Code that holds a container outside widgets (a reconnect timer) can check `container.isDisposed`.

## Work after `dispose`

Some work ends after the widget is gone: an async teardown, a post-frame callback scheduled from `dispose`, a disconnect handler that fires after the screen closed. `ref` stays usable for it: `ref.read`, `ref.set`, `ref.run` and `ref.container` keep working as long as the scope's container lives, so there is no need to keep the container in a field. `ref.watch` and `ref.listen` throw there: nothing would rebuild, and a listener would never be cancelled. To listen past the widget, use `ref.container.listen` and cancel it yourself.

## Writing from `initState` and `dispose`

Writing a state (`ref.set`, `ref.run`) from `initState`, `dispose` or `build` is safe: under `OrvoScope`, the widgets that depend on it rebuild after the current frame, never during it ([INV-10](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

## Naming

A definition is a top-level variable, so a local variable with the same name hides it, and `final booking = ref.watch(booking(id));` does not compile (`referenced_before_declaration`). Name definitions as what they hold and locals as what you have: `booking` (or `bookingById`) for the family, `value` or `current` for the local.

## Definitions that refer to each other

When definitions form a cycle in their initializers, for example an HTTP client whose interceptor runs an action that reads the client again, Dart cannot infer their types and reports `top_level_cycle`. Write the type of one of them:

```dart
// dio's interceptor runs an action that reads dio again: Dart cannot infer
// a type through the cycle (top_level_cycle). Write the type.
final DerivedDef<Dio> dio = derived(
  (ref) => Dio(() => ref.container.trigger(expireSession)),
  name: 'dio',
);

final expireSession = task((ref) async {
  ref.read(dio); // for example to clear its cache
  ref.set(session.to(null));
}, name: 'expireSession');
```

---

Back to the [README](../../README.md).
