/// Place categories shown as buttons in search (restaurants, cafés, malls…).
/// Same list as the website (web/app.js CATS).
class PlaceCategory {
  final String id, nameAr, nameEn, emoji;
  final List<String> kinds; // OpenStreetMap-style kinds, e.g. amenity=cafe
  final List<String> words; // words inside other kinds (Overture categories)
  const PlaceCategory(this.id, this.nameAr, this.nameEn, this.emoji, this.kinds, this.words);
}

const placeCategories = <PlaceCategory>[
  PlaceCategory('restaurant', 'مطاعم', 'Restaurants', '🍽️',
      ['amenity=restaurant', 'amenity=fast_food', 'amenity=food_court'],
      ['restaurant', 'fast_food', 'burger', 'pizza', 'shawarma', 'kebab', 'grill', 'eatery', 'food_court', 'diner']),
  PlaceCategory('cafe', 'كوفي', 'Coffee', '☕',
      ['amenity=cafe'],
      ['cafe', 'coffee', 'tea']),
  PlaceCategory('sweets', 'حلويات ومخابز', 'Sweets & bakeries', '🍰',
      ['shop=bakery', 'shop=pastry', 'shop=confectionery', 'amenity=ice_cream', 'shop=ice_cream'],
      ['bakery', 'dessert', 'pastry', 'ice_cream', 'sweet', 'juice']),
  PlaceCategory('mall', 'مولات', 'Malls', '🛍️',
      ['shop=mall', 'shop=department_store'],
      ['shopping_center', 'mall', 'department_store']),
  PlaceCategory('market', 'أسواق', 'Groceries', '🛒',
      ['shop=supermarket', 'shop=convenience', 'amenity=marketplace', 'shop=greengrocer', 'shop=butcher'],
      ['supermarket', 'grocery', 'convenience', 'market', 'butcher']),
  PlaceCategory('fuel', 'محطات وقود', 'Fuel', '⛽',
      ['amenity=fuel', 'amenity=charging_station'],
      ['gas_station', 'fuel', 'ev_charging']),
  PlaceCategory('hospital', 'مستشفيات', 'Hospitals', '🏥',
      ['amenity=hospital', 'healthcare=hospital', 'building=hospital'],
      ['hospital']),
  PlaceCategory('clinic', 'عيادات', 'Clinics', '🩺',
      ['amenity=clinic', 'amenity=doctors', 'amenity=dentist', 'healthcare=clinic', 'healthcare=doctor', 'healthcare=dentist'],
      ['clinic', 'doctor', 'dentist', 'medical', 'laboratory', 'health_care', 'diagnostic', 'surgery', 'outpatient', 'womens_care', 'physician']),
  PlaceCategory('pharmacy', 'صيدليات', 'Pharmacies', '💊',
      ['amenity=pharmacy', 'healthcare=pharmacy', 'shop=chemist'],
      ['pharmacy', 'drugstore']),
  PlaceCategory('hotel', 'فنادق', 'Hotels', '🏨',
      ['tourism=hotel', 'tourism=motel', 'tourism=guest_house', 'tourism=hostel', 'tourism=apartment'],
      ['hotel', 'motel', 'resort', 'hostel']),
  PlaceCategory('bank', 'مصارف وصرّافات', 'Banks & ATMs', '🏦',
      ['amenity=bank', 'amenity=atm', 'amenity=bureau_de_change', 'amenity=money_transfer'],
      ['bank', 'atm', 'money_transfer', 'exchange', 'financial']),
  PlaceCategory('mosque', 'جوامع ودور عبادة', 'Mosques', '🕌',
      ['amenity=place_of_worship'],
      ['mosque', 'worship', 'religious', 'church', 'shrine']),
  PlaceCategory('park', 'حدائق ومتنزهات', 'Parks', '🌳',
      ['leisure=park', 'leisure=garden', 'leisure=playground', 'leisure=amusement_arcade', 'tourism=theme_park'],
      ['park', 'garden', 'playground', 'amusement']),
  PlaceCategory('education', 'مدارس وجامعات', 'Schools', '🎓',
      ['amenity=school', 'amenity=university', 'amenity=college', 'amenity=kindergarten'],
      ['school', 'university', 'college', 'kindergarten', 'preschool', 'place_of_learning', 'education', 'library', 'institute']),
  PlaceCategory('car', 'خدمات السيارات', 'Car services', '🔧',
      ['shop=car_repair', 'shop=tyres', 'amenity=car_wash', 'shop=car', 'shop=car_parts', 'craft=car_repair', 'amenity=car_rental'],
      ['auto_repair', 'auto_dealer', 'car_dealer', 'car_wash', 'car_rental', 'tire', 'automotive', 'auto_']),
  PlaceCategory('parking', 'مواقف', 'Parking', '🅿️',
      ['amenity=parking'],
      ['parking']),
  PlaceCategory('gym', 'رياضة', 'Sports', '🏋️',
      ['leisure=fitness_centre', 'leisure=sports_centre', 'leisure=stadium', 'leisure=pitch'],
      ['gym', 'fitness', 'stadium', 'sport']),
  PlaceCategory('fashion', 'ملابس', 'Clothes', '👕',
      ['shop=clothes', 'shop=shoes', 'shop=jewelry', 'shop=bag', 'shop=boutique'],
      ['clothing', 'fashion', 'shoe', 'jewelry', 'boutique']),
  PlaceCategory('phones', 'موبايلات', 'Phones', '📱',
      ['shop=mobile_phone', 'shop=electronics', 'shop=computer'],
      ['mobile_phone', 'electronics', 'computer']),
  PlaceCategory('beauty', 'حلاقة وتجميل', 'Beauty', '💇',
      ['shop=hairdresser', 'shop=beauty', 'shop=cosmetics'],
      ['barber', 'hair', 'beauty', 'salon', 'cosmetic']),
  PlaceCategory('home', 'بناء وأثاث', 'Home & hardware', '🛋️',
      ['shop=hardware', 'shop=furniture', 'shop=doityourself', 'shop=paint', 'shop=electrical', 'shop=houseware', 'shop=carpet'],
      ['hardware', 'furniture', 'home_improvement', 'building_supply', 'carpet', 'houseware']),
  PlaceCategory('government', 'دوائر حكومية', 'Government', '🏛️',
      ['office=government', 'amenity=townhall', 'amenity=police', 'amenity=courthouse', 'amenity=fire_station', 'amenity=post_office'],
      ['government', 'police', 'court', 'post_office']),
];

final Map<String, String> _byKind = {
  for (final c in placeCategories)
    for (final k in c.kinds) k: c.id,
};

// Longest words first, so "parking" is not taken for "park".
final List<MapEntry<String, String>> _words = [
  for (final c in placeCategories)
    for (final w in c.words) MapEntry(w, c.id),
]..sort((a, b) => b.key.length.compareTo(a.key.length));

PlaceCategory? categoryById(String id) {
  for (final c in placeCategories) {
    if (c.id == id) return c;
  }
  return null;
}

/// Category id for a place kind ('' when none).
String categoryOf(String kind) {
  if (kind.isEmpty) return '';
  final hit = _byKind[kind];
  if (hit != null) return hit;
  if (kind.startsWith('overture=') || kind.startsWith('shop=') || kind.startsWith('amenity=')) {
    final v = kind.split('=').last;
    for (final w in _words) {
      if (v.contains(w.key)) return w.value;
    }
  }
  return '';
}
