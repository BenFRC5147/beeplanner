#!/usr/bin/env python3
"""Copy the biome pages from BIOME_BOOK.md into web/index.html. Run it after editing the pages.

  python3 tools/biomes.py
"""
import json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
CHECKED = 281  # pages up to here were checked in the book; later ones get a "?"


def main():
    out, climate = [], None
    for line in open(os.path.join(ROOT, 'BIOME_BOOK.md'), encoding='utf-8'):
        m = re.match(r'## (\w+) / (\w+)', line)
        if m: climate = m.groups(); continue
        c = [x.strip() for x in line.strip().strip('|').split('|')]
        # "~" pages (space biomes) are too uncertain to suggest; a spatial storage cell isn't a place to breed
        if climate and len(c) == 7 and c[0].isdigit() and c[2] != 'AE2':
            b = {'n': c[1], 'pg': int(c[0]), 'mod': c[2], 't': climate[0], 'h': climate[1], 'y': c[5].split()}
            if b['pg'] > CHECKED: b['q'] = 1
            out.append(b)
    if len(out) < 150: sys.exit('only %d biomes read from BIOME_BOOK.md: has its table layout changed?' % len(out))
    page = os.path.join(ROOT, 'web', 'index.html')
    s = open(page, encoding='utf-8').read()
    js = '[\n' + ',\n'.join(json.dumps(b, separators=(',', ':')) for b in out) + ']'
    s, n = re.subn(r'(<script id="biomes">\n).*?(\n</script>)', lambda m: m[1] + '/* Generated from BIOME_BOOK.md by tools/biomes.py: do not edit by hand. */\nglobalThis.BOOK_BIOMES=' + js + ';' + m[2], s, flags=re.S)
    if n != 1: sys.exit('no biomes block in the page')
    open(page, 'w', encoding='utf-8').write(s)
    print(len(out), 'biomes')


if __name__ == '__main__': main()
