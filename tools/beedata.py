#!/usr/bin/env python3
"""Rebuild the GregTech bee data inside web/index.html (products, default genes, comb outputs).

  python3 tools/beedata.py GT_VERSION GREGTECH_LANG COREMOD_JAR

GT_VERSION     version in the gregtech jar's file name, e.g. 5.09.54.265
GREGTECH_LANG  GregTech.lang from the instance's .minecraft folder (in-game names)
COREMOD_JAR    mods/GTNewHorizonsCoreMod-*.jar (names of the stone dusts and fragments)

The bees are defined in Java code, so this reads GregTech's source at that version from
GitHub. Anything it doesn't recognise stops the run instead of being guessed.
"""
import json, os, re, subprocess, sys, zipfile

RAW = 'https://raw.githubusercontent.com/GTNewHorizons/GT5-Unofficial/%s/src/main/java/gregtech/%s.java'
PAGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'web', 'index.html')
TOL = {'NONE': (0, 0)}
for _n in range(1, 6):
    TOL['UP_%d' % _n] = (0, _n); TOL['DOWN_%d' % _n] = (_n, 0); TOL['BOTH_%d' % _n] = (_n, _n)
VOLTS = ['ULV', 'LV', 'MV', 'HV', 'EV', 'IV', 'LuV', 'ZPM', 'UV', 'UHV']
# items from other mods, by (mod, item, meta) as GregTech's source writes them
ITEMS = {
    ('Forestry', 'beeCombs', 0): 'Honey Comb', ('Forestry', 'beeCombs', 3): 'Stringy Comb',
    ('Forestry', 'beeCombs', 4): 'Frozen Comb', ('Forestry', 'beeCombs', 7): 'Parched Comb',
    ('Forestry', 'beeCombs', 8): 'Mysterious Comb', ('Forestry', 'beeCombs', 15): 'Mossy Comb',
    ('Forestry', 'mulch', 0): 'Mulch', ('Forestry', 'peat', 0): 'Peat',
    ('ExtraBees', 'honeyComb', 9): 'Seedy Comb', ('ExtraBees', 'honeyComb', 12): 'Energetic Comb',
    ('ExtraBees', 'honeyComb', 61): 'Saltpeter Comb',
    ('MagicBees', 'comb', 19): 'Glittering Ordered Comb', ('MagicBees', 'comb', 20): 'Glittering Entropic Comb',
    ('MagicBees', 'miscResources', 3): 'Skull Chip',
    ('BiomesOPlenty', 'mudball', 0): 'Mud Ball', ('CropsNH', 'bottledAlcohol', 8): 'Bottled Alcohol',
    ('PamsHarvestCraft', 'tealeafItem', 0): 'Tea Leaf', ('TinkerConstruct', 'slime.gel', 2): 'Slime',
    ('TinkerConstruct', 'strangeFood', 0): 'Gelatinous Slime',
}
CODE_ITEMS = {
    'GTBees.drop.getStackForType(DropType.ENDERGOO)': 'Ender Goo Drop',
    'GTBees.propolis.getStackForType(PropolisType.Endium)': 'Endium Propolis',
    'GTModHandler.getIC2Item("industrialTnt",1L)': 'Industrial TNT',
    'ItemList.FR_Fertilizer.get(1)': 'Fertilizer', 'ItemList.IC2_Resin.get(1)': 'Sticky Resin',
    'ItemList.IC2_Plantball.get(1)': 'Plantball', 'ItemList.IC2_Energium_Dust.get(1L)': 'Energium Dust',
    'ItemList.Food_Sliced_Cheese.get(1)': 'Sliced Cheese', 'ItemList.Food_Sliced_Cucumber.get(1)': 'Sliced Cucumber',
    'ItemList.Food_Sliced_Onion.get(1)': 'Sliced Onion', 'ItemList.Food_Sliced_Tomato.get(1)': 'Sliced Tomato',
    'newItemStack(Items.clay_ball,1)': 'Clay', 'newItemStack(Items.cooked_beef,1,0)': 'Steak',
    'newItemStack(Items.cooked_porkchop,1,0)': 'Cooked Porkchop', 'newItemStack(Items.slime_ball,1)': 'Slimeball',
    'WerkstoffMaterialPool.EuropiumIIIOxide.get(OrePrefixes.dust,1)': 'Europium III Oxide Dust',
}
PREFIX = {'dust': '%s Dust', 'dustSmall': 'Small Pile of %s Dust', 'dustTiny': 'Tiny Pile of %s Dust', 'gem': '%s'}


def args(s, i):
    """Split the call arguments starting at s[i] (just after the opening bracket)."""
    depth, out, cur = 1, [], ''
    while True:
        c = s[i]
        if c == '"':
            j = s.index('"', i + 1); cur += s[i:j + 1]; i = j + 1; continue
        if c in '({[': depth += 1
        if c in ')}]': depth -= 1
        if depth == 0: out.append(cur); return [x for x in (re.sub(r'\s+', '', y) for y in out) if x]
        if c == ',' and depth == 1: out.append(cur); cur = ''
        else: cur += c
        i += 1


def braces(x):
    return args(x, x.index('{') + 1) if '{' in x else []


def num(x):
    x = re.sub(r'\(int\)', '', x)
    if not re.fullmatch(r'[\d.*()]+', x): sys.exit('not a number: ' + x)
    return eval(x)


def build(get, names, core, version):
    nocom = lambda s: re.sub(r'(?m)//[^\n]*', '', s)
    defs, branches = nocom(get('loaders/misc/GTBeeDefinition')), nocom(get('loaders/misc/GTBranchDefinition'))
    combs, types, mats = nocom(get('common/items/ItemComb')), nocom(get('common/items/CombType')), get('loaders/materials/MaterialsInit')

    load = dict(re.findall(r'Materials\.(\w+) = (load\w+)\(\)', mats))
    body = {m[1]: m[2] for m in re.finditer(r'private static Materials (load\w+)\(\) \{(.*?)\n    \}', mats, re.S)}

    def material(x):
        b = body.get(load.get(x, ''))
        if b is None: sys.exit('unknown material ' + x)
        return re.search(r'setDefaultLocalName\("([^"]+)"', b)[1], 'addOreItems()' in b

    combname = {m[1]: m[2] for m in re.finditer(r'^\s+(\w+)\(\d+,\s*"([^"]+)"', types, re.M)}

    def comb(x):
        k = 'comb.' + combname[x]
        if k not in names: sys.exit('no in-game name for ' + k)
        return names[k]

    def item(x, strict=True):
        x = re.sub(r'\s+', '', x)
        m = re.fullmatch(r'GTBees\.combs\.getStackForType\(CombType\.(\w+)\)', x)
        if m: return comb(m[1])
        if x in CODE_ITEMS: return CODE_ITEMS[x]
        m = re.fullmatch(r'GTModHandler\.getModItem\((\w+)\.ID,"([^"]+)",1L?(?:,(\d+))?\)', x)
        if m:
            k = (m[1], m[2], int(m[3] or 0))
            n = core.get('item.%s.name' % m[2]) if m[1] == 'NewHorizonsCoreMod' else ITEMS.get(k)
            if n: return n
        m = re.fullmatch(r'GTOreDictUnificator\.get\(OrePrefixes\.(\w+),Materials\.(\w+),\d+L?\)', x)
        if m and m[1] in PREFIX: return PREFIX[m[1]] % material(m[2])[0]
        m = re.fullmatch(r'Materials\.(\w+)\.get(Dust|Nuggets)\(\d+\)', x)
        if m: return material(m[1])[0] + (' Dust' if m[2] == 'Dust' else ' Nugget')
        if strict: sys.exit('unknown item ' + x)

    def genes(b):
        out = {}
        for g, v in re.findall(r'set\(\s*\w+,\s*(SPEED|TEMPERATURE_TOLERANCE|HUMIDITY_TOLERANCE),\s*(?:Speed|Tolerance|GTBees)\.(\w+)\)', b): out[g] = v
        return out

    parts = re.split(r'(?m)^    ([A-Z0-9]+)\("', branches)
    branch = {parts[i]: genes(parts[i + 1]) for i in range(1, len(parts), 2)}

    bees, used = {}, set()
    ms = list(re.finditer(r'^    ([A-Z]\w*)\(\s*GTBranchDefinition\.(\w+)', defs, re.M))
    for i, m in enumerate(ms):
        b = defs[m.start():ms[i + 1].start() if i + 1 < len(ms) else defs.index('private final GTBranchDefinition branch')]
        g = {'SPEED': 'SLOWEST', 'TEMPERATURE_TOLERANCE': 'NONE', 'HUMIDITY_TOLERANCE': 'NONE', **branch[m[2]], **genes(b)}
        e = {'t': TOL[g['TEMPERATURE_TOLERANCE']], 'h': TOL[g['HUMIDITY_TOLERANCE']],
             's': re.sub('^speed', '', g['SPEED']).capitalize(), 'p': [], 'q': []}
        for c in re.finditer(r'\.add(Product|Specialty)\(', b):
            a = args(b, c.end())
            n = item(a[0]); used.add(n)
            e['p' if c[1] == 'Product' else 'q'].append([n, round(float(a[1].rstrip('fF')) * 100, 2)])
        if 'JubilanceMegaApiary' in b: e['mega'] = 1
        if not e['q']: del e['q']
        bees['gregtech.bee.species' + m[1].capitalize()] = e

    out, calls = {}, combs[combs.index('public void initCombsRecipes'):combs.index('public void addAutoclaveProcess')]
    special = {'OSMIUM': '1,000 L Acidic Osmium Solution + 1 Osmium Nugget', 'IRIDIUM': '1,000 L Acidic Iridium Solution + 1 Iridium Nugget',
               'PLATINUM': '2,000 L Platinum Concentrate + 1 Platinum Nugget', 'NEUTRONIUM': '576 L Molten Neutronium (4 ingots) + 1 Neutronium Nugget'}
    switch = combs[combs.index('switch (comb)'):]
    if set(re.findall(r'case (\w+) ->', switch[:switch.index('default ->')])) != set(special): sys.exit('special comb recipes changed')
    for c in re.finditer(r'\b(addProcessGT|addFluidExtractorProcess|addCentrifugeTo\w+)\(\s*(?=CombType)', calls):
        a = args(calls, c.end()); k = a[0].split('.')[1]; e = out.setdefault(comb(k), {})
        if c[1] == 'addProcessGT':
            n, ore = material(braces(a[1])[0].split('.')[1])
            if ore: e['r'] = [special.get(k, '4 Purified Crushed %s Ore' % n), a[2].split('.')[1]]
        elif c[1] == 'addFluidExtractorProcess':
            f = re.fullmatch(r'Materials\.(\w+)\.getGas\((\d+)\)', a[1])
            e['f'] = '%s L %s' % ((f[2], f[1]) if f else (re.search(r',(\d+)\)', a[1])[1], 'Unknown Liquid'))
        else:
            o, ch = braces(a[1]), [num(x) / 100 for x in braces(a[2])]
            if c[1].endswith('Material'): o = ['Materials.%s.getDust(1)' % x.split('.')[1] for x in o]
            got = [(item(x, False), p, x) for x, p in zip(o, ch)]
            e['c'] = [[n, round(p, 2)] for n, p, x in got if n]
            if any(n is None and not re.search(r'Wax|"wax"', x) for n, p, x in got): e['more'] = 1
    return {'gt': version, 'bees': bees, 'combs': {k: v for k, v in sorted(out.items()) if v and k in used}}


def main():
    if len(sys.argv) != 4: sys.exit(__doc__)
    version, lang, jar = sys.argv[1:]

    def get(path):
        r = subprocess.run(['curl', '-sfL', RAW % (version, path)], capture_output=True, text=True)
        if r.returncode: sys.exit('could not download %s at %s' % (path, version))
        return r.stdout
    names = dict(re.findall(r'^\s*S:"?([^=\n"]+)"?=(.*)$', open(lang, encoding='utf-8').read(), re.M))
    core = dict(re.findall(r'^([^=\n]+)=(.*)$', zipfile.ZipFile(jar).read('assets/dreamcraft/lang/en_US.lang').decode(), re.M))
    d = build(get, names, core, version)
    js = json.dumps(d, separators=(',', ':'), ensure_ascii=False).replace('"gregtech.bee.species', '\n"gregtech.bee.species').replace('</', '<\\/')
    page = open(PAGE, encoding='utf-8').read()
    new, n = re.subn(r'(<script id="beedata">\n).*?(\n</script>)', lambda m: m[1] + '/* Generated by tools/beedata.py: do not edit by hand. */\nglobalThis.GT_BEES=' + js + ';' + m[2], page, flags=re.S)
    if n != 1: sys.exit('no beedata block in the page')
    open(PAGE, 'w', encoding='utf-8').write(new)
    print('%d bees, %d combs, %d bytes' % (len(d['bees']), len(d['combs']), len(js)))


if __name__ == '__main__': main()
