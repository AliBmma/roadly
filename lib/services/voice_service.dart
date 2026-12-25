import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_tts/flutter_tts.dart';

import '../config.dart';

/// Spoken turn-by-turn guidance using the phone's text-to-speech engine.
class VoiceService {
  final FlutterTts _tts = FlutterTts();
  bool muted = false;
  bool _ready = false;

  // While an alert sound plays, directions wait and are spoken after it.
  bool _holding = false;
  String? _pending;
  Timer? _holdTimeout;

  /// Pauses directions (e.g. while the wrong-road sound plays).
  void hold({Duration max = const Duration(seconds: 5)}) {
    _holding = true;
    _holdTimeout?.cancel();
    _holdTimeout = Timer(max, release); // safety: never block for long
  }

  /// Resumes directions and speaks the latest one that was waiting.
  void release() {
    _holdTimeout?.cancel();
    if (!_holding) return;
    _holding = false;
    final next = _pending;
    _pending = null;
    if (next != null) speak(next);
  }

  Future<void> init() async {
    try {
      final ar = AppConfig.language == 'ar';
      await _tts.setLanguage(ar ? 'ar' : 'en-US');
      if (Platform.isIOS) {
        await _pickBestIosVoice(ar ? 'ar' : 'en');
        // iOS speaks faster than Android at the same rate value.
        await _tts.setSpeechRate(ar ? 0.48 : 0.5);
      } else {
        await _tts.setSpeechRate(ar ? 0.45 : 0.5);
      }
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(false);
      if (Platform.isIOS) {
        // Speak over music and keep talking when the screen is locked.
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.duckOthers,
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
          ],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      }
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  /// Apple's default Arabic voice is the small, robotic "compact" one.
  /// Use the best installed voice instead: Premium > Enhanced > default.
  Future<void> _pickBestIosVoice(String lang) async {
    try {
      final voices = await _tts.getVoices;
      if (voices is! List) return;
      Map<String, String>? best;
      var bestScore = -1;
      for (final v in voices) {
        if (v is! Map) continue;
        final locale = (v['locale'] ?? '').toString().toLowerCase();
        if (!locale.startsWith(lang)) continue;
        final quality = (v['quality'] ?? '').toString().toLowerCase();
        final name = (v['name'] ?? '').toString();
        var score = quality.contains('premium')
            ? 3
            : quality.contains('enhanced')
                ? 2
                : 1;
        // Prefer a Saudi/Gulf or standard Arabic voice for Iraqi drivers.
        if (lang == 'ar' && (locale.contains('sa') || locale == 'ar-001')) {
          score = score * 10 + 1;
        } else {
          score = score * 10;
        }
        if (score > bestScore) {
          bestScore = score;
          best = {'name': name, 'locale': (v['locale'] ?? '').toString()};
        }
      }
      if (best != null) await _tts.setVoice(best);
    } catch (_) {}
  }

  Future<void> speak(String text) async {
    if (muted || text.isEmpty) return;
    if (_holding) {
      _pending = text; // keep only the newest instruction
      return;
    }
    if (!_ready) await init();
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
