**3. Optional: a robot that crafts species templates** (picture below)
ME autocrafting can't make species templates (its patterns are tied to exact items), so a robot does it.
- **A second Transposer**, anywhere on the computer's network, touching:
  - a Gendustry **Genetic Transposer** (powered);
  - the **robot**, directly above or below. Its left and right sides don't reach its inventory;
  - an **ME Interface** on the bees' ME network, with **its own Adapter** and an ME channel.
- **The robot**, built in the Electronics Assembler: Crafting Upgrade, Inventory Upgrade, a **tier 1** screen (other tiers don't fit), keyboard, graphics card, CPU, memory, Lua BIOS, and a hard disk with OpenOS. Add an Internet Card if it should update itself. A **Charger** next to it, with a redstone signal.
- On the robot: `beeupdate robot BenFRC5147/beeplanner` installs `beecraft` and starts it on boot.
- In the bees' ME system: **blank Genetic Templates**. Each species template uses one, plus one blank sample.

`beecheck` should then print "the robot crafts templates: …". Without the robot, `beeloop` pauses and asks you to craft.
