#!/bin/sh
# On Lua 5.2 and 5.3: run beedump.lua's mock scenarios and validate the JSON it writes, then check
# beeplan's data module, its screens, breeding, and that it survives reloads within the in-game computer's
# memory (tests/lua/memhost.c is a Lua with a memory limit, built here; needs a C compiler).
set -e
cd "$(dirname "$0")/.."
node tools/bundle.mjs > /dev/null
for v in 52 53; do
  LUA=".lua$v/bin/lua"
  [ -x "$LUA" ] || { echo "missing $LUA (see README: hererocks)"; exit 1; }
  OUT="tests/out/lua$v"
  rm -rf "$OUT"; mkdir -p "$OUT"
  "$LUA" tests/lua/run_beedump.lua "$OUT" > "$OUT.log" 2>&1 || { grep -E "CRASH|scenarios" "$OUT.log"; exit 1; }
  tail -1 "$OUT.log"
  for f in "$OUT"/*/*.json; do python3 -m json.tool "$f" > /dev/null || { echo "invalid JSON: $f"; exit 1; }; done
  python3 -I tests/check_contract.py "$OUT"
  "$LUA" tests/lua/run_beeplan.lua "$OUT-beeplan" > "$OUT-beeplan.log" 2>&1 || { grep -E "FAIL|checks|lua:" "$OUT-beeplan.log"; exit 1; }
  tail -1 "$OUT-beeplan.log"
  "$LUA" tests/lua/run_data.lua "$OUT-data" > "$OUT-data.log" 2>&1 || { grep -E "FAIL|checks|lua:" "$OUT-data.log"; exit 1; }
  tail -1 "$OUT-data.log"
  "$LUA" tests/lua/run_beecheck.lua > "$OUT-beecheck.log" 2>&1 || { cat "$OUT-beecheck.log"; exit 1; }
  tail -1 "$OUT-beecheck.log"
  "$LUA" tests/lua/run_beeloop.lua > "$OUT-beeloop.log" 2>&1 || { head -c 6000 "$OUT-beeloop.log"; exit 1; }
  tail -1 "$OUT-beeloop.log"
  "$LUA" tests/lua/run_breed.lua "$OUT-breed" > "$OUT-breed.log" 2>&1 || { head -c 6000 "$OUT-breed.log"; exit 1; }
  tail -1 "$OUT-breed.log"
  "$LUA" tests/lua/run_update.lua "$OUT-update" > "$OUT-update.log" 2>&1 || { cat "$OUT-update.log"; exit 1; }
  tail -1 "$OUT-update.log"
  cc -O2 -I".lua$v/include" -o "$OUT-memhost" tests/lua/memhost.c ".lua$v/lib/liblua$v.a" -lm
  "$OUT-memhost" tests/lua/run_reload.lua "$OUT-reload" > "$OUT-reload.log" 2>&1 || { cat "$OUT-reload.log"; exit 1; }
  tail -1 "$OUT-reload.log"
done
