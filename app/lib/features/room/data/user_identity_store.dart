import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_theme.dart';

/// Stores local-only user preferences (display name, avatar color, server URL,
/// manual A/V sync offset, theme preset, and opt-in notices). No accounts exist in v1.
@immutable
class UserSettings {
  const UserSettings({
    required this.displayName,
    required this.avatarColor,
    required this.serverUrl,
    this.manualOffsetMs = 0,
    this.autoDuck = true,
    this.firstRunAccepted = false,
    this.youtubeOptInAccepted = false,
    this.ytDlpEnabled = false,
    this.ytDlpPath = '',
    this.ytDlpNoticeAccepted = false,
    this.floatingChatOpacity = 0.72,
    this.floatingChatCorner = FloatingChatCorner.bottomLeft,
    this.themePreset = AppThemePreset.amber,
  });

  final String displayName;
  final String avatarColor;
  final String serverUrl;
  final int manualOffsetMs;
  final bool autoDuck;
  final bool firstRunAccepted;
  final bool youtubeOptInAccepted;
  final bool ytDlpEnabled;
  final String ytDlpPath;
  final bool ytDlpNoticeAccepted;
  final double floatingChatOpacity;
  final FloatingChatCorner floatingChatCorner;
  final AppThemePreset themePreset;

  UserSettings copyWith({
    String? displayName,
    String? avatarColor,
    String? serverUrl,
    int? manualOffsetMs,
    bool? autoDuck,
    bool? firstRunAccepted,
    bool? youtubeOptInAccepted,
    bool? ytDlpEnabled,
    String? ytDlpPath,
    bool? ytDlpNoticeAccepted,
    double? floatingChatOpacity,
    FloatingChatCorner? floatingChatCorner,
    AppThemePreset? themePreset,
  }) {
    return UserSettings(
      displayName: displayName ?? this.displayName,
      avatarColor: avatarColor ?? this.avatarColor,
      serverUrl: serverUrl ?? this.serverUrl,
      manualOffsetMs: manualOffsetMs ?? this.manualOffsetMs,
      autoDuck: autoDuck ?? this.autoDuck,
      firstRunAccepted: firstRunAccepted ?? this.firstRunAccepted,
      youtubeOptInAccepted: youtubeOptInAccepted ?? this.youtubeOptInAccepted,
      ytDlpEnabled: ytDlpEnabled ?? this.ytDlpEnabled,
      ytDlpPath: ytDlpPath ?? this.ytDlpPath,
      ytDlpNoticeAccepted: ytDlpNoticeAccepted ?? this.ytDlpNoticeAccepted,
      floatingChatOpacity: floatingChatOpacity ?? this.floatingChatOpacity,
      floatingChatCorner: floatingChatCorner ?? this.floatingChatCorner,
      themePreset: themePreset ?? this.themePreset,
    );
  }
}

enum FloatingChatCorner {
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

class UserIdentityStore {
  UserIdentityStore._();

  static const _kName = 'sw_display_name';
  static const _kColor = 'sw_avatar_color';
  static const _kServer = 'sw_server_url';
  static const _kOffset = 'sw_manual_offset_ms';
  static const _kAutoDuck = 'sw_auto_duck';
  static const _kFirstRun = 'sw_first_run_accepted';
  static const _kYtOptIn = 'sw_yt_opt_in';
  static const _kYtDlpEnabled = 'sw_ytdlp_enabled';
  static const _kYtDlpPath = 'sw_ytdlp_path';
  static const _kYtDlpNotice = 'sw_ytdlp_notice';
  static const _kFloatOpacity = 'sw_float_opacity';
  static const _kFloatCorner = 'sw_float_corner';
  static const _kThemePreset = 'sw_theme_preset';

  /// Strictly non-blue, non-purple, non-pink warm & natural avatar swatches.
  static const avatarPalette = [
    '#F59E0B', // Amber
    '#E53935', // Scarlet
    '#F97316', // Tangerine
    '#22C55E', // Emerald
    '#84CC16', // Olive Lime
    '#EAB308', // Gold
    '#D97706', // Bronze
    '#A1A1AA', // Zinc Silver
  ];

  static const _deprecatedColors = {
    '#6C63FF',
    '#7C6BFF',
    '#00BCD4',
    '#00D2FF',
    '#E91E63',
    '#FF4D6D',
    '#9C27B0',
    '#B56BFF',
    '#03A9F4',
    '#38BDF8',
  };

  static Future<UserSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    var color = prefs.getString(_kColor);
    if (color == null || color.isEmpty || _deprecatedColors.contains(color)) {
      color = avatarPalette[Random().nextInt(avatarPalette.length)];
      await prefs.setString(_kColor, color);
    }

    final cornerIdx = (prefs.getInt(_kFloatCorner) ?? 2)
        .clamp(0, FloatingChatCorner.values.length - 1);
    final presetIdx = (prefs.getInt(_kThemePreset) ?? 0)
        .clamp(0, AppThemePreset.values.length - 1);
    final preset = AppThemePreset.values[presetIdx];
    AppTheme.themeNotifier.value = preset;

    return UserSettings(
      displayName: prefs.getString(_kName) ?? 'Viewer',
      avatarColor: color,
      serverUrl: prefs.getString(_kServer) ?? 'http://127.0.0.1:3000',
      manualOffsetMs: prefs.getInt(_kOffset) ?? 0,
      autoDuck: prefs.getBool(_kAutoDuck) ?? true,
      firstRunAccepted: prefs.getBool(_kFirstRun) ?? false,
      youtubeOptInAccepted: prefs.getBool(_kYtOptIn) ?? false,
      ytDlpEnabled: prefs.getBool(_kYtDlpEnabled) ?? false,
      ytDlpPath: prefs.getString(_kYtDlpPath) ?? '',
      ytDlpNoticeAccepted: prefs.getBool(_kYtDlpNotice) ?? false,
      floatingChatOpacity: prefs.getDouble(_kFloatOpacity) ?? 0.72,
      floatingChatCorner: FloatingChatCorner.values[cornerIdx],
      themePreset: preset,
    );
  }

  static Future<void> save(UserSettings s) async {
    AppTheme.themeNotifier.value = s.themePreset;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kName, s.displayName);
    await prefs.setString(_kColor, s.avatarColor);
    await prefs.setString(_kServer, s.serverUrl);
    await prefs.setInt(_kOffset, s.manualOffsetMs);
    await prefs.setBool(_kAutoDuck, s.autoDuck);
    await prefs.setBool(_kFirstRun, s.firstRunAccepted);
    await prefs.setBool(_kYtOptIn, s.youtubeOptInAccepted);
    await prefs.setBool(_kYtDlpEnabled, s.ytDlpEnabled);
    await prefs.setString(_kYtDlpPath, s.ytDlpPath);
    await prefs.setBool(_kYtDlpNotice, s.ytDlpNoticeAccepted);
    await prefs.setDouble(_kFloatOpacity, s.floatingChatOpacity);
    await prefs.setInt(_kFloatCorner, s.floatingChatCorner.index);
    await prefs.setInt(_kThemePreset, s.themePreset.index);
  }
}
