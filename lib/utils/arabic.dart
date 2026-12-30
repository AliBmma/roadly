/// Normalises Arabic (and Latin) text so that searches ignore spelling
/// variants: أ/إ/آ → ا, ة → ه, ى → ي, ؤ → و, ئ → ي, no diacritics or tatweel.
String normalizeSearch(String input) {
  final b = StringBuffer();
  for (final r in input.toLowerCase().runes) {
    // Diacritics (tashkeel), Quranic marks and tatweel.
    if ((r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640) continue;
    switch (r) {
      case 0x0623: // أ
      case 0x0625: // إ
      case 0x0622: // آ
      case 0x0671: // ٱ
        b.writeCharCode(0x0627); // ا
        break;
      case 0x0629: // ة
        b.writeCharCode(0x0647); // ه
        break;
      case 0x0649: // ى
      case 0x0626: // ئ
        b.writeCharCode(0x064A); // ي
        break;
      case 0x0624: // ؤ
        b.writeCharCode(0x0648); // و
        break;
      default:
        // Arabic-Indic digits → Latin digits.
        if (r >= 0x0660 && r <= 0x0669) {
          b.writeCharCode(0x30 + (r - 0x0660));
        } else if (r == 0x2D || r == 0x5F || r == 0x2C || r == 0x060C || r == 0x2E) {
          b.write(' ');
        } else {
          b.writeCharCode(r);
        }
    }
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Removes the Arabic definite article so "المنصور" also matches "منصور".
String stripArticle(String word) =>
    word.length > 3 && word.startsWith('ال') ? word.substring(2) : word;

/// Arabic label for an OpenStreetMap feature kind such as "amenity=hospital".
String kindLabelAr(String kind) {
  final v = kind.contains('=') ? kind.split('=').last : kind;
  const labels = {
    'hospital': 'مستشفى',
    'clinic': 'عيادة',
    'doctors': 'عيادة',
    'pharmacy': 'صيدلية',
    'restaurant': 'مطعم',
    'fast_food': 'مطعم وجبات سريعة',
    'cafe': 'مقهى',
    'bank': 'مصرف',
    'atm': 'صراف آلي',
    'fuel': 'محطة وقود',
    'school': 'مدرسة',
    'university': 'جامعة',
    'college': 'كلية',
    'kindergarten': 'روضة',
    'place_of_worship': 'مكان عبادة',
    'mosque': 'جامع',
    'police': 'شرطة',
    'fire_station': 'دفاع مدني',
    'parking': 'موقف سيارات',
    'marketplace': 'سوق',
    'supermarket': 'سوبرماركت',
    'mall': 'مول',
    'bakery': 'مخبز',
    'clothes': 'ملابس',
    'mobile_phone': 'موبايلات',
    'electronics': 'إلكترونيات',
    'car_repair': 'تصليح سيارات',
    'car': 'معرض سيارات',
    'hotel': 'فندق',
    'museum': 'متحف',
    'park': 'حديقة',
    'stadium': 'ملعب',
    'sports_centre': 'مركز رياضي',
    'pitch': 'ملعب',
    'government': 'دائرة حكومية',
    'townhall': 'بلدية',
    'embassy': 'سفارة',
    'suburb': 'منطقة',
    'district': 'قضاء',
    'subdistrict': 'ناحية',
    'helipad': 'مهبط مروحيات',
    'charging_station': 'شحن سيارات كهربائية',
    'neighbourhood': 'محلة',
    'quarter': 'حي',
    'city': 'مدينة',
    'town': 'بلدة',
    'village': 'قرية',
    'aerodrome': 'مطار',
    'station': 'محطة',
    'bus_station': 'كراج',
    'residential': 'سكني',
    'primary': 'شارع رئيسي',
    'secondary': 'شارع',
    'tertiary': 'شارع',
    'trunk': 'طريق سريع',
    'motorway': 'طريق سريع',
    'residential_road': 'شارع',
    'unclassified': 'شارع',
    'service': 'طريق',
    'living_street': 'زقاق',
    'footway': 'ممشى',
    'bridge': 'جسر',
  };
  if (kind.startsWith('highway')) return labels[v] ?? 'شارع';
  return labels[v] ?? '';
}

/// Extra Arabic words (incl. Iraqi dialect) that should find a place type,
/// e.g. typing "بنزينخانة" finds fuel stations.
String kindSynonymsAr(String kind) {
  final v = kind.contains('=') ? kind.split('=').last : kind;
  const syn = {
    'hospital': 'مستشفى مشفى مستشفيات طوارئ',
    'clinic': 'عيادة عيادات طبيب دكتور مجمع طبي',
    'doctors': 'عيادة طبيب دكتور',
    'dentist': 'طبيب اسنان عيادة اسنان',
    'pharmacy': 'صيدلية صيدليات دواء',
    'fuel': 'محطة وقود بنزينخانة بانزينخانة كازية بنزين',
    'place_of_worship': 'جامع مسجد حسينية كنيسة',
    'restaurant': 'مطعم مطاعم اكل',
    'fast_food': 'مطعم وجبات سريعة سندويش شاورما برغر',
    'cafe': 'مقهى كافيه كوفي قهوة كافي',
    'bank': 'مصرف بنك',
    'atm': 'صراف الي',
    'school': 'مدرسة مدارس',
    'university': 'جامعة كلية',
    'college': 'كلية معهد',
    'kindergarten': 'روضة حضانة',
    'hotel': 'فندق فنادق',
    'park': 'حديقة متنزه منتزه',
    'mall': 'مول مولات',
    'supermarket': 'سوبرماركت ماركت اسواق',
    'convenience': 'ماركت دكان اسواق',
    'marketplace': 'سوق اسواق',
    'police': 'شرطة مركز شرطة',
    'fire_station': 'دفاع مدني اطفاء',
    'bakery': 'مخبز فرن صمون خبز',
    'car_repair': 'تصليح سيارات فيتر كراج تصليح',
    'car': 'معرض سيارات وكالة',
    'mobile_phone': 'موبايلات هواتف',
    'bus_station': 'كراج موقف باصات',
    'aerodrome': 'مطار مطارات',
    'district': 'قضاء',
    'subdistrict': 'ناحية',
    'stadium': 'ملعب',
    'pitch': 'ملعب ساحة',
    'government': 'دائرة حكومية وزارة',
    'embassy': 'سفارة',
    'museum': 'متحف',
    'parking': 'موقف كراج وقوف',
    'bridge': 'جسر',
  };
  return syn[v] ?? '';
}

const _arToLatin = {
  'ب': 'b', 'ت': 't', 'ث': 't', 'ج': 'j', 'ح': 'h', 'خ': 'kh', 'د': 'd',
  'ذ': 'z', 'ر': 'r', 'ز': 'z', 'س': 's', 'ش': 'sh', 'ص': 's', 'ض': 'd',
  'ط': 't', 'ظ': 'z', 'غ': 'gh', 'ف': 'f', 'ق': 'k', 'ك': 'k', 'ل': 'l',
  'م': 'm', 'ن': 'n', 'ه': 'h', 'گ': 'g', 'چ': 'ch', 'پ': 'p', 'ڤ': 'v',
  // vowels / weak letters are dropped: ا و ي ى ء ع
};

String _collapse(String s) {
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i == 0 || s[i] != s[i - 1]) b.write(s[i]);
  }
  return b.toString();
}

/// Consonant "skeleton" of an Arabic word in Latin letters, so that
/// English spellings match: خلود → khld, and "Khiloud" → khld too.
String arabicSkeleton(String normalizedWord) {
  var w = normalizedWord;
  if (w.endsWith('ه')) w = w.substring(0, w.length - 1); // ة/ه ending ≈ "a"
  final b = StringBuffer();
  for (final ch in w.split('')) {
    b.write(_arToLatin[ch] ?? '');
  }
  return _collapse(b.toString());
}

/// Same skeleton for a word typed in Latin letters.
String latinSkeleton(String word) {
  var w = word.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  if (w.startsWith('al') && w.length > 4) w = w.substring(2); // Al-
  if (w.startsWith('el') && w.length > 4) w = w.substring(2);
  w = w
      .replaceAll('th', 't')
      .replaceAll('dh', 'z')
      .replaceAll('q', 'k')
      .replaceAll('c', 'k')
      .replaceAll('x', 'ks')
      .replaceAll('kk', 'k')
      .replaceAll('ch', 'ch');
  if (w.endsWith('h') && !w.endsWith('kh') && !w.endsWith('sh') && !w.endsWith('gh')) {
    w = w.substring(0, w.length - 1);
  }
  w = w.replaceAll(RegExp('[aeiouwy]'), '');
  return _collapse(w);
}

bool isLatinWord(String w) => RegExp('[a-z]').hasMatch(w);

/// English words for common Arabic place words, so "Apartment Complex",
/// "Hospital", "Mosque"... find Arabic-only names.
const arabicToEnglishWords = {
  'مجمع': 'complex compound',
  'سكني': 'residential apartment apartments housing',
  'شقق': 'apartments flats',
  'مستشفي': 'hospital',
  'جامع': 'mosque',
  'مسجد': 'mosque',
  'حسينيه': 'husseiniya',
  'مدرسه': 'school',
  'ثانويه': 'secondary high school',
  'جامعه': 'university',
  'كليه': 'college',
  'سوق': 'market souq',
  'شارع': 'street st road',
  'جسر': 'bridge',
  'حي': 'district hay neighborhood',
  'مطعم': 'restaurant',
  'فندق': 'hotel',
  'صيدليه': 'pharmacy',
  'مول': 'mall',
  'حديقه': 'park garden',
  'ساحه': 'square',
  'مركز': 'center centre',
  'شركه': 'company',
  'مصرف': 'bank',
  'بنك': 'bank',
  'مطار': 'airport',
  'محطه': 'station',
  'عماره': 'building',
  'بنايه': 'building',
  'برج': 'tower',
  'مقهي': 'cafe coffee',
  'كافيه': 'cafe coffee',
  'ملعب': 'stadium',
  'نادي': 'club',
  'وزاره': 'ministry',
  'دائره': 'office department',
};

/// Words people type around what they want ("اريد اروح الى …", "وين اقرب …",
/// "take me to …"): ignored when matching names.
const queryFillerWords = {
  'اريد', 'ابي', 'ابغي', 'اروح', 'نروح', 'روح', 'ودني', 'وديني', 'خذني',
  'وين', 'شلون', 'الى', 'الي', 'لل', 'لـ', 'في', 'عند', 'من', 'على', 'يم', 'يمي',
  'جنب', 'جنبي', 'هنا', 'اكو', 'موجود', 'مكان', 'محل',
  'take', 'me', 'to', 'the', 'go', 'want', 'where', 'is', 'a', 'an', 'in', 'at',
  'find', 'show', 'please',
};

/// Words that mean "the nearest one" → sort strongly by distance.
const nearWords = {
  'اقرب', 'قريب', 'قريبه', 'القريب', 'نزدي', 'nearest', 'near', 'closest',
  'nearby', 'around',
};

/// Loose form for typo matching: letters Iraqis often swap sound the same.
final _looseCache = <String, String>{};

String looseArabic(String w) => _looseCache[w] ??= _loose(w);

String _loose(String w) {
  const m = {
    'ظ': 'ض', 'ذ': 'ز', 'ث': 'س', 'ص': 'س', 'ط': 'ت', 'ق': 'ك', 'گ': 'ك',
    'چ': 'ج', 'ة': 'ه', 'ى': 'ي', 'ع': 'ا', 'ء': '', 'ئ': 'ي', 'ؤ': 'و',
  };
  final b = StringBuffer();
  for (final ch in w.split('')) {
    b.write(m[ch] ?? ch);
  }
  return b.toString();
}
