import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/models/restaurant.dart';
import 'package:ru_project/services/restaurant_service.dart';
import 'package:ru_project/widgets/restaurant_selector/restaurant_selector.dart';

/// Écran de sélection d'un restaurant : onboarding invité, inscription,
/// changement de RU invité et réglages.
class RestaurantPicker extends StatefulWidget {
  const RestaurantPicker({
    super.key,
    required this.title,
    required this.confirmLabel,
    required this.onSelected,
    this.initialRestaurantId,
  });

  final String title;
  final String confirmLabel;
  final String? initialRestaurantId;

  /// Appelé avec le restaurant choisi (l'id CROUS officiel est dans
  /// [RestaurantPartial.restaurantId]).
  final Future<void> Function(BuildContext context, RestaurantPartial restaurant)
      onSelected;

  @override
  State<RestaurantPicker> createState() => _RestaurantPickerState();
}

class _RestaurantPickerState extends State<RestaurantPicker> {
  List<RestaurantPartial>? _restaurants;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = Provider.of<RestaurantService>(context, listen: false);
    try {
      final restaurants = await service.getRestaurants();
      if (mounted) setState(() => _restaurants = restaurants);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Impossible de charger les restaurants.'),
            TextButton(onPressed: _retry, child: const Text('Réessayer')),
          ],
        ),
      );
    }
    final restaurants = _restaurants;
    if (restaurants == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return RestaurantSelector(
      restaurants: restaurants,
      initialId: widget.initialRestaurantId,
      confirmLabel: widget.confirmLabel,
      onConfirm: (restaurant) => widget.onSelected(context, restaurant),
    );
  }
}
