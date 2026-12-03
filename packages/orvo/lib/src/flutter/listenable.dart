/// orvo definitions as Flutter [Listenable]s (ADR-0036): for APIs that take
/// one, such as GoRouter's `refreshListenable`, `ValueListenableBuilder`
/// or `AnimatedBuilder`.
library;

import 'package:flutter/foundation.dart';

import '../api/container.dart';
import '../api/defs.dart';

/// Exposes definitions as [ValueListenable]s (ADR-0036).
extension OrvoListenable on Ref {
  /// [def]'s value as a [ValueListenable]: [ValueListenable.value] reads
  /// it, and listeners are told when it changes.
  ///
  /// ```dart
  /// final container = OrvoScope.containerOf(context);
  /// final router = GoRouter(
  ///   refreshListenable: container.listenable(isSignedIn),
  ///   redirect: (context, state) =>
  ///       container.read(isSignedIn) ? null : '/sign-in',
  ///   routes: [...],
  /// );
  /// ```
  ///
  /// It watches [def] only while it has listeners, like a widget: a
  /// keyed definition with no other watcher is released when its last
  /// listener goes. Listeners are called after the change, outside any
  /// build (through the scope's scheduler).
  ValueListenable<T> listenable<T>(NodeDef<T> def) =>
      _DefListenable<T>(container, def);
}

final class _DefListenable<T> extends ChangeNotifier
    implements ValueListenable<T> {
  _DefListenable(this._container, this._def);

  final OrvoContainer _container;
  final NodeDef<T> _def;
  void Function()? _stop;

  @override
  T get value => _container.read(_def);

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first && _stop == null && !_container.isDisposed) {
      _stop = _container.listen<T>(_def, (_, _) => notifyListeners());
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _stop?.call();
      _stop = null;
    }
  }

  @override
  void dispose() {
    _stop?.call();
    _stop = null;
    super.dispose();
  }
}
