## Setup
**1. Planning only**
- A tier 2 or better computer with OpenOS. For beeplan: T3 CPU, 2× T3.5 RAM, and a T3 screen for the wide layout.
- An **Adapter** touching a plain Forestry **Bee House or Apiary**. It can be empty; it's only used for the mutation list.
- An **Adapter** touching a full-block **ME Interface** on the network that holds your bees.
- Run `beedump`, then `beeplan`.

**2. Running the machines** (picture below)
One **Transposer**, cabled to the computer, touches:
- the same **ME Interface**;
- a Gendustry **Imprinter**;
- a GregTech **Industrial Apiary**, with Plains Emulation, Seal and **Night** upgrades, and **no** Automation upgrade;
- a Gendustry **Sampler**, for sampling;
- a basic Gendustry **Mutatron**, with power and mutagen piped in, for making species. The Advanced Mutatron won't work with this setup.

Also:
- a **Database Upgrade** in an Adapter;
- in the bees' ME system: **Labware**, **Blank Gene Samples**, and one **utility template** (next message);
- a roof over the apiary that keeps rain off (glass is fine), and the flowers `beeloop setup` asks about.

Run `beecheck` and fix every `[FIX]` line. Then run `beeloop setup` once, and `beeloop spare …` to choose which species' princesses may be turned into others.
