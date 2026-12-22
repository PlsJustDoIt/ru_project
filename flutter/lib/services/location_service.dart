import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Localisation impossible ; [message] est destiné à l'utilisateur.
class LocationException implements Exception {
  const LocationException(this.message);
  final String message;
}

/// Position approximative de l'appareil. Elle sert uniquement à l'affichage
/// et n'est jamais envoyée au serveur.
class LocationService {
  const LocationService();

  /// Demande la permission si besoin. Lève [LocationException] en cas d'échec.
  Future<LatLng> currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const LocationException(
            'Active la localisation de ton appareil pour voir les RU proches.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw const LocationException(
            'Localisation refusée. Tu peux chercher ton RU par ville.');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return LatLng(position.latitude, position.longitude);
    } on LocationException {
      rethrow;
    } catch (_) {
      throw const LocationException(
          'Position introuvable. Réessaie dans un instant.');
    }
  }
}
