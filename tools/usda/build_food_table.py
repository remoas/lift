#!/usr/bin/env python3
"""Builds Packages/LiftKit/Sources/FoodCore/Resources/usda-foods.tsv from the
official USDA FoodData Central downloads (public domain, CC0 1.0):
https://fdc.nal.usda.gov/download-datasets/

  Foundation Foods  FoodData_Central_foundation_food_json_2026-10-29.zip
  SR Legacy         FoodData_Central_sr_legacy_food_csv_2018-04.zip
  FNDDS 2021-2023   FoodData_Central_survey_food_json_2024-10-31.zip

Usage: build_food_table.py [cache_dir]   (downloads into cache_dir if missing)

Columns: fdcId, type (s = FNDDS survey, f = Foundation, r = SR Legacy), name,
kcal per 100 g, protein g per 100 g, portions ("desc=grams|desc=grams", USDA's
own household measures). Values are copied, never estimated here.
"""
import csv, io, json, os, sys, urllib.request, zipfile

BASE = "https://fdc.nal.usda.gov/fdc-datasets/"
FILES = {
    "foundation": "FoodData_Central_foundation_food_json_2026-10-29.zip",
    "sr": "FoodData_Central_sr_legacy_food_csv_2018-04.zip",
    "survey": "FoodData_Central_survey_food_json_2024-10-31.zip",
}
ENERGY = 1008          # Energy, kcal
ENERGY_ALT = (2047, 2048)  # Atwater general / specific, kcal (Foundation foods)
PROTEIN = 1003
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "Packages", "LiftKit", "Sources", "FoodCore", "Resources", "usda-foods.tsv")

def fetch(cache, name):
    path = os.path.join(cache, name)
    if not os.path.exists(path):
        req = urllib.request.Request(BASE + name, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req) as r, open(path, "wb") as f:
            f.write(r.read())
    return zipfile.ZipFile(path)

def clean(s):
    return " ".join(str(s).replace("\t", " ").replace("|", "/").replace("=", "-").split())

def pick(nutrients):
    kcal = nutrients.get(ENERGY)
    if kcal is None:
        for k in ENERGY_ALT:
            if k in nutrients:
                kcal = nutrients[k]; break
    return kcal, nutrients.get(PROTEIN)

def portions_json(items):
    out, seen = [], set()
    for p in items:
        g = p.get("gramWeight") or 0
        desc = clean(p.get("portionDescription") or "")
        if not desc or desc.lower() == "undetermined":
            amt = p.get("amount"); mod = clean(p.get("modifier") or "")
            unit = ((p.get("measureUnit") or {}).get("name") or "")
            desc = clean(f"{amt:g} {unit if unit != 'undetermined' else ''} {mod}") if amt else mod
        if g and g > 0 and desc and desc.lower() not in seen:
            seen.add(desc.lower()); out.append((desc, round(float(g), 2)))
    return out

def main():
    cache = sys.argv[1] if len(sys.argv) > 1 else "/workspace/usda-cache"
    os.makedirs(cache, exist_ok=True)
    rows = []
    for key, dtype in (("survey", "s"), ("foundation", "f")):
        z = fetch(cache, FILES[key])
        data = json.load(z.open(z.namelist()[0]))
        foods = data.get("SurveyFoods") or data.get("FoundationFoods")
        for food in foods:
            n = {}
            for fn in food.get("foodNutrients") or []:
                nid = (fn.get("nutrient") or {}).get("id"); amt = fn.get("amount")
                if nid is not None and amt is not None: n[nid] = float(amt)
            kcal, prot = pick(n)
            if kcal is None or prot is None: continue
            rows.append((food["fdcId"], dtype, clean(food["description"]), kcal, prot, portions_json(food.get("foodPortions") or [])))
    z = fetch(cache, FILES["sr"])
    root = next(n for n in z.namelist() if n.endswith("/food.csv")).rsplit("/", 1)[0]
    rd = lambda name: csv.DictReader(io.TextIOWrapper(z.open(f"{root}/{name}"), encoding="utf-8"))
    names = {r["fdc_id"]: r["description"] for r in rd("food.csv")}
    vals = {}
    for r in rd("food_nutrient.csv"):
        try: nid = int(r["nutrient_id"])
        except ValueError: continue
        if nid in (ENERGY, PROTEIN, *ENERGY_ALT) and r["amount"]:
            vals.setdefault(r["fdc_id"], {})[nid] = float(r["amount"])
    por = {}
    for r in rd("food_portion.csv"):
        try: g = float(r["gram_weight"] or 0)
        except ValueError: continue
        amt = r.get("amount") or ""
        desc = clean(" ".join(x for x in [amt.rstrip("0").rstrip(".") if amt else "", r.get("modifier") or "", r.get("portion_description") or ""] if x))
        if g > 0 and desc:
            por.setdefault(r["fdc_id"], []).append({"portionDescription": desc, "gramWeight": g})
    for fid, name in names.items():
        kcal, prot = pick(vals.get(fid, {}))
        if kcal is None or prot is None: continue
        rows.append((int(fid), "r", clean(name), kcal, prot, portions_json(por.get(fid, []))))
    rows.sort(key=lambda r: ("sfr".index(r[1]), r[2].lower()))
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("# USDA FoodData Central (CC0 1.0): Foundation Foods 2026-10, SR Legacy 2018-04, FNDDS 2021-2023. fdc.nal.usda.gov\n")
        for fid, t, name, kcal, prot, ps in rows:
            p = "|".join(f"{d}={g:g}" for d, g in ps)
            f.write(f"{fid}\t{t}\t{name}\t{kcal:g}\t{prot:g}\t{p}\n")
    print(len(rows), "foods ->", os.path.normpath(OUT), os.path.getsize(OUT), "bytes")

if __name__ == "__main__":
    main()
