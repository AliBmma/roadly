import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App language. Arabic is the default; the choice is saved on the phone.
class L10n {
  static final ValueNotifier<bool> arabic = ValueNotifier<bool>(true);

  static bool get ar => arabic.value;

  /// Language code used for Mapbox directions and text-to-speech.
  static String get code => ar ? 'ar' : 'en';

  static const _key = 'lang_ar';

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      arabic.value = p.getBool(_key) ?? true;
    } catch (_) {}
  }

  static Future<void> setArabic(bool value) async {
    arabic.value = value;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_key, value);
    } catch (_) {}
  }
}

/// Picks the Arabic or English text for the current language.
String tr(String arabic, String english) => L10n.ar ? arabic : english;
