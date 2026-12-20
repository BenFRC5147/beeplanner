## Optional: the robot that crafts templates
A second set, which can be anywhere on the computer's OC network (the picture).

**Layer 1 (bottom)**
- **OC cable** under Transposer 2, running to the computer.
- **ME cable** under ME Interface 2, joining the bee network.

**Layer 2**
- **Transposer 2**. It touches ME Interface 2, the Genetic Transposer, the robot above and the OC cable below.
- **ME Interface 2**, beside it, on the bee network.
- **Adapter 3**, touching ME Interface 2. It must be its own Adapter, and the Interface needs an ME channel.
- **Genetic Transposer**, in front of Transposer 2, powered.

**Layer 3**
- **Robot**, on top of Transposer 2. Its left and right sides don't reach its inventory, so it goes above or below.
- **Charger**, touching the robot, with a **lever** on it turned on.

When it's built, `beecheck` should print "the robot crafts templates: …".
