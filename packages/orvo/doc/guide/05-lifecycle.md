# The app lifecycle

Flutter reports lifecycle states, but platforms deliver different sequences of them. A mobile app going to the background passes through `inactive`, `hidden`, `paused`. A browser tab being hidden goes to `hidden` and stops. A desktop window being minimized never reaches `paused` at all. And `detached`, the state many apps save in, is not guaranteed to arrive anywhere before the process ends.

orvo normalizes this into one model, `AppLifecycle` (visible, focused, suspended), and four transitions: `hidden`, `visible`, `suspended`, `resumedFromSuspension` ([ADR-0012](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0012-uygulama-yasam-dongusu-cekirdekte.md)).

## Saving: on `hidden`

`hidden` is the one transition that happens on every platform before the app can disappear. Save there, synchronously:

```dart
void Function() bindDraftSaving(OrvoContainer container) {
  final hook = container.lifecycle.on(LifecycleTransition.hidden, () {
    // Synchronous on purpose: on some platforms this is the last moment.
    container.read(storage).write('draft', container.read(draft));
  });
  return hook.cancel;
}
```

Hooks run in registration order, every hook runs even if one throws, and an error is reported rather than lost (`LifecycleHookErrors`, OV006). The order of transitions is fixed: hide, then suspend; resume, then show. A property test feeds random raw sequences, in any order and with skipped states, and checks that `hidden` runs exactly when the app stops being visible and always before suspension ([lifecycle property](../../test/core/invariant_property_test.dart)).

## Reacting: watch `appLifecycle`

For behavior that depends on the state, rather than work that must run on a transition, watch it like any value:

```dart
class LiveClock extends OrvoWidget {
  const LiveClock({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final visible = ref.watch(appLifecycle).visible;
    return Text(visible ? 'live' : 'paused while hidden');
  }
}
```

The dogfood app uses both: a hook that writes bookmarks when the app is hidden, and a check on becoming visible that reloads a feed older than five minutes or one whose last load failed.

## Platforms at a glance

| | Going away | Coming back |
|---|---|---|
| Android, iOS | `inactive` → `hidden` → `paused` | `hidden` → `inactive` → `resumed` |
| Web | `inactive` → `hidden` (tab hidden or closing) | `inactive` → `resumed` |
| macOS, Windows, Linux | `inactive` → `hidden` (minimized) | `inactive` → `resumed` |

The sequences, with the Flutter and engine sources they come from: [PLATFORMS.md](https://github.com/abdullahtas0/orvo/blob/main/docs/PLATFORMS.md). `package:orvo/testing.dart` contains each one, so you can test your saving logic for every platform without a device ([Testing](06-testing.md)).

Next: [Testing](06-testing.md).
