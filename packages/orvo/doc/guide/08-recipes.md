# Recipes

Patterns from real code. Each one is compiled in CI, and most come from [orvo news](https://github.com/abdullahtas0/orvo/tree/main/apps/orvo_news), the Hacker News reader written to put orvo to work.

## Search as you type

```dart
final query = state((ref) => '', name: 'query');

final typeQuery = action(
  (ref, String text) => ref.set(query.to(text.trim())),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 300)),
  name: 'typeQuery',
);

final results = asyncDerived((ref) async {
  final text = ref.watch(query);
  if (text.isEmpty) return const <String>[];
  return ref
      .watch(searchApi)
      .search(text, abort: ref.cancelSignal.whenCancelled);
}, name: 'results');
```

In the text field: `onChanged: (text) => ref.run(typeQuery, text)`. The query is stored once typing pauses, a new query aborts the request in flight, and the previous results stay visible while the next ones load. An empty query sends nothing.

## Infinite scroll

Use `paged` from `package:orvo/collection.dart`: it tracks the next page, whether one is loading, the end of the list and a failed page, and starts over when the list's inputs change. See [Lists that grow with `paged`](10-paged.md); orvo news builds its feed with it.

## Saving settings

Use `persisted` from `package:orvo/persist.dart`. It saves after changes, right away when the app is hidden, and in order, with versions and migrations. See [Saved state with `persisted`](11-persist.md). orvo news stores its bookmarks, read stories and theme with it.

## Optimistic updates

```dart
final likes = family((int postId) => state((ref) => 0, name: 'likes($postId)'));

final like = action((ref, int postId) async {
  ref.update(likes(postId), (n) => n + 1); // show it now
  try {
    await ref.read(payments).track('like $postId');
  } catch (_) {
    ref.update(likes(postId), (n) => n - 1); // roll back
    rethrow;
  }
}, name: 'like');
```

The count changes at once; if the request fails, it goes back and the error lands in the action's state. Each post has its own count, so a like rebuilds one row.

This is for local state. For server data loaded with `query`, use `ref.optimistic`: it keeps the change as a layer on top of the server's data, so a failure undoes only its own change, and the old value does not flash back after success ([guide](09-query.md#showing-a-write-before-the-server-confirms-it-optimistic)).

## Routing with GoRouter

```dart
/// The signed-in user, or null.
final session = state<User?>((ref) => null, name: 'session');
final isSignedIn = derived((ref) => ref.watch(session) != null);

/// Data that belongs to the signed-in user.
final inbox = query((ref) async {
  final user = ref.watch(session);
  return user == null ? <String>[] : ['Welcome, ${user.name}'];
}, name: 'inbox');

final signOut = action((ref, Object? _) {
  ref.set(session.to(null));
  // Queries that read `session` reload by themselves; anything cached
  // for the old user that does not read it is dropped here.
  ref.invalidate(inbox);
});

GoRouter appRouter(OrvoContainer container) => GoRouter(
  // GoRouter re-runs redirect when this notifies: sign in and sign out
  // move the user at once, from anywhere in the app.
  refreshListenable: container.listenable(isSignedIn),
  redirect: (context, state) {
    final signedIn = container.read(isSignedIn);
    final atSignIn = state.matchedLocation == '/sign-in';
    if (!signedIn) return atSignIn ? null : '/sign-in';
    return atSignIn ? '/' : null;
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const InboxPage()),
    GoRoute(path: '/sign-in', builder: (context, state) => const SignInPage()),
  ],
);

class RouterApp extends StatefulWidget {
  const RouterApp({super.key});

  @override
  State<RouterApp> createState() => _RouterAppState();
}

class _RouterAppState extends State<RouterApp> {
  GoRouter? _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _router ??= appRouter(OrvoScope.containerOf(context));
  }

  @override
  void dispose() {
    _router?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MaterialApp.router(routerConfig: _router);
}
```

`ref.listenable(def)` turns any definition into a `ValueListenable`, which GoRouter's `refreshListenable` (and `ValueListenableBuilder`, `AnimatedBuilder`) takes. `redirect` reads the session without a `BuildContext`. Signing out clears the session; queries that read it reload by themselves, and `invalidate` drops what was cached for the old user ([ADR-0036](https://github.com/abdullahtas0/orvo/blob/main/docs/adr/0036-listenable-ve-entegrasyonlar.md)).

## Cancelling Dio and http requests

When a query is replaced or nothing watches it any more, its `cancelSignal` fires. Hand it to your HTTP client:

```dart
/// A Dio token that [signal] cancels. One expression, so it also fits
/// inside a callback: `cancelToken: cancelTokenFor(ref.cancelSignal)`.
CancelToken cancelTokenFor(CancelSignal signal) {
  final token = CancelToken();
  signal.onCancel(token.cancel);
  return token;
}

final userById = family(
  (int id) => query((ref) async {
    final response = await ref
        .watch(dio)
        .get<Map<String, Object?>>(
          '/users/$id',
          cancelToken: cancelTokenFor(ref.cancelSignal),
        );
    return User(response.data!['name']! as String);
  }),
);
```

```dart
final userByIdHttp = family(
  (int id) => query((ref) async {
    // package:http aborts the request when the signal fires.
    final request = http.AbortableRequest(
      'GET',
      Uri.parse('https://example.com/users/$id'),
      abortTrigger: ref.cancelSignal.whenCancelled,
    );
    final response = await http.Response.fromStream(
      await ref.watch(httpClient).send(request),
    );
    final json = jsonDecode(response.body) as Map<String, Object?>;
    return User(json['name']! as String);
  }),
);
```

No adapter package needed: `onCancel` and `whenCancelled` are all it takes. Copy `cancelTokenFor` into your app once: it is one expression, so it also fits where a statement cannot go, such as a callback handed to an SDK (`renewToken: () => api.token(cancelToken: cancelTokenFor(ref.cancelSignal))`). orvo_lint names it when a Dio call is missing its token.

## Pull to refresh

`RefreshIndicator` wants a `Future` that ends when the refresh is done: `onRefresh: () => ref.refresh(def)`. `() async => ref.invalidate(def)` ends at once, so the spinner stops before the reload starts (orvo_lint: `orvo_refresh_without_wait`, with a quick fix). `ref.refresh` waits, as in the async guide's `ProfileScreen` ([Async data](02-async.md#3-refreshing-and-waiting-for-it)). It never throws; a failure shows in the value. On desktop and the web, add a refresh button too: a mouse does not drag scroll views by default, so pull to refresh is touch-only.

---

Back to the [README](../../README.md).
