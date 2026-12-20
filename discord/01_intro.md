# GTNH bee tools
> **Read this first.** This was entirely vibecoded: an AI assistant (Claude) wrote all of the code, the tests and these docs. I reviewed it only minimally. I've used it in my own game, but that's the only checking it has had. Expect bugs, keep backups of your bees, and look at a command's `dry` run before letting it move anything.

OpenComputers programs for breeding bees in GregTech: New Horizons 2.9.x. They plan a route to a species, and can run the machines from an in-game computer: breed, sample, cross in the Mutatron, and make gene templates.

**The programs**
- `beedump`: reads the mutation list, your bee stock and your gene samples into files for beeplan.
- `beeplan`: the planner, with Plan, Biomes, Checklist and Breeding views. Optional glasses panel and `!bee` chat.
- `beecheck`: checks the machine setup.
- `beeloop`: runs the machines: breeds, samples, uses the Mutatron, makes templates. beeplan's Breeding view runs it too.
- `beeupdate`: installs and updates all of these from GitHub.
- `beecraft`: optional, on a robot. Crafts species templates.

**Installing** (needs an Internet Card):
```
wget -f https://raw.githubusercontent.com/BenFRC5147/beeplanner/main/oc/beeupdate.lua /home/beeupdate.lua
beeupdate BenFRC5147/beeplanner
```
After that, `beeupdate` gets the newest version, and beeplan checks for one each time it starts (not while a breeding run is unfinished). `beeupdate off` stops that.
