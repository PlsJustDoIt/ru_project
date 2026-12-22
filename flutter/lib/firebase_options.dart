import 'package:firebase_core/firebase_core.dart';

/// Config web du projet Firebase « mon-campus ». Valeurs publiques par nature
/// (envoyées à chaque navigateur) ; à garder identiques dans
/// `web/firebase-messaging-sw.js`. Android lit `google-services.json`.
const FirebaseOptions kFirebaseWebOptions = FirebaseOptions(
  apiKey: 'AIzaSyAkuKyE0eg_zI9SBzBCT2yKzsZ3ftMhZXk',
  authDomain: 'mon-campus-36826.firebaseapp.com',
  projectId: 'mon-campus-36826',
  storageBucket: 'mon-campus-36826.firebasestorage.app',
  messagingSenderId: '192434454554',
  appId: '1:192434454554:web:ccf1a33bd603ec647491a3',
);

/// Clé publique Web Push (console Firebase > Cloud Messaging).
const String kFirebaseVapidKey =
    'BJUME-GGE20LkjH2QZjJdAOJy5JnFFevO_HHF0uE8KAR5yVjJSjebe7RlHieu_1v7u435xzAS5LEkNPDPGXQGSA';
