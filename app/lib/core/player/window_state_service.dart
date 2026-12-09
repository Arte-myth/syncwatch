import 'dart:io';
import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// Manages Windows desktop window minimum size, bounds persistence, and
/// native fullscreen toggling via `window_manager` (nativeapi).
class WindowStateService {
  WindowStateService._();

  static const String _kX = 'win_bounds_x';
  static const String _kY = 'win_bounds_y';
  static const String _kW = 'win_bounds_w';
  static const String _kH = 'win_bounds_h';

  static const Size minSize = Size(640, 400);

  /// Applies minimum window size and restores last saved bounds on Windows.
  static Future<void> initialize() async {
    if (!Platform.isWindows) return;
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;

    window.minimumSize = minSize.toNative();

    final prefs = await SharedPreferences.getInstance();
    final x = prefs.getDouble(_kX);
    final y = prefs.getDouble(_kY);
    final w = prefs.getDouble(_kW);
    final h = prefs.getDouble(_kH);
    if (x != null && y != null && w != null && h != null && w >= 640 && h >= 400) {
      window.bounds = Rect.fromLTWH(x, y, w, h).toNative();
    }
  }

  /// Saves current window bounds on Windows (skipped while fullscreen).
  static Future<void> saveBounds() async {
    if (!Platform.isWindows) return;
    final window = WindowManager.instance.getCurrent();
    if (window == null || window.isFullScreen) return;

    final rect = window.bounds.toRect();
    if (rect.width < minSize.width || rect.height < minSize.height) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kX, rect.left);
    await prefs.setDouble(_kY, rect.top);
    await prefs.setDouble(_kW, rect.width);
    await prefs.setDouble(_kH, rect.height);
  }

  /// Sets Windows native fullscreen state.
  static void setFullscreen(bool fullscreen) {
    if (!Platform.isWindows) return;
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    window.isFullScreen = fullscreen;
  }

  /// Reads current Windows native fullscreen state.
  static bool isFullscreen() {
    if (!Platform.isWindows) return false;
    return WindowManager.instance.getCurrent()?.isFullScreen ?? false;
  }
}
