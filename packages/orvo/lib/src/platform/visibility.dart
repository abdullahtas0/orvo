/// Picks the document visibility reader for the current platform.
library;

export 'visibility_stub.dart'
    if (dart.library.js_interop) 'visibility_web.dart'
    show isDocumentHidden;
