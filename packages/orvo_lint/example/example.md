# Using orvo_lint

`analysis_options.yaml`:

```yaml
plugins:
  orvo_lint: ^1.1.0
```

Code the rules report, with the quick fix each one offers:

```dart
class Api {
  Future<int> load({CancelSignal? cancel}) async => 1;
}

final api = Api();
final count = state((ref) => 0);

// orvo_missing_cancel_signal; the fix makes it
// api.load(cancel: ref.cancelSignal)
final loaded = asyncDerived((ref) => api.load());

class Counter extends OrvoWidget {
  const Counter({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    // orvo_definition_in_build: declare it at the top level instead.
    final local = state((ref) => 1);
    return ElevatedButton(
      // orvo_watch_in_event_handler; the fix makes it ref.read(count)
      onPressed: () => ref.watch(count),
      child: Text('${ref.watch(local)}'),
    );
  }
}
```

On the line `class Title extends StatelessWidget`, the assist **Convert to OrvoWidget** turns the class into an `OrvoWidget` with a `build(BuildContext context, Ref ref)`.
