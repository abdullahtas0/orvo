# orvo news

A Hacker News reader built with [orvo](../../packages/orvo), against the
live Hacker News and Algolia APIs. It is the dogfood app for orvo: what it
found about the API is in [docs/dogfood.md](../../docs/dogfood.md).

- Five feeds with infinite scrolling, a story page with replies loaded on
  demand, debounced search that cancels the running request.
- Bookmarks, read stories and theme saved across restarts.
- Offline errors keep the stories already shown; returning to the app
  retries a failed load or reloads a feed older than five minutes.

```sh
flutter run                                    # live API
flutter test                                   # state and widget tests
flutter test integration_test/app_test.dart -d <device>   # fake API
flutter test integration_test/live_test.dart -d <device>  # live API
```
