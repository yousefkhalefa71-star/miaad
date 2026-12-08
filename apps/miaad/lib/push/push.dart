/// Phone notifications through Firebase: web push in the browser, Firebase
/// Messaging in the Android app. Elsewhere (tests) these say "unsupported".
library;

export 'push_stub.dart' if (dart.library.js_interop) 'push_web.dart' if (dart.library.io) 'push_io.dart';
