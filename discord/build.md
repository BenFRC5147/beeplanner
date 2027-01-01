# Building the bee machines
This is my build, block for block (first picture). Power, pipes and decoration are left out. Every block listed is needed; where things sit around the Transposer doesn't matter, only what touches what.

**Layer 1 (bottom)**
- **Mutatron** (basic), directly under the Transposer. Pipe power and mutagen into it from the side.

**Layer 2**
- **Transposer** in the middle. It touches six blocks: the Mutatron below, the Imprinter above, and the Sampler, ME Interface, Industrial Apiary and OC cable around it.
- **ME Interface**, a full block, on the bee network.
- **Adapter 1**, touching the ME Interface, with a **Database Upgrade** inside. It also touches the Computer, which connects it.
- **Computer** (tier 3 case), with **Adapter 2** on its other side, touching a **Bee House**. The Bee House can be empty: it only gives the mutation list.
- **Industrial Apiary** in front of the Transposer, with open sky above it, a roof that keeps rain off (glass works), and Plains, Seal and Night upgrades.
- **OC cable** on the Transposer's last side, joining it to the computer.

**Layer 3**
- **Imprinter**, on top of the Transposer.
- The **screen**, 3 wide and 2 high, with a keyboard.

When it's built, run `beecheck`. It names every machine it finds and the side it's on, and prints `[FIX]` for anything missing.

## Optional: the robot that crafts templates
A second **Transposer**, cabled to the computer, touching (second picture):
- the **robot**, on top of it or underneath. The robot's left and right sides don't reach its inventory;
- a powered **Genetic Transposer**;
- a second **ME Interface** on the bee network, with an **Adapter** touching it and an ME channel.

Then a **Charger** touching the robot, with a redstone signal (a lever on it is enough).

When it's built, `beecheck` should print "the robot crafts templates: …".
