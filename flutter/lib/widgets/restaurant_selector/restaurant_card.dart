import 'package:flutter/material.dart';
import 'package:ru_project/models/color.dart';
import 'package:ru_project/models/restaurant.dart';

/// Icône selon le type de restaurant CROUS.
IconData restaurantTypeIcon(String? type) => switch (type) {
      'Cafétéria' => Icons.local_cafe_outlined,
      'Foodtruck' => Icons.local_shipping_outlined,
      'Brasserie' => Icons.local_bar_outlined,
      _ => Icons.restaurant_outlined,
    };

/// Distance volontairement arrondie : la position demandée est approximative.
String formatDistance(double meters) =>
    meters < 1000 ? 'moins de 1 km' : 'environ ${(meters / 1000).round()} km';

/// Fiche du restaurant sélectionné, avec le bouton qui valide le choix.
class RestaurantCard extends StatelessWidget {
  const RestaurantCard({
    super.key,
    required this.restaurant,
    required this.confirmLabel,
    required this.onConfirm,
    this.distance,
  });

  final RestaurantPartial restaurant;
  final String confirmLabel;

  /// null pendant l'enregistrement : le bouton est alors désactivé.
  final VoidCallback? onConfirm;

  /// Distance en mètres, si l'utilisateur s'est localisé.
  final double? distance;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final address = restaurant.address ?? '';
    final details = [
      if (restaurant.type != null) restaurant.type!,
      if (distance != null) formatDistance(distance!),
    ].join(' · ');

    return Card(
      margin: EdgeInsets.zero,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(restaurant.shortName,
                style: textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            Text(address.isNotEmpty ? address : restaurant.city ?? '',
                style: textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: details),
                if (restaurant.oneEuroMeal)
                  TextSpan(
                    text: '${details.isEmpty ? '' : ' · '}repas à 1 €',
                    style: const TextStyle(color: AppColors.success),
                  ),
              ]),
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: onConfirm,
              child: onConfirm == null
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(confirmLabel),
            ),
          ],
        ),
      ),
    );
  }
}
