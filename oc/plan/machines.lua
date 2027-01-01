-- machines.lua -- the computer's hands: finds the ME interface, Imprinter and Industrial Apiary round the
-- transposer, reads exact bees and templates, and moves one exact item at a time. Used by beecheck and beeloop.
-- A second transposer, anywhere on the network, may hold the Genetic Transposer and the crafting robot
-- (M.crafter): it needs an ME Interface of its own, on an Adapter of its own, or another face of the first one.
local component = require("component")
local computer = require("computer")
local Z = require("inflate")
local N = require("nbt")

local M = { sleep = function(t) os.sleep(t) end }

local DRONE, PRINCESS, QUEEN = "Forestry:beeDroneGE", "Forestry:beePrincessGE", "Forestry:beeQueenGE"
local SAMPLE, BLANK = "gendustry:GeneSample", "gendustry:GeneSampleBlank"
local LABWARE, TEMPLATE = "gendustry:Labware", "gendustry:GeneTemplate"
-- Slots as OpenComputers counts them: from 1.
local IMP = { template = 1, labware = 2, bee = 3, out = 4 }
local MUT = { princess = 1, drone = 2, out = 3, labware = 4 }
local MUTAGEN = 5000 -- mB a run
local SAM = { blank = 1, labware = 2, bee = 3, out = 4 }
local API = { queen = 6, drone = 7, up1 = 8, up2 = 11, out1 = 12, out2 = 20 }
local GT = { blank = 1, labware = 2, template = 3, out = 4 } -- the Genetic Transposer
-- the robot as a transposer sees it: its tool and three upgrade slots first, so its slot 1 is 5
local ROB = { a = 5, b = 6, out = 20 }
local DB_SLOT = 1

M.home = (os.getenv and os.getenv("HOME")) or "/home"
local logFile, logName
-- is the file there? It must be closed again: a computer can have 16 files open, and then every open fails
function M.exists(name) local f = io.open(M.home .. "/" .. name, "r"); if f then f:close() end return f ~= nil end
function M.log(name) logName = name; logFile = io.open(M.home .. "/" .. name, "w") end
function M.closeLog() if logFile then logFile:close(); logFile = nil end end
local function say(...)
  local t = { ... }
  for i = 1, #t do t[i] = tostring(t[i]) end
  local s = table.concat(t, " ")
  print(s)
  if logFile then logFile:write(s, "\n"); logFile:flush() end
end
-- a line that must stand out: yellow on the command line. beeplan colors it by how it starts
local function warn(s)
  print(BEEPLAN_HOST and s or "\27[33m" .. s .. "\27[0m")
  if logFile then logFile:write(s, "\n"); logFile:flush() end
end
-- one move of one item: on the screen too, unless M.quiet
local function detail(s)
  if not M.quiet then return say(s) end
  if logFile then logFile:write(s, "\n"); logFile:flush() end
end
local function stop(why) error({ why = why }, 0) end
local function ask(q)
  io.write(q .. " [y/N] ")
  local a = io.read()
  local yes = type(a) == "string" and a:lower():sub(1, 1) == "y"
  if logFile then logFile:write(q, yes and " yes\n" or " no\n"); logFile:flush() end
  if not yes then stop("you said no, so nothing was started") end
end
-- waits until fn() gives something, for at most `limit` seconds
local function wait(limit, fn, note)
  local from, said = computer.uptime(), 0
  while true do
    local r = fn()
    if r then return r end
    local t = computer.uptime() - from
    if t >= limit then return nil end
    if note and t - said >= 30 then said = t; say(("  %s (%d s)"):format(note, math.floor(t))) end
    M.sleep(0.5)
  end
end

---------------------------------------------------------------- bees, templates
local function nbtOf(st)
  if not st or type(st.tag) ~= "string" then return nil end
  local ok, t = pcall(function() return N.parse(Z.gunzip(st.tag)) end)
  return ok and t or nil
end
-- chromosome -> { active, inactive }
local function genome(st)
  local t = nbtOf(st)
  local ch = t and t.Genome and t.Genome.Chromosomes
  if not ch then return nil end
  local g = {}
  for _, c in ipairs(ch) do g[c.Slot or 0] = { c.UID0, c.UID1 or c.UID0 } end
  return g, t
end
-- NBT as text with the keys sorted. The game keeps an item's NBT in no fixed order, so two
-- copies of the same item can have different bytes.
local function canon(v)
  if type(v) ~= "table" then return type(v) == "string" and ("%q"):format(v) or tostring(v) end
  local ks, out = {}, {}
  for k in pairs(v) do ks[#ks + 1] = k end
  table.sort(ks, function(a, b) return tostring(a) < tostring(b) end)
  for i, k in ipairs(ks) do out[i] = tostring(k) .. "=" .. canon(v[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end
local function same(a, b)
  if not (a and b) or a.name ~= b.name then return false end
  if a.tag == b.tag then return true end
  local x, y = nbtOf(a), nbtOf(b)
  return x ~= nil and y ~= nil and canon(x) == canon(y)
end
local function tolerates(n) return function(a) return (tonumber(tostring(a):match("toleranceBoth(%d)")) or 0) >= n end end
local function is(x) return function(a) return a == x end end
-- what a bee needs to work in the apiary whatever its species (see HANDOFF_BEEPLAN.md)
local WANT = {
  { 2, "lifespan Shortest", is("forestry.lifespanShortest") },
  { 3, "fertility Maximum", is("forestry.fertilityMaximum") },
  { 4, "temperature tolerance Both 3 or more", tolerates(3) },
  { 5, "nocturnal", is("forestry.boolTrue") },
  { 7, "humidity tolerance Both 1 or more", tolerates(1) },
  { 8, "tolerant flyer", is("forestry.boolTrue") },
  { 9, "cave dwelling", is("forestry.boolTrue") },
  { 10, "flowers Vanilla", is("forestry.flowersVanilla") },
  { 13, "effect None", is("forestry.effectNone") },
}
-- is it a pure utility template? yes, or no and why
local function utility(st)
  local info = N.geneInfo(nbtOf(st))
  if not info or info.kind ~= "template" then return false, "it can't be read", {} end
  local has, lacks = {}, {}
  for _, s in ipairs(info.samples) do has[s.chromosome] = s.allele end
  if has[0] then return false, "it holds a species gene (" .. tostring(has[0]) .. "), so it would change the bee's species", has end
  for _, w in ipairs(WANT) do if not (has[w[1]] and w[3](has[w[1]])) then lacks[#lacks + 1] = w[2] end end
  if #lacks > 0 then return false, "it lacks " .. table.concat(lacks, ", "), has end
  return true, nil, has
end

---------------------------------------------------------------- finding the machines
local me, db, tp, side = nil, nil, nil, {}
local MAIN = { interface = 1, imprinter = 1, apiary = 1, sampler = 1, mutatron = 1 }

local function inME(name) return me.getItemsInNetwork({ name = name }) or {} end

-- mB of mutagen in the Mutatron, or nil if it can't be read
local function mutagen()
  local ok, n = pcall(tp.getTankLevel, side.mutatron)
  return ok and type(n) == "number" and n or nil
end

-- opts.loose: machines with something in them are fine (beeloop clears them itself)
-- opts.sampler: the Sampler and blank samples are needed too
-- opts.mutatron: the basic Mutatron is needed too
-- opts.tidy:  a fetch was cut short, so first let the interface give back the bee or gene item it holds
local function look(opts)
  local loose, bad = opts and opts.loose, 0
  local function line(ok, text) say((ok and "[ok]   " or "[FIX]  ") .. text); if not ok then bad = bad + 1 end end

  local mes = {}
  me = nil
  for addr in component.list("me_interface") do
    local p = component.proxy(addr)
    if p.getItemsInNetwork and p.store and p.setInterfaceConfiguration then mes[#mes + 1] = p; me = me or p end
  end
  line(me, me and "ME interface, full block, on an Adapter" or "no full-block ME Interface touches an Adapter")
  for addr in component.list("database") do db = db or component.proxy(addr) end
  line(db, db and "Database Upgrade" or "no Database Upgrade in an Adapter")

  -- the transposer that touches the most of what we need
  local best, all = -1, {}
  for addr in component.list("transposer") do
    local p = component.proxy(addr)
    local found, n = {}, 0
    say("       transposer " .. addr:sub(1, 8) .. ":")
    for s = 0, 5 do
      local ok, size = pcall(p.getInventorySize, s)
      if ok and size then
        local okN, nm = pcall(p.getInventoryName, s)
        nm = okN and type(nm) == "string" and nm or "?"
        local l, what = nm:lower(), nil
        if l:find("imprinter", 1, true) then what = "imprinter"
        elseif l:find("gendustry.sampler", 1, true) then what = "sampler"
        elseif l:find("gendustry.mutatron", 1, true) and not l:find("adv", 1, true) then what = "mutatron"
        -- every GregTech machine has this name; only its size says which it might be
        elseif l:find("gt.blockmachines", 1, true) and size >= API.out2 then what = "apiary"
        elseif l:find("gendustry.transposer", 1, true) then what = "gtransposer"
        elseif l:find("robot", 1, true) then what = "robot"
        elseif l:find("interface", 1, true) then what = "interface" end
        say(("         side %d: %s, %d slots%s"):format(s, nm, size, what and (" = " .. what) or ""))
        if what and not found[what] then found[what] = s; if MAIN[what] then n = n + 1 end end
      end
    end
    all[#all + 1] = { tp = p, side = found }
    if n > best then best, tp, side = n, p, found end
  end
  -- Which Adapter's interface is the one this transposer touches? With more than one, each is tried with a labware.
  local function pair(h, sure)
    if #mes == 1 and not sure or not db then return mes[1] end
    local lab = me.getItemsInNetwork({ name = LABWARE })[1]
    if not lab then return nil end
    for _, q in ipairs(mes) do
      pcall(db.clear, DB_SLOT)
      if pcall(q.store, { name = lab.name, label = lab.label }, db.address, DB_SLOT, 1) and db.get(DB_SLOT) then
        local k
        for s = 1, h.tp.getInventorySize(h.side.interface) do
          local okC, c = pcall(q.getInterfaceConfiguration, s)
          if okC and not c and not h.tp.getStackInSlot(h.side.interface, s) then k = s; break end
        end
        if k then
          q.setInterfaceConfiguration(k, db.address, DB_SLOT, 1)
          local hit = wait(5, function() local st = h.tp.getStackInSlot(h.side.interface, k); return st and st.name == LABWARE end)
          pcall(q.setInterfaceConfiguration, k)
          if hit then return q end
        end
      end
    end
  end
  if tp and side.interface and #mes > 1 then me = pair({ tp = tp, side = side }) or me end
  M.crafter = nil
  for _, h in ipairs(all) do
    local s = h.side
    if s.gtransposer and s.robot and s.interface then
      -- another transposer may touch another interface: tried for real, even with one Adapter
      h.me = h.tp == tp and me or pair(h, true)
      if h.me then M.crafter = h
      else
        say("[note] the ME Interface by the robot's transposer didn't stock a test labware, so you craft templates by hand. Give that interface")
        say("       an Adapter of its own, or check it has an ME channel and is on the bees' ME network")
      end
    elseif s.gtransposer or s.robot then
      say("       for the robot to craft templates, one transposer must touch the Genetic Transposer, the robot and an ME Interface")
    end
  end
  local seen = false
  for _, h in ipairs(all) do seen = seen or h.side.gtransposer or h.side.robot end
  if not seen then say("[note] no Genetic Transposer and robot found, so you craft species templates by hand. That's fine: the robot is optional") end
  if M.crafter then
    local h = M.crafter
    say("       the robot crafts templates: Genetic Transposer on side " .. h.side.gtransposer .. ", robot on side " .. h.side.robot .. (h.tp == tp and " of the same transposer" or " of transposer " .. h.tp.address:sub(1, 8)))
    if h.tp.getInventorySize(h.side.robot) < ROB.out then say("[FIX]  the robot needs an Inventory Upgrade (16 slots)"); bad = bad + 1; M.crafter = nil end
  end
  if not tp then line(false, "no transposer on the computer's network: join it with cable") end
  if tp then
    line(side.interface, side.interface and "transposer touches the ME Interface" or "the transposer doesn't touch an ME Interface")
    line(side.imprinter, side.imprinter and "transposer touches the Imprinter" or "the transposer doesn't touch an Imprinter")
    line(side.apiary, side.apiary and "transposer touches the Industrial Apiary" or "the transposer doesn't touch an Industrial Apiary")
    if opts and opts.sampler then line(side.sampler, side.sampler and "transposer touches the Sampler" or "the transposer doesn't touch a Genetic Sampler") end
    if opts and opts.mutatron then
      line(side.mutatron, side.mutatron and "transposer touches the Mutatron" or "the transposer doesn't touch a basic Mutatron (the Advanced one won't work with this setup)")
      local mb = side.mutatron and mutagen()
      if mb then say(("       mutagen in the Mutatron: %d mB; each run takes %d"):format(mb, MUTAGEN)) end
    end
  end

  for _, h in ipairs({ me and tp and side.interface and { tp = tp, side = side, me = me } or false, M.crafter or false }) do
    if opts and opts.tidy and h then
      local size = h.tp.getInventorySize(h.side.interface)
      for s = 1, size do
        local okC, c = pcall(h.me.getInterfaceConfiguration, s)
        if okC and c and (tostring(c.name):find("^Forestry:bee") or tostring(c.name):find("^gendustry:")) then pcall(h.me.setInterfaceConfiguration, s) end
      end
      wait(15, function() for s = 1, size do if h.tp.getStackInSlot(h.side.interface, s) then return false end end return true end)
    end
  end

  if side.imprinter then
    local full = {}
    for k, s in pairs(IMP) do if tp.getStackInSlot(side.imprinter, s) then full[#full + 1] = k end end
    table.sort(full)
    if loose then if #full > 0 then say("       in the Imprinter: " .. table.concat(full, ", ")) end
    else line(#full == 0, #full == 0 and "Imprinter is empty" or "Imprinter isn't empty (" .. table.concat(full, ", ") .. "): clear it") end
  end
  if side.apiary then
    local ups, all, rest = {}, "", 0
    for s = API.queen, API.out2 do
      local st = tp.getStackInSlot(side.apiary, s)
      if st and s >= API.up1 and s <= API.up2 then ups[#ups + 1] = (st.size or 1) .. "x " .. tostring(st.label) elseif st then rest = rest + 1 end
    end
    all = table.concat(ups, ", ")
    M.night = all:find("Night", 1, true) ~= nil
    say("       apiary upgrades: " .. (#ups > 0 and all or "none"))
    for _, u in ipairs({ "Plains", "Seal" }) do local has = all:find(u, 1, true); line(has, has and "apiary " .. u .. " upgrade" or "the apiary has no " .. u .. " upgrade") end
    local light = all:find("Light", 1, true); line(M.night or light, M.night and "apiary Night upgrade" or light and "apiary Light upgrade (night-only bees need a Night upgrade instead)" or "the apiary has no Night upgrade")
    if all:find("Automation", 1, true) then line(false, "take out the Automation upgrade: it keeps the bees inside") end
    if loose then if rest > 0 then say("       in the apiary: " .. rest .. " slots of bees or products") end
    else line(rest == 0, rest == 0 and "apiary has no bees or products in it" or ("apiary isn't empty (" .. rest .. " slots): clear it")) end
  end

  if me then
    local n = 0
    for _, st in ipairs(inME(LABWARE)) do n = n + (st.size or 0) end
    local loaded = loose and side.imprinter and tp.getStackInSlot(side.imprinter, IMP.labware)
    line(n > 0 or loaded, n > 0 and n .. " labware in the bees' ME system" or loaded and "labware in the Imprinter" or "no Genetic Labware in the bees' ME system")
    if opts and opts.sampler then
      local b = 0
      for _, st in ipairs(inME(BLANK)) do b = b + (st.size or 0) end
      local held = side.sampler and tp.getStackInSlot(side.sampler, SAM.blank)
      line(b > 0 or held, b > 0 and b .. " blank gene samples in the bees' ME system" or held and "a blank gene sample in the Sampler" or "no Blank Gene Samples in the bees' ME system")
    end
    local good, species, blanks = nil, 0, 0
    local list = inME(TEMPLATE)
    local inside = loose and side.imprinter and tp.getStackInSlot(side.imprinter, IMP.template)
    if inside then list[#list + 1] = inside end
    -- or being copied when the computer stopped: beeloop puts it back
    local c = loose and M.crafter
    local copying = c and (c.tp.getStackInSlot(c.side.gtransposer, GT.template) or c.tp.getStackInSlot(c.side.gtransposer, GT.out) or c.tp.getStackInSlot(c.side.robot, ROB.a))
    if copying and copying.name == TEMPLATE then list[#list + 1] = copying; inside = inside or copying end
    for _, st in ipairs(list) do
      if not (st.tag and N.geneInfo(nbtOf(st))) then blanks = blanks + (st.size or 1) -- a blank one
      else
        local ok, why, genes = utility(st)
        if genes[0] then species = species + 1 end
        -- the fuller template wins: the more genes it fixes, the better the drones stack
        if ok then if not good or #N.geneInfo(nbtOf(st)).samples > #N.geneInfo(nbtOf(good)).samples then good = st end elseif not genes[0] then say("       a template won't do: " .. why) end
      end
    end
    if M.crafter then say(blanks > 0 and "[ok]   " .. blanks .. " blank Genetic Templates for the robot" or "[note] no blank Genetic Templates in the bees' ME system: the robot needs them to craft templates, or you craft them") end
    if species > 0 then say("       " .. species .. " species template" .. (species == 1 and "" or "s") .. " held, only used to replace a lost species") end
    line(good, good and (good == inside and "utility template in the Imprinter or being copied" or "utility template in the bees' ME system") or "no utility template in the bees' ME system")
    M.template = good
  end
  say("       not checked, the computer can't see it: power, flowers, and a roof (glass will do) that keeps rain off")
  M.me, M.db, M.tp, M.side = me, db, tp, side
  -- is a Night upgrade in the apiary now?
  function M.upgrades()
    M.night = false
    for s = API.up1, API.up2 do local st = tp.getStackInSlot(side.apiary, s); if st and tostring(st.label):find("Night", 1, true) then M.night = true end end
  end
  return bad
end

---------------------------------------------------------------- moving one exact item
local cfgSlot, cfgMe -- the interface config slot in use, so it's always cleared
local function clearConfig()
  if cfgSlot then pcall(cfgMe.setInterfaceConfiguration, cfgSlot); cfgSlot = nil end
end

-- `h`, where a function takes it, is which transposer does it: M.crafter, or the main one
-- stocks exactly this item in the interface; gives the interface slot it's in
local function stock(st, h)
  local me, tp, side = me, tp, side
  if h then me, tp, side = h.me, h.tp, h.side end
  pcall(db.clear, DB_SLOT)
  -- with no tag the filter would match any NBT, such as a species template for a blank one: hasTag=false rules that out
  local f = { name = st.name, label = st.label, tag = st.tag }
  if st.tag == nil and st.hasTag ~= true then f.hasTag = false end
  local ok, e = pcall(me.store, f, db.address, DB_SLOT, 1)
  if not ok then stop("the database copy failed: " .. tostring(e)) end
  local copy = db.get(DB_SLOT)
  if not copy then stop("the database copy came out empty: the ME system didn't match this exact item") end
  if not same(copy, st) then
    local function text(x) local t = nbtOf(x); return tostring(x.name) .. " " .. (t and canon(t) or "NBT unreadable: " .. type(x.tag)) end
    if logFile then logFile:write("wanted ", text(st), "\ngot    ", text(copy), "\n") end
    stop("the database holds a different item: " .. tostring(copy.label) .. " (details in " .. tostring(logName) .. ")")
  end
  detail("  database copy matches exactly" .. (copy.tag ~= st.tag and " (same data, different order)" or ""))
  for s = 1, tp.getInventorySize(side.interface) do
    local okC, c = pcall(me.getInterfaceConfiguration, s)
    if not okC then break end
    if not c and not tp.getStackInSlot(side.interface, s) then cfgSlot = s; break end
  end
  if not cfgSlot then stop("the ME Interface has no free config slot") end
  cfgMe = me
  me.setInterfaceConfiguration(cfgSlot, db.address, DB_SLOT, 1)
  local at = wait(15, function()
    for s = 1, tp.getInventorySize(side.interface) do
      if same(tp.getStackInSlot(side.interface, s), st) then return s end
    end
  end)
  if not at then stop("the ME Interface didn't stock the " .. tostring(st.label) .. " within 15 s: has it a channel, and is it on the bees' ME network?") end
  detail("  interface stocked it in slot " .. at)
  return at
end
local function fetch(st, to, slot, what, h)
  detail("Fetching " .. what .. ": " .. tostring(st.label))
  local at = stock(st, h)
  local tp, side = (h or M).tp, (h or M).side
  local n = tp.transferItem(side.interface, to, 1, at, slot)
  clearConfig()
  if not n or n < 1 then stop("the transposer couldn't put it into the machine") end
  detail("  moved into the machine")
end
local function store(from, slot, h)
  local tp, side = tp, side
  if h then tp, side = h.tp, h.side end
  local st = tp.getStackInSlot(from, slot)
  if not st then return 0 end
  local left = st.size or 1
  wait(15, function()
    left = left - (tp.transferItem(from, side.interface, left, slot) or 0)
    return left <= 0 -- the interface empties itself into the ME system, so more fits soon
  end)
  if left > 0 then say("  couldn't put back " .. left .. "x " .. tostring(st.label) .. " (slot " .. slot .. "): take it out by hand") end
  return (st.size or 1) - left
end

for k, v in pairs({
  DRONE = DRONE, PRINCESS = PRINCESS, QUEEN = QUEEN, LABWARE = LABWARE, TEMPLATE = TEMPLATE, IMP = IMP, API = API, GT = GT, ROB = ROB, SAM = SAM, MUT = MUT, MUTAGEN = MUTAGEN, mutagen = mutagen, SAMPLE = SAMPLE, BLANK = BLANK, WANT = WANT, say = say, warn = warn, stop = stop, ask = ask, wait = wait, nbtOf = nbtOf, genome = genome, same = same, utility = utility, inME = inME, look = look, stock = stock, fetch = fetch, store = store, clearConfig = clearConfig,
}) do M[k] = v end
return M
