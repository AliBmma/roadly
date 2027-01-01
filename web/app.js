/* ودّيني · Waddini — web version (Mapbox GL JS). Ai Cell. */
(() => {
  'use strict';
  const CFG = window.WADDINI || {};
  const TOKEN = CFG.token || '';
  const BBOX = [38.79, 29.06, 48.80, 37.39]; // Iraq
  const HOME = [44.3661, 33.3152];
  const $ = (id) => document.getElementById(id);

  // ------------------------------------------------------------------ language
  let lang = localStorage.getItem('w.lang') || 'ar';
  const tr = (ar, en) => (lang === 'ar' ? ar : en);
  function applyLang() {
    document.documentElement.lang = lang;
    document.documentElement.dir = lang === 'ar' ? 'rtl' : 'ltr';
    document.querySelectorAll('[data-ar]').forEach((el) => {
      el.textContent = el.dataset[lang];
    });
    document.querySelectorAll('[data-ph-ar]').forEach((el) => {
      el.placeholder = lang === 'ar' ? el.dataset.phAr : el.dataset.phEn;
    });
    document.title = lang === 'ar' ? 'ودّيني · Waddini' : 'Waddini';
  }
  applyLang();

  function toast(msg, ms = 2600) {
    const t = $('toast');
    t.textContent = msg;
    t.hidden = false;
    clearTimeout(toast._t);
    toast._t = setTimeout(() => (t.hidden = true), ms);
  }

  // Intro: road draws و (≈2 s), دّيني appears, then tagline; tap to skip.
  // (intro.js plays the 3D intro and hides the splash; this is a safety net)
  setTimeout(() => $('splash').classList.add('gone'), 9000);

  if (!TOKEN || TOKEN.startsWith('__')) {
    toast('Mapbox token missing', 10000);
    return;
  }

  // ------------------------------------------------------------------ geometry
  const R = 6371008.8;
  const rad = (d) => (d * Math.PI) / 180;
  const deg = (r) => (r * 180) / Math.PI;
  function dist(a, b) {
    const dLat = rad(b[1] - a[1]), dLng = rad(b[0] - a[0]);
    const s = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a[1])) * Math.cos(rad(b[1])) * Math.sin(dLng / 2) ** 2;
    return 2 * R * Math.asin(Math.sqrt(s));
  }
  function bearing(a, b) {
    const y = Math.sin(rad(b[0] - a[0])) * Math.cos(rad(b[1]));
    const x = Math.cos(rad(a[1])) * Math.sin(rad(b[1])) - Math.sin(rad(a[1])) * Math.cos(rad(b[1])) * Math.cos(rad(b[0] - a[0]));
    return (deg(Math.atan2(y, x)) + 360) % 360;
  }
  const angDiff = (a, b) => ((b - a + 540) % 360) - 180;

  function fmtDist(m) {
    if (m >= 1000) return (m / 1000).toFixed(m >= 10000 ? 0 : 1) + tr(' كم', ' km');
    if (m >= 100) return Math.round(m / 50) * 50 + tr(' م', ' m');
    return Math.max(10, Math.round(m / 10) * 10) + tr(' م', ' m');
  }
  function fmtDur(s) {
    const m = Math.round(s / 60);
    if (m < 60) return m + tr(' د', ' min');
    return Math.floor(m / 60) + tr(' س ', ' h ') + (m % 60) + tr(' د', ' min');
  }
  const fmtClock = (d) => d.toLocaleTimeString(lang === 'ar' ? 'ar-IQ' : 'en-GB', { hour: '2-digit', minute: '2-digit' });

  // ------------------------------------------------------------------ map
  mapboxgl.accessToken = TOKEN;
  try {
    mapboxgl.setRTLTextPlugin('https://api.mapbox.com/mapbox-gl-js/plugins/mapbox-gl-rtl-text/v0.3.0/mapbox-gl-rtl-text.js', null, true);
  } catch (_) { /* already set */ }
  const preset = () => {
    const h = new Date().getHours();
    return h >= 6 && h < 17 ? 'day' : h >= 17 && h < 19 ? 'dusk' : h >= 5 && h < 6 ? 'dawn' : 'night';
  };
  const map = new mapboxgl.Map({
    container: 'map',
    style: 'mapbox://styles/mapbox/standard',
    center: HOME,
    zoom: 15.5,
    pitch: 55,
    language: lang,
    // Waddini draws its own places (wd-places), so Mapbox's place labels are off.
    config: { basemap: { lightPreset: preset(), show3dObjects: true, showPointOfInterestLabels: false } },
    attributionControl: true,
  });

  let traffic = false; // always off when the page opens; the 🚦 button turns it on
  const EMPTY = { type: 'FeatureCollection', features: [] };
  map.on('style.load', () => {
    map.addSource('traffic', { type: 'vector', url: 'mapbox://mapbox.mapbox-traffic-v1' });
    map.addLayer({
      id: 'traffic', type: 'line', source: 'traffic', 'source-layer': 'traffic', slot: 'middle', minzoom: 9,
      layout: { 'line-cap': 'round', 'line-join': 'round', visibility: traffic ? 'visible' : 'none' },
      paint: {
        'line-color': ['match', ['get', 'congestion'], 'low', '#2ECC71', 'moderate', '#F5B800', 'heavy', '#FF4D4D', 'severe', '#B0123B', '#2ECC71'],
        'line-width': ['interpolate', ['linear'], ['zoom'], 10, 1.2, 14, 2.5, 18, 6],
        'line-offset': ['interpolate', ['linear'], ['zoom'], 12, 0.8, 18, 4],
        'line-opacity': 0.85, 'line-emissive-strength': 1,
      },
    });
    for (const id of ['alts', 'route', 'jam', 'dest']) map.addSource(id, { type: 'geojson', data: EMPTY });
    map.addLayer({ id: 'alts', type: 'line', source: 'alts', slot: 'middle', layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: { 'line-color': '#8A94A6', 'line-width': 8, 'line-opacity': 0.8, 'line-emissive-strength': 1 } });
    map.addLayer({ id: 'route-glow', type: 'line', source: 'route', slot: 'middle', layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: { 'line-color': '#2F80ED', 'line-width': 28, 'line-blur': 16, 'line-opacity': 0.55, 'line-emissive-strength': 1 } });
    map.addLayer({ id: 'route', type: 'line', source: 'route', slot: 'middle', layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: { 'line-color': '#2F80ED', 'line-width': 10, 'line-emissive-strength': 1 } });
    map.addLayer({ id: 'route-core', type: 'line', source: 'route', slot: 'middle', layout: { 'line-cap': 'round', 'line-join': 'round' },
      paint: { 'line-color': '#9CC5FF', 'line-width': 3, 'line-opacity': 0.9, 'line-emissive-strength': 1 } });
    applyRouteColor();
    map.addLayer({ id: 'jam', type: 'line', source: 'jam', slot: 'middle', layout: { 'line-cap': 'round' },
      paint: { 'line-color': ['match', ['get', 'c'], 'severe', '#B0123B', '#FF4D4D'], 'line-width': 4, 'line-emissive-strength': 1 } });
    map.addLayer({ id: 'dest', type: 'symbol', source: 'dest', layout: {
      'text-field': ['get', 't'], 'text-size': 15, 'text-anchor': 'bottom', 'text-offset': [0, -1.2], 'text-allow-overlap': true,
    }, paint: { 'text-color': '#fff', 'text-halo-color': 'rgba(14,20,36,.95)', 'text-halo-width': 6, 'text-emissive-strength': 1 } });
    // Waddini's own places: an icon for the category and the name under it.
    map.addSource('wd-places', { type: 'geojson', data: EMPTY });
    map.addLayer({
      id: 'wd-places', type: 'symbol', source: 'wd-places', slot: 'top', minzoom: 14,
      layout: {
        'text-field': ['format', ['get', 'e'], { 'font-scale': 1.35 }, '\n', {}, ['get', 'n'], { 'font-scale': 0.82 }],
        'text-size': 13, 'text-max-width': 8, 'text-line-height': 1.15, 'text-anchor': 'top',
        'symbol-sort-key': ['-', 100, ['get', 'r']], 'text-padding': 3,
      },
      paint: { 'text-color': '#F2F6FA', 'text-halo-color': 'rgba(10,18,30,.92)', 'text-halo-width': 1.6, 'text-emissive-strength': 1 },
    });
    refreshPlacesLayer();
    map.on('click', 'alts', (e) => {
      const i = e.features?.[0]?.properties?.i;
      if (i != null) selectRoute(+i);
    });
    // Place names on the map: a long press on one drives there (see longPress).
  });
  // Long press ANYWHERE on the map (a street, a building, an empty spot) → a
  // pin with "Drive here", like the app. Right click does the same.
  let poiTapAt = 0;
  const pickPopup = new mapboxgl.Popup({ closeButton: true, closeOnClick: false, offset: 18, maxWidth: '280px' });
  const pinEl = document.createElement('div');
  pinEl.innerHTML = '<svg width="34" height="44" viewBox="0 0 34 44"><path d="M17 1C8.2 1 1 8 1 16.6 1 28.4 17 43 17 43s16-14.6 16-26.4C33 8 25.8 1 17 1z" fill="#E53935" stroke="#fff" stroke-width="2"/><circle cx="17" cy="16.5" r="6" fill="#fff"/></svg>';
  const pin = new mapboxgl.Marker({ element: pinEl, anchor: 'bottom' });
  async function pickPlace(lngLat) {
    const lng = lngLat.lng, lat = lngLat.lat;
    pin.setLngLat([lng, lat]).addTo(map);
    const box = document.createElement('div');
    box.className = 'pick';
    box.innerHTML = `<b></b><div class="muted"></div><button class="btn go"></button>`;
    box.querySelector('b').textContent = tr('موقع محدد', 'Selected place');
    box.querySelector('.muted').textContent = lat.toFixed(5) + ', ' + lng.toFixed(5);
    const go = box.querySelector('button');
    go.textContent = tr('القيادة إلى هنا', 'Drive here');
    let place = { name: tr('موقع محدد', 'Selected place'), addr: '', lng, lat };
    go.onclick = () => { pickPopup.remove(); pin.remove(); openPreview(place); };
    pickPopup.setLngLat([lng, lat]).setDOMContent(box).addTo(map);
    // Name it from the address (street / area) when there is one.
    try {
      const d = await (await fetch(`https://api.mapbox.com/search/geocode/v6/reverse?longitude=${lng}&latitude=${lat}&language=${lang}&limit=1&access_token=${TOKEN}`)).json();
      const p = d.features?.[0]?.properties;
      if (p) {
        place = { name: p.name || place.name, addr: p.place_formatted || p.full_address || '', lng, lat };
        box.querySelector('b').textContent = place.name;
        box.querySelector('.muted').textContent = place.addr;
      }
    } catch (_) {}
  }
  pickPopup.on('close', () => pin.remove());
  // Choosing a spot to drive to needs a long press (a normal tap only closes
  // the search list), so moving around the map never drops a pin by mistake.
  map.on('click', () => {
    if (mode === 'browse' && Date.now() - poiTapAt > 400) $('results').hidden = true;
  });
  let pressTimer = null, pressAt = null, pressedAt = 0;
  const cancelPress = () => { clearTimeout(pressTimer); pressTimer = null; };
  function longPress(lngLat, point) {
    if (mode !== 'browse') return;
    pressedAt = Date.now();
    $('results').hidden = true;
    try { navigator.vibrate && navigator.vibrate(30); } catch (_) {}
    // Pressed on one of Waddini's places: drive there.
    try {
      const f = point && map.getLayer('wd-places') && map.queryRenderedFeatures(
        [[point.x - 14, point.y - 14], [point.x + 14, point.y + 14]], { layers: ['wd-places'] })[0];
      if (f) {
        const c = f.geometry.coordinates;
        openPreview({ name: f.properties.n, addr: f.properties.a || '', lng: c[0], lat: c[1] });
        return;
      }
    } catch (_) {}
    // Pressed on a shop or place name of the map: use that place.
    try {
      const f = point && map.queryRenderedFeatures(point, { target: { featuresetId: 'poi', importId: 'basemap' } })[0];
      if (f && f.properties && f.properties.name) {
        const c = f.geometry.coordinates;
        openPreview({ name: f.properties.name, addr: f.properties.class || '', lng: c[0], lat: c[1] });
        return;
      }
    } catch (_) {}
    pickPlace(lngLat);
  }
  map.on('touchstart', (e) => {
    cancelPress();
    if (mode !== 'browse' || (e.originalEvent.touches && e.originalEvent.touches.length > 1)) return;
    pressAt = e.point;
    const lngLat = e.lngLat, pt = e.point;
    pressTimer = setTimeout(() => { pressTimer = null; longPress(lngLat, pt); }, 550);
  });
  map.on('touchmove', (e) => {
    if (pressTimer && pressAt && Math.hypot(e.point.x - pressAt.x, e.point.y - pressAt.y) > 10) cancelPress();
  });
  map.on('touchend', cancelPress);
  map.on('touchcancel', cancelPress);
  map.on('dragstart', cancelPress);
  map.on('zoomstart', cancelPress);
  map.on('rotatestart', cancelPress);
  map.on('pitchstart', cancelPress);
  // Computer: hold the mouse button, or right-click.
  map.on('mousedown', (e) => {
    cancelPress();
    if (e.originalEvent.button !== 0 || mode !== 'browse') return;
    pressAt = e.point;
    const lngLat = e.lngLat, pt = e.point;
    pressTimer = setTimeout(() => { pressTimer = null; longPress(lngLat, pt); }, 600);
  });
  map.on('mousemove', (e) => {
    if (pressTimer && pressAt && Math.hypot(e.point.x - pressAt.x, e.point.y - pressAt.y) > 6) cancelPress();
  });
  map.on('mouseup', cancelPress);
  map.on('contextmenu', (e) => {
    cancelPress();
    if (Date.now() - pressedAt < 1000) return; // already handled by the long press
    longPress(e.lngLat, e.point);
  });

  // ------------------------------------------------------------------ me
  const meEl = document.createElement('div');
  meEl.className = 'me';
  meEl.innerHTML = '<svg viewBox="0 0 48 48"><path d="M24 3 L41 43 L24 34 L7 43 Z" fill="#2F80ED" stroke="#fff" stroke-width="3" stroke-linejoin="round"/></svg>';
  const me = new mapboxgl.Marker({ element: meEl, rotationAlignment: 'map', pitchAlignment: 'map' });
  let pos = null; // {lng, lat, speed, heading, acc}
  let prevPos = null;
  let course = 0, hasCourse = false;
  let following = true;
  let firstFix = true;

  function onPos(p) {
    const c = p.coords;
    const here = { lng: c.longitude, lat: c.latitude, speed: c.speed ?? 0, heading: c.heading, acc: c.accuracy };
    if (!pos) placesAround(here.lng, here.lat);
    if (prevPos && dist([prevPos.lng, prevPos.lat], [here.lng, here.lat]) > 6) {
      const b = bearing([prevPos.lng, prevPos.lat], [here.lng, here.lat]);
      const target = here.speed > 2 && here.heading != null && !isNaN(here.heading) ? here.heading : b;
      course = hasCourse ? (course + angDiff(course, target) * 0.6 + 360) % 360 : target;
      hasCourse = true;
      prevPos = here;
    } else if (!prevPos) prevPos = here;
    pos = here;
    if (firstFix) {
      firstFix = false;
      me.setLngLat([here.lng, here.lat]).addTo(map);
      map.jumpTo({ center: [here.lng, here.lat], zoom: 16.3 });
    }
    if (mode === 'nav') navUpdate();
    else {
      me.setLngLat([here.lng, here.lat]).setRotation(course);
      if (following && mode === 'browse') {
        const moving = here.speed > 2;
        map.easeTo({ center: [here.lng, here.lat], bearing: moving && hasCourse ? course : map.getBearing(),
          padding: { top: moving ? innerHeight * 0.35 : 0, bottom: 0, left: 0, right: 0 }, duration: 900 });
      }
    }
  }
  function startGps() {
    if (!navigator.geolocation) return toast(tr('المتصفح لا يدعم تحديد الموقع', 'No location support'));
    navigator.geolocation.watchPosition(onPos, (e) => {
      if (e.code === 1) toast(tr('اسمح للموقع باستخدام موقعك لتعمل الملاحة', 'Allow location access for navigation'), 6000);
    }, { enableHighAccuracy: true, maximumAge: 1000, timeout: 20000 });
  }
  startGps();
  map.on('dragstart', () => { following = false; $('followBtn').classList.remove('on'); });
  $('locBtn').onclick = () => {
    following = true;
    if (pos) map.easeTo({ center: [pos.lng, pos.lat], zoom: 16.3, pitch: 55, duration: 800 });
  };
  $('trafficBtn').onclick = () => {
    traffic = !traffic;
    localStorage.setItem('w.traffic', traffic ? '1' : '0');
    $('trafficBtn').classList.toggle('on', traffic);
    if (map.getLayer('traffic')) map.setLayoutProperty('traffic', 'visibility', traffic ? 'visible' : 'none');
  };
  $('trafficBtn').classList.toggle('on', traffic);
  function setLang(l) {
    lang = l;
    localStorage.setItem('w.lang', lang);
    applyLang();
    try { map.setLanguage(lang); } catch (_) {}
    renderFavs();
    renderCats();
    refreshPlacesLayer();
  }

  // ------------------------------------------------------------------ search
  // Forgiving search (same rules as the app): spelling mistakes, sound-alike
  // letters, partial or missing words, words joined or split, place types
  // and Iraqi words ("بنزينخانة"), English letters for Arabic names, and
  // natural phrases ("وين اقرب صيدلية", "take me to …").
  const KIND_LABEL = {"hospital": "مستشفى", "clinic": "عيادة", "doctors": "عيادة", "pharmacy": "صيدلية", "restaurant": "مطعم", "fast_food": "مطعم وجبات سريعة", "cafe": "مقهى", "bank": "مصرف", "atm": "صراف آلي", "fuel": "محطة وقود", "school": "مدرسة", "university": "جامعة", "college": "كلية", "kindergarten": "روضة", "place_of_worship": "مكان عبادة", "mosque": "جامع", "police": "شرطة", "fire_station": "دفاع مدني", "parking": "موقف سيارات", "marketplace": "سوق", "supermarket": "سوبرماركت", "mall": "مول", "bakery": "مخبز", "clothes": "ملابس", "mobile_phone": "موبايلات", "electronics": "إلكترونيات", "car_repair": "تصليح سيارات", "car": "معرض سيارات", "hotel": "فندق", "museum": "متحف", "park": "حديقة", "stadium": "ملعب", "sports_centre": "مركز رياضي", "pitch": "ملعب", "government": "دائرة حكومية", "townhall": "بلدية", "embassy": "سفارة", "suburb": "منطقة", "district": "قضاء", "subdistrict": "ناحية", "helipad": "مهبط مروحيات", "charging_station": "شحن سيارات كهربائية", "neighbourhood": "محلة", "quarter": "حي", "city": "مدينة", "town": "بلدة", "village": "قرية", "aerodrome": "مطار", "station": "محطة", "bus_station": "كراج", "residential": "سكني", "primary": "شارع رئيسي", "secondary": "شارع", "tertiary": "شارع", "trunk": "طريق سريع", "motorway": "طريق سريع", "residential_road": "شارع", "unclassified": "شارع", "service": "طريق", "living_street": "زقاق", "footway": "ممشى", "bridge": "جسر"};
  const KIND_SYN = {"hospital": "مستشفى مشفى مستشفيات طوارئ", "clinic": "عيادة عيادات طبيب دكتور مجمع طبي", "doctors": "عيادة طبيب دكتور", "dentist": "طبيب اسنان عيادة اسنان", "pharmacy": "صيدلية صيدليات دواء", "fuel": "محطة وقود بنزينخانة بانزينخانة كازية بنزين", "place_of_worship": "جامع مسجد حسينية كنيسة", "restaurant": "مطعم مطاعم اكل", "fast_food": "مطعم وجبات سريعة سندويش شاورما برغر", "cafe": "مقهى كافيه كوفي قهوة كافي", "bank": "مصرف بنك", "atm": "صراف الي", "school": "مدرسة مدارس", "university": "جامعة كلية", "college": "كلية معهد", "kindergarten": "روضة حضانة", "hotel": "فندق فنادق", "park": "حديقة متنزه منتزه", "mall": "مول مولات", "supermarket": "سوبرماركت ماركت اسواق", "convenience": "ماركت دكان اسواق", "marketplace": "سوق اسواق", "police": "شرطة مركز شرطة", "fire_station": "دفاع مدني اطفاء", "bakery": "مخبز فرن صمون خبز", "car_repair": "تصليح سيارات فيتر كراج تصليح", "car": "معرض سيارات وكالة", "mobile_phone": "موبايلات هواتف", "bus_station": "كراج موقف باصات", "aerodrome": "مطار مطارات", "district": "قضاء", "subdistrict": "ناحية", "stadium": "ملعب", "pitch": "ملعب ساحة", "government": "دائرة حكومية وزارة", "embassy": "سفارة", "museum": "متحف", "parking": "موقف كراج وقوف", "bridge": "جسر"};
  const AR_EN = {"مجمع": "complex compound", "سكني": "residential apartment apartments housing", "شقق": "apartments flats", "مستشفي": "hospital", "جامع": "mosque", "مسجد": "mosque", "حسينيه": "husseiniya", "مدرسه": "school", "ثانويه": "secondary high school", "جامعه": "university", "كليه": "college", "سوق": "market souq", "شارع": "street st road", "جسر": "bridge", "حي": "district hay neighborhood", "مطعم": "restaurant", "فندق": "hotel", "صيدليه": "pharmacy", "مول": "mall", "حديقه": "park garden", "ساحه": "square", "مركز": "center centre", "شركه": "company", "مصرف": "bank", "بنك": "bank", "مطار": "airport", "محطه": "station", "عماره": "building", "بنايه": "building", "برج": "tower", "مقهي": "cafe coffee", "كافيه": "cafe coffee", "ملعب": "stadium", "نادي": "club", "وزاره": "ministry", "دائره": "office department"};
  const AR_LAT = {"ب": "b", "ت": "t", "ث": "t", "ج": "j", "ح": "h", "خ": "kh", "د": "d", "ذ": "z", "ر": "r", "ز": "z", "س": "s", "ش": "sh", "ص": "s", "ض": "d", "ط": "t", "ظ": "z", "غ": "gh", "ف": "f", "ق": "k", "ك": "k", "ل": "l", "م": "m", "ن": "n", "ه": "h", "گ": "g", "چ": "ch", "پ": "p", "ڤ": "v"};
  const FILLER = new Set(["اريد", "ابي", "ابغي", "اروح", "نروح", "روح", "ودني", "وديني", "خذني", "وين", "شلون", "الى", "الي", "لل", "لـ", "في", "عند", "من", "على", "يم", "يمي", "جنب", "جنبي", "هنا", "اكو", "موجود", "مكان", "محل", "take", "me", "to", "the", "go", "want", "where", "is", "a", "an", "in", "at", "find", "show", "please"]);
  const NEAR = new Set(["اقرب", "قريب", "قريبه", "القريب", "نزدي", "nearest", "near", "closest", "nearby", "around"]);
  const norm = (s) => (s || '').toLowerCase()
    .replace(/[\u064B-\u065F\u0670\u0640]/g, '')
    .replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه').replace(/[ىئ]/g, 'ي').replace(/ؤ/g, 'و')
    .replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x660))
    .replace(/[-_,،.]/g, ' ')
    .replace(/[^\p{L}\p{N}\s]/gu, ' ').replace(/\s+/g, ' ').trim();
  const strip = (w) => (w.length > 3 && w.startsWith('ال') ? w.slice(2) : w);
  const toks = (s) => [...new Set(s.split(' ').map(strip).filter(Boolean))];
  const nameToks = (s) => {
    const t = toks(s);
    const w = s.split(' ').map(strip).filter(Boolean);
    for (let i = 0; i + 1 < w.length; i++) t.push(w[i] + w[i + 1]);
    return t;
  };
  const LOOSE = { 'ظ': 'ض', 'ذ': 'ز', 'ث': 'س', 'ص': 'س', 'ط': 'ت', 'ق': 'ك', 'گ': 'ك', 'چ': 'ج', 'ع': 'ا', 'ء': '' };
  const looseCache = new Map();
  const loose = (w) => {
    let v = looseCache.get(w);
    if (v === undefined) { v = w.replace(/[ظذثصطقگچعء]/g, (c) => LOOSE[c]); looseCache.set(w, v); }
    return v;
  };
  const isLatin = (w) => /[a-z]/.test(w);
  const collapse = (s) => s.replace(/(.)\1+/g, '$1');
  const arSkel = (w) => collapse([...(w.endsWith('ه') ? w.slice(0, -1) : w)].map((c) => AR_LAT[c] || '').join(''));
  // With vowels kept (خلود → khlud, "Khiloud" → khilud) to tell apart names
  // that share consonants (خلود / خالد).
  const AR_V = { 'ا': 'a', 'و': 'u', 'ي': 'i' };
  const vowCache = new Map();
  const arVow = (w) => {
    let v = vowCache.get(w);
    if (v === undefined) { v = collapse([...w].map((c) => AR_LAT[c] || AR_V[c] || '').join('')); vowCache.set(w, v); }
    return v;
  };
  const latVow = (word) => {
    let w = word.toLowerCase().replace(/[^a-z]/g, '');
    if ((w.startsWith('al') || w.startsWith('el')) && w.length > 4) w = w.slice(2);
    w = w.replace(/ou|oo|o|w/g, 'u').replace(/ee|e|y/g, 'i').replace(/q|c/g, 'k').replace(/th/g, 't').replace(/dh/g, 'z');
    return collapse(w);
  };
  const latSkel = (word) => {
    let w = word.toLowerCase().replace(/[^a-z]/g, '');
    if ((w.startsWith('al') || w.startsWith('el')) && w.length > 4) w = w.slice(2);
    w = w.replace(/th/g, 't').replace(/dh/g, 'z').replace(/q/g, 'k').replace(/c/g, 'k').replace(/x/g, 'ks').replace(/kk/g, 'k');
    if (w.endsWith('h') && !/(kh|sh|gh)$/.test(w)) w = w.slice(0, -1);
    return collapse(w.replace(/[aeiouwy]/g, ''));
  };
  function editDist(a, b, max) {
    if (Math.abs(a.length - b.length) > max) return max + 1;
    let prev = Array.from({ length: b.length + 1 }, (_, i) => i), cur = new Array(b.length + 1);
    for (let i = 1; i <= a.length; i++) {
      cur[0] = i; let rowMin = i;
      for (let j = 1; j <= b.length; j++) {
        cur[j] = Math.min(cur[j - 1] + 1, prev[j] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
        if (cur[j] < rowMin) rowMin = cur[j];
      }
      if (rowMin > max) return max + 1;
      [prev, cur] = [cur, prev];
    }
    return prev[b.length];
  }
  // Score of one typed word against one name word.
  function tokScore(w, t, lt, lw, maxT, fuzzy) {
    if (t === w) return 10;
    if (t.startsWith(w)) return 7 + w.length / t.length;
    if (w.length >= 3 && t.includes(w)) return 5;
    if (!fuzzy || w.length < 3) return 0;
    if (lt === lw) return 6; // sound-alike letters (ظ/ض, ق/ك …)
    if (!maxT) return 0;
    const pre = lt.length > lw.length + 1 ? lt.slice(0, lw.length) : lt;
    return Math.abs(pre.length - lw.length) <= maxT && editDist(lw, pre, maxT) <= maxT ? 4 : 0;
  }
  // Every distinct word in the index is scored once per typed word, so a
  // search stays fast even with typo tolerance over ~65k places.
  const vocab = [], vocabLoose = [];
  const scoreCache = new Map(); // word → scores, reused while you keep typing
  function scoresFor(w, fuzzy) {
    const ck = (fuzzy ? 'f:' : 'e:') + w + ':' + vocab.length;
    const hit = scoreCache.get(ck);
    if (hit) return hit;
    if (scoreCache.size > 60) scoreCache.clear();
    const m = new Map();
    scoreCache.set(ck, m);
    const maxT = w.length >= 7 ? 2 : w.length >= 4 ? 1 : 0;
    const lw = loose(w);
    for (let i = 0; i < vocab.length; i++) { const v = tokScore(w, vocab[i], vocabLoose[i], lw, maxT, fuzzy); if (v) m.set(vocab[i], v); }
    return m;
  }
  const best = (m, tokens) => { let b = 0; for (const t of tokens) { const v = m.get(t); if (v > b) b = v; } return b; };
  const places = [];
  // Places of all Iraq: important places everywhere (national.json) plus the
  // full list of the governorate you are in, loaded when needed.
  const GOV_AR = { baghdad: 'بغداد', basra: 'البصرة', nineveh: 'نينوى', erbil: 'أربيل', sulaymaniyah: 'السليمانية',
    duhok: 'دهوك', kirkuk: 'كركوك', anbar: 'الأنبار', babil: 'بابل', karbala: 'كربلاء', najaf: 'النجف', diyala: 'ديالى',
    saladin: 'صلاح الدين', wasit: 'واسط', qadisiyah: 'الديوانية', 'dhi-qar': 'ذي قار', maysan: 'ميسان',
    muthanna: 'المثنى', halabja: 'حلبجة' };
  const placeKeys = new Set();
  const vocabSet = new Set();
  const loadedGovs = new Set();
  let govList = [];
  function addPlaces(rows) {
    for (const p of rows) {
      const o = Array.isArray(p)
        ? { ar: p[0] || '', en: p[1] || '', lat: p[2], lng: p[3], kind: p[4] || '', alt: p[5] || '', area: p[6] || '', gov: p[7] || '', rank: p[8] || 0 }
        : p;
      const key = `${o.ar}|${o.en}|${(+o.lat).toFixed(3)}|${(+o.lng).toFixed(3)}`;
      if (placeKeys.has(key)) continue;
      placeKeys.add(key);
      const n = nameToks(norm(`${o.ar} ${o.en} ${o.alt}`));
      const v = o.kind.includes('=') ? o.kind.split('=').pop() : o.kind;
      const label = KIND_LABEL[v] || (o.kind.startsWith('highway') ? 'شارع' : '');
      let english = '';
      const lt = [];
      for (const t of n) { if (AR_EN[t]) english += ' ' + AR_EN[t]; if (!isLatin(t)) { const k = arSkel(t); if (k.length >= 2) lt.push(k); } }
      const extra = toks(norm(`${label} ${KIND_SYN[v] || ''} ${o.kind.replace(/[=_]/g, ' ')} ${o.area} ${GOV_AR[o.gov] || ''}${english}`));
      const e = { ...o, n, extra, lt, wc: toks(norm(`${o.ar || o.en}`)).length || 1, cat: categoryOf(o.kind) };
      places.push(e);
      for (const t of n) if (!vocabSet.has(t)) { vocabSet.add(t); vocab.push(t); vocabLoose.push(t.replace(/[ظذثصطقگچعء]/g, (c) => LOOSE[c])); }
      for (const t of extra) if (!vocabSet.has(t)) { vocabSet.add(t); vocab.push(t); vocabLoose.push(t.replace(/[ظذثصطقگچعء]/g, (c) => LOOSE[c])); }
      for (const t of lt) if (!vocabSet.has(t)) { vocabSet.add(t); vocab.push(t); vocabLoose.push(t); }
    }
  }
  const getJSON = (u) => fetch(u).then((r) => (r.ok ? r.json() : Promise.reject(new Error(u))));
  function inRing(lng, lat, ring) {
    let inside = false;
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const [xi, yi] = ring[i], [xj, yj] = ring[j];
      if ((yi > lat) !== (yj > lat) && lng < ((xj - xi) * (lat - yi)) / (yj - yi) + xi) inside = !inside;
    }
    return inside;
  }
  function govAt(lng, lat) {
    for (const g of govList) {
      const o = g.outline;
      if (!o) continue;
      const polys = o.type === 'Polygon' ? [o.coordinates] : o.coordinates;
      for (const poly of polys) {
        let inside = false;
        for (const ring of poly) if (inRing(lng, lat, ring)) inside = !inside;
        if (inside) return g.slug;
      }
    }
    return null;
  }
  function loadGov(slug) {
    if (!slug || loadedGovs.has(slug)) return;
    loadedGovs.add(slug);
    getJSON(`places/gov-${slug}.json`).then((d) => { addPlaces(d); refreshPlacesLayer(); }).catch(() => loadedGovs.delete(slug));
  }
  // Called on every GPS fix: loads the governorate you are driving in.
  function placesAround(lng, lat) {
    if (govList.length) loadGov(govAt(lng, lat));
  }
  getJSON('places/governorates.json').then((d) => {
    govList = d.governorates || [];
    loadGov(pos ? govAt(pos.lng, pos.lat) || 'baghdad' : 'baghdad');
    return getJSON('places/national.json').then(addPlaces);
  }).catch(() => getJSON('places.json').then((d) => addPlaces(Array.isArray(d) ? d : d.places || [])).catch(() => {}));

  // ------------------------------------------------------------------ categories
  // Place types shown as buttons under the search box.
  const CATS = [
    { id: 'restaurant', ar: 'مطاعم', en: 'Restaurants', icon: '🍽️', kinds: ['amenity=restaurant', 'amenity=fast_food', 'amenity=food_court'], words: ['restaurant', 'fast_food', 'burger', 'pizza', 'shawarma', 'kebab', 'grill', 'eatery', 'food_court', 'diner'] },
    { id: 'cafe', ar: 'كوفي', en: 'Coffee', icon: '☕', kinds: ['amenity=cafe'], words: ['cafe', 'coffee', 'tea'] },
    { id: 'sweets', ar: 'حلويات ومخابز', en: 'Sweets & bakeries', icon: '🍰', kinds: ['shop=bakery', 'shop=pastry', 'shop=confectionery', 'amenity=ice_cream', 'shop=ice_cream'], words: ['bakery', 'dessert', 'pastry', 'ice_cream', 'sweet', 'juice'] },
    { id: 'mall', ar: 'مولات', en: 'Malls', icon: '🛍️', kinds: ['shop=mall', 'shop=department_store'], words: ['shopping_center', 'mall', 'department_store'] },
    { id: 'market', ar: 'أسواق', en: 'Groceries', icon: '🛒', kinds: ['shop=supermarket', 'shop=convenience', 'amenity=marketplace', 'shop=greengrocer', 'shop=butcher'], words: ['supermarket', 'grocery', 'convenience', 'market', 'butcher'] },
    { id: 'fuel', ar: 'محطات وقود', en: 'Fuel', icon: '⛽', kinds: ['amenity=fuel', 'amenity=charging_station'], words: ['gas_station', 'fuel', 'ev_charging'] },
    { id: 'hospital', ar: 'مستشفيات', en: 'Hospitals', icon: '🏥', kinds: ['amenity=hospital', 'healthcare=hospital', 'building=hospital'], words: ['hospital'] },
    { id: 'clinic', ar: 'عيادات', en: 'Clinics', icon: '🩺', kinds: ['amenity=clinic', 'amenity=doctors', 'amenity=dentist', 'healthcare=clinic', 'healthcare=doctor', 'healthcare=dentist'], words: ['clinic', 'doctor', 'dentist', 'medical', 'laboratory', 'health_care', 'diagnostic', 'surgery', 'outpatient', 'womens_care', 'physician'] },
    { id: 'pharmacy', ar: 'صيدليات', en: 'Pharmacies', icon: '💊', kinds: ['amenity=pharmacy', 'healthcare=pharmacy', 'shop=chemist'], words: ['pharmacy', 'drugstore'] },
    { id: 'hotel', ar: 'فنادق', en: 'Hotels', icon: '🏨', kinds: ['tourism=hotel', 'tourism=motel', 'tourism=guest_house', 'tourism=hostel', 'tourism=apartment'], words: ['hotel', 'motel', 'resort', 'hostel'] },
    { id: 'bank', ar: 'مصارف وصرّافات', en: 'Banks & ATMs', icon: '🏦', kinds: ['amenity=bank', 'amenity=atm', 'amenity=bureau_de_change', 'amenity=money_transfer'], words: ['bank', 'atm', 'money_transfer', 'exchange', 'financial'] },
    { id: 'mosque', ar: 'جوامع ودور عبادة', en: 'Mosques', icon: '🕌', kinds: ['amenity=place_of_worship'], words: ['mosque', 'worship', 'religious', 'church', 'shrine'] },
    { id: 'park', ar: 'حدائق ومتنزهات', en: 'Parks', icon: '🌳', kinds: ['leisure=park', 'leisure=garden', 'leisure=playground', 'leisure=amusement_arcade', 'tourism=theme_park'], words: ['park', 'garden', 'playground', 'amusement'] },
    { id: 'education', ar: 'مدارس وجامعات', en: 'Schools', icon: '🎓', kinds: ['amenity=school', 'amenity=university', 'amenity=college', 'amenity=kindergarten'], words: ['school', 'university', 'college', 'kindergarten', 'preschool', 'place_of_learning', 'education', 'library', 'institute'] },
    { id: 'car', ar: 'خدمات السيارات', en: 'Car services', icon: '🔧', kinds: ['shop=car_repair', 'shop=tyres', 'amenity=car_wash', 'shop=car', 'shop=car_parts', 'craft=car_repair', 'amenity=car_rental'], words: ['auto_repair', 'auto_dealer', 'car_dealer', 'car_wash', 'car_rental', 'tire', 'automotive', 'auto_'] },
    { id: 'parking', ar: 'مواقف', en: 'Parking', icon: '🅿️', kinds: ['amenity=parking'], words: ['parking'] },
    { id: 'gym', ar: 'رياضة', en: 'Sports', icon: '🏋️', kinds: ['leisure=fitness_centre', 'leisure=sports_centre', 'leisure=stadium', 'leisure=pitch'], words: ['gym', 'fitness', 'stadium', 'sport'] },
    { id: 'fashion', ar: 'ملابس', en: 'Clothes', icon: '👕', kinds: ['shop=clothes', 'shop=shoes', 'shop=jewelry', 'shop=bag', 'shop=boutique'], words: ['clothing', 'fashion', 'shoe', 'jewelry', 'boutique'] },
    { id: 'phones', ar: 'موبايلات', en: 'Phones', icon: '📱', kinds: ['shop=mobile_phone', 'shop=electronics', 'shop=computer'], words: ['mobile_phone', 'electronics', 'computer'] },
    { id: 'beauty', ar: 'حلاقة وتجميل', en: 'Beauty', icon: '💇', kinds: ['shop=hairdresser', 'shop=beauty', 'shop=cosmetics'], words: ['barber', 'hair', 'beauty', 'salon', 'cosmetic'] },
    { id: 'home', ar: 'بناء وأثاث', en: 'Home & hardware', icon: '🛋️', kinds: ['shop=hardware', 'shop=furniture', 'shop=doityourself', 'shop=paint', 'shop=electrical', 'shop=houseware', 'shop=carpet'], words: ['hardware', 'furniture', 'home_improvement', 'building_supply', 'carpet', 'houseware'] },
    { id: 'government', ar: 'دوائر حكومية', en: 'Government', icon: '🏛️', kinds: ['office=government', 'amenity=townhall', 'amenity=police', 'amenity=courthouse', 'amenity=fire_station', 'amenity=post_office'], words: ['government', 'police', 'court', 'post_office'] },
  ];
  const CAT_BY_KIND = new Map();
  for (const c of CATS) for (const k of c.kinds) CAT_BY_KIND.set(k, c.id);
  const CAT_BY_ID = new Map(CATS.map((c) => [c.id, c]));
  // Longest words first, so "parking" is not taken for "park".
  const CAT_WORDS = CATS.flatMap((c) => c.words.map((w) => [w, c.id])).sort((a, b) => b[0].length - a[0].length);
  function categoryOf(kind) {
    if (!kind) return '';
    const hit = CAT_BY_KIND.get(kind);
    if (hit) return hit;
    if (kind.startsWith('overture=') || kind.startsWith('shop=') || kind.startsWith('amenity=')) {
      const v = kind.split('=')[1] || '';
      for (const [w, id] of CAT_WORDS) if (v.includes(w)) return id;
    }
    return '';
  }
  let activeCat = '';
  function renderCats() {
    const box = $('cats');
    box.innerHTML = '';
    for (const c of CATS) {
      const el = document.createElement('div');
      el.className = 'cat' + (c.id === activeCat ? ' on' : '');
      el.innerHTML = `<span>${c.icon}</span><span></span>`;
      el.lastChild.textContent = lang === 'ar' ? c.ar : c.en;
      el.onclick = () => (activeCat === c.id ? clearCategory() : showCategory(c.id));
      box.appendChild(el);
    }
  }
  function clearCategory() {
    activeCat = '';
    renderCats();
    $('results').hidden = true;
    const src = map.getSource('cat-pins');
    if (src) src.setData({ type: 'FeatureCollection', features: [] });
  }
  // Nearest places of one type, as a list and as pins on the map.
  function showCategory(id) {
    activeCat = id;
    renderCats();
    $('q').value = '';
    const c = CAT_BY_ID.get(id);
    const center = pos ? { lat: pos.lat, lng: pos.lng } : (() => { const m = map.getCenter(); return { lat: m.lat, lng: m.lng }; })();
    const hits = [];
    for (const p of places) {
      if (p.cat !== id) continue;
      hits.push([dist2(center, p), p]);
    }
    hits.sort((a, b) => a[0] - b[0]);
    const list = [];
    const seenNames = [];
    for (const [d, p] of hits) {
      const nm = norm(p.ar || p.en);
      if (seenNames.some((s) => s[0] === nm && dist2(s[1], p) < 300)) continue;
      seenNames.push([nm, p]);
      list.push({
        name: lang === 'ar' ? p.ar || p.en : p.en || p.ar,
        addr: [...new Set([KIND_LABEL[p.kind.split('=').pop()] || '', p.area, GOV_AR[p.gov] || ''].filter(Boolean))].join(' · '),
        lng: p.lng, lat: p.lat, icon: c.icon, dist: d,
      });
      if (list.length >= 40) break;
    }
    showResults(list, tr(`لا توجد ${c.ar} محمّلة قربك`, `No ${c.en.toLowerCase()} loaded near you`));
    const fc = { type: 'FeatureCollection', features: list.map((r) => ({ type: 'Feature', properties: { name: r.name, icon: r.icon },
      geometry: { type: 'Point', coordinates: [r.lng, r.lat] } })) };
    if (!map.getSource('cat-pins')) {
      map.addSource('cat-pins', { type: 'geojson', data: fc });
      map.addLayer({ id: 'cat-pins-dot', type: 'circle', source: 'cat-pins', slot: 'top',
        paint: { 'circle-radius': 13, 'circle-color': '#fff', 'circle-stroke-color': '#2F80ED', 'circle-stroke-width': 2, 'circle-emissive-strength': 1 } });
      map.addLayer({ id: 'cat-pins-icon', type: 'symbol', source: 'cat-pins', slot: 'top',
        layout: { 'text-field': ['get', 'icon'], 'text-size': 15, 'text-allow-overlap': true } });
      map.addLayer({ id: 'cat-pins-name', type: 'symbol', source: 'cat-pins', slot: 'top',
        layout: { 'text-field': ['get', 'name'], 'text-size': 12, 'text-offset': [0, 1.6], 'text-anchor': 'top', 'text-optional': true },
        paint: { 'text-color': '#123', 'text-halo-color': '#fff', 'text-halo-width': 1.5, 'text-emissive-strength': 1 } });
      if (!map._catClick) {
        map._catClick = true;
        map.on('click', 'cat-pins-dot', (e) => {
          const f = e.features && e.features[0];
          if (!f) return;
          poiTapAt = Date.now(); // not also a "drop a pin here" tap
          const [lng, lat] = f.geometry.coordinates;
          $('results').hidden = true;
          openPreview({ name: f.properties.name, addr: '', lng, lat });
        });
      }
    } else {
      map.getSource('cat-pins').setData(fc);
    }
    if (list.length) {
      const b = new mapboxgl.LngLatBounds();
      list.slice(0, 12).forEach((r) => b.extend([r.lng, r.lat]));
      if (pos) b.extend([pos.lng, pos.lat]);
      map.fitBounds(b, { padding: { top: 260, bottom: 80, left: 50, right: 50 }, maxZoom: 15, duration: 700 });
    }
  }
  renderCats();

  // Places in view → the wd-places layer (well-known places first; the map
  // hides the ones that would overlap).
  const POI_KIND = /^(amenity|shop|tourism|leisure|office|healthcare|historic|craft|overture|aeroway)=/;
  let placesTimer = null;
  function refreshPlacesLayer() {
    clearTimeout(placesTimer);
    placesTimer = setTimeout(() => {
      const src = map.getSource && map.getSource('wd-places');
      if (!src) return;
      if (map.getZoom() < 14 || mode === 'nav') { src.setData(EMPTY); return; }
      const b = map.getBounds();
      const w = b.getWest(), e = b.getEast(), so = b.getSouth(), n = b.getNorth();
      const dx = (e - w) * 0.15, dy = (n - so) * 0.15;
      const hits = [];
      for (const p of places) {
        if (p.lng < w - dx || p.lng > e + dx || p.lat < so - dy || p.lat > n + dy) continue;
        if (!p.cat && !POI_KIND.test(p.kind)) continue;
        hits.push(p);
      }
      hits.sort((a, c) => (c.rank || 0) - (a.rank || 0));
      src.setData({ type: 'FeatureCollection', features: hits.slice(0, 2500).map((p) => ({
        type: 'Feature',
        geometry: { type: 'Point', coordinates: [p.lng, p.lat] },
        properties: {
          n: lang === 'ar' ? p.ar || p.en : p.en || p.ar,
          e: (CAT_BY_ID.get(p.cat) || {}).icon || '📍',
          a: [...new Set([KIND_LABEL[p.kind.split('=').pop()] || '', p.area].filter(Boolean))].join(' · '),
          r: p.rank || 0,
        },
      })) });
    }, 120);
  }
  map.on('moveend', refreshPlacesLayer);

  function runSearch(words, near, limit, fuzzy, nearest) {
    const needed = words.length <= 1 ? 1 : Math.ceil(words.length * 0.6);
    const out = [];
    const sm = words.map((w) => scoresFor(w, fuzzy));
    const lm = words.map((w) => { const k = isLatin(w) ? latSkel(w) : ''; return k.length >= 2 ? scoresFor(k, fuzzy) : null; });
    const vowOk = [];
    for (const p of places) {
      let matched = 0, nameHits = 0, score = 0;
      for (let wi = 0; wi < words.length; wi++) {
        const w = words[wi];
        let s = best(sm[wi], p.n);
        if (!s && isLatin(w)) {
          if (lm[wi]) s = best(lm[wi], p.lt) * 0.8;
          if (s > 0) { // closer spelling with vowels → small extra
            const vc = vowOk[wi] || (vowOk[wi] = new Map()), v = latVow(w);
            const near1 = (t) => { let r = vc.get(t); if (r === undefined) { r = !isLatin(t) && editDist(v, arVow(t), 2) <= 1; vc.set(t, r); } return r; };
            if (p.n.some(near1)) s += 2;
          }
        }
        if (s > 0) { matched++; nameHits++; score += s; continue; }
        const e = best(sm[wi], p.extra);
        if (e > 0) { matched++; score += e * 0.6; }
      }
      if (matched < needed) continue;
      if (!nameHits && words.length > 1) score -= 2;
      if (nameHits === words.length) score += 6; // every word is in the name
      if (nameHits === words.length && p.wc === words.length && toks(norm(p.ar || p.en)).join(' ') === words.join(' ')) score += 3; // the exact name
      score -= (words.length - matched) * 4;
      if (p.kind.startsWith('place=')) score += 2;
      score -= p.wc * 0.4; // prefer short, precise names
      // Near places first, but a famous city 300 km away still beats a shop named after it.
      if (near) { const d = dist2(near, p); score -= nearest ? d / 600 : Math.log2(1 + d / 1000) * 1.2; }
      score += (p.rank || 0) / 10; // well-known places first
      out.push([score, p]);
    }
    out.sort((a, b) => b[0] - a[0]);
    // Same name a few hundred metres apart = one place.
    const res = [];
    for (const [, p] of out) {
      const nm = norm(p.ar || p.en);
      if (res.some((r) => norm(r.ar || r.en) === nm && dist2(r, p) < 3000)) continue;
      res.push(p);
      if (res.length >= limit) break;
    }
    return res;
  }
  const dist2 = (a, p) => {
    const dLat = rad(p.lat - a.lat), dLng = rad(p.lng - a.lng);
    const s = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(p.lat)) * Math.sin(dLng / 2) ** 2;
    return 2 * 6371008.8 * Math.asin(Math.sqrt(s));
  };
  function localSearch(q) {
    const all = toks(norm(q));
    const nearest = all.some((w) => NEAR.has(w) || NEAR.has('ال' + w));
    let words = all.filter((w) => !FILLER.has(w) && !NEAR.has(w) && !NEAR.has('ال' + w));
    if (!words.length) words = all;
    if (!words.length || !places.length) return [];
    const near = pos ? { lat: pos.lat, lng: pos.lng } : { lat: HOME[1], lng: HOME[0] };
    let r = runSearch(words, near, 8, false, nearest);
    if (r.length < 4) r = runSearch(words, near, 8, true, nearest);
    return r.map((p) => ({
      name: lang === 'ar' ? p.ar || p.en : p.en || p.ar,
      addr: [...new Set([KIND_LABEL[(p.kind.split('=').pop())] || '', p.area, GOV_AR[p.gov] || ''].filter(Boolean))].join(' · '),
      lng: p.lng, lat: p.lat,
    }));
  }
  // Text sent to Mapbox without the filler words ("وين اقرب …").
  const cleanQuery = (q) => { const w = toks(norm(q)).filter((x) => !FILLER.has(x) && !NEAR.has(x)); return w.length ? w.join(' ') : q; };
  async function mapboxSearch(q) {
    const prox = pos ? `${pos.lng},${pos.lat}` : HOME.join(',');
    const url = `https://api.mapbox.com/search/geocode/v6/forward?q=${encodeURIComponent(cleanQuery(q))}&bbox=${BBOX.join(',')}` +
      `&proximity=${prox}&language=${lang}&limit=6&access_token=${TOKEN}`;
    try {
      const d = await (await fetch(url)).json();
      return (d.features || []).map((f) => ({
        name: f.properties.name, addr: f.properties.place_formatted || f.properties.full_address || '',
        lng: f.properties.coordinates.longitude, lat: f.properties.coordinates.latitude,
      }));
    } catch (_) { return []; }
  }
  let searchSeq = 0;
  // Search once you stop typing (or press Enter), not on every letter: the
  // search over ~100k places would otherwise make typing lag.
  let composing = false;
  $('q').addEventListener('compositionstart', () => { composing = true; });
  $('q').addEventListener('compositionend', () => { composing = false; scheduleSearch(); });
  $('q').addEventListener('input', () => { if (!composing) scheduleSearch(); });
  $('q').addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { e.preventDefault(); clearTimeout($('q')._t); searchNow($('q').value.trim()); }
  });
  let lastQuery = '';
  function scheduleSearch() {
    const q = $('q').value.trim();
    clearTimeout($('q')._t);
    if (!q) { lastQuery = ''; $('results').hidden = true; return; }
    if (activeCat) { activeCat = ''; renderCats(); }
    if (q.length < 2) return;
    $('q')._t = setTimeout(() => searchNow(q), 700);
  }
  async function searchNow(q) {
    if (!q || q === lastQuery) return;
    lastQuery = q;
    {
      const seq = ++searchSeq;
      const remoteP = mapboxSearch(q); // ask Mapbox while the local index is searched
      const local = localSearch(q);
      showResults(local);
      const remote = await remoteP;
      if (seq !== searchSeq) return;
      const seen = new Set(local.map((r) => r.lat.toFixed(4) + r.lng.toFixed(4)));
      showResults([...local, ...remote.filter((r) => !seen.has(r.lat.toFixed(4) + r.lng.toFixed(4)))].slice(0, 10));
    }
  }
  function showResults(list, empty) {
    const box = $('results');
    box.innerHTML = '';
    if (!list.length) {
      box.innerHTML = `<div class="res"><span class="a"></span></div>`;
      box.querySelector('.a').textContent = empty || tr('لا توجد نتائج', 'No results');
    }
    for (const r of list) {
      const el = document.createElement('div');
      el.className = 'res';
      el.innerHTML = '<span class="ico"></span><div><div class="n"></div><div class="a"></div></div><span class="d"></span>';
      el.querySelector('.ico').textContent = r.icon || '📍';
      el.querySelector('.n').textContent = r.name;
      el.querySelector('.a').textContent = r.addr;
      el.querySelector('.d').textContent = r.dist != null ? fmtDist(r.dist) : '';
      el.onclick = () => { box.hidden = true; $('q').blur(); openPreview(r); };
      box.appendChild(el);
    }
    box.hidden = false;
  }

  // ------------------------------------------------------------------ favourites
  const favs = () => JSON.parse(localStorage.getItem('w.favs') || '[]');
  const saveFavs = (f) => localStorage.setItem('w.favs', JSON.stringify(f));
  const favIdx = (d) => favs().findIndex((f) => Math.abs(f.lat - d.lat) < 2e-4 && Math.abs(f.lng - d.lng) < 2e-4);
  function renderFavs() {
    const box = $('favs');
    box.innerHTML = '';
    for (const f of favs()) {
      const b = document.createElement('button');
      b.className = 'chip';
      const n = f.name;
      b.textContent = (/بيت|منزل|home/i.test(n) ? '🏠 ' : /عمل|دوام|work/i.test(n) ? '💼 ' : '⭐ ') + n;
      b.onclick = () => openPreview(f);
      b.oncontextmenu = (e) => {
        e.preventDefault();
        if (confirm(tr('حذف من المفضلة؟', 'Remove from favourites?'))) {
          const l = favs(); l.splice(favIdx(f), 1); saveFavs(l); renderFavs();
        }
      };
      box.appendChild(b);
    }
  }
  renderFavs();
  $('favBtn').onclick = () => {
    if (!dest) return;
    const l = favs();
    const i = favIdx(dest);
    if (i >= 0) { l.splice(i, 1); toast(tr('أُزيل من المفضلة', 'Removed from favourites')); }
    else {
      const name = prompt(tr('اسم المكان (مثلاً: البيت، العمل)', 'Name (e.g. Home, Work)'), dest.name);
      if (!name) return;
      l.unshift({ name, addr: dest.addr || '', lat: dest.lat, lng: dest.lng });
      toast(tr('تم الحفظ في المفضلة', 'Saved to favourites'));
    }
    saveFavs(l);
    renderFavs();
    $('favBtn').textContent = favIdx(dest) >= 0 ? '★' : '☆';
  };

  // ------------------------------------------------------------------ routes
  let mode = 'browse';
  let dest = null, routes = [], sel = 0;
  const DIR = 'https://api.mapbox.com/directions/v5/mapbox/driving-traffic/';
  async function fetchRoutes(from, to, headingDeg) {
    const url = `${DIR}${from[0]},${from[1]};${to[0]},${to[1]}?alternatives=true&geometries=geojson&overview=full&steps=true` +
      `&banner_instructions=true&voice_instructions=true&voice_units=metric&language=${lang}` +
      `&annotations=congestion,maxspeed&access_token=${TOKEN}` + (exclude().length ? `&exclude=${exclude().join(',')}` : '') +
      (headingDeg != null ? `&bearings=${Math.round(headingDeg) % 360},45;` : '');
    const d = await (await fetch(url)).json();
    if (!d.routes?.length) throw new Error(d.message || 'no route');
    return d.routes;
  }
  function setMode(m) {
    mode = m;
    if (m !== 'browse') { try { pickPopup.remove(); pin.remove(); } catch (_) {} }
    document.querySelectorAll('.browse-only').forEach((el) => (el.hidden = m !== 'browse'));
    $('preview').hidden = m !== 'preview';
    $('nav').hidden = m !== 'nav';
    document.body.classList.toggle('navigating', m === 'nav');
  }
  function jamFeatures(route, fromIdx = 0) {
    const c = route.geometry.coordinates;
    const cong = route.legs[0].annotation?.congestion || [];
    const feats = [];
    for (let i = fromIdx; i < cong.length && i + 1 < c.length; i++) {
      if (cong[i] === 'heavy' || cong[i] === 'severe') {
        feats.push({ type: 'Feature', properties: { c: cong[i] }, geometry: { type: 'LineString', coordinates: [c[i], c[i + 1]] } });
      }
    }
    return { type: 'FeatureCollection', features: feats };
  }
  function drawRoutes() {
    const r = routes[sel];
    map.getSource('route')?.setData(r ? { type: 'Feature', geometry: r.geometry } : EMPTY);
    map.getSource('jam')?.setData(r ? jamFeatures(r) : EMPTY);
    map.getSource('alts')?.setData({ type: 'FeatureCollection', features: routes.map((x, i) => ({ type: 'Feature', properties: { i }, geometry: x.geometry })).filter((_, i) => i !== sel) });
    map.getSource('dest')?.setData(dest ? { type: 'Feature', properties: { t: '🏁 ' + tr('وجهتك', 'Your destination') }, geometry: { type: 'Point', coordinates: [dest.lng, dest.lat] } } : EMPTY);
  }
  function selectRoute(i) {
    sel = i;
    drawRoutes();
    renderRouteList();
  }
  function renderRouteList() {
    const box = $('routeList');
    box.innerHTML = '';
    routes.forEach((r, i) => {
      const el = document.createElement('div');
      el.className = 'rt' + (i === sel ? ' sel' : '');
      const arrive = new Date(Date.now() + r.duration * 1000);
      el.innerHTML = `<div><b>${fmtDur(r.duration)}</b><div class="muted">${fmtDist(r.distance)} · ${tr('الوصول', 'Arrive')} ${fmtClock(arrive)}</div></div><div class="muted"></div>`;
      el.lastChild.textContent = r.legs[0].summary || '';
      el.onclick = () => selectRoute(i);
      box.appendChild(el);
    });
  }
  async function openPreview(d) {
    dest = d;
    const from = pos ? [pos.lng, pos.lat] : (toast(tr('بانتظار موقعك… تُحسب الطرق من مركز الخريطة', 'Waiting for your location… routing from map centre')), map.getCenter().toArray());
    $('destName').textContent = d.name;
    $('destAddr').textContent = d.addr || '';
    $('favBtn').textContent = favIdx(d) >= 0 ? '★' : '☆';
    $('routeList').innerHTML = `<div class="muted">${tr('جارٍ حساب الطريق…', 'Finding routes…')}</div>`;
    setMode('preview');
    try {
      routes = await fetchRoutes(from, [d.lng, d.lat]);
      sel = 0;
      drawRoutes();
      renderRouteList();
      const b = new mapboxgl.LngLatBounds();
      routes.forEach((r) => r.geometry.coordinates.forEach((c) => b.extend(c)));
      map.fitBounds(b, { padding: { top: 80, bottom: 320, left: 40, right: 40 }, pitch: 0, bearing: 0, duration: 900 });
    } catch (e) {
      $('routeList').innerHTML = `<div class="muted">${tr('تعذّر إيجاد طريق', 'No route found')}</div>`;
    }
  }
  $('cancelBtn').onclick = () => { routes = []; dest = null; drawRoutes(); setMode('browse'); following = true; $('locBtn').onclick(); };

  // ------------------------------------------------------------------ navigation
  let nav = null; // { route, coords, cum, steps, seg, off, spoken }
  let muted = localStorage.getItem('w.voice') === '0', northUp = false, flat = localStorage.getItem('w.flat') === '1';
  let tripLook = localStorage.getItem('w.look') || 'night';
  let wake = null;

  function prepare(route) {
    const coords = route.geometry.coordinates;
    const cum = [0];
    for (let i = 1; i < coords.length; i++) cum.push(cum[i - 1] + dist(coords[i - 1], coords[i]));
    const scale = cum[cum.length - 1] / Math.max(1, route.distance);
    let a = 0;
    const steps = route.legs[0].steps.map((s) => {
      const st = { ...s, start: a * scale };
      a += s.distance;
      return st;
    });
    return { route, coords, cum, steps, seg: 0, off: 0, spoken: new Set(), total: cum[cum.length - 1] };
  }
  function pointAlong(n, along) {
    const { coords, cum } = n;
    let i = Math.max(0, Math.min(n.seg, cum.length - 2));
    while (i > 0 && cum[i] > along) i--;
    while (i < cum.length - 2 && cum[i + 1] < along) i++;
    const seg = cum[i + 1] - cum[i];
    const t = seg <= 0 ? 0 : Math.max(0, Math.min(1, (along - cum[i]) / seg));
    return [coords[i][0] + (coords[i + 1][0] - coords[i][0]) * t, coords[i][1] + (coords[i + 1][1] - coords[i][1]) * t];
  }
  function snap(n, p) {
    const { coords, cum } = n;
    const kx = 111320 * Math.cos(rad(p[1])), ky = 110540;
    let best = null;
    const from = Math.max(0, n.seg - 5), to = Math.min(coords.length - 2, n.seg + 80);
    for (let i = from; i <= to; i++) {
      const ax = (coords[i][0] - p[0]) * kx, ay = (coords[i][1] - p[1]) * ky;
      const bx = (coords[i + 1][0] - p[0]) * kx, by = (coords[i + 1][1] - p[1]) * ky;
      const dx = bx - ax, dy = by - ay;
      const L = dx * dx + dy * dy;
      const t = L === 0 ? 0 : Math.max(0, Math.min(1, -(ax * dx + ay * dy) / L));
      const qx = ax + dx * t, qy = ay + dy * t;
      const d = Math.hypot(qx, qy);
      if (!best || d < best.d) best = { d, i, t };
    }
    const i = best.i;
    return {
      d: best.d, seg: i,
      along: cum[i] + (cum[i + 1] - cum[i]) * best.t,
      pt: [coords[i][0] + (coords[i + 1][0] - coords[i][0]) * best.t, coords[i][1] + (coords[i + 1][1] - coords[i][1]) * best.t],
    };
  }
  const ICON = {
    straight: '↑', 'slight right': '↗', right: '↱', 'sharp right': '↘', 'slight left': '↖', left: '↰', 'sharp left': '↙', uturn: '⤺',
  };
  const iconFor = (type, mod) => (type === 'arrive' ? '🏁' : type === 'roundabout' || type === 'rotary' ? '⟳' : ICON[mod] || '↑');

  function speak(text) {
    if (muted || !text || !window.speechSynthesis) return;
    const u = new SpeechSynthesisUtterance(text);
    u.lang = lang === 'ar' ? 'ar-SA' : 'en-US';
    const v = speechSynthesis.getVoices().find((x) => x.lang.toLowerCase().startsWith(lang));
    if (v) u.voice = v;
    speechSynthesis.cancel();
    speechSynthesis.speak(u);
  }

  async function startNav() {
    if (!routes[sel]) return;
    if (!pos) return toast(tr('بانتظار موقعك… اسمح للموقع بالوصول', 'Waiting for your location…'));
    nav = prepare(routes[sel]);
    routes = [routes[sel]]; sel = 0;
    drawRoutes();
    setMode('nav');
    following = true;
    $('followBtn').classList.add('on');
    map.setConfigProperty('basemap', 'lightPreset', tripLook);
    try { wake = await navigator.wakeLock?.request('screen'); } catch (_) {}
    speak(tr('لنبدأ الرحلة', "Let's go"));
    navUpdate();
  }
  $('goBtn').onclick = startNav;

  function endNav(arrived) {
    if (arrived) speak(tr('لقد وصلت إلى ', 'You have arrived at ') + (dest?.name || ''));
    if (arOn) closeAr();
    nav = null; routes = []; dest = null;
    drawRoutes();
    setMode('browse');
    map.setConfigProperty('basemap', 'lightPreset', preset());
    try { wake?.release(); } catch (_) {}
    wake = null;
    map.easeTo({ pitch: 55, padding: { top: 0, bottom: 0, left: 0, right: 0 }, duration: 800 });
  }
  $('endBtn').onclick = () => endNav(false);
  $('muteBtn').onclick = () => { muted = !muted; $('muteBtn').textContent = muted ? '🔇' : '🔊'; if (muted) speechSynthesis?.cancel(); };
  $('followBtn').onclick = () => { following = true; $('followBtn').classList.add('on'); navUpdate(); };
  $('compass').onclick = () => { northUp = !northUp; $('compass').classList.toggle('on', northUp); toast(northUp ? tr('الشمال للأعلى', 'North up') : tr('اتجاه القيادة للأعلى', 'Heading up')); navUpdate(); };
  $('viewBtn').onclick = () => { flat = !flat; localStorage.setItem('w.flat', flat ? '1' : '0'); updateViewBtn(); navUpdate(); };
  function updateViewBtn() { $('viewBtn').querySelector('small').textContent = flat ? '2D' : '3D'; $('viewBtn').classList.toggle('on', !flat); }
  updateViewBtn();
  $('lookBtn').onclick = () => {
    const order = ['night', 'dusk', 'day'];
    tripLook = order[(order.indexOf(tripLook) + 1) % 3];
    localStorage.setItem('w.look', tripLook);
    map.setConfigProperty('basemap', 'lightPreset', tripLook);
    toast({ night: tr('ليلي', 'Night'), dusk: tr('غروب', 'Dusk'), day: tr('نهاري', 'Day') }[tripLook]);
  };
  map.on('rotate', () => { $('compass').firstChild.style.transform = `rotate(${-map.getBearing()}deg)`; });

  let rerouting = false, lastReroute = 0;
  async function reroute() {
    if (rerouting || !pos || !dest || Date.now() - lastReroute < 3000) return;
    rerouting = true;
    lastReroute = Date.now();
    toast(tr('جارٍ تغيير المسار…', 'Rerouting…'));
    speak(tr('جارٍ تغيير المسار', 'Rerouting'));
    try {
      // Keep going the way we drive (no "turn around" routes).
      const r = await fetchRoutes([pos.lng, pos.lat], [dest.lng, dest.lat], hasCourse && (pos.speed || 0) > 2 ? course : null);
      if (mode === 'nav') { nav = prepare(r[0]); routes = [r[0]]; sel = 0; drawRoutes(); navUpdate(); }
    } catch (_) {}
    rerouting = false;
  }

  function navUpdate() {
    const n = nav;
    if (!n || !pos) return;
    const s = snap(n, [pos.lng, pos.lat]);
    n.seg = s.seg;
    // Off the route: clearly away for 2 fixes, or driving a different
    // direction than the route while drifting away (took another branch).
    const segB = bearing(n.coords[s.seg], n.coords[s.seg + 1]);
    const diverging = (pos.speed || 0) > 4 && hasCourse && s.d > 12 &&
      Math.abs(angDiff(course, segB)) > 30 && s.d > (n.lastD || 0);
    n.lastD = s.d;
    n.off = s.d > Math.max(25, (pos.acc || 0) * 1.2) || diverging ? n.off + 1 : 0;
    if (n.off >= 2) { n.off = 0; reroute(); }
    const along = s.along;
    const left = n.total - along;
    if (left < 25) return endNav(true);

    // Step + banner + voice
    let si = 0;
    while (si + 1 < n.steps.length && n.steps[si + 1].start <= along + 1) si++;
    const step = n.steps[si], next = n.steps[si + 1];
    const stepEnd = next ? next.start : n.total;
    const toMan = Math.max(0, stepEnd - along);
    const banners = (step.bannerInstructions || []).slice().sort((a, b) => a.distanceAlongGeometry - b.distanceAlongGeometry);
    const bi = banners.find((b) => toMan <= b.distanceAlongGeometry) || banners[banners.length - 1];
    const prim = bi?.primary;
    const type = prim?.type || next?.maneuver?.type || 'arrive';
    const mod = prim?.modifier || next?.maneuver?.modifier;
    $('bIcon').textContent = iconFor(type, mod);
    $('bDist').textContent = fmtDist(toMan);
    $('bText').textContent = prim?.text || next?.maneuver?.instruction || '';
    $('bStreet').textContent = next?.name && !(prim?.text || '').includes(next.name) ? next.name : '';
    for (const [k, v] of (step.voiceInstructions || []).entries()) {
      const key = si + ':' + k;
      if (!n.spoken.has(key) && toMan <= v.distanceAlongGeometry && toMan > v.distanceAlongGeometry - 250) {
        n.spoken.add(key);
        speak(v.announcement);
        break;
      }
    }

    fix = { along, t: performance.now(), speed: pos.speed || 0, manAlong: along + toMan, icon: iconFor(type, mod) };
    if (arOn) {
      $('arIcon').textContent = iconFor(type, mod);
      $('arDist').textContent = fmtDist(toMan);
      $('arText').textContent = prim?.text || next?.maneuver?.instruction || '';
    }

    // ETA bar
    const remainT = n.route.duration * (left / n.total);
    $('eDist').textContent = fmtDist(left);
    $('eTime').textContent = fmtDur(remainT);
    $('eArr').textContent = tr('الوصول ', 'ETA ') + fmtClock(new Date(Date.now() + remainT * 1000));
    const kmh = Math.max(0, (pos.speed || 0) * 3.6);
    const ms = n.route.legs[0].annotation?.maxspeed?.[s.seg];
    const limit = ms && ms.speed ? (ms.unit === 'mph' ? ms.speed * 1.609 : ms.speed) : null;
    $('eSpeed').textContent = Math.round(kmh);
    $('eSpeed').classList.toggle('over', limit != null && kmh > limit + 5);
    if (arOn) {
      $('arSpeed').querySelector('b').textContent = Math.round(kmh);
      $('arSpeed').classList.toggle('over', limit != null && kmh > limit + 5);
      $('arEta').textContent = fmtDur(remainT) + ' · ' + fmtDist(left);
    }

    // Driven part disappears
    map.getSource('route')?.setData({ type: 'Feature', geometry: { type: 'LineString', coordinates: [s.pt, ...n.coords.slice(s.seg + 1)] } });
    map.getSource('jam')?.setData(jamFeatures(n.route, s.seg + 1));

    // Car on the road + camera
    const ahead = pointAlong(n, along + 25);
    const brg = bearing(s.pt, ahead);
    me.setLngLat(s.pt).setRotation(brg);
    if (following) {
      let zoom = Math.max(15.4, Math.min(17.6, 17.6 - kmh / 45));
      let pitch = flat ? 0 : 60;
      const decision = !(type === 'arrive' || type === 'depart' || ((type === 'continue' || type === 'new name') && (!mod || mod === 'straight')));
      if (decision && toMan < 260) {
        const t = 1 - toMan / 260;
        zoom = Math.max(zoom, 17.4 + 1.3 * t);
        if (!flat) pitch -= 12 * t;
      }
      map.easeTo({ center: s.pt, bearing: northUp ? 0 : brg, pitch, zoom, duration: 950, easing: (x) => x,
        padding: { top: innerHeight * 0.42, bottom: 0, left: 0, right: 0 } });
    }
  }
  map.on('dragstart', () => { if (mode === 'nav') $('followBtn').classList.remove('on'); });
  document.addEventListener('visibilitychange', async () => {
    if (document.visibilityState === 'visible' && mode === 'nav' && !wake) {
      try { wake = await navigator.wakeLock?.request('screen'); } catch (_) {}
    }
  });

  // ------------------------------------------------------------------ settings
  const COLORS = ['#2F80ED', '#00B894', '#8E44AD', '#E67E22', '#E84393', '#00A8E8'];
  let routeColor = localStorage.getItem('w.color') || COLORS[0];
  function exclude() {
    const e = [];
    if (localStorage.getItem('w.tolls') === '1') e.push('toll');
    if (localStorage.getItem('w.highways') === '1') e.push('motorway');
    return e;
  }
  function lighter(hex) {
    const n = parseInt(hex.slice(1), 16);
    const m = (c) => Math.round(c + (255 - c) * 0.55);
    return '#' + [(n >> 16) & 255, (n >> 8) & 255, n & 255].map(m).map((c) => c.toString(16).padStart(2, '0')).join('');
  }
  function applyRouteColor() {
    if (!map.getLayer('route')) return;
    map.setPaintProperty('route', 'line-color', routeColor);
    map.setPaintProperty('route-glow', 'line-color', routeColor);
    map.setPaintProperty('route-core', 'line-color', lighter(routeColor));
  }
  function syncSettings() {
    document.querySelectorAll('#settings .seg').forEach((seg) => {
      const cur = { lang, look: tripLook, view: flat ? '2d' : '3d' }[seg.dataset.key];
      seg.querySelectorAll('button').forEach((b) => b.classList.toggle('on', b.dataset.v === cur));
    });
    $('sVoice').checked = !muted;
    $('sTraffic').checked = traffic;
    $('sTolls').checked = localStorage.getItem('w.tolls') === '1';
    $('sHighways').checked = localStorage.getItem('w.highways') === '1';
    const box = $('colors');
    box.innerHTML = '';
    for (const c of COLORS) {
      const b = document.createElement('button');
      b.style.background = c;
      b.classList.toggle('on', c === routeColor);
      b.onclick = () => { routeColor = c; localStorage.setItem('w.color', c); applyRouteColor(); syncSettings(); };
      box.appendChild(b);
    }
  }
  $('setBtn').onclick = () => { syncSettings(); $('settings').hidden = false; };
  $('setClose').onclick = () => ($('settings').hidden = true);
  $('settings').onclick = (e) => { if (e.target.id === 'settings') $('settings').hidden = true; };
  document.querySelectorAll('#settings .seg button').forEach((b) => {
    b.onclick = () => {
      const k = b.parentElement.dataset.key, v = b.dataset.v;
      if (k === 'lang') setLang(v);
      if (k === 'look') { tripLook = v; localStorage.setItem('w.look', v); if (mode === 'nav') map.setConfigProperty('basemap', 'lightPreset', v); }
      if (k === 'view') { flat = v === '2d'; localStorage.setItem('w.flat', flat ? '1' : '0'); updateViewBtn(); }
      syncSettings();
    };
  });
  $('sVoice').onchange = () => { muted = !$('sVoice').checked; localStorage.setItem('w.voice', muted ? '0' : '1'); $('muteBtn').textContent = muted ? '🔇' : '🔊'; };
  $('sTraffic').onchange = () => { if ($('sTraffic').checked !== traffic) $('trafficBtn').onclick(); };
  $('sTolls').onchange = () => localStorage.setItem('w.tolls', $('sTolls').checked ? '1' : '0');
  $('sHighways').onchange = () => localStorage.setItem('w.highways', $('sHighways').checked ? '1' : '0');
  $('clearFavs').onclick = () => { if (confirm(tr('مسح كل المفضلة؟', 'Clear all favourites?'))) { saveFavs([]); renderFavs(); } };
  $('muteBtn').textContent = muted ? '🔇' : '🔊';
  const origMute = $('muteBtn').onclick;
  $('muteBtn').onclick = () => { origMute(); localStorage.setItem('w.voice', muted ? '0' : '1'); };

  // ------------------------------------------------------------------ AR
  // Camera with the route drawn on the real street: position from GPS on the
  // route (moved forward with the speed between fixes), heading from the
  // road, tilt/roll from the phone's motion sensors.
  const cal = {
    yaw: +(localStorage.getItem('ar.yaw') || 0),
    fov: +(localStorage.getItem('ar.fov') || 60),
    h: +(localStorage.getItem('ar.h') || 1.3),
    // the road nearest the car is hidden by the dashboard: start the path here
    start: +(localStorage.getItem('ar.start') || 9),
    // the car drives in a lane right of the street's centre line: + = right (m)
    side: +(localStorage.getItem('ar.side') ?? 1),
  };
  let arOn = false, arStream = null, tilt = { beta: 90, gamma: 0, ok: false };
  // World-locked camera direction (compass), so the path stays on the street
  // when the phone turns. Null until the phone reports an absolute heading.
  let camHeading = null;
  let headOffset = null; // phone direction minus road direction (slowly learned)
  let fix = null; // { along, t, speed }
  function onOrient(e) {
    if (e.beta == null) return;
    const k = 0.15;
    tilt.beta += (e.beta - tilt.beta) * k;
    tilt.gamma += (e.gamma - tilt.gamma) * k;
    tilt.ok = true;
    // Direction the back camera points, from alpha/beta/gamma. Only its
    // CHANGES are used (Safari's compass is wrong for an upright phone), so a
    // relative alpha is fine.
    let h = null;
    if (e.alpha != null) {
      // Direction of the back camera (-z) from alpha/beta/gamma.
      const A = rad(e.alpha), B = rad(e.beta), G = rad(e.gamma || 0);
      const vx = -(Math.cos(A) * Math.sin(G) + Math.sin(A) * Math.sin(B) * Math.cos(G));
      const vy = -(Math.sin(A) * Math.sin(G) - Math.cos(A) * Math.sin(B) * Math.cos(G));
      if (vx * vx + vy * vy > 1e-3) h = (deg(Math.atan2(vx, vy)) + 360) % 360;
    }
    if (h != null && e.type === 'deviceorientation') {
      camHeading = camHeading == null ? h : (camHeading + angDiff(camHeading, h) * 0.35 + 360) % 360;
    }
  }
  async function openAr() {
    if (!nav) return;
    try {
      if (typeof DeviceOrientationEvent !== 'undefined' && DeviceOrientationEvent.requestPermission) {
        await DeviceOrientationEvent.requestPermission();
      }
    } catch (_) {}
    window.addEventListener('deviceorientation', onOrient);
    window.addEventListener('deviceorientationabsolute', onOrient);
    try {
      arStream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: 'environment' } }, audio: false });
      $('arVideo').srcObject = arStream;
    } catch (_) {
      toast(tr('تعذّر فتح الكاميرا. اسمح للموقع باستخدام الكاميرا.', 'Could not open the camera. Allow camera access.'), 5000);
      return;
    }
    $('cYaw').value = cal.yaw; $('cFov').value = cal.fov; $('cH').value = cal.h; $('cStart').value = cal.start; $('cSide').value = cal.side;
    $('ar').hidden = false;
    vis.lat = 0; vis.yaw = 0; headOffset = null; camHeading = null;
    arOn = true;
    requestAnimationFrame(arFrame);
  }
  function closeAr() {
    arOn = false;
    $('ar').hidden = true;
    $('arCalPanel').hidden = true;
    window.removeEventListener('deviceorientation', onOrient);
    window.removeEventListener('deviceorientationabsolute', onOrient);
    arStream?.getTracks().forEach((t) => t.stop());
    arStream = null;
  }
  // AR on the website is locked while it is being improved (the app has it).
  const AR_LOCKED = true;
  $('arBtn').onclick = AR_LOCKED
    ? () => toast(tr('🔒 الواقع المعزز قيد التطوير على الموقع. جرّبه في تطبيق ودّيني.',
        '🔒 AR is under development on the web. Try it in the Waddini app.'), 4000)
    : openAr;
  $('arClose').onclick = () => {
    closeAr();
    // Back to the tilted 3D trip view, following the car.
    flat = false;
    localStorage.setItem('w.flat', '0');
    updateViewBtn();
    following = true;
    $('followBtn').classList.add('on');
    navUpdate();
  };
  $('arCal').onclick = () => ($('arCalPanel').hidden = !$('arCalPanel').hidden);
  for (const [id, k] of [['cYaw', 'yaw'], ['cFov', 'fov'], ['cH', 'h'], ['cStart', 'start'], ['cSide', 'side']]) {
    $(id).oninput = () => { cal[k] = +$(id).value; localStorage.setItem('ar.' + k, cal[k]); };
  }

  // ---- Road recognition (camera) ----------------------------------------
  // Learns the colour of the road just in front of the car, finds where the
  // road surface ends on each side (kerb, pavement, sand, parked cars),
  // ignoring thin lane marks. The path is kept inside those edges, and the
  // edges' direction corrects the compass.
  const vis = { lat: 0, yaw: 0, edges: [], seen: 0, last: 0 };
  const pc = document.createElement('canvas');
  const pctx = pc.getContext('2d', { willReadFrequently: true });
  function fitLine(ys, xs) {
    const once = (idx) => {
      let sy = 0, sx = 0, syy = 0, sxy = 0;
      for (const i of idx) { sy += ys[i]; sx += xs[i]; syy += ys[i] * ys[i]; sxy += ys[i] * xs[i]; }
      const m = idx.length, den = m * syy - sy * sy;
      if (Math.abs(den) < 1e-6) return null;
      const a = (m * sxy - sy * sx) / den;
      return { a, b: (sx - a * sy) / m };
    };
    if (ys.length < 8) return null;
    let idx = ys.map((_, i) => i);
    let ln = once(idx);
    if (!ln) return null;
    idx = idx.filter((i) => Math.abs(ln.a * ys[i] + ln.b - xs[i]) < 5);
    if (idx.length < 8) return null;
    ln = once(idx);
    return ln && Math.abs(ln.a) < 4 ? ln : null;
  }
  function detectRoad(W, H, P) {
    const v = $('arVideo');
    const now = performance.now();
    if (now - vis.last < 140 || !v.videoWidth) return;
    vis.last = now;
    const PW = 96, PH = Math.round((96 * H) / W);
    if (pc.width !== PW || pc.height !== PH) { pc.width = PW; pc.height = PH; }
    // Same crop as the on-screen video (object-fit: cover).
    const c = Math.max(W / v.videoWidth, H / v.videoHeight);
    const ox = (W - v.videoWidth * c) / 2, oy = (H - v.videoHeight * c) / 2;
    try { pctx.drawImage(v, -ox / c, -oy / c, W / c, H / c, 0, 0, PW, PH); } catch (_) { return; }
    const px = pctx.getImageData(0, 0, PW, PH).data;
    const g = new Float32Array(PW * PH);
    for (let i = 0, j = 0; i < g.length; i++, j += 4) g[i] = (px[j] * 77 + px[j + 1] * 150 + px[j + 2] * 29) / 256;
    const at = (x, y) => g[y * PW + x];
    const toS = (x, y) => [(x * W) / PW, (y * H) / PH];
    const hz = H / 2 + P.focal * Math.tan(P.elev);
    const y0 = Math.max(Math.round(PH * 0.3), Math.min(Math.round(PH * 0.8), Math.round((hz / H) * PH) + 3));
    // The road closer than ~6 m is hidden by the bonnet/dashboard: look only
    // above that row, and above the dashboard's edge if one is seen.
    const yNear = H / 2 + P.focal * Math.tan(Math.atan(cal.h / 6) + P.elev);
    let yBot = Math.round(PH * 0.96);
    if (yNear > 0 && yNear < H) yBot = Math.min(yBot, Math.round((yNear / H) * PH));
    for (let y = Math.max(y0 + 6, Math.round(PH * 0.45)); y < yBot; y++) {
      // A dashboard edge: a strong horizontal edge across most of the width.
      let strong = 0;
      for (let x = 2; x < PW - 2; x += 2) {
        if (Math.abs(at(x, y + 1) - at(x, y - 1)) > 28) strong++;
      }
      if (strong > PW * 0.4) { yBot = y - 2; break; }
    }
    if (yBot - y0 < 8) return;
    // 1) Strong mostly-vertical edges below the horizon (kerbs, road edges).
    const mags = [], pts = [];
    for (let y = Math.max(1, y0); y < yBot; y++) for (let x = 1; x < PW - 1; x++) {
      const gx = (at(x + 1, y - 1) + 2 * at(x + 1, y) + at(x + 1, y + 1)) - (at(x - 1, y - 1) + 2 * at(x - 1, y) + at(x - 1, y + 1));
      const gy = (at(x - 1, y + 1) + 2 * at(x, y + 1) + at(x + 1, y + 1)) - (at(x - 1, y - 1) + 2 * at(x, y - 1) + at(x + 1, y - 1));
      const m = Math.hypot(gx, gy);
      mags.push(m);
      if (Math.abs(gx) > 0.4 * Math.abs(gy)) pts.push([x, y, m]);
    }
    if (!mags.length) return;
    const sorted = mags.slice().sort((a, b) => a - b);
    const th = Math.max(25, sorted[Math.floor(sorted.length * 0.85)]);
    // 2) Hough vote on (slope, x at the bottom row).
    const NS = 81, nb = Math.ceil((3 * PW) / 2);
    const acc = new Int32Array(NS * nb);
    for (const [x, y, m] of pts) {
      if (m < th) continue;
      for (let s = 0; s < NS; s++) {
        const a = -3 + s * 0.075;
        const b = Math.floor((x + a * (yBot - y) + PW) / 2);
        if (b >= 0 && b < nb) acc[s * nb + b]++;
      }
    }
    const minV = 0.3 * (yBot - y0);
    const cands = [];
    for (let s = 0; s < NS; s++) for (let b = 1; b < nb - 1; b++) {
      const vv = acc[s * nb + b];
      if (vv < minV || vv < acc[s * nb + b - 1] || vv < acc[s * nb + b + 1]) continue;
      if (s > 0 && vv < acc[(s - 1) * nb + b]) continue;
      if (s < NS - 1 && vv < acc[(s + 1) * nb + b]) continue;
      const a = -3 + s * 0.075, xb = b * 2 + 1 - PW;
      cands.push({ v: vv, a, b: xb - a * yBot });
    }
    cands.sort((p, q) => q.v - p.v);
    const lines = [];
    for (const ln of cands) {
      const xAt = (y) => ln.a * y + ln.b;
      if (lines.some((o) => Math.abs(o.a * yBot + o.b - xAt(yBot)) < 6 && Math.abs(o.a * y0 + o.b - xAt(y0)) < 4)) continue;
      // 3) Which side is road? Asphalt is the darker side of a kerb/edge.
      let l = 0, r = 0, k = 0;
      for (let y = y0 + 2; y < yBot; y += 2) {
        const x = Math.round(xAt(y));
        if (x < 7 || x >= PW - 7) continue;
        for (let d = 2; d < 6; d++) { l += at(x - d, y); r += at(x + d, y); }
        k += 4;
      }
      if (k < 16) continue;
      l /= k; r /= k;
      if (Math.abs(l - r) < 8) continue;
      // The car is ON the road: the road is on the side of the edge facing
      // the bottom-centre of the picture (works by day and night).
      const xb = ln.a * yBot + ln.b;
      if (Math.abs(xb - PW / 2) < PW * 0.08) continue;
      lines.push({ ...ln, roadLeft: xb > PW / 2 });
      if (lines.length >= 4) break;
    }
    if (!lines.length) return;
    vis.seen = now;
    vis.edges = [];
    // 4) Keep the path on the road side of the nearest edge.
    const rowS = P.ribbon ? P.ribbon[1] : H * 0.78;
    const rowP = (rowS / H) * PH;
    const ribLat = P.ribbon ? P.ground(...P.ribbon)?.[0] : null;
    let best = null;
    for (const ln of lines) {
      const sp = toS(ln.a * rowP + ln.b, rowP);
      const gp = P.ground(...sp);
      if (!gp || ribLat == null) continue;
      const dist = Math.abs(gp[0] - ribLat);
      if (!best || dist < best.dist) best = { ln, edgeLat: gp[0], dist };
    }
    for (const ln of lines.slice(0, 2)) {
      const near = PH * 0.95, far = y0 + (yBot - y0) * 0.3;
      vis.edges.push([toS(ln.a * near + ln.b, near), toS(ln.a * far + ln.b, far)]);
    }
    if (best) {
      // Road on the left of this edge → path centre 1.75 m left of it (a lane).
      const inside = best.ln.roadLeft ? best.edgeLat - 1.75 : best.edgeLat + 1.75;
      const wrongSide = best.ln.roadLeft ? ribLat > best.edgeLat - 0.9 : ribLat < best.edgeLat + 0.9;
      if (wrongSide) vis.lat += (inside - ribLat) * 0.3;
    }
    // 5) The edge runs along the road: its direction corrects the compass.
    const main = lines[0];
    const nearY = PH * 0.9, farY = y0 + (yBot - y0) * 0.35;
    const ga = P.ground(...toS(main.a * nearY + main.b, nearY));
    const gb = P.ground(...toS(main.a * farY + main.b, farY));
    if (ga && gb && gb[1] - ga[1] > 3) {
      const ang = Math.atan2(gb[0] - ga[0], gb[1] - ga[1]);
      let err = deg(P.roadHd - ang - P.psiRaw);
      err = ((err + 540) % 360) - 180;
      if (Math.abs(err) < 25) vis.yaw = Math.max(-12, Math.min(12, vis.yaw + (err - vis.yaw) * 0.05));
    }
  }

  function arFrame() {
    if (!arOn) return;
    requestAnimationFrame(arFrame);
    const cv = $('arCanvas');
    const W = cv.clientWidth, H = cv.clientHeight, dpr = devicePixelRatio || 1;
    if (cv.width !== W * dpr) { cv.width = W * dpr; cv.height = H * dpr; }
    const g = cv.getContext('2d');
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    g.clearRect(0, 0, W, H);
    const n = nav;
    if (!n || !fix) return;
    const dt = Math.min(3, (performance.now() - fix.t) / 1000);
    const along = fix.along + (fix.speed || 0) * dt;
    const o = pointAlong(n, along);
    const kx = 111320 * Math.cos(rad(o[1])), ky = 110540;
    const local = (p) => [(p[0] - o[0]) * kx, (p[1] - o[1]) * ky];
    const a2 = local(pointAlong(n, along + 12));
    // Camera direction: compass when available (world-locked), otherwise the road.
    const roadHd = Math.atan2(a2[0], a2[1]);
    // Phone turning → path moves at once (motion sensor); over ~1.5 s it
    // settles on the road direction (phone in a holder faces the road).
    let hd = deg(roadHd);
    if (camHeading != null) {
      const diff = angDiff(deg(roadHd), camHeading); // phone vs road
      headOffset = headOffset == null ? diff : headOffset + angDiff(headOffset, diff) * 0.012;
      hd = camHeading - headOffset;
    }
    const psiRaw = rad(hd) + rad(cal.yaw);
    const psi = psiRaw + rad(vis.yaw);
    // Portrait phone in a stand: beta 90 = upright; less = looking down.
    const elev = rad((tilt.ok ? tilt.beta : 90) - 90);
    const roll = rad(tilt.ok ? -tilt.gamma : 0);
    const sp = Math.sin(psi), cp = Math.cos(psi), se = Math.sin(elev), ce = Math.cos(elev);
    const f = [sp * ce, cp * ce, se], r = [cp, -sp, 0], u = [-sp * se, -cp * se, ce];
    const focal = W / 2 / Math.tan(rad(cal.fov) / 2);
    const cr = Math.cos(roll), sr = Math.sin(roll);
    const proj = (e, nn, up) => {
      const dz = up - cal.h;
      const zc = e * f[0] + nn * f[1] + dz * f[2];
      if (zc < 1.2) return null;
      const xc = e * r[0] + nn * r[1] + dz * r[2], yc = e * u[0] + nn * u[1] + dz * u[2];
      const px = (focal * xc) / zc, py = (-focal * yc) / zc;
      return [W / 2 + px * cr - py * sr, H / 2 + px * sr + py * cr];
    };
    const headAt = (a) => { const p = local(pointAlong(n, a)), q = local(pointAlong(n, a + 2)); return [p, Math.atan2(q[0] - p[0], q[1] - p[1])]; };
    // Screen point → road point (sideways m, forward m) from the camera.
    const ground = (sx, sy) => {
      const dx = sx - W / 2, dy = sy - H / 2;
      const px = dx * cr + dy * sr, py = -dx * sr + dy * cr;
      const xc = px / focal, yc = -py / focal;
      const dirZ = yc * u[2] + f[2];
      if (dirZ > -0.01) return null;
      const t = cal.h / -dirZ;
      return [t * xc, t * (ce - yc * se)];
    };
    const ribbon = (() => {
      const [p0, hd] = headAt(along + 9);
      const nx = Math.cos(hd), ny = -Math.sin(hd);
      return proj(p0[0] + nx * (vis.lat + cal.side), p0[1] + ny * (vis.lat + cal.side), 0);
    })();
    detectRoad(W, H, { ground, elev, focal, psiRaw, ribbon, roadHd: (() => { const [, h1] = headAt(along + 10); return h1; })() });
    // Keep the path on the street the camera sees (fades back to the route
    // before the turn so the turn sign stays at the real junction).
    const shift = (a) => { const d = a - along; return cal.side + (d < 80 ? vis.lat : vis.lat * Math.max(0, 1 - (d - 80) / 70)); };
    // Detected road edges
    if (vis.edges.length && performance.now() - vis.seen < 900) {
      g.strokeStyle = 'rgba(46,204,113,.9)'; g.lineWidth = 4; g.lineCap = 'round';
      for (const [a, b] of vis.edges) { g.beginPath(); g.moveTo(...a); g.lineTo(...b); g.stroke(); }
    }
    $('arSeen').hidden = !(performance.now() - vis.seen < 900);
    const L = [], R = [];
    const end = Math.min(n.total, along + 220);
    for (let a = along + cal.start; a < end; a += 2) {
      const [p0, hd] = headAt(a);
      const nx = Math.cos(hd), ny = -Math.sin(hd);
      const p = [p0[0] + nx * shift(a), p0[1] + ny * shift(a)];
      const l = proj(p[0] - nx * 0.8, p[1] - ny * 0.8, 0), rr = proj(p[0] + nx * 0.8, p[1] + ny * 0.8, 0);
      if (!l || !rr) { if (L.length) break; continue; }
      L.push(l); R.push(rr);
    }
    if (L.length > 1) {
      g.beginPath();
      g.moveTo(...L[0]);
      L.forEach((p) => g.lineTo(...p));
      R.slice().reverse().forEach((p) => g.lineTo(...p));
      g.closePath();
      g.shadowColor = routeColor; g.shadowBlur = 20;
      g.fillStyle = routeColor + '99';
      g.fill();
      g.shadowBlur = 0;
      g.strokeStyle = lighter(routeColor); g.lineWidth = 2; g.stroke();
      // chevrons every 8 m
      g.fillStyle = 'rgba(255,255,255,.92)';
      for (let a = along + cal.start + 4 - ((along + cal.start + 4) % 8); a < end - 2; a += 8) {
        const [p0, hd] = headAt(a);
        const fx = Math.sin(hd), fy = Math.cos(hd), nx = Math.cos(hd), ny = -Math.sin(hd);
        const p = [p0[0] + nx * shift(a), p0[1] + ny * shift(a)];
        const pts = [proj(p[0] - nx * 0.6 - fx * 0.6, p[1] - ny * 0.6 - fy * 0.6, 0.01), proj(p[0] + fx, p[1] + fy, 0.01),
          proj(p[0] + nx * 0.6 - fx * 0.6, p[1] + ny * 0.6 - fy * 0.6, 0.01), proj(p[0], p[1], 0.01)];
        if (pts.some((x) => !x)) continue;
        g.beginPath(); g.moveTo(...pts[0]); pts.slice(1).forEach((x) => g.lineTo(...x)); g.closePath(); g.fill();
      }
    }
    // Turn sign above the real junction
    if (fix.manAlong && fix.manAlong - along > 3 && fix.manAlong - along < 300) {
      // Same side shift as the path, so the sign stands over your lane.
      const [m0, mh] = headAt(fix.manAlong - 2);
      const sh = shift(fix.manAlong);
      const m = [m0[0] + Math.cos(mh) * sh, m0[1] - Math.sin(mh) * sh];
      const top = proj(m[0], m[1], 3.2), base = proj(m[0], m[1], 0);
      if (top) {
        const sz = Math.max(46, Math.min(130, 1600 / Math.max(5, fix.manAlong - along)));
        if (base) { g.strokeStyle = 'rgba(255,255,255,.7)'; g.lineWidth = 3; g.beginPath(); g.moveTo(top[0], top[1] + sz / 2); g.lineTo(...base); g.stroke(); }
        g.fillStyle = routeColor; g.beginPath(); g.arc(top[0], top[1], sz / 2, 0, 7); g.fill();
        g.strokeStyle = '#fff'; g.lineWidth = 4; g.stroke();
        g.fillStyle = '#fff'; g.font = `${Math.round(sz * 0.6)}px system-ui`; g.textAlign = 'center'; g.textBaseline = 'middle';
        g.fillText(fix.icon || '↑', top[0], top[1] + 2);
      }
    }
  }
})();
