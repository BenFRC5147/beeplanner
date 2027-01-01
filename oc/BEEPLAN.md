# beeplan: the in-game planner

`oc/beeplan.lua` is the planner from `web/index.html`, ported to Lua for an OpenComputers
computer. It plans on the computer itself from the files `beedump` writes, so it works with
no internet card.

## Hardware
- **Computer:** T3 case, T3 CPU, 2× T3.5 RAM. It needs about 1 MB of memory while running.
- **Screen:** a T3 graphics card and T3 screens show a 160×50 layout with the route beside the
  details. A tier 2 card (or an APU) gives 80×25, where the details go below the route.
- **Data:** the same Adapters and Transposer as `beedump` (see the README).
- **Optional:**
  - a Glasses Terminal bound to your OpenGlasses, for a panel in your view;
  - a Database Upgrade in an Adapter, for bee icons on that panel;
  - a chat box, for answers in public chat. Without one, answers go privately through the
    glasses.

## Install
1. Copy `oc/beeplan.lua` and `oc/beedump.lua` to `/home`. `beeplan.lua` is one file with
   everything bundled; rebuild it with `node tools/bundle.mjs` after changing anything in
   `oc/plan/`, `oc/beecore.lua` or `oc/beedata.lua`.
2. Run `beedump` once, or press F6 in beeplan, to write the three bee files.
3. Run `beeplan`. Put `beeplan` in `/home/.shrc` to start it on boot.

## Using it
- **Choose targets:** type a bee name and press Enter to add it as a target. Start with `?` to
  search by product, for example `?neutron`.
- **Switch views:** click Plan, Biomes or Checklist under the header, or press Tab.
- **Remove targets:** Del removes the last target. You can also click a target's ×.
- **Move around:** ↑↓ or a click selects a step. PgUp/PgDn or the scroll wheel scrolls its
  details.
- **Rescan:** F5 rereads stock and genes. F6 rereads everything, including mutations. F10 quits.
- **Data updates:** the planner rereads the files when `bee_stock.json` changes.
- **Program updates:** when `beeplan.lua` changes, the planner restarts with the new version.

### Where the new princess can live
Each step lists the Book of Biomes pages for the princess it makes, assuming she has her species'
default genes, as a princess from a mutation or the Mutatron does:
- pages with exactly her own climate;
- the other climates she tolerates, with one example page for each.

The climate and "Do this cross in" lines are about an apiary, as the Mutatron ignores both. "Do this cross in" is a separate line: it appears only when the mutation itself needs a climate
or biome. A `?` after a page number means the page hasn't been checked in the book in game
(see `BIOME_BOOK.md`; pages are for GTNH 2.9.0, and should be the same in 2.9.2).

Default genes come from each mod's source code at the pack's version (`tools/genedata.py`). For
the 22 bees without them (Gendustry's dye bees, GT++, Computronics, Netherite and Explosive), only
the pages with her own climate are listed. Ten bees have a climate no biome in the pack has
(Hellish/Normal, Hellish/Damp or Icy/Damp). Their steps name the Industrial Apiary upgrades that
make it instead; read from GregTech's source, not tried in game.

Dumps from before this version of beedump have no climate for the 21 species that no mutation
makes, such as Forest. Copy the new `beedump.lua` and press F6 once.

### Biomes view
Click a temperature and a humidity, or leave either on Any.
- **Left:** the Book of Biomes pages with that climate. On a wide screen, the number on each button is
  how many pages you'd get by pressing it.
- **Right:** the species whose own climate it is, then those that only tolerate it. The ones you hold
  come first, in green. Click one to open it in the Checklist.
- **With both on Any:** the fewest climates that suit the most species. Twelve suit 446 of the 449;
  click one to pick it.
- **A climate no biome has:** the Industrial Apiary upgrades that make it, for the three that bees
  need.

It only looks at climate, with each species' default genes. Flowers, night, rain and sky matter too.

Typing a climate also works: start with `@` in the Plan or Biomes view, for example `@hot arid`,
`@95F 90%` or `@0.95 0.9`, and press Enter. Numbers can be raw biome values or as the info overlay
shows them (95°F = 0.95, 35C, 308K, 90% = 0.9).

### Checklist view
Each species has ✓ if you hold its species gene, as a sample or in a template, and ✗ if not, with the princesses (queens
included) and drones you hold.
- **Show:** the bees you hold, or all species.
- **Sample:** any, only those missing one, or only those held.
- **Type** to narrow the list by name; Del clears it.
- **Select** a bee with the arrows or a click to see its biome pages below. Enter, or the button,
  plans a route to it.

**Sampling from here:** **Sample <bee>** (or F8) samples the selected bee until its species gene is held, and **Sample every missing one** does
that for every species held without its gene. Both open the Breeding view, which shows what will happen and waits for **Start**. They are
`beeloop <bee> 20 sample` and `beeloop all 20 sample`, with the number of drones chosen in the Breeding view. Not run in game from here yet.

**Night-only bees** (Moon, Mars, Europium and 53 more) work by day only with the nocturnal gene or a **Night Upgrade**, which goes in place of
the Light one. Where the sun never sets, use the Night Upgrade: day bees work with it too, as long as light reaches the top of the apiary.
Without it, `beeloop` imprints these bees first, at the usual risk. If night does fall there, say so in `beeloop setup` and it waits instead.
The computer can't swap upgrades itself: the apiary lets them be put in but not taken out. Tried in game with a Moon queen; day bees with it are from the mods' code only.

**Spares:** **Use as spare** lets `beeloop` use up that species' princesses to replace a lost one (see "Bringing a lost species back"). The last one is
always kept. It changes the same list as `beeloop spare`, but adds or removes one species at a time.

### Breeding view
Makes a target with the machines, by running `beeloop` (below) inside beeplan. It needs `beeloop.lua` in `/home` beside `beeplan.lua`, from the
same version, and `beeloop setup` done once on the command line.
1. In Plan, pick a target and press **Make** (or F7). With several targets it's the first whose species gene isn't held.
2. It checks the machines and shows the Mutatron route, which can differ from Plan's route for apiaries, and the templates you'll have to craft.
   Nothing moves until you press **Start**.
3. While it runs you see the step, drones, samples and losses. **Stop** (or Q) ends it after the current bee; F10 does that and closes beeplan.
4. When it needs a template it says so on the screen, the glasses and in chat, and goes on once the template is in the bees' ME system.

- **When it stops for a limit**, such as princesses lost, a button under **Carry on** allows one more and goes on: **Allow one more loss**,
  **Allow the risk**, **Choose spares**. In a route, **Carry on** is enough: the limits start again and the route is worked out again.
- The number of drones of each species can be changed before a run, next to the Make button.
- **An unfinished run** is offered again with **Carry on**, also after a computer restart. It never starts by itself.
- **The other views are closed while it runs**: beeplan puts its bee data away to leave the memory to `beeloop`. At the end it rescans by itself.
- **Run in game:** a two-step route to Neutronium by way of Naquadria, with a pause for a template. Stop, Carry on and restarts are only simulated.

### Glasses
The selected step appears at the top left of your view. It shows:
- the targets;
- the cross, with icons copied from your ME system into the Database Upgrade;
- the chance, how many princesses and drones you hold, the conditions and the climate fit;
- the next step.

Some widgets are left out on purpose:
- **No rectangle background.** OpenGlasses' rectangle blacks out the whole view, so the
  background is made of scaled "█" characters.
- **A gap for the icons.** Icons can't be drawn over text, so the background leaves a gap
  where they go.

### Chat
Only players wearing glasses bound to the terminal can use these, or anyone if there's no
terminal.

| Type | Answer |
|---|---|
| `!bee` | the current step |
| `!bee next` / `!bee back` | moves to the next or previous step |
| `!bee <bee>` | adds a target and gives the first step |
| `!bee route` | the whole route on one line |
| `!bee clear` | removes all targets |
| `!bee climate 95F 90%` | the Book of Biomes pages for that climate |
| `!bee stop` | while breeding: stops after the current bee. `!bee` then says how it's going; the other commands wait |
| `!bee help` | the commands |

## Machine check
`oc/beecheck.lua` is a separate program that tests whether the computer can run the bee machines. Quit beeplan first.
- `beecheck` looks at the setup and lists what to fix. It moves nothing.
- `beecheck fetch <bee>` has the ME Interface stock one exact bee, then lets it go back.
- `beecheck run <bee>` imprints a princess (or queen) with the utility template and runs her in the apiary.

It asks before anything moves, and writes what it printed to `/home/beecheck.log`.

## beeloop: growing drones
`oc/beeloop.lua` breeds one species until you hold enough purebred drones. It needs the setup `beecheck` checks.
- `beeloop ocean 20 dry` shows what it would do first. It moves nothing.
- `beeloop ocean 20` runs until 20 purebred Ocean drones are in the bees' ME system.
- `beeloop` alone carries on a run that was stopped, or cut short by a restart.
- `beeloop setup` asks again which flowers stand near the apiary and whether it sees the sky (glass counts).
- **Q** stops it once the current bee is finished.

Options go after the number:
- `lose=1`: how many princesses the Imprinter may kill before it stops.
- `keep=1`: how many purebred drones it always leaves.

### Sampling
`beeloop ocean 20 sample` breeds to 20 drones, then samples them one at a time until the Ocean species gene turns up.
If it's down to 5 drones without it, it breeds back up to 20 and samples again. With enough drones held it starts sampling at once.
- **The Sampler must touch the same transposer** as the other machines.
- **Each drone sampled uses up** the drone, a Blank Gene Sample and a labware, all from the bees' ME system.
- **Odds:** a drone gives one of 13 genes at random, so it takes 13 on average; 20 drones are enough 80% of the time, 38 drones 95%.
- `keep=5` is how many drones sampling leaves. It stops when blanks or labware run out.
- Add `dry` to see the plan first. If the species sample is already held, it says so and does nothing.

### Sampling every species
`beeloop all 20 sample` does the same for every species with purebred drones and no species sample, most drones first.
- It skips a species, and says so, once it's down to the reserve and can't safely breed more.
- It leaves alone species with too few drones to sample and no princess who can breed without a risk.
- It stops when blanks run out; plain `beeloop` carries on. Not run in game yet.

### Making a new species
`beeloop make naquadria 20` crosses a pair you hold in the Mutatron, breeds the new queen up to 20 drones and samples them until
the species gene turns up. Type `beeloop make naquadria 20 dry` first: it names the pair and moves nothing. It has run in game: Prismatic from Ocean and Certus, 22 drones in 7 lives, gene on the 5th sample.
- **The basic Mutatron must touch the same transposer**, with power and mutagen piped in: 5,000 mB a run, plus one labware. The Advanced one won't work with this setup.
- **Both parents are used up.** It only uses the last princess or last drone of a species if that species' template is held. With just the
  sample it pauses for you to craft the template. Only purebreds are crossed, and ignoble princesses aren't used: 80% of them die.
- **Ignoble queens** (30% of what the Mutatron gives) are bred and sampled like any other. On the way to another species one may even be lost to
  the Imprinter. If the species the run is for ends without a pristine princess, a marked pristine spare is turned into one, once her template
  is crafted. When an ignoble species is needed as a princess for the next cross, that takes a pristine spare too.
- **The new queen** is judged like any other bee. An imprint that could kill her goes ahead only if the pair can be crossed again, or the genes of both parents are held (then another pristine spare is enough to remake her).
- **You can craft while it runs.** If it gets stuck while a gene it saw earlier is out of the ME system, it waits up to 10 minutes for it to come back.
- If the line is lost before the gene turns up, it runs the Mutatron again, 3 times at most (`tries=`).
- **25 pairs can give more than one species**, and the Mutatron picks evenly between them: a block under it doesn't help. Merry, Tipsy and Leporine only
  come about 10% of the time, even on their date. The plan flags these in yellow (**CAREFUL**). A wrong bee costs both parents; it's said in red and in
  chat (**WRONG BEE**), and the run tries again by itself.
- **By hand** (`hand`, or the button in the Breeding view; off by default): for those pairs only, it imprints one princess and one drone and asks you to cross
  them. In an apiary, put the block it names right under it; a wrong bee there doesn't cost the parents. An Advanced Mutatron lets you pick the bee. It
  goes on once a purebred princess and drone of the new species, or a queen from an Advanced Mutatron, are in the bees' ME system. `beeloop nohand` switches back. Only simulated so far.
- 13 species need their real conditions at the Mutatron, such as a block under it: Americium, Chad, Cosmic Neutronium, Drake, Europium, Infinity,
  Infinity Catalyst, Kevlar, Leporine, Merry, Scummy, Tipsy and Tricky. The Plan view shows those conditions in red, and the ones the Mutatron ignores in green.
- The computer can't take a parent back out of the Mutatron, so if it refuses a pair, take the drone out by hand.

### A whole route
`beeloop route uranium 20` works out every species needed on the way to one, then samples or makes them in order. Add `dry` to see the route first.
- **Each step** is a `sample` or a `make` as above. Every species is bred to 20 drones and its gene sampled before the next one.
- **The route** is the one with the fewest Mutatron runs, templates to craft, pairs that can give another bee, and species that need a special
  block or date. It ignores climate and mutation chances, which the Mutatron doesn't care about, so it can differ from `beeplan`'s route.
- **It's worked out again after each step** from what's held, so bees added along the way are used.
- **It pauses for templates** when a step uses a species' last princess. The dry run lists them.
- The limits (`lose=3`, `tries=3`, `spares=5`) are for each step. If a step fails, `beeloop` tries again or finds another way.
- If there's no route, it names what's missing.

Run in game: a one-step route to Uranium, which lost its first queen, turned a spare Ocean princess into Platinum and crossed again;
and a two-step one to Neutronium.

### Species that need a block or a date
The Mutatron checks this for 13 species. The route lists it, and the breeding pauses for it on the screen, the glasses and in chat.
- **A block directly under the Mutatron**: Americium, Europium, Cosmic Neutronium, Infinity Catalyst, Infinity, Kevlar, Drake. It tries
  the pair every 30 seconds until the block is there; **It's ready** (or Y in `beeloop`) tries at once. The princess stays safe in ME meanwhile.
  Leave the block there until the Mutatron has started.
- **A date**: Tricky and Chad, the same way. Merry, Tipsy and Leporine have parents that give Common on any other day, and the Mutatron
  would take them, so it uses nothing until you press **It's ready**.
- Stopping while it waits is fine: a drone may stay in the Mutatron, and is used when you carry on. Only simulated so far.

### Bringing a lost species back
With a species' template held, its princess can be made again from another species' princess.
1. Mark the species whose princesses may be used up, once: `beeloop spare ocean, forest`, or **Use as spare** in the Checklist. `beeloop spare` lists them, `beeloop spare none` clears them.
2. `beeloop restore tropical 20` imprints the Tropical template on one of those, then breeds her up to 20 drones. Add `dry` to see who'd be used.

- Only marked species' princesses are used, and never the last one unless that species' template is held too.
- A pristine spare has a 20% chance of dying, an ignoble one 40%. It uses 5 at most (`spares=`), pristine ones first.
- If there's no drone either, one is turned too: from a marked species, or from one with 20 drones or more. Drones never die.
- **It also happens by itself** when a run loses its last princess, and when `make` needs a parent that's lost or ignoble.
- With only the sample held, it pauses for you to craft the template.

`restore` has run in game: an Ocean princess became Tropical. It has also run by itself during a route. Turning a drone and a spare dying are only simulated.

### Species templates
Templates aren't used up, and the Genetic Transposer copies them, so there's no need to keep the loose sample as well.
Crafting a sample into a template uses the sample up, so a species gene inside a template counts as held too: the species isn't
sampled again. Such a template is never imprinted with, as it would change the bee's species. Keep them in the bees' ME system.

### Princesses who can't be replaced
The Imprinter can kill a princess, so the last one of a species is never imprinted unless its species template is held.
With only the sample, `beeloop` pauses and asks you to craft the template, then carries on once it's in the bees' ME system
(Q stops). The best one is a copy of the utility template with the species sample crafted in. `all` lists the samples still to craft.
With the robot set up (next section), it crafts the template itself instead.

### The robot crafts templates (optional)
ME autocrafting can't make species templates: its patterns are tied to exact items, and every sample is different.
A robot with a Crafting Upgrade uses the game's own recipe, so it can. When a run needs a species template, `beeloop`:
1. copies the utility template onto a blank Genetic Template in the **Genetic Transposer**, and puts the copy in the robot's slot 1;
2. copies the species sample onto a blank gene sample the same way, into the robot's slot 2 (with no blank samples, the sample itself goes in);
3. waits for the robot to craft them, and puts the new template into the bees' ME system.

The utility template and the sample are kept. Each template uses a blank template, a blank sample, and labware 20% of the
time in each copy. Without blank templates, or without the robot, it pauses for you to craft as before.

**Setup:**
- A **second Transposer**, anywhere on the computer's cable network. It must touch the Genetic Transposer, the robot and an
  ME Interface. That interface needs an **Adapter of its own** (the program finds which Adapter it is by stocking a labware
  through each), or it can be another face of the first interface.
- The **robot**: Crafting Upgrade, Inventory Upgrade, and a Charger next to it. The transposer must be at the robot's
  **front, back, top or bottom**, not at its left or right: those faces reach its tool and upgrade slots.
- Copy `oc/beecraft.lua` onto the robot and run `beecraft` (add it to the robot's `/home/.shrc` to start it on boot).
  It crafts whatever lands in its slots 1 and 2 into slot 16. Keep its slots 1, 2 and 16 empty.
- Keep blank Genetic Templates in the bees' ME system, beside the blank samples and labware.

The machine check lists what it found, and how many blank templates are held.

Whenever a run gains a species gene (`sample`, `all`, `make`, `route`), the robot crafts its template at once, as long as
blank templates are held; once they run out it carries on and lists the rest at the end.

`beeloop template ocean, forest` has the robot craft just those templates, without a breeding run; `beeloop template all`
crafts one for every species with a sample but no template. Add `dry` to see the list first.
"Last" means no other purebred princess, or queen with a purebred mate of her own species. When sampling, the drones held
are sampled before any risky imprint. `risk` switches this rule off for a run; `lose=` still limits the deaths.

**What gets imprinted:** a princess or queen goes into the apiary only if both copies of her effect gene are harmless and
she can work there (climate, flowers, sky). Otherwise she's imprinted first, which kills 20% of pristine and 40% of
ignoble ones. With several to choose from, purebreds go first, then bees that need no imprint, then those already imprinted.
Her mate is imprinted unless he already matches the template, so the drones end up alike and stack.

**Harmless effects:** None, Festive Easter, Beatific, Exploration, Heroic, Repulsion, Move Speed, Dig Speed, Invisibility,
Cleansing, Fireworks and Birthday. They only touch players and hostile mobs. Any other effect means an imprint. Radioactive
deletes blocks near the apiary, and Water fills nearby tanks and machines.

**To lose fewer princesses**, place more kinds of flower near the apiary and run `beeloop setup`. With every kind, about 84
more of 427 species can start without an imprint.

Put the speed, territory and flowering genes in the utility template as well, or the drones may not stack. It uses the
climates in `bee_mutations.json`, so run `beedump` first. Details of every move are in `/home/beeloop.log`.

Breeding and sampling have both run in game (Ocean: 3 drones gained per life, and the species gene on the 4th sample). Restarts, a princess dying and starting from a mated queen have
only been tested on simulated machines.

## Files
| File | What it is |
|---|---|
| `oc/plan/main.lua` | What's selected, keys and clicks, rescans and reloads. |
| `oc/plan/data.lua` | Reads beedump's files into one record per species, plans the route, looks up biomes. |
| `oc/plan/frame.lua` | Draws the header, view buttons and footer around the open view. |
| `oc/plan/view_plan.lua`, `view_biomes.lua`, `view_checklist.lua`, `view_breed.lua` | Draw the four views. |
| `oc/plan/breed.lua` | Runs `beeloop.lua` for the Breeding view. |
| `oc/plan/canvas.lua` | Text, boxes and clickable zones on the screen. |
| `oc/plan/glasses.lua`, `oc/plan/chat.lua` | The glasses panel and the `!bee` commands. |
| `oc/plan/text.lua` | Phrases the screen, glasses and chat share. |
| `oc/plan/boot.lua` | Starts the bundle, and unloads it on quitting or before a newer version loads. |
| `oc/plan/json.lua` | JSON reader; `J.each` reads a file one record at a time. |
| `oc/plan/inflate.lua` | gunzip, for the bees' NBT. |
| `oc/plan/nbt.lua` | Reads species and genes from bee NBT. |
| `oc/beecore.lua` | The planning engine, a port of the page's `<script id="core">`. |
| `oc/beedata.lua` | GregTech bee facts, Book of Biomes pages and default genes, generated by `tools/luadata.mjs`. |
| `tools/genedata.py` | Reads every species' default genes from the mods' source into `web/index.html`. |
| `oc/plan/check.lua` | The machine check, built as `oc/beecheck.lua`. |
| `oc/plan/loop.lua` | The drone loop, built as `oc/beeloop.lua`. |
| `oc/plan/machines.lua` | Finds the machines and moves exact items; used by both. |
| `oc/beecraft.lua` | Runs on the robot that crafts species templates; not bundled. |
| `tools/bundle.mjs` | Builds `oc/beeplan.lua`, `oc/beecheck.lua` and `oc/beeloop.lua`. |

## Tests
Run `npm run test:lua` and `npm run test:parity`.

- **`test:lua`** runs on Lua 5.2 and 5.3:
  - the data module, against the real dumps in `tests/fixtures`;
  - beeplan with a fake GPU, keyboard, glasses, database, ME system and chat box. It checks the
    screens, the glasses panel and the chat answers, and saves the screens to
    `tests/out/lua5x-beeplan/screen_*.txt`;
  - beecheck and beeloop on simulated machines. beeloop's bees inherit genes as in Forestry, and the test fails if one
    with a harmful effect, or one that can't work, reaches the apiary. It also restarts the computer at 100 moments of a run;
  - the Breeding view: both programs together on the same simulated machines, with clicks, keys, chat, stops and restarts;
  - beeplan reloading 21 times (data, F5, F6 and program updates, with each view open), then loading beeloop for a route, in a Lua with the in-game
    computer's memory limit. This one needs a C compiler.
- **`test:parity`** plans every breedable species with both the Lua engine and the page's
  engine, and checks that the routes match step for step.

Memory and Lua version, from development:
- **Lua 5.2:** this pack's OpenComputers runs Lua 5.2 by default. The code avoids 5.3-only
  features such as `//`, bit operators and `utf8`.
- **Memory:** 2 MB of RAM is 3,686 KB inside Lua, as OpenComputers scales it by 1.8. Planning a
  route takes the most. The reload test passes down to about 2,700 KB, and OpenOS takes an
  estimated 250 KB, so there's about 740 KB to spare (410 KB as the computer shows it). That's
  for a 25-step Xenon route; the worst sets of six targets need about 300 KB more.
- **Don't keep old data:** nothing outside `S` in `main.lua` may hold on to the loaded data or the
  plan. A local variable in the main loop once did, and caused the crash on reloading.
