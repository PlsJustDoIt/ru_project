import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ru_project/services/push/firebase_push_gateway.dart';
import 'package:ru_project/services/push/push_gateway.dart';
import 'package:ru_project/services/push/push_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePushGateway implements PushGateway {
  FakePushGateway({
    this.platform = 'android',
    this.needsUserGesture = false,
    this.current = PushStatus.notAsked,
    this.answer = PushStatus.granted,
    this.available = true,
  });

  @override
  final String platform;
  @override
  final bool needsUserGesture;
  PushStatus current;
  PushStatus answer;
  bool available;

  /// Scripts Firebase bloqués par le navigateur : ni succès ni erreur.
  bool initHangs = false;
  String fid = 'fid-1';

  /// Appels reçus, dans l'ordre.
  final List<String> calls = [];
  Completer<String>? registerGate;
  Future<void> Function()? onUnregister;
  Map<String, dynamic>? launchTap;
  final fidController = StreamController<String>.broadcast();
  final tapController = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Future<bool> init() async {
    if (initHangs) return Completer<bool>().future;
    return available;
  }

  @override
  Future<PushStatus> status() async => current;
  @override
  Future<PushStatus> requestPermission() async {
    calls.add('requestPermission');
    return current = answer;
  }

  @override
  Future<String> register() {
    calls.add('register');
    return registerGate?.future ?? Future.value(fid);
  }

  @override
  Future<void> unregister() async {
    calls.add('unregister');
    if (!available) throw StateError('Firebase indisponible');
    await onUnregister?.call();
  }

  @override
  Stream<String> get fids => fidController.stream;
  @override
  Stream<Map<String, dynamic>> get taps => tapController.stream;
  @override
  Future<Map<String, dynamic>?> initialTap() async => launchTap;
}

/// Serveur factice : garde les préférences comme le vrai backend.
class FakeServer implements HttpClientAdapter {
  final List<(String, Map<String, dynamic>)> requests = [];
  final Map<String, Map<String, bool>> devices = {};
  bool failing = false;
  bool silent = false;

  List<String> get methods => [for (final r in requests) r.$1];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    expect(options.path, '/users/devices');
    final body = Map<String, dynamic>.from(options.data as Map);
    requests.add((options.method, body));
    if (silent) return Completer<ResponseBody>().future;
    if (failing) return ResponseBody.fromString('{}', 500);
    if (options.method == 'DELETE') {
      devices.remove(body['fid']);
      return _json('{}');
    }
    final device = devices.putIfAbsent(
        body['fid'] as String, () => {'messages': true, 'friends': true});
    for (final key in ['messages', 'friends']) {
      if (body[key] != null) device[key] = body[key] as bool;
    }
    return _json(
        '{"messages":${device['messages']},"friends":${device['friends']}}');
  }

  ResponseBody _json(String text) => ResponseBody.fromString(text, 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

(PushService, FakeServer) makeService(PushGateway gateway,
    [FakeServer? server]) {
  final fakeServer = server ?? FakeServer();
  final dio = Dio(BaseOptions(baseUrl: 'http://test'))
    ..httpClientAdapter = fakeServer;
  return (PushService(dio: dio, gateway: gateway), fakeServer);
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Android', () {
    test('demande l\'autorisation une fois puis inscrit l\'appareil', () async {
      final gateway = FakePushGateway();
      final (service, server) = makeService(gateway);
      await service.init(hasSession: true);
      await service.openSession();

      expect(gateway.calls, ['requestPermission', 'register']);
      expect(server.requests, hasLength(1));
      expect(server.requests.single.$1, 'PUT');
      expect(server.requests.single.$2, {'fid': 'fid-1', 'platform': 'android'});
      expect(service.status, PushStatus.granted);
      expect(service.showPrompt, isFalse);
    });

    test('refus : rien n\'est inscrit, et on ne redemande pas', () async {
      final gateway = FakePushGateway(answer: PushStatus.denied);
      final (service, server) = makeService(gateway);
      await service.init(hasSession: true);
      await service.openSession();
      expect(service.status, PushStatus.denied);

      // Relance : Android peut encore répondre « pas demandé ».
      gateway.current = PushStatus.notAsked;
      final (relaunched, _) = makeService(gateway, server);
      await relaunched.init(hasSession: true);
      await relaunched.openSession();

      expect(gateway.calls, ['requestPermission']);
      expect(server.requests, isEmpty);
      expect(relaunched.status, PushStatus.denied);
    });

    test('autorisation donnée plus tard dans les réglages : refresh inscrit',
        () async {
      final gateway = FakePushGateway(answer: PushStatus.denied);
      final (service, server) = makeService(gateway);
      await service.init(hasSession: true);
      await service.openSession();
      gateway.current = PushStatus.granted;
      await service.refresh();
      expect(service.status, PushStatus.granted);
      expect(server.methods, ['PUT']);
    });
  });

  group('web', () {
    FakePushGateway web({PushStatus current = PushStatus.notAsked}) =>
        FakePushGateway(
            platform: 'web', needsUserGesture: true, current: current);

    test('ne demande rien tout seul, propose le bandeau', () async {
      final gateway = web();
      final (service, server) = makeService(gateway);
      await service.init(hasSession: true);
      expect(service.showPrompt, isFalse, reason: 'pas encore connecté');
      await service.openSession();
      expect(gateway.calls, isEmpty);
      expect(server.requests, isEmpty);
      expect(service.showPrompt, isTrue);
    });

    test('enable() demande dans le même tour que le clic (Safari)', () async {
      final gateway = web();
      final (service, server) = makeService(gateway);
      await service.init(hasSession: true);
      await service.openSession();
      final enabling = service.enable();
      expect(gateway.calls, ['requestPermission']);
      await enabling;
      expect(server.requests.single.$2, {'fid': 'fid-1', 'platform': 'web'});
      expect(service.showPrompt, isFalse);
    });

    test('bandeau masqué : ne revient pas', () async {
      final (service, _) = makeService(web());
      await service.init(hasSession: true);
      await service.openSession();
      await service.dismissPrompt();
      expect(service.showPrompt, isFalse);

      final (relaunched, _) = makeService(web());
      await relaunched.init(hasSession: true);
      await relaunched.openSession();
      expect(relaunched.showPrompt, isFalse);
    });

    test('iPhone hors écran d\'accueil : explication, enable() sans effet',
        () async {
      final gateway = web(current: PushStatus.needsHomeScreen);
      final (service, _) = makeService(gateway);
      await service.init(hasSession: true);
      await service.openSession();
      expect(service.showPrompt, isTrue);
      await service.enable();
      expect(gateway.calls, isEmpty);
      expect(service.status, PushStatus.needsHomeScreen);
    });
  });

  test('push indisponibles : aucun appel, aucune erreur', () async {
    for (final gateway in [
      const NoPushGateway(),
      FakePushGateway(available: false),
    ]) {
      final (service, server) = makeService(gateway);
      await service.init(hasSession: true);
      await service.openSession();
      await service.enable();
      await service.closeSession(tellServer: true);
      expect(service.status, PushStatus.unsupported);
      expect(service.showPrompt, isFalse);
      expect(server.requests, isEmpty);
    }
  });

  group('session ouverte', () {
    late FakePushGateway gateway;
    late FakeServer server;
    late PushService service;

    setUp(() async {
      gateway = FakePushGateway(current: PushStatus.granted);
      (service, server) = makeService(gateway);
      await service.init(hasSession: true);
      await service.openSession();
      gateway.calls.clear();
      server.requests.clear();
    });

    test('nouvel identifiant Firebase : réinscrit avec les préférences',
        () async {
      expect(await service.setPreferences(messages: false), isTrue);
      server.requests.clear();
      gateway.fidController.add('fid-2');
      await settle();
      expect(server.requests.single.$2, {
        'fid': 'fid-2',
        'platform': 'android',
        'messages': false,
        'friends': true,
      });
    });

    test('identifiant inchangé : pas de nouvel appel', () async {
      gateway.fidController.add('fid-1');
      await settle();
      expect(server.requests, isEmpty);
    });

    test('préférence enregistrée', () async {
      expect(await service.setPreferences(friends: false), isTrue);
      expect(service.friendsEnabled, isFalse);
      expect(service.messagesEnabled, isTrue);
      expect(server.requests.single.$2,
          {'fid': 'fid-1', 'platform': 'android', 'friends': false});
    });

    test('préférence en échec : valeur précédente rétablie', () async {
      server.failing = true;
      expect(await service.setPreferences(messages: false), isFalse);
      expect(service.messagesEnabled, isTrue);
    });

    test('déconnexion : prévient le serveur puis désinscrit', () async {
      await service.closeSession(tellServer: true);
      expect(server.requests.single.$1, 'DELETE');
      expect(server.requests.single.$2, {'fid': 'fid-1'});
      expect(gateway.calls, ['unregister']);
      // Plus de session : un nouvel identifiant n'est pas envoyé.
      gateway.fidController.add('fid-3');
      await settle();
      expect(server.requests, hasLength(1));
    });

    test('session expirée : désinscrit sans appeler le serveur', () async {
      await service.closeSession(tellServer: false);
      expect(server.requests, isEmpty);
      expect(gateway.calls, ['unregister']);
    });

    test('déjà désinscrit : pas de second appel', () async {
      await service.closeSession(tellServer: true);
      await service.closeSession(tellServer: false);
      expect(gateway.calls, ['unregister']);
    });

    test('serveur en échec : désinscrit quand même', () async {
      server.failing = true;
      await service.closeSession(tellServer: true);
      expect(gateway.calls, ['unregister']);
    });

    test('reconnexion : réinscrit après la désinscription', () async {
      final closing = service.closeSession(tellServer: true);
      final opening = service.openSession();
      await Future.wait([closing, opening]);
      expect(gateway.calls, ['unregister', 'register']);
      expect(server.methods, ['DELETE', 'PUT']);
    });
  });

  test('déconnexion pendant l\'inscription : l\'appareil n\'est pas inscrit',
      () async {
    final gateway = FakePushGateway(current: PushStatus.granted)
      ..registerGate = Completer<String>();
    final (service, server) = makeService(gateway);
    await service.init(hasSession: true);
    final opening = service.openSession();
    await settle();
    expect(gateway.calls, ['register']);

    final closing = service.closeSession(tellServer: true);
    gateway.registerGate!.complete('fid-1');
    await Future.wait([opening, closing]);

    expect(server.methods, isNot(contains('PUT')));
    expect(gateway.calls, ['register', 'unregister']);
  });

  test('serveur en échec à l\'inscription : refresh réessaie', () async {
    final gateway = FakePushGateway(current: PushStatus.granted);
    final (service, server) = makeService(gateway);
    server.failing = true;
    await service.init(hasSession: true);
    await service.openSession();
    server.failing = false;
    await service.refresh();
    expect(server.methods, ['PUT', 'PUT']);
    expect(server.devices.keys, ['fid-1']);
  });

  test('désinscription ratée hors ligne : retentée au lancement sans session',
      () async {
    final gateway = FakePushGateway(current: PushStatus.granted)
      ..onUnregister = () async => throw Exception('hors ligne');
    final (service, server) = makeService(gateway);
    await service.init(hasSession: true);
    await service.openSession();
    await service.closeSession(tellServer: false);
    expect(gateway.calls, ['register', 'unregister']);

    gateway.onUnregister = null;
    final (relaunched, _) = makeService(gateway, server);
    await relaunched.init(hasSession: false);
    expect(gateway.calls, ['register', 'unregister', 'unregister']);

    // Réussie : on n'y revient plus.
    final (again, _) = makeService(gateway, server);
    await again.init(hasSession: false);
    expect(gateway.calls, hasLength(3));
  });

  test('Firebase indisponible à la déconnexion : le serveur est prévenu, '
      'la désinscription retentée', () async {
    final gateway = FakePushGateway(current: PushStatus.granted);
    final (service, server) = makeService(gateway);
    await service.init(hasSession: true);
    await service.openSession();
    expect(server.devices.keys, ['fid-1']);

    // Relance avec Firebase bloqué (bloqueur de pub, réseau filtré).
    gateway
      ..available = false
      ..calls.clear();
    final (blocked, _) = makeService(gateway, server);
    await blocked.init(hasSession: true);
    await blocked.openSession();
    await blocked.closeSession(tellServer: true);
    expect(server.methods, ['PUT', 'DELETE']);
    expect(server.devices, isEmpty);

    // Firebase revenu : l'appareil est enfin désinscrit.
    gateway
      ..available = true
      ..calls.clear();
    final (relaunched, _) = makeService(gateway, server);
    await relaunched.init(hasSession: false);
    expect(gateway.calls, ['unregister']);
  });

  test('Firebase muet : le serveur est prévenu avant la fin de session', () {
    fakeAsync((async) {
      final gateway = FakePushGateway(current: PushStatus.granted);
      final (service, server) = makeService(gateway);
      service.init(hasSession: true);
      service.openSession();
      async.elapse(const Duration(seconds: 1));
      expect(server.devices.keys, ['fid-1']);

      gateway.initHangs = true;
      final (blocked, _) = makeService(gateway, server);
      blocked.init(hasSession: true);
      blocked.openSession();
      async.elapse(const Duration(seconds: 1));
      var done = false;
      blocked.closeSession(tellServer: true).then((_) => done = true);
      async.elapse(const Duration(seconds: 3));
      expect(done, isTrue);
      expect(server.methods, ['PUT', 'DELETE']);
      expect(server.devices, isEmpty);
    });
  });

  test('Firebase muet : la file se libère au bout de 15 s', () {
    fakeAsync((async) {
      final gateway = FakePushGateway()..initHangs = true;
      final (service, _) = makeService(gateway);
      service.init(hasSession: true);
      var opened = false;
      service.openSession().then((_) => opened = true);
      async.elapse(const Duration(seconds: 15));
      expect(opened, isTrue);
      expect(service.status, PushStatus.unsupported);
    });
  });

  test('passerelle Firebase non prête : unregister() échoue au lieu de se taire',
      () async {
    await expectLater(FirebasePushGateway().unregister(), throwsStateError);
  });

  test('réseau muet : closeSession rend la main en 3 s au plus', () {
    fakeAsync((async) {
      final gateway = FakePushGateway(current: PushStatus.granted);
      final (service, server) = makeService(gateway);
      service.init(hasSession: true);
      service.openSession();
      async.elapse(const Duration(seconds: 1));
      expect(server.methods, ['PUT']);
      server.silent = true;
      gateway.onUnregister = () => Completer<void>().future;

      var done = false;
      service.closeSession(tellServer: true).then((_) => done = true);
      async.elapse(const Duration(seconds: 3));
      expect(done, isTrue);
    });
  });

  group('notifications touchées', () {
    test('appli lancée : tap mis en attente, rendu une seule fois', () async {
      final gateway = FakePushGateway();
      final (service, _) = makeService(gateway);
      await service.init(hasSession: true);
      var notified = 0;
      service.addListener(() => notified++);
      gateway.tapController
          .add({'type': 'message', 'roomName': 'a_b', 'senderId': 'a'});
      await settle();
      expect(notified, 1);
      final tap = service.takePendingTap()!;
      expect((tap.type, tap.roomName, tap.senderId), ('message', 'a_b', 'a'));
      expect(service.takePendingTap(), isNull);
    });

    test('lancement à froid', () async {
      final gateway = FakePushGateway()..launchTap = {'type': 'friend_request'};
      final (service, _) = makeService(gateway);
      await service.init(hasSession: true);
      expect(service.takePendingTap()?.type, 'friend_request');
    });

    test('données inconnues ou incomplètes ignorées', () async {
      final gateway = FakePushGateway();
      final (service, _) = makeService(gateway);
      await service.init(hasSession: true);
      for (final data in [
        <String, dynamic>{},
        {'type': 'promo'},
        {'type': 'message'},
        {'type': 'message', 'roomName': 3, 'senderId': 'a'},
      ]) {
        gateway.tapController.add(data);
      }
      await settle();
      expect(service.takePendingTap(), isNull);
    });
  });
}
