// End-to-end: load fixtures into web/index.html in headless Chromium, check the plan,
// console errors and layout at 1280px and 380px. Screenshots go to tests/out/.
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
import { beeTag } from './nbt.mjs';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const url = pathToFileURL(path.join(root, 'web/index.html')).href;
const fx = f => path.join(root, 'tests/fixtures', f);
const outDir = path.join(root, 'tests/out'); fs.mkdirSync(outDir, { recursive: true });
const mut = fs.existsSync(fx('real_mutations.json')) && process.argv.includes('--real') ? 'real' : 'mock';

let failed = 0;
const check = (ok, what) => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${what}`); if (!ok) failed++; };

const browser = await chromium.launch();
for (const width of [1280, 380]) {
  const ctx = await browser.newContext({ viewport: { width, height: 900 }, permissions: ['clipboard-read', 'clipboard-write'] });
  const page = await ctx.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  // Google Fonts can't load offline; that's not a page bug.
  page.on('console', m => { if (m.type() === 'error' && !/fonts\.(googleapis|gstatic)/.test(m.location().url || m.text())) errors.push(m.text()); });
  page.on('requestfailed', r => { if (!/fonts\.(googleapis|gstatic)/.test(r.url())) errors.push('request failed: ' + r.url()); });

  await page.goto(url);
  check(await page.locator('#sampleNote').isVisible(), `${width}: sample data shown on first load`);
  check((await page.locator('#steps > li:not(.mult)').count()) === 9, `${width}: sample plan has 9 steps (Common twice: its princess is used up)`);

  await page.setInputFiles('#file', [fx(`${mut}_mutations.json`), fx(`${mut}_stock.json`)]);
  await page.waitForFunction(() => /species from/.test(document.getElementById('msg').textContent));
  check(await page.locator('#sampleNote').isHidden(), `${width}: sample note hidden after load`);
  if (mut === 'mock') {
    check((await page.textContent('#sMu')).trim() === '12', `${width}: 12 mutations counted`);
    check(/Rocky/.test(await page.textContent('#unmatched')), `${width}: unmatched stock name Rocky reported`);
    check(/3 hybrid/.test(await page.textContent('#oChips')), `${width}: hybrid Common drones flagged`);
    // Common is owned (hybrid drone), so the plan skips it: 7 steps
    const steps = await page.locator('#steps li:not(.mult) .eq').allTextContents();
    check(steps.length === 7 && !steps.some(s => /→ Common$/.test(s)), `${width}: owned Common not re-bred (${steps.length} steps)`);
    check((await page.locator('#graph svg').count()) === 1, `${width}: route graph drawn`);
    // conditions text is escaped, not injected
    check((await page.locator('#steps b:has-text("Nether")').count()) === 0, `${width}: condition HTML escaped`);

    // add an unreachable and a wild-only target
    for (const t of ['Heroic', 'Nope']) { await page.fill('#tIn', t); await page.press('#tIn', 'Enter'); }
    const miss = await page.textContent('#missBox');
    check(/Nope: not in your mutation data/.test(miss) && !/Heroic:/.test(miss), `${width}: unknown name explained; Heroic is reachable`);
    check((await page.locator('.hivebox li').count()) === 2 && /Steadfast princess/.test(miss) && /Valiant princess/.test(miss), `${width}: Heroic's parents fetched from hives`);
    const heroic = (await page.locator('#steps .eq', { hasText: '→ Heroic' }).textContent()).replace(/\s+/g, ' ');
    check(/♀/.test(heroic), `${width}: Heroic step marks its princess side (${heroic})`);
    check((await page.locator('#graph text', { hasText: '(hive)' }).count()) === 2, `${width}: hive species labelled in the graph`);

    // multiplier: typing 1.5 must not be eaten by re-render
    check(await page.isChecked('#sure') && await page.isDisabled('#mult'), `${width}: Frame of Frenzy on by default, multiplier off`);
    await page.uncheck('#sure');
    await page.fill('#mult', ''); await page.type('#mult', '1.5');
    check((await page.inputValue('#mult')) === '1.5', `${width}: multiplier accepts 1.5`);
    check(/12%/.test(await page.textContent('#steps')), `${width}: 8% x 1.5 shown as 12%`);

    const cult = (await page.locator('#steps .eq', { hasText: '→ Cultivated' }).textContent()).replace(/\s+/g, ' ');
    // the only Common drones are hybrids (Common/Meadows), so Common is the princess side, not the drones
    check(/Common ♀ × Forest/.test(cult), `${width}: hybrid-only Common drones avoided (${cult})`);
    // conditions: Noble's 50% recipe needs Icy temperature; the plain one is 10%
    const nobleStep = async () => (await page.locator('#steps .eq', { hasText: '→ Noble' }).textContent()).replace(/\s*♀/g, '').replace(/\s+/g, ' ');
    check(/Common × Forest → Noble/.test(await nobleStep()), `${width}: ignore mode uses the 50% Icy recipe`);
    check(/This plan needs 2; 2 not marked/.test(await page.textContent('#cSum')), `${width}: summary counts the plan's unmet condition`);
    const planGroup = page.locator('details.cg[data-g="plan"]');
    check(await planGroup.evaluate(d => d.open) && /Icy temperature/.test(await planGroup.textContent()), `${width}: "Needed by this plan" lists Icy temperature`);
    check(!/Full Moon/.test(await planGroup.textContent()), `${width}: bonus line is not listed as a requirement`);
    await page.selectOption('#cmode', 'exclude');
    check(/Common × Cultivated → Noble/.test(await nobleStep()), `${width}: exclude mode switches to the plain recipe`);
    await page.click('details.cg[data-g="temperature"] summary');
    await page.check('details.cg[data-g="temperature"] input[data-c="Requires Icy temperature."]');
    check(/Common × Forest → Noble/.test(await nobleStep()), `${width}: marking Icy met brings the 50% recipe back`);
    check((await page.locator('#steps .ok', { hasText: 'Icy temperature' }).count()) === 1, `${width}: met condition shown with a tick`);
    check(await page.locator('details.cg[data-g="temperature"] input[data-c="Requires Icy temperature."]').evaluate(e => e === document.activeElement), `${width}: focus stays on the ticked checkbox`);
    await page.fill('#cFind', 'nether');
    check((await page.locator('#cGroups input[data-c]').count()) === 1, `${width}: filter narrows the list`);
    await page.fill('#cFind', '');
    await page.click('details.cg[data-g="temperature"] button[data-gn]');
    check(/Common × Cultivated → Noble/.test(await nobleStep()), `${width}: Clear unmarks the group`);

    // selecting a bee highlights it, its direct links and the steps that make or use it
    const node = page.locator('#graph .nd[data-s="Cultivated"]').first();
    await node.click();
    const sel = await page.evaluate(() => {
      const g = document.getElementById('graph'), pick = [...g.querySelectorAll('.nd.pick')].map(n => n.dataset.n);
      const on = [...g.querySelectorAll('.ed.on')], all = [...g.querySelectorAll('.ed')];
      const touching = all.filter(e => pick.includes(e.dataset.f) || pick.includes(e.dataset.t));
      return { cls: g.classList.contains('sel'), pick: pick.length, on: on.length, touching: touching.length,
        dim: g.querySelectorAll('.nd:not(.on)').length,
        hl: [...document.querySelectorAll('#steps > li.hl .eq')].map(e => e.textContent) };
    });
    const nCult = await page.locator('#graph .nd[data-s="Cultivated"]').count();
    check(sel.cls && sel.pick === nCult && sel.on > 0 && sel.on === sel.touching, `${width}: click selects all ${nCult} Cultivated nodes and lights exactly their ${sel.touching} edges`);
    check(sel.dim > 0, `${width}: unrelated bees fade`);
    check(sel.hl.length > 0 && sel.hl.every(t => /Cultivated/.test(t)), `${width}: ${sel.hl.length} steps that make or use Cultivated highlighted`);
    await page.keyboard.press('Escape');
    check(!(await page.locator('#graph.sel').count()) && !(await page.locator('#steps > li.hl').count()), `${width}: Escape clears the selection`);
    await node.focus(); await page.keyboard.press('Enter');
    check((await page.locator('#graph.sel .nd.pick').count()) === nCult, `${width}: Enter on a focused bee selects it`);
    await page.click('#graph svg', { position: { x: 5, y: 5 } });
    check(!(await page.locator('#graph.sel').count()), `${width}: clicking empty space clears it`);

    // reload restores data and settings from localStorage
    await page.reload();
    check((await page.textContent('#sMu')).trim() === '12' && (await page.inputValue('#mult')) === '1.5' && !(await page.isChecked('#sure')) && (await page.inputValue('#cmode')) === 'exclude', `${width}: state restored after reload`);

    // Copy image puts a PNG of graph + steps on the clipboard; Copy text keeps the plain list
    await page.click('#copyImg');
    await page.waitForFunction(() => /Copied|Saved/.test(document.getElementById('copyImg').textContent), null, { timeout: 15000 });
    const img = await page.evaluate(async () => {
      const blob = await (await navigator.clipboard.read())[0].getType('image/png');
      const bm = await createImageBitmap(blob); return { type: blob.type, w: bm.width, h: bm.height, size: blob.size };
    });
    check(img.type === 'image/png' && img.w >= 1800 && img.h > 600 && img.size > 20000, `${width}: Copy image gives a 2x PNG (${img.w}x${img.h}, ${img.size} bytes)`);
    await page.click('#copy');
    const txt = await page.evaluate(() => navigator.clipboard.readText());
    check(/^\d+\. .+ -> .+ \(/m.test(txt), `${width}: Copy text still copies the numbered plan (${txt.slice(0, 120)})`);

    // two species named Diamond: labelled by mod, and the ME "Diamond Drone" stack needs a pick
    await page.evaluate(() => { document.getElementById('paste').closest('details').open = true; });
    const paste = async j => { await page.fill('#paste', JSON.stringify(j)); await page.click('#pasteBtn'); };
    await paste({ version: 1, mutations: [
      { a: 'Cultivated', b: 'Lapis', result: 'Diamond', aId: 'forestry.c', bId: 'gregtech.l', resultId: 'extrabees.species.diamond', chance: 5, conditions: [] },
      { a: 'Certus', b: 'Coal', result: 'Diamond', aId: 'gregtech.ce', bId: 'gregtech.co', resultId: 'gregtech.bee.speciesDiamond', chance: 3, conditions: [] },
      { a: 'Diamond', b: 'Ruby', result: 'Red Garnet', aId: 'gregtech.bee.speciesDiamond', bId: 'gregtech.r', resultId: 'gregtech.rg', chance: 4, conditions: [] }] });
    check(/shown with their mod/.test(await page.textContent('#msg')), `${width}: load message mentions shared names`);
    await paste({ version: 1, bees: [{ role: 'princess', label: 'Diamond Princess', size: 1 }, { role: 'drone', label: 'Diamond Drone', size: 4 }, { role: 'princess', label: 'Ruby Princess', size: 1 }] });
    for (const t of await page.locator('#tChips button').all()) await page.locator('#tChips button').first().click();
    await page.fill('#tIn', 'Red Garnet'); await page.press('#tIn', 'Enter');
    check(/not counted until you choose/.test(await page.textContent('#variants')), `${width}: unpicked Diamond stock flagged`);
    const s0 = await page.textContent('#steps'); check(/Certus × Coal.*→ Diamond \(GT\)/.test(s0), `${width}: without a pick, the GT Diamond is bred (${s0.slice(0, 300)} / ${await page.textContent('#missBox')})`);
    await page.selectOption('#variants select[data-v="Diamond"]', 'Diamond (GT)');
    const rg = await page.locator('#steps > li:not(.mult)').allTextContents();
    check(rg.length === 1 && /Diamond \(GT\).*× Ruby.*→ Red Garnet/.test(rg[0]), `${width}: picking GT Diamond makes Red Garnet one step (${rg.join(' / ')})`);
    await page.selectOption('#variants select[data-v="Diamond"]', 'Diamond (Extra Bees)');
    check((await page.locator('#steps > li:not(.mult)').count()) === 2, `${width}: the Extra Bees Diamond can't stand in for the GT one`);

    // stacks carrying NBT: the page reads each bee's species id, so no picking is needed
    await paste({ version: 1, bees: [
      { role: 'princess', label: 'Diamond Princess', size: 1, nbt: beeTag('gregtech.bee.speciesDiamond', 'gregtech.bee.speciesDiamond') },
      { role: 'drone', label: 'Diamond Drone', size: 4, nbt: beeTag('extrabees.species.diamond', 'forestry.speciesHermitic') },
      { role: 'princess', label: 'Ruby Princess', size: 1 }] });
    await page.waitForFunction(() => /from their genes/.test(document.getElementById('msg').textContent));
    check(/exact species of 2 of 3 stacks/.test(await page.textContent('#msg')), `${width}: genes read from 2 of 3 stacks`);
    const chips = await page.textContent('#oChips');
    check(/Diamond \(GT\)\s*1P 0D/.test(chips) && /Diamond \(Extra Bees\)\s*0P 4D · 4 hybrid/.test(chips), `${width}: stock split by genes, hybrid flagged (${chips})`);
    check(!/Which species/.test(await page.textContent('#variants')), `${width}: no picker when the genes say which`);
    const rg2 = await page.locator('#steps > li:not(.mult)').allTextContents();
    check(rg2.length === 1 && /Diamond \(GT\)/.test(rg2[0]), `${width}: GT Diamond princess from genes makes Red Garnet one step`);
  }
  if (mut === 'real') {
    // regression: these routes use a species' drones and later breed it again for its princess,
    // which once crashed the graph (one node per species)
    for (const t of ['Imperial', 'Industrious']) if (await page.locator(`button[aria-label="Remove ${t}"]`).count()) await page.click(`button[aria-label="Remove ${t}"]`);
    for (const t of ['Cyan', 'Naquadah', 'Kevlar', 'Oriharukon']) {
      await page.fill('#tIn', t); await page.press('#tIn', 'Enter');
      const g = await page.textContent('#graph');
      check((await page.locator('#graph svg').count()) === 1 && !/failed to draw/.test(g), `${width}: graph draws with ${t} added`);
    }
    check((await page.locator('#graph text', { hasText: 'Diligent ♀' }).count()) >= 1, `${width}: re-bred Diligent gets its own ♀ node`);
    // climate: Nether Shard's chain needs Hot, Hellish, Icy... the princess side gets a climate line
    await page.fill('#tIn', 'Nether Shard'); await page.press('#tIn', 'Enter');
    const fits = await page.locator('#steps .fit').allTextContents();
    check(fits.length >= 4 && fits.some(t => /can't work in Icy/.test(t) && /needs Down \d temperature/.test(t)), `${width}: climate lines on the Nether Shard steps (${fits.length})`);
    check(/biome: temp ≤0\.00/.test(await page.textContent('#steps')) && /biome: a Nether biome/.test(await page.textContent('#steps')), `${width}: biome numbers shown for climate steps`);
    // Frame of Frenzy (default): every step is one attempt, so the 2 drones a bred species brings are enough
    check(!(await page.locator('#steps > li.mult').count()) && /one attempt/.test(await page.textContent('#steps')), `${width}: frenzy default: one attempt a step, no drone multiplying`);
    // hybrids: the ME label names the shown species; the Plutonium step points at the pure parents
    await page.fill('#tIn', 'Plutonium'); await page.press('#tIn', 'Enter');
    const pu = (await page.locator('#steps > li', { hasText: '→ Plutonium' }).first().textContent()).replace(/\s+/g, ' ');
    check(/Emerald \(GT\) ♀ × Uranium|Uranium × Emerald \(GT\) ♀/.test(pu) && /use your 2 pure Uranium drones/.test(pu), `${width}: Plutonium step uses the pure Emerald princess and pure Uranium drones (${pu.slice(0, 160)})`);
    await page.uncheck('#sure');
    // with the real chances drones run out: Fire drones get multiplied before the four Fire steps
    const mul = await page.locator('#steps > li.mult .eq').allTextContents();
    check(mul.some(t => /Multiply Fire.*drones/.test(t)) && /drone-multiplying run/.test(await page.textContent('#sumTxt')), `${width}: Fire drones multiplied (${mul.join(' / ')})`);
    await page.check('#sure');
    // products: search card, add a result as a target, and the Makes / Lives in lines
    await page.fill('#pIn', 'osmium');
    await page.waitForSelector('#pOut .pr');
    check(/^Osmium.*Osmium Comb 30%.*only in Cold, Arid/.test((await page.locator('#pOut .pr').first().textContent()).replace(/\s+/g, ' ')), `${width}: osmium search lists the Osmium bee first`);
    check(/4 combs → 1,000 L Acidic Osmium Solution/.test(await page.textContent('#pOut .cmb')), `${width}: comb output shown`);
    await page.fill('#pIn', 'trinium');
    await page.locator('#pOut button[data-pt="Trinium"]').click();
    const tri = (await page.locator('#steps > li', { hasText: '→ Trinium' }).first().textContent()).replace(/\s+/g, ' ');
    check(/Makes: Trinium Comb 75%, Quantium Comb 10%\*/.test(tri) && /Lives in: Icy–Cold, Normal/.test(tri), `${width}: Trinium step says what it makes and where it lives (${tri.slice(-200)})`);
    check((await page.locator('#pOut .tag', { hasText: 'Target' }).count()) === 1, `${width}: added result is marked as a target`);
    const breed = await page.locator('#steps .prod', { hasText: 'Breed in:' }).allTextContents();
    check(breed.length > 5 && breed.some(t => /Corrupted Sands \(217\)/.test(t)), `${width}: steps list biomes with book pages (${breed.length}; ${breed[0]})`);
    await page.fill('#pIn', 'zzz'); await page.waitForSelector('#pOut .note');
    check(/No GregTech bee makes/.test(await page.textContent('#pOut')), `${width}: empty search explained`);
    check(fits.some(t => /can work in Hot/.test(t) && /your princess/.test(t)), `${width}: an owned princess real genes are used (${fits.join(" | ")})`);
  }
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
  check(overflow <= 0, `${width}: no horizontal page overflow (${overflow}px)`);
  await page.screenshot({ path: path.join(outDir, `page-${width}.png`), fullPage: true });
  check(errors.length === 0, `${width}: no console errors${errors.length ? ': ' + errors.join(' | ') : ''}`);
  await ctx.close();
}
await browser.close();
console.log(failed ? `${failed} check(s) failed` : 'all e2e checks passed');
process.exit(failed ? 1 : 0);
