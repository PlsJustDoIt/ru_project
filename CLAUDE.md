# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

ru_project is a French university restaurant (RU) companion app: a Flutter mobile frontend + Node.js/Express/TypeScript backend with MongoDB. Features include restaurant menus (CROUS XML feed), real-time chat (Socket.IO), interactive floor maps with sectors, friend system, bus schedules (Ginko API), and bug reporting.

## Development Commands

### Backend (`cd backend`)
```bash
npx tsx watch src/server.ts    # Dev server with file watching (port 5000)
npm run build                  # TypeScript compilation to dist/
npm test                       # Run all Jest tests
npm run test:unit              # Unit tests only
npm run test:e2e               # E2E tests
```

### Flutter (`cd flutter`)
```bash
flutter pub get                # Install dependencies
flutter run                    # Run app (VS Code launch recommended)
flutter build apk              # Build Android APK
```

### Environment
Backend requires `.env` in `backend/` with: `MONGO_URI`, `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, `GINKO_API_KEY`, `NODE_ENV`. Optional: `FIREBASE_SERVICE_ACCOUNT_PATH` (absolute path of the Firebase service account key, git-ignored; absent or invalid = push disabled, everything else works), `CORS_ORIGINS`, `TRUST_PROXY` (default `loopback` — the API sits behind nginx; without it every client shares the proxy IP for rate limiting).

## Architecture

### Backend (`backend/src/`)
- **Entry**: `server.ts` (DB connect, Socket.IO init) → `app.ts` (Express middleware, route mounting)
- **Routes** (`routes/`): Organized by domain — `auth/`, `user/`, `socket/`, `ru/`, `ginko/`, `sector/`. Each has controller + service files. All prefixed under `/api/`.
- **Models** (`models/`): Mongoose schemas — User (bcrypt-hashed passwords, role-based), Room, Message, Sector (auto-increment sectorId per restaurant), Restaurant, BugReport, FriendRequest, SectorSession, Device (one row per FCM installation id `fid`: owner, platform, `messages`/`friends` preferences, TTL on `lastSeenAt`).
- **Auth**: JWT access + refresh token pattern. Middleware in `middleware/` verifies tokens. Rate limiting (per IP, sized for a shared campus IP): 600 req/min; login counts failures only (10 per IP+account, 100 per IP / 15 min); register 50 / 15 min. The admin process only limits its own login.
- **Real-time**: `utils/socket.ts` — SocketHandler class manages Socket.IO connections, user online tracking, room-based messaging.
- **Admin**: AdminJS dashboard with Mongoose adapter (User, BugReport, Sector resources). Custom React components in `components/`.
- **External APIs**: CROUS menu XML (`xml2js` parsing), Ginko bus API (`axios`).
- **Push**: `utils/push.ts` — Firebase Cloud Messaging through `firebase-admin`, addressed by installation id (`fids`, never `tokens`). `initPush()` runs at startup; sends never throw and never block a request; unregistered devices are deleted. The message text is never sent to Google (« Nouveau message » only), and Global never pushes.
- **File uploads**: Multer + Sharp for image compression (avatars, bug screenshots).
- **Config**: `config.ts` resolves paths differently for dev vs production (dist/ offset).

### Flutter (`flutter/lib/`)
- **Entry**: `main.dart` — services are instantiated manually and injected into a `MultiProvider`. `ChangeNotifierProvider`: `UserProvider`, `RestaurantProvider`, `ChatConnection`, `NotificationProvider`. Plain `Provider`: the services + `SecureStorage` + `ApiClient` + `SessionManager`.
- **Session**: `services/session_manager.dart` is the single place that opens (`openSession` after login/register) and closes (`logout`, `clearLocalSession`, `leaveGuestMode`) a session — tokens, guest RU, chat socket, unread counters, user state. Never clear these piecemeal.
- **Navigation**: `navigation/app_navigation.dart` owns `navigatorKey` and `goToHome` / `goToGuestHome` / `goToWelcome`, which replace the whole stack (use them for every session transition, never `pushReplacement`).
- **State**: Provider pattern with ChangeNotifier (`providers/`). `UserProvider.init()` runs at startup to restore session, load friends, and the user's restaurant.
- **Services** (`services/`): `api_client.dart` wraps Dio with JWT interceptor (refresh on 401 / 403 « Invalid or expired token », never on `/auth/*`; concurrent refreshes share one call; retries once; a refused refresh token calls `onSessionExpired` → `SessionManager.clearLocalSession` + welcome). Domain services: auth, user, friend, restaurant, socket, ginko, feedback. All share the one Dio instance from `ApiClient`.
- **Chat client**: `services/chat_connection.dart` = the single persistent Socket.IO connection (token in handshake `auth`; on an auth `connect_error` it refreshes the token and reopens once; on every (re)connect it replays the last `join_*` and emits `ChatResynced` so the open screen reloads history). `widgets/chat_ui.dart` (`openChat` / `ChatPage` / `ChatUi`) renders a room with `flutter_chat_ui` v2: one `InMemoryChatController` (chronological), optimistic send with sending/sent/error statuses + retry, long-press to copy/delete own messages, scroll-up pagination (`before`), sender name + avatar in Global. `widgets/inbox_widget.dart` lists Global + friends with live previews.
- **Push client** (`services/push/`): `PushService` holds all the logic (permission, registration, preferences, pending tap) behind the `PushGateway` interface; `FirebasePushGateway` is the only file that talks to Firebase (FID API: `register()` / `onRegistered`, never `getToken`). Opened and closed by `SessionManager`. A tap is consumed by `MainScaffold._openPendingTap`. Web: `web/firebase-messaging-sw.js` handles background pushes and clicks; `requestPermission` must be the first thing called in the tap handler (Safari). On Safari the worker briefly shows a notification even when the app is visible, because WebKit revokes subscriptions after silent pushes (not yet checked on a real iPhone). Logout tells our server outside the Firebase queue, since blocked Firebase scripts hang without an error. Android: channel `messages` created in `MainActivity`, and `firebase_messaging_installation_id_enabled=true` in the manifest is required for registration. `firebase_core` 5.1.0 / `firebase_messaging` 17.0.1 are pinned (newer ones need Flutter 3.44).
- **Token storage**: `flutter_secure_storage` for encrypted token persistence.
- **Widgets** (`widgets/`): `main_scaffold.dart` is the main view; tabs come from `navigation/main_destinations.dart` — connected: Carte, Menu, Messages, Amis, Plus (Profil, Bus, Réglages, Debug in dev, Déconnexion); guest (`kGuestDestinations`): Carte, Menu, Bus, plus an account menu (se connecter / créer un compte avec le RU pré-rempli / changer de RU / quitter le mode invité) and a dismissible guest banner. Auth screens in `welcome/` (`LoginPage`, `RegisterWidget`, `AuthFormWidget`).
- **Config** (`config.dart`): Switches API URLs based on `kReleaseMode` (production vs development).
- **Localization**: French (FR) — Material & Cupertino delegates.
- **Font**: Marianne (custom).

## Features

Each feature maps to a Flutter tab/screen and a backend route domain.

- **Auth & account** (`welcome/`, `auth/`): register / login / logout, JWT access (1h) + refresh (7d) tokens, token refresh, account deletion (also deletes the avatar file). Passwords bcrypt-hashed (salt 10) via a Mongoose `pre('save')` hook; credentials validated 3–32 chars.
- **Restaurant menus** (Menu tab, `ru/`): pulls the live CROUS BFC feed (`webservices-v2.crous-mobile.fr:8080/feed/bfc/externe/`) — `resto.xml` for the catalog, `menu.xml` for the meals — parses it (`xml2js`) and serves only today-and-later menus. Menus are **per restaurant**: `GET /api/ru/menus?restaurantId=rXXX` (CROUS id, default `r135`). Caching: each restaurant's menus live **1 day** in `node-cache`; the shared raw feed is re-fetched at most hourly. If the feed is unreachable, falls back to the local `menus.xml` fixture.
- **Restaurant catalog & selection**: the catalog lives in Mongo and is refreshed from `resto.xml` only when stale (**≥ 3 months**, based on `updatedAt`; forced sync: `POST /api/ru/restaurants/sync`, auth). Startup calls `syncRestaurantsFromCrous()` (skips if fresh). All ~46 CROUS restaurants are upserted keyed by their official `restaurantId` (unique index; extra fields `type`/`zone`). `GET /api/ru/restaurants` exposes them (public). `lat`/`lon` come from the feed (optional; a catalog with no coordinates at all is resynced at startup). Users pick a RU at registration / guest onboarding / settings on a map or searchable list (`widgets/restaurant_selector/`: `flutter_map` + OpenStreetMap tiles, clustered pins, optional approximate location via `LocationService`, never sent to the server; short names only there, `name` stays the raw CROUS title); register and `PUT /users/update-restaurant` accept **both** the CROUS id (`r135`) and a Mongo ObjectId. `/me` returns the CROUS id as `restaurantId`. The Menu tab follows the selected RU (listener on `RestaurantProvider`).
- **Interactive floor map & sector "check-in"** (Map tab, `sector/` + `ru/`): a restaurant has numbered **sectors** (auto-incremented `sectorId` per restaurant via `mongoose-sequence`). A user "sits" in a sector for a chosen duration (`SectorSession` with `expiresAt` TTL) and can see which **friends** are currently in each sector. Sessions auto-expire. Backend exposes friends-only and all-users variants of sector occupancy.
- **Friend system** (Friends tab, `user/`): user search (relevance-scored: exact > prefix > substring > Levenshtein distance), send / accept / decline friend requests, remove friend. Sending a request when a reverse request already exists auto-accepts (mutual). Friendship is stored as a symmetric `friends[]` array on both users.
- **Real-time chat** (Messages tab, `socket/`): Socket.IO with JWT auth at handshake. A persistent **Global** room (all users) plus 1-to-1 **private rooms** (deterministic name = sorted `userId_userId`). Access is enforced by `resolveRoomForUser` (`socket.service.ts`): Global is open to every account, a private room only to its two participants, and a missing private room is created on the fly only if both users are friends. Messages persisted in Mongo; history = 50 most recent, paginated with `before`. Text 1–2000 chars, audio messages via `send-audio`. Delete-one: author or admin/moderator only; delete-all: participants for a private room, staff only for Global. Every socket joins a personal room `user:<id>` (multi-device); presence = `SocketHandler.connectedUsers` (`Map<userId, Set<socketId>>`).
- **Push notifications** (Android + web, `user/device.*`, `utils/push.ts`): private messages, friend requests and accepted requests, even with the app closed. One system notification per conversation; app in the foreground = in-app banner only. Two preferences per device in Settings (messages, friends). Permission is asked once on Android, and through a dismissible banner on the web. On iPhone, only the web app added to the home screen (iOS 16.4+). Logout and account deletion remove the device.
- **Bus schedules** (Bus tab, `ginko/`): queries the Ginko (Besançon transit) API for next departures at a stop, grouped by line → destination. `GET /api/ginko/info`.
- **Profile** (Profile tab, `user/`): update username / password / status, upload avatar (Multer → Sharp JPEG compression). Statuses: "en ligne", "au ru", "absent".
- **Bug reporting / feedback** (bug icon, `feedback` package + `user/`): in-app `BetterFeedback` overlay lets users annotate a screenshot; submitted via `POST /api/users/send-bug-report` with app version + platform. Open to guests (`optionalAuth`: anonymous without token, 403 on an invalid token; dedicated limiter 10 / 15 min). Reports are reviewed in the AdminJS dashboard.
- **Debug tab**: only shown in development (`Config.env == "development"`).
- **Android home-screen widget « Menu du RU »** (`lib/services/menu_home_widget.dart` + `android/app/src/main/kotlin/.../MenuWidget*.kt`, via `home_widget`): resizable 4×3 widget showing the selected RU's menu as a category | dishes table, with ◀ ▶ day arrows (after 14h it defaults to tomorrow) and a refresh button. The app pushes the API URL, CROUS id, RU name and menus into the `home_widget` SharedPreferences (all String values) on startup and on every RU change; the widget then refreshes itself from the public `GET /api/ru/menus` when its cache is > 3h old. Settings has an « Ajouter le widget » button (`requestPinWidget`).

### API reference (all under `/api`, JWT-protected unless noted)
- `auth/`: `POST /register` (public ; `restaurantId` optionnel : id CROUS `rXXX` ou ObjectId), `POST /login` (public ; identifiants faux → 401 `{ error: { message: 'Invalid credentials', field: 'password' } }`), `POST /token` (refresh), `POST /logout`, `DELETE /delete-account`
- `users/`: `GET /me` (`restaurantId` = id CROUS), `PUT /update-username|update-password|update-status|update-restaurant`, `PUT /update-profile-picture` (multipart), `GET /friends`, `GET /search?query=`, `DELETE /remove-friend`, `GET /friend-requests`, `POST /send-friend-request|accept-friend-request|decline-friend-request`, `POST /send-bug-report` (multipart, token optionnel), `PUT /devices` (body `{ fid, platform: 'android'|'web', messages?, friends? }` → `{ messages, friends }`), `DELETE /devices` (body `{ fid }`)
- `ru/`: `GET /` (api doc, public), `GET /menus?restaurantId=rXXX`, `GET /restaurants` (catalogue CROUS complet, id officiel exposé), `POST /restaurants/sync` (auth, re-sync forcé), `GET /:restaurantId` (accepte ObjectId ou id CROUS), `GET /:restaurantId/info`, `GET /:restaurantId/sectors`, `GET /:restaurantId/sectors-sessions` (friends), `GET /:restaurantId/sectors-sessions/all`
- `sectors/`: `POST /join/:sectorId` (body: `duration`), `POST /leave/:sectorId`, `GET /:sectorId/friends`
- `socket/` (chat REST side): `POST /send-message`, `POST /send-audio` (multipart), `GET /messages?roomName=&before=` (→ `{ messages, hasMore }`), `GET /conversations`, `DELETE /delete-message?roomName=&messageId=`, `DELETE /delete-all-messages?roomName=` — 403 when the user has no access to the room
- `ginko/`: `GET /info`
- Other: `GET /api/health`, `GET /api/uploads/*` (static files), `/admin` (AdminJS), `/api-docs` (Swagger), `/test-socket`

### Socket.IO events
- Auth: JWT passed via `handshake.auth.token` (or query), verified against `JWT_ACCESS_SECRET`; `socket.data.userId` set on success.
- Client → server: `join_global_room`, `join_room` (payload: `{ participants: [userId, userId] }` — exactement 2, l'émetteur doit en faire partie), `leave_room`.
- Server → client: `room_joined`, `room_left`, `receive_message` (`{ roomName, message }`), `notify_message` (`{ roomName, message }`, cross-room, pour les non-lus), `notify_friend` (`{ type: 'request'|'accepted', username }`), `receive_delete_message` (`{ roomName, messageId }`), `receive_delete_all_messages` (`{ roomName }`), `userOffline`, `error`. Room events go to everyone in the room except the sender's own sockets (`io.to(room).except('user:<id>')`). Message payload: `id, content, username, userId, avatarUrl, createdAt, audioUrl?, duration?`.
- The Socket.IO admin UI (`instrument`) is only enabled outside production.

### Data Flow
1. Flutter `ApiClient` (Dio) → Express routes → MongoDB (Mongoose)
2. Real-time: Flutter `socket_io_client` ↔ Express Socket.IO (JWT auth at handshake)
3. Token refresh: Dio interceptor catches 401 → calls refresh endpoint → retries original request → on failure, logs out user

## Testing
- Backend tests: Jest + ts-jest, `.spec.ts` files colocated with routes + `src/tests/`. ESM module support configured in `jest.config.js`. As of 2026-12-22: **248 tests pass across 28 suites**, and `tsc --noEmit` is clean. Tests use `mongodb-memory-server` + `supertest` and need the CI env vars (`NODE_ENV=test`, dummy `MONGO_URI` / JWT secrets / `GINKO_API_KEY`, see `ci-cd.yml`). Chat access rules are covered end-to-end in `routes/socket/chat.spec.ts`.
- Flutter tests (`flutter/test/`, `flutter test`): 119 tests — chat connection (fake socket), notifications, push (fake gateway), session, message model, providers, navigation scaffold (incl. guest mode).
- CI/CD : `.github/workflows/ci-cd.yml` — sur chaque PR : tests + builds (APK téléchargeable dans l'artefact `app-release` du run), **sans** déploiement. À chaque push `main` : tests Jest + build backend, analyse Flutter + builds APK/web, puis déploiement par **artefacts** (rsync du JS compilé + bundle web vers le serveur ; aucun build ni git sur le serveur, `npm ci --omit=dev` + `pm2 restart` seulement). Web servi sur `ru.leomaugeri.fr`, API derrière `api.ru.leomaugeri.fr`. Secret unique requis : `SSH_PRIVATE_KEY` (constant serveur en dur dans le workflow).
- Lint: backend `eslint` (flat config, TS + stylistic), Flutter `flutter analyze` (flutter_lints). Coverage and lint debt are tracked in `AUDIT.md`.

## Key Conventions
- Backend route pattern: `routes/{domain}/controller.ts` + `routes/{domain}/service.ts`
- API responses use consistent error format with field-level error info
- User statuses: "en ligne", "au ru", "absent"
- User roles: "user", "admin", "moderator"
- Socket events follow room-based broadcasting pattern
- Image uploads are compressed via Sharp before storage

> A standalone code/security audit lives in `AUDIT.md` (root). Keep it separate from this file.
