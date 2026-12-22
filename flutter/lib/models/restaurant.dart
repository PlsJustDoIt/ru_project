import 'package:latlong2/latlong.dart';

import 'sector.dart';

abstract class RestaurantBase {
  final String restaurantId;
  final String name;

  RestaurantBase({
    required this.restaurantId,
    required this.name,
  });
}

// restaurant qui contient les secteurs
class RestaurantTmp extends RestaurantBase {
  final String address;
  final String description;
  List<Sector>? sectors;

  RestaurantTmp({
    required super.restaurantId,
    required super.name,
    required this.address,
    required this.description,
    this.sectors,
  });

  factory RestaurantTmp.fromJson(Map<String, dynamic> json) {
    return RestaurantTmp(
      restaurantId: json['restaurantId'],
      name: json['name'],
      address: json['address'],
      description: json['description'],
      sectors: (json['sectors'] as List?)
              ?.map((item) => Sector.fromJson(item))
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'restaurantId': restaurantId,
      'name': name,
      'address': address,
      'description': description,
      'sectors': sectors?.map((item) => item.toJson()).toList() ?? [],
    };
  }

  @override
  String toString() {
    return 'RestaurantTmp{restaurantId: $restaurantId, name: $name, address: $address, description: $description, sectors: $sectors}';
  }
}

// uniquement pour récuperer la liste des restaurants dispos
class RestaurantPartial extends RestaurantBase {
  final String? address;
  final String? type;
  final String? zone;

  /// Position fournie par le flux CROUS ; quelques restaurants n'en ont pas.
  final LatLng? position;

  RestaurantPartial({
    required super.restaurantId,
    required super.name,
    this.address,
    this.type,
    this.zone,
    this.position,
  });

  static final _tags = RegExp(r'\[(1 €|Resto agréé)\]\s*');

  /// Titre CROUS sans ses étiquettes, ex. « Besançon • Resto U' Lumière ».
  String get _title => name.replaceAll(_tags, '').trim();

  /// Nom sans étiquettes ni ville, ex. « Resto U' Lumière ».
  String get shortName {
    final separator = _title.indexOf(' • ');
    return separator < 0 ? _title : _title.substring(separator + 3);
  }

  /// Ville lue dans le titre : la zone CROUS est parfois fausse.
  String? get city {
    final separator = _title.indexOf(' • ');
    return separator < 0 ? zone : _title.substring(0, separator);
  }

  /// Ville et adresse. La ville est toujours utile : certains noms courts ne
  /// disent rien seuls (« C.H. »).
  String get location => [city, address]
      .where((part) => part != null && part.isNotEmpty)
      .join(' · ');

  bool get oneEuroMeal => name.contains('[1 €]');

  /// Recherche par nom, ville ou adresse, sans accents ni casse.
  bool matches(String query) =>
      _normalize('$name ${zone ?? ''} ${address ?? ''}')
          .contains(_normalize(query.trim()));

  static String _normalize(String text) {
    const from = 'àâäçéèêëîïôöùûüÿ’';
    const to = "aaaceeeeiioouuuy'";
    final lower = text.toLowerCase();
    return String.fromCharCodes(lower.codeUnits.map((unit) {
      final index = from.codeUnits.indexOf(unit);
      return index < 0 ? unit : to.codeUnitAt(index);
    }));
  }

  factory RestaurantPartial.fromJson(Map<String, dynamic> json) {
    final lat = json['lat'];
    final lon = json['lon'];
    return RestaurantPartial(
      restaurantId: json['restaurantId'],
      name: json['name'],
      address: json['address'],
      type: json['type'],
      zone: json['zone'],
      position: lat is num && lon is num
          ? LatLng(lat.toDouble(), lon.toDouble())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'restaurantId': restaurantId,
      'name': name,
      if (address != null) 'address': address,
      if (type != null) 'type': type,
      if (zone != null) 'zone': zone,
      if (position != null) 'lat': position!.latitude,
      if (position != null) 'lon': position!.longitude,
    };
  }

  @override
  String toString() {
    return 'RestaurantPartial{restaurantId: $restaurantId, name: $name, type: $type, zone: $zone}';
  }
}
