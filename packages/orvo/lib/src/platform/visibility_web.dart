/// Web: reads `document.visibilityState` through `dart:js_interop` (part of
/// the SDK, no package dependency; INV-42).
library;

import 'dart:js_interop';

@JS('document.visibilityState')
external JSString? get _visibilityState;

/// Returns whether the document is hidden, or null if it cannot be read.
///
/// Flutter's web engine starts in `resumed` and does not read the current
/// visibility, so a page opened in a background tab reports the wrong state
/// until the first `visibilitychange` (docs/PLATFORMS.md §1). This corrects
/// that at startup.
bool? isDocumentHidden() {
  final state = _visibilityState?.toDart;
  return state == null ? null : state == 'hidden';
}
