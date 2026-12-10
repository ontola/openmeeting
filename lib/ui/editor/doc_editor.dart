/// The editor of a document written together: the Atomic web editor in a web
/// view on the device, a note where there is none (the web demo).
library;

export 'doc_editor_none.dart'
    if (dart.library.io) 'doc_editor_io.dart'
    if (dart.library.js_interop) 'doc_editor_web.dart';
