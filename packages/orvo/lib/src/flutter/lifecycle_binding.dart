/// Connects Flutter's lifecycle to a [LifecycleController] (ADR-0012).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/lifecycle.dart';
import '../platform/visibility.dart' as platform;

/// Maps Flutter's state to the core's raw state.
RawLifecycleState rawFromFlutter(AppLifecycleState state) => switch (state) {
  AppLifecycleState.detached => RawLifecycleState.detached,
  AppLifecycleState.resumed => RawLifecycleState.resumed,
  AppLifecycleState.inactive => RawLifecycleState.inactive,
  AppLifecycleState.hidden => RawLifecycleState.hidden,
  AppLifecycleState.paused => RawLifecycleState.paused,
};

/// Feeds Flutter's lifecycle events into [controller].
///
/// - Uses one [AppLifecycleListener], which registers itself as a binding
///   observer in its constructor; it is not added a second time (signals
///   registers it twice; docs/research/gap-matrix.md).
/// - Starts from the binding's current state instead of assuming `resumed`.
/// - On the web, if the page was opened in a background tab, corrects the
///   engine's initial `resumed` to hidden by reading
///   `document.visibilityState` (docs/PLATFORMS.md §1).
final class FlutterLifecycleBinding {
  /// Starts listening. Call [dispose] to stop.
  FlutterLifecycleBinding(
    this.controller, {
    WidgetsBinding? binding,
    @visibleForTesting bool? Function()? isDocumentHidden,
    @visibleForTesting bool? isWeb,
  }) {
    final widgets = binding ?? WidgetsBinding.instance;
    final current = widgets.lifecycleState;
    if (current != null) controller.handle(rawFromFlutter(current));
    if (isWeb ?? kIsWeb) {
      final hidden = (isDocumentHidden ?? platform.isDocumentHidden)();
      if (hidden == true && controller.state.peek().visible) {
        controller.handle(RawLifecycleState.hidden);
      }
    }
    _listener = AppLifecycleListener(
      binding: widgets,
      onStateChange: (state) => controller.handle(rawFromFlutter(state)),
    );
  }

  /// The controller receiving the events.
  final LifecycleController controller;

  late final AppLifecycleListener _listener;

  /// Stops listening.
  void dispose() => _listener.dispose();
}
