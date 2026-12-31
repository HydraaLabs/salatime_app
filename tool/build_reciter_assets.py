#!/usr/bin/env python3
"""Rebuild assets/quran/reciters.json from the public MP3Quran API.

The app shows this list at once, then refreshes it from the same API.
Recitations are stored once; only the names differ between languages.
"""
import json
from pathlib import Path
import urllib.request

API = 'https://www.mp3quran.net/api/v3/reciters?language='
LANGUAGES = ['ar', 'eng', 'fr', 'tr', 'es', 'id', 'bn', 'ur', 'fa']
OUTPUT = Path(__file__).resolve().parent.parent / 'assets/quran/reciters.json'
ALL_SURAHS = ','.join(str(number) for number in range(1, 115))


def fetch(language):
    request = urllib.request.Request(API + language, headers={'User-Agent': 'SalaTime-build/1.0'})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)['reciters']


def main():
    recitations, names = {}, {}
    for language in LANGUAGES:
        reciters = fetch(language)
        if len(reciters) < 200:
            raise SystemExit(f'Unexpectedly short list for {language}: {len(reciters)}')
        rows = []
        for reciter in reciters:
            row = [reciter['id'], reciter['name'].strip()]
            for moshaf in reciter['moshaf']:
                if not moshaf['server'].startswith('https://'):
                    raise SystemExit(f"Recitation without HTTPS: {moshaf['id']}")
                surahs = '' if moshaf['surah_list'] == ALL_SURAHS else moshaf['surah_list']
                value = [moshaf['server'], surahs]
                if recitations.setdefault(str(moshaf['id']), value) != value:
                    raise SystemExit(f"Recitation {moshaf['id']} differs between languages")
                row += [moshaf['id'], moshaf['name'].strip()]
            rows.append(row)
        names[language] = rows
    # Recitation names repeat for most reciters: store each of them once.
    for language, rows in names.items():
        labels = sorted({label for row in rows for label in row[3::2]})
        index = {label: position for position, label in enumerate(labels)}
        for row in rows:
            row[3::2] = [index[label] for label in row[3::2]]
        names[language] = {'labels': labels, 'reciters': rows}
    OUTPUT.write_text(json.dumps({'recitations': recitations, 'languages': names},
                                 ensure_ascii=False, separators=(',', ':')) + '\n')
    print(f'{len(recitations)} recitations, {OUTPUT.stat().st_size} bytes')


if __name__ == '__main__':
    main()
