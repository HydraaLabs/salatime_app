#!/usr/bin/env python3
"""Builds assets/hadith/ from HadithShare's public API.

    python3 tool/build_hadith_assets.py CACHE_DIR [OUTPUT_DIR]

Downloads one JSON per hadith into CACHE_DIR (about 40 minutes for 4,100
hadiths, the API allows 120 requests a minute), then writes the files read by
lib/data/hadith_library.dart. Run it again to resume or, with an empty cache,
to refresh the content.

All files are gzipped JSON named .bin, because Android's packager renames .gz:
  core.bin       ids, speaker, grade, source and categories, in display order
  <lang>.bin     category titles, then title, text, grade and attribution
  <lang>-<n>.bin 100 hadiths each: full text, explanation, lessons, vocabulary
  daily-<lang>.bin  short hadiths used for the hadith of the day
"""
import gzip
import hashlib
import json
import os
import re
import sys
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

API = 'https://hadithshare.com/api/v1'
# The app's languages. Malay is not on HadithShare: the app shows Indonesian.
LANGUAGES = ['ar', 'en', 'fr', 'tr', 'ur', 'id', 'es', 'bn', 'fa']
CHUNK = 100
SPEAKERS = {'prophet': 0, 'qudsi': 1}
GRADES = {'sahih': 0, 'hasan': 1}
_lock = threading.Lock()
_next = [0.0]


def fetch(path):
    error = None
    for attempt in range(10):
        with _lock:
            _next[0] = max(_next[0] + 0.56, time.time())
            slot = _next[0]
        time.sleep(max(0, slot - time.time()))
        try:
            request = urllib.request.Request(
                API + path,
                headers={'User-Agent': 'content-export/1.0',
                         'Accept': 'application/json'})
            with urllib.request.urlopen(request, timeout=60) as response:
                return json.load(response)
        except Exception as caught:  # network or rate limit: try again
            error = caught
            time.sleep(6)
    raise error


def cached(cache, name, path):
    file = os.path.join(cache, name + '.gz')
    if not os.path.exists(file):
        data = fetch(path)['data']
        if isinstance(data, dict):
            data.pop('related', None)
        with open(file + '.tmp', 'wb') as out:
            out.write(gzip.compress(
                json.dumps(data, ensure_ascii=False).encode()))
        os.rename(file + '.tmp', file)
    with gzip.open(file) as source:
        return json.load(source)


def download(cache):
    os.makedirs(cache, exist_ok=True)
    categories = {
        lang: cached(cache, f'categories-{lang}', f'/categories?lang={lang}')
        for lang in LANGUAGES
    }
    ids, page = [], 1
    while True:
        answer = fetch(f'/hadiths?lang=ar&per_page=100&sort=oldest&page={page}')
        ids += [hadith['id'] for hadith in answer['data']]
        if page >= answer['meta']['last_page']:
            break
        page += 1
    with ThreadPoolExecutor(6) as pool:
        hadiths = list(pool.map(
            lambda i: cached(cache, str(i), f'/hadiths/{i}?include=all'), ids))
    return categories, hadiths


def clean(text):
    text = (text or '').replace('\r\n', '\n')
    return re.sub(r'[ \u00a0]{2,}', ' ', text).strip()


def build(categories, hadiths, out):
    os.makedirs(out, exist_ok=True)
    for name in os.listdir(out):
        if name.endswith('.bin'):
            os.remove(os.path.join(out, name))

    def write(name, data):
        raw = json.dumps(data, ensure_ascii=False, separators=(',', ':'))
        with open(os.path.join(out, name + '.bin'), 'wb') as file:
            file.write(gzip.compress(raw.encode(), 9, mtime=0))

    by_slug = {c['slug']: c['id'] for c in categories['ar']}
    sources = sorted({h['source']['name'] for h in hadiths})

    def link(hadith):
        # fawazahmed0's address is a raw data file, of no use to a reader.
        url = hadith['source']['url'] or ''
        if hadith['hadeethenc_id'] or 'jsdelivr' in url:
            return ''
        return url

    write('core', {
        'chunk': CHUNK,
        'sources': sources,
        'categories': [[c['id'], by_slug.get(c['parent'], 0)]
                       for c in categories['ar']],
        'hadiths': [[
            h['id'], h['slug'],
            SPEAKERS.get(h['speaker'], 2),
            GRADES.get(h['grade'], 2),
            sources.index(h['source']['name']),
            h['hadeethenc_id'] or 0,
            '' if h['hadeethenc_id'] else clean(h.get('source_label')),
            link(h),
            [c['id'] for c in h['categories']],
        ] for h in hadiths],
    })

    # Shuffled the same way every time, so that neighbours differ in subject.
    daily = sorted((h for h in hadiths if is_daily(h)),
                   key=lambda h: hashlib.md5(h['slug'].encode()).digest())
    for lang in LANGUAGES:
        def part(hadith):
            return (hadith['arabic'] if lang == 'ar'
                    else hadith['translations'][lang])

        def grade(hadith):
            return clean((hadith['source'] if lang == 'ar'
                          else part(hadith)).get('grade'))

        def attribution(hadith):
            return clean((hadith['source'] if lang == 'ar'
                          else part(hadith)).get('attribution'))

        def summary(hadith):
            p = part(hadith)
            return [clean(p['title']), clean(p['text']) or clean(p['full']),
                    grade(hadith), attribution(hadith),
                    1 if p.get('ai_unreviewed') else 0]

        def details(hadith):
            p = part(hadith)
            words = [[clean(w.get('word')), clean(w.get('meaning'))]
                     for w in p.get('words_meanings') or []]
            row = [clean(p['full']), clean(p.get('explanation')),
                   [clean(x) for x in p.get('hints') or [] if clean(x)], words]
            if lang == 'ar':
                row.append(clean(hadith['source'].get('reference')))
            return row

        write(lang, {
            'categories': [clean(c['title']) for c in categories[lang]],
            'hadiths': [summary(h) for h in hadiths],
        })
        write(f'daily-{lang}', [
            [h['id'], *summary(h)[1:2], attribution(h)] for h in daily])
        for start in range(0, len(hadiths), CHUNK):
            write(f'{lang}-{start // CHUNK}',
                  [details(h) for h in hadiths[start:start + CHUNK]])
    print(len(hadiths), 'hadiths,', len(daily), 'daily,',
          sum(os.path.getsize(os.path.join(out, f)) for f in os.listdir(out)),
          'bytes')


def is_daily(hadith):
    """Short, authentic, explained, and translated by HadeethEnc's team."""
    if hadith['speaker'] != 'prophet' or hadith['grade'] != 'sahih':
        return False
    if not hadith['arabic'].get('explanation'):
        return False
    texts = [hadith['translations'].get(lang) or {} for lang in ('fr', 'en')]
    return all(t.get('text') and len(t['text']) <= 170
               and t.get('source') == 'official' for t in texts)


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    build(*download(sys.argv[1]),
          sys.argv[2] if len(sys.argv) > 2 else 'assets/hadith')
