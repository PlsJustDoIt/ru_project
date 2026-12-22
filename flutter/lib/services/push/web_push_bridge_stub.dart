import 'package:ru_project/services/push/web_push_bridge.dart';

WebPushBridge createWebPushBridge() => _NoWebPushBridge();

/// Hors navigateur : rien à faire.
class _NoWebPushBridge implements WebPushBridge {
  @override
  bool get needsHomeScreen => false;
  @override
  Stream<Map<String, dynamic>> get taps => const Stream.empty();
  @override
  Map<String, dynamic>? takeInitialTap() => null;
}
