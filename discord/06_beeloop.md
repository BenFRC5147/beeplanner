**beeloop**
**Q** stops after the current bee. `beeloop` alone carries on an unfinished run.
- `beeloop <bee> 20`: breeds until 20 purebred drones are held.
- `beeloop <bee> 20 sample`: then samples drones until the species gene is held.
- `beeloop all 20 sample`: does that for every species held without its gene.
- `beeloop make <bee> 20`: crosses a held pair in the Mutatron, then breeds and samples the new species.
- `beeloop route <bee> 20`: makes every species on the way to one, step by step.
- `beeloop restore <bee> 20`: brings a lost species back by imprinting its template on a spare princess.
- `beeloop template <bee>, <bee>`: the robot crafts those species templates. `all` does every sample without one.
- `beeloop spare <bee>, <bee>`: which species' princesses may be turned into others. Replaces the whole list; `none` clears it.
- `beeloop setup`: asks again about flowers, sky and night.
