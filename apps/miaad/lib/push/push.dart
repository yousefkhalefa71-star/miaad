/// Phone notifications (web push through Firebase). Only the web build has them;
/// elsewhere (tests, a future native app) these say "unsupported".
library;

export 'push_stub.dart' if (dart.library.js_interop) 'push_web.dart';
