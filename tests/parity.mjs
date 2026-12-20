// Lua engine vs web page: plans the same targets with both on a real beedump and checks the
// routes match step for step.
// usage: node tests/parity.mjs [bee_mutations.json] [bee_stock.json] [lua]
// Defaults: tests/fixtures/real_*.json, .lua53/bin/lua
import fs from "node:fs";
import vm from "node:vm";
import { execFileSync } from "node:child_process";

const root = new URL("..", import.meta.url).pathname;
const mutFile = process.argv[2] || root + "tests/fixtures/real_mutations.json";
const stockFile = process.argv[3] || root + "tests/fixtures/real_stock.json";
const lua = process.argv[4] || root + ".lua53/bin/lua";

const html = fs.readFileSync(root + "web/index.html", "utf8");
for (const id of ["beedata", "biomes", "core"])
  vm.runInThisContext(html.match(new RegExp(`<script id="${id}">([\\s\\S]*?)</script>`))[1], { filename: "web/index.html#" + id });
const C = globalThis.BeeCore;

const mj = JSON.parse(fs.readFileSync(mutFile, "utf8"));
const sj = JSON.parse(fs.readFileSync(stockFile, "utf8"));
const M = C.normMutations(mj.mutations);
const ids = C.speciesKeys(M);
let bees = C.orientBees(await C.decodeBees(sj.bees), ids);
const stock = C.normStock(bees, ids);
const CL = C.speciesClimate(mj.species, ids), TOL = C.princessTol(bees, ids), FERTS = C.princessFert(bees, ids);
const DTOL = C.speciesTol(C.speciesInfo(ids));
const my = C.resolveStock(stock, C.variants(M), {}).stock;
const opts = (o = {}) => ({ mult: 1e9, mode: "ignore", met: new Set(), hiveCost: C.HIVE, princess: C.princesses(my, {}),
  princessCount: C.princessCounts(my, {}), droneCount: C.droneCounts(my, {}), fert: FERTS, hybrid: C.hybridSets(my),
  climate: CL, tol: TOL, defTol: DTOL, ...o });
const own = C.owned(my, {});

// targets: every species bred by some mutation that isn't held, plus a few multi-target sets
const results = [...new Set(M.map((m) => m.r))].filter((r) => !own.has(r)).sort();
const cases = results.map((t) => ({ targets: [t] }));
const pick = (n, k) => results.filter((_, i) => i % k === n).slice(0, 4);
for (let i = 0; i < 6; i++) cases.push({ targets: pick(i, 37) });
cases.push({ targets: results.slice(0, 3), o: { mode: "penalty" } });
cases.push({ targets: results.slice(10, 12), o: { mode: "exclude", mult: 1 } });

const sum = (p) => [
  ...p.steps.map((m) => [m.a, m.b, m.r, "q=" + m.queen, m.extra ? "x=" + m.extra : "", m.swapped ? "s=" + m.swapped : "",
    m.fresh ? "f" : "", m.short ? "short" : "", m.multiply ? `mul=${m.multiply.cycles}/${m.multiply.gain}/${m.multiply.need}/${m.multiply.have}` : "",
    m.droneShort ? `ds=${m.droneShort.have}/${m.droneShort.need}/${m.droneShort.later}` : ""].join("|")),
  "hives=" + p.hives.join(","), "miss=" + p.miss.join(","), "cost=" + p.cost.toFixed(4)].join("\n");

// ---- write the same inputs as a Lua file
const L = (v) => {
  if (v === null || v === undefined) return "nil";
  if (v === Infinity) return "math.huge";
  if (typeof v === "string") return JSON.stringify(v).replace(/\\u0001/g, "\\1");
  if (typeof v === "number" || typeof v === "boolean") return String(v);
  if (v instanceof Set) return "{" + [...v].map(L).join(",") + "}";
  if (v instanceof Map) return "{" + [...v].map(([k, x]) => `{${L(k)},${L(x)}}`).join(",") + "}";
  if (Array.isArray(v)) return "{" + v.map(L).join(",") + "}";
  return "{" + Object.entries(v).map(([k, x]) => `[${L(k)}]=${L(x)}`).join(",") + "}";
};
const lines = ["return {", " M=" + L(M) + ",", " own=" + L(own) + ",", " cases={"];
const want = [];
for (const c of cases) {
  const o = opts(c.o);
  const p = C.plan(M, own, c.targets, o);
  want.push(sum(p));
  lines.push("  {targets=" + L(c.targets) + ", o={mult=" + o.mult + ",mode=" + L(o.mode) + ",hiveCost=" + o.hiveCost +
    ",princess=" + L(o.princess) + ",princessCount=" + L(o.princessCount) + ",droneCount=" + L(o.droneCount) +
    ",fert=" + L(Object.fromEntries(o.fert)) + ",hybrid={p=" + L([...o.hybrid.p]) + ",d=" + L([...o.hybrid.d]) + "}" +
    ",climate=" + L(Object.fromEntries(o.climate)) + ",tol=" + L(Object.fromEntries(o.tol)) + ",defTol=" + L(Object.fromEntries(o.defTol)) + "}},");
}
lines.push(" }", "}");
fs.mkdirSync(root + "tests/out", { recursive: true });
fs.writeFileSync(root + "tests/out/parity_in.lua", lines.join("\n"));

const t0 = Date.now();
const got = execFileSync(lua, [root + "tests/lua/run_parity.lua", root + "tests/out/parity_in.lua"], { cwd: root, maxBuffer: 1 << 26 })
  .toString().split("\n====\n");
const luaMs = Date.now() - t0;
let bad = 0;
cases.forEach((c, i) => {
  if ((got[i] || "").trim() !== want[i].trim()) {
    bad++;
    if (bad <= 3) console.log(`MISMATCH ${c.targets.join(", ")}\n--- js\n${want[i]}\n--- lua\n${got[i]}\n`);
  }
});
console.log(`parity: ${cases.length - bad}/${cases.length} plans match (${M.length} mutations, ${own.size} species held; Lua took ${luaMs} ms)`);
process.exit(bad ? 1 : 0);
