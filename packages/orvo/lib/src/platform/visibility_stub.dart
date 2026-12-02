/// Non-web platforms: the page visibility API does not exist.
library;

/// Returns whether the document is hidden, or null if this platform has no
/// document (native).
bool? isDocumentHidden() => null;
