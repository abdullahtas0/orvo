# Async data

`asyncDerived` is a derived value whose computation returns a `Future`. Everything that is true of `derived` is true of it, and four more things are true on top.

## 1. Only the latest run lands

Each time a dependency changes, a new run starts. The previous run is not left to finish and overwrite the new one: its result is ignored, and its **cancel signal** fires so that real I/O can stop:

```dart
final profile = asyncDerived((ref) async {
  final id = ref.watch(userId);
  final body = await ref
      .watch(http)
      .get(
        Uri.parse('https://api.example.com/users/$id'),
        // A newer run (or the container going away) aborts this request.
        abort: ref.cancelSignal.whenCancelled,
      );
  final json = jsonDecode(body) as Map<String, Object?>;
  return Profile('${json['name']}', '${json['avatar']}');
}, name: 'profile');
```

`ref.cancelSignal` offers both styles: poll `isCancelled` after an `await`, or react immediately with `onCancel(callback)` or `whenCancelled` (a `Future` to hand to an HTTP client's abort hook). The signal also fires when the container is disposed.

Whether the request really stops depends on the client: a cancel signal can only abort what accepts an abort. Results of cancelled runs are ignored in every case ([INV-22](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

## 2. The value is a sealed `AsyncValue`

| State | Meaning | `valueOrNull` |
|---|---|---|
| `AsyncIdle` | nothing started yet (actions before their first run) | `null` |
| `AsyncLoading` | a run is in progress | the previous data, if any |
| `AsyncData` | the latest run succeeded; carries `updatedAt` | the data |
| `AsyncError` | the latest run failed; carries the error and stack | the previous data, if any |

Keeping the previous data in `AsyncLoading` and `AsyncError` is the reason a refresh does not blank the screen. `isRefreshing` tells you there is data *and* a run in progress. Use an exhaustive `switch`; the compiler tells you when you forgot a state.

## 3. Refreshing, and waiting for it

`ref.refresh(def)` runs the computation again even though nothing it watched changed, and completes with the new value once the run settles: `AsyncData`, or `AsyncError` if it failed. It never throws, so it fits `onRefresh` as it is:

```dart
class ProfileScreen extends OrvoWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final value = ref.watch(profile);
    return RefreshIndicator(
      // Completes when the new load ends; earlier data stays on screen.
      onRefresh: () => ref.refresh(profile),
      child: ListView(
        children: [
          if (value.valueOrNull case final p?) Text(p.name),
          if (value case AsyncError(:final error)) Text('Error: $error'),
        ],
      ),
    );
  }
}
```

`refresh` or `invalidate`? `refresh` reloads now, watched or not, and can be awaited: pull to refresh, a retry button. `invalidate` marks the data stale: a watched value reloads at once, an unwatched one on its next read or watch. Use it after a write that makes the data old, for example at the end of an action: a later `await ref.read(def.future)` gets the new load, not the data from before the write.

To wait for a load you did not start, read `def.future`. `def.future` is the result of the current **loading period**: it completes with the first data or error after loading started, even if runs in between were superseded, so nobody awaiting it is ever left hanging ([INV-32](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

## 4. Reloading without a spinner

A reload (a refresh, a refetch when the app comes back, a new dependency) is `AsyncLoading` with the previous data. A `switch` that only shows the list for `AsyncData` flashes a spinner on every reload. Match "has a value" first instead:

```dart
class Bookings extends OrvoWidget {
  const Bookings({super.key});

  @override
  Widget build(BuildContext context, Ref ref) => switch (ref.watch(bookings)) {
    // First, so that a failed reload (pull to refresh, a refetch when the
    // app comes back) shows its error too: `hasValue: true` also matches an
    // error that kept data. Put it after the next arm to keep the old list
    // on screen instead.
    AsyncError(:final error) => Text('Error: $error'),
    // Data, and a reload that kept data: no spinner while the list
    // refetches.
    AsyncValue(hasValue: true, :final requireValue) => BookingList(
      requireValue,
    ),
    _ => const CircularProgressIndicator(),
  };
}
```

A failed reload is an `AsyncError` that kept the previous data, so it has a value too. Where the error arm goes decides what the user sees: before the `hasValue` arm, as above, a failed pull to refresh shows the error; after it, the old data stays on screen and the error is silent. Pick the first unless the screen shows the error some other way (a snack bar from a `ref.listen`).

`requireValue` is the data whenever `hasValue` is true, also when `T` is nullable and the data was `null` (where `valueOrNull?` would not match).

`AsyncLoading.refetch` tells a reload of the same inputs from a load for new ones. Same filter, refreshing: keep the old grid. A new filter: the old photos belong to the previous one.

```dart
Widget gallery(AsyncValue<List<String>> photos) => switch (photos) {
  // Same filter, reloading: keep the grid.
  AsyncLoading(refetch: true, :final previous?) => Text(
    '${previous.value.length} photos',
  ),
  // A new filter: the old photos belong to another one.
  AsyncLoading() => const CircularProgressIndicator(),
  AsyncData(:final value) => Text('${value.length} photos'),
  AsyncError(:final error) => Text('$error'),
  AsyncIdle() => const SizedBox(),
};
```

For data that belongs to someone (an account, a signed-in user), keeping the previous data is wrong even for a moment: the next account would see the previous one's mail while its own loads, and after a failed load. Make such a definition with `keepPrevious: false` ([ADR-0049](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0049-keepprevious.md)):

```dart
final inbox = query(
  (ref) => ref.watch(mailApi).inbox(ref.watch(account)),
  // Another account's mail must never show, not even while the next
  // account loads or after its load fails. A refresh still keeps the list.
  keepPrevious: false,
  name: 'inbox',
);
```

A change of what it watched then drops the old data at once: the value is `AsyncLoading()` without `previous`, and `AsyncError` without it if the load fails. A refresh, an `invalidate` or a retry of the same inputs keeps the data as usual. `AsyncError.refetch` tells a failed reload of the same inputs from a failed load for new ones, like `AsyncLoading.refetch`. `query`, `asyncDerived` and `paged` take the option.

## 5. Async values build on async values

Watch another async value's `future` and await it. Several at once? A record's `.wait` keeps the types and collects every error:

```dart
final dashboard = asyncDerived((ref) async {
  final (who, forecast) = await (
    ref.watch(profile.future),
    ref.watch(weatherFor.future),
  ).wait;
  return '${who.name}, it is ${forecast.high}° today';
}, name: 'dashboard');
```

`dashboard` reloads when either source reloads, keeps its previous data while it does, and fails with a `ParallelWaitError` that carries each failure if a source fails.

## 6. Values that arrive as a stream

Connectivity, push messages, an auth state stream, server-sent events: `stream` turns a `Stream` into an async value. It is loading until the first event, then each event is `AsyncData`; an error event keeps the last data.

```dart
final connectivity = stream(
  (ref) => Connectivity().onConnectivityChanged,
  name: 'connectivity',
);

final isOffline = derived(
  (ref) => ref.watch(connectivity).valueOrNull?.contains(Link.none) ?? false,
  name: 'isOffline',
);
```

It is subscribed while something watches it. When the last watcher leaves, the subscription is cancelled and the last value stays; the next watcher subscribes again. What the function watched before returning the stream is a dependency: when it changes, the old subscription is cancelled and a new one starts. In tests, `overrideWithStream((ref) => controller.stream)` replaces it.

## Things to know

- **Async values start on first read.** Defining one does nothing; reading or watching it starts the first run. A test that waits without reading first will wait for nothing.
- **Reads are never stale.** Read an async value right after a change and you see the new run, not the previous result, even in Flutter, where effects are scheduled with the frame ([ADR-0007](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0007-phase-aware-scheduler.md)).
- **Nothing watching, nothing runs.** Like a `derived`, an async value that nothing on screen watches does not run when something it watches changes, or when it is invalidated. It is marked stale, and its next read or watch runs it once: `read(def)` is then `AsyncLoading` with the previous data, and `read(def.future)` completes with the new result ([INV-67](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)). A load in progress, or one someone awaits, still starts over on a change; one invalidated while it runs is started over by the next read. When an unwatched async value awaits another one, the other may still run once on the first change, since the dependent was still subscribed to it; after that, neither runs until read.
- **Do not start loads from `build`.** That is what `asyncDerived` is for: it starts when watched and stops being relevant when nothing watches it.

Next: [Actions](03-actions.md).
