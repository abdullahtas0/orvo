import 'dart:async';

/// Keeps this thread busy between frames, so that the phone runs every
/// library at the same clock speed.
///
/// A phone lowers the clock when a thread waits. The app that does less then
/// gets the slower CPU, and its frames take longer (issue #114). The work is
/// done in short pieces: a frame or a timer that is due runs after the piece.
final class BusyThread {
  /// Starts to keep the thread busy, until [stop].
  BusyThread() {
    _next();
  }

  static const _piece = Duration(milliseconds: 1);

  final Stopwatch _watch = Stopwatch()..start();
  late Timer _timer;

  void _next() {
    _timer = Timer(Duration.zero, () {
      final end = _watch.elapsed + _piece;
      while (_watch.elapsed < end) {}
      _next();
    });
  }

  /// Lets the thread wait again.
  void stop() => _timer.cancel();
}
