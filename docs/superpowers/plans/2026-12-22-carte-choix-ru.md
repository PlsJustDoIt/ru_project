# Choisir son RU sur une carte — plan d'implémentation

> Exécution : dans la session (superpowers:executing-plans), tâche par tâche, en TDD.

**Goal:** remplacer la liste de choix du RU par un écran Carte / Liste, partout où l'on choisit son RU.

**Architecture:** le backend stocke et expose les coordonnées du flux CROUS. Côté Flutter, un widget `RestaurantSelector` porte l'état (recherche, vue, sélection, position) et délègue l'affichage à une carte et une fiche. `RestaurantPicker` et les réglages l'utilisent.

**Tech Stack:** Express / Mongoose, Flutter 3.35.6, `flutter_map` ^8.3.2, `flutter_map_marker_cluster` ^8.4.4, `latlong2` ^0.10.1, `geolocator` ^14.1.2.

**Spec:** `docs/superpowers/specs/2026-12-22-carte-choix-ru-design.md`

## Global Constraints

- `RestaurantPartial.name` ne change pas ; le nom raccourci ne sert que dans le sélecteur.
- Permission de localisation demandée uniquement à l'appui ; la position ne quitte pas l'appareil.
- « © OpenStreetMap » visible ; `userAgentPackageName` = `fr.pleasejustdoit.ru_project`.
- Tests sans réseau : tuiles et localisation injectées.
- Compatible avec le Flutter 3.35.6 de la CI ; `flutter analyze` à 0.

## Review Focus

1. API pas encore resynchronisée (aucune coordonnée) : le sélecteur s'ouvre sur la liste, pas sur une carte vide. → tâche 3
2. `lat`/`lon` entiers dans le JSON (`47` au lieu de `47.0`) : pas d'erreur de type. → tâche 2
3. Ville fausse dans `zone` (Paray-le-Monial est classé « Dijon ») : la ville vient du titre. → tâche 2
4. Double appui sur le bouton de la fiche : un seul enregistrement. → tâche 3
5. RU sélectionné masqué par la recherche : la fiche se ferme. → tâche 3

---

### Task 1 : coordonnées côté backend

**Files:** `backend/src/interfaces/restaurant.ts`, `backend/src/models/restaurant.ts`, `backend/src/routes/ru/ru.service.ts`, `backend/src/routes/ru/ru.controller.ts` ; tests `crous-sync.spec.ts`, `ru-public.spec.ts`.

**Produces:** `GET /api/ru/restaurants` → `lat?: number`, `lon?: number`, toujours ensemble.

- [ ] Tests : coordonnées valides lues ; absentes, vides, non numériques ou hors bornes ignorées ; API avec et sans coordonnées ; catalogue récent sans aucune coordonnée → resynchronisé ; avec au moins une → `skipped`.
- [ ] Échec constaté, puis `parseCoordinates(lat?: string, lon?: string): { lat: number; lon: number } | undefined`.
- [ ] Tests verts, commit.

### Task 2 : modèle et recherche côté Flutter

**Files:** `flutter/lib/models/restaurant.dart` ; test `flutter/test/restaurant_partial_test.dart`.

**Produces:** sur `RestaurantPartial` : `double? lat, lon`, `LatLng? get position`, `String get shortName`, `String? get city`, `bool get oneEuroMeal`, `bool matches(String query)`.

- [ ] Tests avec de vrais titres du flux : `[1 €] Besançon • Resto U' Lumière` → `Resto U' Lumière` ; `Belfort • [1 €] Resto U' & Cafet' Duvillard` → `Resto U' & Cafet' Duvillard` ; `[1 €] Dijon • Crous'ty Truck • Centre-ville & Campus` → `Crous'ty Truck • Centre-ville & Campus` ; nom sans ville inchangé. Recherche « besancon » trouve « Besançon ».
- [ ] Implémentation, tests verts, commit.

### Task 3 : le sélecteur

**Files:** créer `flutter/lib/services/location_service.dart`, `flutter/lib/widgets/restaurant_selector/restaurant_selector.dart`, `restaurant_map.dart`, `restaurant_card.dart` ; test `flutter/test/restaurant_selector_test.dart` ; `pubspec.yaml`, `AndroidManifest.xml`, `Info.plist`.

**Produces:**
- `LocationService.currentPosition(): Future<LatLng>`, lève `LocationException(String message)`.
- `RestaurantSelector({required List<RestaurantPartial> restaurants, required String confirmLabel, required Future<void> Function(RestaurantPartial) onConfirm, String? initialId, LocationService locationService, TileProvider? tileProvider})`.

- [ ] Tests : carte par défaut ; RU initial → fiche ouverte ; sans RU initial → pas de fiche ; bascule liste ; ligne → carte et fiche ; recherche filtre et ferme la fiche d'un RU masqué ; « Aucun restaurant trouvé » ; RU sans position choisi depuis la liste ; aucune coordonnée → liste ; double appui → un seul `onConfirm` ; localisation → tri et distance ; refus → message.
- [ ] Implémentation, tests verts, commit.

### Task 4 : branchement

**Files:** `flutter/lib/widgets/welcome/restaurant_picker.dart`, `flutter/lib/widgets/settings_widget.dart` ; supprimer `restaurant_selector_list.dart` ; test `flutter/test/restaurant_picker_test.dart` ; `CLAUDE.md`.

- [ ] Tests : aucune présélection au premier choix ; erreur de chargement avec « Réessayer ».
- [ ] Branchement, suppression de l'ancien widget, documentation, commit.

### Task 5 : vérification et PR

- [ ] En parallèle : Jest, `tsc`, eslint, `flutter analyze`, `flutter test`, build web, build APK.
- [ ] Essai réel dans le navigateur contre un backend local.
- [ ] Relecture du diff, push, PR vers `main`, CI verte.
