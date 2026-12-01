// Snippets used in README.md and skills/ (see counter.dart).
import 'package:orvo/orvo.dart';

// #region lifecycle
final draft = state((ref) => '', name: 'draft');

void saveDraftOnHide(OrvoContainer container, void Function(String) persist) {
  // `hidden` is the last reliable signal on every platform: Android, iOS,
  // web, macOS, Windows and Linux.
  container.lifecycle.on(LifecycleTransition.hidden, () {
    persist(container.read(draft));
  });
}
// #endregion lifecycle
