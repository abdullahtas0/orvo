# Saved state with `persisted`

Settings, drafts, bookmarks: some state should still be there after the app restarts. `persisted` saves a state when it changes and restores it when the app starts. It handles the parts that are easy to get wrong by hand: saving at the right time on every platform, writing in order, versions, and data that cannot be read.

```dart
import 'package:orvo/persist.dart';
```

```dart
final themeMode = persisted<ThemeMode>(
  (ref) => ThemeMode.system,
  key: 'theme',
  codec: PersistCodec.enumByName(ThemeMode.values),
);

final notes = persisted<List<Note>>(
  (ref) => const [],
  key: 'notes',
  codec: PersistCodec.json(
    (list) => [for (final note in list) note.toJson()],
    (json) => [for (final note in json! as List<Object?>) Note.fromJson(note)],
  ),
  version: 2,
  // Version 1 stored notes without tags.
  migrate: {1: addEmptyTags},
);

String addEmptyTags(String v1) => jsonEncode([
  for (final note in jsonDecode(v1) as List<Object?>)
    {...note! as Map<String, Object?>, 'tags': <String>[]},
]);
```

A `persisted` state is an ordinary `StateDef`: `ref.set`, `ref.update`, `family` and overrides work as for any state ([ADR-0028](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0028-kalicilik.md)).

## The store

orvo depends on no storage package. Implement `PersistStore` over the one you use, and give it to the app:

```dart
final class PrefsPersistStore implements PersistStore {
  PrefsPersistStore(this.prefs);

  final Prefs prefs;

  @override
  String? read(String key) => prefs.getString(key);

  @override
  Future<void> write(String key, String value) => prefs.setString(key, value);
}

Widget app(Prefs prefs, Widget child) => OrvoScope(
  overrides: [persistStore.overrideWithValue(PrefsPersistStore(prefs))],
  child: child,
);
```

A store that answers `read` synchronously (like `SharedPreferencesWithCache`, or hive) restores values before anything reads them, so the first frame already shows the saved theme. An asynchronous store (secure storage) restores them a moment later: the state starts from its initial value, and the saved value replaces it when it arrives. What the user does in between is kept:

- `ref.update` runs again on the saved value, so an item added to a cart in the first moment is added to the saved cart. Nothing is saved until then. The function can therefore run twice: compute the new value from its argument, and do nothing else in it.
- `ref.set` wins over the saved value. Use `ref.update` whenever the new value depends on the old one: `ref.set(cart.to([...ref.read(cart), item]))` in that first moment replaces the saved cart with one item.

To have saved values in the first frame over an asynchronous store, read them before `runApp` with `PreloadedPersistStore`. The theme, the language and an app lock are then right from the start:

```dart
Future<void> startApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Read once, before the first frame: secure storage answers later.
  final store = await PreloadedPersistStore.load(
    SecureStore(),
    states: [locale, appLocked],
  );
  runApp(
    OrvoScope(
      overrides: [persistStore.overrideWithValue(store)],
      child: const App(),
    ),
  );
}
```

Without a store, the first persisted state read throws OV011: storing in memory silently would lose data in production.

### Going back to "not set"

A value that can go back to absent, such as a nullable id, would need a codec that writes `null` as some marker. With `deleteWhenInitial`, writing the initial value removes the key instead, from a store that implements `DeletablePersistStore` (`MemoryPersistStore` and `PreloadedPersistStore` do):

```dart
final pendingCheckId = persisted<String?>(
  (ref) => null,
  key: 'check.id',
  codec: PersistCodec(encode: (v) => v!, decode: (s) => s),
  // Back to null removes the key, from a store that can delete.
  deleteWhenInitial: true,
);
```

## The codec

A `PersistCodec<T>` turns a value into text and back. Three are built in: `PersistCodec.json(toJson, fromJson)`, `PersistCodec.string`, and `PersistCodec.enumByName(values)`. Either side may return a `Future`, so a large value can be decoded in an isolate with Flutter's `compute`.

## When it saves

- **After a change:** `debounce` later (300 ms by default). A burst of changes is one write.
- **In order:** a change made while a write runs is written after it, so the stored value is always the latest one.
- **Right away when the app is hidden:** the one signal every platform sends before an app can disappear (INV-24). The same happens when a keyed state is released and when the container is disposed.
- **After a failed write:** it is tried again on the next change, hide or dispose.

Restoring a value is not a change: it is not written back.

## Versions and migrations

The stored text starts with its version (`orvo:v2`). When `version` goes up, give `migrate` a step for each older version: `migrate[n]` turns version n's text into version n + 1's, and the steps run in a chain. Text stored without orvo's header, for example by your own code before you used `persisted`, is version 0, so `migrate: {0: ...}` takes it over.

## When it cannot read the data

If the stored text cannot be read, decoded or migrated (a missing step, a codec that throws, data from a newer version of the app):

- the state starts from its initial value;
- a `PersistError` (OV012) goes to `onError`, or to the zone's error handler (in Flutter, `PlatformDispatcher.instance.onError`);
- the stored text is **not** overwritten until the user changes the value, so a fix in the next version can still read it ([INV-45](https://github.com/abdullahtas0/orvo/blob/main/docs/INVARIANTS.md)).

## Testing

`MemoryPersistStore` keeps values in a map and counts writes:

```dart
final container = OrvoContainer(
  overrides: [
    persistStore.overrideWithValue(
      MemoryPersistStore({'theme': 'orvo:v1\ndark'}),
    ),
  ],
);
```

## Coming back after the OS killed the app: `restorable`

Android and iOS kill apps in the background to free memory, and start them again when the user comes back. The user expects to find the screen as they left it: the open tab, the selected item, the search they were typing. That is what `restorable` keeps, from `package:orvo/restore.dart` ([ADR-0029](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0029-surec-olumunden-sonra-geri-yukleme.md)):

```dart
final selectedTab = restorable<int>(
  (ref) => 0,
  id: 'selectedTab',
  codec: PersistCodec(encode: (tab) => '$tab', decode: int.parse),
);

void main() => runApp(
  const OrvoScope(
    restorationId: 'app',
    child: MaterialApp(home: Home()),
  ),
);
```

- **Turn it on** with `OrvoScope(restorationId: ...)`. The scope keeps restorable values in Flutter's restoration data and restores them before the first frame, so nothing flashes from the initial value.
- **Only Android and iOS** restore apps. On the web and on desktop, and when the user closes the app themselves, a restorable state starts from its initial value, without an error.
- **Keep it small:** an id, a page, a filter, not the data itself. Android advises keeping saved state under 50 KB, and debug builds warn when one value is larger. Load the data itself from a `query` or a `persisted` state.
- **`persisted` or `restorable`?** `persisted` is for what must outlive any restart: settings, drafts, bookmarks. `restorable` is for where the user was when the OS stopped the app.
- `version`, `migrate` and `onError` work as for `persisted`.

## Calls made while offline: `offlineQueue`

A user adds a todo on the train with no connection. The app must not lose it, must send it when the connection is back, also after a restart, and must keep the order: an "add" sent after the "edit" of the same todo fails. `offlineQueue` does that ([ADR-0030](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0030-offline-kuyruk.md)):

```dart
final addTodo = action(
  (ref, ({String id, String title}) todo) =>
      ref.read(todoApi).add(todo.id, todo.title),
  name: 'addTodo',
);
final deleteTodo = action(
  (ref, String id) => ref.read(todoApi).delete(id),
  name: 'deleteTodo',
);

final todoQueue = offlineQueue(
  key: 'todos.queue',
  actions: [
    addTodo.queued(
      id: 'addTodo',
      codec: PersistCodec.json((todo) => {'id': todo.id, 'title': todo.title}, (
        json,
      ) {
        final map = json! as Map<String, Object?>;
        return (id: map['id']! as String, title: map['title']! as String);
      }),
    ),
    deleteTodo.queued(id: 'deleteTodo', codec: PersistCodec.string),
  ],
);

// The id is made on the device, so a call that runs twice adds one todo.
Future<void> add(Ref ref, String title) => ref.enqueue(todoQueue, addTodo, (
  id: '${DateTime.now().microsecondsSinceEpoch}',
  title: title,
));

class PendingBadge extends OrvoWidget {
  const PendingBadge({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final status = ref.watch(todoQueue.status);
    if (status.pending.isEmpty) return const SizedBox.shrink();
    return Text('${status.pending.length} waiting to sync');
  }
}
```

- **`ref.enqueue`** stores the call (in `persistStore`, at once) and returns when it is stored. The call runs when the device is `online`, after every call queued before it.
- **One at a time, in order.** A failure while offline waits for the connection. A failure while online is retried with the queue's `retry` policy.
- **When the policy gives up**, the queue stops, because later calls may depend on this one. `status.isBlocked` and `status.lastError` show it; `ref.retryQueue` tries again, `ref.discardHead` drops the call.
- **Stored calls that cannot be read are kept.** If the store fails, or the stored list cannot be decoded, the queue reads again with its `retry` policy and then stops, with a `PersistError` in `status.lastError`. No call runs before the unread ones, and `await ref.enqueue` waits, so do not block the screen on it. `ref.retryQueue` reads again, as does bringing the app back to the front; `ref.discardHead` gives the unread calls up and goes on with the new ones. (An action's own `codec` that cannot decode one argument is a failure of that call, as above.)
- **At least once.** A call leaves the queue only after it succeeded. If the app dies after the server applied a call but before it left the queue, it is sent again on the next start. So make queued actions safe to repeat: create ids on the device, as above.
- **Start it.** Calls left by an earlier session start when the queue is first read: watch `status` somewhere (the badge above), or read it at startup.
- **`queued` names the action in storage.** Keep the `id` when you rename the action.

### Showing what a waiting call changes

A call can wait for hours, and the user should see its effect meanwhile. Declare it with `changes`, and every screen that shows the target has it ([ADR-0054](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0054-kuyruktaki-cagrinin-degisikligi.md)):

```dart
import 'package:orvo/query.dart';
```

```dart
final todos = query((ref) => ref.watch(todoListApi).list(), name: 'todos');

final removeTodo = action(
  (ref, String id) => ref.read(todoListApi).delete(id),
  name: 'removeTodo',
);

final removals = offlineQueue(
  key: 'todos.removals',
  actions: [
    removeTodo.queued(
      id: 'removeTodo',
      codec: PersistCodec.string,
      changes: (id) => [
        todos.change((list) => [...list.where((todo) => todo.id != id)]),
      ],
    ),
  ],
);

// The todo is gone from every screen at once, and stays gone after a restart.
Future<void> remove(Ref ref, String id) =>
    ref.enqueue(removals, removeTodo, id);
```

- **From `ref.enqueue` until the call leaves the queue**, the change is on top of the server's data, in the order of the calls. Data that arrives meanwhile, a screen opened later and a restart do not lose it.
- **When the call succeeds**, the target reloads and the change stays until that data arrives. The action does not need to invalidate it. With `reload: false` the change becomes part of the data instead; use that for a `paged` list, whose reload would drop its loaded pages.
- **While the queue is stopped** on a failed call, its change stays, because the call is still waiting. Show `status.isBlocked`; `ref.discardHead` undoes that call's change only.
- **Make a change safe to repeat**, as with `ref.optimistic`: data may arrive that has it already. Removing twice is fine; a counter needs a check, such as `s.liked ? s : s.like()`.
- **After a restart** the changes show once the queue has started, so read its `status` at startup.
- **In a scope**, the change shows on targets the scope shares with the queue's container. A target the scope computes itself, because of an override, does not get it: its data may come from another server.
