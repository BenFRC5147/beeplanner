## How it works, briefly
- **Planning.** beeplan finds the cheapest route from the bees you hold to a target. Each step shows the cross, the chance, the conditions, and the Book of Biomes pages the new princess can live in.
- **Moving one exact bee.** The computer copies the exact item (NBT included) into the Database Upgrade, tells the ME Interface to stock it, and the Transposer moves it into a machine. Leftovers always go back to ME.
- **Breeding.** A bee goes into the apiary only if her effect is harmless and she can work there. If not, she's imprinted with the utility template first. A species' last princess is never imprinted unless its template is held, or you allow it with `risk`.
- **Sampling.** The Sampler gives one random gene out of 13, so it samples drones one at a time until the species gene appears, keeping a reserve and breeding more when needed.
- **Routes.** A route is worked out again after every step from what's held. Ignoble bees are used to breed drones. If the goal ends up without a pristine princess, a marked spare is imprinted with its template.
- **Templates.** With the robot, the Genetic Transposer copies the utility template and the species sample, and the robot crafts the two copies into a species template. Both originals are kept. During a run this happens as soon as a gene is gained.
- **Restarts.** Every step is chosen from what ME holds, plus a small state file. After a restart, `beeloop` empties the machines, finishes what was under way, and carries on.
