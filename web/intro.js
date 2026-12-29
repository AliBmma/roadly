/* Waddini intro: a real 3D scene drawn on a canvas.
   A car drives as the road is built (the و of the real Noto Kufi letter), with
   the camera low behind it; the camera then rises and pulls back to a view
   from above showing the whole letter, and دّيني appears beside it. */
(() => {
  const ROAD = 'M 364.78 196.88 C 364.79 195.97, 364.83 193.26, 364.85 191.45 C 364.86 189.63, 364.85 187.82, 364.85 186.01 C 364.85 184.20, 364.85 182.39, 364.85 180.58 C 364.85 178.76, 364.85 176.95, 364.85 175.14 C 364.85 173.33, 364.85 171.52, 364.85 169.71 C 364.85 167.90, 364.85 166.08, 364.85 164.27 C 364.84 162.46, 365.19 160.52, 364.84 158.84 C 364.50 157.16, 364.02 155.00, 362.78 154.20 C 361.54 153.40, 359.20 153.99, 357.40 154.02 C 355.60 154.05, 353.78 154.23, 351.98 154.38 C 350.17 154.53, 348.36 154.67, 346.57 154.93 C 344.78 155.19, 342.95 155.40, 341.24 155.93 C 339.52 156.46, 337.80 157.18, 336.28 158.11 C 334.75 159.05, 333.27 160.22, 332.10 161.55 C 330.92 162.89, 329.96 164.51, 329.23 166.14 C 328.50 167.78, 328.13 169.60, 327.73 171.36 C 327.32 173.12, 326.84 174.92, 326.79 176.71 C 326.74 178.50, 327.09 180.32, 327.42 182.09 C 327.75 183.86, 328.07 185.71, 328.78 187.34 C 329.49 188.98, 330.46 190.64, 331.68 191.90 C 332.91 193.17, 334.52 194.20, 336.14 194.94 C 337.75 195.67, 339.59 196.01, 341.37 196.33 C 343.14 196.65, 344.97 196.72, 346.78 196.84 C 348.58 196.96, 350.39 197.00, 352.20 197.05 C 354.01 197.10, 355.83 197.11, 357.64 197.12 C 359.45 197.13, 361.92 196.42, 363.07 197.12 C 364.22 197.82, 364.41 199.70, 364.55 201.30 C 364.70 202.89, 364.21 204.91, 363.95 206.70 C 363.68 208.49, 363.42 210.30, 362.96 212.04 C 362.50 213.78, 362.05 215.61, 361.18 217.15 C 360.31 218.69, 359.07 220.15, 357.71 221.30 C 356.36 222.45, 354.72 223.39, 353.06 224.05 C 351.41 224.72, 349.56 224.99, 347.78 225.28 C 346.00 225.58, 344.18 225.76, 342.38 225.82 C 340.57 225.87, 338.75 225.75, 336.95 225.60 C 335.15 225.44, 333.35 225.15, 331.57 224.89 C 329.78 224.64, 327.99 223.91, 326.24 224.05 C 324.50 224.20, 322.81 225.20, 321.08 225.76 C 319.36 226.31, 316.76 227.10, 315.89 227.36';
  const REST = 'M50.67100000000002 261.05Q46.65900000000002 261.05 44.47600000000002 258.572Q42.29300000000002 256.094 42.29300000000002 252.082Q42.29300000000002 248.07 44.47600000000002 245.59199999999998Q46.65900000000002 243.114 50.67100000000002 243.114Q54.56500000000002 243.114 56.68900000000002 245.53300000000002Q58.81300000000002 247.952 58.81300000000002 252.082Q58.81300000000002 256.33 56.57100000000002 258.69Q54.32900000000002 261.05 50.67100000000002 261.05ZM72.38300000000002 261.05Q68.48900000000002 261.05 66.24700000000001 258.631Q64.00500000000002 256.212 64.00500000000002 252.082Q64.00500000000002 247.952 66.24700000000001 245.53300000000002Q68.48900000000002 243.114 72.38300000000002 243.114Q76.15900000000002 243.114 78.34200000000001 245.53300000000002Q80.52500000000002 247.952 80.52500000000002 252.082Q80.52500000000002 256.212 78.28300000000002 258.631Q76.04100000000003 261.05 72.38300000000002 261.05Z M48.07500000000002 233.32Q40.16900000000002 233.32 34.56400000000002 229.66199999999998Q28.959000000000017 226.004 25.89100000000002 220.04500000000002Q22.82300000000002 214.086 22.82300000000002 206.888Q22.82300000000002 201.224 23.76700000000002 195.324Q24.71100000000002 189.424 26.48100000000002 183.642H44.29900000000002Q43.00100000000002 188.362 42.47000000000002 192.846Q41.93900000000002 197.33 41.93900000000002 202.404Q41.93900000000002 206.534 43.47300000000002 209.956Q45.00700000000002 213.378 48.07500000000002 215.44299999999998Q51.143000000000015 217.508 55.62700000000002 217.508H76.51300000000002Q80.40700000000001 217.508 83.71100000000001 217.095Q87.01500000000001 216.682 89.02100000000002 215.67899999999997Q91.02700000000002 214.676 91.02700000000002 212.552Q91.02700000000002 210.782 89.19800000000001 209.484Q87.36900000000001 208.186 83.23900000000002 207.124Q76.63100000000001 205.236 72.79600000000002 202.581Q68.96100000000001 199.926 67.36800000000002 196.386Q65.77500000000002 192.846 65.77500000000002 188.48Q65.77500000000002 185.058 66.77800000000002 181.754Q67.78100000000002 178.45 70.02300000000002 175.028Q73.20900000000002 170.308 77.75200000000001 166.53199999999998Q82.29500000000002 162.756 87.25100000000002 160.514Q92.20700000000002 158.272 96.45500000000001 158.272Q98.57900000000002 158.272 100.52600000000001 158.685Q102.47300000000001 159.098 104.12500000000001 159.806Q108.37300000000002 161.812 111.73600000000002 165.70600000000002Q115.09900000000002 169.6 119.70100000000001 176.208Q122.29700000000001 179.984 124.42100000000002 182.639Q126.54500000000002 185.294 127.96100000000001 186.356Q129.967 188.008 132.209 188.598Q134.45100000000002 189.188 136.57500000000002 189.188H137.16500000000002Q137.755 189.188 137.755 189.66V204.41Q137.755 205.0 137.16500000000002 205.0H136.57500000000002Q131.26500000000001 205.0 127.60700000000001 204.351Q123.94900000000001 203.702 121.05800000000002 201.93200000000002Q118.16700000000002 200.162 115.21700000000001 197.094Q114.27300000000001 196.15 112.79800000000002 194.085Q111.32300000000002 192.02 108.96300000000001 188.716Q106.24900000000001 184.822 104.066 182.226Q101.88300000000001 179.63 100.34900000000002 178.45Q98.81500000000001 177.152 97.45800000000001 176.503Q96.10100000000001 175.854 94.56700000000002 175.854Q93.15100000000001 175.854 91.38100000000001 176.798Q89.61100000000002 177.742 87.95900000000002 179.276Q86.30700000000002 180.81 85.24500000000002 182.40300000000002Q84.18300000000002 183.996 84.18300000000002 185.412Q84.18300000000002 186.946 85.06800000000001 188.303Q85.95300000000002 189.66 87.84100000000001 190.781Q89.72900000000001 191.902 92.56100000000002 192.964Q96.21900000000002 194.262 98.87400000000002 195.501Q101.52900000000001 196.74 103.41700000000002 198.038Q107.19300000000001 200.516 108.96300000000002 203.879Q110.73300000000002 207.242 110.73300000000002 211.726Q110.73300000000002 222.346 102.00100000000002 227.833Q93.26900000000002 233.32 75.68700000000001 233.32Z M157.461 127.59199999999998Q153.567 127.59199999999998 151.207 125.05499999999998Q148.847 122.51799999999999 148.847 118.27Q148.847 113.904 151.089 111.48499999999999Q153.33100000000002 109.06599999999999 157.461 109.06599999999999Q161.473 109.06599999999999 163.71500000000003 111.48499999999999Q165.95700000000002 113.904 165.95700000000002 118.27Q165.95700000000002 122.636 163.656 125.11399999999999Q161.35500000000002 127.59199999999998 157.461 127.59199999999998Z M135.985 205.0Q135.395 205.0 135.395 204.41V189.66Q135.395 189.188 135.985 189.188H150.49900000000002V146.118H170.44100000000003V189.188H185.781Q186.371 189.188 186.371 189.66V204.41Q186.371 205.0 185.781 205.0Z M198.64300000000003 232.258Q194.63100000000003 232.258 192.44800000000004 229.78Q190.26500000000001 227.302 190.26500000000001 223.29Q190.26500000000001 219.278 192.44800000000004 216.8Q194.63100000000003 214.322 198.64300000000003 214.322Q202.53700000000003 214.322 204.66100000000003 216.74099999999999Q206.78500000000003 219.16 206.78500000000003 223.29Q206.78500000000003 227.538 204.543 229.89800000000002Q202.30100000000002 232.258 198.64300000000003 232.258ZM220.35500000000002 232.258Q216.461 232.258 214.21900000000002 229.839Q211.97700000000003 227.42000000000002 211.97700000000003 223.29Q211.97700000000003 219.16 214.21900000000002 216.74099999999999Q216.461 214.322 220.35500000000002 214.322Q224.13100000000003 214.322 226.31400000000002 216.74099999999999Q228.497 219.16 228.497 223.29Q228.497 227.42000000000002 226.25500000000002 229.839Q224.01300000000003 232.258 220.35500000000002 232.258Z M184.601 205.0Q184.011 205.0 184.011 204.41V189.66Q184.011 189.188 184.601 189.188H204.661V146.118H224.603V205.0Z M253.04100000000003 126.64800000000001Q248.085 126.64800000000001 245.312 123.58000000000001Q242.53900000000002 120.512 242.53900000000002 115.20200000000001V107.768H250.32700000000003V112.96000000000001Q250.32700000000003 116.028 251.15300000000002 117.739Q251.979 119.45 254.33900000000003 119.45Q256.345 119.45 257.466 118.27000000000001Q258.587 117.09 258.587 114.022V104.81800000000001H265.785V111.662Q265.785 114.14 266.67 115.61500000000001Q267.555 117.09 270.033 117.09Q272.15700000000004 117.09 273.101 115.91Q274.045 114.73 274.045 110.60000000000001V103.048H281.833V112.84200000000001Q281.833 118.152 278.942 121.22Q276.05100000000004 124.28800000000001 270.85900000000004 124.28800000000001Q268.14500000000004 124.28800000000001 266.08000000000004 123.403Q264.015 122.518 262.599 120.748Q261.065 123.69800000000001 258.70500000000004 125.173Q256.345 126.64800000000001 253.04100000000003 126.64800000000001Z M239.353 189.188H278.883Q277.467 183.406 275.63800000000003 178.863Q273.809 174.32 271.803 171.13400000000001Q268.617 165.70600000000002 263.425 161.281Q258.233 156.856 250.681 153.434L259.531 135.852Q270.623 140.10000000000002 278.352 147.416Q286.081 154.732 291.155 165.23399999999998Q296.229 175.736 299.179 189.66V205.0H239.353Z';
  const HEAD = 0.6981;      // share of the road that is the head loop
  const RW = 17.58;        // road width (design units)
  const cv = document.getElementById('introCanvas');
  if (!cv) return;
  const ctx = cv.getContext('2d');
  // Safari only measures paths that are in the page, so attach a hidden SVG.
  const svgNS = 'http://www.w3.org/2000/svg';
  const holder = document.createElementNS(svgNS, 'svg');
  holder.setAttribute('width', '0'); holder.setAttribute('height', '0');
  holder.style.position = 'absolute'; holder.style.visibility = 'hidden';
  const sp = document.createElementNS(svgNS, 'path');
  sp.setAttribute('d', ROAD);
  holder.appendChild(sp);
  document.body.appendChild(holder);
  const L = sp.getTotalLength();
  const N = 240;
  // world: E = design x, N = -design y, Z = up (the letter lies on the ground)
  const P = [];
  for (let i = 0; i <= N; i++) { const q = sp.getPointAtLength((L * i) / N); P.push([q.x, -q.y]); }
  const rest = new Path2D(REST);
  const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const norm = (a) => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
  const lerp = (a, b, t) => a + (b - a) * t;
  const lerp3 = (a, b, t) => [lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t)];
  const clamp = (x) => Math.max(0, Math.min(1, x));
  const ease = (x) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2);
  const easeOut = (x) => 1 - Math.pow(1 - x, 3);
  // point + heading on the road at distance s (extends straight before the start)
  function at(s) {
    if (s <= 0) {
      const d = [P[1][0] - P[0][0], P[1][1] - P[0][1]]; const l = Math.hypot(...d);
      return [P[0][0] + (d[0] / l) * s, P[0][1] + (d[1] / l) * s, Math.atan2(d[0], d[1])];
    }
    const f = Math.min(N - 1e-6, (s / L) * N), i = Math.floor(f), t = f - i;
    const a = P[i], b = P[Math.min(N, i + 1)];
    return [lerp(a[0], b[0], t), lerp(a[1], b[1], t), Math.atan2(b[0] - a[0], b[1] - a[1])];
  }
  const T = { headA: 0.25, headB: 1.35, tailB: 2.05, riseA: 1.5, riseB: 2.9, restA: 2.45, end: 3.6 };
  function built(t) {
    if (t < T.headB) return HEAD * L * ease(clamp((t - T.headA) / (T.headB - T.headA)));
    return L * (HEAD + (1 - HEAD) * easeOut(clamp((t - T.headB) / (T.tailB - T.headB))));
  }
  const CENTER = [200, -178];
  const FINAL_H = 400;

  function draw(t) {
    const dpr = Math.min(2, devicePixelRatio || 1);
    const W = cv.clientWidth, H = cv.clientHeight;
    if (cv.width !== Math.round(W * dpr)) { cv.width = Math.round(W * dpr); cv.height = Math.round(H * dpr); }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, W, H);
    const s = built(t);
    const k = ease(clamp((t - T.riseA) / (T.riseB - T.riseA)));
    // chase camera: behind and above the car, looking ahead along the road
    // camera follows the car's (smoothed) direction, not the road behind,
    // so it stays outside the tight head loop
    const car = at(s), pa = at(s - 14), pb = at(s + 14);
    const hd = Math.atan2(pb[0] - pa[0], pb[1] - pa[1]);
    const dx = Math.sin(hd), dy = Math.cos(hd);
    const chasePos = [car[0] - dx * 46, car[1] - dy * 46, 26], chaseTgt = [car[0] + dx * 34, car[1] + dy * 34, 0];
    const finPos = [CENTER[0], CENTER[1], FINAL_H], finTgt = [CENTER[0], CENTER[1] - 0.001, 0];
    const pos = lerp3(chasePos, finPos, k), tgt = lerp3(chaseTgt, finTgt, k);
    const up = norm(lerp3([0, 0, 1], [0, 1, 0], k));
    const f = norm(sub(tgt, pos)), r = norm(cross(f, up)), u = cross(r, f);
    const fov = (64 - 4 * k) * Math.PI / 180;
    const focal = W / 2 / Math.tan(fov / 2);
    const cy = H * 0.44;
    const proj = (x, y, z) => {
      const d = [x - pos[0], y - pos[1], z - pos[2]];
      const zc = dot(d, f);
      if (zc < 0.8) return null;
      return [W / 2 + (focal * dot(d, r)) / zc, cy - (focal * dot(d, u)) / zc, zc];
    };
    // faint ground grid (sells the 3D), fades as we rise
    ctx.lineWidth = 1;
    ctx.strokeStyle = `rgba(120,160,255,${0.16 * (1 - k)})`;
    for (let g = -400; g <= 800; g += 40) {
      for (const horiz of [0, 1]) {
        ctx.beginPath(); let pen = false;
        for (let q = -400; q <= 600; q += 20) {
          const p = horiz ? proj(q, -g, 0) : proj(g, -q, 0);
          if (!p) { pen = false; continue; }
          if (!pen) { ctx.moveTo(p[0], p[1]); pen = true; } else ctx.lineTo(p[0], p[1]);
        }
        ctx.stroke();
      }
    }
    // the road built so far: raised surface with side walls, drawn far → near
    const top = 4.5, half = RW / 2;
    const n = Math.max(2, Math.ceil((s / L) * N));
    const E = [];
    for (let i = 0; i <= n; i++) {
      const a = at(Math.min(s, (L * i) / N));
      const nx = Math.cos(a[2]), ny = -Math.sin(a[2]);
      E.push({ c: [a[0], a[1]], lx: a[0] - nx * half, ly: a[1] - ny * half, rx: a[0] + nx * half, ry: a[1] + ny * half });
    }
    const quads = [];
    for (let i = 0; i < E.length - 1; i++) {
      const A = E[i], B = E[i + 1];
      const tl = [proj(A.lx, A.ly, top), proj(B.lx, B.ly, top), proj(B.rx, B.ry, top), proj(A.rx, A.ry, top)];
      const wl = [proj(A.lx, A.ly, 0), proj(B.lx, B.ly, 0), proj(B.lx, B.ly, top), proj(A.lx, A.ly, top)];
      const wr = [proj(A.rx, A.ry, 0), proj(B.rx, B.ry, 0), proj(B.rx, B.ry, top), proj(A.rx, A.ry, top)];
      for (const [q, col] of [[wl, '#161C2B'], [wr, '#1E2537'], [tl, null]]) {
        if (q.some((p) => !p)) continue;
        const depth = (q[0][2] + q[1][2] + q[2][2] + q[3][2]) / 4 + (col ? 0.01 : 0);
        quads.push({ q, col, depth, i });
      }
    }
    quads.sort((a, b) => b.depth - a.depth);
    // soft blue glow under the road
    if (s > 12) {
    ctx.save();
    ctx.shadowColor = 'rgba(47,128,237,.8)'; ctx.shadowBlur = 24 * (0.4 + 0.6 * k);
    ctx.strokeStyle = `rgba(47,128,237,${0.12 + 0.25 * k})`; ctx.lineCap = 'round'; ctx.lineJoin = 'round';
    ctx.beginPath(); let pen = false;
    for (const e of E) { const p = proj(e.c[0], e.c[1], 0); if (!p) { pen = false; continue; } if (!pen) { ctx.moveTo(p[0], p[1]); pen = true; } else ctx.lineTo(p[0], p[1]); }
    const pz = k < 0.5 ? proj(car[0], car[1], 0) : proj(CENTER[0], CENTER[1], 0);
    ctx.lineWidth = pz ? (RW * 1.5 * focal) / pz[2] : 20;
    ctx.stroke(); ctx.restore();
    }
    for (const { q, col, i } of quads) {
      ctx.beginPath(); ctx.moveTo(q[0][0], q[0][1]); for (let m = 1; m < 4; m++) ctx.lineTo(q[m][0], q[m][1]); ctx.closePath();
      ctx.fillStyle = col || (i % 2 ? '#4B556F' : '#4D5772');
      ctx.fill();
      if (!col) { ctx.strokeStyle = ctx.fillStyle; ctx.lineWidth = 0.8; ctx.stroke(); }
    }
    // white edges + yellow centre dashes on the surface
    const line = (key, z, style, w, dash) => {
      ctx.save(); ctx.strokeStyle = style; ctx.lineWidth = w; ctx.setLineDash(dash || []); ctx.lineCap = 'round';
      ctx.beginPath(); let on = false;
      for (const e of E) {
        const p = key === 'c' ? proj(e.c[0], e.c[1], z) : key === 'l' ? proj(e.lx, e.ly, z) : proj(e.rx, e.ry, z);
        if (!p) { on = false; continue; }
        if (!on) { ctx.moveTo(p[0], p[1]); on = true; } else ctx.lineTo(p[0], p[1]);
      }
      ctx.stroke(); ctx.restore();
    };
    const sc = pz ? focal / pz[2] : 1;
    line('l', top + 0.05, '#E9EDF5', Math.max(1.2, 1.6 * sc));
    line('r', top + 0.05, '#E9EDF5', Math.max(1.2, 1.6 * sc));
    line('c', top + 0.05, '#FFC72C', Math.max(1, 1.8 * sc), [6 * sc, 5 * sc]);
    // the car at the front of the road
    if (s < L - 0.5 || t < T.tailB + 0.15) {
      const hd = car[2], fx = Math.sin(hd), fy = Math.cos(hd), nx = Math.cos(hd), ny = -Math.sin(hd);
      const z = top + 0.3, sz = 5.5;
      const pts = [[car[0] + fx * sz, car[1] + fy * sz], [car[0] - fx * sz * 0.8 + nx * sz * 0.75, car[1] - fy * sz * 0.8 + ny * sz * 0.75],
        [car[0] - fx * sz * 0.35, car[1] - fy * sz * 0.35], [car[0] - fx * sz * 0.8 - nx * sz * 0.75, car[1] - fy * sz * 0.8 - ny * sz * 0.75]].map((p) => proj(p[0], p[1], z));
      if (pts.every(Boolean)) {
        ctx.beginPath(); ctx.moveTo(pts[0][0], pts[0][1]); pts.slice(1).forEach((p) => ctx.lineTo(p[0], p[1])); ctx.closePath();
        ctx.fillStyle = '#fff'; ctx.shadowColor = '#2F80ED'; ctx.shadowBlur = 12; ctx.fill(); ctx.shadowBlur = 0;
        ctx.strokeStyle = '#2F80ED'; ctx.lineWidth = 1.5; ctx.stroke();
      }
    }
    // rest of the word on the ground, once we look from above
    const a = clamp((t - T.restA) / 0.6);
    if (a > 0) {
      const o = proj(0, 0, 0), ex = proj(1, 0, 0), ey = proj(0, -1, 0);
      if (o && ex && ey) {
        ctx.save();
        ctx.setTransform(dpr * (ex[0] - o[0]), dpr * (ex[1] - o[1]), dpr * (ey[0] - o[0]), dpr * (ey[1] - o[1]), dpr * (o[0] + 14 * (1 - easeOut(a))), dpr * o[1]);
        ctx.globalAlpha = easeOut(a);
        ctx.fillStyle = '#fff';
        ctx.fill(rest);
        ctx.restore();
      }
    }
  }
  window.__introDraw = draw; // for previews
  const t0 = performance.now();
  let done = false;
  const finish = () => {
    if (done) return; done = true;
    document.getElementById('splash')?.classList.add('gone');
  };
  const loop = (now) => {
    if (done) return;
    const t = (now - t0) / 1000;
    draw(Math.min(t, T.end));
    if (t < T.end + 0.3) requestAnimationFrame(loop); else finish();
  };
  if (!window.__introNoAuto) requestAnimationFrame(loop);
  document.getElementById('splash')?.addEventListener('click', finish);
})();
