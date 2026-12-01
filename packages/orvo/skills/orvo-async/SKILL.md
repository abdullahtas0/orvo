---
name: orvo-async
description: >-
  Use when the user is working with orvo APIs for asynchronous data:
  asyncDerived(), AsyncValue (AsyncIdle, AsyncLoading, AsyncData, AsyncError),
  refresh, and cancelling stale requests with CancelSignal.
---

# orvo async data

## Guidelines

- Load data with `asyncDerived((ref) async => ...)`. Values it reads with `ref.watch` before the first `await` are dependencies; when one changes, the load runs again.
- Pass `ref.cancelSignal` to your I/O. When a newer load starts, the older one is cancelled and its result is ignored, so a slow old response never overwrites a newer one.
- Watching an `asyncDerived` gives an `AsyncValue<T>`, a sealed type. Use an exhaustive `switch` over `AsyncData`, `AsyncError`, `AsyncLoading` and `AsyncIdle`.
- `AsyncLoading(isRefreshing: true)` still carries the previous data in `valueOrNull`; show it instead of a spinner.
- `container.refresh(def)` reloads and keeps the previous data while loading.
- `valueOrNull` is the shortest way to use data in a `derived` value: `ref.watch(user).valueOrNull`.
- Do not start loads from `build` or from `derived`; that is what `asyncDerived` is for.

## Examples

A user loaded by id, shown with every state handled:

```dart
class User {
  const User(this.name);
  final String name;
}

class Api {
  Future<User> fetchUser(int id, {required CancelSignal cancel}) async =>
      User('user $id');
}

final api = state((ref) => Api(), name: 'api');
final userId = state((ref) => 1, name: 'userId');

final user = asyncDerived((ref) async {
  final id = ref.watch(userId);
  return ref.watch(api).fetchUser(id, cancel: ref.cancelSignal);
}, name: 'user');

class UserName extends OrvoWidget {
  const UserName({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return switch (ref.watch(user)) {
      AsyncData(:final value) => Text(value.name),
      AsyncError(:final error) => Text('Error: $error'),
      AsyncLoading(isRefreshing: true, :final valueOrNull) => Text(
        '${valueOrNull?.name} (refreshing)',
      ),
      AsyncLoading() || AsyncIdle() => const CircularProgressIndicator(),
    };
  }
}
```
