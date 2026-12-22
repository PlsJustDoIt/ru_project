# Notifications push (Android et web)

**Date :** 2026-12-22
**Statut :** validée

## Pourquoi

Les bandeaux et pastilles actuels passent par la socket : ils ne marchent que quand
l'appli est ouverte. Appli fermée ou téléphone verrouillé, un message privé ou une
demande d'ami passe inaperçu. Les demandes d'ami ne préviennent même pas appli ouverte.

## Objectifs

- Être prévenu, appli fermée, d'un message privé et d'une demande d'ami reçue ou acceptée.
- Fonctionner sur Android et sur la web app (`ru.leomaugeri.fr`).
- Pouvoir couper chaque type de notification, appareil par appareil.

## Hors périmètre

- Le chat Global : il écrit à tous les inscrits, ce serait insupportable en push.
- Les rappels de menu (faisables plus tard sans Firebase, programmés sur le téléphone).
- L'appli iOS native : compte Apple payant, et aucun build iOS aujourd'hui.
- La synchronisation des non-lus entre appareils.

## À éviter absolument

- Qu'une notification destinée à un compte arrive après déconnexion ou changement de compte.
- Qu'une panne de Firebase bloque ou ralentisse l'envoi d'un message.
- Que le texte des messages transite par Google.

## Approches envisagées

| Approche | Pour | Contre |
|---|---|---|
| **A. Firebase Cloud Messaging (choisie par Léo)** | Seul canal fiable sur Android appli fermée ; gratuit ; couvre aussi le web | Un projet Firebase à créer ; Google voit passer la notification |
| B. Socket gardée ouverte en arrière-plan | Pas de tiers | Notification permanente, batterie, appli tuée par certains téléphones |
| C. UnifiedPush / ntfy hébergé soi-même | Sans Google | Une deuxième appli à installer pour chaque étudiant |

Pour le web, deux voies : FCM ou Web Push direct (VAPID, sans Firebase). **Mon choix :
FCM aussi**, pour n'avoir qu'un plugin Flutter et qu'un seul code d'envoi. Web Push direct
n'aurait d'intérêt que sans Firebase, or il est là pour Android.

De Firebase, on n'utilise que la messagerie. Pas d'Analytics, pas de base de données.

## Comportement

### Ce qui est envoyé

| Événement | Titre | Texte | Au toucher |
|---|---|---|---|
| Message privé | pseudo de l'expéditeur | « Nouveau message » | la conversation |
| Message vocal privé | pseudo de l'expéditeur | « Nouveau message vocal » | la conversation |
| Demande d'ami reçue | « Demande d'ami » | « X veut t'ajouter » | l'onglet Amis |
| Demande acceptée | « Demande acceptée » | « X et toi êtes amis » | l'onglet Amis |

- Une demande croisée est acceptée d'office : c'est l'auteur de la première demande qui
  reçoit « Demande acceptée ». Un refus ne prévient personne.
- Les messages d'une même conversation se remplacent au lieu de s'empiler.
- Ouvrir l'appli Android efface ses notifications affichées.
- Un message non remis au bout de 24 h est abandonné ; 7 jours pour les amis.

### Appli à l'écran

Pas de notification système : le bandeau in-app suffit. Les demandes d'ami n'en ont pas
aujourd'hui, donc on leur en ajoute un, avec un bouton « Voir » vers l'onglet Amis.

Quelqu'un qui a la web app sous les yeux et son téléphone en poche est aussi prévenu sur
le téléphone : c'est voulu, le serveur ne cherche pas à deviner quel appareil est regardé.

### Autorisation

- **Android** : demandée après la connexion ou l'inscription, et au premier lancement
  suivant la mise à jour pour ceux déjà connectés. Un refus n'est pas redemandé.
- **Web** : les navigateurs exigent un clic. Un petit bandeau masquable « Être prévenu des
  messages ? Activer » s'affiche aux comptes connectés. Masqué, il ne revient pas.
- **iPhone (web)** : Safari n'autorise les push qu'une fois le site ajouté à l'écran
  d'accueil. Le bandeau et les Réglages l'expliquent au lieu de proposer « Activer ».
- **Invités** : jamais sollicités, ils n'ont ni chat ni amis.

### Réglages

Une section « Notifications » avec deux interrupteurs, **Messages privés** et **Amis**,
actifs par défaut et propres à l'appareil. Selon l'état, elle affiche à la place un bouton
« Activer », ou une phrase si l'autorisation est bloquée ou le navigateur incompatible.

```
Notifications
  Messages privés                    [ON]
  Demandes d'ami                     [ON]
```

## Backend

- **Modèle `Device`** : `fid` (identifiant Firebase de l'appareil, unique), `user`,
  `platform` (`android` | `web`), `messages`, `friends` (booléens, vrais par défaut),
  `lastSeenAt` (index TTL de 90 jours, rafraîchi à chaque lancement de l'appli).
- **`PUT /api/users/devices`** (auth) : `{ fid, platform, messages?, friends? }`, crée ou met
  à jour, renvoie les préférences enregistrées. Si l'appareil appartenait à un autre compte,
  il change de propriétaire et ses préférences repartent par défaut.
- **`DELETE /api/users/devices`** (auth) : `{ fid }`, seulement si l'appareil est à l'appelant.
- `fid` validé comme chaîne de 1 à 256 caractères.
- **Service `push`** : une fonction par événement. Il cherche les appareils concernés, envoie
  avec `firebase-admin`, puis supprime ceux que Firebase déclare désinscrits.
- L'envoi n'est jamais attendu par la requête HTTP, et ses erreurs sont seulement journalisées.
- **Points d'appel** : `notifyNewMessage` (branche privée) dans `socket.service.ts` ;
  `sendFriendRequest` et `acceptFriendRequest` dans `user.controller.ts`.
- **Nouvel événement socket `notify_friend`** : `{ type: 'request' | 'accepted', username }`,
  vers la room personnelle du destinataire, pour le bandeau in-app.
- La suppression de compte supprime ses appareils.
- **Config** : `FIREBASE_SERVICE_ACCOUNT_PATH`, facultative. Absente, les push sont désactivés
  avec une ligne de log au démarrage ; le reste fonctionne (dev, tests, CI).

Données jointes à la notification : `type` (`message`, `friend_request`, `friend_accepted`),
et `roomName`, `senderId` pour un message.

## Flutter

- **`services/push_service.dart`** : seul fichier qui connaît Firebase. Autorisation,
  inscription, désinscription, préférences, et flux des notifications touchées. Si Firebase ne
  s'initialise pas ou n'est pas pris en charge (Linux, Windows, iOS), il se déclare
  indisponible et l'appli démarre normalement.
- **`SessionManager`** : inscrit l'appareil dans `openSession`, le retire dans `logout` avant
  la révocation du jeton. `clearLocalSession` le désinscrit auprès de Firebase, ce qui marche
  aussi quand la session a expiré. `main.dart` le réinscrit à la restauration de session.
- **Ouverture au toucher** : à froid comme à chaud. `MainScaffold` change d'onglet et
  `openChat` ouvre la conversation, sans l'empiler si elle est déjà affichée. Sans session, ou
  si l'ami n'est plus dans la liste, on arrive simplement sur l'écran habituel.
- **Android** : un canal « Messages et amis » d'importance haute créé dans `MainActivity`, une
  icône de notification monochrome tirée du logo, et la permission `POST_NOTIFICATIONS`.
- **Web** : `web/firebase-messaging-sw.js`. Il gère lui-même le clic (la doc FlutterFire ne
  garantit pas l'ouverture côté Dart sur le web) : il ramène l'onglet existant au premier plan
  et lui transmet les données, sinon il ouvre l'appli avec ces données dans l'URL. Il cohabite
  avec le service worker de Flutter grâce à une portée (`scope`) séparée.
- **Identité de la web app installée** : `apple-mobile-web-app-title` passe de `ru_project` à
  `MonCampus`, et la description « Projet info ru. » est remplacée. Sur iPhone, c'est ce nom
  qu'on voit sur l'écran d'accueil. Les icônes sont déjà corrigées à part.

## Contraintes

- Flutter 3.35.6 (local et CI) impose `firebase_core` 5.1.0 et `firebase_messaging` 17.0.1 :
  les versions suivantes demandent Flutter 3.44. On ne met pas Flutter à jour ici.
- Utiliser l'API FID (`register` / `onRegistered`, `fids` côté serveur) : l'API des
  « registration tokens », encore présente dans la plupart des tutoriels, est dépréciée.
- **Risque à lever en premier** : ces versions s'appuient sur Firebase BoM 35, alors que le
  projet est en Kotlin 2.1.0, AGP 8.9.1 et Java 1.8. Le premier pas du plan est un build APK
  avec les plugins ajoutés, avec montée de Kotlin ou AGP si nécessaire.
- Les imports propres au web doivent rester isolés, sinon les tests de widgets ne compilent
  plus sur la VM.

## Ce que Léo fait (guidé)

1. Créer le projet Firebase, **sans** Analytics.
2. Y ajouter l'appli Android `fr.pleasejustdoit.ru_project` et une appli web, puis récupérer
   `google-services.json`, la config web et la clé VAPID publique. Ces valeurs sont publiques
   par nature et vont dans le dépôt, la CI en a besoin.
3. Générer la clé privée du compte de service et la déposer sur le serveur à côté du `.env`,
   en `chmod 600`, avec la variable `FIREBASE_SERVICE_ACCOUNT_PATH`. **Jamais dans le dépôt** ;
   le nom du fichier est ajouté au `.gitignore`. Le `rsync` de la CI n'y touche pas.

Le backend peut être écrit et testé avant ces étapes ; les builds Flutter en dépendent.

## Tests

- **Backend** (Firebase simulé) : bon destinataire et jamais l'expéditeur, rien pour Global,
  préférences respectées, texte du message absent de l'envoi, changement de propriétaire d'un
  appareil, purge des désinscrits, message bien envoyé quand Firebase échoue ou manque.
- **Flutter** (service simulé) : inscription et désinscription selon la session, bandeau
  d'ami, ouverture du bon écran au toucher, états de la section Réglages.
- **À la main** : vrai téléphone Android (appli ouverte, en arrière-plan, fermée, écran
  verrouillé), Chrome et Firefox sur ordinateur, iPhone avec le site sur l'écran d'accueil si
  on en a un sous la main.

## Laissé au développeur

Découpage exact des fichiers, forme du bandeau web (reprendre celui du mode invité), libellés
secondaires. `CLAUDE.md` est à mettre à jour avec les routes, l'événement et la variable.
