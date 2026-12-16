import 'dart:js_interop';

@JS('miaadPush')
external _Push? get _push;

extension type _Push(JSObject _) implements JSObject {
  external JSPromise<JSString> state();
  external JSPromise<JSString?> enable();
  external JSPromise<JSString?> refresh();
}

/// 'granted', 'denied', 'default' or 'unsupported' (also when push.js didn't load).
Future<String> pushState() async {
  try {
    return (await _push?.state().toDart)?.toDart ?? 'unsupported';
  } catch (_) {
    return 'unsupported';
  }
}

Future<String?> enablePush() async => (await _push?.enable().toDart)?.toDart;

Future<String?> refreshPush() async => (await _push?.refresh().toDart)?.toDart;

/// Tapped notifications open the web app at its home page; nothing to route.
Stream<String> openedPushKinds() => const Stream.empty();
