"""Build the intro's و road from the real Noto Kufi Arabic ExtraBold glyph:
centre line of the letter (for the road) + outlines of دّيني (drawn as paths),
laid out exactly as the font shapes the word ودّيني."""
import json, math
import numpy as np, cv2, uharfbuzz as hb
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.transformPen import TransformPen
from skimage.morphology import skeletonize

FONT = '/tmp/font/package/800ExtraBold/NotoKufiArabic_800ExtraBold.ttf'
data = open(FONT, 'rb').read()
face = hb.Face(data); font = hb.Font(face)
buf = hb.Buffer(); buf.add_str('ودّيني'); buf.guess_segment_properties()
hb.shape(font, buf, {})
tt = TTFont(FONT); gs = tt.getGlyphSet(); order = tt.getGlyphOrder()
upem = tt['head'].unitsPerEm
F = 118.0; S = F / upem
glyphs = []
x = 0
for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
    glyphs.append((order[info.codepoint], info.cluster, x + pos.x_offset, pos.y_offset))
    x += pos.x_advance
total = x
# centre the whole word at x=200, baseline y=205 (SVG units)
X0 = 200 - total * S / 2; BASE = 205
waw = [g for g in glyphs if g[1] == 0]
rest = [g for g in glyphs if g[1] != 0]
print('glyphs', [(g[0], g[1]) for g in glyphs], 'upem', upem)

def outline(gl):
    """SVG path (y down) for a list of glyphs."""
    out = []
    for name, _, gx, gy in gl:
        pen = SVGPathPen(gs)
        tp = TransformPen(pen, (S, 0, 0, -S, X0 + gx * S, BASE - gy * S))
        gs[name].draw(tp)
        out.append(pen.getCommands())
    return ' '.join(out)

def recording(gl):
    rec = []
    for name, _, gx, gy in gl:
        pen = RecordingPen()
        tp = TransformPen(pen, (S, 0, 0, -S, X0 + gx * S, BASE - gy * S))
        gs[name].draw(tp)
        rec += pen.value
    return rec

rest_d = outline(rest)
waw_d = outline(waw)

# ---- centre line of و: rasterise big, skeletonise, trace
K = 8  # px per SVG unit
rec = recording(waw)
pts_all = [p for op, args in rec for p in args]
xs = [p[0] for p in pts_all]; ys = [p[1] for p in pts_all]
minx, maxx, miny, maxy = min(xs)-6, max(xs)+6, min(ys)-6, max(ys)+6
W = int((maxx-minx)*K); H = int((maxy-miny)*K)
img = np.zeros((H, W), np.uint8)
# flatten outline to polygons
def flatten(rec):
    polys = []; cur = []
    def P(p): return [ (p[0]-minx)*K, (p[1]-miny)*K ]
    last = None
    for op, args in rec:
        if op == 'moveTo':
            if cur: polys.append(cur)
            cur = [P(args[0])]; last = args[0]
        elif op == 'lineTo':
            cur.append(P(args[0])); last = args[0]
        elif op == 'qCurveTo':
            pts = [last] + list(args)
            # TrueType implied on-curve points
            ons = [pts[0]]
            ctrl = pts[1:-1]
            seq = []
            for i, c in enumerate(ctrl):
                seq.append(c)
                if i < len(ctrl) - 1:
                    n = ctrl[i+1]; seq.append(((c[0]+n[0])/2, (c[1]+n[1])/2))
            seq.append(pts[-1])
            p0 = pts[0]
            i = 0
            while i < len(seq) - 1:
                c, p1 = seq[i], seq[i+1]
                for t in np.linspace(0, 1, 12)[1:]:
                    x = (1-t)**2*p0[0] + 2*(1-t)*t*c[0] + t*t*p1[0]
                    y = (1-t)**2*p0[1] + 2*(1-t)*t*c[1] + t*t*p1[1]
                    cur.append(P((x, y)))
                p0 = p1; i += 2
            last = pts[-1]
        elif op == 'curveTo':
            p0 = last; c1, c2, p1 = args
            for t in np.linspace(0, 1, 16)[1:]:
                x = (1-t)**3*p0[0]+3*(1-t)**2*t*c1[0]+3*(1-t)*t*t*c2[0]+t**3*p1[0]
                y = (1-t)**3*p0[1]+3*(1-t)**2*t*c1[1]+3*(1-t)*t*t*c2[1]+t**3*p1[1]
                cur.append(P((x, y)))
            last = p1
        elif op in ('closePath', 'endPath'):
            if cur: polys.append(cur); cur = []
    if cur: polys.append(cur)
    return polys
polys = flatten(rec)
cv2.fillPoly(img, [np.array(p, np.int32) for p in polys], 255)
# even-odd for the counter (hole of the head): redraw holes
mask = np.zeros_like(img)
for p in polys:
    m = np.zeros_like(img); cv2.fillPoly(m, [np.array(p, np.int32)], 1); mask ^= m
img = (mask * 255).astype(np.uint8)
cv2.imwrite('/tmp/wawwork/waw_mask.png', img)
dist = cv2.distanceTransform(img, cv2.DIST_L2, 5)
sk = skeletonize(img > 0)
yy, xx = np.nonzero(sk)
thick = 2 * np.median(dist[yy, xx]) / K
print('stroke thickness (svg units)', round(thick, 2))
# graph of skeleton pixels
pix = set(zip(yy.tolist(), xx.tolist()))
def nb(p):
    y, x = p
    return [(y+dy, x+dx) for dy in (-1,0,1) for dx in (-1,0,1) if (dy or dx) and (y+dy, x+dx) in pix]
import networkx as nx
G = nx.Graph()
for p in pix:
    for q in nb(p):
        w = math.hypot(p[0]-q[0], p[1]-q[1]); G.add_edge(p, q, weight=w)
ends = [p for p in G if G.degree(p) == 1]
print('endpoints', len(ends))
tail_end = min(ends, key=lambda p: p[1] - 0.2*p[0])   # leftmost (tail tip)
# Junction: skeleton pixels with degree >= 3, nearest to the loop/stem meet.
juncs = [p for p in G if G.degree(p) >= 3]
# shortest path from tail tip to every junction; choose the junction where the loop starts
best = None
for jn in juncs:
    try:
        path = nx.shortest_path(G, tail_end, jn, weight='weight')
    except nx.NetworkXNoPath:
        continue
    H2 = G.copy(); H2.remove_nodes_from(path[:-1])
    # cycle through jn in the rest
    nbrs = list(H2.neighbors(jn))
    for a in nbrs:
        for b in nbrs:
            if a >= b: continue
            H3 = H2.copy(); H3.remove_node(jn)
            try:
                cyc = nx.shortest_path(H3, a, b, weight='weight')
            except nx.NetworkXNoPath:
                continue
            L = sum(math.hypot(cyc[k][0]-cyc[k+1][0], cyc[k][1]-cyc[k+1][1]) for k in range(len(cyc)-1))
            if L > 200 and (best is None or len(path) > len(best[0]) or L > best[2]):
                best = (path, [jn] + cyc + [jn], L)
tail, loop, _ = best
junction = tail[-1]
# Draw the head counter-clockwise on screen (like handwriting): check orientation
lp = np.array([(p[1], -p[0]) for p in loop], float)
area = 0.5*np.sum(lp[:-1,0]*lp[1:,1] - lp[1:,0]*lp[:-1,1])
if area < 0: loop = loop[::-1]
print('tail px', len(tail), 'loop px', len(loop))
def to_svg(p): return ((p[1]/K)+minx, (p[0]/K)+miny)
seq = [to_svg(p) for p in loop] + [to_svg(p) for p in reversed(tail)]
arr = np.array(seq)
# smooth + resample
from scipy.ndimage import gaussian_filter1d
arr = np.stack([gaussian_filter1d(arr[:,0], 6, mode='nearest'), gaussian_filter1d(arr[:,1], 6, mode='nearest')], 1)
seg = np.hypot(*np.diff(arr, axis=0).T); cum = np.concatenate([[0], np.cumsum(seg)])
L = cum[-1]; n = 40
t = np.linspace(0, L, n)
rs = np.stack([np.interp(t, cum, arr[:,0]), np.interp(t, cum, arr[:,1])], 1)
loopL = sum(np.hypot(*np.diff(np.array([to_svg(p) for p in loop]), axis=0).T))
# Catmull-Rom → cubic Bézier
d = f'M {rs[0,0]:.2f} {rs[0,1]:.2f}'
for i in range(len(rs)-1):
    p0 = rs[max(i-1,0)]; p1 = rs[i]; p2 = rs[i+1]; p3 = rs[min(i+2,len(rs)-1)]
    c1 = p1 + (p2-p0)/6; c2 = p2 - (p3-p1)/6
    d += f' C {c1[0]:.2f} {c1[1]:.2f}, {c2[0]:.2f} {c2[1]:.2f}, {p2[0]:.2f} {p2[1]:.2f}'
head_frac = loopL / L
json.dump({'road': d, 'rest': rest_d, 'waw_outline': waw_d, 'thick': float(thick), 'head_frac': float(head_frac),
           'head_center': [float(np.mean([to_svg(p)[0] for p in loop])), float(np.mean([to_svg(p)[1] for p in loop]))],
           'pts': rs.tolist()}, open('/tmp/wawwork/waw.json', 'w'))
print('head fraction', round(head_frac, 3), 'length', round(L, 1))
