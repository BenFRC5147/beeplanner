**beeloop options** go after the command, in any order: `beeloop route uranium 20 lose=5 tries=4 dry`
- `dry`: shows what it would do and moves nothing. Use it first.
- `lose=N` (1; 3 per step in a route): how many princesses the Imprinter may kill before the run stops. Each imprint of a princess risks her (20% pristine, 40% ignoble). Raise it if you have princesses to spare.
- `keep=N` (1; 5 when sampling): how many purebred drones of the species are always left, never sampled or crossed.
- `tries=N` (3): how many times a step may run the Mutatron. A new line can be lost before its gene is sampled; then the pair is crossed again.
- `spares=N` (5): how many spare princesses a run may turn into another species (with that species' template), for example to replace a lost one. Which species count as spares is set with `beeloop spare`.
- `risk` (off): allows imprinting a species' **last** princess, which is normally refused unless its template is held. `lose=` still limits the deaths.
