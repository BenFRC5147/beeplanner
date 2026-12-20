// Planner tests. Loads the <script id="core"> block straight out of web/index.html.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const html = fs.readFileSync(new URL('../web/index.html', import.meta.url), 'utf8');
const src = html.match(/<script id="core">([\s\S]*?)<\/script>/)[1];
vm.runInThisContext(html.match(/<script id="beedata">([\s\S]*?)<\/script>/)[1], { filename: "web/index.html#beedata" });
vm.runInThisContext(html.match(/<script id="biomes">([\s\S]*?)<\/script>/)[1], { filename: "web/index.html#biomes" });
vm.runInThisContext(src, { filename: "web/index.html#core" });
const C = globalThis.BeeCore;

const mk = rows => C.normMutations(rows.map(([a, b, result, chance, conditions]) => ({ a, b, result, chance, conditions: conditions || [] })));
const own = (...s) => new Set(s);
const rs = steps => steps.map(m => `${m.a}+${m.b}=${m.r}`);

// the sample graph shipped in the page
const SAMPLE = mk([["Forest","Meadows","Common",15],["Common","Forest","Cultivated",12],["Common","Meadows","Cultivated",12],["Common","Cultivated","Noble",10],["Noble","Cultivated","Majestic",8],["Noble","Majestic","Imperial",8],["Common","Cultivated","Diligent",10],["Diligent","Cultivated","Unweary",8],["Diligent","Unweary","Industrious",8],["Steadfast","Valiant","Heroic",6,["Is restricted to Forest-like biomes."]]]);

test('sample graph: Imperial + Industrious route', () => {
  const p = C.plan(SAMPLE, own('Forest', 'Meadows'), ['Imperial', 'Industrious']);
  assert.deepEqual(p.miss, []);
  const made = p.steps.map(m => m.r);
  assert.deepEqual([...new Set(made)].sort(), ['Common', 'Cultivated', 'Diligent', 'Imperial', 'Industrious', 'Majestic', 'Noble', 'Unweary'].sort());
  // Common's princess becomes Cultivated in step 2, and Diligent needs a Common princess too:
  // Common is bred a second time, from the Meadows princess (Forest's went into the first one)
  const again = p.steps.filter(m => m.extra);
  assert.deepEqual(again.map(m => [m.r, m.queen, m.extra]), [['Common', 'Meadows', 'Common']]);
  assert.equal(made.length, new Set(made).size + 1, 'only that one step twice');
  // parents always made before children
  const have = new Set(['Forest', 'Meadows']);
  for (const m of p.steps) { assert.ok(have.has(m.a) && have.has(m.b), `${m.r} before its parents`); have.add(m.r); }
  // Common and Cultivated are shared by both targets: paid once
  assert.equal(p.cost, C.total(p.steps));
});

test('target already owned needs no steps', () => {
  const p = C.plan(SAMPLE, own('Forest', 'Meadows', 'Imperial'), ['Imperial']);
  assert.deepEqual(p.steps, []); assert.deepEqual(p.miss, []);
});

test('unreachable target and wild-only target are reported', () => {
  // Steadfast and Valiant only come from hives; with hives ruled out, Heroic is unreachable
  const p = C.plan(SAMPLE, own('Forest', 'Meadows'), ['Heroic', 'Nonexistent'], { hiveCost: Infinity });
  assert.deepEqual(p.steps, []);
  assert.deepEqual([...p.miss].sort(), ['Heroic', 'Nonexistent']);
  // with hives allowed, Heroic comes from hive princesses of its parents
  const q = C.plan(SAMPLE, own('Forest', 'Meadows'), ['Heroic']);
  assert.deepEqual(rs(q.steps), ['Steadfast+Valiant=Heroic']);
  assert.deepEqual(q.hives.length, 2, 'one hive for the princess, one for the other parent\'s drones');
});

test('self-mutation a == b', () => {
  const M = mk([["Forest", "Forest", "Woody", 20]]);
  const p = C.plan(M, own('Forest'), ['Woody']);
  assert.deepEqual(rs(p.steps), ['Forest+Forest=Woody']);
  assert.equal(p.cost, 5);
});

test('zero-chance mutations are never used', () => {
  const M = mk([["A", "B", "X", 0], ["A", "B", "Y", 5]]);
  const p = C.plan(M, own('A', 'B'), ['X', 'Y']);
  assert.deepEqual(rs(p.steps), ['A+B=Y']);
  assert.deepEqual(p.miss, ['X']);
});

test('multiplier caps effective chance at 100%', () => {
  const m = mk([["A", "B", "X", 40]])[0];
  assert.equal(C.eff(m, 3), 100);
  assert.equal(C.att(m, { mult: 3 }), 1);
  assert.equal(C.att(m, { mult: 2 }), 100 / 80);
});

test('fraction chances (0..1) are scaled to percent', () => {
  const M = C.normMutations([{ allele1: 'A', allele2: 'B', result: 'X', chance: 0.15, specialConditions: 'Nether only' }]);
  assert.equal(M[0].c, 15);
  assert.deepEqual(M[0].cond, ['Nether only']);
});

test('avoid-conditions changes which route is picked', () => {
  const M = mk([["A", "B", "X", 50, ["Requires Nether biome."]], ["A", "B", "X", 10]]);
  assert.equal(C.plan(M, own('A', 'B'), ['X']).steps[0].c, 50);
  const p = C.plan(M, own('A', 'B'), ['X'], { avoid: true });
  assert.equal(p.steps[0].c, 10);
  assert.deepEqual(p.steps[0].cond, []);
});

test('shared ancestor is paid for once (backlog #1)', () => {
  // X is expensive (50 attempts) but both parents of route 1 reuse it.
  // Route 1: X(50) -> A(1), B(1) -> T(1) = 53 real attempts.
  //   The old cost(a)+cost(b) sum scored it 51+51+1 = 103 and lost to
  // Route 2: Y(80) -> T(1) = 81.
  const M = mk([
    ["P", "Q", "X", 2], ["X", "P", "A", 100], ["X", "Q", "B", 100], ["A", "B", "T", 100],
    ["P", "Q", "Y", 1.25], ["P", "Y", "T", 100],
  ]);
  const p = C.plan(M, own('P', 'Q'), ['T']);
  assert.deepEqual(rs(p.steps), ['P+Q=X', 'X+P=A', 'X+Q=B', 'A+B=T']);
  assert.equal(p.cost, 53);
});

test('multiple targets: later targets reuse earlier routes for free', () => {
  // T1 needs X (50). T2 can come from X (1) or from Z (30): with X already bred, X wins.
  const M = mk([["P", "Q", "X", 2], ["X", "P", "T1", 100], ["X", "Q", "T2", 100], ["P", "Q", "Z", 100 / 30], ["Z", "P", "T2", 100]]);
  const p = C.plan(M, own('P', 'Q'), ['T1', 'T2']);
  assert.deepEqual(rs(p.steps), ['P+Q=X', 'X+P=T1', 'X+Q=T2']);
  assert.equal(p.cost, 52);
});

test('stock: labels, roles, hybrids, both-sexes filter', () => {
  const s = C.normStock([
    { role: 'drone', label: 'Forest Drone', size: 8 },
    { label: 'Meadows Princess', size: 1 },
    { role: 'drone', label: 'Drone', size: 2, active: 'Common', inactive: 'Meadows' },
    { role: 'queen', label: 'Cultivated Queen', size: 1, active: 'Cultivated', inactive: 'Cultivated' },
  ]);
  assert.deepEqual(s.Forest, { princess: 0, drone: 8, queen: 0, hybrid: 0, hp: 0, hd: 0, mix: [] });
  assert.deepEqual([s.Common.hd, s.Common.mix], [2, ['Meadows']]);
  assert.equal(s.Meadows.princess, 1);
  assert.equal(s.Common.hybrid, 2);
  assert.deepEqual([...C.owned(s)].sort(), ['Common', 'Cultivated', 'Forest', 'Meadows']);
  assert.deepEqual([...C.owned(s, { both: true })], []);
  assert.deepEqual([...C.owned(s, { drop: ['Forest'], add: ['Imperial'] })].sort(), ['Common', 'Cultivated', 'Imperial', 'Meadows']);
});

test('raw getBeeBreedingData field names are accepted', () => {
  const M = C.normMutations([{ allele1: 'Forest', allele2: 'Meadows', result: 'Common', chance: 15, specialConditions: { 1: 'a', 2: 'b' } }]);
  assert.deepEqual({ ...M[0], cond: [...M[0].cond] }, { a: 'Forest', b: 'Meadows', r: 'Common', c: 15, cond: ['a', 'b'] });
});

test('scales to a GTNH-sized table', () => {
  // ~1500 mutations over 400 species, layered so routes are deep
  const rows = []; let seed = 7; const rnd = n => (seed = (seed * 1103515245 + 12345) % 2147483648) % n;
  for (let i = 20; i < 400; i++) for (let k = 0; k < 4; k++) rows.push([`S${rnd(i)}`, `S${rnd(i)}`, `S${i}`, 1 + rnd(30)]);
  const M = mk(rows);
  const t0 = performance.now();
  const p = C.plan(M, new Set(Array.from({ length: 20 }, (_, i) => `S${i}`)), ['S399', 'S350', 'S300', 'S250']);
  const ms = performance.now() - t0;
  assert.deepEqual(p.miss, []);
  assert.ok(ms < 1500, `took ${ms.toFixed(0)} ms`);
});

// Real GTNH 2.9 dump (tests/fixtures/real_*.json); skipped when the files aren't there.
const realM = new URL('./fixtures/real_mutations.json', import.meta.url);
const realS = new URL('./fixtures/real_stock.json', import.meta.url);
const hasReal = fs.existsSync(realM) && fs.existsSync(realS);
test('real dump: names match and deep routes plan quickly', { skip: !hasReal && 'no real fixtures' }, () => {
  const M = C.normMutations(JSON.parse(fs.readFileSync(realM, 'utf8')).mutations);
  const stock = C.normStock(JSON.parse(fs.readFileSync(realS, 'utf8')).bees);
  assert.ok(M.length > 400, `${M.length} mutations`);
  const all = new Set(); M.forEach(m => { all.add(m.a); all.add(m.b); all.add(m.r); });
  const V = C.variants(M);
  assert.deepEqual(Object.keys(stock).filter(s => !all.has(s) && !V.has(s)), [], 'every stock name is a known species or a shared name');
  // the real dump has species ids: Diamond, Certus, Lapis... are split by mod
  for (const n of ['Diamond', 'Certus', 'Lapis', 'Ruby', 'Fluix']) assert.equal(V.get(n)?.length, 2, `${n} split in two`);
  assert.ok(M.some(m => m.r === 'Diamond (GT)' && m.a === 'Certus (GT)'), 'GT Diamond comes from GT Certus');
  // AE2 labels can't say which Diamond: count shared names only once chosen
  const { stock: S, open } = C.resolveStock(stock, V, { Diamond: 'Diamond (GT)' });
  assert.ok(open.includes('Lapis') && !open.includes('Diamond') && S['Diamond (GT)'].princess > 0);
  const own = C.owned(S);
  const { cost } = C.solve(M, own);
  const hard = [...new Set(M.map(m => m.r))].filter(s => cost.has(s) && !own.has(s)).sort((a, b) => cost.get(b) - cost.get(a)).slice(0, 6);
  const t0 = performance.now();
  const p = C.plan(M, own, hard, { princess: C.princesses(S) });
  const ms = performance.now() - t0;
  assert.deepEqual(p.miss, []);
  const have = new Set([...own, ...p.hives]), prin = new Set([...C.princesses(S), ...p.hives]);
  for (const m of p.steps) {
    assert.ok(have.has(m.a) && have.has(m.b), `${m.r} planned before its parents`);
    assert.ok(prin.has(m.queen) && (m.queen === m.a || m.queen === m.b), `${m.r}: princess side ${m.queen} not held`);
    have.add(m.r); prin.add(m.r);
  }
  assert.ok(ms < 1500, `6 hardest targets took ${ms.toFixed(0)} ms`);
});

test('conditions: credits and colour codes are dropped', () => {
  const raw = ['Occurs between February 29 and February 29.', 'During the day.', 'Inspired by ',
    '[§4§lR§c§lu§r, boubou_19§r, Alastors_Game§r, ', ' kuba6000§r, Alrightsc§r, ', ' DreamMasterXXL§r, Colen§r]', '§6Requires Icy temperature.'];
  assert.deepEqual(C.normConds(raw), ['Occurs between February 29 and February 29.', 'During the day.', 'Requires Icy temperature.']);
  assert.deepEqual(C.normConds('Nether only'), ['Nether only']);
  assert.deepEqual(C.normConds(null), []);
});

test('conditions: classified by kind, with short labels', () => {
  const k = {
    'Requires Block of Platinum as a foundation.': 'foundation', 'Requires ic2.blockMetalTin as a foundation.': 'foundation',
    'Required Dimension End': 'dimension', 'Occurs within a nether biome.': 'biome', 'Required Biome Magical Forest': 'biome',
    'Occurs within biomes like: [ocean, hot]': 'biome', 'Requires Icy temperature.': 'temperature',
    'Requires temperature between Hot and Hellish.': 'temperature', 'Requires Arid humidity.': 'humidity',
    'During the night.': 'time', 'During the New Moon': 'time', 'Occurs between December 21 and December 27.': 'time',
    'Occurs between the Waxing Half and Waning Half': 'time', 'Needs a running GT Machine below to breed': 'machine',
    'Better success during the Full Moon.': 'bonus', 'Something new': 'other',
  };
  for (const [c, kind] of Object.entries(k)) assert.equal(C.condKind(c), kind, c);
  assert.equal(C.condLabel('Requires Block of Platinum as a foundation.'), 'Block of Platinum');
  assert.equal(C.condLabel('Required Dimension End'), 'End');
  assert.equal(C.isReq('Better success during the Full Moon.'), false);
});

test('conditions: ignore / penalty / exclude, and marking met', () => {
  const [m] = mk([['A', 'B', 'X', 20, ['Requires Icy temperature.', 'Required Dimension End', 'Better success during the Full Moon.']]]);
  const met = new Set(['Required Dimension End']);
  assert.equal(C.att(m), 5);
  assert.equal(C.att(m, { mode: 'penalty' }), 5 + 2 * C.PENALTY, 'bonus line is not a requirement');
  assert.equal(C.att(m, { mode: 'penalty', met }), 5 + C.PENALTY);
  assert.equal(C.att(m, { mode: 'exclude', met }), Infinity);
  assert.equal(C.att(m, { mode: 'exclude', met: new Set([...met, 'Requires Icy temperature.']) }), 5);
  assert.deepEqual(C.unmet(m, met), ['Requires Icy temperature.']);
});

test('conditions: marking a foundation met switches the route back', () => {
  const M = mk([['P', 'Q', 'Pt', 50, ['Requires Block of Platinum as a foundation.']], ['P', 'Q', 'Y', 10], ['Y', 'P', 'Pt', 10]]);
  const go = o => rs(C.plan(M, own('P', 'Q'), ['Pt'], o).steps);
  assert.deepEqual(go({}), ['P+Q=Pt']);
  assert.deepEqual(go({ mode: 'exclude' }), ['P+Q=Y', 'Y+P=Pt']);
  assert.deepEqual(go({ mode: 'penalty' }), ['P+Q=Y', 'Y+P=Pt'], '2+50 > 10+10');
  assert.deepEqual(go({ mode: 'exclude', met: new Set(['Requires Block of Platinum as a foundation.']) }), ['P+Q=Pt']);
  const p = C.plan(mk([['P', 'Q', 'Z', 50, ['Required Dimension End']]]), own('P', 'Q'), ['Z'], { mode: 'exclude' });
  assert.deepEqual(p.miss, ['Z']);
});

test('real dump: every condition gets a kind', { skip: !hasReal && 'no real fixtures' }, () => {
  const M = C.normMutations(JSON.parse(fs.readFileSync(realM, 'utf8')).mutations);
  const idx = C.condIndex(M);
  assert.ok(idx.size > 200);
  assert.deepEqual([...idx.values()].filter(e => e.kind === 'other').map(e => e.c), []);
  assert.deepEqual([...idx.keys()].filter(c => /§|Inspired by/.test(c)), []);
});

// ---- princesses: a cross needs a princess of one parent and drones of the other ----
test('princess: two drone-only parents are never crossed', () => {
  // A and B are bred species (not hive species), you hold only their drones, and the
  // mutations that make them need Z, which you can't get: so X is unreachable
  const M = mk([['A', 'B', 'X', 50], ['Z', 'Z', 'A', 10], ['Z', 'Z', 'B', 10], ['A', 'A', 'Z', 10]]);
  const p = C.plan(M, own('A', 'B'), ['X'], { princess: new Set() });
  assert.deepEqual(p.steps, []);
  assert.deepEqual(p.miss, ['X']);
});

test('princess: the parent you hold a princess of is the princess side', () => {
  const M = mk([['A', 'B', 'X', 50]]);
  const p = C.plan(M, own('A', 'B'), ['X'], { princess: new Set(['B']) });
  assert.deepEqual(rs(p.steps), ['A+B=X']);
  assert.equal(p.steps[0].queen, 'B');
  assert.deepEqual(p.hives, []);
});

test('princess: re-breed a drone-only parent to get its princess', () => {
  // you hold A and B as drones only; A can be bred from P x Q, and you have a P princess
  const M = mk([['A', 'B', 'X', 50], ['P', 'Q', 'A', 20], ['Z', 'Z', 'B', 10], ['B', 'B', 'Z', 10]]);
  const p = C.plan(M, own('A', 'B', 'P', 'Q'), ['X'], { princess: new Set(['P']) });
  assert.deepEqual(rs(p.steps), ['P+Q=A', 'A+B=X']);
  assert.deepEqual(p.steps.map(m => m.queen), ['P', 'A']);
  assert.deepEqual(p.hives, []);
});

test('princess: fall back to a hive princess', () => {
  // A and B only come from hives, you hold drones of both
  const M = mk([['A', 'B', 'X', 50]]);
  const p = C.plan(M, own('A', 'B'), ['X'], { princess: new Set() });
  assert.deepEqual(rs(p.steps), ['A+B=X']);
  assert.equal(p.hives.length, 1);
  assert.equal(p.steps[0].queen, p.hives[0]);
  assert.equal(p.cost, 2 + C.HIVE);
  // a cheap enough re-breed beats the hive
  const M2 = mk([['A', 'B', 'X', 50], ['P', 'P', 'A', 50]]);
  const q = C.plan(M2, own('A', 'B', 'P'), ['X'], { princess: new Set(['P']) });
  assert.deepEqual(rs(q.steps), ['P+P=A', 'A+B=X']);
  assert.deepEqual(q.hives, []);
  // hive cost is configurable
  const r = C.plan(M2, own('A', 'B', 'P'), ['X'], { princess: new Set(['P']), hiveCost: 1 });
  assert.equal(r.hives.length, 1);
});

test('princess: a bred species gives its princess to later steps', () => {
  const M = mk([['P', 'Q', 'A', 50], ['A', 'Q', 'X', 50]]);
  const p = C.plan(M, own('P', 'Q'), ['X'], { princess: new Set(['P']) });
  assert.deepEqual(p.steps.map(m => m.queen), ['P', 'A']);
});

test('real dump: Naquadah no longer crosses two drone-only parents', { skip: !hasReal && 'no real fixtures' }, () => {
  const M = C.normMutations(JSON.parse(fs.readFileSync(realM, 'utf8')).mutations);
  const stock = C.normStock(JSON.parse(fs.readFileSync(realS, 'utf8')).bees);
  const prin = C.princesses(stock);
  const p = C.plan(M, C.owned(stock), ['Naquadah'], { princess: prin });
  assert.deepEqual(p.miss, []);
  const held = new Set([...prin, ...p.hives]);
  for (const m of p.steps) { assert.ok(held.has(m.queen), `${m.a} x ${m.b}: no princess for ${m.queen}`); held.add(m.r); }
});

// Two mods register species with the same display name. beedump writes Forestry UIDs when OC gives them.
const DUP = [
  { a: 'Cultivated', b: 'Lapis', result: 'Diamond', aId: 'forestry.speciesCultivated', bId: 'gregtech.bee.speciesLapis', resultId: 'extrabees.species.diamond', chance: 5, conditions: [] },
  { a: 'Certus', b: 'Coal', result: 'Diamond', aId: 'gregtech.bee.speciesCertus', bId: 'gregtech.bee.speciesCoal', resultId: 'gregtech.bee.speciesDiamond', chance: 3, conditions: ['Requires Block of Diamond as a foundation.'] },
  { a: 'Diamond', b: 'Ruby', result: 'Red Garnet', aId: 'gregtech.bee.speciesDiamond', bId: 'gregtech.bee.speciesRuby', resultId: 'gregtech.bee.speciesRedGarnet', chance: 4, conditions: [] },
];

test('shared names: species with different UIDs are split and labelled by mod', () => {
  const M = C.normMutations(DUP);
  assert.deepEqual(M.map(m => m.r), ['Diamond (Extra Bees)', 'Diamond (GT)', 'Red Garnet']);
  assert.equal(M[2].a, 'Diamond (GT)', 'parent uses the same label');
  assert.equal(M[2].b, 'Ruby', 'unique names stay plain');
  assert.deepEqual([...C.variants(M)], [['Diamond', ['Diamond (Extra Bees)', 'Diamond (GT)']]]);
  // the GT Diamond is the only parent of Red Garnet: the cheap Extra Bees recipe must not be used
  const p = C.plan(M, own('Cultivated', 'Lapis', 'Certus', 'Coal', 'Ruby'), ['Red Garnet']);
  assert.deepEqual(rs(p.steps), ['Certus+Coal=Diamond (GT)', 'Diamond (GT)+Ruby=Red Garnet']);
});

test('shared names: normalising stored data again keeps the labels', () => {
  const M = C.normMutations(DUP);
  assert.deepEqual(C.normMutations(JSON.parse(JSON.stringify(M))), M);
});

test('shared names: same mod on both sides falls back to the UID', () => {
  const M = C.normMutations([
    { a: 'A', b: 'B', result: 'X', resultId: 'gregtech.bee.speciesX1', chance: 5, conditions: [] },
    { a: 'A', b: 'C', result: 'X', resultId: 'gregtech.bee.speciesX2', chance: 5, conditions: [] }]);
  assert.deepEqual(M.map(m => m.r), ['X (gregtech.bee.speciesX1)', 'X (gregtech.bee.speciesX2)']);
});

test('shared names: ME stock is counted only once the user picks the variant', () => {
  const V = C.variants(C.normMutations(DUP));
  const stock = { Diamond: { princess: 1, drone: 4, queen: 0, hybrid: 0 }, Ruby: { princess: 0, drone: 2, queen: 0, hybrid: 0 } };
  let r = C.resolveStock(stock, V, {});
  assert.deepEqual(r.open, ['Diamond']);
  assert.deepEqual(Object.keys(r.stock), ['Ruby']);
  r = C.resolveStock(stock, V, { Diamond: 'Diamond (GT)' });
  assert.deepEqual(r.open, []);
  assert.equal(r.stock['Diamond (GT)'].drone, 4);
  r = C.resolveStock(stock, V, { Diamond: 'Diamond (Nope)' });
  assert.deepEqual(r.open, ['Diamond'], 'a stale choice does not count');
});

test('shared names: old dumps without UIDs are unchanged, and the species list flags them', () => {
  const M = C.normMutations(DUP.map(({ aId, bId, resultId, ...m }) => m));
  assert.deepEqual(M.map(m => m.r), ['Diamond', 'Diamond', 'Red Garnet']);
  assert.equal(C.variants(M).size, 0);
  assert.deepEqual(C.unsplitNames(M, [{ name: 'Diamond', uid: 'x' }, { name: 'Diamond', uid: 'y' }, { name: 'Ruby', uid: 'z' }]), ['Diamond']);
  assert.deepEqual(C.unsplitNames(C.normMutations(DUP), [{ name: 'Diamond', uid: 'x' }, { name: 'Diamond', uid: 'y' }]), [], 'already split');
  assert.deepEqual(C.unsplitNames(C.normMutations(DUP), [{ name: 'Lapis', uid: 'x' }, { name: 'Lapis', uid: 'y' }]), [], 'a dump with ids: a variant with no recipes is not a warning');
});

test('shared names: OC allele tables with uid are read directly', () => {
  const M = C.normMutations([{ allele1: { name: 'A', uid: 'm.a' }, allele2: { name: 'B', uid: 'm.b' }, result: { name: 'X', uid: 'gregtech.x' }, chance: 5 },
    { allele1: { name: 'A', uid: 'm.a' }, allele2: { name: 'C', uid: 'm.c' }, result: { name: 'X', uid: 'magicbees.x' }, chance: 5 }]);
  assert.deepEqual(M.map(m => m.r), ['X (GT)', 'X (Magic Bees)']);
});

// --- bee genes from the ME stack's NBT (OC "tag", gzip; beedump writes it as hex) ---
import zlib from 'node:zlib';
import { nbt, beeTag } from './nbt.mjs';

test('NBT: parses the value types a bee stack uses', async () => {
  const [b] = await C.decodeBees([{ label: 'Lapis Drone', role: 'drone', size: 1, nbt: beeTag('extrabees.species.lapis', 'forestry.speciesHermitic') }]);
  assert.equal(b.activeId, 'extrabees.species.lapis');
  assert.equal(b.inactiveId, 'forestry.speciesHermitic');
  assert.ok(!('nbt' in b), 'bytes dropped after decoding');
  const raw = C.parseNBT(new Uint8Array(zlib.gunzipSync(Buffer.from(beeTag('x', 'y'), 'hex'))));
  assert.equal(raw.Born, 123456789012); assert.equal(raw.Weight, 0.5); assert.deepEqual(raw.Ter, [9, 6, 9]);
  assert.ok(Math.abs(raw.Speed - 0.6) < 1e-6); assert.deepEqual(raw.Mate, {});
});

test('NBT: stock is sorted by species id, so shared labels need no picking', async () => {
  const M = C.normMutations([...DUP, { a: 'Imperial', b: 'Resilient', result: 'Lapis', aId: 'forestry.speciesImperial', bId: 'extrabees.species.resilient', resultId: 'extrabees.species.lapis', chance: 5, conditions: [] },
    { a: 'Demonic', b: 'Imperial', result: 'Lapis', aId: 'magicbees.speciesDemonic', bId: 'forestry.speciesImperial', resultId: 'gregtech.bee.speciesLapis', chance: 10, conditions: [] }]);
  const bees = await C.decodeBees([
    { label: 'Lapis Drone', role: 'drone', size: 1, nbt: beeTag('extrabees.species.lapis', 'forestry.speciesHermitic') },
    { label: 'Lapis Drone', role: 'drone', size: 7, nbt: beeTag('extrabees.species.lapis', 'extrabees.species.lapis') },
    { label: 'Lapis Drone', role: 'drone', size: 3, nbt: beeTag('gregtech.bee.speciesLapis', 'gregtech.bee.speciesLapis') },
    { label: 'Diamond Princess', role: 'princess', size: 1, nbt: beeTag('gregtech.bee.speciesDiamond', 'gregtech.bee.speciesDiamond') },
    { label: 'Lapis Drone', role: 'drone', size: 2, nbt: 'not hex at all' },
    { label: 'Lapis Drone', role: 'drone', size: 4 },
  ]);
  const stock = C.normStock(bees, C.speciesKeys(M));
  const { mix, ...lapis } = stock['Lapis (Extra Bees)'];
  assert.deepEqual(lapis, { princess: 0, drone: 8, queen: 0, hybrid: 1, hp: 0, hd: 1 });
  assert.equal(stock['Lapis (GT)'].drone, 3);
  assert.equal(stock['Diamond (GT)'].princess, 1);
  assert.equal(stock.Lapis.drone, 6, 'undecodable and tagless stacks fall back to their label');
  const { open } = C.resolveStock(stock, C.variants(M), {});
  assert.deepEqual(open, ['Lapis'], 'only the label-only stacks still need a pick');
});

// --- climate: the princess side must tolerate the climate a mutation needs ---
const mut = (a, b, r, c, cond = []) => ({ a, b, r, c, cond });
test('climate: conditions parse to temperature/humidity ranges', () => {
  assert.deepEqual(C.climateNeed(mut('A', 'B', 'X', 5, ['Requires Icy temperature.'])), { t: [0, 0] });
  assert.deepEqual(C.climateNeed(mut('A', 'B', 'X', 5, ['Requires temperature between Hot and Hellish.', 'Requires Arid humidity.'])), { t: [4, 5], h: [0, 0] });
  assert.deepEqual(C.climateNeed(mut('A', 'B', 'X', 5, ['Requires Block of Iron as a foundation.'])), {});
  assert.deepEqual(['forestry.toleranceBoth3', 'forestry.toleranceDown2', 'forestry.toleranceUp1', 'forestry.toleranceNone', undefined].map(C.tolRange), [[3, 3], [2, 0], [0, 1], [0, 0], [0, 0]]);
  assert.deepEqual([[3, 3], [2, 0], [0, 1], [0, 0]].map(C.tolName), ['Both 3', 'Down 2', 'Up 1', 'None']);
});

test('climate: princess fit uses owned genes, else native climate as a guess', () => {
  const m = mut('Earth', 'Fire', 'Order', 5, ['Requires Icy temperature.']);
  const climate = new Map([['Earth', { t: 'Normal', h: 'Normal' }], ['Fire', { t: 'Hot', h: 'Arid' }]]);
  let f = C.princessFit('Earth', m, { climate });
  assert.equal(f.ok, false); assert.equal(f.known, false); assert.equal(f.t.down, 2);
  f = C.princessFit('Earth', m, { climate, tol: new Map([['Earth', [{ t: [1, 1], h: [0, 0] }, { t: [5, 5], h: [0, 0] }]]]) });
  assert.equal(f.ok, true, 'any owned princess that fits counts'); assert.equal(f.known, true); assert.deepEqual(f.g.t, [5, 5]);
  assert.equal(C.princessFit('Earth', mut('A', 'B', 'X', 5), { climate }), null, 'no climate needed');
  assert.equal(C.princessFit('Mystery', m, { climate }), null, 'unknown species climate');
  f = C.princessFit('Fire', mut('A', 'B', 'X', 5, ['Requires temperature between Warm and Hellish.', 'Requires Damp humidity.']), { climate });
  assert.equal(f.t.ok, true); assert.equal(f.h.up, 2);
});

test('climate: the solver puts the princess on the side that tolerates the climate', () => {
  const M = [mut('Earth', 'Snow', 'Order', 20, ['Requires Icy temperature.'])];
  const climate = new Map([['Earth', { t: 'Normal', h: 'Normal' }], ['Snow', { t: 'Icy', h: 'Normal' }]]);
  const both = own('Earth', 'Snow');
  assert.equal(C.plan(M, both, ['Order'], { princess: both }).steps[0].queen, 'Earth', 'without climate data the first side wins');
  assert.equal(C.plan(M, both, ['Order'], { princess: both, climate }).steps[0].queen, 'Snow');
  // an Earth princess with Down 2 genes is fine too: no penalty, so the first side wins again
  const tol = new Map([['Earth', [{ t: [2, 0], h: [0, 0] }]]]);
  assert.equal(C.plan(M, both, ['Order'], { princess: both, climate, tol }).steps[0].queen, 'Earth');
  // only Earth has a princess: still planned, just flagged (a preference, not a ban)
  const p = C.plan(M, both, ['Order'], { princess: own('Earth'), climate });
  assert.equal(p.steps[0].queen, 'Earth'); assert.equal(C.princessFit('Earth', p.steps[0].src, { climate }).ok, false);
  assert.equal(p.cost, 5, 'shown attempts leave the climate preference out');
});

test('climate: tolerance genes come from decoded princess and queen stacks', async () => {
  const M = C.normMutations(DUP), ids = C.speciesKeys(M);
  const bees = await C.decodeBees([
    { label: 'Diamond Princess', role: 'princess', size: 1, nbt: beeTag('gregtech.bee.speciesDiamond', 'gregtech.bee.speciesDiamond', 'forestry.toleranceBoth5', 'forestry.toleranceUp1') },
    { label: 'Diamond Drone', role: 'drone', size: 9, nbt: beeTag('gregtech.bee.speciesDiamond', 'gregtech.bee.speciesDiamond', 'forestry.toleranceDown1') },
  ]);
  assert.equal(bees[0].tTol, 'forestry.toleranceBoth5'); assert.equal(bees[0].hTol, 'forestry.toleranceUp1');
  const tol = C.princessTol(bees, ids);
  assert.deepEqual([...tol], [['Diamond (GT)', [{ t: [5, 5], h: [0, 1] }]]], 'drones do not count');
  const cl = C.speciesClimate([{ name: 'Diamond', uid: 'gregtech.bee.speciesDiamond', temperature: 'Hot', humidity: 'Arid' }, { name: 'Diamond', uid: 'extrabees.species.diamond', temperature: 'Normal', humidity: 'Normal' }], ids);
  assert.deepEqual(cl.get('Diamond (GT)'), { t: 'Hot', h: 'Arid' }); assert.deepEqual(cl.get('Diamond (Extra Bees)'), { t: 'Normal', h: 'Normal' });
});

// --- princesses get used up: a successful mutation turns the princess into the result ---
test('princess budget: one owned princess is not used twice', () => {
  // the Europium shape: End Dust is the princess side of two crosses, you hold one End Dust princess
  const M = [mut('Watery', 'End', 'Helium', 20), mut('Ender', 'End', 'Ecto', 20), mut('Helium', 'Ecto', 'X', 20), mut('Rock', 'Stone', 'End', 10)];
  const p = C.plan(M, own('Watery', 'Ender', 'End', 'Rock', 'Stone'), ['X'], { princess: own('End', 'Rock'), princessCount: new Map([['End', 1], ['Rock', 1]]) });
  assert.deepEqual(p.steps.filter(m => m.queen === 'End').length, 2, 'End is the princess twice…');
  const again = p.steps.find(m => m.extra === 'End');
  assert.ok(again && again.r === 'End' && again.queen === 'Rock', '…so a second End princess is bred first, from Rock');
  assert.ok(p.steps.indexOf(again) < p.steps.findLastIndex(m => m.queen === 'End'));
  assert.ok(!p.steps.some(m => m.short));
  assert.equal(p.cost, C.total(p.steps), 'the extra step is paid for');
});

test('princess budget: two princesses held means no extra step', () => {
  const M = [mut('Watery', 'End', 'Helium', 20), mut('Ender', 'End', 'Ecto', 20), mut('Helium', 'Ecto', 'X', 20), mut('Rock', 'Stone', 'End', 10)];
  const p = C.plan(M, own('Watery', 'Ender', 'End', 'Rock', 'Stone'), ['X'], { princess: own('End'), princessCount: new Map([['End', 2]]) });
  assert.ok(!p.steps.some(m => m.extra || m.swapped || m.short)); assert.equal(p.steps.length, 3);
});

test('princess budget: swap sides when the other parent has a princess to spare', () => {
  const M = [mut('A', 'B', 'X', 50), mut('A', 'C', 'Y', 50), mut('X', 'Y', 'Z', 50)];
  const p = C.plan(M, own('A', 'B', 'C'), ['Z'], { princess: own('A', 'C'), princessCount: new Map([['A', 1], ['C', 1]]) });
  const sw = p.steps.filter(m => m.swapped);
  assert.ok(!p.steps.some(m => m.short || m.extra), JSON.stringify(p.steps));
  assert.ok(p.steps.filter(m => m.queen === 'A').length <= 1, 'A used once');
  assert.ok(sw.length === 0 || sw[0].queen === 'C');
});

test('princess budget: a hive species is fetched again; nothing to do is flagged', () => {
  const M = [mut('Hv', 'B', 'X', 50), mut('Hv', 'C', 'Y', 50), mut('X', 'Y', 'Z', 50)];
  let p = C.plan(M, own('B', 'C'), ['Z'], { princess: own(), princessCount: new Map(), hiveCost: 3 });
  assert.equal(p.hives.filter(h => h === 'Hv').length, 2, 'two Hv hives for two Hv princesses');
  // Hv is no hive here (a mutation makes it, from parents you can't breed) and B, C have no princesses
  const M2 = [...M, mut('Nope1', 'Nope2', 'Hv', 50)];
  p = C.plan(M2, own('Hv', 'B', 'C'), ['Z'], { princess: own('Hv'), princessCount: new Map([['Hv', 1]]), hiveCost: Infinity });
  assert.equal(p.steps.filter(m => m.short).length, 1, 'second Hv cross flagged short');
});

test('princess budget: real Europium plan never uses more princesses than it has', { skip: !hasReal && 'no real fixtures' }, async () => {
  const J = JSON.parse(fs.readFileSync(realM, 'utf8')), M = C.normMutations(J.mutations), ids = C.speciesKeys(M);
  const stock = C.normStock(await C.decodeBees(JSON.parse(fs.readFileSync(realS, 'utf8')).bees), ids);
  const count = C.princessCounts(stock);
  const p = C.plan(M, C.owned(stock), ['Europium'], { princess: C.princesses(stock), princessCount: count });
  assert.deepEqual(p.miss, []);
  const pc = new Map(count); for (const h of p.hives) pc.set(h, (pc.get(h) || 0) + 1);
  for (const m of p.steps) {
    assert.ok(!m.short, `${m.r}: short`);
    assert.ok((pc.get(m.queen) || 0) > 0, `${m.a} x ${m.b} -> ${m.r}: no ${m.queen} princess left`);
    pc.set(m.queen, pc.get(m.queen) - 1); pc.set(m.r, (pc.get(m.r) || 0) + 1);
  }
});

test('princess budget: steps on a bred princess are marked fresh (default genes)', () => {
  const M = [mut('Watery', 'End', 'Helium', 20), mut('Ender', 'End', 'Ecto', 20), mut('Helium', 'Ecto', 'X', 20), mut('Rock', 'Stone', 'End', 10)];
  const p = C.plan(M, own('Watery', 'Ender', 'End', 'Rock', 'Stone'), ['X'], { princess: own('End', 'Rock'), princessCount: new Map([['End', 1], ['Rock', 1]]) });
  const ends = p.steps.filter(m => m.queen === 'End');
  assert.deepEqual(ends.map(m => !!m.fresh), [false, true], 'first End cross uses your princess, the second a bred one');
  assert.ok(!p.steps.find(m => m.queen === 'Rock').fresh);
  assert.ok(p.steps.find(m => m.r === 'X').fresh, 'the final cross runs on a princess you bred');
});

// ---- drone budget: every attempt uses one drone of the drone side
const dOpts = (pr, dr, extra = {}) => ({ princess: own(...Object.keys(pr)), princessCount: new Map(Object.entries(pr)), droneCount: new Map(Object.entries(dr)), ...extra });

test('drone budget: off unless drone counts are given', () => {
  const M = mk([['C', 'C', 'D', 10], ['A', 'B', 'C', 50]]);
  const p = C.plan(M, own('A', 'B'), ['D'], { princess: own('A') });
  assert.equal(p.steps.filter(m => m.multiply).length, 0);
});

test('drone budget: enough drones, nothing added', () => {
  const M = mk([['A', 'B', 'C', 10]]);
  const p = C.plan(M, own('A', 'B'), ['C'], dOpts({ A: 1 }, { A: 1, B: 20 }));
  assert.deepEqual(p.steps.map(m => [m.queen, m.r, !!m.multiply, !!m.droneShort]), [['A', 'C', false, false]]);
});

test('drone budget: a bred species is multiplied before its drones are needed', () => {
  const M = mk([['A', 'B', 'C', 50], ['C', 'C', 'D', 10]]);
  const p = C.plan(M, own('A', 'B'), ['D'], dOpts({ A: 1 }, { A: 1, B: 5 }));
  const s = p.steps.map(m => m.multiply ? `x${m.r}:${m.multiply.cycles}` : m.r);
  // C comes with 2 drones; step 2 needs 10, so 8 rounds at +1
  assert.deepEqual(s, ['C', 'xC:8', 'D']);
  assert.equal(p.cost, 2 + 8 + 10);
  assert.equal(C.total(p.steps), p.cost);
});

test('drone budget: fertility sets the rounds; Low fertility cannot multiply', () => {
  const M = mk([['A', 'B', 'C', 5]]);
  // 20 B drones needed, 2 held, own B princess with Maximum fertility (+3 a round): 6 rounds
  let p = C.plan(M, own('A', 'B'), ['C'], dOpts({ A: 1, B: 1 }, { A: 0, B: 2 }, { fert: new Map([['B', 4]]), hiveCost: Infinity }));
  // the B princess may be the queen instead (then 20 A drones are short); either way the plan is consistent
  const mul = p.steps.find(m => m.multiply);
  assert.ok(mul, 'a multiply step');
  assert.equal(mul.multiply.cycles, Math.ceil((20 - mul.multiply.have) / (mul.multiply.fert - 1)));
  p = C.plan(M, own('A', 'B'), ['C'], dOpts({ A: 1 }, { A: 0, B: 2 }, { fert: new Map([['A', 1], ['B', 1]]), hiveCost: Infinity }));
  assert.equal(p.steps.filter(m => m.multiply).length, 0);
  assert.deepEqual(p.steps.at(-1).droneShort, { have: 2, need: 20, later: 0, fert: 1 });
});

test('drone budget: no princess to multiply with breaks a hive, or flags the step', () => {
  const M = mk([['A', 'B', 'C', 10]]);
  let p = C.plan(M, own('A', 'B'), ['C'], dOpts({ A: 1 }, { A: 0, B: 3 }));
  assert.deepEqual(p.hives, ['B']);
  assert.equal(p.steps[0].multiply?.cycles, 10 - 4); // 3 held + 1 from the hive
  p = C.plan(M, own('A', 'B'), ['C'], dOpts({ A: 1 }, { A: 0, B: 3 }, { hiveCost: Infinity }));
  assert.deepEqual(p.steps.map(m => !!m.droneShort), [true]);
  // a couple short is let pass
  p = C.plan(M, own('A', 'B'), ['C'], dOpts({ A: 1 }, { A: 0, B: 8 }));
  assert.deepEqual(p.steps.map(m => [!!m.multiply, !!m.droneShort]), [[false, false]]);
});

test('drone budget: fertility gene read from NBT', async () => {
  const tag = beeTag('forestry.speciesForest', 'forestry.speciesForest', undefined, undefined, 'forestry.fertilityMaximum');
  const [b] = await C.decodeBees([{ label: 'Forest Princess', role: 'princess', size: 1, nbt: tag }]);
  assert.equal(b.fert, 'forestry.fertilityMaximum');
  const f = C.princessFert([b], new Map([['forestry.speciesForest', 'Forest']]));
  assert.equal(f.get('Forest'), 4);
});

test('drone budget: real Europium plan never uses drones it does not have', { skip: !hasReal && 'no real fixtures' }, async () => {
  const J = JSON.parse(fs.readFileSync(realM, 'utf8')), M = C.normMutations(J.mutations), ids = C.speciesKeys(M);
  const bees = await C.decodeBees(JSON.parse(fs.readFileSync(realS, 'utf8')).bees), stock = C.normStock(bees, ids);
  const o = { princess: C.princesses(stock), princessCount: C.princessCounts(stock), droneCount: C.droneCounts(stock), fert: C.princessFert(bees, ids) };
  const p = C.plan(M, C.owned(stock), ['Europium'], o);
  const dc = new Map(o.droneCount); for (const h of p.hives) dc.set(h, (dc.get(h) || 0) + 1);
  for (const m of p.steps) {
    if (m.multiply) { dc.set(m.r, (dc.get(m.r) || 0) + m.multiply.gain); continue; }
    const d = m.queen === m.a ? m.b : m.a, u = 100 / C.eff(m.src || m);
    if (!m.droneShort) assert.ok((dc.get(d) || 0) >= u - 2, `${m.a} x ${m.b}: ${dc.get(d)} ${d} drones for ~${u}`);
    dc.set(d, Math.max(0, (dc.get(d) || 0) - u)); dc.set(m.r, (dc.get(m.r) || 0) + 2);
  }
  assert.ok(p.steps.some(m => m.multiply && m.r === 'Hydrogen'), 'Hydrogen drones multiplied for the 80-attempt last step');
});

test('climate: biome numbers follow Forestry\'s cut-offs', () => {
  const b = (...cond) => C.biomeText({ cond });
  assert.equal(b('Requires Hot temperature.'), 'temp >1.00');
  assert.equal(b('Requires Icy temperature.'), 'temp ≤0.00');
  assert.equal(b('Requires Warm temperature.'), 'temp >0.85 to 1.00');
  assert.equal(b('Requires Hellish temperature.'), 'a Nether biome');
  assert.equal(b('Requires temperature between Hot and Hellish.', 'Requires Arid humidity.'), 'temp >1.00, or a Nether biome, humidity <0.30');
  assert.equal(b('Requires Normal humidity.'), 'humidity 0.30 to 0.85');
  assert.equal(b('Requires Damp humidity.'), 'humidity >0.85');
  assert.equal(b('Requires Lava as a foundation.'), '');
});

test('genes: the label decides which species gene is shown (dominance), hybrids counted by role', async () => {
  const ids = new Map([['gt.U', 'Uranium'], ['gt.E', 'Emerald (GT)']]);
  const raw = [
    { label: 'Uranium Princess', role: 'princess', size: 1, nbt: beeTag('gt.E', 'gt.U') }, // first gene recessive: shows the second
    { label: 'Uranium Drone', role: 'drone', size: 2, nbt: beeTag('gt.U', 'gt.U') },
    { label: 'Uranium Drone', role: 'drone', size: 1, nbt: beeTag('gt.U', 'gt.E') },
    { label: 'Emerald Drone', role: 'drone', size: 6, nbt: beeTag('gt.E', 'gt.E') },
  ];
  const bees = C.orientBees(await C.decodeBees(raw), ids);
  assert.equal(bees[0].activeId, 'gt.U'); assert.equal(bees[0].inactiveId, 'gt.E');
  assert.equal(bees[2].activeId, 'gt.U');
  assert.deepEqual(C.orientBees(bees, ids), bees, 'idempotent');
  const st = C.normStock(bees, ids);
  assert.deepEqual(st.Uranium, { princess: 1, drone: 3, queen: 0, hybrid: 2, hp: 1, hd: 1, mix: ['Emerald (GT)'] });
  assert.equal(st['Emerald (GT)'].hybrid, 0);
});

test('hybrids: the solver prefers the parent you hold pure', () => {
  const M = mk([['Uranium', 'Emerald', 'Plutonium', 3]]);
  const stock = { Uranium: { princess: 1, drone: 4, queen: 0, hybrid: 3, hp: 1, hd: 2, mix: ['Emerald'] }, Emerald: { princess: 1, drone: 6, queen: 0, hybrid: 0, hp: 0, hd: 0, mix: [] } };
  const o = { princess: C.princesses(stock), princessCount: C.princessCounts(stock) };
  assert.equal(C.plan(M, C.owned(stock), ['Plutonium'], { ...o, hybrid: C.hybridSets(stock) }).steps[0].queen, 'Emerald');
  assert.deepEqual([...C.hybridSets(stock).p], ['Uranium']);
  assert.deepEqual([...C.hybridSets(stock).d], []); // 2 of 4 Uranium drones are pure
});

// --- bee products and default genes (generated GT_BEES block) ---
const GT = n => 'gregtech.bee.species' + n;
const IDS = new Map([[GT('Osmium'), 'Osmium'], [GT('Iridium'), 'Iridium'], [GT('Tin'), 'Tin'], [GT('Platinum'), 'Platinum'], [GT('Fertilizer'), 'Fertilizer'], [GT('Energy'), 'Energy'], ['forestry.speciesForest', 'Forest']]);

test('products: every GregTech bee has products and sane genes', () => {
  const bees = Object.entries(globalThis.GT_BEES.bees);
  assert.ok(bees.length > 150);
  for (const [u, b] of bees) {
    assert.ok([...b.p, ...(b.q || [])].length, u + ' has products');
    for (const [n, c] of [...b.p, ...(b.q || [])]) assert.ok(n && c > 0 && c <= 100, `${u} ${n} ${c}`);
    for (const r of [b.t, b.h]) assert.ok(r.length === 2 && r.every(x => x >= 0 && x <= 5), u);
  }
});

test('products: search ranks by chance, matches whole words, then prefixes, then comb outputs', () => {
  const info = C.speciesInfo(IDS);
  assert.equal(info.has('Forest'), false, 'only GregTech bees are covered');
  const names = q => C.whoMakes(info, q).map(x => x.name);
  assert.deepEqual(names('osmium'), ['Osmium', 'Iridium']);
  assert.deepEqual(names('OSM'), ['Osmium', 'Iridium']);
  assert.ok(names('tin').includes('Tin') && !names('tin').includes('Platinum') && !names('tin').includes('Fertilizer'));
  assert.deepEqual(C.whoMakes(info, 'energium').map(x => [x.name, x.via]), [['Energy', true]]);
  assert.deepEqual(names('  '), []);
  assert.deepEqual(names('zzz'), []);
  assert.match(C.combText('Osmium Comb')[0], /4 combs → 1,000 L Acidic Osmium Solution/);
});

test('products: where a species lives uses its default tolerance, specialties need the exact climate', () => {
  const L = C.livesIn({ t: 'Cold', h: 'Arid' }, C.speciesInfo(IDS).get('Osmium')); // Down 1 temperature
  assert.deepEqual(L, { t: [0, 1], h: [0, 0], nt: [1, 1], nh: [0, 0] });
  assert.equal(C.biomeRange('t', L.t), 'temp ≤0.35');
  assert.deepEqual(C.livesIn({ t: 'Hellish', h: 'Damp' }, { t: [0, 2], h: [1, 1] }), { t: [5, 5], h: [1, 2], nt: [5, 5], nh: [2, 2] });
  assert.equal(C.livesIn({ t: '?', h: 'Arid' }), null);
  // wide tolerances reach ranges no mutation condition uses
  assert.equal(C.biomeRange('t', [0, 5]), 'any temp');
  assert.equal(C.biomeRange('t', [0, 4]), 'any temp except a Nether biome');
  assert.equal(C.biomeRange('h', [0, 2]), 'any humidity');
  assert.equal(C.biomeRange('h', [0, 1]), 'humidity ≤0.85');
  assert.equal(C.biomeRange('h', [1, 2]), 'humidity ≥0.30');
  for (let a = 0; a < 6; a++) for (let b = a; b < 6; b++) assert.doesNotMatch(C.biomeRange('t', [a, b]), /null|undefined|NaN/);
});

test('climate: a bred princess is checked with her species default genes', () => {
  const climate = new Map([['Osmium', { t: 'Cold', h: 'Arid' }]]), defTol = C.speciesTol(C.speciesInfo(IDS));
  const m = mut('Osmium', 'B', 'X', 5, ['Requires Icy temperature.']);
  assert.equal(C.princessFit('Osmium', m, { climate }).ok, false);
  const f = C.princessFit('Osmium', m, { climate, defTol });
  assert.deepEqual([f.ok, f.known, f.def], [true, false, true]);
  // genes read from a princess you hold still win
  assert.equal(C.princessFit('Osmium', m, { climate, defTol, tol: new Map([['Osmium', [{ t: [0, 0], h: [0, 0] }]]]) }).ok, false);
});

// --- biomes with Book of Biomes pages ---
test('biomes: the page data matches BIOME_BOOK.md and its confirmed pages', () => {
  const md = fs.readFileSync(new URL('../BIOME_BOOK.md', import.meta.url), 'utf8');
  for (const b of globalThis.BOOK_BIOMES) assert.ok(md.includes(`| ${b.pg} | ${b.n} | ${b.mod} |`), b.n);
  const pg = n => globalThis.BOOK_BIOMES.find(b => b.n === n).pg;
  assert.deepEqual(['Glacier', 'Desert', 'Corrupted Sands', 'Ice Plains', 'Snow Desert', 'Boneyard'].map(pg), [115, 208, 217, 236, 249, 281]);
});

test('biomes: a step lists biomes its princess and its conditions both allow', () => {
  const climate = new Map([['Osmium', { t: 'Cold', h: 'Arid' }], ['Sinister', { t: 'Hellish', h: 'Arid' }], ['Plain', { t: 'Normal', h: 'Normal' }], ['Odd', { t: '?', h: 'Arid' }]]);
  const go = (s, cond = [], o = {}, stay) => C.stepBiomes(s, mut(s, 'B', 'X', 5, cond), { climate, ...o }, stay);
  const names = l => l.map(b => b.n);
  const nether = go('Sinister', ['Occurs within a nether biome.']);
  assert.equal(nether.length, 5);
  assert.deepEqual(names(nether).slice(0, 2), ['Corrupted Sands', 'Boneyard'], 'checked pages come first');
  assert.ok(nether.slice(2).every(b => b.q));
  // tolerance widens the choice; the mutation's climate narrows it again
  assert.ok(go('Osmium').every(b => b.t === 'Cold' && b.h === 'Arid'));
  const defTol = C.speciesTol(C.speciesInfo(IDS));
  const icy = go('Osmium', ['Requires Icy temperature.'], { defTol });
  assert.ok(icy.length && icy.every(b => b.t === 'Icy' && b.h === 'Arid') && icy[0].n === 'Glacier');
  assert.deepEqual(go('Osmium', ['Requires Icy temperature.']), [], 'no tolerance: nowhere');
  // genes of a princess you hold win, and a second one that can't do the step doesn't matter
  const held = { tol: new Map([['Osmium', [{ t: [0, 0], h: [0, 0] }, { t: [1, 0], h: [0, 0] }]]]) };
  assert.equal(go('Osmium', ['Requires Icy temperature.'], held)[0].n, 'Glacier');
  // rare "M" variants don't crowd out the plain biomes
  const hot = names(C.stepBiomes('Hotty', mut('Hotty', 'B', 'X'), { climate: new Map([['Hotty', { t: 'Hot', h: 'Arid' }]]) }));
  assert.ok(hot.indexOf('Desert') < hot.indexOf('Savanna M') && hot.indexOf('Desert') < 5, hot.join());
  // biome conditions
  assert.deepEqual(names(go('Sinister', ['Required Biome Boneyard Biome'])), ['Boneyard']);
  assert.ok(go('Plain', ['Occurs within a plains biome.']).every(b => b.y.includes('plains')));
  assert.deepEqual(go('Plain', ['Required Biome Magical Forest']).map(b => b.n), ['Magical Forest']);
  assert.equal(go('Plain', ['Some new biome rule.']), null, 'unknown rule: no guess');
  assert.equal(go('Odd'), null);
  assert.equal(go('Nobody'), null);
  // the biome you're already in comes first when it still fits
  const second = names(go('Plain'))[1];
  assert.equal(names(go('Plain', [], {}, second))[0], second);
});
