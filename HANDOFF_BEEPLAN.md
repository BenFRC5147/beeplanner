# Handoff: beeplan rebuild and bee automation

Start here in a fresh session. The project is a GTNH 2.9 bee planner: `oc/beedump.lua` exports
bees, genes and mutations from an OpenComputers computer, `web/index.html` plans in a browser, and
`oc/beeplan.lua` plans in game. The next version cleans up beeplan and lets it run the machines.

`HANDOFF.md` is the original handoff for the exporter and web page. It's still useful for the page's
limits (one self-contained HTML file) and the in-game APIs, but its "Current state" and backlog are
out of date: beedump has run in game and the planner matches real data. Where they differ, use this.

Facts are marked **[source]** (read from the mod's code or the pack's config) or **[unproven]**
(not yet tried in game). Test the unproven ones before building on them.

## What the player wants
1. **Keep the UI.** The screen layout is liked. The data behind it is tangled: rebuild that part.
2. **Biome pages for each step's resulting princess**, for the pack version the data was recorded
   from. Other stats don't matter much; take the default-gene block out of the main view.
3. **Biome lookup by tag.** Pick "Hot" and "Arid", get Book of Biomes pages. Use buttons: typed
   search proved confusing (see Known problems).
4. **Checklist.** Every bee held, and whether its species gene sample is held. A second mode shows
   all species, including those with no drone or princess.
5. **No memory crash** after one or two reloads.
6. **A do-er, not just a planner.** Given mutagen, labware, drones and pristine princesses, run
   the Mutatron, Sampler, Imprinter and apiary itself.

## Code layout
Steps 1 to 3 of the order of work are done, and the player has confirmed them in game.
`oc/plan/data.lua` is the data module: `d.species[name]` has the climate, biome pages, princesses,
drones and sample count, for the Biomes and Checklist views to use. Views only draw
(`view_plan`, `view_biomes`, `view_checklist` and `view_breed`, inside `frame.lua`, on `canvas.lua`). `oc/BEEPLAN.md` lists every file.
`oc/beecore.lua` must keep matching the web page (`npm run test:parity`).

## Automation strategy
The player's rule: **never move past a species until its gene sample is held.** A lost princess
then costs one imprint of a low-value princess, not the whole route. For each route step:

1. Put the step's princess and drone in the **basic** Mutatron. Out comes a mated queen.
2. Run the queen in the drone-loop apiary (below). She gives a princess and drones.
3. Cross the princess with her own drones until about 20 drones are banked.
4. Sample drones one at a time until the species gene appears. Always keep a reserve.
5. Copy the sample in the Genetic Transposer and make a species template.
6. Only then go to the next step. If the princess is lost, imprint a spare **pristine** one.

**Species templates (closed gap):** a loose sample can't be imprinted, and making a template takes a crafting grid; ME
patterns are NBT-exact, so they can't. The player first chose to be asked; since 2026-12-17 an optional robot crafts them:
a second transposer (anywhere on the network, with its own interface and Adapter, paired by stocking a labware through each)
touches the Genetic Transposer and a robot running `oc/beecraft.lua`. `robotCraft` in `loop.lua` copies the utility template
and the sample (Gendustry's `TileTransposer`: a template's "species" tag is the root, `rootBees`, so any bee template copies),
the robot crafts them with `GeneRecipe`, and both originals stay. Without it, or without blank templates, it pauses as before.
Simulated in `run_beeloop.lua`; not yet run in game.

Sampling picks one of 13 genes at random, so plan for a loop, not a fixed batch. Chance of having
the species gene after n drones: 10 = 55%, 13 = 65%, 19 = 78%, 29 = 90%, 38 = 95%. When the
reserve is reached without it, go back to step 3.

Build in stages, each usable alone: (a) the drone loop: the player puts in
a queen and the machine grows drones until told to stop, (b) sampling until the species gene appears,
(c) the Mutatron step, (d) replacing lost princesses, (e) whole routes. Include a dry run, a stop key, per-species drone
reserves, and a saved state so a server restart resumes safely.

## Machine facts
Slots are numbered from 0 as in the mods' code; OpenComputers counts from 1. All **[source]**
(Gendustry 1.9.13-GTNH, `config/gendustry/overrides/tuning.cfg`).

| Machine | Insert | Extract |
|---|---|---|
| Mutatron | 0 princess, 1 drone, 3 labware | 2 |
| Sampler | 0 blank sample, 1 labware, 2 bee | 3 |
| Imprinter | 0 template, 1 labware, 2 bee | 3; also 0 when idle and slot 2 is empty |
| Genetic Transposer | 0 blank, 1 labware, 2 original | 3; also 2 when idle and slot 0 is empty |
| OC robot (as a transposer sees it) | 4.. main inventory (0 tool, 1–3 upgrade containers) | same; its left and right faces reach only the tool and containers |
| Industrial Apiary | 0 queen/princess, 1 drone | 6–14; upgrades (2–5) are by hand |

- **Mutatron:** 5,000 mB mutagen and 1 labware a run. Natural princess: 30% chance the result is
  ignoble, never dies. Ignoble princess: 80% chance of waste. So only feed it pristine ones.
- **Advanced Mutatron:** the result is picked in its GUI and it has no computer interface, so it can't be
  automated. The basic one picks at random when a pair has several results (25 of 514 pairs; 10%
  for a secret mutation when there are normal ones too). Check what came out.
- **12 species need their real conditions** in the Mutatron (`MutatronOverrides`): Leporine, Merry,
  Tipsy, Tricky, chad, Cosmicneutronium, Infinitycatalyst, Infinity, Americium, Europium,
  Kevlar, Drake. Foundation blocks go under the Mutatron.
- **Imprinter:** kills 20% of natural and 40% of ignoble princesses and queens; never drones. The
  template isn't used up. It makes both copies of each gene in the template pure and leaves
  the other genes alone.
- **Imprinting a queen changes only her own genes, not her stored mate's.** Each child takes one
  copy from each, so the old drone's genes come back. Imprint the princess *and* a drone, then
  mate them: every child is then purebred.
- **Ignoble princesses** are fine for growing drones. In this pack's HARD mode they only risk
  failing to leave a princess after about 96 generations, and then 2% a cycle.
- **Active gene:** the first copy (`UID0`) works unless it is recessive and the second (`UID1`) is dominant. Don't read
  `UID0` as "the active gene": of the player's bees, several hybrids show the species in `UID1`. **[source]**
- **Drones** are always born natural, and HARD mode gives the full fertility number.
- **Moving items:** a transposer can fill and empty these slots. Getting one exact bee out of ME
  (an interface configured from a Database Upgrade entry, matching NBT) works in game.
  Compare items by parsed NBT, never by raw `tag` bytes: a template's copy came back with different bytes in game,
  most likely the same keys in another order.

### The drone-loop apiary: one for every species
Use a **GregTech Industrial Apiary** (GT5-Unofficial 5.09.54.265, `MTEIndustrialApiary`) and bend the bees to it
with a **utility template**, so nobody swaps climate upgrades. **[source]** One full cycle (imprint a
princess, run her, collect everything) works in game, and so does repeating it unattended.

- **Utility template** (no species gene, so it works on any bee): fertility Maximum, lifespan
  Shortest, temperature tolerance Both 3, humidity tolerance Both 1 or better, nocturnal yes,
  tolerant flyer yes, cave dwelling yes, flowers Vanilla, effect None. The player has made this template.
- **So that drones stack, add speed, territory and flowering to it too** (Slowest, Average and Slowest are the
  best stocked samples). These three don't affect breeding, but drones only stack when every gene matches. With all 12
  non-species genes fixed and both parents imprinted, every drone of a purebred species is identical (a drone's NBT
  has no generation count). **[source]** In game, an imprinted princess with an unimprinted drone gave 4 drones in 4
  separate stacks, and the apiary has only 9 output slots.
- **Why it's universal:** from a Normal/Normal apiary, Both 3 reaches Icy to Hellish and Both 1 reaches
  Arid to Damp.
- **Setup:** the four upgrades are Plains, Seal (rain), Light (night) and a speed upgrade. Put a **glass
  roof** over it: bees still see the sky through glass, but GregTech machines catch fire or explode when rain reaches
  them (`machineRainExplosions` is on in the pack, and the Seal upgrade only protects the bee). The roof must cover
  the machine and its four side neighbours. Fire next to a GregTech machine can blow it up too, so never use fire as a
  flower. Put vanilla flowers in range. Then only climate and flower genes can stop a bee.
  Auto-queen on (the default).
  Auto-output off. No Automation upgrade: it puts drones back in the drone slot, which can't be emptied.
- **Slots (from 0):** 5 queen/princess, 6 drone, 7-10 upgrades, 11-19 outputs. Only outputs can be
  extracted; upgrades can be inserted but not removed. The main (front) face is blocked; every other
  face takes input and output by default.
- **Default stats never have to work here.** A queen's own genes decide where she works, and the
  Imprinter accepts queens. So the Mutatron's queen is imprinted before her first life.
- **Per species:**
  1. Read the queen's genes. Skip the imprint only if she can work here as she is **and** both
     copies of her effect gene are harmless (see Effects); otherwise imprint her.
  2. Run her. Her mate kept his default genes, so her children are half default.
  3. Read the daughter. Same test as step 1: use her as she is or imprint her.
  4. Always imprint a brother drone (drones never die, it costs one labware) and mate them. Repeat from 3. Each
     generation is closer to pure utility genes, so later imprints are rarely needed and the drones start to stack.
  5. Stop at the drone target, sample, and loop again if the species gene hasn't appeared.
- **Odds** (simulated over 406 species, 20 drones): 71% of queens reach the target, so about 1.5 Mutatron runs
  per species and 8 cycles. Imprinting every queen and daughter regardless gives 55%. 95 species needed no risky
  imprint. A loss means redoing that Mutatron step, whose parents are already sampled.
- **Everything that can stop a queen** (Forestry's `Bee.getCanWork` plus the apiary's flower check):
  temperature, humidity, day/night and light level, rain, covered sky, and no accepted flower in range. Nothing else:
  no dimension check. The machine also needs power and free outputs. Fertility and lifespan only set pace.
- **Effects** don't stop her, but 146 of 406 species have one by default, and some are harmful (Ignition, Creeper,
  Meteor, Lightning, Acid, Radioactive, mob spawning). The apiary now stands near the player's LSC, so no bee may
  run there unless both copies of her effect are on the harmless list (`HARMLESS` in `oc/plan/loop.lua`), whatever else her genes allow. (Explosion griefing is off there,
  but a GregTech machine that explodes still removes itself.) The simulation doesn't include these extra imprints.
- **Flowers to place** in range (smallest territory searches 27×27 across, 18 high, centred on the apiary). These work
  in a vanilla pot: dandelion, poppy, fern (counts as tall grass), cactus, dead bush, mushroom, sapling. Running total is out of 406 species:

  | Block | Species | Total |
  |---|---|---|
  | dandelion or poppy (also Snow) | 148 | 148 |
  | cobblestone (only that block) | 85 | 233 |
  | vines or tall grass | 25 | 258 |
  | nether wart | 22 | 280 |
  | cactus | 22 | 302 |
  | bookshelf | 18 | 320 |
  | chorus flower or dragon egg | 19 | 339 |
  | wheat | 13 | 352 |
  | Botania mystical flower | 9 | 361 |
  | Thaumcraft shimmerleaf or cinderpearl | 8 | 369 |
  | dead bush | 7 | 376 |
  | mushroom, lily pad, sugar cane, redstone torch | 16 | 392 |
  | oak leaves, oak log, sapling, pumpkin stem | 5 | 397 |

  Left out: 7 that need an aura node, Ripening and Machinist. Queen success rises from 71% to 77% with the first
  eight rows and 80% with all. "Fits" must use this flower list, not just Vanilla.
- **Dimensions** only matter for natural mutations. The Mutatron skips them: none of its 12 REQUIREMENTS species has one.
- **When she's lost:** keep the drones already banked; they count towards the target and can be sampled. If the
  species sample is held, imprint a spare pristine princess with species + utility genes. If not, imprint a
  spare into the parent species and redo the Mutatron step. Pause and tell the player when spare pristine
  princesses, parent drones, mutagen or labware reach their reserve, or after a set number of losses in a row.
  The simulated odds ignore banked drones, so they're slightly pessimistic.
- **Night-only bees are real: 56 of 406 species** (53 GregTech, including Europium, plus Big Bad, Dreaming and
  Somnolent). 12 of them already carry the "nocturnal" gene, which lets them work by day too. The utility template
  gives it to the rest. The Light upgrade doesn't: it only lets day bees work at night. A half-default
  daughter may lack it, so either wait for night (71% of queens succeed over all species, 68% for these 56) or
  count her as unable to work and imprint her (70% and 59%). **Update: the player's apiary is in a personal dimension where it's always day, so waiting never ends. `needs` imprints them unless a Night Upgrade is in (it lets night bees work by day; same slot as Light) or `night=yes` is set.** beedump's data has no night flag for
  species: it has to be added from the mods' source. Keep full-brightness blocks off the apiary's top.
- No bee *needs* rain or a cave. Rain and a covered sky only stop bees without the matching gene.
- With default genes only, 111 of 406 species suit this apiary's climate and vanilla flowers (some of those only at night).
- **Speed:** a life is `lifespan × 1.5 × 550 / 2^speed` ticks, at least 100. Shortest takes about 7 minutes
  with no speed upgrade, 26 s at speed 4 and 6 s at speed 6.
- **Why fertility matters:** 75 species have fertility 1 by default and can never build up drones.
- Sampling odds don't change, and the Mutatron ignores the parents' trait genes.
- The Gendustry apiary also works as a fallback, but is slower and takes no upgrades from a transposer.

### Fewest biomes for unmodified bees
The Biomes view works this out from the dump: twelve climates suit 446 of 449 species. The table below is older,
computed over the 428 species that beedump then listed, from default climate and tolerance; the 22 without gene data count as having no
tolerance. Climate only: flowers, hours, rain and sky still have to suit.

**To work:** add in this order; the count is the running total.

| # | Climate | Example page | Species |
|---|---|---|---|
| 1 | Normal/Normal | p18 Forest | 269 |
| 2 | Hot/Arid | p208 Desert | 326 |
| 3 | Warm/Damp | p106 JungleHills | 351 |
| 4 | Cold/Normal | p19 Taiga | 371 |
| 5 | Icy/Arid | p115 Glacier (BoP) | 384 |
| 6 | Hellish/Arid | p360 Undergarden (BoP) | 395 |
| 7 | Hot/Normal | p219 Oasis (BoP) | 405 |
| 8 | Normal/Damp | p259 Swampland | 413 |
| 9 | Normal/Arid | p178 Shrubland (BoP) | 417 |
| 10 | Cold/Damp | p92 Snowy Forest (BoP) | 421 |

Twelve (adding Hot/Damp p33 and Icy/Normal p236) reach 425. Smouldering, Neutronium and Infused
Gold need climates with no biome page.

**To be jubilant** a bee needs its exact climate, so all 18 climates are needed. Eleven cover 406: the
first nine above, plus Icy/Normal and Warm/Normal (p22 JungleEdge). 15 of the 18 have a page, covering
418. The other three can be made with Industrial Apiary upgrades (`UPGRADES` in `oc/plan/data.lua`). Nine GregTech bees are only jubilant in the Mega Apiary (Drake, Americium, Cosmic Neutronium,
Infinity Catalyst, Infinity, Kevlar, Xenon, Rare Earth, Europium) and three Forestry bees have their own
rule (Monastic, Secluded, Hermitic). Jubilance only affects specialty products, so the drone loop doesn't
need it.

**Not the chosen layout.** Biomes alone don't make this hands-off, because unmodified bees also need 24 different
flower types. Use the universal apiary above; keep these lists for the Biomes view.

### A setup for setting stats
- **Best: the Imprinter.** One template with the species and wanted stats, used on a princess and a
  drone, gives a true-breeding pair.
- **Breeding without mutations:** a Forestry **Bee House** has mutation ×0 and genetic decay ×0,
  but ×3 lifespan, a quarter of the production and no frames. An Alveary with one
  **Stabiliser** also has mutation ×0. **[source]** (Forestry 4.11.40)
- The Industrial Apiary's Genetic Stabilizer upgrade stops genetic *decay*, not mutation.
- Purebred pairs can't mutate, so growing drones needs none of these.

## Computer facts
- Present: T3 case, CPU, GPU and disk, 2× T3.5 RAM (2 MB), 2×3 T3 screens, OpenGlasses terminal,
  Database Upgrade, chat box.
- **T3 server:** 4 memory slots, so 4 MB. T4 also has 4, so no more memory. It goes in a rack.
- Lua 5.2, no `collectgarbage`, no `//`, bit operators or `utf8`. `package.loaded` survives between
  programs, so the bundle clears its module names first.
- **Reload crash: reproduced and fixed** in `tests/lua/run_reload.lua` (confirmed in game).
  A local variable in the main loop held the first data set for good, so a reload needed three
  copies, plus whole decoded JSON files. Now the old data goes first, files are read one record at
  a time, and the route engine uses about a third less. beedump needed no summary file.

### Glasses and chat
- OpenGlasses' `addRect` blacks out the whole view: draw backgrounds with scaled "█" text.
- Item icons can't be drawn over text: leave a gap. Use `setScale(1)` on text.
- `setItem` needs a Database Upgrade entry. The computer may see no `chat_box` component even
  though `chat_message` events arrive; replies then go privately through the glasses.

## Pack version
The player is on **2.9.2**; `modpack/` and the facts here are from 2.9.0. Compared at source: no bee, climate or
default-gene changes, and the book's pages should be the same. **Imprinter (Gendustry 1.9.14):** it now updates a
living bee's remaining life to the imprinted lifespan (new health = old health + new lifespan - old lifespan, at
least 0), so a queen imprinted with Shortest lives the short life at once. Don't imprint a half-spent queen: she
may be left with none. **[source]**

## The player's test setup
One transposer touches a full-block ME Interface, an Industrial Apiary (beside it) and an Imprinter (above). An Adapter
touches the interface and the computer. That ME system is a separate one holding only bees, plus a filing cabinet of
samples on a storage bus, so labware and templates have to be put into it. The flat interface panel won't do: its
OpenComputers driver can't list ME items or fill a database. **[source]**

None of the six templates in the 15 December dump is a utility template: all but one hold a species gene and the other
has only fertility. Every sample for one is held. Templates are crafted in a grid with up to 8 samples at a time, and
use the samples up.

## Known problems
- The Plan view says "the new X princess"; from the Mutatron it's a mated queen.
- The Book of Biomes data has no plain Jungle or plain Nether entry.
- beedump counts a sample twice if its cabinet is on both a storage bus and a transposer.
- Default genes are missing for 22 species: Gendustry's dye bees, GT++, Scummy, Netherite, Explosive.

## Order of work
1. Memory fix, with the reload test. **Done.**
2. Data module, then the Plan view with biome pages. **Done.**
3. Biomes view, then Checklist. **Done.**
4. In-game check: fetch one exact bee from ME, imprint a princess and run her in the universal apiary.
   **Done**, with `oc/plan/check.lua` (built as `oc/beecheck.lua`). An Ocean princess was imprinted, lived about 7
   minutes with no speed upgrade, and left a princess, 4 drones and combs, all returned to ME. Imprinting an
   already mated queen hasn't been tried.
5. Automation stages a to e. **Stage a, the drone loop, is written** (`oc/plan/loop.lua`, built as `oc/beeloop.lua`,
   on `oc/plan/machines.lua`) and **works in game**: an Ocean princess was imprinted,
   then lived life after life unattended with 4 drones each, and from the second life her mates needed no imprint. Restarts,
   deaths and mated queens are only tested on simulated machines. It chooses each step from what ME
   holds, so the only saved state is the target and counts. **Stage b, sampling, is written** (`beeloop <bee> <drones> sample`)
   and **works in game**: the Ocean species gene came on the 4th drone. Breeding more after running low is only tested in simulation.
   **Stage c, the Mutatron step** (`beeloop make <bee> <drones>`), **works in game** (Prismatic, including an imprinted Mutatron queen);
   it never spends a last parent without its template. **Stage e, whole routes** (`beeloop route`), is written; a one-step route (Uranium, with a lost queen replaced on the way) and a two-step one to Neutronium **work in game**. Its planner is `planRoute` in `loop.lua`, apart
   from `beecore.lua`, which weighs hive breeding. **Stage d, replacing lost princesses** (`beeloop restore`, `beeloop spare`, and by itself
   during runs) is written; `restore` **works in game** (Ocean princess to Tropical), and so does the automatic use during a route. Marked species' princesses are imprinted with the lost species' template. Second crosses after a loss and the pause for a template are only simulated. Also only simulated: `beeloop all <drones> sample` and the rule that a species' last princess is never imprinted without its species template. A busy Sampler shows nothing in its slots and only its output can be taken out. Not done in it: no drone-slot cleanup (the computer can't
   take a drone back out of the apiary) and no glasses or chat messages.

## Breeding from beeplan (asked for by the player): works in game
A two-step route to Neutronium with a template pause, 671 KB shown free afterwards. Stop, Carry on, restarts and the block and date pauses: only simulated.
- `plan/breed.lua` loads `/home/beeloop.lua` as it does beedump and gives it `BEEPLAN_HOST` (see the top of `loop.lua`): every event
  goes through `host.event`, which draws and handles clicks, and `host.tell` reports counts. Errors in the screens are caught there.
- beeplan's data is let go first (`forget`) and read again afterwards: 2 MB isn't enough for both while planning. Measured with the player's
  dumps at the Start question: 1,270 KB in use of 3,436, and it still passes at 3,000.
- `beeloop.lua`'s first line must say "For beeplan: 3": raise the number in `breed.lua` and `bundle.mjs` when the two must be updated together.
- The glasses keep their icons out of database slot 1, which beeloop uses, and draw none while breeding.
- `DUMPS=oc/bee_ BEE=neutronium` runs the reload test on other dumps and another target.

## Running things
`node tools/bundle.mjs` rebuilds `oc/beeplan.lua`. Tests: `npm test`, `npm run test:lua`,
`npm run test:parity`, `npm run test:e2e`. User notes are in `oc/BEEPLAN.md` and `README.md`.
Commit only when asked. Read the modpack copy in `modpack/`; never change the player's game files.
