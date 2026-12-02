# orvo example: notes

A small notes app written only with orvo's public API. It is also the app
the end-to-end tests drive on every platform.

- `asyncDerived` loads the list, with a loading state and previous data
  kept while it reloads.
- `derived` filters it by the search text.
- An action with `Concurrency.queue` adds notes in order; one with
  `Concurrency.debounce` applies the search after typing pauses.
- A lifecycle hook saves a snapshot when the app is hidden.

```sh
flutter run                                  # any device
flutter test integration_test -d <device>    # end-to-end test
```

The code is in [`lib/main.dart`](lib/main.dart). For a full app on a real
API, see [orvo news](https://github.com/abdullahtas0/orvo/tree/main/apps/orvo_news);
the snippets used in the documentation are in [`lib/snippets/`](lib/snippets).
