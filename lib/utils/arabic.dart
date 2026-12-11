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
