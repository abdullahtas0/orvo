// orvo example: a small notes app built only with the public API.
//
// It exercises everything in Phase 0.x together: async loading with
// asyncDerived, derived filtering, actions with queue and debounce policies,
// app lifecycle (save on hide) and per-widget rebuilds. The end-to-end test
// in integration_test/ drives it on every platform.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

void main() {
  // restorationId: restorable states come back after the OS killed the
  // app in the background (ADR-0029).
  runApp(const OrvoScope(restorationId: 'notes', child: NotesApp()));
}

/// A note.
final class Note {
  const Note(this.id, this.text);

  final int id;
  final String text;
}

/// Where notes come from. Replaced with an override in tests.
class NotesRepository {
  final List<Note> _notes = [
    const Note(1, 'Buy milk'),
    const Note(2, 'Call Ada'),
    const Note(3, 'Write the orvo README'),
  ];

  /// Simulates a network delay.
  Duration latency = const Duration(milliseconds: 200);

  /// A snapshot saved when the app was hidden.
  List<Note>? savedSnapshot;

  Future<List<Note>> load() async {
    await Future<void>.delayed(latency);
    return List.of(_notes);
  }

  Future<Note> add(String text) async {
    await Future<void>.delayed(latency);
    final note = Note(_notes.length + 1, text);
    _notes.add(note);
    return note;
  }
}

// --- State ---------------------------------------------------------------

final repository = state((ref) => NotesRepository(), name: 'repository');

/// Bumped after each write so the list reloads.
final revision = state((ref) => 0, name: 'revision');

final notes = asyncDerived((ref) {
  ref.watch(revision);
  return ref.watch(repository).load();
}, name: 'notes');

/// The search text, applied after the debounced action stores it.
final query = state((ref) => '', name: 'query');

final visibleNotes = derived((ref) {
  final all = ref.watch(notes).valueOrNull ?? const <Note>[];
  final text = ref.watch(query).toLowerCase();
  return text.isEmpty
      ? all
      : [
          for (final note in all)
            if (note.text.toLowerCase().contains(text)) note,
        ];
}, name: 'visibleNotes');

/// Adds a note; calls run one after another so ids stay ordered.
final addNote = action(
  (ref, String text) async {
    final note = await ref.read(repository).add(text);
    ref.update(revision, (r) => r + 1);
    return note;
  },
  concurrency: Concurrency.queue,
  name: 'addNote',
);

/// Stores the search text once typing pauses.
final search = action(
  (ref, String text) => ref.set(query.to(text)),
  concurrency: const Concurrency.debounce(Duration(milliseconds: 300)),
  name: 'search',
);

// --- UI ------------------------------------------------------------------

class NotesApp extends StatefulWidget {
  const NotesApp({super.key});

  @override
  State<NotesApp> createState() => _NotesAppState();
}

class _NotesAppState extends State<NotesApp> {
  LifecycleHook? _saveOnHide;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saveOnHide != null) return;
    final container = OrvoScope.containerOf(context);
    // Save when hidden: the last reliable signal on every platform
    // (docs/PLATFORMS.md §1).
    _saveOnHide = container.lifecycle.on(LifecycleTransition.hidden, () {
      container.read(repository).savedSnapshot = List.of(
        container.read(notes).valueOrNull ?? const [],
      );
    });
  }

  @override
  void dispose() {
    _saveOnHide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(title: 'orvo notes', home: NotesPage());
}

class NotesPage extends OrvoWidget {
  const NotesPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notes')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              key: const Key('search'),
              decoration: const InputDecoration(hintText: 'Search'),
              onChanged: (text) => ref.run(search, text),
            ),
          ),
          const LoadState(),
          const Expanded(child: NotesList()),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('add'),
        onPressed: () => ref.run(addNote, 'Note ${DateTime.now().millisecond}'),
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// Only this widget rebuilds when loading starts or ends.
class LoadState extends OrvoWidget {
  const LoadState({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return switch (ref.watch(notes)) {
      AsyncLoading(isRefreshing: true) => const Text(
        'Refreshing…',
        key: Key('status'),
      ),
      AsyncLoading() ||
      AsyncIdle() => const Text('Loading…', key: Key('status')),
      AsyncError(:final error) => Text(
        'Error: $error',
        key: const Key('status'),
      ),
      AsyncData() => const Text('Up to date', key: Key('status')),
    };
  }
}

class NotesList extends OrvoWidget {
  const NotesList({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    final items = ref.watch(visibleNotes);
    return ListView(
      key: const Key('list'),
      children: [
        for (final note in items)
          ListTile(key: ValueKey(note.id), title: Text(note.text)),
      ],
    );
  }
}
