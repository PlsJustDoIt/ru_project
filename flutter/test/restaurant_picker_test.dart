import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ru_project/models/restaurant.dart';
import 'package:ru_project/services/restaurant_service.dart';
import 'package:ru_project/widgets/restaurant_selector/restaurant_card.dart';
import 'package:ru_project/widgets/welcome/restaurant_picker.dart';

class _FakeService extends RestaurantService {
  _FakeService() : super(dio: Dio());
  bool offline = false;

  // Sans position : le sélecteur n'affiche pas de carte, donc pas de réseau.
  @override
  Future<List<RestaurantPartial>> getRestaurants() async => offline
      ? throw Exception('hors ligne')
      : [
          RestaurantPartial(restaurantId: 'r115', name: 'Dijon • Mansart'),
          RestaurantPartial(restaurantId: 'r135', name: 'Besançon • Lumière'),
        ];
}

void main() {
  late _FakeService service;
  late List<String> picked;
  setUp(() {
    service = _FakeService();
    picked = [];
  });

  Future<void> pump(WidgetTester tester, {String? initialId}) async {
    await tester.pumpWidget(Provider<RestaurantService>.value(
      value: service,
      child: MaterialApp(
        home: RestaurantPicker(
          title: 'Bienvenue',
          confirmLabel: 'Continuer',
          initialRestaurantId: initialId,
          onSelected: (_, r) async => picked.add(r.restaurantId),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('premier choix : aucun RU présélectionné', (tester) async {
    await pump(tester);
    expect(find.byType(RestaurantCard), findsNothing);
    await tester.tap(find.text('Mansart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(picked, ['r115']);
  });

  testWidgets('le RU déjà choisi est repris', (tester) async {
    await pump(tester, initialId: 'r135');
    expect(find.byType(RestaurantCard), findsOneWidget);
  });

  testWidgets('échec du chargement : on peut réessayer', (tester) async {
    service.offline = true;
    await pump(tester);
    expect(find.text('Impossible de charger les restaurants.'), findsOneWidget);
    service.offline = false;
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.text('Mansart'), findsOneWidget);
  });
}
