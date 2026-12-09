import 'package:shared_preferences/shared_preferences.dart';

/// Persists per-file local playback resume positions via [SharedPreferences].
class ResumeStore {
  ResumeStore(this._prefs);

  final SharedPreferences _prefs;

  static const String _prefix = 'syncwatch_resume_';
  static const int _minResumeSeconds = 5;
  static const double _maxCompletionFraction = 0.95;

  /// Saves [position] for [fileKey]. Clears the saved entry if playback is
  /// near the start (<5 s) or effectively finished (>=95 % of [duration]).
  Future<void> savePosition(
    String fileKey,
    Duration position,
    Duration duration,
  ) async {
    final key = '$_prefix$fileKey';
    if (duration <= Duration.zero || position.inSeconds < _minResumeSeconds) {
      await _prefs.remove(key);
      return;
    }

    final fraction = position.inMilliseconds / duration.inMilliseconds;
    if (fraction >= _maxCompletionFraction) {
      await _prefs.remove(key);
      return;
    }

    await _prefs.setInt(key, position.inMilliseconds);
  }

  /// Returns a previously saved resume position for [fileKey], or `null`.
  Duration? loadPosition(String fileKey) {
    final ms = _prefs.getInt('$_prefix$fileKey');
    if (ms == null || ms <= 0) return null;
    return Duration(milliseconds: ms);
  }

  /// Clears saved resume position for [fileKey].
  Future<void> clearPosition(String fileKey) async {
    await _prefs.remove('$_prefix$fileKey');
  }
}
