import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:latlong2/latlong.dart';
import 'package:ru_project/models/color.dart';
import 'package:ru_project/models/restaurant.dart';
import 'package:ru_project/widgets/restaurant_selector/restaurant_card.dart';

/// Carte des restaurants : pins regroupés, pin sélectionné mis en avant.
/// Se recadre quand la liste, la sélection ou la position changent.
class RestaurantMap extends StatefulWidget {
  const RestaurantMap({
    super.key,
    required this.restaurants,
    required this.selected,
    required this.onSelect,
    this.userPosition,
    this.tileProvider,
  });

  /// Restaurants à afficher ; une nouvelle instance recadre la carte.
  final List<RestaurantPartial> restaurants;
  final RestaurantPartial? selected;
  final ValueChanged<RestaurantPartial> onSelect;
  final LatLng? userPosition;

  /// Remplacé dans les tests pour ne pas dépendre du réseau.
  final TileProvider? tileProvider;

  @override
  State<RestaurantMap> createState() => _RestaurantMapState();
}

class _RestaurantMapState extends State<RestaurantMap>
    with SingleTickerProviderStateMixin {
  static const _streetZoom = 16.0;

  /// Plus large que [_streetZoom] : la position de l'utilisateur est approximative.
  static const _districtZoom = 14.0;

  /// Place laissée à la fiche en bas de la carte.
  static const _cardHeight = 180.0;

  final _controller = MapController();
  late final AnimationController _animation;
  late final TileProvider _tiles =
      widget.tileProvider ?? NetworkTileProvider();

  /// Écouté par les pins : changer la sélection ne reconstruit pas les
  /// groupes, donc un groupe écarté le reste.
  late final ValueNotifier<RestaurantPartial?> _selected =
      ValueNotifier(widget.selected);
  late MarkerClusterLayerOptions _clusters = _buildClusters();
  VoidCallback? _animationTick;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 350));
  }

  @override
  void didUpdateWidget(RestaurantMap old) {
    super.didUpdateWidget(old);
    final selected = widget.selected;
    final listChanged = !identical(old.restaurants, widget.restaurants);
    if (listChanged) _clusters = _buildClusters();
    if (selected != _selected.value) {
      // Après le build : les pins à l'écoute se reconstruisent.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _selected.value = widget.selected;
      });
    }
    if (!_ready) return;

    if (selected != null && (listChanged || selected != old.selected)) {
      _focus(selected);
    } else if (listChanged) {
      _fit([
        for (final r in widget.restaurants)
          if (r.position != null) r.position!
      ]);
    } else if (widget.userPosition != null &&
        widget.userPosition != old.userPosition) {
      final nearest = _nearestTo(widget.userPosition!);
      _fit([widget.userPosition!, if (nearest != null) nearest],
          maxZoom: _districtZoom);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    _selected.dispose();
    _controller.dispose();
    super.dispose();
  }

  LatLng? _nearestTo(LatLng from) {
    LatLng? nearest;
    var best = double.infinity;
    for (final r in widget.restaurants) {
      final position = r.position;
      if (position == null) continue;
      final distance = const Distance().distance(from, position);
      if (distance < best) {
        best = distance;
        nearest = position;
      }
    }
    return nearest;
  }

  /// Centre [restaurant] au-dessus de la fiche.
  void _focus(RestaurantPartial restaurant) {
    final position = restaurant.position;
    if (position == null) return;
    final camera = _controller.camera;
    final zoom = camera.zoom < _streetZoom ? _streetZoom : camera.zoom;
    _moveTo(_aboveCard(camera, position, zoom), zoom);
  }

  LatLng _aboveCard(MapCamera camera, LatLng position, double zoom) =>
      camera.unprojectAtZoom(
          camera.projectAtZoom(position, zoom) +
              const Offset(0, _cardHeight / 2),
          zoom);

  void _fit(List<LatLng> positions, {double maxZoom = _streetZoom}) {
    if (positions.isEmpty) return;
    final target = _fitAll(positions, maxZoom: maxZoom).fit(_controller.camera);
    _moveTo(target.center, target.zoom);
  }

  CameraFit _fitAll(List<LatLng> positions, {double maxZoom = _streetZoom}) =>
      CameraFit.coordinates(
        coordinates: positions,
        padding: const EdgeInsets.all(48),
        maxZoom: maxZoom,
      );

  void _moveTo(LatLng center, double zoom) {
    final from = _controller.camera;
    if (_animationTick != null) _animation.removeListener(_animationTick!);
    void tick() {
      final t = Curves.easeInOut.transform(_animation.value);
      _controller.move(
        LatLng(
          from.center.latitude + (center.latitude - from.center.latitude) * t,
          from.center.longitude +
              (center.longitude - from.center.longitude) * t,
        ),
        from.zoom + (zoom - from.zoom) * t,
      );
    }

    _animationTick = tick;
    _animation
      ..reset()
      ..addListener(tick)
      ..forward();
  }

  MarkerClusterLayerOptions _buildClusters() => MarkerClusterLayerOptions(
        markers: [
          for (final r in widget.restaurants)
            if (r.position != null)
              _RestaurantMarker(
                restaurant: r,
                child: _Pin(
                  restaurant: r,
                  selected: _selected,
                  onTap: () => widget.onSelect(r),
                ),
              ),
        ],
        builder: (_, markers) => _Cluster(
          restaurants: [
            for (final m in markers.cast<_RestaurantMarker>()) m.restaurant
          ],
          selected: _selected,
        ),
        size: const Size(44, 44),
        maxClusterRadius: 44,
        maxZoom: 18,
        padding: const EdgeInsets.fromLTRB(48, 48, 48, _cardHeight),
        showPolygon: false,
        markerChildBehavior: true,
      );

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected?.position;
    final positions = [
      for (final r in widget.restaurants)
        if (r.position != null) r.position!
    ];
    return FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: selected ?? const LatLng(47.24, 6.02),
        initialZoom: selected != null ? 15 : 8,
        initialCameraFit: selected == null && positions.isNotEmpty
            ? _fitAll(positions)
            : null,
        minZoom: 5,
        maxZoom: 19,
        backgroundColor: AppColors.border,
        interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        onMapReady: () => _ready = true,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          // Exigé par les conditions d'usage des tuiles OpenStreetMap.
          userAgentPackageName: 'fr.pleasejustdoit.ru_project',
          tileProvider: _tiles,
        ),
        MarkerClusterLayerWidget(options: _clusters),
        if (widget.userPosition != null)
          MarkerLayer(markers: [
            Marker(
              point: widget.userPosition!,
              width: 20,
              height: 20,
              child: const _UserDot(),
            ),
          ]),
        const Align(
          alignment: Alignment.topLeft,
          child: ColoredBox(
            color: Color(0xCCFFFFFF),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              child: Text('© OpenStreetMap', style: TextStyle(fontSize: 11)),
            ),
          ),
        ),
      ],
    );
  }
}

class _RestaurantMarker extends Marker {
  _RestaurantMarker({required this.restaurant, required super.child})
      : super(point: restaurant.position!, width: 46, height: 46);

  final RestaurantPartial restaurant;
}

class _Pin extends StatelessWidget {
  _Pin({required this.restaurant, required this.selected, required this.onTap})
      : super(key: ValueKey('pin-${restaurant.restaurantId}'));

  final RestaurantPartial restaurant;
  final ValueNotifier<RestaurantPartial?> selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${restaurant.shortName}, ${restaurant.city ?? ''}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ValueListenableBuilder(
          valueListenable: selected,
          builder: (_, current, __) {
            final active = current?.restaurantId == restaurant.restaurantId;
            return Center(
              child: _Disc(
                size: active ? 44 : 34,
                color: active ? AppColors.accent : AppColors.surface,
                border: active ? AppColors.surface : AppColors.accent,
                child: Icon(
                  restaurantTypeIcon(restaurant.type),
                  size: active ? 24 : 18,
                  color: active ? AppColors.surface : AppColors.accent,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Groupe de restaurants proches ; rouge s'il contient le RU sélectionné.
class _Cluster extends StatelessWidget {
  const _Cluster({required this.restaurants, required this.selected});

  final List<RestaurantPartial> restaurants;
  final ValueNotifier<RestaurantPartial?> selected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${restaurants.length} restaurants proches',
      excludeSemantics: true,
      child: ValueListenableBuilder(
        valueListenable: selected,
        builder: (_, current, __) => _Disc(
          size: 44,
          color: restaurants.contains(current)
              ? AppColors.accent
              : AppColors.textPrimary,
          border: AppColors.surface,
          child: Text(
            '${restaurants.length}',
            style: const TextStyle(
                color: AppColors.surface, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

class _Disc extends StatelessWidget {
  const _Disc({
    required this.size,
    required this.color,
    required this.border,
    required this.child,
  });

  final double size;
  final Color color;
  final Color border;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 2),
          boxShadow: const [
            BoxShadow(
                color: Color(0x4D1A2B3C), blurRadius: 5, offset: Offset(0, 2)),
          ],
        ),
        child: child,
      );
}

class _UserDot extends StatelessWidget {
  const _UserDot();

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Ta position approximative',
        child: const _Disc(
          size: 20,
          color: Color(0xFF1769E0),
          border: AppColors.surface,
          child: SizedBox.shrink(),
        ),
      );
}
