#!/usr/bin/env python3
"""Rebuild assets/cities/cities.bin, the offline city search of SalaTime.

Usage: python3 tool/build_city_assets.py GEONAMESCACHE_WHEEL BABEL_WHEEL

Both files come from PyPI (`pip download geonamescache babel --no-deps`).
City data: GeoNames (https://www.geonames.org), CC BY 4.0, places above 5,000
inhabitants. Country names: Unicode CLDR, read from Babel.
"""
import gzip
import json
import pickle
import re
import sys
import unicodedata
import zipfile
from pathlib import Path

LANGUAGES = ["en", "fr", "ar", "tr", "ur", "id", "ms", "es", "bn", "fa"]
OUTPUT = Path(__file__).resolve().parent.parent / "assets/cities/cities.bin"


def folded(text):
    text = unicodedata.normalize("NFKD", text.lower())
    return re.sub(r"[\W_]+", " ", "".join(c for c in text if not unicodedata.combining(c))).strip()


def searchable(name):
    """Names in the scripts of the app's languages: Latin, Arabic, Bengali."""
    if name[:1].isascii() and not name[:1].isupper() or re.fullmatch(r"[A-Z]{3}", name):
        return False  # Automatic transliterations and airport codes.
    return len(name) <= 40 and all(
        ord(c) < 0x250 or 0x600 <= ord(c) < 0x700 or 0x980 <= ord(c) < 0xA00 or 0x1E00 <= ord(c) < 0x1F00
        or c in "\u2018\u2019\u200c" for c in name)


def clean(name):
    return re.sub(r"[\t\n|]+", " ", name).strip()


def countries(babel, codes):
    """Reads the locale files without running anything from the package."""
    class Plain(pickle.Unpickler):
        def find_class(self, module, name):
            if module.startswith("babel."):
                return type(name, (), {"__init__": lambda self, *a, **k: None, "__setstate__": lambda self, s: None})
            raise pickle.UnpicklingError(f"Unexpected {module}.{name}")

    result = {code: [] for code in codes}
    for language in LANGUAGES:
        names = {}
        for part in ("en", language):  # English fills the few missing names.
            with babel.open(f"babel/locale-data/{part}.dat") as data:
                names.update(Plain(data).load()["territories"])
        for code in codes:
            result[code].append(clean(names.get(code, code)))
    return result


def main():
    with zipfile.ZipFile(sys.argv[1]) as package:
        cities = json.loads(package.read("geonamescache/data/cities5000.json"))
    # The most populated first: the order of the file is the order of results.
    rows = sorted(cities.values(), key=lambda c: (-c["population"], c["geonameid"]))
    lines = []
    for city in rows:
        name = clean(city["name"])
        seen, others = {folded(name)}, []
        for other in map(clean, city["alternatenames"]):
            key = folded(other)
            if key and key not in seen and searchable(other):
                seen.add(key)
                others.append(other)
        lines.append("\t".join(["|".join([name, *others]), city["countrycode"],
                                f"{city['latitude']:.4f}", f"{city['longitude']:.4f}"]))
    with zipfile.ZipFile(sys.argv[2]) as babel:
        names = countries(babel, sorted({c["countrycode"] for c in rows}))
    header = json.dumps({"languages": LANGUAGES, "countries": names}, ensure_ascii=False)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_bytes(gzip.compress("\n".join([header, *lines]).encode(), 9, mtime=0))
    print(f"{len(lines)} cities, {len(names)} countries, {OUTPUT.stat().st_size} bytes")


if __name__ == "__main__":
    main()
