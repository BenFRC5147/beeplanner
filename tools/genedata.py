#!/usr/bin/env python3
"""Rebuild every bee species' default genes inside web/index.html (<script id="beegenes">).

  python3 tools/genedata.py

A bee bred by a mutation (or made by the Mutatron) has its species' default template:
these genes. They're defined in Java code, so this reads each mod's source on GitHub at the
version in the pack (VERSIONS below; update them with the pack). It covers Forestry, Extra
Bees, Magic Bees and GregTech; the few others (Gendustry's dye bees, GT++, Computronics) are
left out. Anything it can't read stops the run instead of being guessed.
"""
import json, os, re, subprocess, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
PAGE = os.path.join(ROOT, 'web', 'index.html')
RAW = 'https://raw.githubusercontent.com/GTNewHorizons/%s/%s/src/main/java/%s.java'
VERSIONS = {'ForestryMC': '4.11.40', 'Binnie': '2.6.51', 'MagicBees': '2.10.13', 'GT5-Unofficial': '5.09.54.265'}
FILES = {
    'fr_species': ('ForestryMC', 'forestry/apiculture/genetics/BeeDefinition'),
    'fr_branch': ('ForestryMC', 'forestry/apiculture/genetics/BeeBranchDefinition'),
    'eb_species': ('Binnie', 'binnie/extrabees/genetics/ExtraBeeDefinition'),
    'eb_branch': ('Binnie', 'binnie/extrabees/genetics/ExtraBeeBranchDefinition'),
    'gt_species': ('GT5-Unofficial', 'gregtech/loaders/misc/GTBeeDefinition'),
    'gt_branch': ('GT5-Unofficial', 'gregtech/loaders/misc/GTBranchDefinition'),
    'mb_species': ('MagicBees', 'magicbees/bees/BeeSpecies'),
    'mb_genome': ('MagicBees', 'magicbees/bees/BeeGenomeManager'),
}
CHROMS = ['SPEED', 'LIFESPAN', 'FERTILITY', 'TEMPERATURE_TOLERANCE', 'NOCTURNAL', 'HUMIDITY_TOLERANCE',
          'TOLERANT_FLYER', 'CAVE_DWELLING', 'FLOWER_PROVIDER', 'FLOWERING', 'TERRITORY', 'EFFECT']
SHORT = {'SPEED': 's', 'LIFESPAN': 'l', 'FERTILITY': 'f', 'TEMPERATURE_TOLERANCE': 'tt', 'NOCTURNAL': 'n',
         'HUMIDITY_TOLERANCE': 'ht', 'TOLERANT_FLYER': 'r', 'CAVE_DWELLING': 'c', 'FLOWER_PROVIDER': 'fl',
         'FLOWERING': 'p', 'TERRITORY': 'te', 'EFFECT': 'e'}


def get(key):
    repo, path = FILES[key]
    r = subprocess.run(['curl', '-sfL', RAW % (repo, VERSIONS[repo], path)], capture_output=True, text=True)
    if r.returncode:
        # Magic Bees sometimes tags with a -GTNH suffix
        r = subprocess.run(['curl', '-sfL', RAW % (repo, VERSIONS[repo] + '-GTNH', path)], capture_output=True, text=True)
    if r.returncode: sys.exit('could not download %s at %s' % (path, VERSIONS[repo]))
    return re.sub(r'/\*.*?\*/|//[^\n]*', '', r.stdout, flags=re.S)


def words(s):
    """camelCase / UPPER_CASE token -> "Camel Case" """
    s = re.sub(r'_', ' ', s)
    s = re.sub(r'(?<=[a-z0-9])(?=[A-Z])', ' ', s)
    return ' '.join(w.capitalize() if w.isupper() or w.islower() else w for w in s.split())


def value(chrom, raw):
    """A gene value as written in Java -> a short readable string."""
    raw = re.sub(r'\s+', '', raw)
    if raw in ('true', 'false'): return raw == 'true'
    m = re.search(r'getBaseAllele\("(\w+)"\)', raw)
    if m:
        tok = m[1]
        if tok in ('boolTrue', 'boolFalse'): return tok == 'boolTrue'
        tok = re.sub(r'^(speed|lifespan|fertility|tolerance|flowers|flowering|territory|effect)', '', tok)
        return norm(chrom, tok)
    m = re.search(r'getAllele\("[\w.]*?\.?(\w+)"\)\)?$', raw)  # AlleleHelper.getAllele("forestry.effectDrunkard")
    if m: return norm(chrom, re.sub(r'^(effect|flowers?)', '', m[1]))
    m = re.match(r'get(?:Flowers|Effect|Allele)\(\w+,"(\w+)"\)$', raw)  # GregTech: getFlowers(EXTRABEES, "book")
    if m: return norm(chrom, re.sub(r'^effect', '', m[1]))
    m = re.search(r'(\w+)\.getUID\(\)\)?$', raw) or re.search(r'\.(\w+)\)?$', raw) or re.search(r'^(\w+)$', raw)
    if not m: raise ValueError('unknown gene value for %s: %s' % (chrom, raw))
    tok = re.sub(r'^effect', '', m[1])
    return norm(chrom, tok)


def norm(chrom, tok):
    if chrom in ('TEMPERATURE_TOLERANCE', 'HUMIDITY_TOLERANCE'):
        m = re.match(r'(?i)(none|both|up|down)_?(\d?)$', tok)
        if not m: raise ValueError('unknown tolerance ' + tok)
        return 'None' if m[1].lower() == 'none' else '%s %s' % (m[1].capitalize(), m[2])
    if chrom == 'FERTILITY':
        t = tok.upper()
        if t not in ('LOW', 'NORMAL', 'HIGH', 'MAXIMUM'): raise ValueError('unknown fertility ' + tok)
        return {'LOW': 1, 'NORMAL': 2, 'HIGH': 3, 'MAXIMUM': 4}[t]
    w = re.sub(r'^Flowers? ', '', words(tok))
    return {'Default': 'Average', 'Norm': 'Normal'}.get(w, w)


# genome[EnumBeeChromosome.CHROM.ordinal()] = VALUE;   (Magic Bees)
MBSET = re.compile(r'genome\[EnumBeeChromosome\.(' + '|'.join(CHROMS) + r')\.ordinal\(\)\]\s*=\s*(.+?);', re.S)


def call_args(s, i):
    """The arguments of the call whose "(" is at s[i], split at top-level commas."""
    depth, cur, out = 0, '', []
    while i < len(s):
        c = s[i]
        if c == '"':
            j = s.index('"', i + 1); cur += s[i:j + 1]; i = j + 1; continue
        if c in '([{':
            depth += 1
            if depth == 1: i += 1; continue
        if c in ')]}':
            depth -= 1
            if depth == 0: out.append(cur.strip()); return out
        if c == ',' and depth == 1: out.append(cur.strip()); cur = ''
        else: cur += c
        i += 1
    raise ValueError('unbalanced call')


def sets(code, rx=None):
    out = {}
    if rx is MBSET:
        for c, v in MBSET.findall(code): out[c] = value(c, v)
        return out
    # AlleleHelper.instance.set(template, [EnumBeeChromosome.]CHROM, VALUE)   (Forestry, Extra Bees, GT)
    for m in re.finditer(r'\.set\(', code):
        a = call_args(code, m.end() - 1)
        if len(a) != 3: continue
        c = re.sub(r'^EnumBeeChromosome\.', '', a[1])
        if c in CHROMS: out[c] = value(c, a[2])
    return out


def constants(code, header):
    """Split an enum body into (NAME, args-and-body) for constants starting like NAME(header..."""
    pos = [(m.start(), m[1]) for m in re.finditer(r'(?m)^ {4}([A-Z][A-Z0-9_]*)\(' + header, code)]
    out = []
    for i, (p, n) in enumerate(pos):
        end = pos[i + 1][0] if i + 1 < len(pos) else len(code)
        out.append((n, code[p:end].lstrip()))
    return out


def default_template(code):
    m = re.search(r'getDefaultTemplate\(\)\s*\{(.*?)return', code, re.S)
    if not m: raise ValueError('no default template')
    return sets(m[1])


def branches(code):
    out = {}
    for n, body in constants(code, r'"'):
        out[n] = sets(body)
    return out


def main():
    src = {k: get(k) for k in FILES}
    out = {}
    # Forestry, Extra Bees and GregTech: default template, then branch, then species
    fr_def, fr_br = default_template(src['fr_branch']), branches(src['fr_branch'])
    eb_br, gt_br = branches(src['eb_branch']), branches(src['gt_branch'])
    gt_def = default_template(src['gt_branch'])
    eb_def = default_template(src['eb_branch']) if 'getDefaultTemplate' in src['eb_branch'] else fr_def
    BR = {'BeeBranchDefinition': (fr_def, fr_br), 'ExtraBeeBranchDefinition': (eb_def, eb_br),
          'GTBranchDefinition': (gt_def, gt_br)}

    def species(code, uid_of):
        for n, body in constants(code, r'(?:\w+BranchDefinition)\.'):
            bm = re.match(r'\w+\((\w+BranchDefinition)\.(\w+)', body)
            base, brs = BR[bm[1]]
            if bm[2] not in brs: raise ValueError('unknown branch %s.%s' % (bm[1], bm[2]))
            g = {**base, **brs[bm[2]], **sets(body)}
            out[uid_of(n, body)] = g

    species(src['fr_species'], lambda n, b: 'forestry.species' + n.lower().capitalize())
    species(src['eb_species'], lambda n, b: 'extrabees.species.' + n.lower())
    species(src['gt_species'], lambda n, b: 'gregtech.bee.species' + n.lower().capitalize())

    # Magic Bees: BeeSpecies.X.registerGenomeTemplate(BeeGenomeManager.getTemplateY()), where
    # templates build on each other (getTemplateY() { genome = getTemplateZ(); ... })
    gm = src['mb_genome']
    methods = {m[1]: m[2] for m in re.finditer(r'static IAllele\[\] (\w+)\(\)\s*\{(.*?)\n    \}', gm, re.S)}
    memo = {}

    def tmpl(name):
        if name in memo: return memo[name]
        body = methods[name]
        base = re.search(r'genome = (?:BeeGenomeManager\.)?(\w+)\(\)', body)
        g = dict(tmpl(base[1])) if base else {}
        g.update(sets(body, MBSET))
        if 'addRainResist(genome)' in body: g['TOLERANT_FLYER'] = True
        memo[name] = g
        return g

    names = {m[1]: m[2] for m in re.finditer(r'(?m)^ {4}([A-Z][A-Z0-9_]*)\("(\w+)"', src['mb_species'])}
    for n, t in re.findall(r'(\w+)\.registerGenomeTemplate\(BeeGenomeManager\.(\w+)\(\)\)', src['mb_species']):
        g = tmpl(t)
        out['magicbees.species' + names[n]] = g

    # short keys, and only the genes that differ from Forestry's default template, to keep the
    # in-game data small: {"def": {...}, "bees": {uid: {...}}}
    base = {SHORT[c]: v for c, v in fr_def.items()}
    compact = {u: {k: v for k, v in ((SHORT[c], v) for c, v in g.items()) if base.get(k) != v} for u, g in sorted(out.items())}
    js = json.dumps({'def': base, 'bees': compact}, separators=(',', ':'), ensure_ascii=False)
    page = open(PAGE, encoding='utf-8').read()
    block = '<script id="beegenes">\n/* Generated by tools/genedata.py: do not edit by hand. */\nglobalThis.BEE_GENES=' + js + ';\n</script>'
    if '<script id="beegenes">' in page:
        page = re.sub(r'<script id="beegenes">.*?</script>', lambda m: block, page, flags=re.S)
    else:
        page = page.replace('<script id="beedata">', block + '\n<script id="beedata">', 1)
    open(PAGE, 'w', encoding='utf-8').write(page)
    print('%d species, %d bytes' % (len(compact), len(js)))


if __name__ == '__main__':
    main()
