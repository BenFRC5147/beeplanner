# Handoff: GTNH bee route planner

Read this file first. It holds the project's goal, its current state, what is known about the in-game APIs, and how to test without Minecraft.

## Goal

The project gives a GregTech: New Horizons (Minecraft 1.7.10) player the cheapest breeding route from the bee species in their AE2 ME system to a set of target species.

It has two parts. Both run with stock GTNH mods; no server-side mod is needed.

1. **`oc/beedump.lua`** is an OpenComputers Lua program that runs in-game. It reads Forestry's mutation registry and the ME network's bee stock, then writes two JSON files.
2. **`web/index.html`** is a single self-contained page. The user loads the two JSON files into it and gets an ordered breeding plan, plus a graph of the route.

The user is an experienced IT admin who plays GTNH. Be direct and technical with him.

## Current state

Both files were written in one chat session and **have never run in-game or in a Lua interpreter**. The JS passed `node --check` and nothing more. Treat both files as a first draft.

- The page is also published as a claude.ai artifact (a hosted page). It must stay a **single HTML file** with inline CSS and JS. Its content security policy blocks every network fetch. Libraries may load only from cdnjs.cloudflare.com, cdn.jsdelivr.net/npm or unpkg.com. Google Fonts are allowed. The `download` attribute does not work in the viewer, so the page offers copy-to-clipboard instead.
- The page keeps the loaded data and settings in `localStorage`, wrapped in try/catch.
- The page has no build step. Keep it that way unless there's a strong reason.

## JSON contract (keep both sides in sync)

`bee_mutations.json`
```json
{"version":1,"mutations":[{"a":"Forest","b":"Meadows","result":"Common","chance":15,"conditions":["..."]}]}
```
`bee_stock.json`
```json
{"version":1,"bees":[{"role":"drone|princess|queen","label":"Forest Drone","size":8,"analyzed":true,"active":"Forest","inactive":"Forest"}]}
```
The page also accepts the raw `getBeeBreedingData()` field names: `allele1`, `allele2`, `result`, `chance`, `specialConditions`.

## Facts about the in-game APIs

These come from source code and from projects that use the same calls. Each still needs checking against real output.

- **Mutation data.** It comes from `getBeeBreedingData()` on an Adapter-wrapped bee housing. **Verified in GTNH 2.9:** the component is named after the block (`tile_for_apiculture_2_name` for the Bee House), not `bee_housing`, so scripts must find it by method. `component.methods()` returns `name -> isDirect` (false here), so test `~= nil`. The source is `li/cil/oc/integration/forestry/DriverBeeHouse.java` in the OpenComputers repo (the GTNH fork is similar).
  - Each entry is a map with `allele1`, `allele2`, `chance`, `specialConditions` and `result`.
  - The allele values are display **names** from `IAllele.getName()`, not UIDs. **Verified:** 12 names are shared by two species, so `beedump` instead calls `getBeeParents(uid)` for each species from `listAllSpecies()`; that returns parents as tables with `name`, `uid`, `temperature` and `humidity`.
  - Java returns `Object[]{set}`. In Lua this should come back as the set itself, but the script also unwraps one extra level of nesting just in case.
- **The GT Industrial Apiary does not expose breeding data.** A plain Forestry Bee House does. This is per the README of github.com/v3rysp3d/GTNH-Auto-Bees (MIT licence).
- **Stock.** It comes from `getItemsInNetwork({name=...})` on `me_interface` or `me_controller`. The bee item IDs are `Forestry:beeDroneGE`, `Forestry:beePrincessGE` and `Forestry:beeQueenGE`.
  - OC's Forestry item converter *may* add an `individual` table holding `isAnalyzed`, `active.species` and `inactive.species`. Its exact shape is **unverified**. The current code falls back to the item label minus " Drone", " Princess" or " Queen".
- **Chance units.** Forestry chances are percentages (15 = 15%). The page auto-detects 0–1 fractions and scales them to percentages.
- **`specialConditions`.** Expected to be human-readable strings. Unverified.
- **OC internet card.** It blocks private and LAN addresses by default (`internet.blacklist` in the OC config). This only matters if a future version sends data over HTTP.
- **Memory.** The full mutation table is large. Write it out item by item, never as one big string. Recommend at least a tier 2 computer.

## Known weaknesses and backlog

1. **Planner optimality.** `solve()` is a Knuth-style generalised Dijkstra on an AND-graph (a mutation needs both of its parents). Cost(result) = cost(a) + cost(b) + 100/effective_chance, where effective_chance is the base chance times the multiplier, capped at 100.
   - When two branches share an ancestor, its cost is counted twice. That can pick a slightly worse route.
   - `plan()` removes duplicate steps from the final list, but the route choice is already made by then.
   - Consider an exact or improved approach, such as iterative re-costing with the shared ancestors already paid for. Compare against `src/graph.lua` in GTNH-Auto-Bees.
2. **Species-name matching** between stock and mutations. Needs real data. The page already lists stock names that aren't in the mutation list.
3. **Hybrids.** Only `active` is used. Consider flagging stacks where active ≠ inactive, since those aren't pure breeding stock.
4. **Conditions.** These are shown as text only. Possible next steps: group them by type (biome, temperature, humidity, foundation block, dimension, time), and let the user say which ones they can already meet.
5. **Wild-only species.** Species that no mutation produces (they come from hives) should be marked "obtain from hive" separately from "unreachable".
6. **Optional OC extras:** a `beedump` mode that prints a plan in-game, and an `os.sleep(0)` yield in the stock loop when the network holds a lot of bees.

## How to test without Minecraft

Nobody can run the real game in this environment. Test at three levels.

### 1. Lua unit tests with mocked OC modules
- Install Lua 5.3: `apt-get install lua5.3`. OC's default architecture is Lua 5.3, and the code should also run on 5.2.
- Write `tests/mock/component.lua` and `tests/mock/filesystem.lua`, and put them on `package.path` ahead of everything else.
  - `component.list(kind)` returns an iterator over fake addresses.
  - `component.proxy(addr)` returns a fake `bee_housing` with `getBeeBreedingData()` and a fake `me_interface` with `getItemsInNetwork(filter)`.
  - Stub `os.sleep`.
- Cover these return shapes:
  - a flat set
  - a set nested one level deeper
  - arrays with an `n` field
  - names returned as tables (`{name=...}`)
  - missing `individual`
  - `pcall` failures
  - strings containing quotes, backslashes and control characters (to test the JSON escaper)
- Validate the output with `python3 -m json.tool`, and check it against the contract above.
- Optional: run the script in OCEmu (github.com/zenith391/OCEmu). It doesn't have the Forestry or AE drivers, so you'll still need the mocks.

### 2. Planner logic tests
- Move the pure functions (`setMutations`, `setStock`, `owned`, `solve`, `plan`) into one block that can also be loaded under Node, for example by reading them out of `index.html` in a test harness. Don't split the page into several files.
- Test cases:
  - the sample graph that ships in the page
  - a target that's already owned
  - an unreachable target
  - a self-mutation where a == b
  - zero-chance mutations
  - multiplier capping at 100
  - avoid-conditions changing which route is picked
  - a shared-ancestor case that demonstrates backlog item 1
- End-to-end: load the fixtures into the page with Playwright (Python or Node), check the rendered steps and that the console has no errors, and take screenshots at 1280px and 380px wide.

### 3. Real-data fixtures (needs the user)
The real output can only be captured in-game, by the user running `beedump` once. Put the files in `tests/fixtures/real_mutations.json` and `real_stock.json`. Then:
- re-run the planner tests against them
- report any stock names that don't match
- check the mutation count; GTNH should have well over 1,000 mutations

If the fixtures aren't there yet, build everything against mocks. Then write the user a short checklist of exactly what to run in-game and what to paste back.

## Definition of done

- `beedump.lua` passes the mock tests on both Lua 5.2 and 5.3, and its output passes the JSON contract check.
- The planner tests pass. The shared-ancestor weakness is either fixed or documented with a test.
- Playwright loads the fixtures with no console errors, and the layout works at 380px and 1280px.
- `web/index.html` is still a single self-contained file.
- `README.md` covers the in-game setup (Adapters, components, commands, where the files land), how to load files into the page, and how to run the tests.

## In-game setup (for the README)

- Adapter touching a Forestry Bee House or Apiary: provides `bee_housing`.
- Adapter touching an ME Interface or ME Controller: provides `me_interface` or `me_controller`.
- Commands:
  - `beedump`: writes both files to `/home`.
  - `beedump <dir>`: writes them to another folder.
  - `beedump <dir> stock`: refreshes only the stock file.
- Where the files land in singleplayer: `saves/<world>/opencomputers/<filesystem-uuid>/home/`.
- On a server: `pastebin put <file>` if the internet card is allowed out.
