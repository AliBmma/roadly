#!/usr/bin/env python3
"""Adds Baghdad places from other open datasets to the OpenStreetMap index and
writes a combined CSV.

Sources
  - OpenStreetMap (ODbL)          -> assets/places/baghdad.json (from fetch_baghdad_places.py)
  - Overture Maps places (CDLA-Permissive-2.0), read straight from its public S3 bucket
  - GeoNames (CC BY 4.0), IQ country dump

Outputs
  - assets/places/baghdad.json   (merged, used by the app's offline search)
  - baghdad-places.csv           (UTF-8 with BOM, opens correctly in Excel)

Every source is optional: if one fails, the others are still used."""
import csv
import io
import json
import math
import pathlib
import re
import subprocess
import sys
import urllib.parse
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
JSON_OUT = ROOT / "assets/places/baghdad.json"
CSV_OUT = ROOT / "baghdad-places.csv"

W, S, E, N = 44.10, 33.12, 44.65, 33.55
ARABIC = re.compile(r"[؀-ۿ]")


def norm(s: str) -> str:
    s = s.lower()
    s = re.sub(r"[ً-ٰٟـ]", "", s)
    s = re.sub("[أإآٱ]", "ا", s).replace("ة", "ه").replace("ى", "ي").replace("ئ", "ي").replace("ؤ", "و")
    s = re.sub(r"\bال", "", s)
    return re.sub(r"\s+", " ", re.sub(r"[^\w\s]", " ", s)).strip()


def km(a_lat, a_lng, b_lat, b_lng):
    return math.hypot((a_lat - b_lat) * 111.0, (a_lng - b_lng) * 93.0)


# ----------------------------------------------------------------------------- Overture

def overture():
    try:
        subprocess.run([sys.executable, "-m", "pip", "install", "-q", "duckdb"], check=True)
        import duckdb  # noqa: PLC0415

        ls = subprocess.run(
            ["aws", "s3", "ls", "s3://overturemaps-us-west-2/release/", "--no-sign-request"],
            capture_output=True, text=True, timeout=120).stdout
        versions = sorted(re.findall(r"PRE (\d{4}-\d{2}-\d{2}[^/]*)/", ls))
        if not versions:
            print("Overture: no release found", file=sys.stderr)
            return []
        ver = versions[-1]
        print(f"Overture release {ver}")
        con = duckdb.connect()
        con.execute("INSTALL httpfs; LOAD httpfs; SET s3_region='us-west-2';")
        # Select every column except the geometry blob; the schema changes
        # between Overture releases, so fields are read by name below.
        cur = con.execute(f"""
            SELECT * EXCLUDE (geometry)
            FROM read_parquet('s3://overturemaps-us-west-2/release/{ver}/theme=places/type=place/*',
                              hive_partitioning=1, union_by_name=true)
            WHERE bbox.xmin BETWEEN {W} AND {E} AND bbox.ymin BETWEEN {S} AND {N}
        """)
        cols = [d[0] for d in cur.description]
        out = []
        for row in cur.fetchall():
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
            out.append({"ar": ar, "en": en, "alt": "", "kind": f"overture={cat}" if cat else "",
                        "lat": round(lat, 6), "lng": round(lng, 6),
                        "conf": float(conf) if conf is not None else None,
                        "source": "Overture Maps"})
        print(f"Overture: {len(out)} places")
        return out
    except Exception as e:  # noqa: BLE001
        print(f"Overture failed: {e}", file=sys.stderr)
        return []


# ----------------------------------------------------------------------------- GeoNames

def geonames():
    try:
        req = urllib.request.Request("https://download.geonames.org/export/dump/IQ.zip",
                                     headers={"User-Agent": "Taiz-build/1.0"})
        with urllib.request.urlopen(req, timeout=180) as r:
            z = zipfile.ZipFile(io.BytesIO(r.read()))
        out = []
        with z.open("IQ.txt") as f:
            for line in io.TextIOWrapper(f, encoding="utf-8"):
                c = line.rstrip("\n").split("\t")
                if len(c) < 9:
                    continue
                lat, lng = float(c[4]), float(c[5])
                if not (S <= lat <= N and W <= lng <= E):
                    continue
                name, alts = c[1], [a for a in c[3].split(",") if a]
                ar = next((a for a in alts if ARABIC.search(a)), "") or (name if ARABIC.search(name) else "")
                en = c[2] or ("" if ARABIC.search(name) else name)
                out.append({"ar": ar, "en": en, "alt": "", "kind": f"geonames={c[6]}.{c[7]}",
                            "lat": round(lat, 6), "lng": round(lng, 6), "conf": None,
                            "source": "GeoNames"})
        print(f"GeoNames: {len(out)} places")
        return out
    except Exception as e:  # noqa: BLE001
        print(f"GeoNames failed: {e}", file=sys.stderr)
        return []


# ----------------------------------------------------------------------------- buildings

def overture_buildings():
    """Fresh OpenStreetMap buildings (edited in the last 120 days) around the
    places in tool/building_areas.json. Mapbox takes weeks to pick up new OSM
    edits, so the app draws these itself in 3D right away."""
    import datetime  # noqa: PLC0415
    out_path = ROOT / "assets/buildings/extra.geojson"
    feats = []
    try:
        areas = json.loads((ROOT / "tool/building_areas.json").read_text())
    except Exception:  # noqa: BLE001
        areas = []
    since = (datetime.datetime.utcnow() - datetime.timedelta(days=120)).strftime("%Y-%m-%dT00:00:00Z")
    import xml.etree.ElementTree as ET  # noqa: PLC0415
    for a in areas:
        # Main OSM API: always up to date (edits show instantly), small bbox.
        dlat = a["radius_m"] / 111320.0
        dlng = a["radius_m"] / (111320.0 * math.cos(math.radians(a["lat"])))
        bbox = f"{a['lng']-dlng:.6f},{a['lat']-dlat:.6f},{a['lng']+dlng:.6f},{a['lat']+dlat:.6f}"
        root = None
        for attempt in range(4):
            try:
                req = urllib.request.Request(f"https://api.openstreetmap.org/api/0.6/map?bbox={bbox}",
                                             headers={"User-Agent": "Waddini-build/1.0"})
                root = ET.fromstring(urllib.request.urlopen(req, timeout=120).read())
                break
            except Exception as e:  # noqa: BLE001
                print(f"  OSM API attempt {attempt+1} failed: {e}", file=sys.stderr)
        if root is None:
            continue
        nodes = {n.get("id"): (float(n.get("lon")), float(n.get("lat"))) for n in root.iter("node")}
        n = 0
        for w in root.iter("way"):
            t = {tg.get("k"): tg.get("v") for tg in w.iter("tag")}
            if "building" not in t or (w.get("timestamp") or "") < since:
                continue
            ring = [nodes[nd.get("ref")] for nd in w.iter("nd") if nd.get("ref") in nodes]
            if len(ring) < 4:
                continue
            h = None
            try:
                h = float(str(t.get("height", "")).replace("m", "").strip())
            except ValueError:
                try:
                    h = float(t.get("building:levels")) * 3.2
                except (TypeError, ValueError):
                    h = None
            feats.append({"type": "Feature", "geometry": {"type": "Polygon", "coordinates": [[list(p) for p in ring]]},
                          "properties": {"height": round(h, 1) if h else None}})
            n += 1
            print(f"  building way {w.get('id')} edited {w.get('timestamp')} tags={t}")
        print(f"Fresh OSM buildings near {a['name']}: {n}")
    out_path.write_text(json.dumps({"type": "FeatureCollection", "features": feats},
                                   separators=(",", ":")))


# ----------------------------------------------------------------------------- merge

def main():
    base = json.loads(JSON_OUT.read_text()) if JSON_OUT.exists() else []
    places = []
    for r in base:
        r = list(r) + [""] * (7 - len(r))
        places.append({"ar": r[0], "en": r[1], "lat": r[2], "lng": r[3], "kind": r[4],
                       "alt": r[5], "area": r[6], "conf": None, "source": "OpenStreetMap"})
    print(f"OpenStreetMap: {len(places)} places")

    # Spatial grid of existing names for de-duplication (~100 m).
    grid = {}

    def cell(lat, lng):
        return int(lat * 500), int(lng * 500)

    def add_to_grid(p):
        for nm in (p["ar"], p["en"]):
            if nm:
                grid.setdefault(cell(p["lat"], p["lng"]), []).append((norm(nm), p["lat"], p["lng"]))

    def is_dup(p):
        cx, cy = cell(p["lat"], p["lng"])
        keys = {norm(n) for n in (p["ar"], p["en"]) if n}
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for nm, lat, lng in grid.get((cx + dx, cy + dy), ()):
                    if nm in keys and km(lat, lng, p["lat"], p["lng"]) < 0.15:
                        return True
        return False

    for p in places:
        add_to_grid(p)

    # Neighbourhood names for the new places.
    areas = [(p["lat"], p["lng"], p["ar"] or p["en"]) for p in places
             if p["kind"] in ("place=suburb", "place=neighbourhood", "place=quarter",
                              "place=town", "place=village")]

    def area_of(lat, lng):
        best, best_d = "", 4.0
        for a in areas:
            d = km(a[0], a[1], lat, lng)
            if d < best_d:
                best, best_d = a[2], d
        return best

    added = {"Overture Maps": 0, "GeoNames": 0}
    for p in overture() + geonames():
        if p["conf"] is not None and p["conf"] < 0.4:
            continue  # low-confidence Overture places
        if is_dup(p):
            continue
        p["area"] = area_of(p["lat"], p["lng"])
        places.append(p)
        add_to_grid(p)
        added[p["source"]] += 1
    print(f"Added after de-duplication: {added}")

    JSON_OUT.write_text(json.dumps(
        [[p["ar"], p["en"], p["lat"], p["lng"], p["kind"], p["alt"], p["area"]] for p in places],
        ensure_ascii=False, separators=(",", ":")))

    with open(CSV_OUT, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["name_ar", "name_en", "alt_names", "category", "area",
                    "latitude", "longitude", "source"])
        for p in places:
            w.writerow([p["ar"], p["en"], p["alt"], p["kind"], p["area"],
                        p["lat"], p["lng"], p["source"]])
    print(f"Total {len(places)} places -> {JSON_OUT.name}, {CSV_OUT.name}")


if __name__ == "__main__":
    main()
    overture_buildings()
