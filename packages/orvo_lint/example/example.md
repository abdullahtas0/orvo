# Using orvo_lint

`analysis_options.yaml`:

```yaml
plugins:
  orvo_lint: ^1.4.0
```

Code the rules report. Where a rule has a quick fix, the comment says what it makes; the others say what to change by hand:

```dart
class Api {
  Future<int> load({CancelSignal? cancel}) async => 1;
}

final api = Api();
final count = state((ref) => 0);

// orvo_missing_cancel_signal; the fix makes it
// api.load(cancel: ref.cancelSignal)
final loaded = asyncDerived((ref) => api.load());

// orvo_side_effect_in_derived: this write throws at runtime (OV003).
final doubled = derived((ref) {
  ref.set(count.to(2));
  return ref.watch(count) * 2;
});

class Me {
  Me(this.id);
  final String id;
}

final me = state((ref) => Me('a'));

// orvo_watch_field_in_load: Me has no ==, so every new Me reloads this,
// even with the same id. Watch me.select(meId) with a top-level
// String meId(Me m) => m.id instead.
final bookings = query((ref) async => ref.watch(me).id);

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
