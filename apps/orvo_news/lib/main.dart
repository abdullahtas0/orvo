// orvo news: a Hacker News reader built with orvo against the live API.
//
// It exists to dogfood orvo in a real app (docs/dogfood.md): paginated
// feeds, a lazily loaded comment tree, cancellable search, bookmarks and
// settings saved across restarts, and a reload when the app comes back
// after a while.
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

import 'src/state.dart';
import 'src/storage.dart';
import 'src/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await PrefsStore.open();
  runApp(
    OrvoScope(
      name: 'orvo news',
      overrides: [store.overrideWithValue(prefs)],
      child: const NewsApp(),
    ),
  );
}
