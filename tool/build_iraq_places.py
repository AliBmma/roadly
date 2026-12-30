#!/usr/bin/env python3
"""Builds Waddini's own place index for the whole of Iraq from open data.

Sources (all open licences, credited in the app):
  - OpenStreetMap, Iraq extract from Geofabrik (ODbL)
  - Overture Maps places (CDLA-Permissive-2.0)
  - GeoNames IQ dump (CC BY 4.0)
  - Wikidata (CC0): extra names and how well known a place is
  - OCHA / HDX common operational datasets (Iraqi statistics office): official
    governorate, district (قضاء) and sub-district (ناحية) names and outlines,
    and settlement lists when published
  - OurAirports (public domain): airports with codes
  - Dahliz places, used with permission (tool/data/dahliz-places.csv.gz, made by
    tool/import_dahliz_places.py; not open data)

What makes it better than a plain dump:
  - places from several sources are merged into one entry, with all their
    names (Arabic, English, Kurdish, old and local names) kept for search
  - every place gets its governorate and neighbourhood / town
  - an importance score (city > town > village, Wikipedia links, number of
    sources, Overture confidence) so well-known places come first
  - Overture categories are mapped to the same kinds as OpenStreetMap, so
    "مطعم", "مستشفى", "بنزينخانة" find places from every source
  - long streets are kept once per ~1 km so searching a street still lands
    near the right part of it

Output (dist-places/):
  gov-<slug>.json   one file per governorate: [ar, en, lat, lng, kind, alt, area, gov, rank]
  national.json     cities, towns, villages and important places in all of Iraq
  governorates.json governorate names, outlines (simplified) and file sizes
  iraq-places.csv   everything, opens in Excel
Every source is optional: if one fails, the others are still used.

Usage: build_iraq_places.py [--pbf iraq.osm.pbf] [--out dist-places] [--no-download]
"""
import argparse
import csv
import gzip
import io
import json
import math
import pathlib
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
UA = {"User-Agent": "Waddini-places-build/2.0 (https://www.aicelliq.com/waddini)"}
W, S, E, N = 38.79, 29.06, 48.80, 37.39  # Iraq
ARABIC = re.compile(r"[؀-ۿ]")

KIND_KEYS = ["amenity", "shop", "tourism", "leisure", "office", "healthcare", "historic",
             "place", "public_transport", "railway", "aeroway", "craft", "man_made",
             "landuse", "natural", "waterway", "building", "highway"]
PLACE_TYPES = {"city", "town", "village", "hamlet", "suburb", "neighbourhood", "quarter",
               "isolated_dwelling", "locality", "island", "borough"}
ROAD_TYPES = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified",
              "residential", "living_street", "service", "pedestrian", "road",
              "motorway_link", "trunk_link", "primary_link", "secondary_link"}

# Arabic and English names of the 19 governorates (for files and labels).
GOVS = {
    "baghdad": ("بغداد", "Baghdad"), "basra": ("البصرة", "Basra"), "nineveh": ("نينوى", "Nineveh"),
    "erbil": ("أربيل", "Erbil"), "sulaymaniyah": ("السليمانية", "Sulaymaniyah"),
    "duhok": ("دهوك", "Duhok"), "kirkuk": ("كركوك", "Kirkuk"), "anbar": ("الأنبار", "Anbar"),
    "babil": ("بابل", "Babil"), "karbala": ("كربلاء", "Karbala"), "najaf": ("النجف", "Najaf"),
    "diyala": ("ديالى", "Diyala"), "saladin": ("صلاح الدين", "Saladin"), "wasit": ("واسط", "Wasit"),
    "qadisiyah": ("الديوانية", "Al-Qadisiyah"), "dhi-qar": ("ذي قار", "Dhi Qar"),
    "maysan": ("ميسان", "Maysan"), "muthanna": ("المثنى", "Muthanna"),
    "halabja": ("حلبجة", "Halabja"),
}


def gov_slug(name_ar, name_en):
    """Matches an OSM boundary name to one of GOVS."""
    s = f"{name_ar} {name_en}".lower()
    tests = [("baghdad", "بغداد"), ("basra", "بصر"), ("nineveh", "نينو"), ("ninawa", "نينو"),
             ("erbil", "اربيل"), ("erbil", "أربيل"), ("arbil", "اربيل"), ("sulaym", "سليمان"),
             ("duhok", "دهوك"), ("dohuk", "دهوك"), ("kirkuk", "كركوك"), ("anbar", "انبار"),
             ("anbar", "أنبار"), ("babil", "بابل"), ("babylon", "بابل"), ("karbala", "كربلاء"),
             ("najaf", "نجف"), ("diyala", "ديالى"), ("salah", "صلاح"), ("saladin", "صلاح"),
             ("wasit", "واسط"), ("qadis", "قادسي"), ("diwaniya", "ديواني"), ("dhi qar", "ذي قار"),
             ("thi qar", "ذي قار"), ("maysan", "ميسان"), ("muthanna", "مثنى"), ("halabja", "حلبج")]
    slug_of = {"ninawa": "nineveh", "arbil": "erbil", "sulaym": "sulaymaniyah", "dohuk": "duhok",
               "babylon": "babil", "salah": "saladin", "qadis": "qadisiyah", "diwaniya": "qadisiyah",
               "dhi qar": "dhi-qar", "thi qar": "dhi-qar"}
    for en, ar in tests:
        if en in s or ar in s:
            return slug_of.get(en, en)
    return None


def norm(s: str) -> str:
    s = (s or "").lower()
    s = re.sub(r"[ً-ٰٟـ]", "", s)
    s = re.sub("[أإآٱ]", "ا", s).replace("ة", "ه").replace("ى", "ي").replace("ئ", "ي").replace("ؤ", "و")
    s = re.sub(r"(^|\s)ال", r"\1", s)
    return re.sub(r"\s+", " ", re.sub(r"[^\w\s]", " ", s)).strip()


def km(a_lat, a_lng, b_lat, b_lng):
    return math.hypot((a_lat - b_lat) * 111.0, (a_lng - b_lng) * 111.0 * math.cos(math.radians(a_lat)))


def fetch(url, timeout=600, data=None, headers=None, tries=3):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, data=data, headers={**UA, **(headers or {})})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except Exception as e:  # noqa: BLE001
            print(f"  {url[:90]} failed ({e}), try {i + 1}", file=sys.stderr)
            time.sleep(10 * (i + 1))
    return None


# ============================================================ OpenStreetMap

def names(tags):
    name = (tags.get("name") or "").strip()
    ar = (tags.get("name:ar") or "").strip()
    en = (tags.get("name:en") or "").strip()
    if not ar and ARABIC.search(name):
        ar = name
    if not en and name and not ARABIC.search(name):
        en = name
    alts = []
    for k in ("alt_name", "alt_name:ar", "alt_name:en", "old_name", "old_name:ar", "official_name",
              "official_name:ar", "official_name:en", "short_name", "short_name:ar", "loc_name",
              "loc_name:ar", "name:ku", "name:ckb", "name:kmr", "name:tr", "brand", "brand:ar",
              "brand:en", "operator", "int_name"):
        for v in (tags.get(k) or "").split(";"):
            v = v.strip()
            if v and v not in (ar, en) and v not in alts:
                alts.append(v)
    if name and name not in (ar, en) and name not in alts:
        alts.append(name)
    return ar, en, alts

def kind_of(tags):
    for k in KIND_KEYS:
        if k in tags:
            v = tags[k]
            if k == "highway" and v not in ROAD_TYPES and v not in ("bus_stop", "services", "rest_area"):
                return None
            return k if v == "yes" else f"{k}={v}"
    return ""

def keep(tags):
    return "name" in tags or "name:ar" in tags or "name:en" in tags



def osm_place(tags, lat, lng, osm_id=""):
    if not keep(tags):
        return None
    kind = kind_of(tags)
    if kind is None:
        return None
    ar, en, alts = names(tags)
    if not ar and not en:
        return None
    try:
        pop = int(re.sub(r"[^\d]", "", tags.get("population", "")) or 0)
    except ValueError:
        pop = 0
    return {"ar": ar, "en": en, "alt": alts, "lat": lat, "lng": lng, "kind": kind,
            "wd": tags.get("wikidata", ""), "pop": pop, "src": {"osm"}, "id": osm_id}


def read_osm(pbf):
    import osmium  # noqa: PLC0415
    from shapely import wkb  # noqa: PLC0415

    wkbf = osmium.geom.WKBFactory()
    places, govs = [], []

    class H(osmium.SimpleHandler):
        def add(self, tags, lat, lng, osm_id):
            p = osm_place(tags, lat, lng, osm_id)
            if p:
                places.append(p)

        def node(self, n):
            if n.tags and keep(n.tags) and n.location.valid():
                self.add(dict(n.tags), n.location.lat, n.location.lon, f"n{n.id}")

        def way(self, w):
            if not w.tags or not keep(w.tags):
                return
            try:
                pts = [(nd.lat, nd.lon) for nd in w.nodes if nd.location.valid()]
            except Exception:  # noqa: BLE001
                return
            if not pts:
                return
            tags = dict(w.tags)
            if tags.get("highway") in ROAD_TYPES:
                # One entry per ~1 km of a street, on the street itself.
                total = path_len(pts)
                if total < 1.0:
                    m = pts[len(pts) // 2]
                    self.add(tags, m[0], m[1], f"w{w.id}")
                    return
                done, mark = 0.0, 0.5
                for i in range(len(pts) - 1):
                    seg = km(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1])
                    while seg > 0 and done + seg >= mark:
                        t = (mark - done) / seg
                        self.add(tags, pts[i][0] + (pts[i + 1][0] - pts[i][0]) * t,
                                 pts[i][1] + (pts[i + 1][1] - pts[i][1]) * t, f"w{w.id}")
                        mark += 1.0
                    done += seg
                return
            if w.is_closed() and len(pts) > 3:
                return  # closed ways come through area() with a proper centre
            p = pts[len(pts) // 2]
            self.add(tags, p[0], p[1], f"w{w.id}")

        def area(self, a):
            tags = dict(a.tags)
            if tags.get("boundary") == "administrative" and tags.get("admin_level") == "4":
                try:
                    g = wkb.loads(wkbf.create_multipolygon(a), hex=True)
                    govs.append({"ar": tags.get("name:ar") or tags.get("name", ""),
                                 "en": tags.get("name:en") or "", "geom": g})
                except Exception as e:  # noqa: BLE001
                    print("  boundary failed", e, file=sys.stderr)
                return
            if not keep(tags) or tags.get("boundary") or tags.get("highway"):
                return
            try:
                g = wkb.loads(wkbf.create_multipolygon(a), hex=True)
                c = g.representative_point()
            except Exception:  # noqa: BLE001
                return
            self.add(tags, c.y, c.x, ("w" if a.from_way() else "r") + str(a.orig_id()))

    def path_len(pts):
        return sum(km(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1]) for i in range(len(pts) - 1))

    print("Reading OpenStreetMap…")
    H().apply_file(str(pbf), locations=True, idx="flex_mem")
    # Long streets were added once per ~1 km; drop pieces closer than 700 m.
    out, seen = [], {}
    for p in places:
        if p["kind"].startswith("highway="):
            k = norm(p["ar"] or p["en"])
            near = seen.setdefault(k, [])
            if any(km(q[0], q[1], p["lat"], p["lng"]) < 0.7 for q in near):
                continue
            near.append((p["lat"], p["lng"]))
        out.append(p)
    print(f"OpenStreetMap: {len(out)} places, {len(govs)} governorate outlines")
    return out, govs


# ============================================================ OpenStreetMap via Overpass (fallback)

OVERPASS = ["https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
            "https://overpass.private.coffee/api/interpreter"]


def overpass(query, timeout=900):
    data = urllib.parse.urlencode({"data": query}).encode()
    for attempt in range(3):
        for url in OVERPASS:
            raw = fetch(url, timeout=timeout + 60, data=data, tries=1)
            if raw:
                try:
                    return json.loads(raw)
                except ValueError:
                    pass
        time.sleep(30)
    return None


def read_overpass():
    """Same result as read_osm(), downloaded in tiles from the Overpass API."""
    from shapely.geometry import LineString  # noqa: PLC0415
    from shapely.ops import polygonize, unary_union  # noqa: PLC0415

    places, seen = [], set()
    step = 1.0
    lat = S
    while lat < N:
        lng = W
        while lng < E:
            bbox = f"{lat:.2f},{lng:.2f},{min(N, lat + step):.2f},{min(E, lng + step):.2f}"
            q = f"""[out:json][timeout:900][maxsize:1073741824][bbox:{bbox}];
                (node["name"]; way["name"]; relation["name"]["type"="multipolygon"];
                 node["name:ar"]; way["name:ar"];);
                out center tags;"""
            res = overpass(q)
            n = 0
            for el in (res or {}).get("elements", []):
                key = (el["type"], el["id"])
                if key in seen:
                    continue
                seen.add(key)
                t = el.get("tags", {})
                if "boundary" in t and "place" not in t:
                    continue
                if el["type"] == "node":
                    la, lo = el.get("lat"), el.get("lon")
                else:
                    c = el.get("center") or {}
                    la, lo = c.get("lat"), c.get("lon")
                if la is None:
                    continue
                p = osm_place(t, la, lo)
                if p:
                    places.append(p)
                    n += 1
            print(f"  Overpass tile {bbox}: {n} places" + ("" if res else " (FAILED)"))
            lng += step
        lat += step
    # Long streets come once per way here; drop same-name pieces within 700 m.
    out, near = [], {}
    for p in places:
        if p["kind"].startswith("highway="):
            k = norm(p["ar"] or p["en"])
            lst = near.setdefault(k, [])
            if any(km(q[0], q[1], p["lat"], p["lng"]) < 0.7 for q in lst):
                continue
            lst.append((p["lat"], p["lng"]))
        out.append(p)

    govs = []
    res = overpass("""[out:json][timeout:600];
        relation["boundary"="administrative"]["admin_level"="4"]["ISO3166-2"~"^IQ-"];
        out tags geom;""")
    for rel in (res or {}).get("elements", []):
        lines = []
        for m in rel.get("members", []):
            if m.get("type") == "way" and m.get("role") in ("outer", "") and m.get("geometry"):
                pts = [(g["lon"], g["lat"]) for g in m["geometry"]]
                if len(pts) > 1:
                    lines.append(LineString(pts))
        polys = list(polygonize(unary_union(lines))) if lines else []
        if polys:
            t = rel.get("tags", {})
            govs.append({"ar": t.get("name:ar") or t.get("name", ""), "en": t.get("name:en", ""),
                         "geom": unary_union(polys)})
    print(f"OpenStreetMap (Overpass): {len(out)} places, {len(govs)} governorate outlines")
    return out, govs


# ============================================================ Overture

# Overture category words -> OpenStreetMap-style kind used by the app.
OVERTURE_KINDS = [
    ("hospital", "amenity=hospital"), ("clinic", "amenity=clinic"), ("dentist", "amenity=dentist"),
    ("doctor", "amenity=doctors"), ("medical", "amenity=clinic"), ("pharmacy", "amenity=pharmacy"),
    ("drugstore", "amenity=pharmacy"), ("gas_station", "amenity=fuel"), ("fuel", "amenity=fuel"),
    ("ev_charging", "amenity=charging_station"), ("fast_food", "amenity=fast_food"),
    ("burger", "amenity=fast_food"), ("pizza", "amenity=fast_food"), ("sandwich", "amenity=fast_food"),
    ("shawarma", "amenity=fast_food"), ("restaurant", "amenity=restaurant"),
    ("coffee", "amenity=cafe"), ("cafe", "amenity=cafe"), ("tea_room", "amenity=cafe"),
    ("bakery", "shop=bakery"), ("dessert", "shop=pastry"), ("ice_cream", "amenity=ice_cream"),
    ("supermarket", "shop=supermarket"), ("grocery", "shop=supermarket"),
    ("convenience", "shop=convenience"), ("shopping_center", "shop=mall"), ("mall", "shop=mall"),
    ("bank", "amenity=bank"), ("atm", "amenity=atm"), ("money_transfer", "amenity=bureau_de_change"),
    ("hotel", "tourism=hotel"), ("motel", "tourism=motel"), ("resort", "tourism=hotel"),
    ("mosque", "amenity=place_of_worship"), ("church", "amenity=place_of_worship"),
    ("religious", "amenity=place_of_worship"), ("university", "amenity=university"),
    ("college", "amenity=college"), ("school", "amenity=school"), ("kindergarten", "amenity=kindergarten"),
    ("preschool", "amenity=kindergarten"), ("park", "leisure=park"), ("gym", "leisure=fitness_centre"),
    ("fitness", "leisure=fitness_centre"), ("stadium", "leisure=stadium"), ("museum", "tourism=museum"),
    ("airport", "aeroway=aerodrome"), ("bus_station", "amenity=bus_station"),
    ("police", "amenity=police"), ("fire_station", "amenity=fire_station"),
    ("embassy", "office=diplomatic"), ("government", "office=government"),
    ("car_dealer", "shop=car"), ("auto_repair", "shop=car_repair"), ("car_wash", "amenity=car_wash"),
    ("tire", "shop=tyres"), ("mobile_phone", "shop=mobile_phone"), ("electronics", "shop=electronics"),
    ("clothing", "shop=clothes"), ("fashion", "shop=clothes"), ("shoe", "shop=shoes"),
    ("jewelry", "shop=jewelry"), ("furniture", "shop=furniture"), ("hardware", "shop=hardware"),
    ("beauty_salon", "shop=beauty"), ("barber", "shop=hairdresser"), ("hair", "shop=hairdresser"),
    ("optician", "shop=optician"), ("book", "shop=books"), ("florist", "shop=florist"),
    ("laundry", "shop=laundry"), ("parking", "amenity=parking"), ("cinema", "amenity=cinema"),
    ("travel", "shop=travel_agency"), ("real_estate", "office=estate_agent"),
    ("lawyer", "office=lawyer"), ("company", "office=company"), ("office", "office=company"),
    ("store", "shop=yes"), ("shop", "shop=yes"),
]


def overture_kind(cat):
    c = (cat or "").lower()
    for word, kind in OVERTURE_KINDS:
        if word in c:
            return kind
    return f"overture={c}" if c else ""


def overture():
    try:
        import duckdb  # noqa: PLC0415
        ls = subprocess.run(["aws", "s3", "ls", "s3://overturemaps-us-west-2/release/", "--no-sign-request"],
                            capture_output=True, text=True, timeout=120).stdout
        versions = sorted(re.findall(r"PRE (\d{4}-\d{2}-\d{2}[^/]*)/", ls))
        if not versions:
            print("Overture: no release found", file=sys.stderr)
            return []
        ver = versions[-1]
        print(f"Overture release {ver}")
        con = duckdb.connect()
        con.execute("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2';")
        cur = con.execute(f"""
            SELECT * EXCLUDE (geometry)
            FROM read_parquet('s3://overturemaps-us-west-2/release/{ver}/theme=places/type=place/*',
                              hive_partitioning=1, union_by_name=true)
            WHERE bbox.xmin BETWEEN {W} AND {E} AND bbox.ymin BETWEEN {S} AND {N}
        """)
        cols = [d[0] for d in cur.description]
        out = []
        while True:
            rows = cur.fetchmany(20000)
            if not rows:
                break
            for row in rows:
                r = dict(zip(cols, row))
                names = r.get("names") or {}
                bbox = r.get("bbox") or {}
                try:
                    lat = (bbox["ymin"] + bbox["ymax"]) / 2
                    lng = (bbox["xmin"] + bbox["xmax"]) / 2
                except Exception:  # noqa: BLE001
                    continue
                primary = names.get("primary") or ""
                common = names.get("common") or {}
                if isinstance(common, list):
                    common = {c.get("key"): c.get("value") for c in common if isinstance(c, dict)}
                elif not isinstance(common, dict):
                    common = {}
                ar = common.get("ar") or (primary if ARABIC.search(primary) else "")
                en = common.get("en") or ("" if ARABIC.search(primary) else primary)
                if not ar and not en:
                    continue
                cat = ""
                for key in ("basic_category", "categories", "taxonomy"):
                    v = r.get(key)
                    if isinstance(v, str) and v:
                        cat = v
                        break
                    if isinstance(v, dict) and (v.get("primary") or v.get("category")):
                        cat = v.get("primary") or v.get("category")
                        break
                conf = r.get("confidence")
                conf = float(conf) if conf is not None else 0.5
                if conf < 0.45:
                    continue
                alts = [v for k, v in common.items() if v and v not in (ar, en)][:4]
                out.append({"ar": ar, "en": en, "alt": alts, "lat": lat, "lng": lng,
                            "kind": overture_kind(cat), "wd": "", "pop": 0, "conf": conf,
                            "src": {"overture"}})
        print(f"Overture: {len(out)} places")
        return out
    except Exception as e:  # noqa: BLE001
        print(f"Overture failed: {e}", file=sys.stderr)
        return []


# ============================================================ GeoNames

GEONAMES_KINDS = {"PPLC": "place=city", "PPLA": "place=city", "PPLA2": "place=town", "PPLA3": "place=town",
                  "PPL": "place=village", "PPLX": "place=suburb", "PPLL": "place=hamlet",
                  "STM": "waterway=river", "LK": "natural=water", "MT": "natural=peak", "HLL": "natural=hill",
                  "AIRP": "aeroway=aerodrome", "HSP": "amenity=hospital", "SCH": "amenity=school",
                  "UNIV": "amenity=university", "MSQE": "amenity=place_of_worship", "BDG": "man_made=bridge",
                  "RUIN": "historic=ruins", "ANS": "historic=archaeological_site", "DAM": "waterway=dam",
                  "ISL": "place=island", "HTL": "tourism=hotel", "STDM": "leisure=stadium"}


def geonames():
    raw = fetch("https://download.geonames.org/export/dump/IQ.zip", timeout=300)
    if not raw:
        return []
    out = []
    z = zipfile.ZipFile(io.BytesIO(raw))
    with z.open("IQ.txt") as f:
        for line in io.TextIOWrapper(f, encoding="utf-8"):
            c = line.rstrip("\n").split("\t")
            if len(c) < 15:
                continue
            code = c[7]
            if c[6] not in ("P", "S", "H", "T", "L", "V") or code in ("ADM1", "ADM2"):
                continue
            name, alts = c[1], [a for a in c[3].split(",") if a]
            ar = next((a for a in alts if ARABIC.search(a)), "") or (name if ARABIC.search(name) else "")
            en = c[2] or ("" if ARABIC.search(name) else name)
            more = [a for a in alts if a not in (ar, en) and (ARABIC.search(a) or a.isascii())][:5]
            out.append({"ar": ar, "en": en, "alt": more, "lat": float(c[4]), "lng": float(c[5]),
                        "kind": GEONAMES_KINDS.get(code, f"geonames={c[6]}.{code}"), "wd": "",
                        "pop": int(c[14] or 0), "src": {"geonames"}})
    print(f"GeoNames: {len(out)} places")
    return out


# ============================================================ Wikidata

def wikidata():
    """Arabic / English / Kurdish labels and Wikipedia link counts for places in Iraq."""
    q = """
    SELECT ?item ?coord ?ar ?en ?ckb ?links WHERE {
      ?item wdt:P17 wd:Q796; wdt:P625 ?coord; wikibase:sitelinks ?links.
      OPTIONAL { ?item rdfs:label ?ar FILTER(LANG(?ar)="ar") }
      OPTIONAL { ?item rdfs:label ?en FILTER(LANG(?en)="en") }
      OPTIONAL { ?item rdfs:label ?ckb FILTER(LANG(?ckb)="ckb") }
    }"""
    raw = fetch("https://query.wikidata.org/sparql?" + urllib.parse.urlencode({"query": q}),
                timeout=300, headers={"Accept": "application/sparql-results+json"})
    if not raw:
        return {}
    out = {}
    for b in json.loads(raw)["results"]["bindings"]:
        qid = b["item"]["value"].rsplit("/", 1)[-1]
        m = re.match(r"Point\(([-\d.]+) ([-\d.]+)\)", b["coord"]["value"])
        if not m:
            continue
        out[qid] = {"ar": b.get("ar", {}).get("value", ""), "en": b.get("en", {}).get("value", ""),
                    "ckb": b.get("ckb", {}).get("value", ""), "links": int(b["links"]["value"]),
                    "lng": float(m.group(1)), "lat": float(m.group(2))}
    print(f"Wikidata: {len(out)} items")
    return out


# ============================================================ OCHA / HDX (Iraqi statistics office data)

def hdx_package(pid):
    raw = fetch(f"https://data.humdata.org/api/3/action/package_show?id={pid}", timeout=120)
    try:
        return json.loads(raw)["result"] if raw else None
    except (ValueError, KeyError):
        return None


def hdx_search(q, rows=20):
    raw = fetch("https://data.humdata.org/api/3/action/package_search?" +
                urllib.parse.urlencode({"q": q, "rows": rows}), timeout=120)
    try:
        return json.loads(raw)["result"]["results"] if raw else []
    except (ValueError, KeyError):
        return []


def hdx_admin():
    """Official governorate (ADM1), district / قضاء (ADM2) and sub-district /
    ناحية (ADM3) outlines with Arabic and English names, from the Iraq common
    operational dataset on HDX (OCHA, source: Iraqi statistics office)."""
    try:
        import shapefile  # noqa: PLC0415  (pyshp)
        from shapely.geometry import shape  # noqa: PLC0415
    except ImportError:
        print("HDX: pyshp missing", file=sys.stderr)
        return {}
    pkg = hdx_package("cod-ab-irq")
    if not pkg:
        print("HDX admin: dataset not found", file=sys.stderr)
        return {}
    url = None
    print("HDX admin resources:", [(r.get("name"), r.get("format")) for r in pkg.get("resources", [])])
    for r in pkg.get("resources", []):
        n = (r.get("name", "") + " " + r.get("url", "")).lower()
        if "shp" in n and n.split("?")[0].endswith(".zip") or ("shp" in n and r.get("format", "").lower() in ("shp", "zipped shapefile", "zip")):
            url = r.get("url")
            break
    if not url:
        print("HDX admin: no shapefile resource", file=sys.stderr)
        return {}
    print(f"HDX admin: {url}")
    raw = fetch(url, timeout=600)
    if not raw:
        return {}
    files = {}

    def collect(zbytes):
        z = zipfile.ZipFile(io.BytesIO(zbytes))
        for n in z.namelist():
            if n.lower().endswith(".zip"):
                collect(z.read(n))  # zip inside the zip
            else:
                files[n] = z.read(n)

    collect(raw)
    print("HDX admin files:", [n for n in files if n.lower().endswith(".shp")])
    out = {}
    for level in ("1", "2", "3"):
        shp = next((n for n in files if re.search(rf"adm(in)?_?{level}[^/]*\.shp$", n.split("/")[-1], re.I)), None)
        if not shp:
            continue
        base = shp[:-4]
        try:
            rd = shapefile.Reader(shp=io.BytesIO(files[base + ".shp"]), dbf=io.BytesIO(files[base + ".dbf"]),
                                  encoding="utf-8")
        except Exception as e:  # noqa: BLE001
            print(f"HDX admin {level} failed: {e}", file=sys.stderr)
            continue
        fields = [f[0] for f in rd.fields[1:]]
        print(f"HDX admin {level} fields: {fields}")
        rows = []
        for sr in rd.iterShapeRecords():
            rec = dict(zip(fields, sr.record))

            def name_of(lv):
                ar = en = ""
                for f in fields:
                    fl = f.lower()
                    if not re.match(rf"adm(in)?_?{lv}_?", fl) or not ("name" in fl or fl.endswith(("_en", "_ar"))):
                        continue
                    if "ref" in fl or "pcode" in fl:
                        continue
                    v = str(rec.get(f) or "").strip()
                    if not v:
                        continue
                    if ARABIC.search(v):
                        ar = ar or v
                    elif v.isascii():
                        en = en or v
                return ar, en

            try:
                geom = shape(sr.shape.__geo_interface__)
            except Exception:  # noqa: BLE001
                continue
            ar, en = name_of(level)
            a1, e1 = name_of("1")
            a2, e2 = name_of("2")
            rows.append({"ar": ar, "en": en, "adm1_ar": a1, "adm1_en": e1, "adm2_ar": a2, "adm2_en": e2,
                         "geom": geom})
        out[level] = rows
        print(f"HDX admin level {level}: {len(rows)} areas, e.g. {[(r['ar'], r['en']) for r in rows[:3]]}")
    return out


def _names_from_record(rec):
    """Arabic and Latin names from any attribute table (field names vary by dataset)."""
    ar = en = ""
    alts = []
    keys = sorted(rec, key=lambda k: (0 if "name" in k.lower() and k.lower().endswith(("en", "ar")) else
                                      1 if "name" in k.lower() else 2, k))
    for k in keys:
        kl = k.lower()
        if not ("name" in kl or kl.endswith(("_ar", "_en", "arabic", "english")) or kl in ("ar", "en")):
            continue
        if re.match(r"^(a|adm|admin)_?\d", kl) or any(
                w in kl for w in ("adm", "gov", "dist", "prov", "pcode", "type", "source", "ref")):
            continue
        v = str(rec.get(k) or "").strip()
        if not v or v.lower() in ("none", "null", "nan"):
            continue
        if ARABIC.search(v):
            if not ar:
                ar = v
            elif v != ar:
                alts.append(v)
        elif v.isascii() and re.search("[A-Za-z]", v):
            if not en:
                en = v
            elif v != en:
                alts.append(v)
    return ar, en, alts[:4]


def hdx_settlements():
    """Villages and towns with Arabic names (OCHA / Iraqi statistics) from HDX."""
    try:
        import shapefile  # noqa: PLC0415
    except ImportError:
        shapefile = None
    found = hdx_search("iraq settlements", rows=15) + hdx_search("iraq populated places", rows=15)
    out, seen_pk = [], set()
    for pkg in found:
        title = (pkg.get("title") or "")
        tl = title.lower()
        if pkg.get("id") in seen_pk or "iraq" not in tl or not any(
                w in tl for w in ("settlement", "populated")) or any(w in tl for w in ("idp", "camp", "ghsl", "count")):
            continue
        seen_pk.add(pkg.get("id"))
        print(f"HDX settlements: '{title}' resources:", [(r.get("name"), r.get("format")) for r in pkg.get("resources", [])])
        got = []
        for r in pkg.get("resources", []):
            fmt = (r.get("format") or "").lower()
            name = (r.get("name") or r.get("url") or "").lower()
            if fmt not in ("csv", "shp", "zipped shapefile", "geojson", "zip") and not name.endswith((".csv", ".zip", ".geojson")):
                continue
            raw = fetch(r.get("url"), timeout=600)
            if not raw:
                continue
            recs = []  # (record dict, lat, lng)
            try:
                if raw[:2] == b"PK":
                    files = {}
                    def collect(zb):
                        z = zipfile.ZipFile(io.BytesIO(zb))
                        for n in z.namelist():
                            if n.lower().endswith(".zip"):
                                collect(z.read(n))
                            else:
                                files[n] = z.read(n)
                    collect(raw)
                    for n, data in files.items():
                        if n.lower().endswith(".shp") and shapefile:
                            base = n[:-4]
                            dbf = files.get(base + ".dbf") or files.get(base + ".DBF")
                            if not dbf:
                                continue
                            rd = shapefile.Reader(shp=io.BytesIO(data), dbf=io.BytesIO(dbf), encoding="utf-8",
                                                  encodingErrors="replace")
                            flds = [f[0] for f in rd.fields[1:]]
                            for sr in rd.iterShapeRecords():
                                pts = sr.shape.points
                                if sr.shape.shapeType in (1, 11, 21) and pts:
                                    recs.append((dict(zip(flds, sr.record)), pts[0][1], pts[0][0]))
                        elif n.lower().endswith(".geojson"):
                            for f in json.loads(data).get("features", []):
                                g = f.get("geometry") or {}
                                if g.get("type") == "Point":
                                    recs.append((f.get("properties") or {}, g["coordinates"][1], g["coordinates"][0]))
                elif raw.lstrip()[:1] == b"{":
                    for f in json.loads(raw).get("features", []):
                        g = f.get("geometry") or {}
                        if g.get("type") == "Point":
                            recs.append((f.get("properties") or {}, g["coordinates"][1], g["coordinates"][0]))
                else:
                    rows = list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig", "replace"))))
                    if rows:
                        cols = list(rows[0].keys())
                        low = {c: c.lower() for c in cols}
                        lat_c = next((c for c in cols if low[c] in ("lat", "latitude", "y") or low[c].startswith("lat")), None)
                        lng_c = next((c for c in cols if low[c] in ("lon", "long", "longitude", "x") or low[c].startswith(("lon", "long"))), None)
                        for row in rows:
                            try:
                                recs.append((row, float(row[lat_c]), float(row[lng_c])))
                            except (TypeError, ValueError, KeyError):
                                continue
            except Exception as e:  # noqa: BLE001
                print(f"  {r.get('name')} failed: {e}", file=sys.stderr)
                continue
            for rec, la, lo in recs:
                if not (S <= la <= N and W <= lo <= E):
                    continue
                ar, en, alts = _names_from_record(rec)
                if not ar and not en:
                    continue
                got.append({"ar": ar, "en": en, "alt": alts, "lat": la, "lng": lo, "kind": "place=village",
                            "wd": "", "pop": 0, "src": {"hdx"}})
            if recs:
                print(f"  {r.get('name')}: {len(recs)} records, fields {list(recs[0][0].keys())[:14]}, "
                      f"e.g. {[(g['ar'], g['en']) for g in got[:3]]}")
            if got:
                break
        out += got
        if len(out) > 1000:
            break
    print(f"HDX settlements: {len(out)}")
    return out


# ============================================================ OurAirports

def ourairports():
    raw = fetch("https://davidmegginson.github.io/ourairports-data/airports.csv", timeout=180)
    if not raw:
        return []
    out = []
    for r in csv.DictReader(io.StringIO(raw.decode("utf-8"))):
        if r.get("iso_country") != "IQ" or r.get("type") == "closed":
            continue
        kind = "aeroway=helipad" if r.get("type") == "heliport" else "aeroway=aerodrome"
        name = r.get("name", "")
        alts = [v for v in (r.get("iata_code"), r.get("icao_code") or r.get("gps_code"), r.get("municipality"))
                if v]
        ar = ""
        for k in (r.get("keywords") or "").split(","):
            k = k.strip()
            if ARABIC.search(k) and not ar:
                ar = k
            elif k:
                alts.append(k)
        pop = {"large_airport": 3_000_000, "medium_airport": 500_000}.get(r.get("type"), 0)
        out.append({"ar": ar, "en": name, "alt": alts, "lat": float(r["latitude_deg"]),
                    "lng": float(r["longitude_deg"]), "kind": kind, "wd": "", "pop": pop,
                    "src": {"ourairports"}})
    print(f"OurAirports: {len(out)}")
    return out


# ============================================================ Dahliz

def dahliz():
    """Places supplied from Dahliz, stored in the repository."""
    f = ROOT / "tool/data/dahliz-places.csv.gz"
    if not f.exists():
        return []
    out = []
    with gzip.open(f, "rt", encoding="utf-8", newline="") as fh:
        for r in csv.DictReader(fh):
            name = r["name"]
            is_ar = bool(ARABIC.search(name))
            out.append({"ar": name if is_ar else "", "en": "" if is_ar else name, "alt": [],
                        "lat": float(r["lat"]), "lng": float(r["lng"]), "kind": r["kind"],
                        "wd": "", "pop": 0, "src": {r["source"]}})
    print(f"Dahliz: {len(out)} places")
    return out


# ============================================================ merge

PLACE_RANK = {"place=district": 30, "place=subdistrict": 20, "place=city": 60, "place=town": 40, "place=suburb": 25, "place=village": 18,
              "place=neighbourhood": 15, "place=quarter": 15, "place=hamlet": 8, "aeroway=aerodrome": 45,
              "amenity=university": 25, "amenity=hospital": 25, "shop=mall": 22, "highway=motorway": 20,
              "highway=trunk": 18, "highway=primary": 14, "highway=secondary": 8, "tourism=museum": 15,
              "historic=archaeological_site": 12, "leisure=stadium": 15, "amenity=place_of_worship": 6}


def merge(groups, wd):
    """Merges the same place coming from several sources (same name within ~150 m)."""
    grid, merged, by_name = {}, [], {}

    def cell(lat, lng):
        return int(lat * 400), int(lng * 400)

    def find(p):
        keys = {norm(n) for n in [p["ar"], p["en"]] + p["alt"] if n}
        keys.discard("")
        if p["kind"].startswith("place="):
            # Towns and areas: the same name within 3 km is the same place.
            for k in keys:
                for q in by_name.get(k, ()):
                    if km(q["lat"], q["lng"], p["lat"], p["lng"]) < 3.0:
                        return q
            return None
        cx, cy = cell(p["lat"], p["lng"])
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for q in grid.get((cx + dx, cy + dy), ()):
                    if keys & q["_keys"] and km(q["lat"], q["lng"], p["lat"], p["lng"]) < 0.15:
                        return q
        return None

    for group in groups:
        for p in group:
            q = None if p["kind"].startswith("highway=") else find(p)
            if q is None:
                p["_keys"] = {norm(n) for n in [p["ar"], p["en"]] + p["alt"] if n}
                p.setdefault("conf", None)
                grid.setdefault(cell(p["lat"], p["lng"]), []).append(p)
                if p["kind"].startswith("place="):
                    for k in p["_keys"]:
                        by_name.setdefault(k, []).append(p)
                merged.append(p)
                continue
            q["src"] |= p["src"]
            for k in ("ar", "en"):
                if not q[k] and p[k]:
                    q[k] = p[k]
            for n in [p["ar"], p["en"]] + p["alt"]:
                if n and n not in (q["ar"], q["en"]) and n not in q["alt"]:
                    q["alt"].append(n)
            q["_keys"] |= {norm(n) for n in [p["ar"], p["en"]] + p["alt"] if n}
            if (not q["kind"] or q["kind"].startswith(("overture=", "geonames="))) and p["kind"]:
                q["kind"] = p["kind"]
            q["pop"] = max(q["pop"], p["pop"])
            if p.get("conf"):
                q["conf"] = max(q.get("conf") or 0, p["conf"])

    # Wikidata: names + fame for places linked from OSM.
    for p in merged:
        w = wd.get(p.get("wd") or "")
        if not w:
            continue
        p["links"] = w["links"]
        if not p["ar"] and w["ar"]:
            p["ar"] = w["ar"]
        if not p["en"] and w["en"]:
            p["en"] = w["en"]
        for n in (w["ar"], w["en"], w["ckb"]):
            if n and n not in (p["ar"], p["en"]) and n not in p["alt"]:
                p["alt"].append(n)

    for p in merged:
        r = PLACE_RANK.get(p["kind"], 0)
        if p["pop"]:
            r += min(30, int(6 * math.log10(max(10, p["pop"]))) - 6)
        r += min(25, 4 * int(math.log2(1 + p.get("links", 0))))
        r += 4 * (len(p["src"]) - 1)
        if p.get("conf"):
            r += int((p["conf"] - 0.5) * 10)
        if p["ar"]:
            r += 2
        p["rank"] = max(0, min(99, r))
    print(f"Merged: {len(merged)} places")
    return merged


def admin_places(admin):
    """Districts (قضاء) and sub-districts (ناحية) as searchable places."""
    out = []
    for level, kind in (("2", "place=district"), ("3", "place=subdistrict")):
        for a in admin.get(level, []):
            if not a["ar"] and not a["en"]:
                continue
            c = a["geom"].representative_point()
            prefix = "قضاء " if level == "2" else "ناحية "
            alts = [prefix + a["ar"]] if a["ar"] else []
            out.append({"ar": a["ar"], "en": a["en"], "alt": alts, "lat": c.y, "lng": c.x, "kind": kind,
                        "wd": "", "pop": 0, "src": {"hdx"}})
    return out


def assign_areas(places, govs, admin=None):
    from shapely.geometry import Point  # noqa: PLC0415
    from shapely.prepared import prep  # noqa: PLC0415
    from shapely.strtree import STRtree  # noqa: PLC0415

    gov_shapes = []
    have = set()
    for g in govs:
        slug = gov_slug(g["ar"], g["en"])
        if slug and slug not in have:
            gov_shapes.append((slug, g["geom"], prep(g["geom"])))
            have.add(slug)
    # Official outlines from HDX fill any governorate OSM did not give.
    for a in (admin or {}).get("1", []):
        slug = gov_slug(a["ar"], a["en"])
        if slug and slug not in have:
            gov_shapes.append((slug, a["geom"], prep(a["geom"])))
            have.add(slug)
    # Sub-districts (ناحية) name places that no town or neighbourhood covers.
    subs = [(a["ar"] or a["en"], a["geom"], prep(a["geom"])) for a in (admin or {}).get("3", [])]
    sub_tree = STRtree([x[1] for x in subs]) if subs else None
    simple = [(g[0], g[1].simplify(0.005)) for g in gov_shapes]
    tree = STRtree([g[1] for g in gov_shapes]) if gov_shapes else None

    # Settlements and neighbourhoods label everything around them.
    radius = {"place=city": 8.0, "place=town": 4.0, "place=suburb": 2.5, "place=neighbourhood": 1.5,
              "place=quarter": 1.5, "place=village": 2.0, "place=hamlet": 1.0, "place=borough": 3.0}
    labels = [p for p in places if p["kind"] in radius and (p["ar"] or p["en"])]
    lgrid = {}
    for p in labels:
        lgrid.setdefault((int(p["lat"] * 10), int(p["lng"] * 10)), []).append(p)

    def area_of(lat, lng):
        best, score = "", 1e9
        gx, gy = int(lat * 10), int(lng * 10)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for a in lgrid.get((gx + dx, gy + dy), ()):
                    d = km(a["lat"], a["lng"], lat, lng)
                    r = radius[a["kind"]]
                    sc = d / r * (1.0 if a["ar"] else 1.8)  # Arabic area names preferred
                    if d < r and sc < score:
                        best, score = a["ar"] or a["en"], sc
        return best

    last = None
    for i, p in enumerate(places):
        p["gov"] = ""
        if tree is not None:
            pt = Point(p["lng"], p["lat"])
            if last is not None and last[2].contains(pt):
                p["gov"] = last[0]
            else:
                for idx in tree.query(pt):
                    g = gov_shapes[int(idx)]
                    if g[2].contains(pt):
                        p["gov"], last = g[0], g
                        break
        if not p["gov"] and simple:
            # Just outside an outline (border, river edge): the nearest governorate within ~5 km.
            pt = Point(p["lng"], p["lat"])
            d, slug = min((g[1].distance(pt), g[0]) for g in simple)
            if d < 0.05:
                p["gov"] = slug
        p["area"] = "" if p["kind"] in ("place=city", "place=town", "place=district", "place=subdistrict") else area_of(p["lat"], p["lng"])
        if not p["area"] and sub_tree is not None and not p["kind"].startswith("place="):
            pt = Point(p["lng"], p["lat"])
            for idx in sub_tree.query(pt):
                if subs[int(idx)][2].contains(pt):
                    p["area"] = subs[int(idx)][0]
                    break
        if p["area"] in (p["ar"], p["en"]):
            p["area"] = ""
        if i % 200000 == 0:
            print(f"  areas {i}/{len(places)}")
    return gov_shapes


# ============================================================ output

def row(p):
    alt = " ".join(dict.fromkeys(p["alt"]))[:160]
    return [p["ar"], p["en"], round(p["lat"], 6), round(p["lng"], 6), p["kind"], alt, p["area"], p["gov"], p["rank"]]


NATIONAL_KINDS = {"place=city", "place=town", "place=village", "place=suburb", "aeroway=aerodrome",
                  "amenity=university", "amenity=hospital", "shop=mall", "tourism=museum",
                  "historic=archaeological_site", "leisure=stadium", "place=island"}


def write(places, gov_shapes, out):
    out.mkdir(parents=True, exist_ok=True)
    places = [p for p in places if p["gov"]]  # outside Iraq (neighbouring countries)
    by_gov = {}
    for p in places:
        by_gov.setdefault(p["gov"], []).append(p)
    meta = []
    for slug, items in sorted(by_gov.items()):
        items.sort(key=lambda p: -p["rank"])
        f = out / f"gov-{slug}.json"
        f.write_text(json.dumps([row(p) for p in items], ensure_ascii=False, separators=(",", ":")))
        shape = next((g[1] for g in gov_shapes if g[0] == slug), None)
        outline = None
        if shape is not None:
            s = shape.simplify(0.02, preserve_topology=True)
            outline = json.loads(json.dumps(s.__geo_interface__))
            outline = _round(outline)
        ar, en = GOVS.get(slug, ("أخرى", "Other"))
        meta.append({"slug": slug, "ar": ar, "en": en, "count": len(items), "bytes": f.stat().st_size,
                     "bbox": [round(v, 3) for v in shape.bounds] if shape is not None else None,
                     "outline": outline})
        print(f"  {f.name}: {len(items)} places, {f.stat().st_size // 1024} KB")
    # Shipped with the app and loaded first on the web, so kept small.
    national = [p for p in places if p["kind"] in ("place=city", "place=town", "aeroway=aerodrome",
                                                    "place=district", "place=subdistrict")
                or (p["kind"] in NATIONAL_KINDS and p["rank"] >= 28) or p["rank"] >= 40]
    national.sort(key=lambda p: -p["rank"])
    (out / "national.json").write_text(json.dumps([row(p) for p in national], ensure_ascii=False,
                                                  separators=(",", ":")))
    print(f"  national.json: {len(national)} places, {(out / 'national.json').stat().st_size // 1024} KB")
    (out / "governorates.json").write_text(json.dumps({"version": time.strftime("%Y-%m-%d"),
                                                       "governorates": meta}, ensure_ascii=False,
                                                      separators=(",", ":")))
    with open(out / "iraq-places.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["name_ar", "name_en", "alt_names", "category", "area", "governorate", "rank",
                    "latitude", "longitude", "sources"])
        for p in places:
            r = row(p)
            w.writerow([r[0], r[1], r[5], r[4], r[6], r[7], r[8], r[2], r[3], " ".join(sorted(p["src"]))])


def _round(o):
    if isinstance(o, float):
        return round(o, 4)
    if isinstance(o, (list, tuple)):
        return [_round(x) for x in o]
    if isinstance(o, dict):
        return {k: _round(v) for k, v in o.items()}
    return o


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pbf", default="iraq-latest.osm.pbf")
    ap.add_argument("--out", default=str(ROOT / "dist-places"))
    ap.add_argument("--no-download", action="store_true", help="only OSM file, no other sources")
    a = ap.parse_args()
    pbf = pathlib.Path(a.pbf)
    if pbf.exists() and pbf.stat().st_size > 1_000_000:
        osm, govs = read_osm(pbf)
    else:
        print("No OpenStreetMap file: reading Iraq through the Overpass API")
        osm, govs = read_overpass()
    if len(osm) < 1000:
        sys.exit("Too few OpenStreetMap places, not publishing")
    admin = {} if a.no_download else hdx_admin()
    extra = [] if a.no_download else [ourairports(), admin_places(admin), overture(), geonames(), hdx_settlements()]
    extra.append(dahliz())  # last, so open data keeps its own names and kinds
    wd = {} if a.no_download else wikidata()
    places = merge([osm] + extra, wd)
    gov_shapes = assign_areas(places, govs, admin)
    write(places, gov_shapes, pathlib.Path(a.out))
    print("Done")


if __name__ == "__main__":
    main()
