import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/models/user.dart';
import 'package:ru_project/providers/notification_provider.dart';
import 'package:ru_project/providers/user_provider.dart';
import 'package:ru_project/services/api_client.dart';
import 'package:ru_project/services/chat_connection.dart';
import 'package:ru_project/services/friend_service.dart';
import 'package:ru_project/services/push/push_gateway.dart';
import 'package:ru_project/services/push/push_service.dart';
import 'package:ru_project/services/secure_storage.dart';
import 'package:ru_project/services/socket_service.dart';
import 'package:ru_project/widgets/chat_ui.dart';
import 'package:ru_project/widgets/main_scaffold.dart';
import 'package:ru_project/widgets/navigation/main_destinations.dart';
import 'package:ru_project/widgets/push_prompt.dart';
import 'package:ru_project/widgets/push_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_connection_test.dart' show FakeChatSocket;
import 'push_service_test.dart' show FakePushGateway, FakeServer, makeService;

class _FakeFriends implements FriendService {
  List<Friend> serverFriends = [];
  bool failing = false;
  int calls = 0;

  @override
  Future<List<Friend>> getFriends() async {
    calls++;
    if (failing) throw Exception('hors ligne');
    return serverFriends;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSocketService implements SocketService {
  @override
  Future<MessagePage?> getMessagesFromRoom(String roomName,
          {DateTime? before}) async =>
      null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Friend friend(String id) =>
    Friend(id: id, username: 'ami-$id', status: 'absent', avatarUrl: '');

Map<String, dynamic> messageTap(String senderId) => {
      'type': 'message',
      'roomName': ChatConnection.privateRoomName('me', senderId),
      'senderId': senderId,
    };

/// Appli connectée : 3 onglets et des conversations factices.
class Harness {
  Harness({FakePushGateway? gateway, this.guest = false})
      : gateway = gateway ?? FakePushGateway(current: PushStatus.granted);

  final FakePushGateway gateway;
  final bool guest;
  final navigatorKey = GlobalKey<NavigatorState>();
  final friends = _FakeFriends();
  final userProvider = UserProvider(secureStorage: SecureStorage());
  late final PushService push;
  late final FakeServer server;
  late final NotificationProvider notifications;

  Future<void> start(WidgetTester tester) async {
    final made = makeService(gateway);
    push = made.$1;
    server = made.$2;
    if (guest) {
      userProvider.enterGuestMode();
    } else {
      userProvider
        ..setUser(
            User(id: 'me', username: 'moi', status: 'absent', avatarUrl: ''))
        ..setFriends([friend('bob')]);
    }
    final connection = ChatConnection(
      tokenProvider: () async => 'tok',
      socketFactory: (_) => FakeChatSocket(),
    );
    notifications = NotificationProvider(connection);
    await tester.runAsync(() async {
      await push.init(hasSession: !guest);
      if (!guest) await push.openSession();
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<UserProvider>.value(value: userProvider),
          ChangeNotifierProvider<NotificationProvider>.value(
              value: notifications),
          ChangeNotifierProvider<PushService>.value(value: push),
          Provider<FriendService>.value(value: friends),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          home: MainScaffold(
            chatOpener: _openFakeChat,
            destinations: [
              for (final label in ['Carte', kMessagesTabLabel, kFriendsTabLabel])
                MainDestination(
                  label: label,
                  icon: Icons.circle,
                  builder: (_) => Text('PAGE $label'),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> _openFakeChat(BuildContext context,
      {required String roomName,
      required String title,
      required User actualUser,
      Friend? friend}) {
    notifications.setCurrentRoom(roomName);
    return Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => Scaffold(body: Text('CHAT $title'))));
  }

  Future<void> tap(WidgetTester tester, Map<String, dynamic> data) async {
    // Le service écoute dans la zone réelle (voir runAsync dans start).
    await tester.runAsync(() async {
      gateway.tapController.add(data);
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pumpAndSettle();
    // Laisse finir ce que le tap a lancé dans la zone réelle.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ouverture d\'une notification', () {
    testWidgets('message, appli lancée : la conversation s\'ouvre',
        (tester) async {
      final app = Harness();
      await app.start(tester);
      await app.tap(tester, messageTap('bob'));
      expect(find.text('CHAT ami-bob'), findsOneWidget);
      expect(app.friends.calls, 0);

      app.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('PAGE Messages'), findsOneWidget);
    });

    testWidgets('message, lancement à froid', (tester) async {
      final app = Harness(
          gateway: FakePushGateway(current: PushStatus.granted)
            ..launchTap = messageTap('bob'));
      await app.start(tester);
      expect(find.text('CHAT ami-bob'), findsOneWidget);
    });

    testWidgets('demande d\'ami, onglet Amis déjà affiché : page rechargée',
        (tester) async {
      final app = Harness();
      await app.start(tester);
      await tester.tap(find.text(kFriendsTabLabel));
      await tester.pumpAndSettle();
      final before = tester.element(find.text('PAGE Amis'));
      await app.tap(tester, {'type': 'friend_request'});
      expect(tester.element(find.text('PAGE Amis')), isNot(same(before)));
    });

    testWidgets('le bandeau in-app disparaît à l\'ouverture', (tester) async {
      final app = Harness();
      await app.start(tester);
      ScaffoldMessenger.of(tester.element(find.text('PAGE Carte')))
          .showSnackBar(const SnackBar(
              content: Text('BANDEAU'), duration: Duration(minutes: 1)));
      await tester.pumpAndSettle();
      expect(find.text('BANDEAU'), findsOneWidget);
      await app.tap(tester, messageTap('bob'));
      expect(find.text('CHAT ami-bob'), findsOneWidget);
      expect(find.text('BANDEAU'), findsNothing);
    });

    testWidgets('conversation déjà affichée : rien n\'est empilé',
        (tester) async {
      final app = Harness();
      await app.start(tester);
      await app.tap(tester, messageTap('bob'));
      await app.tap(tester, messageTap('bob'));
      app.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('CHAT ami-bob'), findsNothing);
      expect(find.text('PAGE Messages'), findsOneWidget);
    });

    testWidgets('page empilée : retour à la racine avant d\'ouvrir',
        (tester) async {
      final app = Harness();
      await app.start(tester);
      app.navigatorKey.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('RÉGLAGES'))));
      await tester.pumpAndSettle();
      await app.tap(tester, messageTap('bob'));
      expect(find.text('CHAT ami-bob'), findsOneWidget);
      app.navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('RÉGLAGES'), findsNothing);
      expect(find.text('PAGE Messages'), findsOneWidget);
    });

    testWidgets('ami tout récent : la liste est rechargée', (tester) async {
      final app = Harness();
      app.friends.serverFriends = [friend('bob'), friend('carol')];
      await app.start(tester);
      await app.tap(tester, messageTap('carol'));
      expect(find.text('CHAT ami-carol'), findsOneWidget);
      expect(app.userProvider.friends, hasLength(2));
    });

    testWidgets('expéditeur introuvable ou hors ligne : onglet Messages',
        (tester) async {
      final app = Harness();
      await app.start(tester);
      app.friends.serverFriends = [friend('bob')];
      await app.tap(tester, messageTap('inconnu'));
      expect(find.text('PAGE Messages'), findsOneWidget);
      expect(app.userProvider.friends, hasLength(1));

      app.friends.failing = true;
      await tester.tap(find.text('Carte'));
      await tester.pumpAndSettle();
      await app.tap(tester, messageTap('inconnu'));
      expect(find.text('PAGE Messages'), findsOneWidget);
    });

    testWidgets('demande d\'ami : onglet Amis', (tester) async {
      final app = Harness();
      await app.start(tester);
      await app.tap(tester, {'type': 'friend_request'});
      expect(find.text('PAGE Amis'), findsOneWidget);
    });

    testWidgets('invité : ignoré', (tester) async {
      final app = Harness(guest: true);
      await app.start(tester);
      await app.tap(tester, messageTap('bob'));
      expect(find.text('PAGE Carte'), findsOneWidget);
      expect(app.push.takePendingTap(), isNull);
    });
  });

  testWidgets('passer d\'une conversation à l\'autre garde la bonne room',
      (tester) async {
    final connection = ChatConnection(
      tokenProvider: () async => 'tok',
      socketFactory: (_) => FakeChatSocket(),
    );
    final notifications = NotificationProvider(connection);
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ChatConnection>.value(value: connection),
          ChangeNotifierProvider<NotificationProvider>.value(
              value: notifications),
          Provider<SocketService>.value(value: _FakeSocketService()),
          Provider<ApiClient>.value(
              value: ApiClient(secureStorage: SecureStorage())),
        ],
        child: MaterialApp(
            navigatorKey: navigatorKey, home: const Scaffold(body: SizedBox())),
      ),
    );
    final me = User(id: 'me', username: 'moi', status: 'absent', avatarUrl: '');
    void open(String id) => openChat(navigatorKey.currentContext!,
        roomName: ChatConnection.privateRoomName('me', id),
        title: id,
        actualUser: me,
        friend: friend(id));

    open('bob');
    await tester.pump(const Duration(seconds: 1));
    navigatorKey.currentState!.popUntil((route) => route.isFirst);
    open('carol');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(notifications.currentRoom,
        ChatConnection.privateRoomName('me', 'carol'));
  });

  group('bandeau web', () {
    FakePushGateway web(PushStatus status) => FakePushGateway(
        platform: 'web', needsUserGesture: true, current: status);

    testWidgets('« Activer » demande et fait disparaître', (tester) async {
      final app = Harness(gateway: web(PushStatus.notAsked));
      await app.start(tester);
      expect(find.text('Être prévenu des messages, même appli fermée ?'),
          findsOneWidget);
      await tester.tap(find.text('Activer'));
      await tester.pumpAndSettle();
      expect(app.gateway.calls, contains('requestPermission'));
      expect(find.byType(TextButton), findsNothing);
    });

    testWidgets('« Masquer »', (tester) async {
      final app = Harness(gateway: web(PushStatus.notAsked));
      await app.start(tester);
      await tester.tap(find.byTooltip('Masquer'));
      await tester.pumpAndSettle();
      expect(find.text('Activer'), findsNothing);
    });

    testWidgets('iPhone : explique, sans « Activer »', (tester) async {
      final app = Harness(gateway: web(PushStatus.needsHomeScreen));
      await app.start(tester);
      expect(find.text(kPushHomeScreenHelp), findsOneWidget);
      expect(find.text('Activer'), findsNothing);
    });

    testWidgets('absent si déjà activé', (tester) async {
      final app = Harness(gateway: web(PushStatus.granted));
      await app.start(tester);
      expect(find.byTooltip('Masquer'), findsNothing);
    });
  });

  group('réglages', () {
    Future<FakeServer> pumpSettings(
        WidgetTester tester, FakePushGateway gateway) async {
      final (push, server) = makeService(gateway);
      await tester.runAsync(() async {
        await push.init(hasSession: true);
        await push.openSession();
      });
      await tester.pumpWidget(
        ChangeNotifierProvider<PushService>.value(
          value: push,
          child: const MaterialApp(
              home: Scaffold(
                  body: SingleChildScrollView(child: PushSettingsSection()))),
        ),
      );
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets('activées : deux interrupteurs qui enregistrent',
        (tester) async {
      final server = await pumpSettings(
          tester, FakePushGateway(current: PushStatus.granted));
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(2));
      await tester.tap(find.text('Messages privés'));
      await tester.pumpAndSettle();
      expect(server.devices['fid-1'], {'messages': false, 'friends': true});
      await tester.tap(find.text('Demandes d\'ami'));
      await tester.pumpAndSettle();
      expect(server.devices['fid-1'], {'messages': false, 'friends': false});
    });

    testWidgets('échec : interrupteur rétabli et message', (tester) async {
      final server = await pumpSettings(
          tester, FakePushGateway(current: PushStatus.granted));
      server.failing = true;
      await tester.tap(find.text('Messages privés'));
      await tester.pumpAndSettle();
      expect(find.text('Échec de la mise à jour'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    });

    testWidgets('pas encore demandées (web) : bouton « Activer »',
        (tester) async {
      await pumpSettings(tester,
          FakePushGateway(platform: 'web', needsUserGesture: true));
      await tester.tap(find.text('Activer'));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNWidgets(2));
    });

    for (final (status, text) in [
      (
        PushStatus.denied,
        'Les notifications sont bloquées. Autorise-les dans les réglages de '
            'ton téléphone ou de ton navigateur.'
      ),
      (PushStatus.needsHomeScreen, kPushHomeScreenHelp),
      (
        PushStatus.unsupported,
        'Les notifications ne sont pas disponibles sur cet appareil.'
      ),
    ]) {
      testWidgets('$status : phrase explicative', (tester) async {
        await pumpSettings(tester, FakePushGateway(current: status));
        expect(find.text(text), findsOneWidget);
        expect(find.byType(Switch), findsNothing);
      });
    }
  });
}
