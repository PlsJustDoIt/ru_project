import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:ru_project/firebase_options.dart';
import 'package:ru_project/services/logger.dart';
import 'package:ru_project/services/push/push_gateway.dart';
import 'package:ru_project/services/push/web_push_bridge.dart';

/// Push réels sur Android et le web, absents ailleurs.
PushGateway createPushGateway() =>
    kIsWeb || defaultTargetPlatform == TargetPlatform.android
        ? FirebasePushGateway()
        : const NoPushGateway();

class FirebasePushGateway implements PushGateway {
  static const _registerTimeout = Duration(seconds: 30);

  final WebPushBridge _web = WebPushBridge();
  final StreamController<String> _fids = StreamController<String>.broadcast();

  /// null tant que Firebase n'est pas prêt (ou s'il n'est pas utilisable).
  FirebaseMessaging? _messaging;

  @override
  String get platform => kIsWeb ? 'web' : 'android';

  @override
  bool get needsUserGesture => kIsWeb;

  @override
  Future<bool> init() async {
    // Safari hors écran d'accueil n'a pas l'API : on l'explique sans Firebase.
    if (_web.needsHomeScreen) return true;
    try {
      await Firebase.initializeApp(options: kIsWeb ? kFirebaseWebOptions : null);
      final messaging = FirebaseMessaging.instance;
      if (!await messaging.isSupported()) return false;
      // À écouter avant register(), qui livre l'identifiant par ce flux.
      messaging.onRegistered.listen(_fids.add);
      _messaging = messaging;
      return true;
    } catch (e) {
      logger.w('Push indisponibles : $e');
      return false;
    }
  }

  @override
  Future<PushStatus> status() async {
    if (_web.needsHomeScreen) return PushStatus.needsHomeScreen;
    final messaging = _messaging;
    if (messaging == null) return PushStatus.unsupported;
    return _toStatus(await messaging.getNotificationSettings());
  }

  @override
  Future<PushStatus> requestPermission() async {
    final messaging = _messaging;
    if (messaging == null) return PushStatus.unsupported;
    return _toStatus(await messaging.requestPermission());
  }

  PushStatus _toStatus(NotificationSettings settings) =>
      switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional =>
          PushStatus.granted,
        AuthorizationStatus.notDetermined => PushStatus.notAsked,
        _ => PushStatus.denied,
      };

  @override
  Future<String> register() async {
    final fid = _fids.stream.first;
    await _messaging!.register(vapidKey: kIsWeb ? kFirebaseVapidKey : null);
    return fid.timeout(_registerTimeout);
  }

  @override
  Future<void> unregister() async {
    final messaging = _messaging;
    // Se taire ferait croire l'appareil désinscrit : il ne serait plus retenté.
    if (messaging == null) throw StateError('Firebase indisponible');
    await messaging.unregister();
  }

  @override
  Stream<String> get fids => _fids.stream;

  @override
  Stream<Map<String, dynamic>> get taps => kIsWeb
      ? _web.taps
      : FirebaseMessaging.onMessageOpenedApp.map((message) => message.data);

  @override
  Future<Map<String, dynamic>?> initialTap() async => kIsWeb
      ? _web.takeInitialTap()
      : (await _messaging?.getInitialMessage())?.data;
}
