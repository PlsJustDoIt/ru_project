# Notifications push (Android et web) — plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** prévenir d'un message privé ou d'une demande d'ami quand l'appli est fermée, sur Android et sur la web app.

**Architecture:** le backend garde la liste des appareils par utilisateur et envoie via Firebase Cloud Messaging, derrière une interface remplaçable en test. Côté Flutter, `PushService` porte toute la logique (session, préférences, touches) et ne parle à Firebase qu'à travers `PushGateway`, simulé en test.

**Tech Stack:** Express / Mongoose, `firebase-admin` 14.7.0, Flutter 3.35.6, `firebase_core` 5.1.0, `firebase_messaging` 17.0.1.

**Spec:** `docs/superpowers/specs/2026-12-22-notifications-push-design.md`

## Global Constraints

- Versions figées sans `^` : `firebase_core: 5.1.0`, `firebase_messaging: 17.0.1` (les suivantes exigent Flutter 3.44).
- API FID uniquement : `register()` / `onRegistered` / `unregister()` côté Flutter, `fids` côté serveur. Jamais `getToken` ni `tokens`.
- Le texte d'un message n'est jamais transmis à Firebase.
- Aucun push pour la room `Global`.
- Un échec de Firebase ne bloque, ne ralentit ni ne fait échouer aucune requête, ni le démarrage de l'appli.
- `package:web`, `dart:js_interop` et `firebase_messaging` ne sont importés que dans les fichiers de la tâche 8 (sinon les tests de widgets ne compilent plus).
- La clé privée du compte de service n'entre jamais dans le dépôt.
- `npx tsc --noEmit`, `eslint` et `flutter analyze` sans erreur ; tests backend avec les variables factices de `ci-cd.yml`.
- Libellés en français, tutoiement. Commits terminés par la ligne `Claude-Session`.

## Review Focus

1. Déconnexion pendant que l'inscription de l'appareil est en cours : l'appareil ne doit pas se réinscrire après coup. → tâche 6
2. Déconnexion hors ligne : Firebase injoignable, la désinscription est retentée au prochain lancement sans session. → tâche 6
3. Notification touchée quand l'expéditeur vient de devenir ami (liste locale périmée) : la liste est rechargée avant d'ouvrir la conversation. → tâche 7
4. Notification touchée avec une page empilée (Réglages, autre conversation) : la bonne conversation s'ouvre, le retour ramène à l'accueil. → tâche 7
5. `fid` envoyé sous forme d'objet (`{ "$ne": null }`) : 400, aucun appareil modifié ou supprimé. → tâche 2

---

### Task 1 : les plugins Firebase compilent

**Files:** `flutter/pubspec.yaml`, `flutter/pubspec.lock` ; si nécessaire `flutter/android/settings.gradle`, `flutter/android/app/build.gradle`.

- [ ] Ajouter les deux plugins aux versions figées, `flutter pub get`.
- [ ] `flutter build apk --release` et `flutter build web --release`. Attendu : les deux réussissent.
- [ ] En cas d'échec Android, monter le strict nécessaire (Kotlin, puis AGP, puis Java 17 dans `compileOptions` / `kotlinOptions`) et reconstruire. Noter dans le commit ce qui a bougé et pourquoi.
- [ ] `flutter test` vert (non-régression), commit `build(flutter): ajoute firebase_messaging`.

### Task 2 : enregistrer et oublier un appareil

**Files:** créer `backend/src/models/device.ts`, `backend/src/routes/user/device.service.ts`, `backend/src/routes/user/device.controller.ts`, `backend/src/routes/user/device.spec.ts` ; modifier `backend/src/routes/user/user.routes.ts`, `backend/src/routes/auth/auth.controller.ts` (`deleteUser`).

**Produces:**
- `Device` : `{ fid: string (unique), user: ObjectId (indexé), platform: 'android' | 'web', messages: boolean, friends: boolean, lastSeenAt: Date }`, index TTL sur `lastSeenAt` (90 × 86400 s).
- `registerDevice(userId, { fid, platform, messages?, friends? }): Promise<{ messages: boolean; friends: boolean }>`
- `removeDevice(userId, fid): Promise<void>`, `removeUserDevices(userId): Promise<void>`
- `PUT /api/users/devices` → 200 `{ messages, friends }` ; `DELETE /api/users/devices` → 200 dans tous les cas valides.

- [ ] Tests (`supertest`, modèle : `socket/chat.spec.ts`) :
  - première inscription → `{ messages: true, friends: true }` ;
  - `messages: false` puis nouvelle inscription sans préférence → `messages` reste `false`, `lastSeenAt` avance ;
  - même `fid` inscrit par Bob après Alice → un seul document, à Bob, préférences revenues à `true` ;
  - `DELETE` par Bob de l'appareil d'Alice → 200, l'appareil d'Alice existe toujours ;
  - `fid` absent, vide, de 257 caractères ou `{ "$ne": null }`, `platform: 'ios'`, `messages: 'oui'` → 400 `{ error: { message, field } }`, base inchangée ;
  - sans jeton → 401 ; suppression du compte → plus aucun appareil.
- [ ] Constater l'échec, implémenter. Deux inscriptions simultanées du même `fid` : réessayer une fois sur l'erreur Mongo 11000.
- [ ] Tests verts, commit `feat(backend): appareils pour les notifications push`.

### Task 3 : push des messages privés

**Files:** créer `backend/src/utils/push.ts`, `backend/src/utils/push.spec.ts` ; modifier `backend/src/config.ts`, `backend/src/server.ts`, `backend/src/routes/socket/socket.service.ts` (`notifyNewMessage`), `backend/src/routes/socket/chat.spec.ts`, `backend/package.json`, `.gitignore`.

**Consumes:** `Device` (tâche 2).

**Produces:**
```ts
type PushMessage = { fids: string[]; title: string; body: string; tag: string; ttlSeconds: number; data: Record<string, string> };
/** Renvoie les fids que Firebase déclare désinscrits. */
type PushSender = (message: PushMessage) => Promise<string[]>;
setPushSender(sender: PushSender | null): void;   // tests ; null = push désactivés
initPush(): void;                                 // server.ts, lit FIREBASE_SERVICE_ACCOUNT_PATH
// Ne rejettent jamais :
pushPrivateMessage(p: { recipientId; senderId; senderName; roomName; isAudio: boolean }): Promise<void>;
pushFriendRequest(p: { recipientId; senderId; senderName }): Promise<void>;
pushFriendAccepted(p: { recipientId; friendId; friendName }): Promise<void>;
```

| Fonction | Titre | Texte | `tag` | TTL | `data` | Préférence |
|---|---|---|---|---|---|---|
| message | pseudo | `Nouveau message` / `Nouveau message vocal` | `roomName` | 86400 | `type: message`, `roomName`, `senderId` | `messages` |
| demande | `Demande d'ami` | `X veut t'ajouter` | `friend_<senderId>` | 604800 | `type: friend_request` | `friends` |
| acceptée | `Demande acceptée` | `X et toi êtes amis` | `friend_<friendId>` | 604800 | `type: friend_accepted` | `friends` |

- [ ] Tests `push.spec.ts` avec un `PushSender` simulé : valeurs du tableau ; seuls les appareils du destinataire dont la préférence est active ; aucun appareil → pas d'appel ; plus de 500 appareils → plusieurs lots ; fids renvoyés supprimés de la base ; `PushSender` qui rejette → promesse résolue, erreur journalisée ; `null` → rien.
- [ ] Tests `chat.spec.ts` : message d'Alice à Bob → un push vers Bob, aucun vers Alice, et le contenu du message absent de `JSON.stringify` de l'appel ; Global → aucun push ; `PushSender` qui ne se résout jamais → la requête répond 201.
- [ ] Constater l'échec, installer `firebase-admin@14.7.0`, implémenter. Le vrai `PushSender` utilise `sendEachForMulticast({ fids, notification, data, android, webpush })` :
  - `android` : `priority: 'high'`, `ttl` en millisecondes, `notification: { channelId: 'messages', tag }` ;
  - `webpush` : en-tête `TTL`, `notification: { icon: '/icons/Icon-192.png', tag }` ;
  - désinscrit = `error.code === 'messaging/installation-id-not-registered'`.
- [ ] `initPush` : variable absente ou fichier illisible → `logger.warn`, push désactivés, le serveur démarre. Ajouter `firebase-service-account*.json` au `.gitignore`.
- [ ] Tests verts, `tsc` et `eslint`, commit `feat(backend): push des messages privés`.

### Task 4 : prévenir pour les demandes d'ami

**Files:** modifier `backend/src/routes/user/user.controller.ts` (`sendFriendRequest`, `acceptFriendRequest`) ; créer `backend/src/routes/user/friend-notify.spec.ts`.

**Consumes:** `pushFriendRequest`, `pushFriendAccepted` (tâche 3), `socketHandler.emitToUser`.

**Produces:** événement socket `notify_friend`, payload `{ type: 'request' | 'accepted', username: string }`.

- [ ] Tests (espion sur `emitToUser`, `PushSender` simulé) : demande → le destinataire reçoit `request` avec le pseudo du demandeur ; acceptation → le demandeur reçoit `accepted` avec le pseudo de l'accepteur ; demande croisée → l'auteur de la première reçoit `accepted`, personne ne reçoit `request` ; refus et demande en double → rien.
- [ ] Constater l'échec, implémenter après l'écriture en base, tests verts.
- [ ] Suite backend complète, commit `feat(backend): prévient des demandes d'ami`.

### Task 5 : bandeau in-app des demandes d'ami

**Files:** modifier `flutter/lib/services/chat_connection.dart`, `flutter/lib/providers/notification_provider.dart`, `flutter/lib/widgets/main_scaffold.dart`, `flutter/lib/main.dart` ; tests `chat_connection_test.dart`, `notification_provider_test.dart`, `main_scaffold_test.dart`.

**Consumes:** `notify_friend` (tâche 4).

**Produces:**
- `class FriendNotified { final bool accepted; final String username; }` dans `chat_event.dart`, hors de `ChatEvent` (pas de room).
- `ChatConnection.friendEvents` et `NotificationProvider.friendBanners` : `Stream<FriendNotified>`.
- `const String kFriendsTabLabel = 'Amis'` et `NotificationProvider.currentRoom` (`String?`).

- [ ] Tests : payload valide → événement ; payload invalide → ignoré sans exception ; `notify_friend` retiré à la fermeture de la socket ; bandeau « X veut t'ajouter en ami » ou « X et toi êtes amis », bouton « Voir » qui ouvre l'onglet Amis, absent si on y est déjà.
- [ ] Constater l'échec, implémenter. Sur `accepted`, `main.dart` recharge `friendService.getFriends()` dans `UserProvider`, pour que la conversation apparaisse dans Messages.
- [ ] Tests verts, commit `feat(flutter): bandeau des demandes d'ami`.

### Task 6 : `PushService` et la session

**Files:** créer `flutter/lib/services/push/push_gateway.dart`, `flutter/lib/services/push/push_service.dart`, `flutter/test/push_service_test.dart` ; modifier `flutter/lib/services/session_manager.dart`, `flutter/lib/main.dart`.

**Consumes:** routes de la tâche 2.

**Produces:**
```dart
enum PushStatus { unsupported, needsHomeScreen, notAsked, denied, granted }

abstract class PushGateway {           // implémentation réelle : tâche 8
  String get platform;                 // 'android' | 'web'
  bool get needsUserGesture;           // vrai sur le web
  Future<bool> init();                 // faux = indisponible, ne lève jamais
  Future<PushStatus> status();
  Future<PushStatus> requestPermission();
  Future<String> register();           // renvoie le fid
  Future<void> unregister();
  Stream<String> get fids;             // changements de fid
  Stream<Map<String, dynamic>> get taps;
  Future<Map<String, dynamic>?> initialTap();
}
class NoPushGateway implements PushGateway {}  // toujours unsupported

class PushTap { final String type; final String? roomName; final String? senderId; }

class PushService extends ChangeNotifier {
  PushService({required Dio dio, required PushGateway gateway});
  PushStatus get status;
  bool get messagesEnabled;
  bool get friendsEnabled;
  bool get showPrompt;                 // bandeau web
  Future<void> init({required bool hasSession});
  Future<void> openSession();
  Future<void> closeSession({required bool tellServer});
  Future<void> enable();
  Future<bool> setPreferences({bool? messages, bool? friends});
  Future<void> dismissPrompt();
  PushTap? takePendingTap();           // consomme ; notifyListeners à chaque nouveau tap
}
```
Clés `SharedPreferences` : `push_asked`, `push_registered`, `push_prompt_dismissed`.

- [ ] Tests (gateway et adaptateur Dio simulés) :
  - Android, jamais demandé → permission demandée une fois, puis `PUT` avec `fid` et `platform` ; refusé → pas de `PUT`, pas de nouvelle demande au lancement suivant ;
  - web, jamais demandé → `openSession` ne demande rien, `showPrompt` vrai ; `enable()` appelle `requestPermission` avant tout `await` (exigence de Safari) ; `dismissPrompt` persiste ;
  - `needsHomeScreen` → `showPrompt` vrai, `enable()` sans effet ; `unsupported` → rien, `init` ne lève pas ;
  - nouveau `fid` pendant la session → nouveau `PUT`, préférences conservées ;
  - `closeSession(tellServer: true)` → `DELETE` puis `unregister` ; `false` → `unregister` seul ;
  - `closeSession` pendant un `register` en attente → aucun `PUT` ensuite, `unregister` appelé (Review Focus 1) ;
  - `unregister` qui échoue → `push_registered` reste vrai, et `init(hasSession: false)` réessaie (Review Focus 2) ;
  - serveur ou Firebase muet → `closeSession` rend la main en 3 s au plus ;
  - `setPreferences` en échec → valeur précédente rétablie, renvoie `false` ;
  - `data` sans `type` connu → ignoré ; `takePendingTap` ne rend un tap qu'une fois.
- [ ] Constater l'échec, implémenter (compteur de session pour ignorer les réponses tardives), tests verts.
- [ ] `SessionManager` : `openSession` appelle `pushService.openSession()` en dernier, sans l'attendre ; `logout` appelle `closeSession(tellServer: true)` avant `authService.logout()` ; `clearLocalSession` appelle `closeSession(tellServer: false)`. `main.dart` : `init` puis `openSession` si connecté, sans retarder `runApp`, avec `NoPushGateway` pour l'instant.
- [ ] `flutter test` et `flutter analyze`, commit `feat(flutter): service de notifications push`.

### Task 7 : ouverture au toucher, réglages, bandeau web

**Files:** créer `flutter/lib/widgets/push_prompt.dart`, `flutter/lib/widgets/push_settings.dart`, `flutter/test/push_ui_test.dart` ; modifier `flutter/lib/widgets/main_scaffold.dart`, `flutter/lib/widgets/settings_widget.dart`.

**Consumes:** `PushService`, `PushTap` (tâche 6) ; `openChat`, `NotificationProvider.currentRoom`, `kFriendsTabLabel`.

**Produces:** `PushPrompt` et `PushSettingsSection`, sans paramètre, lisant `PushService?` par `Provider`.

Textes fixés :
- bandeau : `Être prévenu des messages, même appli fermée ?`, boutons `Activer` et `Masquer` ;
- bandeau et réglages si `needsHomeScreen` : `Pour recevoir les notifications sur iPhone, ajoute MonCampus à l'écran d'accueil : bouton Partager, puis « Sur l'écran d'accueil ».` ;
- réglages : `Notifications`, `Messages privés`, `Demandes d'ami` ;
- `denied` : `Les notifications sont bloquées. Autorise-les dans les réglages de ton téléphone ou de ton navigateur.` ;
- `unsupported` : `Les notifications ne sont pas disponibles sur cet appareil.`

- [ ] Tests d'ouverture :
  - tap `message` → onglet Messages et conversation de l'expéditeur, y compris si le tap précède la construction du `MainScaffold` (lancement à froid) ;
  - conversation déjà affichée → rien n'est empilé ;
  - page empilée → pile ramenée à la racine avant l'ouverture (Review Focus 4) ;
  - expéditeur absent de la liste → `getFriends` rechargé, puis ouverture ; toujours absent ou erreur réseau → onglet Messages (Review Focus 3) ;
  - tap `friend_*` → onglet Amis ; mode invité → ignoré.
- [ ] Tests d'affichage : chaque `PushStatus` dans les réglages ; bandeau visible seulement connecté et si `showPrompt` ; interrupteur en échec → retour à l'état précédent et message `Échec de la mise à jour`.
- [ ] Constater l'échec, implémenter. L'écran Réglages devient défilant, la section ajoutée pouvant dépasser sur un petit écran.
- [ ] Tests verts, commit `feat(flutter): réglages et ouverture des notifications`.

### Task 8 : branchement Firebase (Android et web)

**Prérequis, avec Léo :** projet Firebase sans Analytics ; appli Android `fr.pleasejustdoit.ru_project` et appli web ; `google-services.json`, config web, clé VAPID publique.

**Files:** créer `flutter/android/app/google-services.json`, `flutter/lib/firebase_options.dart`, `flutter/lib/services/push/firebase_push_gateway.dart`, `flutter/lib/services/push/web_push_bridge.dart` (+ `web_push_bridge_stub.dart`, `web_push_bridge_web.dart`, choisis par `import … if (dart.library.js_interop) …` ; le dépôt n'a pas d'autre exemple de ce montage), `flutter/web/firebase-messaging-sw.js`, `flutter/android/app/src/main/res/drawable/ic_notification.xml` ; modifier `flutter/android/settings.gradle`, `flutter/android/app/build.gradle`, `AndroidManifest.xml`, `MainActivity.kt`, `flutter/web/index.html`, `flutter/web/manifest.json`, `flutter/lib/main.dart`.

**Produces:** `createPushGateway(): PushGateway` par import conditionnel ; `NoPushGateway` hors Android et web.

- [ ] Android : permission `POST_NOTIFICATIONS` ; métadonnées `default_notification_channel_id` = `messages`, `default_notification_icon` = `@drawable/ic_notification`, `default_notification_color` = `#E11D2E` ; canal `messages` « Messages et amis » (`IMPORTANCE_HIGH`) créé dans `onCreate` ; `NotificationManager.cancelAll()` dans `onResume`.
- [ ] Service worker : `notificationclick` enregistré **avant** `importScripts` de Firebase (sinon Firebase l'écrase). Il ferme la notification, ramène un onglet existant au premier plan et lui envoie `{ pushTap: data }` par `postMessage`, sinon ouvre `/?push=<type>&room=<roomName>&sender=<senderId>`. Les données sont dans `event.notification.data.FCM_MSG.data`, à confirmer dans le navigateur.
- [ ] Pont web : `taps` depuis `navigator.serviceWorker`, `initialTap` depuis `Uri.base` puis nettoyage de l'URL (un rechargement ne doit pas rouvrir la conversation) ; `needsHomeScreen` = iOS hors mode `standalone`.
- [ ] `index.html` : `apple-mobile-web-app-title` = `MonCampus` ; description de `index.html` et `manifest.json` = `L'appli du campus : menus du RU, amis, chat et bus.`
- [ ] `flutter test`, `flutter analyze`, builds APK et web. Commit `feat(flutter): notifications push via Firebase`.

### Task 9 : essai réel, documentation, PR

- [ ] Backend local avec la clé du compte de service : `FIREBASE_SERVICE_ACCOUNT_PATH` dans `backend/.env`.
- [ ] Chrome, deux comptes : onglet visible → bandeau seul ; onglet caché puis fermé → notification système ; clic → bonne conversation ; déconnexion → plus rien.
- [ ] Avec Léo, sur un vrai téléphone Android : premier plan, arrière-plan, appli fermée, écran verrouillé ; Firefox ; iPhone si disponible. Consigner ce qui n'a pas pu être testé.
- [ ] `CLAUDE.md` : modèle `Device`, routes, `notify_friend`, `FIREBASE_SERVICE_ACCOUNT_PATH`, `PushService`, nombre de tests ; roadmap mise à jour. `swagger.yaml` : les deux routes.
- [ ] Commandes préparées pour Léo : dépôt de la clé à côté du `.env` de prod, `chmod 600`, variable. À faire **avant** la fusion ; sinon l'API démarre simplement sans push.
- [ ] Suites complètes backend et Flutter, puis PR unique (favicon comprise).
