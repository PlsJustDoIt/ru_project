# Choisir son RU sur une carte

**Date :** 2026-12-22
**Statut :** à valider

## Pourquoi

Les menus dépendent du RU sélectionné, et on le choisit aujourd'hui dans une liste de
46 noms. Une carte est plus pratique : on repère son RU par l'endroit où il se trouve.

## Objectifs

- Choisir son RU sur une carte partout où on le choisit déjà : inscription, mode
  invité, changement de RU invité, réglages.
- Garder la liste et la recherche actuelles.
- Fonctionner sur Android et sur le web.

## Hors périmètre

- Une carte consultée au quotidien (amis présents, RU ouverts) : la carte sert
  uniquement à choisir son RU.
- L'onglet Carte (plan des secteurs), qui ne change pas.
- Photos, horaires et itinéraires.

## Approches envisagées

| Approche | Pour | Contre |
|---|---|---|
| **A. Bascule Carte / Liste (choisie par Léo sur maquette)** | Carte dégagée, fiche lisible, la liste existante reste telle quelle | Une seule vue à la fois |
| B. Carte plein écran + panneau glissant | La liste suit la carte | Panneau qui cache presque la moitié de la carte, plus long à faire |

Fond de carte : OpenStreetMap avec `flutter_map`, sans clé ni facturation. Google Maps
demanderait les deux.

Maquette : `.superpowers/brainstorm/63050-1797951421/content/carte-choix-ru.html` (hors git).

## Comportement

- L'écran s'ouvre sur **Carte**, avec la recherche au-dessus.
- **RU déjà choisi** : carte centrée dessus, pin sélectionné, fiche ouverte.
  **Premier choix** : vue de toute la région, sans présélection. Aujourd'hui, le RU
  Lumière est présélectionné, même pour quelqu'un de Dijon.
- **Pins** : icône selon le type (resto, cafet', food truck). Les pins proches sont
  regroupés avec leur nombre ; ceux qui ont exactement la même position (Cafet' Lumière
  et L'annexe) s'écartent quand on touche le groupe.
- **Fiche** : nom, adresse, type, « repas à 1 € » s'il y a lieu, distance si on s'est
  localisé. Son bouton valide le choix et remplace le bouton actuel en bas d'écran. Son
  texte dépend du contexte : « Suivant », « Continuer », « Valider » ou « Choisir ce RU ».
- **Liste** : toucher une ligne revient à la carte, centrée sur ce RU, fiche ouverte.
- **Recherche** : filtre la carte et la liste (nom, ville, adresse, accents ignorés) et
  recadre la carte sur les résultats.
- **Me localiser** : la permission n'est demandée qu'à l'appui. La liste est alors triée
  par distance. En cas de refus, un message court s'affiche et le reste fonctionne. La
  position reste sur l'appareil.

## Cas particuliers

- **RU sans coordonnées** (la base contient 46 RU, le flux 45) : absent de la carte,
  présent dans la liste, avec la même fiche.
- **Fond de carte injoignable** : les pins restent affichés sur fond gris et la liste
  reste utilisable.
- **Aucun résultat** : « Aucun restaurant trouvé ».

## Conception

### Backend

- `Restaurant` : champs optionnels `lat` et `lon`, lus dans `resto.xml`. Une valeur
  absente, non numérique ou hors bornes est ignorée.
- `GET /api/ru/restaurants` renvoie `lat` et `lon` quand ils existent. Les anciennes
  versions de l'appli ne sont pas affectées.
- `syncRestaurantsFromCrous` : le catalogue est aussi considéré comme périmé si **aucun**
  RU n'a de coordonnées. Il se remplit donc seul au premier démarrage après déploiement,
  sans attendre 3 mois. Tester « aucun » plutôt que « au moins un manquant » évite une
  resynchronisation à chaque démarrage à cause du 46e RU.

### Flutter

- `RestaurantPartial` : `lat`, `lon`, `shortName` (sans « [1 €] », « [Resto agréé] » ni
  la ville) et `oneEuroMeal`. `name` ne change pas, car il sert ailleurs (menu, widget
  Android, message dans le Global).
- Nouveau widget `RestaurantSelector` : recherche, bascule, carte, liste et fiche. Il
  remplace `RestaurantSelectorList` dans `RestaurantPicker` et dans les réglages.
- Dépendances : `flutter_map`, `flutter_map_marker_cluster`, `latlong2`, `geolocator`.
  Des versions compatibles existent pour Flutter 3.35.6, la version de la CI
  (`flutter_map` 8.3.2, car la 8.4 demande Flutter 3.41).
- Permissions : position approximative sur Android, texte d'explication sur iOS.
- Mention « © OpenStreetMap » visible et identifiant de l'appli envoyé au serveur de
  tuiles, comme le demandent leurs conditions d'usage.

## Tests

- Backend : lecture des coordonnées (valides, absentes, invalides), présence dans l'API,
  resynchronisation quand aucun RU n'a de coordonnées, pas de resynchronisation sinon.
- Flutter : noms raccourcis, recherche, bascule, fiche et validation, RU sans
  coordonnées, refus de localisation. Sans réseau : fond de carte et localisation simulés.
- À la main : Android et web, avec et sans permission de localisation.

## Choix laissés à l'implémentation

Niveaux de zoom, distance de regroupement, animations et découpage interne du widget.
