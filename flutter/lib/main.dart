import 'dart:async';

import 'package:feedback/feedback.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/config.dart';
import 'package:ru_project/navigation/app_navigation.dart';
import 'package:ru_project/providers/notification_provider.dart';
import 'package:ru_project/providers/restaurant_provider.dart';
import 'package:ru_project/providers/user_provider.dart';
import 'package:ru_project/services/api_client.dart';
import 'package:ru_project/services/auth_service.dart';
import 'package:ru_project/services/chat_connection.dart';
import 'package:ru_project/services/feedback_service.dart';
import 'package:ru_project/services/menu_home_widget.dart';
import 'package:ru_project/services/friend_service.dart';
import 'package:ru_project/services/ginko_service.dart';
import 'package:ru_project/services/logger.dart';
import 'package:ru_project/services/push/firebase_push_gateway.dart';
import 'package:ru_project/services/push/push_service.dart';
import 'package:ru_project/services/restaurant_service.dart';
import 'package:ru_project/services/secure_storage.dart';
import 'package:ru_project/services/session_manager.dart';
import 'package:ru_project/services/socket_service.dart';
import 'package:ru_project/services/user_service.dart';
import 'package:ru_project/theme/app_theme.dart';
import 'package:ru_project/widgets/main_scaffold.dart';
import 'package:ru_project/widgets/navigation/main_destinations.dart';
import 'package:ru_project/widgets/welcome/welcome.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Config.init();

  // Instanciation manuelle
  final secureStorage = SecureStorage();
  final userProvider = UserProvider(secureStorage: secureStorage);

  final apiClient = ApiClient(secureStorage: secureStorage);

  final userService = UserService(dio: apiClient.dio);
  final friendService = FriendService(dio: apiClient.dio);
  final authService = AuthService(
      dio: apiClient.dio,
      secureStorage: secureStorage,
      userService: userService);
  final restaurantService = RestaurantService(dio: apiClient.dio);
  final socketService = SocketService(dio: apiClient.dio);
  final chatConnection = ChatConnection(
    tokenProvider: secureStorage.getAccessToken,
    // Token expiré à la (re)connexion de la socket : on le rafraîchit.
    tokenRefresher: apiClient.refreshToken,
  );
  final notificationProvider = NotificationProvider(
    chatConnection,
    currentUserId: () => userProvider.user?.id,
    currentUsername: () => userProvider.user?.username,
  );
  // Nouvel ami : sa conversation doit apparaître dans Messages sans attendre
  // un rafraîchissement manuel.
  chatConnection.friendEvents.where((event) => event.accepted).listen((_) async {
    try {
      final friends = await friendService.getFriends();
      if (userProvider.isConnected) userProvider.setFriends(friends);
    } catch (e) {
      logger.e('main: amis non rafraîchis: $e');
    }
  });
  final ginkoService = GinkoService(dio: apiClient.dio);
  final feedbackService = FeedbackService(dio: apiClient.dio);

  final restaurantProvider = RestaurantProvider(restaurantService);

  final pushService =
      PushService(dio: apiClient.dio, gateway: createPushGateway());

  final sessionManager = SessionManager(
    authService: authService,
    secureStorage: secureStorage,
    userProvider: userProvider,
    chatConnection: chatConnection,
    notificationProvider: notificationProvider,
    friendService: friendService,
    restaurantProvider: restaurantProvider,
    pushService: pushService,
  );

  // Refresh token refusé par le serveur : on ferme la session proprement
  // (tokens, socket, non-lus) et on revient à l'accueil.
  apiClient.onSessionExpired = () async {
    final wasConnected = userProvider.isConnected;
    await sessionManager.clearLocalSession();
    // Au démarrage (restauration de session), l'accueil s'affiche de lui-même.
    if (!wasConnected) return;
    goToWelcome();
    final messengerContext = navigatorKey.currentContext;
    if (messengerContext != null && messengerContext.mounted) {
      ScaffoldMessenger.of(messengerContext).showSnackBar(
        const SnackBar(
            content: Text('Ta session a expiré, reconnecte-toi.')),
      );
    }
  };

  // Initialisation de l'état utilisateur
  await userProvider.init(userService, friendService, restaurantProvider);

  if (userProvider.isConnected) {
    await chatConnection.connect();
  }

  // Notifications push : non attendu, Firebase ne doit pas retarder l'appli.
  // Un serveur en panne au lancement ne doit pas désinscrire l'appareil.
  unawaited(
      pushService.init(hasSession: await userProvider.hasStoredSession()));
  if (userProvider.isConnected) unawaited(pushService.openSession());

  // Widget Android « Menu du RU » : suit le RU sélectionné (non bloquant)
  MenuHomeWidget.attach(restaurantProvider, restaurantService);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<UserProvider>.value(value: userProvider),
        Provider<AuthService>.value(value: authService),
        Provider<UserService>.value(value: userService),
        Provider<FriendService>.value(value: friendService),
        Provider<RestaurantService>.value(value: restaurantService),
        Provider<SocketService>.value(value: socketService),
        ChangeNotifierProvider<ChatConnection>.value(value: chatConnection),
        ChangeNotifierProvider<NotificationProvider>.value(
            value: notificationProvider),
        ChangeNotifierProvider<PushService>.value(value: pushService),
        Provider<GinkoService>.value(value: ginkoService),
        Provider<FeedbackService>.value(value: feedbackService),
        Provider<SecureStorage>.value(value: secureStorage),
        Provider<ApiClient>.value(value: apiClient),
        Provider<SessionManager>.value(value: sessionManager),
        ChangeNotifierProvider<RestaurantProvider>.value(
            value: restaurantProvider),
      ],
      child: BetterFeedback(
        theme: FeedbackThemeData(
          feedbackSheetColor: Colors.white,
          background: Colors.green,
          drawColors: [
            Colors.red,
            Colors.green,
            Colors.blue,
            Colors.yellow,
          ],
        ),
        localizationsDelegates: [
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalFeedbackLocalizationsDelegate(),
        ],
        localeOverride: const Locale('fr', 'FR'),
        child: const MyApp(),
      ),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    UserProvider userProvider =
        Provider.of<UserProvider>(context, listen: false);

    return MaterialApp(
      navigatorKey: navigatorKey,
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: [
        const Locale('fr', 'FR'),
      ],
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.light,
      theme: buildAppTheme(),
      home: userProvider.isConnected
          ? const MainScaffold()
          : userProvider.isGuest
              ? MainScaffold(destinations: kGuestDestinations)
              : const WelcomeWidget(),
    );
  }
}
