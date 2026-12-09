import 'dart:io';

import 'package:flutter/services.dart';

/// Invokes Android Picture-in-Picture via [MainActivity]'s MethodChannel.
class PipService {
  PipService._();

  static const MethodChannel _channel =
      MethodChannel('app.syncwatch.syncwatch/pip');

  static Future<bool> isSupported() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isPipSupported');
      return res ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> enterPip({int width = 16, int height = 9}) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('enterPip', {
        'width': width,
        'height': height,
      });
      return res ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
