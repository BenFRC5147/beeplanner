# GTNH bee route planner

> Entirely vibecoded with an AI assistant (Claude), with only minimal review. See [WRITEUP.md](WRITEUP.md) for setup and commands.

Finds the cheapest breeding route from the bees in your AE2 network to the species you want.
Built for GregTech: New Horizons 2.9.x (Minecraft 1.7.10, stock mods only).

- `oc/beedump.lua`: OpenComputers program. Reads Forestry's mutation list, your ME bee stock and your Gendustry gene samples and templates, and writes three JSON files.
- `web/index.html`: a single self-contained page. Load the two files into it to get an ordered breeding plan and a route graph.
- `oc/beeplan.lua`: the same planner in game, on the computer's screen, with an optional OpenGlasses panel and `!bee` chat commands. See [oc/BEEPLAN.md](oc/BEEPLAN.md).

## In-game setup

Hardware: a **tier 2 or better computer** (the mutation table is large) running OpenOS, plus two Adapters.

| Adapter touching | OC component | Used for |
|---|---|---|
| A plain Forestry **Bee House** or **Apiary** | named after the block, e.g. `tile_for_apiculture_2_name` | mutation list (`getBeeBreedingData()`) |
| An **ME Interface** or **ME Controller** | `me_interface` / `me_controller` | bee stock (`getItemsInNetwork()`) |

The GT Industrial Apiary does **not** expose breeding data. The housing can be empty; it is only used as an API handle.
Run `components` in OpenOS to confirm both show up. On GTNH 2.9 the bee house is **not** listed as `bee_housing`: OC names an Adapter's component after the block unless a driver supplies a name, and the Forestry driver doesn't. `beedump` therefore finds it by its `getBeeBreedingData` method.

### Getting the script onto the computer

- **With an Internet Card:** see [WRITEUP.md](WRITEUP.md). `beeupdate BenFRC5147/beeplanner` installs every program and keeps them up to date.
- **Singleplayer:** on the OC computer run `mkdir /home` (if needed) and `touch /home/x`. Then find the folder that contains `x` under
  `saves/<world>/opencomputers/<filesystem-uuid>/home/` and copy `oc/beedump.lua` there.
  On macOS the Prism Launcher instance lives under `~/Library/Application Support/PrismLauncher/instances/<instance>/.minecraft/`.
- **Server:** paste it with `edit beedump.lua` (Insert or middle-click pastes the clipboard), or use `pastebin get` if the internet card can reach out.

### Commands

```
beedump                    -- writes bee_mutations.json, bee_stock.json and bee_genes.json to /home
beedump /mnt/abc           -- writes to another folder (e.g. a floppy)
beedump /home stock        -- refresh only the stock file
beedump /home mutations    -- refresh only the mutation file
beedump /home genes        -- refresh only bee_genes.json (gene samples and templates)
```

If a component is missing, copy `oc/beediag.lua` over too and run `beediag`. It lists every component the computer sees and the free memory.
If it finds the bee housing, it also calls `getBeeBreedingData()` once and prints the mutation count and the raw structure of one entry (look for `uid` under `allele1` and `result`), and, if the driver has `listAllSpecies()`, the species count and how many names repeat.

The files land in the same `.../opencomputers/<filesystem-uuid>/home/` folder.

**Gene samples** are read from ME, and from any inventory beside an OC **Transposer** (for a filing cabinet that isn't on ME, put a Transposer against it). `python3 -I tools/genes.py bee_genes.json` lists the samples you hold by chromosome and what each template contains.
On a server, use `pastebin put /home/bee_stock.json` if the internet card is allowed out.

## Using the page

Open `web/index.html` in a browser, or use the published artifact. Drop both JSON files onto the "Load your data" box, or paste their contents.
Then add targets. The page remembers the data and settings in `localStorage`.

- **Multiplier:** scales every mutation chance (frames, Gendustry, alveary). Chances cap at 100%.
- **Conditions you can meet:** every requirement in your data, grouped as foundation blocks, dimensions, biomes, temperature, humidity, time/moon/date and machines.
  Tick the ones you can already provide. "Needed by this plan" at the top lists just the current route's requirements; the filter box searches all of them.
  "Better success during…" lines are bonuses, not requirements. Contributor credits ("Inspired by …") that GTNH mixes into the list are dropped.
- **Conditions you haven't marked as met:** *Ignore them* (plan on chance alone), *Penalise* (+50 attempts per unmet condition, so routes you can already run win when they're close), or *Never use those mutations*.
  In the steps, met conditions show green with a ✓ and unmet ones in red.
- **Princesses:** a cross needs a princess (or queen) of one parent and drones of the other, so two drone-only species are never crossed.
  When neither parent has a princess, the plan gets one the cheapest way: by breeding that species again (a mutation gives its princess),
  or, for species no mutation makes, by breaking a hive. Each step marks its princess side with ♀.
  Steps that only exist to get a princess say "you have drones of X; this gets its princess", and hives to break are listed under "Get from hives first".
- **Climate:** a step that needs a temperature or humidity shows whether its princess (♀) can work there. Her range is her species' native climate (from `beedump`'s species list) widened by her temperature and humidity tolerance genes.
  For princesses you hold, the genes are read from the ME stack's NBT, analysed or not ("your princess: Both 2 temp"). A princess you'd breed new gets her species' default genes: GregTech bees are checked with their real defaults ("species default genes: Down 1 temp"), others with no tolerance, marked "default genes unknown".
  When she can't reach it, the line says how much tolerance to imprint or breed in ("needs Down 2 temperature"). The planner also prefers the parent that can tolerate the climate as the princess side (+25 attempts for one that can't; not counted in the shown total).
- **Which bees make…:** type a material or item to see every GregTech bee that drops it, best chance first, with what else it makes, how many steps away it is and a button to add it as a target. Bees whose *combs* turn into it are listed after those ("through its Energy Comb"), and the comb's own recipes are shown underneath. Chances are the base chance per production cycle.
- **Makes / Lives in:** each step also says what the new bee produces and the climate it can work in with its default genes, in biome numbers. Products marked `*` are specialties: Forestry only gives them when the housing is *exactly* the species' native climate (tolerance doesn't count), and for nine late bees (Xenon, Europium, Infinity…) only a Mega Apiary gives them. Bees from other mods say "products not known yet".
- **Princesses get used up:** a successful mutation turns the princess into the new species, so each time a species is the princess side you need another princess of it. The planner counts what you hold (princesses + queens per species, from your stock) and walks the plan in order: each step uses one princess and gives one of its result.
  When one runs out it swaps sides if the other parent has a princess to spare, otherwise it adds steps for another one first (the cheaper of breaking a hive or breeding it again; marked "another X princess"). A step with no way to get one is flagged so you can bring your own (hive, Swarmer).
  Extra princesses count in the attempt total, so with several targets the cheaper order wins. Route choice itself is still made per target and then corrected, so it's a heuristic, not optimal.
- **Hybrids:** which species a bee shows depends on dominance, not on which gene comes first, so the planner takes the shown species from the ME label (a "Uranium Princess" whose first gene is Emerald counts as Uranium). Forestry pairs one parent's first species gene with the other's second, picked at random, so a hybrid parent leaves about half the attempts unable to mutate. The solver counts a step whose princess or drones you only hold as hybrids as twice the attempts, and steps say when to use your pure bees, or that you need to breed pure ones first.
- **Breed in:** each step lists up to four biomes that suit its princess and the mutation's climate and biome conditions, with their page in Witchery's Book of Biomes (Extended Edition) for GTNH 2.9.0. A `?` after a page means it hasn't been checked in game. The full list is in `BIOME_BOOK.md`; after correcting a page there, run `python3 tools/biomes.py` to update the planner. The line is about the biome only: a required dimension still applies.
- **Biome numbers:** a step that needs a climate also shows the biome numbers behind it, using Forestry's cut-offs: temperature Icy ≤0.00, Cold to 0.35, Normal to 0.85, Warm to 1.00, Hot above 1.00, and Hellish only in Nether-type biomes; humidity Arid below 0.30, Normal 0.30 to 0.85, Damp above 0.85.
- **Drones are used up too:** every attempt mates the princess with one drone, so a step of ~n attempts needs ~n drones of its drone side. Counts come from your stock (a species added by hand counts as plenty); a species you breed starts with 2 drones, a hive with 1. When a step would run short, a **Multiply X drones** step is put in where you still hold an X princess: breed the pure pair over and over, each round giving back the princess and as many drones as her fertility gene says (read from the ME NBT; 2 for a bred one), for the 1 it uses. If there's no princess to do that with, a hive is broken for one, or the step says how many drones you're short. Drones that failed attempts leave behind aren't counted, so this errs on the safe side; a couple short is let pass.
- **Copy image / Copy text:** *Copy image* puts one PNG on the clipboard: title, the route graph and every step with its conditions, princess and climate notes, at 2x resolution and in the page's light or dark theme (wide routes get their steps in columns). Browsers that can't copy images download `bee-route.png` instead. *Copy text* copies the plain numbered list.
- **Cost of breaking a hive:** how many breeding attempts a hive princess is worth to you (default 30). Raise it to prefer re-breeding.
- **Species that share a name:** some mods register different species with the same display name (two Diamonds, two Certus). When the mutation file has species IDs, these become separate species labelled by mod, e.g. "Diamond (GT)". AE2 reports bees by label only, so for a shared name in your ME stock the page asks which species you hold (check with the analyser). Until you choose, that stack isn't counted. Older dumps without IDs keep the names merged; if the file has a species list, the page warns about them.
- **Hybrids and exact species:** if the server lets OpenComputers read item NBT (`allowItemStackNBTTags`, on in this GTNH setup), `beedump` writes each ME stack's NBT and the page reads the bee's genome from it: the exact species (so "Lapis Drone" lands on Lapis (GT) or Lapis (Extra Bees) without asking) and the inactive species, so hybrids are flagged "N hybrid". Stacks without NBT fall back to the label and, for shared names, the picker.
- **Can't reach yet:** "its parents can't be bred" means the species has a recipe you can't reach yet. "No mutation makes it" means you get it from a hive.

### How the planner scores routes

The cost of a step is the expected attempts for one success, `100 / min(100, chance × multiplier)`. By default **Every mutation succeeds (Frame of Frenzy)** is ticked: every chance counts as 100%, so each step is one attempt and the plan picks the route with the fewest steps (conditions, climate and princesses still count). Untick it to plan with the real chances and the multiplier.
A route costs the sum over its **distinct** mutations, so a shared ancestor is paid for once.
The solver is a generalised Dijkstra over princesses and drones as separate items: A × B → R needs (A's princess and B's drones) or (A's drones and B's princess) and gives R's princess; a princess gives her species' drones; a hive species' princess costs the hive setting. Each item carries the set of steps in its route.
With several targets it breeds them in a greedy order and treats everything already bred as free.
With up to 6 targets it also tries each target first and keeps the cheapest total.
The exact problem is NP-hard (it's a min-cost hyperpath / Steiner problem), so this is a heuristic.
It is exact for tree-shaped routes, and the tests cover the shared-ancestor cases that the old `cost(a)+cost(b)` sum got wrong.
The displayed total is attempts without the avoid penalty.

## Tests

One-time setup on macOS (Apple Silicon is fine):

```bash
python3 -m pip install --user hererocks
python3 -m hererocks .lua53 -l5.3 -rlatest
python3 -m hererocks .lua52 -l5.2 -rlatest
npm install
npx playwright install chromium
```

| Command | What it does |
|---|---|
| `npm run test:lua` | Runs `beedump.lua` against mocked OC `component`/`filesystem` (`tests/mock/`) on Lua 5.2 and 5.3. Covers 16 return-shape scenarios (flat, nested, `n` fields, map-keyed, name tables, missing `individual`, `pcall` failures, nasty strings, 1,234 mutations). Validates every file with `json.tool` and `tests/check_contract.py`. Then runs `oc/beeplan.lua` against a fake GPU, keyboard, glasses and chat box, and reloads it under the in-game memory limit (needs a C compiler; see `oc/BEEPLAN.md`). |
| `npm test` | Node planner tests. Extracts `<script id="core">` from `web/index.html`, so the page stays one file. |
| `npm run test:parity` | Plans every breedable species with both the page's engine and the Lua port (`oc/beecore.lua`), on Lua 5.2 and 5.3, and checks that the routes match. |
| `npm run test:e2e` | Headless Chromium: loads `tests/fixtures/mock_*.json` into the page, checks the plan, console errors and layout at 1280px and 380px. Screenshots go to `tests/out/`. |

Check a real dump against the JSON contract:

```bash
python3 -I tests/check_contract.py --files tests/fixtures/real_mutations.json tests/fixtures/real_stock.json
```

## Updating the bee data for a new pack version

Products, default genes and comb outputs of the 189 GregTech bees are baked into the page's `beedata` block (now from GregTech 5.09.54.265, GTNH 2.9.0). To rebuild it, pass the version from the gregtech jar's file name, the instance's `GregTech.lang` and the core mod jar:

```bash
python3 tools/beedata.py 5.09.54.265 path/to/.minecraft/GregTech.lang path/to/mods/GTNewHorizonsCoreMod-2.9.99.jar
```

It reads GregTech's source at that version from GitHub and stops with a message if it meets anything it doesn't know, rather than guessing.

## Verified against a real GTNH 2.9 dump

`tests/fixtures/real_*.json` come from one `beedump` run on a 2 MB tier 3 computer (with species IDs).

- **Bee house component name:** named after the block (`tile_for_apiculture_2_name`), not `bee_housing`. `beedump` finds it by method.
- **Mutations:** 543 entries covering 449 species once shared names are split. Common alone has 72 recipes (one per pair of hive species).
  Chances run from 0.1% to 60% and are already percentages.
- **Conditions:** plain English sentences, e.g. `Requires Icy temperature.`, `Required Dimension End`, `Requires Block of Platinum as a foundation.`
- **Stock:** AE2's `getItemsInNetwork` gives no `individual` table, but every bee stack has `tag`: the item's NBT, gzip-compressed (the server allows OC to read NBT). It holds `Genome.Chromosomes`, whose slot 0 has the active and inactive species UIDs.
  A Database upgrade also works: `me.store()` a stack into it and `database.get()` returns the full `individual` (species UIDs, tolerances, every gene), but only a few stacks at a time.
- **Name matching:** of 79 stock names, 72 match a species exactly and 7 are shared names (the page asks which variant).
- **Shared names:** 12 names belong to two species each: Amber, Certus, Diamond, Emerald, Fluix, Lapis, Lime, Mystical, Ruby, Sapphire, Unstable and Water (GT vs Extra Bees, Magic Bees or Gendustry). `getBeeBreedingData()` returns names only, so it can't tell them apart.
  The bee house driver also has `listAllSpecies()` (name, UID, temperature, humidity for 428 species) and `getBeeParents(uid)`, which returns just that species' recipes with the parents' UIDs. `beedump` builds the mutation list from those, and adds by name anything they miss. On the real dump all 543 recipes came back with IDs.
- **Performance:** six of the deepest reachable targets plan as a 56-step route in about 60 ms.

## Backlog

- In-game `beedump plan <target>` mode that prints a route without the page.
