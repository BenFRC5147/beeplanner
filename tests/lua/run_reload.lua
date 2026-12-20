-- Reloads the bundled beeplan again and again under a hard memory limit, the way the in-game
-- computer does, and checks that it survives and doesn't grow. Runs on tests/lua/memhost.c.
-- usage: memhost tests/lua/run_reload.lua <outDir> [limitKB] [bundle] [beedump]
local outDir = assert(arg[1], "usage: run_reload.lua <outDir> [limitKB]")
if outDir:sub(1, 1) ~= "/" then outDir = os.getenv("PWD") .. "/" .. outDir end
local BUNDLE, DUMP = arg[3] or "oc/beeplan.lua", arg[4] or "oc/beedump.lua"

-- 2x T3.5 RAM = 2048 KB, times ramScaleFor64Bit (modpack/config/OpenComputers.cfg).
local SCALE = 1.8
local RAM = 2048 * SCALE
-- What OpenOS itself uses of that. An estimate: with it, the beeplan of commit c425987 shows
-- 1.2 MB free once loaded, as it did in game, and runs out of memory on its first reload.
local OPENOS = 250
local LIMIT = tonumber(arg[2]) or (RAM - OPENOS)

local function cp(src, dst)
  local f = assert(io.open(src, "rb")); local s = f:read("*a"); f:close()
  f = assert(io.open(dst, "wb")); f:write(s); f:close()
end
os.execute('rm -rf "' .. outDir .. '" && mkdir -p "' .. outDir .. '"')
cp(BUNDLE, outDir .. "/beeplan.lua")
cp(DUMP, outDir .. "/beedump.lua")
cp("oc/beeloop.lua", outDir .. "/beeloop.lua")
do local f = io.open(outDir .. "/beeloop.cfg", "w"); f:write("forestry.flowersVanilla=yes\nsky=yes\nspare=forestry.speciesForest,extrabees.species.ocean\n"); f:close() end
do local f = io.open(outDir .. "/beeplan.state", "w"); f:write("Xenon\n"); f:close() end

---------------------------------------------------------------- component answers
-- The real dumps, turned back into what the components return. Kept on disk as Lua source and
-- loaded when asked for, so only the answer itself takes memory, as in game.
do
  package.path = "oc/plan/?.lua;" .. package.path
  local J = require("json")
  local function read(p) local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return J.decode(s) end
  local function ser(v)
    if type(v) == "string" then return (("%q"):format(v):gsub("\r", "\\r"):gsub("\0", "\\0")) end
    if type(v) ~= "table" then return tostring(v) end
    local t = {}
    for k, x in pairs(v) do t[#t + 1] = "[" .. ser(k) .. "]=" .. ser(x) end
    return "{" .. table.concat(t, ",") .. "}"
  end
  local function save(name, v)
    local f = assert(io.open(outDir .. "/host_" .. name .. ".lua", "wb")); f:write("return " .. ser(v)); f:close()
  end
  local function unhex(h) return h and (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end
  local m = read((os.getenv("DUMPS") or "tests/fixtures/real_") .. "mutations.json")
  local list, parents, sp = {}, {}, {}
  for _, s in ipairs(m.species) do sp[s.uid] = s end
  -- the old dump lacks the species only seen as parents; in game they come with a climate
  local function allele(uid, name) return sp[uid] or { uid = uid, name = name, temperature = "Normal", humidity = "Normal" } end
  for i, x in ipairs(m.mutations) do
    list[i] = { allele1 = x.a, allele2 = x.b, result = x.result, chance = x.chance, specialConditions = x.conditions }
    parents[x.resultId] = parents[x.resultId] or {}
    table.insert(parents[x.resultId], { allele1 = allele(x.aId, x.a), allele2 = allele(x.bId, x.b), chance = x.chance, specialConditions = x.conditions })
  end
  save("data", list); save("species", m.species)
  for u, p in pairs(parents) do save("parents_" .. u, p) end
  local roles = { drone = "Forestry:beeDroneGE", princess = "Forestry:beePrincessGE", queen = "Forestry:beeQueenGE" }
  local items = {}
  for _, n in pairs(roles) do items[n] = {} end
  for _, b in ipairs(read((os.getenv("DUMPS") or "tests/fixtures/real_") .. "stock.json").bees) do
    table.insert(items[roles[b.role]], { name = roles[b.role], label = b.label, size = b.size, tag = unhex(b.nbt), hasTag = true, damage = 0, maxDamage = 0, maxSize = 64 })
  end
  for n, l in pairs(items) do save(n:gsub(":", "_"), l) end
  local slots = {}
  for i, g in ipairs(read((os.getenv("DUMPS") or "tests/fixtures/real_") .. "genes.json").items) do
    slots[i] = { name = "gendustry:GeneSample", label = g.label, size = g.size, tag = unhex(g.nbt), hasTag = true, damage = 0, maxDamage = 0, maxSize = 64 }
  end
  save("genes", slots)
  -- what beeloop needs besides the bees: labware, blanks, the samples and a utility template
  local function u16(n) return string.char(math.floor(n / 256) % 256, n % 256) end
  local function str(s) return u16(#s) .. s end
  local body, n = "", 0
  for c, a in pairs({ [1] = "speedSlowest", [2] = "lifespanShortest", [3] = "fertilityMaximum", [4] = "toleranceBoth5", [5] = "boolTrue", [7] = "toleranceBoth2", [8] = "boolTrue", [9] = "boolTrue",
    [10] = "flowersVanilla", [11] = "floweringSlowest", [12] = "territoryAverage", [13] = "effectNone" }) do
    n = n + 1; body = body .. "\3" .. str("chromosome") .. "\0\0" .. u16(c) .. "\8" .. str("allele") .. str("forestry." .. a) .. "\0"
  end
  local raw = "\10\0\0\9" .. str("samples") .. "\10\0\0" .. u16(n) .. body .. "\0"
  local len = #raw
  local tag = "\31\139\8\0\0\0\0\0\0\255\1" .. string.char(len % 256, math.floor(len / 256), 255 - len % 256, 255 - math.floor(len / 256)) .. raw .. ("\0"):rep(8)
  save("gendustry_GeneTemplate", { { name = "gendustry:GeneTemplate", label = "Genetic Template", size = 1, tag = tag } })
  save("gendustry_GeneSample", slots)
  save("gendustry_Labware", { { name = "gendustry:Labware", label = "Genetics Labware", size = 1000 } })
  save("gendustry_GeneSampleBlank", { { name = "gendustry:GeneSampleBlank", label = "Blank Gene Sample", size = 1000 } })
  package.loaded.json = nil
  package.path = package.path:gsub("^[^;]*;", "")
end
local limited = false
local expect = {} -- what the dump must end up with
local gcAll = collectgarbage
local realLoadfile = loadfile
local function host(name)
  mem.limit(0)
  local f = realLoadfile(outDir .. "/" .. name .. ".lua")
  local v = f and f()
  f = nil
  gcAll()
  if limited then mem.limit(limited) end
  return v
end

local rig = dofile("tests/mock/rig.lua")(outDir, { grid = false })
do -- note any error beeplan puts on the screen
  local set = rig.comps.gpu.set
  rig.comps.gpu.set = function(x, y, s)
    if s:find("couldn't", 1, true) or s:find("not enough memory", 1, true) or s:find("crashed", 1, true) then rig.trouble = s end
    if s:find("READY TO START", 1, true) then rig.asked = true end
    return set(x, y, s)
  end
end
rig.comps.tile_for_apiculture_2_name = {
  getBeeBreedingData = function() return host("host_data") end,
  listAllSpecies = function() return host("host_species") end,
  getBeeParents = function(u) return host("host_parents_" .. u) or {} end,
}
rig.comps.me_interface.getItemsInNetwork = function(f) return host("host_" .. f.name:gsub(":", "_")) or {} end
local slots = host("host_genes")
local SIDES = { [0] = { "tile.gendustry.mutatron", 4 }, { "tile.gendustry.imprinter", 4 }, { "cabinet", 76 }, { "tile.appliedenergistics2.BlockInterface", 9 }, { "gt.blockmachines", 21 }, { "tile.gendustry.sampler", 4 } }
local UPS = { [8] = { label = "Plains Emulation Upgrade", size = 1 }, [9] = { label = "Seal Upgrade", size = 1 }, [10] = { label = "Light Upgrade", size = 1 } }
rig.comps.transposer = { getInventorySize = function(s) return SIDES[s][2] end, getInventoryName = function(s) return SIDES[s][1] end, getTankLevel = function() return 10000 end,
  getStackInSlot = function(s, i) if s == 2 then return slots[i] elseif s == 4 then return UPS[i] end end }
rig.comps.me_interface.setInterfaceConfiguration = function() return true end

---------------------------------------------------------------- the first dump, then the run
local dump = assert(loadfile(DUMP))
local quiet = print; print = function() end
dump(outDir)
print = quiet
dump = nil
do
  local f = io.open(outDir .. "/bee_mutations.json"); local s = f:read("*a"); f:close()
  expect.mutations, expect.species = select(2, s:gsub('"resultId"', "")), select(2, s:gsub('"temperature"', ""))
end
rig.openosIo()

local fails, checks = 0, 0
local function check(cond, what)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL: " .. what) end
end

local base, log = nil, {}
local function live(what)
  gcAll()
  local now, peak = (mem.used() - base) / 1024, (mem.peak() - base) / 1024
  log[#log + 1] = { what = what, live = now, peak = peak, hud = table.concat(rig.hud, "\n"):gsub("█\n?", "") }
  print(("  %-22s live %5.0f KB, peak %5.0f KB of %.0f (shown free: %.0f KB)%s"):format(what, now, peak, LIMIT, (LIMIT - now) / SCALE,
    rig.trouble and ("  screen: " .. rig.trouble) or ""))
  rig.trouble = nil
  mem.resetPeak()
end
local function mark(what) rig.push(function() live(what) end) end
local function touch(file) rig.push(function() rig.mtimes[outDir .. "/" .. file] = (rig.mtimes[outDir .. "/" .. file] or 1) + 1 end) end

local F5, F6 = 63, 64
mark("started")
for i = 1, 5 do touch("bee_stock.json"); rig.push({ "idle" }); mark("data reload " .. i) end
for i = 1, 3 do rig.key(0, F5); mark("F5 rescan " .. i) end
for i = 1, 3 do rig.key(0, F6); mark("F6 full rescan " .. i) end
for i = 1, 5 do touch("beeplan.lua"); rig.push({ "idle" }); mark("program reload " .. i) end
-- the other views, filled as full as they get, then reloaded while open
local function tab() rig.key(0, 15) end
tab(); mark("Biomes view")
touch("bee_stock.json"); rig.push({ "idle" }); mark("data reload in Biomes")
tab()
rig.push({ "touch", "screen", 25, 3 }) -- All species
for _ = 1, 150 do rig.key(0, 208) end
mark("Checklist, 150 bees")
touch("bee_stock.json"); rig.push({ "idle" }); mark("data reload in Checklist")
rig.key(0, F6); mark("F6 in Checklist")
tab()
touch("bee_stock.json"); rig.push({ "idle" }); mark("data reload after")
-- beeloop inside beeplan, up to its question: by then it has read every bee, gene and mutation
tab() -- from Breeding to Plan
rig.key(0, 211)
for c in (os.getenv("BEE") or "imperial"):gmatch(".") do rig.key(c:byte(), 0) end
rig.key(13, 28); mark("another target")
rig.key(0, 65) -- F7
local function untilAsked()
  if not rig.asked and (rig.waited or 0) < 5000 then rig.waited = (rig.waited or 0) + 1; table.insert(rig.queue, 1, untilAsked); table.insert(rig.queue, 1, { "idle" }) end
end
rig.push(untilAsked)
mark("beeloop, ready to start")
rig.key(0, 1)
rig.push({ "idle" }); mark("breeding cancelled")
local want = #rig.queue

collectgarbage = nil -- OpenComputers has none
gcAll(); gcAll()
base = mem.used()
rig.freeMemory = function() return math.max(0, base + LIMIT * 1024 - mem.used()) / SCALE end
limited = base + LIMIT * 1024
mem.resetPeak()
mem.limit(limited)
-- a tail call, as OpenOS starts programs: nothing but the program itself holds on to its code
local ok, e = pcall(function() return assert(loadfile(outDir .. "/beeplan.lua"))(outDir) end)
local left = #rig.queue
mem.limit(0)
limited = false
gcAll(); gcAll()
print(("  %-22s live %5.0f KB"):format("after quitting", (mem.used() - base) / 1024))
check(expect.mutations == 543 and expect.species == 449, ("beedump wrote %d mutations and %d species with a climate"):format(expect.mutations, expect.species))
check(ok, "beeplan ran: " .. tostring(e))
check(left == 0, "beeplan got through every reload (" .. left .. " of " .. want .. " events left)")
check(#log == 26, "every reload was reached: " .. #log .. " of 26")
check(rig.asked, "beeloop got to its question")
for i, l in ipairs(log) do check(i > 23 or os.getenv("DUMPS") or l.hud:find("Xenon", 1, true), l.what .. ": the route is shown") end
if #log > 1 then
  check(log[#log].live < log[1].live * 1.1, ("no growth: %.0f KB at first, %.0f KB at the end"):format(log[1].live, log[#log].live))
end
print(("%s: reload test %d checks, %d failed"):format(_VERSION, checks, fails))
if fails > 0 then os.exit(1) end
