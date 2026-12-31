# Actions

An action is something that happens: a save, a payment, an analytics event. It takes an argument, may be async, and has a **concurrency policy** that decides what happens when it is called again before the previous call finished.

## The five policies

```dart
// A double tap pays once.
final pay = action(
  (ref, int cents) =>
      ref.read(payments).pay(cents, abort: ref.cancelSignal.whenCancelled),
  concurrency: Concurrency.drop,
  name: 'pay',
);

// Every event is sent, one after another, in order.
final track = action(
  (ref, String event) => ref.read(payments).track(event),
  concurrency: Concurrency.queue,
  name: 'track',
);

// Only what the user typed last, after a pause.
final rename = action(
  (ref, String name) => ref.set(displayName.to(name)),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 400)),
  name: 'rename',
);
```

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

## A policy per item

A policy applies to all calls of the action together: with `drop`, a tap on one heart in a list is ignored while another one is being sent. `concurrencyKey` applies it per key instead ([INV-73](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)):

```dart
final favorites = state((ref) => const <int>{}, name: 'favorites');

// Two products at the same time; one product's taps in order.
final sendFavorite = action(
  (ref, int id) {
    final on = ref.read(favorites).contains(id); // what the screen shows now
    return ref.read(payments).track('favorite $id: $on');
  },
  concurrency: Concurrency.queue,
  concurrencyKey: (int id) => id,
  name: 'sendFavorite',
);

void tapFavorite(Ref ref, int id) {
  ref.update(
    favorites,
    (ids) => ids.contains(id) ? ({...ids}..remove(id)) : {...ids, id},
  );
  ref.run(sendFavorite, id);
}
```

Two quick taps on one heart send "on", then "off", so the server ends with what the screen shows. With `concurrent` the two requests race, and the first tap can win.

- The key is computed from the argument and compared by value. Write the type of its parameter: Dart does not infer it.
- It works with every policy: `drop` for a "buy" button on each row, `restart` for saving each note, `debounce` for each quantity field.
- The action still has one state, that of the run started last. If each row shows its own progress, keep the busy ids in a `state`.

## Running an action

`ref.run(action, argument)` returns a `Future<T?>` and **never throws**: an error goes into the action's state, and a call that did not run (dropped, superseded, debounced, or the container is gone) completes with `null`. That makes it safe to call from `onPressed` without `await`.

When the caller needs the outcome, `ref.attempt` tells the three cases apart and never throws: it ran and finished (`ActionDone`), it ran and failed (`ActionFailed`; the error is in the action's state too), or it did not run (`ActionSkipped`, with the reason). A dropped double tap is not a failure:

```dart
Future<void> onCancelPressed(BuildContext context, Ref ref, String id) async {
  final messenger = ScaffoldMessenger.of(context);
  switch (await ref.attempt(cancelBooking, id)) {
    case ActionDone():
      messenger.showSnackBar(const SnackBar(content: Text('Cancelled')));
    case ActionFailed(:final error):
      messenger.showSnackBar(SnackBar(content: Text('Failed: $error')));
    case ActionSkipped():
      break; // a dropped double tap: nothing to say
  }
}
```

`break` on a skip is right only when nothing changed before the call. If the UI changed first (an optimistic switch on a settings page), a skipped call did not save either: roll it back as on a failure.

```dart
class NotificationsSwitch extends OrvoStatefulWidget {
  const NotificationsSwitch({super.key});

  @override
  OrvoState<NotificationsSwitch> createState() => _NotificationsSwitchState();
}

class _NotificationsSwitchState extends OrvoState<NotificationsSwitch> {
  bool on = false;

  Future<void> toggle(bool next) async {
    final previous = on;
    setState(() => on = next); // optimistic: the switch moves at once
    switch (await ref.attempt(saveNotifications, next)) {
      case ActionDone():
        break;
      // A skipped call did not save either: roll back as on a failure.
      case ActionFailed() || ActionSkipped():
        if (mounted) setState(() => on = previous);
    }
  }

  @override
  Widget build(BuildContext context) => Switch(value: on, onChanged: toggle);
}
```

`ref.runOrThrow` gives the same outcome as an exception: the error, or `ActionCancelled` with the reason it did not run:

```dart
Future<void> checkout(BuildContext context, Ref ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.runOrThrow(pay, 4990);
    messenger.showSnackBar(const SnackBar(content: Text('Paid')));
  } on ActionCancelled catch (e) {
    // dropped, superseded, debounced or disposed: nothing to report
    debugPrint('pay did not run: ${e.reason.name}');
  } on Object catch (error) {
    messenger.showSnackBar(SnackBar(content: Text('Payment failed: $error')));
  }
}
```

## Actions without an argument

Sign out, clear, retry: `task` defines an action whose body takes only `ref`, and `ref.trigger` runs it.

```dart
final signOut = task(
  (ref) async {
    await ref.read(authApi).signOut(cancel: ref.cancelSignal);
    ref.set(session.to(null));
  },
  concurrency: Concurrency.drop, // a second tap is ignored
  name: 'signOut',
);

class SignOutButton extends OrvoWidget {
  const SignOutButton({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => TextButton(
    onPressed: () => ref.trigger(signOut),
    child: const Text('Sign out'),
  );
}
```

It is an ordinary action: watch it, override it, or run it with `ref.run(signOut, null)`. `ref.attemptTrigger(signOut)` is `ref.attempt` for a task: it tells `ActionDone`, `ActionFailed` and `ActionSkipped` apart, and never throws. `ref.triggerOrThrow` throws instead.

## Inside an action

The body gets an `ActionRef`: a `Ref` with the run's `cancelSignal` and `isCurrent`. A helper shared by several actions should take an `ActionRef`, not a `Ref`, or it cannot pass the cancel signal on to its requests:

```dart
/// A helper used by several actions: typed ActionRef, so it can pass the
/// run's cancel signal on.
Future<Session> refreshSession(ActionRef ref) =>
    ref.read(authApi).signIn('again', cancel: ref.cancelSignal);
```

## Watching an action

`ref.watch(action)` gives the latest call's `AsyncValue`: `AsyncIdle` before the first call, then loading, data or error. A button can disable itself while its action runs, as in the README's `SaveButton`.

An action has one state per container, shared by everything that watches it, and it outlives the screen that ran it: cancel booking A, open booking B, and the action still shows A's success. `ref.reset(action)` puts it back to `AsyncIdle`, for example when the screen opens:

```dart
class BookingScreen extends OrvoStatefulWidget {
  const BookingScreen({required this.id, super.key});

  final String id;

  @override
  OrvoState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends OrvoState<BookingScreen> {
  @override
  void initState() {
    super.initState();
    // The outcome shown is this visit's, not the last booking's.
    ref.reset(cancelBooking);
  }

  @override
  Widget build(BuildContext context) {
    final cancel = ref.watch(cancelBooking);
    return Column(
      children: [
        if (cancel is AsyncData) const Text('Cancelled'),
        ElevatedButton(
          onPressed: cancel.isLoading
              ? null
              : () => ref.run(cancelBooking, widget.id),
          child: const Text('Cancel booking'),
        ),
      ],
    );
  }
}
```

A run in progress when you reset keeps going and its caller still gets the result, but the result no longer lands in the state. For a state per caller, keep the outcome in the widget: `await ref.attempt(...)`, then `setState`. To know whether any of several actions is busy, derive it: `derived((ref) => ref.watch(a).isLoading || ref.watch(b).isLoading)`.

Actions are not allowed inside derived computations (OV009): computing a value must not cause effects.

## UI in the middle of an action

An action has no `BuildContext`, on purpose: it may run on after the screen is gone. When a step needs the UI (a 3-D Secure web view during a payment, a confirmation dialog), make that step part of the argument, as a callback the widget supplies:

```dart
typedef Payment = ({int cents, Future<bool> Function(Uri) confirm});

final payWithCheck = action((ref, Payment p) async {
  final api = ref.read(paymentsApi);
  final challenge = await api.start(p.cents, cancel: ref.cancelSignal);
  // The widget supplies the UI step; the action stays free of BuildContext.
  if (challenge != null && !await p.confirm(challenge)) return false;
  return api.finish(cancel: ref.cancelSignal);
}, concurrency: Concurrency.drop);

void onPayPressed(BuildContext context, Ref ref) => ref.run(payWithCheck, (
  cents: 4990,
  confirm: (Uri uri) => showSecureView(context, uri),
));
```

When the UI only reacts to the outcome (navigate, show a snackbar), listen instead: `ref.listen(action, ...)` in the widget; see [Widgets](14-widgets.md).

Next: [Data per key](04-keyed-data.md).
