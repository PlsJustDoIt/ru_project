import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ru_project/services/push/web_push_bridge.dart';
import 'package:web/web.dart' as web;

WebPushBridge createWebPushBridge() => _BrowserPushBridge();

class _BrowserPushBridge implements WebPushBridge {
  @override
  bool get needsHomeScreen {
    final navigator = web.window.navigator;
    final agent = navigator.userAgent;
    // Un iPad récent se présente comme un Mac, mais tactile.
    final isIos = RegExp('iPhone|iPad|iPod').hasMatch(agent) ||
        (agent.contains('Macintosh') && navigator.maxTouchPoints > 1);
    return isIos &&
        !web.window.matchMedia('(display-mode: standalone)').matches;
  }

  @override
  late final Stream<Map<String, dynamic>> taps = _listenToServiceWorker();

  Stream<Map<String, dynamic>> _listenToServiceWorker() {
    final controller = StreamController<Map<String, dynamic>>.broadcast();
    // Absent hors HTTPS (sauf localhost) et dans certains modes privés.
    if (!web.window.navigator.has('serviceWorker')) return controller.stream;
    web.window.navigator.serviceWorker.addEventListener(
      'message',
      (web.MessageEvent event) {
        final data = event.data.dartify();
        final tap = data is Map ? data['pushTap'] : null;
        if (tap is Map) controller.add(Map<String, dynamic>.from(tap));
      }.toJS,
    );
    return controller.stream;
  }

  @override
  Map<String, dynamic>? takeInitialTap() {
    final uri = Uri.parse(web.window.location.href);
    final data = pushDataFromUri(uri);
    if (data != null) {
      web.window.history.replaceState(
          web.window.history.state, '', uriWithoutPushData(uri).toString());
    }
    return data;
  }
}
