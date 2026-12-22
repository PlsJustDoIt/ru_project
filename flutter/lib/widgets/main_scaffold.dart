import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/models/user.dart';
import 'package:ru_project/navigation/app_navigation.dart';
import 'package:ru_project/providers/notification_provider.dart';
import 'package:ru_project/providers/restaurant_provider.dart';
import 'package:ru_project/providers/user_provider.dart';
import 'package:ru_project/services/chat_connection.dart';
import 'package:ru_project/services/chat_event.dart';
import 'package:ru_project/services/friend_service.dart';
import 'package:ru_project/services/logger.dart';
import 'package:ru_project/services/push/push_service.dart';
import 'package:ru_project/services/secure_storage.dart';
import 'package:ru_project/services/session_manager.dart';
import 'package:ru_project/widgets/bug_report_action.dart';
import 'package:ru_project/widgets/chat_ui.dart';
import 'package:ru_project/widgets/navigation/main_destinations.dart';
import 'package:ru_project/widgets/push_prompt.dart';
import 'package:ru_project/widgets/welcome/login.dart';
import 'package:ru_project/widgets/welcome/register.dart';
import 'package:ru_project/widgets/welcome/restaurant_picker.dart';

/// Libellé de l'onglet de messagerie (badge de non-lus, bandeau « Voir »).
const String kMessagesTabLabel = 'Messages';

/// Libellé de l'onglet des amis (bandeau « Voir » des demandes d'ami).
const String kFriendsTabLabel = 'Amis';

class MainScaffold extends StatefulWidget {
  const MainScaffold({super.key, this.destinations, this.chatOpener = openChat});

  /// Injectable pour les tests ; par défaut [kMainDestinations].
  final List<MainDestination>? destinations;

  /// Ouvre une conversation ; injectable pour les tests.
  final ChatOpener chatOpener;

  @override
  State<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends State<MainScaffold> {
  int _index = 0;
  StreamSubscription<MessageNotified>? _bannerSub;
  StreamSubscription<FriendNotified>? _friendBannerSub;
  PushService? _push;
  bool _guestBannerDismissed = false;

  /// Change pour recréer la page affichée, donc recharger ses données.
  int _pageVersion = 0;

  List<MainDestination> get _destinations =>
      widget.destinations ?? kMainDestinations;

  @override
  void initState() {
    super.initState();
    final notifications = context.read<NotificationProvider?>();
    _bannerSub = notifications?.banners.listen(_showMessageBanner);
    _friendBannerSub = notifications?.friendBanners.listen(_showFriendBanner);
    _push = context.read<PushService?>()?..addListener(_openPendingTap);
    // Appli lancée depuis une notification : le tap précède cet écran.
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingTap());
  }

  void _selectTab(String label) {
    final index = _destinations.indexWhere((d) => d.label == label);
    if (index != -1) setState(() => _index = index);
  }

  /// Ouvre l'écran visé par la notification touchée, s'il y en a une.
  Future<void> _openPendingTap() async {
    if (!mounted) return;
    final tap = _push?.takePendingTap();
    final userProvider = context.read<UserProvider?>();
    final user = userProvider?.user;
    // Invité ou déconnecté : la notification ne le concerne pas.
    if (tap == null || userProvider == null || user == null) return;

    if (tap.isMessage &&
        context.read<NotificationProvider?>()?.currentRoom == tap.roomName) {
      return;
    }
    // Le bandeau in-app annonce la même chose et masquerait la saisie.
    ScaffoldMessenger.of(context).clearSnackBars();
    final navigator = Navigator.of(context)..popUntil((route) => route.isFirst);
    _selectTab(tap.isMessage ? kMessagesTabLabel : kFriendsTabLabel);
    if (!tap.isMessage) {
      // L'onglet Amis est peut-être déjà affiché, avec des données périmées.
      setState(() => _pageVersion++);
      return;
    }

    final friend = await _findFriend(userProvider, tap.senderId!);
    // Notification d'un autre compte, ou ami retiré : on reste sur Messages.
    if (friend == null ||
        !mounted ||
        ChatConnection.privateRoomName(user.id, friend.id) != tap.roomName) {
      return;
    }
    // L'utilisateur a navigué pendant le chargement : ne pas l'interrompre.
    if (navigator.canPop()) return;
    await widget.chatOpener(
      context,
      roomName: tap.roomName!,
      title: friend.username,
      actualUser: user,
      friend: friend,
    );
  }

  /// Cherche l'ami, en rechargeant la liste s'il est trop récent pour y être.
  Future<Friend?> _findFriend(UserProvider userProvider, String id) async {
    Friend? known() =>
        userProvider.friends.where((friend) => friend.id == id).firstOrNull;
    if (known() != null) return known();
    try {
      final friends = await context.read<FriendService>().getFriends();
      if (!userProvider.isConnected) return null;
      userProvider.setFriends(friends);
    } catch (e) {
      logger.e('MainScaffold: amis non rechargés: $e');
    }
    return known();
  }

  void _showMessageBanner(MessageNotified event) {
    final sender = event.message.sender;
    _showBanner(
      event.roomName == 'Global'
          ? '$sender a écrit dans Global'
          : '$sender t\'a écrit',
      tabLabel: kMessagesTabLabel,
    );
  }

  void _showFriendBanner(FriendNotified event) {
    _showBanner(
      event.accepted
          ? '${event.username} et toi êtes amis'
          : '${event.username} veut t\'ajouter en ami',
      tabLabel: kFriendsTabLabel,
    );
  }

  /// Bandeau court ; « Voir » mène à l'onglet [tabLabel] si on n'y est pas.
  void _showBanner(String text, {required String tabLabel}) {
    if (!mounted) return;
    final tabIndex = _destinations.indexWhere((d) => d.label == tabLabel);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 3),
        action: tabIndex == -1 || tabIndex == _index
            ? null
            : SnackBarAction(
                label: 'Voir',
                onPressed: () {
                  if (mounted) setState(() => _index = tabIndex);
                },
              ),
      ));
  }

  String? get _guestRestaurantId =>
      context.read<RestaurantProvider>().restaurant?.restaurantId;

  void _openLogin() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LoginPage(guestRestaurantId: _guestRestaurantId),
      ),
    );
  }

  void _openRegister() {
    // Le RU déjà choisi en invité est repris : pas besoin de le resélectionner.
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RegisterWidget(initialRestaurantId: _guestRestaurantId),
      ),
    );
  }

  Future<void> _leaveGuestMode() async {
    await context.read<SessionManager>().leaveGuestMode();
    if (!mounted) return;
    goToWelcome(context: context);
  }

  void _changeGuestRestaurant() {
    final secureStorage = Provider.of<SecureStorage>(context, listen: false);
    final restaurantProvider =
        Provider.of<RestaurantProvider>(context, listen: false);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RestaurantPicker(
          title: 'Changer de RU',
          confirmLabel: 'Valider',
          initialRestaurantId: restaurantProvider.restaurant?.restaurantId,
          onSelected: (pickerContext, restaurant) async {
            await secureStorage.storeGuestRestaurantId(restaurant.restaurantId);
            await restaurantProvider.tryLoadRestaurant(restaurant.restaurantId);
            if (!pickerContext.mounted) return;
            Navigator.pop(pickerContext);
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _bannerSub?.cancel();
    _friendBannerSub?.cancel();
    _push?.removeListener(_openPendingTap);
    super.dispose();
  }

  Widget _guestMenu() {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.account_circle_outlined),
      tooltip: 'Compte',
      onSelected: (value) {
        switch (value) {
          case 'login':
            _openLogin();
          case 'register':
            _openRegister();
          case 'change_ru':
            _changeGuestRestaurant();
          case 'leave':
            _leaveGuestMode();
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'login', child: Text('Se connecter')),
        PopupMenuItem(value: 'register', child: Text('Créer un compte')),
        PopupMenuItem(value: 'change_ru', child: Text('Changer de RU')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'leave', child: Text('Quitter le mode invité')),
      ],
    );
  }

  /// Rappel discret des fonctions réservées aux comptes (masquable).
  Widget _guestBanner() {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Mode invité : crée un compte pour le chat et retrouver tes amis au RU.',
                style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer),
              ),
            ),
            TextButton(
              onPressed: _openRegister,
              child: const Text('Créer'),
            ),
            IconButton(
              tooltip: 'Masquer',
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => _guestBannerDismissed = true),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final destinations = _destinations;
    if (_index >= destinations.length) _index = 0;
    final current = destinations[_index];
    final totalUnread =
        context.watch<NotificationProvider?>()?.totalUnread ?? 0;
    final isGuest = context.watch<UserProvider?>()?.isGuest ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(current.label),
        actions: [
          if (isGuest) _guestMenu(),
          const BugReportButton(),
        ],
      ),
      body: Column(
        children: [
          if (isGuest && !_guestBannerDismissed) _guestBanner(),
          if (!isGuest) const PushPrompt(),
          Expanded(
            child: KeyedSubtree(
              key: ValueKey(_pageVersion),
              child: current.builder(context),
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final d in destinations)
            NavigationDestination(
              icon: d.label == kMessagesTabLabel && totalUnread > 0
                  ? Badge(
                      label: Text('$totalUnread'),
                      child: Icon(d.icon),
                    )
                  : Icon(d.icon),
              label: d.label,
            ),
        ],
      ),
    );
  }
}
