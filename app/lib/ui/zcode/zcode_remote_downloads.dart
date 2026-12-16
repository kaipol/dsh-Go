import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../web/web_view_guard.dart';
import 'zcode_remote_link.dart';

/// Android's DownloadListener is not exposed by webview_flutter. This bridge
/// attaches only to the selected ZCode WebView and handles direct same-origin
/// HTTPS attachments. Preview transfers intentionally fail closed.
class ZCodeRemoteDownloads {
  ZCodeRemoteDownloads({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('dsh/zcode-remote');

  final MethodChannel _channel;

  Future<bool> attach(WebViewController controller, ZCodeRemoteLink link) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    final id = WebViewGuard.identifierOf(controller);
    if (id == null) return false;
    try {
      return await _channel.invokeMethod<bool>('attachDownloads', {'webViewId': id, 'url': link.raw}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void navigation(WebViewController controller) {
    final id = WebViewGuard.identifierOf(controller);
    if (id != null) unawaited(_invoke('cancelPage', id));
  }

  void detach(WebViewController controller) {
    final id = WebViewGuard.identifierOf(controller);
    if (id != null) unawaited(_invoke('detachDownloads', id));
  }

  Future<void> _invoke(String method, int id) async {
    try {
      await _channel.invokeMethod<void>(method, {'webViewId': id});
    } on Object {
      // Teardown is best effort; native still checks the live page and activity.
    }
  }
}
