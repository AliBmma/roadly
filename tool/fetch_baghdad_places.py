#!/usr/bin/env python3
"""Downloads named places and streets in Baghdad from OpenStreetMap (Overpass API)
and writes a compact search index to assets/places/baghdad.json.

Each entry: [name_ar, name_en, lat, lng, kind, alt_names, area]
Run at build time by GitHub Actions. If the download fails, the existing file
is kept so the build never breaks."""
import json
import math
import pathlib
import re
import sys
import time
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/places/baghdad.json"

# south, west, north, east - Greater Baghdad
BBOX = "33.12,44.10,33.55,44.65"

QUERY = f"""
[out:json][timeout:300][bbox:{BBOX}];
(
  nwr["name"]["amenity"];
  nwr["name"]["shop"];
  nwr["name"]["tourism"];
  nwr["name"]["leisure"];
  nwr["name"]["office"];
  nwr["name"]["healthcare"];
  nwr["name"]["historic"];
  nwr["name"]["place"];
  nwr["name"]["building"];
  nwr["name"]["craft"];
  nwr["name"]["public_transport"];
  nwr["name"]["railway"="station"];
  nwr["name"]["aeroway"];
  nwr["name"]["landuse"];
  nwr["name"]["man_made"];
  way["name"]["highway"];
);
out center tags;
"""

ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
]

KIND_KEYS = ["amenity", "shop", "tourism", "leisure", "office", "healthcare",
             "historic", "place", "public_transport", "railway", "aeroway",
             "craft", "man_made", "landuse", "building", "highway"]

ARABIC = re.compile(r"[؀-ۿ]")


def fetch():
    data = urllib.parse.urlencode({"data": QUERY}).encode()
    for url in ENDPOINTS:
        for attempt in range(2):
            try:
                req = urllib.request.Request(
                    url, data=data,
                    headers={"User-Agent": "Taiz-navigation-build/1.0 (https://www.aicelliq.com)"})
                with urllib.request.urlopen(req, timeout=360) as r:
                    return json.load(r)
            except Exception as e:  # noqa: BLE001
                print(f"  {url} failed ({e}); retrying", file=sys.stderr)
                time.sleep(10)
    return None


def main():
    print("Downloading Baghdad places from OpenStreetMap...")
    res = fetch()
    if not res or "elements" not in res:
        print("Overpass unavailable - keeping existing places file", file=sys.stderr)
        if not OUT.exists():
            OUT.parent.mkdir(parents=True, exist_ok=True)
            OUT.write_text("[]")
        return

    # Neighbourhood centres, used to label every place with its area.
    areas = []
    for el in res["elements"]:
        t = el.get("tags", {})
        if t.get("place") in ("suburb", "neighbourhood", "quarter", "town", "village", "hamlet"):
            lat = el.get("lat") or (el.get("center") or {}).get("lat")
            lng = el.get("lon") or (el.get("center") or {}).get("lon")
            nm = (t.get("name:ar") or t.get("name") or "").strip()
            if lat and lng and nm:
                areas.append((lat, lng, nm))
    area_grid = {}
    for a in areas:
        area_grid.setdefault((int(a[0] * 20), int(a[1] * 20)), []).append(a)

    def area_of(lat, lng):
        best, best_d = "", 4.0  # km
        gx, gy = int(lat * 20), int(lng * 20)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for a in area_grid.get((gx + dx, gy + dy), ()):
                    d = math.hypot((a[0] - lat) * 111, (a[1] - lng) * 93)
                    if d < best_d:
                        best, best_d = a[2], d
        return best

    seen = set()
    out = []
    for el in res["elements"]:
        tags = el.get("tags", {})
        if el["type"] == "node":
            lat, lng = el.get("lat"), el.get("lon")
        else:
            c = el.get("center") or {}
            lat, lng = c.get("lat"), c.get("lon")
        if lat is None or lng is None:
            continue
        name = (tags.get("name") or "").strip()
        ar = (tags.get("name:ar") or "").strip()
        en = (tags.get("name:en") or "").strip()
        if not ar and ARABIC.search(name):
            ar = name
        if not en and not ARABIC.search(name):
            en = name
        if not ar and not en:
            continue
        kind = ""
        for k in KIND_KEYS:
            if k in tags:
                v = tags[k]
                kind = k if v == "yes" else f"{k}={v}"
                break
        # Streets come as many small ways: keep one per ~1 km.
        grid = 2 if "highway" in tags else 4
        key = (ar or en, round(lat, grid), round(lng, grid))
        if key in seen:
            continue
        seen.add(key)
        alts = []
        for k in ("alt_name", "alt_name:ar", "old_name", "old_name:ar", "official_name",
                  "official_name:ar", "short_name", "short_name:ar", "loc_name", "brand", "brand:ar"):
            for v in (tags.get(k) or "").split(";"):
                v = v.strip()
                if v and v not in (ar, en) and v not in alts:
                    alts.append(v)
        if name and name not in (ar, en) and name not in alts:
            alts.append(name)
        area = "" if tags.get("place") else area_of(lat, lng)
        out.append([ar, en, round(lat, 6), round(lng, 6), kind, " ".join(alts)[:120], area])

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")))
    print(f"Saved {len(out)} places to {OUT} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
