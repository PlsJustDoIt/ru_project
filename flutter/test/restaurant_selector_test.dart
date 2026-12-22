import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:ru_project/models/restaurant.dart';
import 'package:ru_project/services/location_service.dart';
import 'package:ru_project/widgets/restaurant_selector/restaurant_card.dart';
import 'package:ru_project/widgets/restaurant_selector/restaurant_selector.dart';

class _BlankTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _FakeLocation extends LocationService {
  const _FakeLocation(this.result);
  final LatLng? result;

  @override
  Future<LatLng> currentPosition() async =>
      result ?? (throw const LocationException('Localisation refusée.'));
}

RestaurantPartial _resto(String id, String name, [LatLng? position]) =>
    RestaurantPartial(
        restaurantId: id, name: name, type: 'Restaurant', position: position);

final _lumiere = _resto('r135', "[1 €] Besançon • Resto U' Lumière",
    const LatLng(47.2488, 5.9873));
final _canot =
    _resto('r143', "[1 €] Besançon • Resto U' Canot", const LatLng(47.238, 6.0175));
final _mansart =
    _resto('r115', "[1 €] Dijon • Resto U' Mansart", const LatLng(47.3117, 5.0615));
final _nomade = _resto('r9', 'Dole • Camion nomade');
final _tous = [_lumiere, _canot, _mansart, _nomade];

void main() {
  late List<String> confirmed;
  setUp(() => confirmed = []);

  Future<void> pump(
    WidgetTester tester, {
    List<RestaurantPartial>? restaurants,
    String? initialId,
    LatLng? position,
    Future<void> Function(RestaurantPartial)? onConfirm,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RestaurantSelector(
          restaurants: restaurants ?? _tous,
          initialId: initialId,
          confirmLabel: 'Valider',
          tileProvider: _BlankTiles(),
          locationService: _FakeLocation(position),
          onConfirm: onConfirm ?? (r) async => confirmed.add(r.restaurantId),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('row-$id'));
  Finder pin(String id) => find.byKey(ValueKey('pin-$id'));
  final card = find.byType(RestaurantCard);
  Finder inCard(String text) =>
      find.descendant(of: card, matching: find.textContaining(text));

  Future<void> openList(WidgetTester tester) async {
    await tester.tap(find.text('Liste'));
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pumpAndSettle();
  }

  testWidgets('premier choix : carte de toute la région, rien de présélectionné',
      (tester) async {
    await pump(tester);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('© OpenStreetMap'), findsOneWidget);
    expect(pin('r115'), findsOneWidget);
    expect(card, findsNothing);
    expect(row('r135'), findsNothing);
  });

  testWidgets('RU déjà choisi : fiche ouverte, validation en un appui',
      (tester) async {
    await pump(tester, initialId: 'r143');
    expect(inCard("Resto U' Canot"), findsOneWidget);
    expect(inCard('repas à 1 €'), findsOneWidget);
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(confirmed, ['r143']);
  });

  testWidgets('toucher un pin ouvre sa fiche', (tester) async {
    await pump(tester);
    await tester.tap(pin('r115'));
    await tester.pumpAndSettle();
    expect(inCard("Resto U' Mansart"), findsOneWidget);
  });

  testWidgets('une ligne de la liste ramène à la carte, fiche ouverte',
      (tester) async {
    await pump(tester);
    await openList(tester);
    expect(row('r9'), findsOneWidget);
    await tester.tap(row('r135'));
    await tester.pumpAndSettle();
    expect(row('r135'), findsNothing);
    expect(inCard("Resto U' Lumière"), findsOneWidget);
    expect(pin('r135'), findsOneWidget);
  });

  testWidgets('un RU sans position se choisit depuis la liste', (tester) async {
    await pump(tester);
    expect(pin('r9'), findsNothing);
    await openList(tester);
    await tester.tap(row('r9'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(confirmed, ['r9']);
  });

  testWidgets('la recherche filtre carte et liste et ferme une fiche masquée',
      (tester) async {
    await pump(tester, initialId: 'r135');
    await search(tester, 'dijon');
    expect(card, findsNothing);
    expect(pin('r115'), findsOneWidget);
    expect(pin('r135'), findsNothing);
    await openList(tester);
    expect(row('r115'), findsOneWidget);
    expect(row('r135'), findsNothing);
    await search(tester, 'zzz');
    expect(find.text('Aucun restaurant trouvé'), findsOneWidget);
  });

  testWidgets('la recherche conserve la fiche d\'un RU qui correspond',
      (tester) async {
    await pump(tester, initialId: 'r135');
    await search(tester, 'besancon');
    expect(inCard("Resto U' Lumière"), findsOneWidget);
  });

  testWidgets('aucune coordonnée reçue : liste seule, utilisable',
      (tester) async {
    await pump(tester, restaurants: [_resto('r1', 'RU A'), _resto('r2', 'RU B')]);
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Carte'), findsNothing);
    await tester.tap(row('r2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider'));
    await tester.pumpAndSettle();
    expect(confirmed, ['r2']);
  });

  testWidgets('double appui : une seule validation', (tester) async {
    final pending = Completer<void>();
    var calls = 0;
    await pump(tester, initialId: 'r135', onConfirm: (_) {
      calls++;
      return pending.future;
    });
    await tester.tap(find.text('Valider'));
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
    await tester.pump();
    expect(calls, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Valider'), findsOneWidget);
  });

  testWidgets('localisation : liste triée par distance', (tester) async {
    await pump(tester, position: const LatLng(47.312, 5.062));
    await tester.tap(find.byTooltip('Me localiser'));
    await tester.pumpAndSettle();
    await openList(tester);
    double top(String id) => tester.getTopLeft(row(id)).dy;
    expect(top('r115'), lessThan(top('r135')));
    expect(top('r135'), lessThan(top('r143')));
    expect(top('r143'), lessThan(top('r9'))); // sans position : à la fin
    expect(find.text('moins de 1 km'), findsOneWidget);
  });

  testWidgets('localisation refusée : message, et le choix reste possible',
      (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Me localiser'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Localisation refusée.'), findsOneWidget);
    await openList(tester);
    expect(row('r135'), findsOneWidget);
  });

  testWidgets('deux RU à la même position restent accessibles', (tester) async {
    final annexe = _resto('r1415', "Besançon • L'annexe", _lumiere.position);
    await pump(tester, restaurants: [_lumiere, annexe]);
    expect(pin('r1415'), findsNothing);
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    if (pin('r1415').evaluate().isEmpty) {
      // Premier appui : zoom ; second : écartement.
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
    }
    await tester.tap(pin('r1415'));
    await tester.pumpAndSettle();
    expect(inCard("L'annexe"), findsOneWidget);
  });
}
