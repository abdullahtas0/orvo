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

A store that answers `read` synchronously (like `SharedPreferencesWithCache`, or hive) restores values before anything reads them, so the first frame already shows the saved theme. An asynchronous store (secure storage) restores them a moment later: the state starts from its initial value, and the saved value replaces it when it arrives, unless the user changed it in the meantime.

Without a store, the first persisted state read throws OV011: storing in memory silently would lose data in production.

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

## Not in this version

- **An offline queue** that stores actions while offline and replays them later.
