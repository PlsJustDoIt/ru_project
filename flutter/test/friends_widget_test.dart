import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/models/friend_request.dart';
import 'package:ru_project/models/user.dart';
import 'package:ru_project/providers/notification_provider.dart';
import 'package:ru_project/providers/user_provider.dart';
import 'package:ru_project/services/api_client.dart';
import 'package:ru_project/services/chat_connection.dart';
import 'package:ru_project/services/friend_service.dart';
import 'package:ru_project/services/secure_storage.dart';
import 'package:ru_project/services/user_service.dart';
import 'package:ru_project/widgets/friends_widget.dart';

import 'chat_connection_test.dart' show FakeChatSocket;

class _FakeFriends implements FriendService {
  List<Friend> friends = [];
  List<FriendRequest> requests = [];

  @override
  Future<List<Friend>> getFriends() async => [...friends];
  @override
  Future<Map<String, dynamic>> getFriendRequests() async =>
      {'friendRequests': [...requests], 'success': true};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements ApiClient {
  @override
  String getImageNetworkUrl(String avatarUrl) => 'http://test/avatar.png';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUsers implements UserService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFriends server;
  late FakeChatSocket socket;

  Future<void> show(WidgetTester tester) async {
    server = _FakeFriends();
    socket = FakeChatSocket();
    final connection = ChatConnection(
        tokenProvider: () async => 'tok', socketFactory: (_) => socket);
    await connection.connect();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(
            create: (_) => UserProvider(secureStorage: SecureStorage())
              ..setUser(User(
                  id: 'me', username: 'moi', status: 'absent', avatarUrl: ''))),
        ChangeNotifierProvider(create: (_) => NotificationProvider(connection)),
        Provider<FriendService>.value(value: server),
        Provider<ApiClient>.value(value: _FakeApi()),
        Provider<UserService>.value(value: _FakeUsers()),
      ],
      child: const MaterialApp(home: Scaffold(body: FriendsListSheet())),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('demande reçue pendant que la page est ouverte : cloche rouge',
      (tester) async {
    await show(tester);
    expect(find.byIcon(Icons.notifications_active), findsNothing);

    server.requests = [
      FriendRequest(
          requestId: 'r1',
          sender: {'username': 'alice'},
          status: 'pending',
          createdAt: ''),
    ];
    socket.fire('notify_friend', {'type': 'request', 'username': 'alice'});
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
  });

  testWidgets('demande acceptée pendant que la page est ouverte : ami affiché',
      (tester) async {
    await show(tester);
    expect(find.text('0 amis'), findsOneWidget);

    server.friends = [
      Friend(id: 'a', username: 'alice', status: 'absent', avatarUrl: ''),
    ];
    socket
        .fire('notify_friend', {'type': 'accepted', 'username': 'alice'});
    await tester.pumpAndSettle();
    tester.takeException(); // avatar : pas de réseau dans les tests
    expect(find.text('1 amis'), findsOneWidget);
    expect(find.text('alice'), findsOneWidget);
  });
}
