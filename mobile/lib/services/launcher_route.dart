import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges Android/iOS launcher shortcuts (`eatinformed/open`) into the shell
/// without pulling in legacy home-widget rendering or fitness state.
class LauncherRoute {
  LauncherRoute._();

  static const _channel = MethodChannel('eatinformed/open');

  static bool get _supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static void listenOpen(void Function(String route) onOpen) {
    if (!_supported) return;
    _channel.setMethodCallHandler((call) async {
      final route = call.arguments;
      if (call.method == 'open' && route is String) onOpen(route);
    });
  }

  static Future<String?> takeOpen() async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<String>('take');
    } catch (_) {
      return null;
    }
  }
}
