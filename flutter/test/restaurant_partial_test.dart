import 'package:flutter_test/flutter_test.dart';
import 'package:ru_project/models/restaurant.dart';

RestaurantPartial _resto(String name, {String? zone, String? address}) =>
    RestaurantPartial(
        restaurantId: 'r1', name: name, zone: zone, address: address);

void main() {
  test('nom raccourci, ville et repas à 1 € sur de vrais titres CROUS', () {
    // titre, nom court, ville, 1 €
    const cases = [
      ("[1 €] Besançon • Resto U' Lumière", "Resto U' Lumière", 'Besançon', true),
      ("Belfort • [1 €] Resto U' & Cafet' Duvillard",
          "Resto U' & Cafet' Duvillard", 'Belfort', true),
      ("[1 €] Dijon • Crous'ty Truck • Centre-ville & Campus",
          "Crous'ty Truck • Centre-ville & Campus", 'Dijon', true),
      ("[Resto agréé] Nevers • [ISAT] site Les Montots",
          '[ISAT] site Les Montots', 'Nevers', false),
    ];
    for (final (title, shortName, city, euro) in cases) {
      final r = _resto(title);
      expect(r.shortName, shortName);
      expect(r.city, city);
      expect(r.oneEuroMeal, euro);
      expect(r.name, title);
    }
  });

  test('la ville vient du titre, la zone CROUS étant parfois fausse', () {
    expect(_resto('[Resto agréé] Paray-Le-Monial • C.H.', zone: 'Dijon').city,
        'Paray-Le-Monial');
    expect(_resto('RU Lumière', zone: 'Besançon').city, 'Besançon');
    expect(_resto('RU Lumière').shortName, 'RU Lumière');
  });

  test('la ville accompagne toujours l\'adresse', () {
    expect(_resto('Pontarlier • C.H.', address: '2 faubourg').location,
        'Pontarlier · 2 faubourg');
    expect(_resto('Beaune • Hospices', address: '').location, 'Beaune');
  });

  test('position : nombres entiers acceptés, position partielle ignorée', () {
    RestaurantPartial parse(Map<String, dynamic> position) =>
        RestaurantPartial.fromJson(
            {'restaurantId': 'r1', 'name': 'RU', ...position});
    expect(parse({'lat': 47, 'lon': 6.5}).position?.latitude, 47.0);
    expect(parse({'lat': 47}).position, isNull);
    expect(parse({}).position, isNull);
  });

  test('recherche sans tenir compte des accents ni de la casse', () {
    final r = _resto("[1 €] Besançon • Resto U' Mégevand",
        address: "36 rue de l'Église");
    for (final query in ['besancon', 'MEGEVAND', ' église ', '']) {
      expect(r.matches(query), isTrue, reason: query);
    }
    expect(r.matches('dijon'), isFalse);
    // Apostrophe typographique des claviers mobiles.
    expect(r.matches('resto u’'), isTrue);
  });
}
