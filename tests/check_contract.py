"""Validate beedump output against the JSON contract, plus per-scenario expectations.

usage: python3 -I tests/check_contract.py <outRoot>          (mock scenarios)
       python3 -I tests/check_contract.py --files A.json ...  (any real dump)
"""
import json, os, sys

ROLES = {"drone", "princess", "queen"}
errors = []

def err(where, msg):
    errors.append(f"{where}: {msg}")

def check_mutations(doc, where):
    if doc.get("version") != 1: err(where, "version != 1")
    ms = doc.get("mutations")
    if not isinstance(ms, list): return err(where, "mutations is not a list")
    for i, m in enumerate(ms):
        w = f"{where}[{i}]"
        if not {"a", "b", "result", "chance", "conditions"} <= set(m) <= {"a", "b", "result", "chance", "conditions", "aId", "bId", "resultId"}: err(w, f"keys {sorted(m)}")
        for k in ("aId", "bId", "resultId"):
            if k in m and (not isinstance(m[k], str) or not m[k]): err(w, f"{k} not a non-empty string")
        for k in ("a", "b", "result"):
            if not isinstance(m.get(k), str) or not m.get(k): err(w, f"{k} not a non-empty string")
        if not isinstance(m.get("chance"), (int, float)) or isinstance(m.get("chance"), bool): err(w, "chance not a number")
        c = m.get("conditions")
        if not isinstance(c, list) or not all(isinstance(x, str) for x in c): err(w, "conditions not a list of strings")
    sp = doc.get("species")
    if sp is not None:
        if not isinstance(sp, list): err(where, "species is not a list")
        else:
            for i, x in enumerate(sp):
                if not isinstance(x, dict) or not (isinstance(x.get("name"), str) or isinstance(x.get("uid"), str)): err(f"{where}.species[{i}]", f"bad {x!r}")
                elif any(isinstance(v, (dict, list)) for v in x.values()): err(f"{where}.species[{i}]", "nested value")
    return ms

def check_stock(doc, where):
    if doc.get("version") != 1: err(where, "version != 1")
    bs = doc.get("bees")
    if not isinstance(bs, list): return err(where, "bees is not a list")
    for i, b in enumerate(bs):
        w = f"{where}[{i}]"
        if b.get("role") not in ROLES: err(w, f"bad role {b.get('role')!r}")
        if not isinstance(b.get("size"), int) or b["size"] < 1: err(w, "size not a positive int")
        if "label" in b and not isinstance(b["label"], str): err(w, "label not a string")
        if "analyzed" in b and not isinstance(b["analyzed"], bool): err(w, "analyzed not a bool")
        for k in ("active", "inactive"):
            if k in b and not isinstance(b[k], str): err(w, f"{k} not a string")
        if "nbt" in b and (not isinstance(b["nbt"], str) or not b["nbt"] or len(b["nbt"]) % 2 or any(c not in "0123456789abcdef" for c in b["nbt"])): err(w, "nbt not lowercase hex")
        if set(b) - {"role", "label", "size", "analyzed", "active", "inactive", "nbt"}: err(w, f"extra keys {set(b)}")
    return bs

KINDS = {"sample", "template"}

def check_genes(doc, where):
    if doc.get("version") != 1: err(where, "version != 1")
    gs = doc.get("items")
    if not isinstance(gs, list): return err(where, "items is not a list")
    for i, g in enumerate(gs):
        w = f"{where}[{i}]"
        if g.get("kind") not in KINDS: err(w, f"bad kind {g.get('kind')!r}")
        if not isinstance(g.get("size"), int) or g["size"] < 1: err(w, "size not a positive int")
        if "label" in g and not isinstance(g["label"], str): err(w, "label not a string")
        if not isinstance(g.get("from"), str): err(w, "from not a string")
        if "nbt" in g and (not isinstance(g["nbt"], str) or not g["nbt"] or len(g["nbt"]) % 2 or any(c not in "0123456789abcdef" for c in g["nbt"])): err(w, "nbt not lowercase hex")
        if set(g) - {"kind", "label", "size", "nbt", "from"}: err(w, f"extra keys {set(g)}")
    return gs

def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)

# scenario -> (expected mutation count or None=no file, expected stack count or None, stderr substring or "")
EXPECT = {
    "flat": (2, 2, ""), "nested": (2, 2, ""), "nfield": (2, 2, ""), "nested_nfield": (2, 2, ""),
    "map_keyed": (2, 2, ""), "block_named": (2, 2, ""), "name_tables": (1, 1, ""), "conditions": (4, 2, ""),
    "evil_strings": (1, 1, ""), "individual": (2, 4, ""), "me_controller_only": (2, 2, ""),
    "pcall_fail": (None, 1, "getBeeBreedingData() failed"), "nil_data": (None, 2, "returned nothing"),
    "no_components": (None, None, "No component with getBeeBreedingData()"), "big": (1234, 2, ""), "uids": (2, 2, ""), "parents": (5, 2, ""), "nbt_tag": (2, 1, ""),
    "stock_only": (None, 2, ""), "mutations_only": (2, None, ""),
    "genes": (2, 1, ""), "genes_only": (None, None, ""), "genes_no_nbt": (None, None, "allowItemStackNBTTags"),
}

# scenario -> expected gene stacks (None = no genes file); unlisted scenarios expect an empty file
GENES = {"genes": 4, "genes_only": 4, "genes_no_nbt": 1, "stock_only": None, "mutations_only": None, "no_components": 0}

def scenario_checks(name, d, ms, bs):
    if name == "name_tables":
        m = ms[0]
        if (m["a"], m["b"], m["result"]) != ("Forest", "Meadows", "forestry.speciesCommon"): err(name, f"names {m}")
        b = bs[0]
        if (b.get("active"), b.get("inactive"), b.get("analyzed")) != ("Forest", "Meadows", True): err(name, f"individual {b}")
    if name == "uids":
        ids = sorted((m["result"], m.get("resultId"), m.get("aId")) for m in ms)
        if ids != [("Diamond", "extrabees.species.diamond", "forestry.speciesCultivated"), ("Diamond", "gregtech.bee.speciesDiamond", "gregtech.bee.speciesCertus")]: err(name, f"ids {ids}")
        sp = load(os.path.join(d, "bee_mutations.json")).get("species") or []
        if sorted(x.get("uid") for x in sp) != ["extrabees.species.diamond", "gregtech.bee.speciesDiamond"] or sp[0].get("temperature") is None or "nested" in sp[0]: err(name, f"species {sp}")
    if name == "parents":
        got = sorted((m["a"], m.get("aId"), m["b"], m["result"], m.get("resultId"), m["chance"]) for m in ms)
        want = sorted([
            ("Cultivated", "forestry.speciesCultivated", "Lapis", "Diamond", "extrabees.species.diamond", 5),
            ("Certus", "gregtech.bee.speciesCertus", "Coal", "Diamond", "gregtech.bee.speciesDiamond", 3),
            ("Diamond", "gregtech.bee.speciesDiamond", "Ruby", "Red Garnet", "gregtech.bee.speciesRedGarnet", 4),
            ("A", None, "B", "Secret", None, 1),      # not in listAllSpecies: by name
            ("C", None, "D", "Broken", None, 2),      # getBeeParents failed: by name
        ])
        if got != want: err(name, f"mutations {got}")
        # species only seen as parents are listed too, once each, with their climate
        sp = load(os.path.join(d, "bee_mutations.json")).get("species") or []
        uids = [x.get("uid") for x in sp]
        if len(uids) != len(set(uids)): err(name, f"species listed twice {uids}")
        for u in ("forestry.speciesCultivated", "extrabees.species.lapis", "gregtech.bee.speciesCertus", "gregtech.bee.speciesCoal"):
            x = [s for s in sp if s.get("uid") == u]
            if not x or x[0].get("temperature") != "Normal" or x[0].get("humidity") != "Normal": err(name, f"parent {u} {x}")
        gt = [m for m in ms if m.get("resultId") == "gregtech.bee.speciesDiamond"][0]
        if gt["conditions"] != ["Requires Block of Diamond as a foundation."] or gt.get("bId") != "gregtech.bee.speciesCoal": err(name, f"gt diamond {gt}")
    if name == "nbt_tag":
        if bs[0].get("nbt") != "1f8b080000ff000a2278": err(name, f"nbt hex {bs[0]}")
    if name == "conditions":
        by = {m["result"]: m for m in ms}
        if by["StrCond"]["conditions"] != ["Requires a Nether biome."]: err(name, "string condition not wrapped")
        if by["NCond"]["conditions"] != ["Temperature between Hot and Hellish.", "Time: night"]: err(name, "n-array conditions")
        if by["NoCond"]["conditions"] != []: err(name, "nil conditions not []")
        if by["Fraction"]["chance"] != 0.15: err(name, "fraction chance changed")
    if name == "evil_strings":
        m = ms[0]
        if m["a"] != 'Quo"te' or m["b"] != "Back\\slash" or m["result"] != "Ctl\x01\x02\x7f\r\n\tX": err(name, f"round-trip {m}")
        if m["conditions"] != ["\x00nul", "§6Gold"]: err(name, f"conditions round-trip {m['conditions']}")
    if name == "individual":
        roles = sorted(b["role"] for b in bs)
        if roles != ["drone", "drone", "princess", "queen"]: err(name, f"roles {roles}")
        hy = [b for b in bs if b.get("active") == "Common"]
        if not hy or hy[0].get("inactive") != "Meadows": err(name, "hybrid lost")
        pr = [b for b in bs if b["role"] == "princess"][0]
        if pr.get("analyzed") is not False or "active" in pr: err(name, f"unanalyzed princess {pr}")
    if name in ("genes", "genes_only"):
        gs = load(os.path.join(d, "bee_genes.json"))["items"]
        got = sorted(((g["kind"], g["size"], g.get("nbt"), g["from"]) for g in gs), key=repr)
        want = sorted([
            ("sample", 2, "1f8b0800", "me"), ("template", 1, None, "me"),
            ("sample", 1, "0102", "transposer:transpos:2"), ("template", 1, "ff", "transposer:transpos:2"),
        ], key=repr)
        if got != want: err(name, f"genes {got}")
    if name == "big":
        if int(open(os.path.join(d, "sleeps.txt")).read()) < 12: err(name, "no os.sleep(0) yields")

def run_scenarios(root):
    names = sorted(os.listdir(root))
    missing = set(EXPECT) - set(names)
    if missing: err(root, f"missing scenarios {sorted(missing)}")
    for name in names:
        d = os.path.join(root, name)
        if name not in EXPECT: err(name, "no expectation"); continue
        em, eb, es = EXPECT[name]
        mp, sp = os.path.join(d, "bee_mutations.json"), os.path.join(d, "bee_stock.json")
        ms = bs = None
        if em is None:
            if os.path.exists(mp): err(name, "mutation file should not exist")
        else:
            ms = check_mutations(load(mp), f"{name}/mutations")
            if ms is not None and len(ms) != em: err(name, f"{len(ms)} mutations, expected {em}")
        if eb is None:
            if os.path.exists(sp): err(name, "stock file should not exist")
        else:
            bs = check_stock(load(sp), f"{name}/stock")
            if bs is not None and len(bs) != eb: err(name, f"{len(bs)} stacks, expected {eb}")
        stderr = open(os.path.join(d, "stderr.txt"), encoding="utf-8").read()
        if es and es not in stderr: err(name, f"stderr lacks {es!r}: {stderr!r}")
        if not es and stderr: err(name, f"unexpected stderr {stderr!r}")
        gp = os.path.join(d, "bee_genes.json")
        eg = GENES.get(name, 0)
        if eg is None:
            if os.path.exists(gp): err(name, "genes file should not exist")
        else:
            gs = check_genes(load(gp), f"{name}/genes")
            if gs is not None and len(gs) != eg: err(name, f"{len(gs)} gene stacks, expected {eg}")
        if not errors: scenario_checks(name, d, ms, bs)
    return len(names)

if __name__ == "__main__":
    if sys.argv[1:2] == ["--files"]:
        for p in sys.argv[2:]:
            doc = load(p)
            if "items" in doc:
                gs = check_genes(doc, p) or []
                print(f"{p}: {len(gs)} gene sample/template stacks")
            elif "mutations" in doc:
                ms = check_mutations(doc, p) or []
                print(f"{p}: {len(ms)} mutations, {len({m['result'] for m in ms})} distinct results")
            else:
                bs = check_stock(doc, p) or []
                print(f"{p}: {len(bs)} stacks")
    else:
        n = run_scenarios(sys.argv[1])
        print(f"checked {n} scenarios")
    for e in errors: print("FAIL", e)
    sys.exit(1 if errors else 0)
