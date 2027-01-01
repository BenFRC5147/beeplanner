-- Runs the bundled oc/beecheck.lua against a fake transposer, ME interface, Imprinter and apiary.
-- usage: lua tests/lua/run_beecheck.lua
local fails, checks = 0, 0
local function check(c, what) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. what) end end

-- just enough NBT and (uncompressed) gzip to make bees and templates
local function u16(n) return string.char(math.floor(n / 256) % 256, n % 256) end
local function str(s) return u16(#s) .. s end
local function byteTag(k, v) return "\1" .. str(k) .. string.char(v) end
local function strTag(k, v) return "\8" .. str(k) .. str(v) end
local function list(k, items) return "\9" .. str(k) .. "\10\0\0" .. u16(#items) .. table.concat(items) end
local function gz(body)
  local raw = "\10\0\0" .. body .. "\0"
  local n = #raw
  return "\31\139\8\0\0\0\0\0\0\255\1" .. string.char(n % 256, math.floor(n / 256), 255 - n % 256, 255 - math.floor(n / 256)) .. raw .. ("\0"):rep(8)
end
local GOOD = { [2] = "forestry.lifespanShortest", [3] = "forestry.fertilityMaximum", [4] = "forestry.toleranceBoth5", [5] = "forestry.boolTrue",
  [7] = "forestry.toleranceBoth1", [8] = "forestry.boolTrue", [9] = "forestry.boolTrue", [10] = "forestry.flowersVanilla", [13] = "forestry.effectNone" }
local function beeTag(genes, extra)
  local l = {}
  for c = 0, 13 do if c ~= 6 then local a = genes[c] or "x.default"; l[#l + 1] = byteTag("Slot", c) .. strTag("UID0", a) .. strTag("UID1", a) .. "\0" end end
  return gz("\10" .. str("Genome") .. list("Chromosomes", l) .. "\0" .. (extra or ""))
end
-- the same template with its keys in the other order, as a copy of it can have in game
local REORDERED = {}
local function templateTag(genes)
  local l, r = {}, {}
  for c, a in pairs(genes) do
    local ch, al = "\3" .. str("chromosome") .. "\0\0" .. u16(c), strTag("allele", a)
    l[#l + 1], r[#r + 1] = ch .. al .. "\0", al .. ch .. "\0"
  end
  local tag = gz(list("samples", l))
  REORDERED[tag] = gz(list("samples", r))
  return tag
end
local D, P, Q = "Forestry:beeDroneGE", "Forestry:beePrincessGE", "Forestry:beeQueenGE"

local realTime, realPrint, realIo, realOpen = os.sleep, print, { read = io.read, write = io.write }, io.open
local function run(args, o)
  o = o or {}
  local clock, out, timers = 0, {}, {}
  local function after(t, f) timers[#timers + 1] = { at = clock + t, f = f } end
  local withSpecies = {}; for k, v in pairs(GOOD) do withSpecies[k] = v end; withSpecies[0] = "x.speciesRotten"
  local ME = {
    { name = P, label = "Ocean Princess", size = 2, tag = beeTag({ [0] = "ocean" }) },
    { name = P, label = "Ocean Princess", size = 1, tag = beeTag({ [0] = "ocean", [1] = "fast" }, byteTag("NA", 0)) },
    { name = D, label = "Ocean Drone", size = 32, tag = beeTag({ [0] = "ocean" }) },
    { name = "gendustry:Labware", label = "Genetic Labware", size = 4 },
    { name = "gendustry:GeneTemplate", label = "Genetic Template", size = 1, tag = templateTag(withSpecies) },
  }
  if not o.noTemplate then ME[#ME + 1] = { name = "gendustry:GeneTemplate", label = "Genetic Template", size = 1, tag = templateTag(GOOD) } end
  local function cp(s, n) local c = {}; for k, v in pairs(s) do c[k] = v end; c.size = n or s.size; return c end
  local function seen(s) local c = cp(s); c.tag = REORDERED[c.tag] or c.tag; return c end
  local function meTake(it) for i, s in ipairs(ME) do if s.name == it.name and s.tag == it.tag then s.size = s.size - 1; if s.size == 0 then table.remove(ME, i) end return true end end end
  local function mePut(it) for _, s in ipairs(ME) do if s.name == it.name and s.tag == it.tag then s.size = s.size + it.size return end end ME[#ME + 1] = it end
  local iface, config, db = { size = 9 }, {}, nil
  local imp, api = { size = 4 }, { size = 21, [8] = { label = "Plains Emulation Upgrade", size = 1 }, [9] = { label = "Seal Upgrade", size = 1 }, [10] = { label = "Light Upgrade", size = 1 } }
  if o.dirty then api[12] = { name = "comb", label = "Comb", size = 1 } end
  local function tick()
    for s = 1, 9 do
      if iface[s] and not (config[s] and config[s].name == iface[s].name and config[s].tag == iface[s].tag) then mePut(iface[s]); iface[s] = nil end
      if config[s] and not iface[s] and not o.noStock and meTake(config[s]) then iface[s] = cp(config[s], 1) end
    end
    if imp[1] and imp[2] and imp[3] and not imp.busy and not o.noPower then
      imp.busy = true
      local b = imp[3]; imp[3] = nil; imp[2] = nil
      after(40, function()
        imp.busy = nil
        imp[4] = o.dies and { name = "gendustry:Waste", label = "Genetic Waste", size = 1 } or { name = b.name, label = b.label, size = 1, tag = beeTag(GOOD) }
      end)
    end
    if api[6] and api[7] and not api.busy then
      api.busy = true; api[6] = nil; api[7] = nil
      after(420, function()
        api[12] = { name = P, label = "Ocean Princess", size = 1, tag = "p" }; api[13] = { name = D, label = "Ocean Drone", size = 4, tag = "d" }
      end)
    end
    for i = #timers, 1, -1 do if clock >= timers[i].at then table.remove(timers, i).f() end end
  end
  os.sleep = function(t) for _ = 1, math.max(1, (t or 0) * 2) do clock = clock + 0.5; tick() end end
  local inv = { [4] = iface, [5] = api, [1] = imp }
  local names = { [4] = "tile.appliedenergistics2.BlockInterface", [5] = "gt.blockmachines", [1] = "tile.gendustry.imprinter" } -- as seen in game
  local accepts = { [1] = { true, true, true }, [5] = { [6] = true, [7] = true } }
  local comps = {
    me_interface = {
      getItemsInNetwork = function(f) local t = {}; for _, s in ipairs(ME) do if s.name == f.name then t[#t + 1] = cp(s) end end return t end,
      store = function(f, _, slot, n)
        check(slot == 1 and n == 1, "store uses one database slot")
        for _, s in ipairs(ME) do if s.name == f.name and s.tag == f.tag and s.label == f.label then db = cp(s, 1) return true end end
        return true
      end,
      getInterfaceConfiguration = function(s) return config[s] end,
      setInterfaceConfiguration = function(s, a) config[s] = a and db or nil; return true end,
    },
    database = { address = "db", clear = function() db = nil end, get = function() return db and seen(o.wrongCopy and ME[1] or db) end },
    transposer = {
      getInventorySize = function(s) return inv[s] and inv[s].size or nil, "no inventory" end,
      getInventoryName = function(s) return names[s] end,
      getStackInSlot = function(s, i) return inv[s][i] and seen(inv[s][i]) end,
      transferItem = function(a, b, n, i, j)
        local st = inv[a][i]
        if not st then return 0 end
        if b == 4 then for k = 1, 9 do if not iface[k] and not config[k] then iface[k] = cp(st, math.min(n, st.size)); st.size = st.size - iface[k].size; if st.size == 0 then inv[a][i] = nil end return iface[k].size end end return 0 end
        if inv[b][j] or not accepts[b][j] then return 0 end
        inv[b][j] = cp(st, 1); st.size = st.size - 1; if st.size == 0 then inv[a][i] = nil end
        return 1
      end,
    },
  }
  package.loaded.component = { list = function(k) local d; return function() if not d and comps[k] then d = true return k, k end end end, proxy = function(a) return comps[a] end }
  package.loaded.computer = { uptime = function() return clock end }
  print = function(s) out[#out + 1] = s end
  io.write = function(s) out[#out + 1] = s end
  io.read = function() return o.no and "n" or "y" end
  io.open = function(p, m) if p:find("beecheck.log", 1, true) then return nil end return realOpen(p, m) end
  local before = 0; for _, s in ipairs(ME) do before = before + s.size end
  local ok, e = pcall(assert(loadfile("oc/beecheck.lua")), table.unpack(args))
  os.sleep(5)
  print, io.write, io.read, io.open, os.sleep = realPrint, realIo.write, realIo.read, realOpen, realTime
  check(ok, table.concat(args, " ") .. " ran: " .. tostring(e))
  check(next(config) == nil, table.concat(args, " ") .. ": interface config is cleared")
  local now = 0; for _, s in ipairs(ME) do now = now + s.size end
  return table.concat(out, "\n"), now - before, imp, api
end
local function has(t, s, what) check(t:find(s, 1, true), what .. " says " .. s .. "\n" .. t) end

local t, diff = run({})
has(t, "Ready for beeplan and beeloop", "look"); check(diff == 0, "look moves nothing"); has(t, "1 species template held, only used to replace a lost species", "look")
if arg[1] == "-v" then print(t) end
t = run({}, { noTemplate = true, dirty = true }); has(t, "no utility template", "no template"); has(t, "apiary isn't empty", "dirty"); has(t, "2 to fix", "dirty")
t, diff = run({ "fetch", "ocean" }); has(t, "PASSED", "fetch"); check(diff == 0, "fetch puts it back")
t, diff = run({ "fetch", "ocean" }, { no = true }); has(t, "you said no", "declined"); check(diff == 0, "no moves nothing")
t, diff = run({ "fetch", "ocean" }, { noStock = true }); has(t, "didn't stock the Ocean Princess", "no stock"); check(diff == 0, "no stock moves nothing")
t = run({ "fetch", "nosuch" }); has(t, "no bee starting with", "unknown bee")
t = run({ "run" }); has(t, "usage:", "no bee named")
local imp, api
t, diff, imp, api = run({ "run", "ocean" })
if arg[1] == "-v" then print(t) end
has(t, "she survived", "run"); has(t, "same data, different order", "run"); has(t, "PASSED: she lived", "run")
check(diff == -3 + 5, "run: used labware, princess and drone, got 5 bees back, template returned: " .. diff)
check(not (imp[1] or imp[2] or imp[3] or imp[4] or api[6] or api[7] or api[12] or api[13]), "machines are empty after a run")
t, diff, imp = run({ "run", "ocean" }, { dies = true }); has(t, "The bee died", "death"); check(diff == -1 and not imp[4] and not imp[1], "death: template and waste put away " .. diff)
t = run({ "run", "ocean" }, { wrongCopy = true }); has(t, "holds a different item", "wrong copy")
t = run({ "run", "ocean" }, { noPower = true }); has(t, "is it powered?", "no power"); has(t, "anything left inside", "no power")
print(("%s: beecheck %d checks, %d failed"):format(_VERSION, checks, fails))
if fails > 0 then os.exit(1) end
