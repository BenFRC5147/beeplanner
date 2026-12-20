"""List the Gendustry gene samples and templates in a bee_genes.json from beedump.

usage: python3 -I tools/genes.py [path/to/bee_genes.json]   (default: ~/Downloads/bee_genes.json)

Prints which gene values you hold as samples, grouped by chromosome, then what each
template holds and which chromosomes it is missing.
"""
import collections
import gzip
import json
import os
import struct
import sys

# Forestry bee chromosome numbers, as Gendustry stores them
CHROMOSOMES = [
    "Species", "Speed", "Lifespan", "Fertility", "Temperature tolerance", "Nocturnal",
    "(unused)", "Humidity tolerance", "Tolerant flyer", "Cave dwelling", "Flowers",
    "Flowering", "Territory", "Effect",
]
BEE_CHROMOSOMES = [i for i in range(len(CHROMOSOMES)) if i != 6]


def read_nbt(data):
    """Decode a (possibly gzipped) NBT compound into Python values."""
    if data[:2] == b"\x1f\x8b":
        data = gzip.decompress(data)
    pos = 0

    def take(fmt):
        nonlocal pos
        n = struct.calcsize(fmt)
        v = struct.unpack(">" + fmt, data[pos:pos + n])[0]
        pos += n
        return v

    def string():
        nonlocal pos
        n = take("H")
        v = data[pos:pos + n].decode("utf-8", "replace")
        pos += n
        return v

    def value(t):
        nonlocal pos
        if t == 1: return take("b")
        if t == 2: return take("h")
        if t == 3: return take("i")
        if t == 4: return take("q")
        if t == 5: return take("f")
        if t == 6: return take("d")
        if t == 7:
            n = take("i"); v = data[pos:pos + n]; pos += n; return list(v)
        if t == 8: return string()
        if t == 9:
            k = take("b"); n = take("i"); return [value(k) for _ in range(n)]
        if t == 10:
            out = {}
            while True:
                k = take("b")
                if k == 0: return out
                key = string()
                out[key] = value(k)
        if t == 11:
            n = take("i"); return [take("i") for _ in range(n)]
        raise ValueError(f"unknown NBT tag type {t}")

    t = take("b")
    string()
    return value(t)


def short(allele):
    """'forestry.toleranceBoth5' -> 'toleranceBoth5'; species keep their mod prefix."""
    if "species" in allele:
        return allele.replace("gregtech.bee.", "gt.").replace("magicbees.", "mb.")
    return allele.split(".")[-1]


def load(path):
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)
    samples, templates, unread = collections.defaultdict(collections.Counter), [], 0
    for it in doc.get("items", []):
        if "nbt" not in it:
            unread += 1
            continue
        tag = read_nbt(bytes.fromhex(it["nbt"]))
        if it["kind"] == "sample":
            if tag.get("species") != "rootBees":
                continue
            samples[tag["chromosome"]][tag["allele"]] += it["size"]
        else:
            if tag.get("species") not in (None, "rootBees"):
                continue
            genes = {s["chromosome"]: s["allele"] for s in tag.get("samples", [])}
            templates.append((it, genes))
    return samples, templates, unread


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/Downloads/bee_genes.json")
    samples, templates, unread = load(path)
    print(f"Bee gene samples ({sum(sum(c.values()) for c in samples.values())} in all)")
    for ch in BEE_CHROMOSOMES:
        have = samples.get(ch)
        vals = ", ".join(f"{short(a)}" + (f" x{n}" if n > 1 else "") for a, n in sorted(have.items())) if have else "-"
        print(f"  {CHROMOSOMES[ch]:22} {vals}")
    for i, (it, genes) in enumerate(templates, 1):
        missing = [CHROMOSOMES[c] for c in BEE_CHROMOSOMES if c not in genes]
        print(f"\nTemplate {i} ({len(genes)}/13{', x' + str(it['size']) if it['size'] > 1 else ''}, from {it['from']})")
        for ch in sorted(genes):
            print(f"  {CHROMOSOMES[ch]:22} {short(genes[ch])}")
        if missing:
            print(f"  missing: {', '.join(missing)}")
    if unread:
        print(f"\n{unread} stacks had no NBT and could not be read.")


if __name__ == "__main__":
    main()
