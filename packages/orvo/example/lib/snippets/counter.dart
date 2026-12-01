// Snippets used in README.md and skills/. Each ```dart block in those files
// must appear verbatim in a file of this folder (test/docs_snippets_test.dart),
// so documentation cannot drift from code that compiles.
import 'package:material_ui/material_ui.dart';
import 'package:orvo/orvo.dart';

// #region counter
final counter = state((ref) => 0, name: 'counter');
final doubled = derived((ref) => ref.watch(counter) * 2, name: 'doubled');

void main() => runApp(const OrvoScope(child: MaterialApp(home: CounterPage())));

class CounterPage extends OrvoWidget {
  const CounterPage({super.key});

  @override
  Widget build(BuildContext context, Ref ref) {
    return Scaffold(
      body: Center(
        child: Text('${ref.watch(counter)} × 2 = ${ref.watch(doubled)}'),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => ref.update(counter, (c) => c + 1),
        child: const Icon(Icons.add),
      ),
    );
  }
}
// #endregion counter
