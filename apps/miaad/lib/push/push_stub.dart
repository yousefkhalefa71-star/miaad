/// 'granted', 'denied', 'default' or 'unsupported'.
Future<String> pushState() async => 'unsupported';

/// Asks for permission and returns the push token, or null.
Future<String?> enablePush() async => null;

/// The token again, when permission was already given.
Future<String?> refreshPush() async => null;

/// Tapped notifications open the web app at its home page; nothing to route.
Stream<String> openedPushKinds() => const Stream.empty();
