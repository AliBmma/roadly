import 'dart:io' show Platform;

import 'package:flutter_tts/flutter_tts.dart';

import '../config.dart';

/// Spoken turn-by-turn guidance using the phone's text-to-speech engine.
class VoiceService {
  final FlutterTts _tts = FlutterTts();
  bool muted = false;
  bool _ready = false;

  Future<void> init() async {
    try {
      await _tts.setLanguage(AppConfig.language == 'ar' ? 'ar' : 'en-US');
      await _tts.setSpeechRate(AppConfig.language == 'ar' ? 0.45 : 0.5);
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

  Future<void> speak(String text) async {
    if (muted || text.isEmpty) return;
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
