import 'package:ru_project/services/push/web_push_bridge_stub.dart'
    if (dart.library.js_interop) 'package:ru_project/services/push/web_push_bridge_web.dart';

/// Ce que Firebase Messaging ne couvre pas dans un navigateur : le clic sur
/// une notification (géré par `web/firebase-messaging-sw.js`) et l'iPhone.
abstract class WebPushBridge {
  factory WebPushBridge() => createWebPushBridge();

  /// iPhone / iPad, site ouvert dans Safari et non depuis l'écran d'accueil.
  bool get needsHomeScreen;

  /// Clics reçus alors que l'appli est déjà ouverte dans un onglet.
  Stream<Map<String, dynamic>> get taps;

  /// Clic qui a ouvert cet onglet ; retiré de l'URL une fois lu.
  Map<String, dynamic>? takeInitialTap();
}

const _parameters = {
  'push': 'type',
  'room': 'roomName',
  'sender': 'senderId',
};

/// Données de notification passées dans l'URL par le service worker.
Map<String, dynamic>? pushDataFromUri(Uri uri) {
  final query = uri.queryParameters;
  if (!query.containsKey('push')) return null;
  return {
    for (final MapEntry(:key, :value) in _parameters.entries)
      if (query[key] != null) value: query[key],
  };
}

/// La même URL sans ces données : recharger ne doit pas rouvrir la
/// conversation.
Uri uriWithoutPushData(Uri uri) {
  final kept = {...uri.queryParameters}
    ..removeWhere((key, _) => _parameters.containsKey(key));
  final text = uri.toString();
  final start = text.indexOf('?');
  if (start == -1) return uri;
  final hash = text.indexOf('#', start);
  final query = kept.isEmpty ? '' : '?${Uri(queryParameters: kept).query}';
  return Uri.parse(
      '${text.substring(0, start)}$query${hash == -1 ? '' : text.substring(hash)}');
}
