import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' show TileProvider;
import 'package:latlong2/latlong.dart';
import 'package:ru_project/models/color.dart';
import 'package:ru_project/models/restaurant.dart';
import 'package:ru_project/services/location_service.dart';
import 'package:ru_project/widgets/restaurant_selector/restaurant_card.dart';
import 'package:ru_project/widgets/restaurant_selector/restaurant_map.dart';

/// Choix d'un restaurant sur une carte ou dans une liste, avec recherche.
/// Utilisé par l'inscription, le mode invité et les réglages.
class RestaurantSelector extends StatefulWidget {
  const RestaurantSelector({
    super.key,
    required this.restaurants,
    required this.confirmLabel,
    required this.onConfirm,
    this.initialId,
    this.locationService = const LocationService(),
    this.tileProvider,
  });

  final List<RestaurantPartial> restaurants;
  final String confirmLabel;

  /// Appelé avec le restaurant choisi ; le bouton est bloqué pendant l'attente.
  final Future<void> Function(RestaurantPartial restaurant) onConfirm;

  /// Identifiant CROUS du restaurant déjà choisi, s'il y en a un.
  final String? initialId;
  final LocationService locationService;
  final TileProvider? tileProvider;

  @override
  State<RestaurantSelector> createState() => _RestaurantSelectorState();
}

class _RestaurantSelectorState extends State<RestaurantSelector> {
  /// Résultats de la recherche. Nouvelle instance à chaque recherche : c'est ce
  /// qui déclenche le recadrage de la carte.
  late List<RestaurantPartial> _results = widget.restaurants;
  late RestaurantPartial? _selected = widget.restaurants
      .where((r) => r.restaurantId == widget.initialId)
      .firstOrNull;

  /// Serveur pas encore resynchronisé : sans aucune position, pas de carte.
  late final bool _hasMap = widget.restaurants.any((r) => r.position != null);
  late bool _showList = !_hasMap;
  LatLng? _userPosition;
  bool _locating = false;
  bool _submitting = false;

  void _search(String query) {
    setState(() {
      _results = widget.restaurants.where((r) => r.matches(query)).toList();
      if (!_results.contains(_selected)) _selected = null;
    });
  }

  void _select(RestaurantPartial restaurant) {
    FocusScope.of(context).unfocus();
    setState(() {
      _selected = restaurant;
      if (_hasMap) _showList = false;
    });
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      final position = await widget.locationService.currentPosition();
      if (mounted) setState(() => _userPosition = position);
    } on LocationException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _confirm(RestaurantPartial restaurant) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.onConfirm(restaurant);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  double? _distanceTo(RestaurantPartial restaurant) {
    final from = _userPosition;
    final to = restaurant.position;
    return from == null || to == null
        ? null
        : const Distance().distance(from, to);
  }

  List<RestaurantPartial> get _sortedResults {
    if (_userPosition == null) return _results;
    final distances = {
      for (final r in _results) r: _distanceTo(r) ?? double.infinity
    };
    return [..._results]
      ..sort((a, b) => distances[a]!.compareTo(distances[b]!));
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Cherche ton RU (nom, ville...)',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onChanged: _search,
          ),
        ),
        if (_hasMap)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor:
                      AppColors.accent.withValues(alpha: 0.12),
                  selectedForegroundColor: AppColors.accent,
                  side: const BorderSide(color: AppColors.border),
                ),
                segments: const [
                  ButtonSegment(value: false, label: Text('Carte')),
                  ButtonSegment(value: true, label: Text('Liste')),
                ],
                selected: {_showList},
                onSelectionChanged: (value) =>
                    setState(() => _showList = value.first),
              ),
            ),
          ),
        Expanded(
          child: _hasMap
              // La carte reste montée : elle garde son cadrage et ses tuiles.
              ? IndexedStack(
                  index: _showList ? 1 : 0,
                  sizing: StackFit.expand,
                  children: [_mapView(), _listView()],
                )
              : _listView(),
        ),
        if (!_hasMap && selected != null)
          Padding(padding: const EdgeInsets.all(12), child: _card(selected)),
      ],
    );
  }

  Widget _card(RestaurantPartial restaurant) => RestaurantCard(
        restaurant: restaurant,
        confirmLabel: widget.confirmLabel,
        distance: _distanceTo(restaurant),
        onConfirm: _submitting ? null : () => _confirm(restaurant),
      );

  Widget _mapView() {
    final selected = _selected;
    return Stack(
      children: [
        Positioned.fill(
          child: RestaurantMap(
            restaurants: _results,
            selected: selected,
            userPosition: _userPosition,
            tileProvider: widget.tileProvider,
            onSelect: _select,
          ),
        ),
        Positioned(
          top: 12,
          right: 12,
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: 'Me localiser',
            backgroundColor: Theme.of(context).colorScheme.surface,
            foregroundColor: Theme.of(context).colorScheme.onSurface,
            onPressed: _locating ? null : _locate,
            child: _locating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location),
          ),
        ),
        if (_results.isEmpty)
          const Center(
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Aucun restaurant trouvé'),
              ),
            ),
          ),
        if (selected != null)
          Positioned(left: 12, right: 12, bottom: 12, child: _card(selected)),
      ],
    );
  }

  Widget _listView() {
    if (_results.isEmpty) {
      return const Center(child: Text('Aucun restaurant trouvé'));
    }
    final theme = Theme.of(context);
    final results = _sortedResults;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final r = results[index];
        final selected = r == _selected;
        final distance = _distanceTo(r);
        return ListTile(
          key: ValueKey('row-${r.restaurantId}'),
          leading: Icon(restaurantTypeIcon(r.type),
              color: theme.colorScheme.primary),
          title: Text(r.shortName,
              style: TextStyle(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
          subtitle: Text(
            r.location,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: distance != null
              ? Text(formatDistance(distance), style: theme.textTheme.bodySmall)
              : selected
                  ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
                  : null,
          onTap: () => _select(r),
        );
      },
    );
  }
}
