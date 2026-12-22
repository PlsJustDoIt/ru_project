import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:ru_project/services/logger.dart';
import 'package:ru_project/services/push/push_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notification touchée par l'utilisateur.
class PushTap {
  const PushTap({required this.type, this.roomName, this.senderId});

  static const message = 'message';
  static const _friendTypes = {'friend_request', 'friend_accepted'};

  final String type;
  final String? roomName;
  final String? senderId;

  bool get isMessage => type == message;

  /// null si les données ne viennent pas d'une notification connue.
  static PushTap? parse(Map<String, dynamic> data) {
    final type = data['type'];
    if (_friendTypes.contains(type)) return PushTap(type: type as String);
    final roomName = data['roomName'];
    final senderId = data['senderId'];
    if (type == message && roomName is String && senderId is String) {
      return PushTap(type: message, roomName: roomName, senderId: senderId);
    }
    return null;
  }
}

/// Notifications push de cet appareil : autorisation, inscription liée à la
/// session, préférences et notifications touchées.
class PushService extends ChangeNotifier {
  PushService({required Dio dio, required PushGateway gateway})
      : _dio = dio,
        _gateway = gateway;

  static const _askedKey = 'push_asked';
  static const _registeredKey = 'push_registered';

  /// Dernier identifiant envoyé au serveur : permet de le lui retirer même si
  /// Firebase est injoignable au moment de la déconnexion.
  static const _sentFidKey = 'push_fid';
  static const _promptDismissedKey = 'push_prompt_dismissed';
  static const _path = '/users/devices';
  static const _closeTimeout = Duration(seconds: 3);

  /// Attente d'une inscription en cours avant de prévenir le serveur.
  static const _pendingTimeout = Duration(seconds: 1);

  /// Scripts Firebase bloqués par le navigateur : ni succès, ni erreur.
  static const _initTimeout = Duration(seconds: 15);

  final Dio _dio;
  final PushGateway _gateway;

  PushStatus _status = PushStatus.unsupported;
  bool _available = false;
  bool _promptDismissed = false;
  bool _messagesEnabled = true;
  bool _friendsEnabled = true;

  /// Identifiant inscrit pour la session en cours, null sinon.
  String? _fid;
  PushTap? _pendingTap;

  /// Session en cours, null si déconnecté. Change à chaque ouverture : une
  /// réponse arrivée après la déconnexion se reconnaît à son jeton périmé.
  Object? _session;

  /// Inscriptions et désinscriptions s'exécutent l'une après l'autre : une
  /// désinscription lente ne doit pas annuler l'inscription suivante.
  Future<void> _queue = Future.value();

  PushStatus get status => _status;
  bool get messagesEnabled => _messagesEnabled;
  bool get friendsEnabled => _friendsEnabled;

  /// Proposer d'activer les notifications (navigateurs : un clic est exigé).
  bool get showPrompt =>
      _session != null &&
      !_promptDismissed &&
      (_status == PushStatus.needsHomeScreen ||
          (_gateway.needsUserGesture && _status == PushStatus.notAsked));

  /// Au lancement. Sans session, termine une désinscription restée en échec.
  Future<void> init({required bool hasSession}) => _enqueue(() async {
        final prefs = await SharedPreferences.getInstance();
        _promptDismissed = prefs.getBool(_promptDismissedKey) ?? false;
        _available =
            await _gateway.init().timeout(_initTimeout, onTimeout: () => false);
        if (!_available) return;
        _status = await _readStatus();
        _gateway.taps.listen(_onTap);
        _gateway.fids.listen(_onNewFid);
        final launchTap = await _gateway.initialTap();
        if (launchTap != null) _onTap(launchTap);
        if (!hasSession) await _unregister();
        notifyListeners();
      });

  /// Session ouverte (connexion, inscription ou restauration).
  Future<void> openSession() {
    final session = _session = Object();
    return _enqueue(() => _activate(session, mayAsk: true));
  }

  /// Relit l'autorisation, modifiable à tout moment dans les réglages du
  /// système ou du navigateur.
  Future<void> refresh() async {
    final session = _session;
    if (session == null) return;
    await _enqueue(() => _activate(session, mayAsk: false));
  }

  /// Fermeture de session. Rend la main en 3 s au plus : la désinscription
  /// continue alors en arrière-plan, ou sera retentée au prochain lancement.
  Future<void> closeSession({required bool tellServer}) async {
    _session = null;
    _fid = null;
    _pendingTap = null;
    _messagesEnabled = true;
    _friendsEnabled = true;
    notifyListeners();

    final telling = tellServer ? _removeFromServer(_queue) : Future.value();
    final closing = _enqueue(() async {
      await telling;
      await _unregister();
    });
    await closing.timeout(_closeTimeout, onTimeout: () {});
  }

  /// Hors de la file, que Firebase peut bloquer : la requête doit partir avant
  /// que l'appelant efface les jetons.
  Future<void> _removeFromServer(Future<void> pending) async {
    await pending.timeout(_pendingTimeout, onTimeout: () {});
    try {
      final prefs = await SharedPreferences.getInstance();
      final fid = prefs.getString(_sentFidKey);
      if (fid == null) return;
      await _dio.delete(_path, data: {'fid': fid}).timeout(_closeTimeout);
      await prefs.remove(_sentFidKey);
    } catch (e) {
      logger.w('PushService: appareil non retiré du serveur: $e');
    }
  }

  /// Depuis un clic : demande l'autorisation puis inscrit l'appareil.
  Future<void> enable() async {
    final session = _session;
    if (session == null || !_available || _status != PushStatus.notAsked) {
      return;
    }
    // Aucun await avant cet appel : Safari ne reconnaîtrait plus le clic.
    final request = _gateway.requestPermission();
    try {
      _status = await request;
      notifyListeners();
    } catch (e) {
      logger.e('PushService: demande d\'autorisation échouée: $e');
      return;
    }
    await _enqueue(() => _register(session));
  }

  /// Change ce que cet appareil reçoit. Renvoie false si le serveur n'a pas
  /// enregistré le choix (l'ancienne valeur est alors rétablie).
  Future<bool> setPreferences({bool? messages, bool? friends}) async {
    final fid = _fid;
    final session = _session;
    if (fid == null) return false;
    final previousMessages = _messagesEnabled;
    final previousFriends = _friendsEnabled;
    if (messages != null) _messagesEnabled = messages;
    if (friends != null) _friendsEnabled = friends;
    notifyListeners();
    try {
      await _put(fid, messages: messages, friends: friends);
      return true;
    } catch (e) {
      logger.e('PushService: préférences non enregistrées: $e');
      if (identical(session, _session)) {
        if (messages != null) _messagesEnabled = previousMessages;
        if (friends != null) _friendsEnabled = previousFriends;
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> dismissPrompt() async {
    _promptDismissed = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_promptDismissedKey, true);
  }

  /// Notification touchée en attente d'ouverture ; la consomme.
  PushTap? takePendingTap() {
    final tap = _pendingTap;
    _pendingTap = null;
    return tap;
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    return _queue = _queue.then((_) async {
      try {
        await operation();
      } catch (e) {
        // Les push sont un confort : jamais bloquants pour l'appli.
        logger.e('PushService: $e');
      }
    });
  }

  Future<PushStatus> _readStatus() async {
    final status = await _gateway.status();
    if (status != PushStatus.notAsked || _gateway.needsUserGesture) {
      return status;
    }
    // Android ne distingue pas toujours un refus d'une absence de demande.
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_askedKey) ?? false ? PushStatus.denied : status;
  }

  Future<void> _activate(Object session, {required bool mayAsk}) async {
    if (!_available || !identical(session, _session)) return;
    _status = await _readStatus();
    if (_status == PushStatus.notAsked &&
        mayAsk &&
        !_gateway.needsUserGesture) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_askedKey, true);
      _status = await _gateway.requestPermission();
    }
    notifyListeners();
    await _register(session);
  }

  Future<void> _register(Object session) async {
    if (_status != PushStatus.granted ||
        !identical(session, _session) ||
        _fid != null) {
      return;
    }
    // Noté avant l'appel : interrompue, l'inscription sera défaite.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_registeredKey, true);
    final fid = await _gateway.register();
    if (!identical(session, _session)) return;
    _fid = fid;
    await prefs.setString(_sentFidKey, fid);
    if (!identical(session, _session)) return;
    final Map<String, dynamic> response;
    try {
      response = await _put(fid);
    } catch (_) {
      // Non enregistré : le prochain refresh ou lancement réessaiera.
      if (identical(session, _session)) _fid = null;
      rethrow;
    }
    if (!identical(session, _session)) return;
    _messagesEnabled = response['messages'] as bool? ?? true;
    _friendsEnabled = response['friends'] as bool? ?? true;
    notifyListeners();
  }

  Future<void> _unregister() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_registeredKey) ?? false)) return;
    await _gateway.unregister();
    await prefs.setBool(_registeredKey, false);
    await prefs.remove(_sentFidKey);
  }

  Future<Map<String, dynamic>> _put(String fid,
      {bool? messages, bool? friends}) async {
    final response = await _dio.put(_path, data: {
      'fid': fid,
      'platform': _gateway.platform,
      if (messages != null) 'messages': messages,
      if (friends != null) 'friends': friends,
    });
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> _onNewFid(String fid) async {
    if (_fid == null || _fid == fid) return;
    final session = _session;
    _fid = fid;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sentFidKey, fid);
      if (!identical(session, _session)) return;
      await _put(fid, messages: _messagesEnabled, friends: _friendsEnabled);
    } catch (e) {
      logger.e('PushService: nouvel identifiant non enregistré: $e');
    }
  }

  void _onTap(Map<String, dynamic> data) {
    final tap = PushTap.parse(data);
    if (tap == null) return;
    _pendingTap = tap;
    notifyListeners();
  }
}
