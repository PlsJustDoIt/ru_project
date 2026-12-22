/// État des notifications système sur cet appareil.
enum PushStatus {
  /// Plateforme ou navigateur incompatible, ou Firebase indisponible.
  unsupported,

  /// iPhone : possible seulement une fois le site ajouté à l'écran d'accueil.
  needsHomeScreen,
  notAsked,
  denied,
  granted,
}

/// Couture testable au-dessus de Firebase Messaging.
abstract class PushGateway {
  /// 'android' ou 'web', tel qu'attendu par le backend.
  String get platform;

  /// L'autorisation ne peut être demandée que depuis un clic (navigateurs).
  bool get needsUserGesture;

  /// Prépare Firebase. Renvoie false si indisponible ; ne lève jamais.
  Future<bool> init();
  Future<PushStatus> status();
  Future<PushStatus> requestPermission();

  /// Inscrit l'appareil auprès de Firebase et renvoie son identifiant (fid).
  Future<String> register();
  Future<void> unregister();

  /// Nouveaux identifiants attribués par Firebase en cours de route.
  Stream<String> get fids;

  /// Données des notifications touchées, appli déjà lancée.
  Stream<Map<String, dynamic>> get taps;

  /// Données de la notification qui a lancé l'appli, s'il y en a une.
  Future<Map<String, dynamic>?> initialTap();
}

/// Plateformes sans push (Linux, Windows, iOS natif).
class NoPushGateway implements PushGateway {
  const NoPushGateway();

  @override
  String get platform => '';
  @override
  bool get needsUserGesture => false;
  @override
  Future<bool> init() async => false;
  @override
  Future<PushStatus> status() async => PushStatus.unsupported;
  @override
  Future<PushStatus> requestPermission() async => PushStatus.unsupported;
  @override
  Future<String> register() => throw UnsupportedError('push indisponibles');
  @override
  Future<void> unregister() async {}
  @override
  Stream<String> get fids => const Stream.empty();
  @override
  Stream<Map<String, dynamic>> get taps => const Stream.empty();
  @override
  Future<Map<String, dynamic>?> initialTap() async => null;
}
