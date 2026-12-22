import 'package:flutter_test/flutter_test.dart';
import 'package:ru_project/models/user.dart';
import 'package:ru_project/providers/notification_provider.dart';
import 'package:ru_project/providers/restaurant_provider.dart';
import 'package:ru_project/providers/user_provider.dart';
import 'package:ru_project/services/auth_service.dart';
import 'package:ru_project/services/chat_connection.dart';
import 'package:ru_project/services/friend_service.dart';
import 'package:ru_project/services/push/push_service.dart';
import 'package:ru_project/services/secure_storage.dart';
import 'package:ru_project/services/session_manager.dart';

/// Journal commun : c'est l'ordre des appels qui compte ici.
final List<String> log = [];

class _FakeAuth implements AuthService {
  @override
  Future<bool> logout() async {
    log.add('auth.logout');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorage implements SecureStorage {
  @override
  Future<void> clearTokens() async => log.add('clearTokens');
  @override
  Future<void> clearGuestRestaurantId() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFriends implements FriendService {
  @override
  Future<List<Friend>> getFriends() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRestaurants implements RestaurantProvider {
  @override
  Future<void> tryLoadRestaurant(String? id) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePush implements PushService {
  @override
  Future<void> openSession() async => log.add('push.open');
  @override
  Future<void> closeSession({required bool tellServer}) async =>
      log.add('push.close($tellServer)');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SessionManager manager;

  setUp(() {
    log.clear();
    final storage = _FakeStorage();
    final connection = ChatConnection(tokenProvider: () async => null);
    manager = SessionManager(
      authService: _FakeAuth(),
      secureStorage: storage,
      userProvider: UserProvider(secureStorage: storage),
      chatConnection: connection,
      notificationProvider: NotificationProvider(connection),
      friendService: _FakeFriends(),
      restaurantProvider: _FakeRestaurants(),
      pushService: _FakePush(),
    );
  });

  test('connexion : inscrit l\'appareil', () async {
    await manager.openSession(
        User(id: 'u', username: 'alice', status: 'absent', avatarUrl: ''));
    expect(log, ['push.open']);
  });

  test('déconnexion : retire l\'appareil tant que la session est valide',
      () async {
    await manager.logout();
    expect(log,
        ['push.close(true)', 'auth.logout', 'clearTokens', 'push.close(false)']);
  });

  test('session expirée : désinscrit sans appeler le serveur', () async {
    await manager.clearLocalSession();
    expect(log, ['clearTokens', 'push.close(false)']);
  });
}
