import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/models/color.dart';
import 'package:ru_project/models/menu.dart';
import 'package:intl/intl.dart';
import 'package:ru_project/providers/restaurant_provider.dart';
import 'package:ru_project/providers/user_provider.dart';
import 'package:ru_project/services/restaurant_service.dart';
import 'package:ru_project/services/socket_service.dart';
import 'package:ru_project/services/user_service.dart';
import 'package:ru_project/widgets/welcome/register.dart';

class MenuWidget extends StatefulWidget {
  const MenuWidget({super.key});
  @override
  State<MenuWidget> createState() => _MenuWidgetState();
}

/// Icône associée à une catégorie de plats. Les titres sont libres selon le
/// resto (inventaire du flux CROUS : Entrées, Plats du jour, Garnitures,
/// Sandwichs, Desserts, MENU CONSEIL, cafétéria, étages/salles...) : on
/// raisonne par mots-clés insensibles à la casse.
IconData _categoryIcon(String category) {
  final c = category.toLowerCase();
  if (c.contains('menu conseil')) return Icons.star_outline;
  if (c.startsWith('soir')) return Icons.nights_stay_outlined;
  if (c.contains('entrée')) return Icons.egg_alt_outlined;
  if (c.contains('pizza')) return Icons.local_pizza_outlined;
  if (c.contains('grill')) return Icons.outdoor_grill_outlined;
  if (c.contains('végét')) return Icons.eco_outlined; // végétalien / végétarien
  if (c.contains('sandwich')) return Icons.lunch_dining_outlined;
  if (c.contains('dessert') || c.contains('laitage') || c.contains('fromage')) {
    return Icons.icecream_outlined;
  }
  if (c.contains('garniture') || c.contains('accompagnement')) {
    return Icons.rice_bowl_outlined;
  }
  if (c.contains('emporter')) return Icons.shopping_bag_outlined;
  if (c.contains('caf')) return Icons.local_cafe_outlined; // cafétéria / Caf*
  if (c.contains('traditionnelle') || c.contains('chaîne') || c.contains('chaine')) {
    return Icons.restaurant_menu;
  }
  if (c.contains('plat')) return Icons.restaurant; // plats du jour/principaux/du soir...
  if (c.contains('italien')) return Icons.local_dining_outlined;
  if (c.contains('étage') || c.contains('salle') || c.contains('self') || c.contains('arsenal')) {
    return Icons.place_outlined;
  }
  return Icons.restaurant_menu;
}

String _formatFullDate(String dateString) {
  final date = DateTime.parse(dateString);
  return DateFormat('EEEE d MMMM y', 'fr_FR').format(date);
}

String _formatChip(String dateString) {
  final date = DateTime.parse(dateString);
  final label = DateFormat('EEE d', 'fr_FR').format(date);
  return label[0].toUpperCase() + label.substring(1);
}

class _MenuWidgetState extends State<MenuWidget>
    with AutomaticKeepAliveClientMixin {
  List<Menu> _menus = [];
  /// Vrai si le backend a répondu 404 : le restaurant ne publie pas de menu
  /// (cafétés, foodtrucks...) — distinct d'une fermeture ponctuelle.
  bool _restoSansMenu = false;
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _joining = false;
  bool _loading = true;
  /// Id CROUS du restaurant pour lequel les menus affichés ont été chargés
  String? _loadedForRestaurantId;
  late final RestaurantService restaurantService;
  late final UserService userService;
  late final SocketService socketService;
  late final RestaurantProvider restaurantProvider;

  @override
  void initState() {
    super.initState();
    restaurantService = Provider.of<RestaurantService>(context, listen: false);
    userService = Provider.of<UserService>(context, listen: false);
    socketService = Provider.of<SocketService>(context, listen: false);
    restaurantProvider = Provider.of<RestaurantProvider>(context, listen: false);
    // Recharge les menus si l'utilisateur change de RU (réglages, invité...)
    restaurantProvider.addListener(_onRestaurantChanged);
    _loadMenus();
  }

  void _onRestaurantChanged() {
    final currentId = restaurantProvider.restaurant?.restaurantId;
    if (currentId != _loadedForRestaurantId) {
      _loadMenus();
    }
  }

  @override
  void dispose() {
    restaurantProvider.removeListener(_onRestaurantChanged);
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadMenus() async {
    // Le provider porte l'id officiel CROUS du RU sélectionné
    final crousId = restaurantProvider.restaurant?.restaurantId;
    final restaurantChanged = crousId != _loadedForRestaurantId;
    _loadedForRestaurantId = crousId;
    if (restaurantChanged && !_loading && mounted) {
      // Changement de RU : on n'affiche pas les menus de l'ancien pendant
      // le chargement, et on revient au premier jour.
      setState(() => _loading = true);
    }
    final menus =
        await restaurantService.getMenus(restaurantId: crousId);
    // Un autre changement de RU a eu lieu entre-temps : réponse obsolète.
    if (!mounted || crousId != _loadedForRestaurantId) return;
    setState(() {
      _menus = menus ?? [];
      _restoSansMenu = menus == null;
      _loading = false;
      if (restaurantChanged) _currentPage = 0;
    });
    if (restaurantChanged && _pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
  }

  void _selectDay(int index) {
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_restoSansMenu) {
      return _noMenuPublishedView();
    }
    if (_menus.isEmpty) {
      return _noMenuView();
    }
    return Column(
      children: [
        if (restaurantProvider.restaurant?.name != null)
          _restaurantHeader(restaurantProvider.restaurant!.name),
        _dayStrip(),
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: _menus.length,
            onPageChanged: (i) => setState(() => _currentPage = i),
            itemBuilder: (context, index) => _dayView(_menus[index]),
          ),
        ),
        context.watch<UserProvider>().isGuest
            ? _guestSignupBar()
            : _eatHereBar(),
      ],
    );
  }

  /// Rappel du RU sélectionné : les menus suivent le choix fait dans
  /// les réglages / à l'inscription.
  Widget _restaurantHeader(String name) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.location_on_outlined,
              size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(name,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  /// Accroche sociale : relie le menu au statut « au ru » et au chat Global.
  Widget _eatHereBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            icon: _joining
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.restaurant),
            label: const Text('On y mange ?'),
            onPressed: _joining ? null : _onEatHere,
          ),
        ),
      ),
    );
  }

  /// Invité : à la place de « On y mange ? » (qui nécessite un compte), on
  /// propose de créer un compte en gardant le RU déjà choisi.
  Widget _guestSignupBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Crée un compte pour prévenir tes amis'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RegisterWidget(
                  initialRestaurantId:
                      restaurantProvider.restaurant?.restaurantId,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _onEatHere() async {
    final userProvider = Provider.of<UserProvider>(context, listen: false);
    final user = userProvider.user;
    if (user == null) return;

    setState(() => _joining = true);
    try {
      final result = await userService.updateStatus('au ru');
      if (result['success'] == true) {
        user.status = 'au ru';
        userProvider.setUser(user);
        // On précise LEQUEL RU : les amis peuvent être répartis sur
        // plusieurs restaurants du flux CROUS.
        final restoName = restaurantProvider.restaurant?.name;
        await socketService.sendMessageToRoom(
            'Global',
            '${user.username} mange ${restoName != null ? 'à $restoName' : 'au RU'} aujourd\'hui 🍽️');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Statut « au ru » — Global prévenu')),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Échec de la mise à jour du statut')),
        );
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  /// Aucun menu disponible (RU fermé / pas de données) — pas de spinner.
  Widget _noMenuView() {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.no_meals,
                size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Pas de menu',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Le RU est probablement fermé. Reviens un autre jour !',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            // Une coupure réseau donne aussi une liste vide : on laisse
            // l'utilisateur réessayer sans redémarrer l'appli.
            TextButton.icon(
              onPressed: () {
                setState(() => _loading = true);
                _loadMenus();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Actualiser'),
            ),
          ],
        ),
      ),
    );
  }

  /// Ce restaurant n'expose aucun menu dans le flux CROUS (cafétéria,
  /// foodtruck...) : ce n'est pas une fermeture temporaire.
  Widget _noMenuPublishedView() {
    final theme = Theme.of(context);
    final name = restaurantProvider.restaurant?.name;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined,
                size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Aucun menu publié',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              name != null
                  ? '$name ne publie pas de menu sur le flux CROUS.'
                  : 'Ce restaurant ne publie pas de menu sur le flux CROUS.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  /// Bandeau de jours cliquables, jour sélectionné mis en avant.
  Widget _dayStrip() {
    final theme = Theme.of(context);
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        itemCount: _menus.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final selected = index == _currentPage;
          return ChoiceChip(
            label: Text(_formatChip(_menus[index].date)),
            selected: selected,
            onSelected: (_) => _selectDay(index),
            labelStyle: TextStyle(
              color: selected ? Colors.white : theme.colorScheme.onSurface,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
            selectedColor: theme.colorScheme.primary,
            showCheckmark: false,
          );
        },
      ),
    );
  }

  /// Vue détaillée d'un jour : grande vue « Pas de menu » si fermé,
  /// sinon toutes les catégories en cartes, lisibles d'un coup.
  Widget _dayView(Menu menu) {
    final theme = Theme.of(context);
    if (menu.isClosed()) {
      return _noMenuView();
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Déjeuner — ${_formatFullDate(menu.date)}',
            style: theme.textTheme.titleMedium,
          ),
        ),
        ..._categoryCards(menu.plats),
      ],
    );
  }

  Widget _closedCard(String message) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        leading: Icon(Icons.no_meals, color: theme.colorScheme.primary),
        title: const Text('Fermé'),
        subtitle: Text(message),
      ),
    );
  }

  List<Widget> _categoryCards(Map<String, dynamic>? plats) {
    if (plats == null) {
      return [_closedCard('Menu non communiqué')];
    }

    final cards = <Widget>[];
    plats.forEach((category, value) {
      final items = _plats(value);
      if (items.isEmpty) return; // catégorie vide / non communiquée
      cards.add(_categoryCard(category, items));
    });

    if (cards.isEmpty) {
      return [_closedCard('Menu non communiqué')];
    }
    return cards;
  }

  /// Normalise la valeur d'une catégorie (String ou List) en liste de plats,
  /// en écartant les « menu non communiqué ».
  List<String> _plats(dynamic value) {
    if (value == null || value == 'menu non communiqué') return [];
    if (value is String) return [value];
    if (value is List) {
      return value
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty && e != 'menu non communiqué')
          .toList();
    }
    return [];
  }

  Widget _categoryCard(String category, List<String> items) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_categoryIcon(category),
                    color: theme.colorScheme.primary, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(category,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final plat in items)
              Padding(
                padding: const EdgeInsets.only(left: 32, top: 2),
                child: Text('• $plat', style: theme.textTheme.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}
