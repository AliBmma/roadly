#!/usr/bin/env python3
"""Turns a Dahliz places export (CSV) into tool/data/dahliz-places.csv.gz,
which build_iraq_places.py merges into Waddini's place index.

  - OpenStreetMap / Wikidata rows are kept only when missing from the current
    index (--have iraq-places.csv): the build downloads those sources itself.
  - Private homes are left out ("house no. 12", "home of <person>"), and phone
    numbers and addresses are not copied.
  - Categories are mapped to the OpenStreetMap-style kinds the app uses.

Usage: import_dahliz_places.py places.csv [--have iraq-places.csv]
"""
import argparse
import collections
import csv
import gzip
import io
import json
import pathlib
import re

from build_iraq_places import E, N, S, W, km, norm

OUT = pathlib.Path(__file__).resolve().parent / "data/dahliz-places.csv.gz"

KINDS = {
    "school": "amenity=school", "supermarket": "shop=supermarket", "shop": "shop=yes", "other": "",
    "park": "leisure=park", "restaurant": "amenity=restaurant", "worship": "amenity=place_of_worship",
    "office": "office=company", "clinic": "amenity=clinic", "government": "office=government",
    "parking": "amenity=parking", "electronics": "shop=electronics", "car": "shop=car_repair",
    "cafe": "amenity=cafe", "professional_services": "office=yes", "attraction": "tourism=attraction",
    "pharmacy": "amenity=pharmacy", "bank": "amenity=bank", "accommodation": "tourism=guest_house",
    "fuel": "amenity=fuel", "clothes": "shop=clothes", "beauty": "shop=beauty",
    "hospital": "amenity=hospital", "police": "amenity=police", "hotel": "tourism=hotel",
    "heritage": "historic=yes", "bakery": "shop=bakery", "food_drink": "amenity=restaurant",
    "university": "amenity=university", "river_stream": "waterway=river", "cemetery": "landuse=cemetery",
    "garage_auto_parts": "shop=car_parts", "transport": "public_transport=station", "farm": "landuse=farmland",
    "sport": "leisure=sports_centre", "outdoor_area": "leisure=yes", "mall": "shop=mall",
    "industrial": "landuse=industrial", "hostel": "tourism=hostel", "market": "amenity=marketplace",
    "stadium_track": "leisure=stadium", "culture_entertainment": "amenity=events_venue",
    "military": "landuse=military", "furniture_home": "shop=furniture",
    "construction_site": "landuse=construction", "fast_food": "amenity=fast_food",
    "water_body": "natural=water", "atm": "amenity=atm", "car_wash": "amenity=car_wash",
    "intersection": "junction=yes", "dessert": "shop=pastry", "natural_landmark": "natural=yes",
    "forest_orchard": "landuse=orchard", "kindergarten": "amenity=kindergarten",
    "library": "amenity=library", "sports_pitch": "leisure=pitch", "hardware_store": "shop=hardware",
    "telecom": "office=telecommunication", "playground": "leisure=playground", "car_dealer": "shop=car",
    "ice_cream": "amenity=ice_cream", "organization": "office=association", "gym": "leisure=fitness_centre",
    "travel_agency": "shop=travel_agency", "canal": "waterway=canal", "bridge": "man_made=bridge",
    "currency_exchange": "amenity=bureau_de_change", "square": "place=square",
    "fire_station": "amenity=fire_station", "courthouse": "amenity=courthouse",
    "event_hall": "amenity=events_venue", "municipality": "amenity=townhall", "consumer_store": "shop=yes",
    "information_point": "tourism=information", "gaming_club": "leisure=amusement_arcade",
    "florist": "shop=florist", "charging_station": "amenity=charging_station", "gift_shop": "shop=gift",
    "jewelry": "shop=jewelry", "photography": "shop=photo", "pet_veterinary": "amenity=veterinary",
    "department_store": "shop=department_store", "cabin": "tourism=chalet", "arts_crafts": "shop=craft",
    "post_office": "amenity=post_office", "laundry": "shop=laundry", "club": "club=yes",
    "swimming_pool": "leisure=swimming_pool", "pond": "natural=water", "bed_breakfast": "tourism=guest_house",
    "medical_lab": "healthcare=laboratory", "bus_station": "amenity=bus_station",
    "food_court": "amenity=food_court", "viewpoint": "tourism=viewpoint",
    "amusement_park": "tourism=theme_park", "car_rental": "amenity=car_rental", "dam": "waterway=dam",
    "conference_exhibition": "amenity=conference_centre", "embassy_consulate": "office=diplomatic",
    "airport": "aeroway=aerodrome", "taxi_station": "amenity=taxi", "campground": "tourism=camp_site",
    "walking_path": "leisure=track", "rest_area": "amenity=rest_area", "museum": "tourism=museum",
    "toy_store": "shop=toys", "harbor_marina": "leisure=marina", "sports_goods": "shop=sports",
    "music_venue": "amenity=music_venue", "prison": "amenity=prison", "island": "natural=island",
    "railway_station": "railway=station", "art_gallery": "tourism=gallery", "wetland": "natural=wetland",
    "theatre": "amenity=theatre", "beach": "natural=beach", "performing_arts": "amenity=arts_centre",
    "tunnel": "man_made=tunnel", "boarding_area": "public_transport=platform",
    "waste_recycling": "amenity=recycling", "zoo_aquarium": "tourism=zoo", "ferry_pier": "amenity=ferry_terminal",
    "music_store": "shop=musical_instrument", "emergency_shelter": "amenity=shelter",
    "cinema": "amenity=cinema", "ski_area": "leisure=yes", "race_track": "leisure=track",
    "golf_course": "leisure=golf_course", "gambling": "leisure=yes", "subway_station": "railway=station",
}

# Words are compared after norm(), which removes a leading "ال".
HOME = re.compile(r"^(بيت|بيوت|منزل|منزلي|منازل|بيتي|بيتنا|دار|داري|سكن|حوش|شقه|شقتي)(\s|$)|\b(home|my house|house of)\b|\bمال(ي|تي)\b")
PUBLIC = re.compile(
    r"فندق|فنادق|شقق|موتيل|منتجع|مجمع|قريه|(^|\s)حي\s|شاليه|بنايه|عماره|داخلي|طالبات|طلاب|ضيافه|استراحه|"
    r"سياح|ايجار|ايتام|مسنين|رعايه|قران|ثقاف|تراث|شباب|نشر|قضاء|حكمه|طباعه|مخيم|مدينه|منتزه|هوتيل|اوتيل|"
    r"مدرسه|جامع\b|حسينيه|مسجد|مستشف|شركه|مطعم|مول\b|سوق|اسواق|مكتب|مركز|صيدليه|معمل|"
    r"hotel|motel|resort|village|city|apartment|residen|complex|tower|hostel|compound|dorm|guest|suite|camp|"
    r"هوتێل|شوقه|گوند|موتێل")
# "home of <title / father of / servant of> …": a person's house in any category.
PERSON_HOME = re.compile(r"^منزل(\s|$)|^(بيت|دار|سكن|شقه)\s(ابو|ابن|ال|حاج|حجي|حاجي|شيخ|سيد|مهندس|استاذ|دكتور|عبد\w*|ام)\s")
LODGING = {"accommodation", "hostel", "bed_breakfast", "cabin"}
VAGUE = LODGING | {"other", "parking", "transport", "natural_landmark", "construction_site", "outdoor_area",
                   "farm", "park", "attraction", "furniture_home", "heritage", "professional_services", "shop",
                   "supermarket", "worship", "information_point", "culture_entertainment", "office", "car",
                   "government", "courthouse", "clothes"}


def private_home(name, category):
    if category == "residential":
        return True
    n = norm(name)
    if PUBLIC.search(n):
        return False
    if PERSON_HOME.search(n):
        return True
    # In the lodging categories a bare personal name is nearly always a house.
    return category in LODGING or (category in VAGUE and bool(HOME.search(n)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("csv")
    ap.add_argument("--have", help="iraq-places.csv from the places release")
    a = ap.parse_args()
    have = collections.defaultdict(list)
    if a.have:
        with open(a.have, encoding="utf-8-sig", newline="") as f:
            for r in csv.DictReader(f):
                la, lo = float(r["latitude"]), float(r["longitude"])
                have[int(la * 400), int(lo * 400)].append(
                    (la, lo, norm(f"{r['name_ar']} {r['name_en']} {r['alt_names']}")))

    def known(n, la, lo):
        x, y = int(la * 400), int(lo * 400)
        return any(n in q[2] and km(q[0], q[1], la, lo) < 0.15
                   for i in (-1, 0, 1) for j in (-1, 0, 1) for q in have.get((x + i, y + j), ()))

    rows, n = [], collections.Counter()
    with open(a.csv, encoding="utf-8-sig", newline="") as f:
        for r in csv.DictReader(f):
            name, cat = " ".join(r["name"].split()), r["category"]
            la, lo = float(r["lat"]), float(r["lon"])
            src = json.loads(r["payload"]).get("source", "")
            ours = src.startswith("owner") or src == "community"
            key = norm(name)
            if not key or not (S <= la <= N and W <= lo <= E):
                n["no usable name or position"] += 1
            elif not ours and known(key, la, lo):
                n["open data already in Waddini"] += 1
            elif ours and private_home(name, cat):
                n["private homes left out"] += 1
            else:
                n["written: " + ("Dahliz" if ours else "open data")] += 1
                rows.append((name, round(la, 6), round(lo, 6), KINDS[cat], "dahliz" if ours else src))
    rows.sort(key=lambda r: (r[1], r[2], r[0]))
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(["name", "lat", "lng", "kind", "source"])
    w.writerows(rows)
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_bytes(gzip.compress(buf.getvalue().encode(), 9, mtime=0))
    print(f"{OUT.name}: {len(rows)} places, {OUT.stat().st_size // 1024} KB")
    for k, v in n.most_common():
        print(f"  {k}: {v}")


if __name__ == "__main__":
    main()
