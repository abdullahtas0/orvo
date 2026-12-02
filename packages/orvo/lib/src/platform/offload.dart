/// Picks the `Offloader` for the current platform at compile time.
///
/// Default (web, JS and Wasm): main thread. With `dart:io` (native): isolate.
/// `dart.library.html` is deliberately not used; it is false under dart2wasm
/// (docs/PLATFORMS.md §3).
library;

export '../core/offload.dart';
export 'offload_main_thread.dart'
    if (dart.library.io) 'offload_isolate.dart'
    show createOffloader;
