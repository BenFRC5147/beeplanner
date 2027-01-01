# GTNH bee tools: writeup

> **Read this first.** This project was entirely vibecoded: an AI assistant (Claude) wrote all of the code, the tests and
> the docs. I reviewed it only minimally. I've used it in my own game, but that's the only checking it has had. Expect bugs,
> keep backups of your bees, and look at a command's `dry` run before letting it move anything.

OpenComputers programs for breeding bees in GregTech: New Horizons 2.9.x. They plan a route to a species, and can run the
machines from an in-game computer: breed, sample, cross in the Mutatron, and make gene templates.

## The programs

| Program | Runs on | What it does |
|---|---|---|
| `beedump` | the computer | Reads the mutation list, your bee stock and your gene samples into three files for beeplan. |
| `beeplan` | the computer | The planner, with Plan, Biomes, Checklist and Breeding views. Optional glasses panel and `!bee` chat. |
| `beecheck` | the computer | Checks the machine setup. |
| `beeloop` | the computer | Runs the machines: breeds, samples, uses the Mutatron, makes templates. beeplan's Breeding view runs it too. |
| `beeupdate` | the computer, the robot | Installs and updates all of the above from GitHub. |
| `beecraft` | the robot | Optional. Crafts species templates for `beeloop`. |

## Installing
The computer needs an **Internet Card**. Fetch the installer once, then let it get the rest:

```
wget -f https://raw.githubusercontent.com/BenFRC5147/beeplanner/main/oc/beeupdate.lua /home/beeupdate.lua
beeupdate BenFRC5147/beeplanner
```

After that, `beeupdate` gets the newest version, and **beeplan checks for one each time it starts** (not while a
breeding run is unfinished). `beeupdate off` stops that. Without an Internet Card, copy the files from `oc/` by hand.

## Setup

### 1. Planning only
- A tier 2 or better computer with OpenOS. For beeplan: T3 CPU, 2× T3.5 RAM, and a T3 screen for the wide layout.
- An **Adapter** touching a plain Forestry **Bee House or Apiary**. It can be empty; it's only used for the mutation list.
- An **Adapter** touching a full-block **ME Interface** on the network that holds your bees.
- Run `beedump`, then `beeplan`.

### 2. Running the machines
All of these touch **one Transposer**, which is cabled to the computer:
- the same **ME Interface** as above;
- a Gendustry **Imprinter**;
- a GregTech **Industrial Apiary**, with Plains Emulation, Seal and **Night** upgrades, and **no** Automation upgrade;
- a Gendustry **Sampler** (for sampling);
- a basic Gendustry **Mutatron**, with power and mutagen piped in (for making species). The Advanced Mutatron won't work
  with this setup.

Also:
- a **Database Upgrade** in an Adapter;
- in the bees' ME system: Genetics **Labware**, **Blank Gene Samples**, and one **utility template** (below);
- a roof over the apiary that keeps rain off (glass is fine), and the flowers `beeloop setup` asks about.

Run `beecheck` and fix every `[FIX]` line. Then run `beeloop setup` once, and `beeloop spare …` to choose which species'
princesses may be turned into others.

**The utility template** is a Genetic Template with no species gene. Every bee that needs it is imprinted with it so that
she works in the apiary and her drones stack.

| Chromosome | Needed | Also accepted |
|---|---|---|
| Species | none: it must not have one | |
| Lifespan | Shortest | |
| Fertility | Maximum (4) | |
| Temperature tolerance | Both 3 | Both 4, Both 5 |
| Humidity tolerance | Both 1 | Both 2 to Both 5 |
| Nocturnal | True | |
| Tolerant flyer | True | |
| Cave dwelling | True | |
| Flowers | Flowers (vanilla) | |
| Effect | None | |
| Speed, Territory, Flowering | anything | |

### 3. Optional: a robot that crafts species templates
ME autocrafting can't make species templates (its patterns are tied to exact items), so a robot does it.
- **A second Transposer**, anywhere on the computer's network, touching:
  - a Gendustry **Genetic Transposer** (powered);
  - the **robot**, directly above or below the Transposer. The robot's left and right faces don't reach its inventory;
  - an **ME Interface** on the bees' ME network, with **its own Adapter** and an ME channel.
- **The robot**, built in the Electronics Assembler: Crafting Upgrade, Inventory Upgrade, a **tier 1** screen (other tiers
  don't fit), a keyboard, a graphics card, CPU, memory, a Lua BIOS EEPROM, and a hard disk with OpenOS. Add an Internet Card
  if it should update itself. Put a **Charger** next to it, with a redstone signal.
- On the robot: `beeupdate robot BenFRC5147/beeplanner` installs `beecraft` and starts it on boot. Without an Internet Card, copy
  `beecraft.lua` to `/home` and add the line `beecraft` to `/home/.shrc`.
- In the bees' ME system: **blank Genetic Templates**. Each species template uses one, plus one blank sample.

`beecheck` should then print "the robot crafts templates: …". Without the robot, `beeloop` pauses and asks you to craft.

## Command cheat sheet

### beedump
| Command | Does |
|---|---|
| `beedump` | Writes all three files to `/home`. |
| `beedump /home stock` | Rereads only the bee stock (also `mutations`, `genes`). |

### beeplan
| Key | Does |
|---|---|
| type a name, Enter | Adds a target. `?neutron` searches by product; `@hot arid` looks up a climate. |
| Tab | Next view: Plan, Biomes, Checklist, Breeding. |
| F5 / F6 | Rereads stock and genes / everything. |
| F7 | Make the selected target (opens the Breeding view). |
| F8 | Checklist: sample the selected bee. |
| Del | Clears what you typed, or the last target. |
| Q | Stops a run after the current bee, or cancels. |
| F10 | Quits (a run stops after the current bee). |

Chat, with glasses: `!bee`, `!bee next`, `!bee back`, `!bee <bee>`, `!bee route`, `!bee clear`, `!bee climate 95F 90%`, `!bee stop`, `!bee help`.

### beecheck
| Command | Does |
|---|---|
| `beecheck` | Checks the setup and lists what to fix. |
| `beecheck fetch <bee>` | Takes one exact bee out of ME and puts it back. |
| `beecheck run <bee>` | Imprints one princess and runs her in the apiary. Asks before each move. |

### beeloop
**Q** stops after the current bee. `beeloop` alone carries on.

| Command | Does |
|---|---|
| `beeloop <bee> 20` | Breeds until 20 purebred drones are held. |
| `beeloop <bee> 20 sample` | Then samples drones until the species gene is held. |
| `beeloop all 20 sample` | Does that for every species held without its gene. |
| `beeloop make <bee> 20` | Crosses a held pair in the Mutatron, then breeds and samples the new species. |
| `beeloop route <bee> 20` | Makes every species on the way to one, step by step. |
| `beeloop restore <bee> 20` | Brings a lost species back by imprinting its template on a spare princess. |
| `beeloop template <bee>, <bee>` | The robot crafts those species templates. `all` does every sample without one. |
| `beeloop spare <bee>, <bee>` | Which species' princesses may be turned into others. Replaces the whole list; `none` clears it. Or press **Use as spare** in the Checklist. |
| `beeloop setup` | Asks again about flowers, sky and night. |
| `beeloop` | Carries on an unfinished run. |

**Options** go after the command, in any order, for example `beeloop route uranium 20 lose=5 tries=4 dry`.

| Option | Default | What it means |
|---|---|---|
| `dry` | | Shows what it would do, and moves nothing. Use it first. |
| `lose=N` | 1, or 3 per step in a route | How many princesses the Imprinter may kill before the run stops. Each imprint of a princess risks her (20% pristine, 40% ignoble). Raise it if you have princesses to spare. |
| `keep=N` | 1, or 5 when sampling | How many purebred drones of the species are always left, never sampled or crossed. |
| `tries=N` | 3 | How many times a step may run the Mutatron. A new line can be lost before its gene is sampled, and then the pair is crossed again. |
| `spares=N` | 5 | How many spare princesses a run may turn into another species (with that species' template), for example to replace a lost one. Which species count as spares is set with `beeloop spare`. |
| `hand` | off | For pairs that can give several bees, the Mutatron picks at random. With `hand` it imprints a pair and lets you cross it in an apiary or an Advanced Mutatron. `nohand` switches back. |
| `risk` | off | Allows imprinting a species' **last** princess, which is normally refused unless its template is held. `lose=` still limits the deaths. |

## How it works, briefly
- **Planning.** beeplan reads beedump's files and finds the cheapest route from the bees you hold to a target. For each
  step it shows the cross, the chance, the conditions, and the Book of Biomes pages the new princess can live in.
- **Moving one exact bee.** The computer copies the exact item (NBT included) into the Database Upgrade, tells the ME
  Interface to stock it, and the Transposer moves it into a machine. Leftovers always go back to ME.
- **Breeding.** A bee goes into the apiary only if her effect is harmless and she can work there. If not, she's imprinted
  with the utility template first. A species' last princess is never imprinted unless its template is held, or you allow
  it with `risk`.
- **Sampling.** The Sampler gives one random gene out of 13, so it samples drones one at a time until the species gene
  appears, keeping a reserve and breeding more when needed.
- **Mutatron and routes.** A route is worked out again after every step from what's held. Ignoble bees are used to breed
  drones. If the goal ends up without a pristine princess, a marked spare is imprinted with its template.
- **Templates.** With the robot, the Genetic Transposer copies the utility template and the species sample. The robot
  crafts the two copies into a species template, and both originals are kept. During a run this happens as soon as a gene
  is gained.
- **Stopping and restarts.** Every step is chosen from what ME holds, plus a small state file. After a restart, `beeloop`
  empties the machines, finishes what was under way, and carries on.
- **Updates.** `beeupdate` reads a list of files and a version from the repository, and downloads only when the version
  has changed. A file that doesn't download properly keeps its old copy.

## What has and hasn't been tried
- **In my game:** routes to Uranium and Neutronium; a Mutatron run (Prismatic); sampling; a Moon queen working with the
  Night Upgrade; the robot crafting templates on its own and during a route.
- **Only in the simulated tests:** `beeupdate`, restarts at every moment, `sample all`, species that need a block or a date
  at the Mutatron, and most error paths.
- **Not done:** the computer can't swap apiary upgrades or take a parent back out of the Mutatron. Mass-producing pristine
  princesses is still up to you.

More detail is in [oc/BEEPLAN.md](oc/BEEPLAN.md).
