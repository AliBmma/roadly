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
    'aerodrome': 'مطار',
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
