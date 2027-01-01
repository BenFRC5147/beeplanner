# GTNH bee tools
> **Read this first:** this was entirely vibecoded. An AI assistant (Claude) wrote all of the code and docs, and I reviewed it only minimally. It runs in my game, but that's all the testing it has had. Keep backups of your bees, and try a command with `dry` before letting it move anything.

OpenComputers programs for GregTech: New Horizons 2.9. They plan a breeding route to any species, and can run the machines: breed, sample, cross in the Mutatron, and make templates.
- `beeplan`: the planner, with Plan, Biomes, Checklist and Breeding views.
- `beedump`: reads your mutations, bees and genes for beeplan.
- `beecheck`: checks the machine setup.
- `beeloop`: runs the machines. beeplan's Breeding view runs it too.
- `beecraft`: optional, on a robot: crafts species templates.

**Install**, with an Internet Card:
```
wget -f https://raw.githubusercontent.com/BenFRC5147/beeplanner/main/oc/beeupdate.lua /home/beeupdate.lua
beeupdate BenFRC5147/beeplanner
```
After that, beeplan updates itself when it starts.

## Setup
- A tier 3 computer: T3 CPU, 2× T3.5 RAM, T3 screen.
- An **Adapter** on a plain Forestry **Bee House**, for the mutation list.
- An **Adapter** with a **Database Upgrade** on a full-block **ME Interface** on your bee network.
- One **Transposer**, cabled to the computer, touching that Interface, an **Imprinter**, a GT **Industrial Apiary** (Plains, Seal and Night upgrades, no Automation), a **Sampler** and a basic **Mutatron** (first picture).
- In ME: Labware, Blank Gene Samples, and one **utility template**: a template with no species gene, with
```
Lifespan Shortest      Fertility 4
Temperature Both 3+    Humidity Both 1+
Nocturnal, Tolerant flyer, Cave dwelling
Flowers (vanilla)      Effect None
```
Two flowers alleles both show as "Flowers". If beecheck says it lacks flowers Vanilla, use the other one.

Then run `beecheck`, fix every `[FIX]`, and run `beeloop setup` once.

## Optional: a robot that crafts templates
ME can't autocraft species templates, so a robot does.
- A second **Transposer** touching a **Genetic Transposer**, the **robot** (on top or underneath), and a second **ME Interface**, with an Adapter touching it (second picture).
- The robot: Crafting and Inventory Upgrades, tier 1 screen, keyboard, OpenOS, an Internet Card. A **Charger** touching it, with a redstone signal.
- On the robot: the same `wget`, then `beeupdate robot BenFRC5147/beeplanner`.
- In ME: blank Genetic Templates.

## Commands
- `beeplan`: type a bee and Enter to plan a route. Tab switches views. F7 makes the target, F8 samples a bee.
- `beecheck`: checks the setup.
- `beeloop <bee> 20`: breeds 20 purebred drones.
- `beeloop <bee> 20 sample`: then samples until the species gene is held. `beeloop all 20 sample` does every species.
- `beeloop make <bee> 20`: crosses it in the Mutatron, then breeds and samples it.
- `beeloop route <bee> 20`: makes every species on the way to one.
- `beeloop template all`: the robot crafts every missing species template.
- `beeloop` alone carries on. **Q** stops after the current bee.

**Options**, after any command:
- `dry`: show the plan, move nothing.
- `lose=N`: princesses the Imprinter may kill before it stops (default 1).
- `keep=N`: drones always left alone (default 1, 5 when sampling).
- `tries=N`: Mutatron attempts per step (default 3).
- `hand`: cross pairs that can give several bees yourself; the Mutatron picks at random.
- `risk`: allow imprinting a species' last princess.
