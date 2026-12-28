/* ودّيني · Waddini — web version (Mapbox GL JS). Ai Cell. */
(() => {
  'use strict';
  const CFG = window.WADDINI || {};
  const TOKEN = CFG.token || '';
  const BBOX = [44.10, 33.12, 44.65, 33.55]; // Baghdad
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
    $('langBtn').textContent = lang === 'ar' ? 'EN' : 'عربي';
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

  setTimeout(() => $('splash').classList.add('gone'), 1500);
  $('appBtn').href = CFG.apk || '#';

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
    config: { basemap: { lightPreset: preset(), show3dObjects: true, showPointOfInterestLabels: true } },
    attributionControl: true,
  });

  let traffic = localStorage.getItem('w.traffic') !== '0';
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
    map.addLayer({ id: 'jam', type: 'line', source: 'jam', slot: 'middle', layout: { 'line-cap': 'round' },
      paint: { 'line-color': ['match', ['get', 'c'], 'severe', '#B0123B', '#FF4D4D'], 'line-width': 4, 'line-emissive-strength': 1 } });
    map.addLayer({ id: 'dest', type: 'symbol', source: 'dest', layout: {
      'text-field': ['get', 't'], 'text-size': 15, 'text-anchor': 'bottom', 'text-offset': [0, -1.2], 'text-allow-overlap': true,
    }, paint: { 'text-color': '#fff', 'text-halo-color': 'rgba(14,20,36,.95)', 'text-halo-width': 6, 'text-emissive-strength': 1 } });
    map.on('click', 'alts', (e) => {
      const i = e.features?.[0]?.properties?.i;
      if (i != null) selectRoute(+i);
    });
    // Tap a place name on the map → drive there.
    try {
      map.addInteraction('poi-click', {
        type: 'click', target: { featuresetId: 'poi', importId: 'basemap' },
        handler: (e) => {
          if (mode !== 'browse') return false;
          const f = e.feature;
          const c = f.geometry.coordinates;
          openPreview({ name: f.properties.name || tr('مكان', 'Place'), addr: f.properties.class || '', lng: c[0], lat: c[1] });
          return true;
        },
      });
    } catch (_) { /* older style */ }
  });
  // Long press / right click anywhere → drive there.
  map.on('contextmenu', (e) => {
    if (mode !== 'browse') return;
    openPreview({ name: tr('موقع محدد', 'Dropped pin'), addr: e.lngLat.lat.toFixed(5) + ', ' + e.lngLat.lng.toFixed(5), lng: e.lngLat.lng, lat: e.lngLat.lat });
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
  $('langBtn').onclick = () => {
    lang = lang === 'ar' ? 'en' : 'ar';
    localStorage.setItem('w.lang', lang);
    applyLang();
    try { map.setLanguage(lang); } catch (_) {}
    renderFavs();
  };

  // ------------------------------------------------------------------ search
  const norm = (s) => (s || '').toLowerCase()
    .replace(/[\u064B-\u065F\u0670\u0640]/g, '')
    .replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/ئ/g, 'ي').replace(/ؤ/g, 'و')
    .replace(/[^\p{L}\p{N}\s]/gu, ' ').replace(/\s+/g, ' ').trim();
  let places = [];
  fetch('places.json').then((r) => (r.ok ? r.json() : [])).then((d) => {
    places = (Array.isArray(d) ? d : d.places || []).map((p) => Array.isArray(p)
      ? { ar: p[0], en: p[1], lat: p[2], lng: p[3], kind: p[4], alt: p[5], area: p[6] } : p)
      .map((p) => ({ ...p, key: norm([p.ar, p.en, p.alt].filter(Boolean).join(' ')) }));
  }).catch(() => {});

  function localSearch(q) {
    const words = norm(q).split(' ').filter(Boolean);
    if (!words.length) return [];
    const out = [];
    for (const p of places) {
      let score = 0;
      for (const w of words) {
        const i = p.key.indexOf(w);
        if (i < 0) { score = -1; break; }
        score += i === 0 || p.key[i - 1] === ' ' ? 3 : 1;
      }
      if (score > 0) out.push([score, p]);
      if (out.length > 400) break;
    }
    out.sort((a, b) => b[0] - a[0]);
    return out.slice(0, 7).map(([, p]) => ({
      name: (lang === 'ar' ? p.ar || p.en : p.en || p.ar), addr: p.area || p.kind || '', lng: p.lng, lat: p.lat,
    }));
  }
  async function mapboxSearch(q) {
    const prox = pos ? `${pos.lng},${pos.lat}` : HOME.join(',');
    const url = `https://api.mapbox.com/search/geocode/v6/forward?q=${encodeURIComponent(q)}&bbox=${BBOX.join(',')}` +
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
  $('q').addEventListener('input', () => {
    const q = $('q').value.trim();
    clearTimeout($('q')._t);
    if (!q) { $('results').hidden = true; return; }
    $('q')._t = setTimeout(async () => {
      const seq = ++searchSeq;
      const local = localSearch(q);
      showResults(local);
      const remote = await mapboxSearch(q);
      if (seq !== searchSeq) return;
      const seen = new Set(local.map((r) => r.lat.toFixed(4) + r.lng.toFixed(4)));
      showResults([...local, ...remote.filter((r) => !seen.has(r.lat.toFixed(4) + r.lng.toFixed(4)))].slice(0, 10));
    }, 250);
  });
  function showResults(list) {
    const box = $('results');
    box.innerHTML = '';
    if (!list.length) {
      box.innerHTML = `<div class="res"><span class="a">${tr('لا توجد نتائج', 'No results')}</span></div>`;
    }
    for (const r of list) {
      const el = document.createElement('div');
      el.className = 'res';
      el.innerHTML = '<span>📍</span><div><div class="n"></div><div class="a"></div></div>';
      el.querySelector('.n').textContent = r.name;
      el.querySelector('.a').textContent = r.addr;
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
  async function fetchRoutes(from, to) {
    const url = `${DIR}${from[0]},${from[1]};${to[0]},${to[1]}?alternatives=true&geometries=geojson&overview=full&steps=true` +
      `&banner_instructions=true&voice_instructions=true&voice_units=metric&language=${lang}` +
      `&annotations=congestion,maxspeed&access_token=${TOKEN}`;
    const d = await (await fetch(url)).json();
    if (!d.routes?.length) throw new Error(d.message || 'no route');
    return d.routes;
  }
  function setMode(m) {
    mode = m;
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
  let muted = false, northUp = false, flat = localStorage.getItem('w.flat') === '1';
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

  let rerouting = false;
  async function reroute() {
    if (rerouting || !pos || !dest) return;
    rerouting = true;
    toast(tr('جارٍ تغيير المسار…', 'Rerouting…'));
    speak(tr('جارٍ تغيير المسار', 'Rerouting'));
    try {
      const r = await fetchRoutes([pos.lng, pos.lat], [dest.lng, dest.lat]);
      if (mode === 'nav') { nav = prepare(r[0]); routes = [r[0]]; sel = 0; drawRoutes(); }
    } catch (_) {}
    rerouting = false;
  }

  function navUpdate() {
    const n = nav;
    if (!n || !pos) return;
    const s = snap(n, [pos.lng, pos.lat]);
    n.seg = s.seg;
    n.off = s.d > Math.max(40, (pos.acc || 0) * 1.2) ? n.off + 1 : 0;
    if (n.off >= 3) { n.off = 0; reroute(); }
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
})();
