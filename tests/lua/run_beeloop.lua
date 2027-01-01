-- Runs the bundled oc/beeloop.lua on simulated machines with real inheritance: each child takes one copy
-- of every gene from each parent. The apiary follows MTEIndustrialApiary (a bee in the queen slot can't
-- be taken out), and the simulation fails the test if a bee with an effect that isn't harmless ever gets there.
-- usage: lua tests/lua/run_beeloop.lua [-v]
local fails, checks = 0, 0
local function check(c, what) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. what) end end
local D, P, Q = "Forestry:beeDroneGE", "Forestry:beePrincessGE", "Forestry:beeQueenGE"
local F = "forestry."
local NONE = F .. "effectNone"
-- written out apart from the program's list, so a change there shows up here
local SAFE = { [NONE] = 1, [F .. "effectFestiveEaster"] = 1, [F .. "effectBeatific"] = 1, [F .. "effectExploration"] = 1, [F .. "effectHeroic"] = 1, [F .. "effectRepulsion"] = 1,
  ["magicbees.effectMoveSpeed"] = 1, ["magicbees.effectDigSpeed"] = 1, ["magicbees.effectInvisibility"] = 1, ["magicbees.effectCurative"] = 1,
  ["extrabees.effect.fireworks"] = 1, ["extrabees.effect.birthday"] = 1 }

---------------------------------------------------------------- NBT
local function u16(n) return string.char(math.floor(n / 256) % 256, n % 256) end
local function str(s) return u16(#s) .. s end
local function byteTag(k, v) return "\1" .. str(k) .. string.char(v) end
local function intTag(k, v) return "\3" .. str(k) .. "\0\0" .. u16(v) end
local function strTag(k, v) return "\8" .. str(k) .. str(v) end
local function list(k, items) return "\9" .. str(k) .. "\10\0\0" .. u16(#items) .. table.concat(items) end
local function gz(body)
  local raw = "\10\0\0" .. body .. "\0"
  local n = #raw
  return "\31\139\8\0\0\0\0\0\0\255\1" .. string.char(n % 256, math.floor(n / 256), 255 - n % 256, 255 - math.floor(n / 256)) .. raw .. ("\0"):rep(8)
end
local function chromosomes(key, g)
  local l = {}
  for c = 0, 13 do if g[c] then l[#l + 1] = byteTag("Slot", c) .. strTag("UID0", g[c][1]) .. strTag("UID1", g[c][2]) .. "\0" end end
  return "\10" .. str(key) .. list("Chromosomes", l) .. "\0"
end
local NAMES = { ["extrabees.species.ocean"] = "Ocean" }
local KINDS = {} -- species -> its default genes
local OCEAN = "extrabees.species.ocean"
local GENES = {} -- tag -> { g = genome, mate = genome, ignoble = }
local function bee(role, label, b, size)
  local tag = gz(chromosomes("Genome", b.g) .. (b.mate and chromosomes("Mate", b.mate) or "") .. (b.ignoble and byteTag("NA", 0) or "")
    .. intTag("Health", b.health or 10) .. intTag("MaxH", 10))
  GENES[tag] = b
  return { name = role, label = label .. (role == D and " Drone" or role == P and " Princess" or " Queen"), size = size or 1, tag = tag }
end
local function pure(t) local g = {}; for c, a in pairs(t) do g[c] = { a, a } end return g end
local function ocean(over)
  local t = { [0] = "extrabees.species.ocean", [1] = F .. "speedSlowest", [2] = F .. "lifespanShort", [3] = F .. "fertilityNormal", [4] = F .. "toleranceNone", [5] = F .. "boolFalse",
    [7] = F .. "toleranceBoth1", [8] = F .. "boolFalse", [9] = F .. "boolFalse", [10] = F .. "flowersVanilla", [11] = F .. "floweringSlow", [12] = F .. "territoryLarge", [13] = NONE }
  for c, a in pairs(over or {}) do t[c] = a end
  return pure(t)
end
local UTILITY = { [1] = F .. "speedSlowest", [2] = F .. "lifespanShortest", [3] = F .. "fertilityMaximum", [4] = F .. "toleranceBoth5", [5] = F .. "boolTrue", [7] = F .. "toleranceBoth2",
  [8] = F .. "boolTrue", [9] = F .. "boolTrue", [10] = F .. "flowersVanilla", [11] = F .. "floweringSlowest", [12] = F .. "territoryAverage", [13] = NONE }
local TEMPLATES = { order = {} } -- tag -> its genes
local function template(genes)
  local l = {}
  local order = {}
  for c = 0, 13 do if genes[c] then order[#order + 1] = c; l[#l + 1] = intTag("chromosome", c) .. strTag("allele", genes[c]) .. "\0" end end
  local tag = gz(list("samples", l)); TEMPLATES[tag] = genes; TEMPLATES.order[tag] = order
  return { name = "gendustry:GeneTemplate", label = "Genetic Template", size = 1, tag = tag }
end

-- the same template with the fields of each sample in another order, as seen in game on the way through the ME system
local function reordered(it)
  local genes, l = TEMPLATES[it.tag], TEMPLATES.order[it.tag]
  local n = { flip = not l.flip }
  for i, c in ipairs(l) do n[i] = c end
  for i, c in ipairs(n) do
    local a, b = intTag("chromosome", c), strTag("allele", genes[c])
    l[i] = (n.flip and b .. a or a .. b) .. "\0"
  end
  it.tag = gz(list("samples", l)); TEMPLATES[it.tag] = genes; TEMPLATES.order[it.tag] = n
  for i, c in ipairs(n) do l[i] = c end
end
local SAMPLES = {} -- tag -> { chromosome, allele }
local function geneSample(c, a)
  local tag = gz(intTag("chromosome", c) .. strTag("allele", a) .. strTag("species", "rootBees"))
  SAMPLES[tag] = { c, a }
  return { name = "gendustry:GeneSample", label = "Gene Sample", size = 1, tag = tag }
end
local BLANKT = "Genetic Template" -- a template with no data at all: the same label as any other

---------------------------------------------------------------- the world: lasts through computer restarts
local function world(o)
  local w = { o = o, ME = {}, iface = { size = 9 }, config = {}, imp = { size = 4 }, sam = { size = 4 }, mut = { size = 4 }, tank = o.tank or 100000, muts = 0, genes = {}, samples = 0, clock = 0, files = {}, deaths = 0, lives = 0, imprints = 0, judged = 0, maxDrones = 0 }
  w.api = { size = 21, [8] = { label = "Plains Emulation Upgrade", size = 1 }, [9] = { label = "Seal Upgrade", size = 1 }, [10] = { label = o.upgrade or "Light Upgrade", size = 1 }, [11] = { label = "Acceleration Upgrade MK VI", size = 1 } }
  if o.automation then w.api[11] = { label = "Automation Upgrade", size = 1 } end
  for _, s in ipairs(o.bees) do w.ME[#w.ME + 1] = s end
  w.ME[#w.ME + 1] = { name = "gendustry:Labware", label = "Genetics Labware", size = o.labware or 400 }
  w.ME[#w.ME + 1] = template(o.template or UTILITY)
  if o.blanks ~= 0 then w.ME[#w.ME + 1] = { name = "gendustry:GeneSampleBlank", label = "Blank Gene Sample", size = o.blanks or 400 } end
  -- the second transposer: its own ME Interface, the Genetic Transposer and the robot
  if o.robot then
    w.iface2, w.config2, w.gt, w.rob, w.robotCrafts = { size = 9 }, {}, { size = 4 }, { size = 24 }, 0
    if o.blankTemplates ~= 0 then w.ME[#w.ME + 1] = { name = "gendustry:GeneTemplate", label = BLANKT, size = o.blankTemplates or 40 } end
  end
  w.files["beeloop.cfg"] = o.cfg or "forestry.flowersVanilla=yes\nforestry.flowersSnow=yes\nsky=yes\n"
  w.files["bee_mutations.json"] = '{"version":1,"mutations":[{"a":"x"}' .. (o.mutations or "") .. '],"species":[{"uid":"a.b","name":"Other","temperature":"Hot","humidity":"Arid"},'
    .. '{"uid":"extrabees.species.ocean","name":"Ocean","temperature":"' .. (o.temp or "Normal") .. '","humidity":"Damp"}' .. (o.species or "") .. "]}"
  return w
end
local function cp(s, n) local c = {}; for k, v in pairs(s) do c[k] = v end; c.size = n or s.size; return c end
local function put(w, it) for _, s in ipairs(w.ME) do if s.name == it.name and s.tag == it.tag then s.size = s.size + it.size return end end w.ME[#w.ME + 1] = cp(it) end
local function take(w, it) for i, s in ipairs(w.ME) do if s.name == it.name and s.tag == it.tag then s.size = s.size - 1; if s.size == 0 then table.remove(w.ME, i) end return true end end end
local function child(a, b)
  local g = {}
  for c in pairs(a) do
    local x, y = a[c][math.random(2)], b[c][math.random(2)]
    if math.random(2) == 1 then x, y = y, x end
    g[c] = { x, y }
  end
  return g
end
local FERT = { fertilityLow = 1, fertilityNormal = 2, fertilityHigh = 3, fertilityMaximum = 4 }
-- Forestry's rule for working hours; a day here is 1200 s, the second half of it dark, or never dark
NIGHTLY = {}
function asleep(w, g)
  local up, night = w.api[10].label, w.o.nights and w.clock % 1200 >= 600
  local a, b = NIGHTLY[g[0][1]], g[5] and g[5][1] == F .. "boolTrue"
  local day = (not a or b or up == "Night Upgrade")
  local dark = (a or b or up == "Light Upgrade")
  local roof = w.files["beeloop.cfg"]:find("sky=no", 1, true)
  return not (night and dark or not night and day) or (night or roof) and not dark
end
local function tick(w)
  local o, api, imp = w.o, w.api, w.imp
  for _, x in ipairs({ { w.iface, w.config }, w.iface2 and { w.iface2, w.config2 } or nil }) do
    local iface, config = x[1], x[2]
    for s = 1, 9 do
      local i, c = iface[s], config[s]
      if i and not (c and c.name == i.name and c.tag == i.tag) then if TEMPLATES[i.tag] then reordered(i) end; put(w, i); iface[s] = nil end
      if c and not iface[s] and take(w, c) then iface[s] = cp(c, 1) end
    end
  end
  -- the Genetic Transposer (TileTransposer): uses up the blank, labware 20% of the time, and copies what's in slot 3
  local gt = w.gt
  if gt and gt[1] and gt[2] and gt[3] and not w.gtBusy and not gt[4] and not o.gtOff then
    local src = gt[3]
    w.gtBusy = { at = w.clock + 8, it = SAMPLES[src.tag] and cp(src, 1) or template(TEMPLATES[src.tag]) }
    gt[1].size = gt[1].size - 1; if gt[1].size == 0 then gt[1] = nil end
    if math.random(100) <= 20 then gt[2].size = gt[2].size - 1; if gt[2].size == 0 then gt[2] = nil end end
    w.copies = (w.copies or 0) + 1
  end
  if w.gtBusy and w.clock >= w.gtBusy.at then gt[4] = w.gtBusy.it; w.gtBusy = nil end
  -- the robot running beecraft: a template in its slot 1 and a sample in its slot 2 make a template in 16
  local rob = w.rob
  if rob and rob[5] and rob[6] and not rob[20] and not o.robotOff then
    local t, s = TEMPLATES[rob[5].tag], SAMPLES[rob[6].tag]
    check(t and s, "the robot gets a template and a sample")
    if t and s then
      local g = {}; for c, a in pairs(t) do g[c] = a end; g[s[1]] = s[2]
      rob[20] = template(g); rob[5], rob[6] = nil, nil; w.robotCrafts = w.robotCrafts + 1
    end
  end
  if imp[1] and imp[2] and imp[3] and not w.impBusy and not imp[4] then
    local b = imp[3]
    imp[3] = nil; imp[2].size = imp[2].size - 1; if imp[2].size == 0 then imp[2] = nil end
    w.imprints = w.imprints + 1
    w.impBusy = { at = w.clock + 10, bee = b, genes = TEMPLATES[imp[1].tag] }
    local to, from = w.impBusy.genes[0], GENES[b.tag].g[0][1]
    if to then
      check((w.files["beeloop.state"] or ""):find("restoring=" .. to, 1, true), "SAFETY: a leftover " .. to .. " template was used on " .. b.label)
      check(b.name == D or (w.files["beeloop.cfg"]):find("spare=[^\n]*" .. from:gsub("%p", "%%%0")), "SAFETY: a princess who isn't marked as spare was turned into another species: " .. b.label)
      w.converted = (w.converted or 0) + 1
    end
  end
  if w.impBusy and w.clock >= w.impBusy.at then
    local b, old, genes = w.impBusy.bee, GENES[w.impBusy.bee.tag], w.impBusy.genes
    w.impBusy = nil
    local dies = b.name ~= D and (o.deaths and table.remove(o.deaths, 1) or false)
    if dies then w.deaths = w.deaths + 1; imp[4] = { name = "gendustry:Waste", label = "Genetic Waste", size = 1 }
    else
      local g = {}
      for c, a in pairs(old.g) do local u = genes[c]; g[c] = u and { u, u } or a end
      imp[4] = bee(b.name, NAMES[g[0][1]], { g = g, mate = old.mate, ignoble = old.ignoble })
    end
  end
  -- the Sampler: uses up the blank, the labware and the drone, and gives one copy of one gene (TileSampler)
  local sam = w.sam
  if sam[1] and sam[2] and sam[3] and not w.samBusy and not sam[4] and not o.samplerOff then
    local g, all = GENES[sam[3].tag].g, {}
    for c, p in pairs(g) do all[#all + 1] = { c, p[1] }; all[#all + 1] = { c, p[2] } end
    table.sort(all, function(x, y) return x[1] < y[1] end)
    w.samBusy = { at = w.clock + (o.sampling or 12), gene = all[math.random(#all)] }
    sam[1], sam[2], sam[3] = nil, nil, nil
  end
  if w.samBusy and w.clock >= w.samBusy.at then
    local x = w.samBusy.gene
    if o.noSpecies and x[1] == 0 then x = { 1, "x.y" } end
    w.samBusy = nil; w.samples = w.samples + 1
    sam[4] = geneSample(x[1], x[2]); if x[1] == 0 then w.genes[sam[4].tag] = x[2] end
  end
  -- the Mutatron (TileMutatron): uses up both parents, a labware and 5,000 mB; gives a queen mated with herself
  local m = w.mut
  if m[1] and m[2] and m[4] and not w.mutBusy and not m[3] and w.tank >= 5000 and not o.mutOff then
    local a, b = GENES[m[1].tag], GENES[m[2].tag]
    local all = {}
    for _, x in ipairs(o.crosses) do if x[1] == a.g[0][1] and x[2] == b.g[0][1] or x[2] == a.g[0][1] and x[1] == b.g[0][1] then all[#all + 1] = x[3] end end
    local r = KINDS[#all > 1 and w.onlyFirst or all[math.random(#all)]]
    local bad = a.ignoble
    if not bad and math.random(100) <= (o.degrade or 30) then bad = true end
    w.mutBusy = { at = w.clock + (o.mutating or 40), it = a.ignoble and math.random(100) <= 80 and { name = "gendustry:Waste", label = "Genetic Waste", size = 1 }
      or bee(Q, NAMES[r[0][1]], { g = r, mate = r, ignoble = bad }) }
    m[1], m[2], m[4] = nil, nil, nil; w.tank = w.tank - 5000; w.muts = w.muts + 1
  end
  if w.mutBusy and w.clock >= w.mutBusy.at then m[3] = w.mutBusy.it; w.mutBusy = nil end
  -- the apiary: breeds a princess into a queen, then lives her life
  if api[6] and not w.life and not api.full then
    local b = GENES[api[6].tag]
    if api[6].name == P then
      if api[7] then
        api[6] = bee(Q, NAMES[b.g[0][1]], { g = b.g, mate = GENES[api[7].tag].g, ignoble = b.ignoble }); api[7] = nil
        if o.noAutoQueen then api[12] = api[6]; api[6] = nil end
      end
    elseif (not o.stuck or w.clock > o.stuck) and not asleep(w, GENES[api[6].tag].g) then w.life = { at = w.clock + (o.life or 7), b = b }; api[6] = nil end
  end
  if w.life and w.clock >= w.life.at then
    local b = w.life.b
    w.life = nil; w.lives = w.lives + 1
    local s = 12
    local function out(it) while api[s] do s = s + 1 end; check(s <= 20, "the outputs fit"); api[s] = it end
    if not o.barren then local g = child(b.g, b.mate); out(bee(P, NAMES[g[0][1]], { g = g, ignoble = b.ignoble })) end
    for _ = 1, FERT[b.g[3][1]:match("fertility%a+")] do
      local g = child(b.g, b.mate)
      local it, hit = bee(D, NAMES[g[0][1]], { g = g }), false
      for k = 12, 20 do if api[k] and api[k].name == D and api[k].tag == it.tag then api[k].size = api[k].size + 1; hit = true end end
      if not hit then out(it) end
    end
    out({ name = "comb", label = "Damp Comb", size = 2 })
  end
end

-- would this queen work? Forestry's rule for the gene that counts, written apart from the program's
local DOM = { [F .. "toleranceBoth1"] = 1, [F .. "flowersVanilla"] = 1, ["extrabees.flower.rock"] = 1 }
local function counts(p) return (DOM[p[1]] or not DOM[p[2]]) and p[1] or p[2] end
local WARMTH = { Icy = 1, Cold = 2, Normal = 3, Warm = 4, Hot = 5, Hellish = 6 }
local function stuckIn(w, g)
  local tol = tonumber(counts(g[4]):match("%d") or 0)
  if math.abs(WARMTH[w.o.temp or "Normal"] - 3) > tol then return "temperature" end
  if tonumber(counts(g[7]):match("%d") or 0) < 1 then return "humidity" end
  if not w.files["beeloop.cfg"]:find(counts(g[10]) .. "=yes", 1, true) then return "flowers" end
  if not w.o.nights and asleep(w, g) then return "working hours" end
  if w.files["beeloop.cfg"]:find("sky=no", 1, true) and counts(g[9]) ~= F .. "boolTrue" then return "sky" end
end

-- purebreds in ME; and could this species be brought back if one more went? (taken: one is already out of ME)
local function heldOf(z, role, uid, pristine) local n = 0; for _, s in ipairs(z.ME) do local x = GENES[s.tag]; if x and s.name == role and x.g[0][1] == uid and x.g[0][2] == uid and not (pristine and x.ignoble) then n = n + s.size end end return n end
local function inTemplate(w, uid) for _, s in ipairs(w.ME) do if TEMPLATES[s.tag] and TEMPLATES[s.tag][0] == uid then return true end end return false end
local function geneOf(w, uid) for _, s in ipairs(w.ME) do if w.genes[s.tag] == uid or s.tag == geneSample(0, uid).tag then return true end end return inTemplate(w, uid) end
local function spareOf(w, uid, drone, still)
  local n = heldOf(w, drone and D or P, uid)
  if not drone then for _, s in ipairs(w.ME) do local x = GENES[s.tag]; if x and s.name == Q and x.g[0][1] == uid and x.g[0][2] == uid and x.mate[0][1] == uid then n = n + s.size end end end
  return n >= (still and 2 or 1) or inTemplate(w, uid)
end

---------------------------------------------------------------- one run of the program
local realOpen, realRemove, realSleep, realPrint, realWrite, realRead = io.open, os.remove, os.sleep, print, io.write, io.read
local function fakeFile(w, name, m)
  if m == "w" then
    w.files[name] = ""
    return { write = function(_, ...) for _, s in ipairs({ ... }) do w.files[name] = w.files[name] .. s end end, flush = function() end, close = function() end }
  end
  local s, p = w.files[name], 1
  if not s then return nil end
  return { read = function(_, n) if p > #s then return nil end local r = s:sub(p, p + n - 1); p = p + n; return r end, lines = function() return s:gmatch("[^\n]+") end, close = function() end }
end
-- opts: crashAt = restart the computer at this clock; quitAt = press Q; answers = what's typed
local function play(w, args, opts)
  opts = opts or {}
  -- unless a test is about protecting the last princess, plain breeding may risk her
  if #args > 0 and not opts.safe and args[1] ~= "make" and not table.concat(args, " "):find("sample", 1, true) then args = { table.unpack(args) }; args[#args + 1] = "risk" end
  local risky = opts.risky or table.concat(args, " "):find("risk", 1, true) or (w.files["beeloop.state"] or ""):find("risk=yes", 1, true)
  local out, db, pressed = {}, nil, false
  local inv = { [3] = w.iface, [2] = w.api, [1] = w.imp, [5] = not w.o.noSampler and w.sam or nil, [0] = w.o.crosses and not w.o.noMutatron and w.mut or nil }
  local began = w.clock
  local function advance(t)
    if w.clock - began > 400000 then error("HUNG: " .. table.concat(args, " ") .. "\n" .. table.concat(out, "\n"):sub(-900), 0) end
    for _ = 1, math.max(1, math.floor(t * 2 + 0.5)) do
      w.clock = w.clock + 0.5; tick(w)
      if opts.crafter and w.clock % 20 == 0 then -- a player who makes what's asked for
        local want
        for i = #out, 1, -1 do want = out[i]:match("^Craft the (.-) sample into"); if want then break end end
        for i, s in ipairs(w.ME) do local u = want and w.genes[s.tag]
          if u and NAMES[u] == want and not inTemplate(w, u) then
            table.remove(w.ME, i); local t = { [0] = u }; for c, a in pairs(UTILITY) do t[c] = a end
            put(w, template(t)); w.crafted = (w.crafted or 0) + 1; break
          end
        end
      end
      if opts.takeAt and w.clock >= opts.takeAt then -- the player takes a sample out, and brings a template back later
        for i, s in ipairs(w.ME) do if w.genes[s.tag] == opts.take then opts.takeAt = nil; opts.backAt = w.clock + (opts.away or 120); table.remove(w.ME, i) break end end
      end
      if opts.backAt and w.clock >= opts.backAt then
        local t = { [0] = opts.take }; for c, a in pairs(UTILITY) do t[c] = a end
        opts.backAt = nil; put(w, template(t))
      end
      if opts.craftAt and w.clock >= opts.craftAt then -- the player crafts the sample into a template
        opts.craftAt = nil
        for i, s in ipairs(w.ME) do if s.tag == geneSample(0, "extrabees.species.ocean").tag then table.remove(w.ME, i) break end end
        put(w, template({ [0] = "extrabees.species.ocean" }))
      end
      if opts.hand and not w.handed and w.clock % 20 == 0 then -- a player who crosses the pair in an apiary, which takes a while
        for i = 1, #out do if out[i]:find("BY HAND: Cross", 1, true) then w.handAt = w.handAt or w.clock + 300 end end
        if w.handAt and w.clock >= w.handAt then w.handed = true; for _, b in ipairs(opts.hand) do put(w, b) end end
      end
      if opts.crashAt and w.clock >= opts.crashAt then opts.crashAt = nil; error("CRASH", 0) end
    end
  end
  local comps
  -- AE2's filter (NetworkControl.matches): a field left out matches anything, a tag left out matches any NBT
  function aeMatch(s, f)
    return s.name == f.name and (f.tag == nil or s.tag == f.tag) and (f.label == nil or s.label == f.label) and (f.hasTag == nil or (s.tag ~= nil) == f.hasTag)
  end
  -- the second transposer: side 0 its ME Interface, 1 the Genetic Transposer, 4 the robot
  local inv2 = w.gt and { [0] = w.iface2, [1] = w.gt, [4] = w.rob }
  local function blankOf(st) return st.name == "gendustry:GeneSampleBlank" and "sample" or st.name == "gendustry:GeneTemplate" and not st.tag and "template" end
  local function kindOf(st) return st and (SAMPLES[st.tag] and "sample" or TEMPLATES[st.tag] and "template") end
  local tp2 = inv2 and {
    address = "tp2-second",
    getInventorySize = function(s) return inv2[s] and inv2[s].size or nil end,
    getInventoryName = function(s) return ({ [0] = "tile.appliedenergistics2.BlockInterface", [1] = "tile.gendustry.transposer", [4] = "oc:robot" })[s] end,
    getStackInSlot = function(s, i) return inv2[s][i] and cp(inv2[s][i]) end,
    transferItem = function(a, b, n, i, j)
      local st = inv2[a][i]
      if not st then return 0 end
      if a == 1 then
        check(i >= 3, "only takes out the Genetic Transposer's copy, or its original: slot " .. i)
        if i == 3 and (w.gt[1] or w.gtBusy or w.gt[4]) then return 0 end
      end
      if b == 0 then for k = 1, 9 do if not w.iface2[k] and not w.config2[k] then
        local m = math.min(n, st.size)
        w.iface2[k] = cp(st, m); st.size = st.size - m; if st.size == 0 then inv2[a][i] = nil end
        return m
      end end return 0 end
      if inv2[b][j] then return 0 end
      if b == 1 then
        if j == 1 then check(blankOf(st), "a blank goes into the Genetic Transposer's slot 1: " .. tostring(st.label)); if w.gt[3] and kindOf(w.gt[3]) ~= blankOf(st) then return 0 end end
        if j == 2 then check(st.name == "gendustry:Labware", "labware goes into the Genetic Transposer's slot 2") end
        if j == 3 then check(kindOf(st), "a sample or a template is copied: " .. tostring(st.label)); if w.gt[1] and blankOf(w.gt[1]) ~= kindOf(st) then return 0 end end
        check(j <= 3, "nothing goes into the Genetic Transposer's output")
      end
      if b == 4 then
        check(j == 5 or j == 6, "only the robot's slots 1 and 2 are filled: " .. tostring(j))
        if w.o.robotSide then return 0 end
        check((j == 5) == (kindOf(st) == "template"), "the template goes into the robot's slot 1, the sample into 2")
      end
      inv2[b][j] = cp(st, 1); st.size = st.size - 1; if st.size == 0 then inv2[a][i] = nil end
      return 1
    end,
  }
  comps = {
    me2 = w.gt and {
      getItemsInNetwork = function(f) local t = {}; for _, s in ipairs(w.ME) do if s.name == f.name then t[#t + 1] = cp(s) end end return t end,
      store = function(f) for _, s in ipairs(w.ME) do if aeMatch(s, f) then db = cp(s, 1) return true end end return true end,
      getInterfaceConfiguration = function(s) return w.config2[s] end,
      setInterfaceConfiguration = function(s, a) w.config2[s] = a and db or nil; return true end,
    } or nil,
    tp2 = tp2,
    me_interface = {
      getItemsInNetwork = function(f) local t = {}; for _, s in ipairs(w.ME) do if s.name == f.name then t[#t + 1] = cp(s) end end return t end,
      store = function(f) for _, s in ipairs(w.ME) do if aeMatch(s, f) then db = cp(s, 1) return true end end return true end,
      getInterfaceConfiguration = function(s) return w.config[s] end,
      setInterfaceConfiguration = function(s, a) w.config[s] = a and db or nil; return true end,
    },
    database = { address = "db", clear = function() db = nil end, get = function() return db and cp(db) end },
    transposer = {
      getInventorySize = function(s) return inv[s] and inv[s].size or nil end,
      getInventoryName = function(s) return ({ [3] = "tile.appliedenergistics2.BlockInterface", [2] = "gt.blockmachines", [1] = "tile.gendustry.imprinter", [5] = "tile.gendustry.sampler", [0] = w.o.advanced and "tile.gendustry.mutatron_adv" or "tile.gendustry.mutatron" })[s] end,
      getTankLevel = function(s) if s == 0 then return w.tank end return nil, "no tank" end,
      getStackInSlot = function(s, i) return inv[s][i] and cp(inv[s][i]) end,
      transferItem = function(a, b, n, i, j)
        local st = inv[a][i]
        if not st then return 0 end
        if a == 1 then check(i == 4 or i == 1, "only takes out what the Imprinter gives: slot " .. i) end
        if a == 1 and i == 1 and (w.imp[3] or w.impBusy) then return 0 end
        if a == 0 then check(i == 3, "only takes the Mutatron's output: slot " .. i) end
        if a == 5 then check(i == 4, "only takes the Sampler's output: slot " .. i) end
        if a == 2 then check(i >= 12, "only takes the apiary's outputs: slot " .. i) end
        if b == 3 then for k = 1, 9 do if not w.iface[k] and not w.config[k] then
          local m = math.min(n, st.size)
          w.iface[k] = cp(st, m); st.size = st.size - m; if st.size == 0 then inv[a][i] = nil end
          return m
        end end return 0 end
        if inv[b][j] then return 0 end
        if b == 0 then
          check(st.name == ({ P, D, "", "gendustry:Labware" })[j], "the right thing goes into Mutatron slot " .. j .. ": " .. st.name)
          if j <= 2 then
            if j == 1 and (w.o.refuses == true or w.o.refuses and w.clock < w.o.refuses) then w.refused = (w.refused or 0) + 1; return 0 end
            local uid = GENES[st.tag].g[0][1]
            check(GENES[st.tag].g[0][2] == uid, "only purebreds are crossed")
            check(risky or spareOf(w, uid, j == 2), "SAFETY: the last " .. uid .. (j == 1 and " princess" or " drone") .. " went into the Mutatron")
            check(risky or not GENES[st.tag].ignoble, "SAFETY: an ignoble princess went into the Mutatron")
          end
        end
        if b == 5 then check(st.name == ({ "gendustry:GeneSampleBlank", "gendustry:Labware", D })[j], "the right thing goes into Sampler slot " .. j .. ": " .. st.name) end
        if b == 1 and j == 3 and st.name ~= D and not (risky or w.allowed) then
          local uid, spare = GENES[st.tag].g[0][1], false
          for _, s in ipairs(w.ME) do
            local x = GENES[s.tag]
            if TEMPLATES[s.tag] and TEMPLATES[s.tag][0] == uid then spare = true end
            if x and s.name ~= D and x.g[0][1] == uid and x.g[0][2] == uid and (s.name == P or x.mate[0][1] == uid and x.mate[0][2] == uid) then spare = true end
          end
          if not spare and w.o.crosses then -- or the pair can be crossed again
            for _, x in ipairs(w.o.crosses) do if x[3] == uid then
              local function can(a, b)
                local lady = heldOf(w, P, a, true) > 0 and spareOf(w, a, false, true)
                if not lady and inTemplate(w, a) then -- a marked spare can be turned into her
                  for m in (w.files["beeloop.cfg"]:match("spare=([^\n]*)") or ""):gmatch("[^,]+") do lady = lady or m ~= a and heldOf(w, P, m, true) > 0 and spareOf(w, m, false, true) end
                end
                return lady and heldOf(w, D, b) > 0 and spareOf(w, b, true, true)
              end
              if can(x[1], x[2]) or can(x[2], x[1]) or geneOf(w, x[1]) and geneOf(w, x[2]) then spare = true end
            end end
          end
          -- an ignoble one on the way to another species may die: she's only there for her drones
          local state = w.files["beeloop.state"] or ""
          if not spare and GENES[st.tag].ignoble and state:find("route=yes", 1, true) and state:find("make=yes", 1, true) and not state:find("goal=" .. uid .. "\n", 1, true) then spare = true; w.gambled = (w.gambled or 0) + 1 end
          w.guarded = (w.guarded or 0) + 1
          check(spare, "SAFETY: a princess who can't be replaced went into the Imprinter: " .. uid)
        end
        if b == 2 and j == 6 then
          w.judged = w.judged + 1
          local e = GENES[st.tag].g[13]
          check(SAFE[e[1]] and SAFE[e[2]], "SAFETY: a bee with a harmful effect went into the apiary: " .. e[1] .. " / " .. e[2])
          local why = stuckIn(w, GENES[st.tag].g)
          check(not why, "a bee that can't work went into the apiary: " .. tostring(why))
        end
        inv[b][j] = cp(st, 1); st.size = st.size - 1; if st.size == 0 then inv[a][i] = nil end
        return 1
      end,
    },
  }
  if opts.within then return opts.within(comps, advance, out) end -- run_breed.lua runs it inside beeplan
  comps.transposer.address = "transposer-main"
  if w.o.noAdapter2 then comps.me2 = nil end
  local kinds = { me_interface = { "me_interface", comps.me2 and "me2" }, transposer = { "transposer", comps.tp2 and "tp2" }, database = { "database" } }
  package.loaded.component = { list = function(k) local i, l = 0, kinds[k] or {}; return function() i = i + 1; if l[i] then return l[i], k end end end, proxy = function(a) return comps[a] end }
  package.loaded.computer = { uptime = function() return w.clock end }
  package.loaded.event = { pull = function(t)
    if opts.quitAt and w.clock >= opts.quitAt and not pressed then pressed = true; return "key_down", "kb", 113, 16 end
    if opts.yAt and w.clock >= opts.yAt then opts.yAt = nil; return "key_down", "kb", 121, 21 end
    advance(t)
  end }
  os.sleep = advance
  local answers = opts.answers or {}
  print = function(s) out[#out + 1] = s end
  io.write = function(s) out[#out + 1] = s end
  io.read = function() return table.remove(answers, 1) or "y" end
  io.open = function(p, m) if p:match("^oc/") then return realOpen(p, m) end return fakeFile(w, p:match("[^/]*$"), m) end
  local unclosed
  io.open, unclosed = dofile("tests/mock/handles.lua")(io.open)
  os.remove = function(p) w.files[p:match("[^/]*$")] = nil end
  local prog = assert(loadfile("oc/beeloop.lua"))
  local ok, e = pcall(prog, table.unpack(args))
  io.open, os.remove, os.sleep, print, io.write, io.read = realOpen, realRemove, realSleep, realPrint, realWrite, realRead
  local text = table.concat(out, "\n")
  check(ok and not text:find("traceback", 1, true) or text:find("CRASH", 1, true), table.concat(args, " ") .. " ran: " .. tostring(e) .. "\n" .. text:sub(-1500))
  check(unclosed() == 0 or text:find("CRASH", 1, true), table.concat(args, " ") .. " left " .. unclosed() .. " files open")
  for _ = 1, 10 do w.clock = w.clock + 0.5; tick(w) end
  return text
end
local function count(w, role) local n, stacks = 0, 0; for _, s in ipairs(w.ME) do if s.name == role then n = n + s.size; stacks = stacks + 1 end end return n, stacks end
local function empty(w)
  for i = 1, 4 do if w.imp[i] or w.sam[i] or w.mut[i] then return false end end
  if w.gt then
    for i = 3, 4 do if w.gt[i] then return false end end
    for i = 1, 24 do if w.rob[i] then return false end end
    if next(w.config2) then return false end
  end
  for _, i in ipairs({ 6, 7, 12, 13, 14, 15, 16, 17, 18, 19, 20 }) do if w.api[i] then return false end end
  return next(w.config) == nil
end
local function has(t, s, what) check(t:find(s, 1, true), what .. " says: " .. s .. "\n" .. t:sub(-1800)) end
local function lacksText(t, s, what) check(not t:find(s, 1, true), what .. " doesn't say: " .. s) end
local function stock(over, extra) local t = { bee(P, "Ocean", { g = ocean(over) }), bee(D, "Ocean", { g = ocean(over) }, 3) }; for _, b in ipairs(extra or {}) do t[#t + 1] = b end return t end
math.randomseed(7)

-- a harmless bee isn't imprinted, her mate is, and the drones end up stacking
local w = world({ bees = stock() })
local t = play(w, { "ocean", "20" })
if arg[1] == "-v" then print(t) end
has(t, "Done:", "plain run"); has(t, "fine as she is", "plain run"); check(w.deaths == 0, "nobody at risk died"); check(count(w, D) >= 20, "20 drones"); check(empty(w), "plain: machines are empty")
check(not w.files["beeloop.state"], "a finished run leaves no state")
t = play(w, { "ocean", "64" }); local n, stacks = count(w, D)
local big = 0; for _, s in ipairs(w.ME) do if s.name == D then big = math.max(big, s.size) end end
check(n >= 64 and big >= 32, "most drones are in one stack: " .. big .. " of " .. n .. ", " .. stacks .. " stacks")

-- effect in either copy: imprinted first
for _, e in ipairs({ { F .. "effectIgnition", F .. "effectIgnition" }, { NONE, F .. "effectCreeper" }, { F .. "effectBeatific", F .. "effectRadioactive" }, { "extrabees.effect.water", NONE }, { "new.effectUnknown", NONE } }) do
  local g = ocean(); g[13] = e
  w = world({ bees = { bee(P, "Ocean", { g = g }), bee(D, "Ocean", { g = g }, 4) } })
  t = play(w, { "ocean", "16" }); has(t, "she carries a harmful effect", "effect"); has(t, "Done:", "effect"); check(empty(w), "effect: empty")
end
-- every harmless effect goes in without an imprint
for e in pairs(SAFE) do
  t = play(world({ bees = stock({ [13] = e }) }), { "ocean", "12" }); has(t, "fine as she is", e); has(t, "Done:", e); lacksText(t, "Imprinting Ocean Princess", e)
end
-- several candidates, in every order: one already imprinted goes first, then one that's safe as she is; none is imprinted
do
  local imprinted = ocean(); for c, a in pairs(UTILITY) do imprinted[c] = { a, a } end
  local risky = ocean({ [13] = F .. "effectCreeper" })
  local function set(withImprinted, asQueen)
    local good = withImprinted and bee(asQueen and Q or P, "Ocean", { g = imprinted, ignoble = true, mate = asQueen and imprinted or nil })
    return { bee(P, "Ocean", { g = risky }, 3), bee(P, "Ocean", { g = ocean(), ignoble = not withImprinted }), bee(Q, "Ocean", { g = risky, mate = ocean() }), good or nil }
  end
  local function orders(l, f, n) n = n or #l; if n <= 1 then return f(l) end for i = 1, n do l[i], l[n] = l[n], l[i]; orders(l, f, n - 1); l[i], l[n] = l[n], l[i] end end
  for _, kind in ipairs({ "none", "princess", "queen" }) do
    orders(set(kind ~= "none", kind == "queen"), function(l)
      local bees = { bee(D, "Ocean", { g = ocean() }, 4), bee(D, "Ocean", { g = imprinted }, 2) }
      for _, b in ipairs(l) do bees[#bees + 1] = cp(b) end
      local w = world({ bees = bees })
      local t = play(w, { "ocean", kind == "none" and "7" or "9" }) -- 6 - 1 mate + 2 drones from a plain bee, 4 from an imprinted one
      has(t, "fine as she is", "candidates"); has(t, "Done:", "candidates")
      check(w.imprints == 0, kind .. ": nobody was imprinted, not " .. w.imprints)
      local left = { count(w, P) }
      check(w.lives == 1, kind .. ": one life was enough, so the best bee went first: " .. w.lives .. " " .. left[1])
    end)
  end
end
-- wrong climate, flowers and sky
t = play(world({ bees = stock(), temp = "Icy" }), { "ocean", "8", "dry" }); has(t, "wrong temperature", "icy"); has(t, "nothing was moved", "dry")
t = play(world({ bees = stock({ [10] = "extrabees.flower.rock" }) }), { "ocean", "8", "dry" }); has(t, "her flowers aren't there (rock)", "rock")
t = play(world({ bees = stock({ [10] = "extrabees.flower.rock" }), cfg = "forestry.flowersVanilla=yes\nextrabees.flower.rock=yes\nsky=yes\n" }), { "ocean", "8", "dry" }); has(t, "fine as she is", "cobblestone there")
t = play(world({ bees = stock(), cfg = "forestry.flowersVanilla=yes\nsky=no\n" }), { "ocean", "8", "dry" }); has(t, "see the sky", "roofed")

-- a night-only bee where it's always day: she's imprinted, unless there's a Night Upgrade or she has the gene
do
  local uid, moon = "gregtech.bee.speciesMoon", nil
  NAMES[uid], NIGHTLY[uid] = "Moon", true
  local function at(o, args, opts)
    moon = ocean(o.over); moon[0] = { uid, uid }; moon[5] = moon[5] or { F .. "boolFalse", F .. "boolFalse" }
    if not (o.over and o.over[5]) then moon[5] = { F .. "boolFalse", F .. "boolFalse" } end
    o.species = ',{"uid":"' .. uid .. '","name":"Moon","temperature":"Normal","humidity":"Damp"}'
    o.bees = { bee(P, "Moon", { g = moon }, 3), bee(D, "Moon", { g = moon }, 4) }
    w = world(o); t = play(w, args or { "moon", "20", "lose=9" }, opts); return t
  end
  local OPEN = "forestry.flowersVanilla=yes\nsky=yes\n"
  has(at({}), "she only works at night", "moon by day"); has(t, "Done:", "moon by day"); check(w.imprints > 0 and empty(w), "moon by day")
  has(at({ upgrade = "Night Upgrade" }), "Done:", "moon, Night Upgrade"); lacksText(t, "only works at night", "moon, Night Upgrade"); lacksText(t, "Imprinting Moon Princess", "moon, Night Upgrade")
  has(at({ over = { [5] = F .. "boolTrue" } }), "fine as she is", "moon with the gene"); has(t, "Done:", "moon with the gene")
  has(at({ nights = true, cfg = OPEN .. "night=yes\n" }), "Done:", "moon waits for the night"); lacksText(t, "Imprinting Moon Princess", "moon waits")
  for _, up in ipairs({ "Light Upgrade", "Night Upgrade" }) do
    for _, sky in ipairs({ "yes", "no" }) do -- day bees, with and without a roof
      w = world({ bees = stock({ [5] = F .. "boolFalse" }), upgrade = up, cfg = "forestry.flowersVanilla=yes\nsky=" .. sky .. "\n" })
      t = play(w, { "ocean", "20", "lose=9" }); has(t, "Done:", "day bee, " .. up .. " " .. sky); check(empty(w), "day bee: empty")
    end
  end
  -- one already inside who waits for a night that never comes: swap the upgrade, carry on
  at({}, { "moon", "20", "dry" })
  w.files["beeloop.state"] = "name=Moon\nuid=" .. uid .. "\ntarget=8\nkeep=1\nlose=1\nlost=0\nlives=0\ngoing=no\n"
  w.api[6] = bee(Q, "Moon", { g = moon, mate = moon })
  t = play(w, {}); has(t, "if she only works at night, give it a Night Upgrade", "stuck by day"); check(w.api[6], "stuck by day: she's still inside")
  for _, late in ipairs({ false, true }) do
    if late then -- she starts before it's carried on, or she was taken out
      w.files["beeloop.state"] = "name=Moon\nuid=" .. uid .. "\ntarget=30\nkeep=1\nlose=1\nlost=0\nlives=0\ngoing=left\n"
      w.o.life = 60; w.api[6] = bee(Q, "Moon", { g = moon, mate = moon }); w.clock = w.clock + 1; tick(w); check(not w.api[6] and w.life, "she's at work")
    end
  w.api[10].label = "Night Upgrade"; t = play(w, {}); has(t, "Done:", "after the swap"); check(empty(w) and w.deaths == 0, "after the swap"); check(not late or t:find("left in the apiary is at work", 1, true), "waited for her")
  end
end
-- many lives with half-default daughters: none of them may get stuck
for _, o in ipairs({ { temp = "Hot" }, { temp = "Hot", over = { [4] = F .. "toleranceBoth1" } }, { temp = "Icy" }, { over = { [10] = "extrabees.flower.rock" } }, { cfg = "forestry.flowersVanilla=yes\nsky=no\n" },
  { temp = "Warm", over = { [4] = F .. "toleranceBoth1", [10] = F .. "flowersNether" }, cfg = "forestry.flowersVanilla=yes\nsky=no\n" } }) do
  for _ = 1, 8 do
    w = world({ bees = stock(o.over), temp = o.temp, cfg = o.cfg })
    t = play(w, { "ocean", "30", "lose=9" }); has(t, "Done:", "half-default daughters"); check(empty(w), "half-default daughters: empty")
  end
end
-- a good recessive gene in the first copy doesn't count when the second is dominant; the other way round it's fine
do
  local g = ocean(); g[4] = { F .. "toleranceBoth5", F .. "toleranceBoth1" }
  local bees = { bee(P, "Ocean", { g = g }), bee(D, "Ocean", { g = ocean() }, 4) }
  t = play(world({ bees = bees, temp = "Hot" }), { "ocean", "8" }); has(t, "wrong temperature", "dominant second copy"); has(t, "Done:", "dominant second copy")
  g = ocean(); g[10] = { F .. "flowersNether", F .. "flowersVanilla" }
  t = play(world({ bees = { bee(P, "Ocean", { g = g }), bees[2] } }), { "ocean", "8", "dry" }); has(t, "fine as she is", "dominant good flower")
end
-- a hybrid that shows the other species (its second copy is the dominant one) is never counted or used
do
  local mix = ocean(); mix[0] = { "extrabees.species.ocean", "x.dominant" }
  w = world({ bees = stock(nil, { bee(P, "Other", { g = mix }), bee(D, "Other", { g = mix }, 50) }) })
  t = play(w, { "ocean", "10", "dry" }); has(t, "Ocean: you have 3 purebred drones", "hybrids"); has(t, "First bee: Ocean Princess", "hybrids")
  t = play(world({ bees = { bee(P, "Ocean", { g = mix }) } }), { "ocean", "10" }); has(t, "you only have hybrids of Ocean", "only hybrids")
end

-- losses: stops at the limit, carries on when allowed more
w = world({ bees = { bee(P, "Ocean", { g = ocean({ [13] = F .. "effectCreeper" }) }, 3), bee(D, "Ocean", { g = ocean() }, 4) }, deaths = { true, true, false } })
t = play(w, { "ocean", "12" }); has(t, "is reached", "losses"); check(w.deaths == 1 and count(w, P) == 2 and empty(w), "stops after one death")
t = play(w, { "lose=2" }); has(t, "is reached", "losses"); check(w.deaths == 2, "a second was allowed")
t = play(w, { "lose=3" }); has(t, "Done:", "losses"); check(empty(w), "losses: empty")

-- limits
t = play(world({ bees = { bee(P, "Ocean", { g = ocean() }), bee(D, "Ocean", { g = ocean() }, 1) } }), { "ocean", "8" }); has(t, "the last one is never used. To use one anyway, add keep=0", "the last drone is kept")
w = world({ bees = stock(nil, {}), labware = 1 }); t = play(w, { "ocean", "40" }); has(t, "no Genetic Labware", "labware"); check(next(w.config) == nil, "labware: config cleared")
t = play(world({ bees = stock(), barren = true }), { "ocean", "20" }); has(t, "You have no Ocean princess or queen to breed", "no princess came out")
t = play(world({ bees = stock(), automation = true }), { "ocean", "20" }); has(t, "Automation upgrade", "automation"); has(t, "fix those first", "automation")
t = play(world({ bees = stock(nil, { bee(P, "Oceanic", { g = ocean({ [0] = "x" }) }) }) }), { "oce", "20" }); has(t, "which one? Ocean, Oceanic", "ambiguous")
t = play(world({ bees = stock(), noAutoQueen = true }), { "ocean", "12" }); has(t, "Done:", "auto-queen off")
t = play(world({ bees = stock(), stuck = 700 }), { "ocean", "8" }); has(t, "the queen hasn't started after a minute", "night bee"); has(t, "Done:", "night bee")
t = play(world({ bees = stock(), stuck = 1e9 }), { "ocean", "8" }); has(t, "take her out by hand", "never starts")
t = play(world({ bees = stock() }), {}); has(t, "usage:", "no arguments")

-- queens: her mate must be the same species; a half-spent one isn't imprinted
local q = { bee(Q, "Ocean", { g = ocean({ [13] = F .. "effectCreeper" }), mate = ocean() }) }
w = world({ bees = q }); t = play(w, { "ocean", "12", "keep=0" }); has(t, "Imprinting Ocean Queen", "queen"); has(t, "Done:", "queen")
t = play(world({ bees = { bee(Q, "Ocean", { g = ocean(), mate = ocean({ [0] = "x" }) }) } }), { "ocean", "8" }); has(t, "It can't start: there's no Ocean princess or queen", "mixed queen")
t = play(world({ bees = { bee(Q, "Ocean", { g = ocean({ [13] = F .. "effectCreeper" }), mate = ocean(), health = 3 }) } }), { "ocean", "8" }); has(t, "It can't start: there's no Ocean princess or queen", "half-spent queen")

-- Q stops cleanly and the run carries on
w = world({ bees = stock() }); t = play(w, { "ocean", "40" }, { quitAt = 60 }); has(t, "Stopped with", "Q"); check(empty(w), "Q: machines are empty")
t = play(w, {}); has(t, "Done:", "carry on"); check(count(w, D) >= 40, "carried on to 40")

-- sampling: breeds to the target, samples down to the reserve, again and again until the species gene turns up
local function speciesHeld(w) local n = 0; for _, s in ipairs(w.ME) do if s.tag == geneSample(0, OCEAN).tag then n = n + s.size end end return n end
do
  local total, rounds = 0, 0
  for _ = 1, 25 do
    w = world({ bees = stock() }); t = play(w, { "ocean", "14", "sample" })
    has(t, "Done: you have the Ocean species gene", "sampling"); check(speciesHeld(w) == 1, "one species sample"); check(empty(w), "sampling: machines are empty")
    check(count(w, D) >= 5, "sampling leaves the reserve: " .. count(w, D)); check(not w.files["beeloop.state"], "sampling: no state left")
    total = total + w.samples; if t:find("breeding more", 1, true) then rounds = rounds + 1 end
  end
  check(total / 25 > 7 and total / 25 < 22, "about 13 samples each: " .. total / 25); check(rounds >= 3, "some needed a second batch: " .. rounds)
  t = play(w, { "ocean", "14", "sample" }); has(t, "is there already", "sample held")
  if arg[1] == "-v" then w = world({ bees = stock() }); print(play(w, { "ocean", "14", "sample" })) end
end
w = world({ bees = stock(), noSpecies = true, blanks = 30 }); t = play(w, { "ocean", "12", "sample" }); has(t, "No Blank Gene Samples left", "blanks run out"); check(w.samples == 30 and empty(w), "used 30 blanks: " .. w.samples)
w = world({ bees = stock(), noSpecies = true, blanks = 30 }); t = play(w, { "ocean", "12", "sample", "keep=6" }); check(count(w, D) >= 6, "keep=6"); lacksText(t, "Ten queens", "many batches aren't a lack of progress")
-- no princess left: samples what there is, then stops at the reserve
w = world({ bees = { bee(D, "Ocean", { g = ocean() }, 12) }, noSpecies = true }); t = play(w, { "ocean", "20", "sample" }); has(t, "For now it samples the drones you have", "no princess"); check(count(w, D) == 5 and w.samples == 7, "down to 5: " .. count(w, D))
t = play(world({ bees = stock(), noSampler = true }), { "ocean", "20", "sample" }); has(t, "doesn't touch a Genetic Sampler", "no Sampler")
t = play(world({ bees = stock(), noSampler = true }), { "ocean", "12" }); has(t, "Done:", "breeding doesn't need a Sampler")
t = play(world({ bees = stock(), blanks = 0 }), { "ocean", "20", "sample" }); has(t, "no Blank Gene Samples", "no blanks")
t = play(world({ bees = stock(), samplerOff = true }), { "ocean", "8", "sample" }); has(t, "the Sampler hasn't started", "unpowered")
t = play(world({ bees = stock() }), { "ocean", "5", "sample" }); has(t, "has to be above 5", "target too low")
w = world({ bees = stock() }); t = play(w, { "ocean", "20", "sample", "dry" }); has(t, "1 in 13", "dry"); check(w.samples == 0 and w.lives == 0, "dry: nothing happened")
w = world({ bees = { bee(P, "Ocean", { g = ocean() }), bee(D, "Ocean", { g = ocean() }, 14) }, noSpecies = true }); t = play(w, { "ocean", "14", "sample" }, { quitAt = 40 }); has(t, "Stopped with", "Q while sampling"); check(empty(w), "Q while sampling: empty")
w.o.noSpecies = nil; t = play(w, {}); has(t, "Done: you have the Ocean species", "sampling carries on")
-- restarts at every moment: no drone or sample is lost, and it finishes
local cut = 0
for at = 1, 120, 1.5 do
  w = world({ bees = { bee(P, "Ocean", { g = ocean() }), bee(D, "Ocean", { g = ocean() }, 9) } })
  t = play(w, { "ocean", "9", "sample" }, { crashAt = at })
  if not t:find("Done:", 1, true) then cut = cut + 1; t = play(w, {}) end
  check(t:find("Done: you have the Ocean species", 1, true) and empty(w), "restart while sampling at " .. at .. "\n" .. t:sub(-900))
  local n = 0; for _, s in ipairs(w.ME) do if s.name == "gendustry:GeneSample" then n = n + s.size end end
  check(n == w.samples and count(w, P) == 1, "restart while sampling at " .. at .. ": every sample is in ME: " .. n .. " of " .. w.samples)
end
check(cut > 30, "the sampling restarts happened: " .. cut)

-- a princess who can't be replaced is never risked, unless told to
local HARM = { [13] = "extrabees.effect.ignition" }
do
  w = world({ bees = stock(HARM) }); t = play(w, { "ocean", "20" }, { safe = true }); has(t, "To do it anyway", "last princess"); check(w.imprints == 0 and count(w, P) == 1, "last princess untouched")
  t = play(w, { "risk" }); has(t, "Done:", "risk allowed on resuming")
  w = world({ bees = stock(HARM) }); put(w, geneSample(0, OCEAN)); t = play(w, { "ocean", "20" }, { safe = true, craftAt = 300 }); has(t, "PAUSED: the last Ocean princess", "sample only"); has(t, "The Ocean template is there", "crafted"); has(t, "Done:", "carries on once crafted"); check(w.clock > 300 and w.imprints > 0, "waited for the template")
  w = world({ bees = stock(HARM) }); put(w, geneSample(0, OCEAN)); t = play(w, { "ocean", "20" }, { safe = true, quitAt = 100 }); has(t, "Stopped.", "Q while paused"); check(w.imprints == 0 and empty(w), "paused: nothing imprinted")
  t = play(w, {}, { craftAt = w.clock + 50 }); has(t, "PAUSED", "pauses again"); has(t, "Done:", "carries on later")
  w = world({ bees = stock(HARM, { bee(P, "Ocean", { g = ocean(HARM), ignoble = true }) }) }); t = play(w, { "ocean", "20" }, { safe = true }); has(t, "Done:", "replaceable by another princess")
  w = world({ bees = stock(HARM, { bee(P, "Ocean", { g = ocean(HARM), ignoble = true }) }), deaths = { true } }); t = play(w, { "ocean", "20", "lose=5" }, { safe = true }); has(t, "To do it anyway", "the second isn't risked"); check(w.deaths == 1 and count(w, P) == 1, "one died, one kept")
  -- a queen with a foreign mate isn't a spare
  NAMES["x.other"] = "Other"
  local foreign = ocean(HARM); foreign[0] = { "x.other", "x.other" }
  w = world({ bees = stock(HARM, { bee(Q, "Ocean", { g = ocean(HARM), mate = foreign }) }) }); t = play(w, { "ocean", "20" }, { safe = true }); has(t, "To do it anyway", "foreign mate"); check(w.imprints == 0, "foreign mate: no imprint")
  -- sampling: the drones held come first, then nothing is risked
  w = world({ bees = { bee(P, "Ocean", { g = ocean(HARM) }), bee(D, "Ocean", { g = ocean(HARM) }, 12) }, noSpecies = true }); t = play(w, { "ocean", "20", "sample" })
  has(t, "sampled first", "samples before risking"); has(t, "To do it anyway", "then stops"); check(w.samples == 7 and w.imprints == 0 and count(w, P) == 1, "sampled 7, princess safe")
end

-- a species gene inside a template counts as held, and that template is never imprinted with
do
  local full = { [0] = OCEAN }; for c, a in pairs(UTILITY) do full[c] = a end
  w = world({ bees = stock() }); put(w, template(full)); t = play(w, { "ocean", "14", "sample" }); has(t, "species template is there already", "species template"); has(t, "1 species template held", "species template"); check(w.samples == 0, "nothing sampled")
  w = world({ bees = stock(HARM) }); put(w, template({ [0] = OCEAN })); t = play(w, { "ocean", "20" }, { safe = true }); has(t, "Done:", "replaceable by template")
  full[0] = "t.gold"; w = world({ bees = stock(HARM) }); put(w, template(full)); t = play(w, { "ocean", "12" }); has(t, "Done:", "the utility template is used, not the fuller species one")
  for _, s in ipairs(w.ME) do if GENES[s.tag] then check(GENES[s.tag].g[0][1] == OCEAN, "still an Ocean bee") end end
  w = world({ bees = stock(), template = full }); t = play(w, { "ocean", "12" }); has(t, "no utility template", "only a species template"); check(w.imprints == 0, "species template not used")
end

-- every species
local function kind(uid, name, over) NAMES[uid] = name; local g = ocean(over); g[0] = { uid, uid }; return g end
local iron, gold, lead, rare = kind("t.iron", "Iron"), kind("t.gold", "Gold", HARM), kind("t.lead", "Lead"), kind("t.rare", "Rare", HARM)
local CLIMATES = ""
for _, u in ipairs({ "iron", "gold", "lead", "rare" }) do CLIMATES = CLIMATES .. ',{"uid":"t.' .. u .. '","name":"' .. u .. '","temperature":"Normal","humidity":"Normal"}' end
local function zoo(o)
  o = o or {}
  o.species = CLIMATES
  local mix = kind("t.iron", "Iron"); mix[0] = { "t.iron", "t.lead" }
  o.bees = { bee(P, "Iron", { g = iron }), bee(D, "Iron", { g = iron }, 9), -- can breed more
    bee(P, "Gold", { g = gold }), bee(D, "Gold", { g = gold }, 60),         -- plenty of drones, princess not to be risked
    bee(D, "Lead", { g = lead }, 8), bee(D, "Lead", { g = mix }, 5),        -- few drones, no princess
    bee(P, "Rare", { g = rare }), bee(D, "Rare", { g = rare }, 3),          -- too few, and a princess not to be risked
    bee(D, "Ocean", { g = ocean() }, 30) }                                   -- already sampled
  local z = world(o)
  put(z, (o.asTemplate and template({ [0] = OCEAN }) or geneSample(0, OCEAN)))
  return z
end
local function has0(z, uid) for _, s in ipairs(z.ME) do if s.tag == geneSample(0, uid).tag then return true end end return false end
local function judge(z, what)
  check(has0(z, "t.iron"), what .. ": Iron sampled")
  check(has0(z, "t.gold") or heldOf(z, D, "t.gold") == 5, what .. ": Gold sampled, or down to 5")
  check(has0(z, "t.lead") or heldOf(z, D, "t.lead") == 5, what .. ": Lead sampled, or down to 5")
  check(not has0(z, "t.rare") and heldOf(z, D, "t.rare") == 3, what .. ": Rare left alone")
  check(heldOf(z, D, OCEAN) == 30, what .. ": Ocean left alone")
  for _, u in ipairs({ "t.iron", "t.gold", "t.rare" }) do check(heldOf(z, P, u) == 1, what .. ": the " .. u .. " princess lives") end
  check(heldOf(z, D, "t.gold") >= 5 and heldOf(z, D, "t.iron") >= 5, what .. ": reserves"); check(empty(z), what .. ": machines are empty")
end
t = play(zoo(), { "all", "12", "sample", "dry" }); has(t, "3 species to sample: Gold 60, Iron 9, Lead 8", "all dry"); has(t, "1 left out", "all dry few"); has(t, "Rare 3", "all dry few"); has(t, "never the last of a species", "all dry")
if arg[1] == "-v" then print(t) end
for i = 1, 15 do local z = zoo({ asTemplate = i % 2 == 0 }); t = play(z, { "all", "12", "sample" }); has(t, "Finished:", "all"); has(t, "Sampled, but not crafted into a template yet", "all"); judge(z, "all " .. i); if i == 1 and arg[1] == "-v" then print(t) end end
has(play(zoo(), { "all", "12" }), "only works for sampling", "all without sample")
do
  local z = zoo({ noSpecies = true, blanks = 20 }); t = play(z, { "all", "12", "sample" }); has(t, "No Blank Gene Samples left", "all: blanks run out"); has(t, "20 drones sampled so far, 0 species genes gained", "all: count")
  z.o.noSpecies = nil; put(z, { name = "gendustry:GeneSampleBlank", label = "Blank Gene Sample", size = 400 }); t = play(z, {}); has(t, "Finished:", "all carries on"); judge(z, "all carried on")
  z = zoo({ noSpecies = true, blanks = 70 }); t = play(z, { "all", "12", "sample" }, { quitAt = 60 }); has(t, "Stopped with", "all: Q"); check(empty(z), "all: Q leaves the machines empty")
end
local cuts = 0
for at = 1, 500, 9.5 do
  local z = zoo(); t = play(z, { "all", "12", "sample" }, { crashAt = at })
  if not t:find("Finished:", 1, true) then cuts = cuts + 1; t = play(z, {}) end
  has(t, "Finished:", "all, restart at " .. at); judge(z, "all, restart at " .. at)
end
check(cuts > 20, "the restarts of all happened: " .. cuts)

-- making a new species: Ruby + Opal -> Ocean here, with Ocean's default genes
local ruby, opal, other = kind("t.ruby", "Ruby"), kind("t.opal", "Opal"), kind("t.other", "Other")
KINDS[OCEAN] = ocean(); KINDS["t.other"] = other; KINDS["t.harm"] = kind("t.harm", "Harm", HARM)
local function lab(o, bees)
  o = o or {}
  local r = o.harm and "t.harm" or OCEAN
  o.crosses = { { "t.ruby", "t.opal", r } }
  o.species, o.mutations = "", ""
  for u, n in pairs({ ["t.ruby"] = "Ruby", ["t.opal"] = "Opal", ["t.other"] = "Other thing", ["t.harm"] = "Harm" }) do o.species = o.species .. (',{"uid":"%s","name":"%s","temperature":"Normal","humidity":"Normal"}'):format(u, n) end
  if o.rival then o.crosses[2] = { "t.opal", "t.ruby", "t.other" } end
  for _, x in ipairs(o.crosses) do o.mutations = o.mutations .. (',{"aId":"%s","bId":"%s","resultId":"%s","chance":5,"conditions":["Needs a thing."]}'):format(x[1], x[2], x[3]) end
  o.bees = bees or { bee(P, "Ruby", { g = ruby }, 4), bee(D, "Opal", { g = opal }, 6) }
  return world(o)
end
local function make(o, bees, opts, ...) local z = lab(o, bees); return z, play(z, { "make", o and o.harm and "harm" or "ocean", "12", ... }, opts) end
local z
z, t = make(); has(t, "Done: you have the Ocean species gene", "make"); check(speciesHeld(z) == 1 and empty(z) and z.muts >= 1, "make: sampled, machines empty"); check(heldOf(z, P, "t.ruby") == 4 - z.muts and heldOf(z, D, "t.opal") == 6 - z.muts, "make: one pair a run")
if arg[1] == "-v" then print(t) end
z, t = make(nil, nil, nil, "dry"); has(t, "Made from: Ruby Princess + Opal Drone", "make dry"); check(z.muts == 0, "make dry: nothing made"); if arg[1] == "-v" then print(t) end
for i = 1, 25 do z, t = make({ rival = i % 2 == 0 }, nil, nil, "tries=4"); check(t:find("Done: you have the Ocean", 1, true) or t:find("Mutatron runs is reached", 1, true) or t:find("No pair to make", 1, true) or t:find("is reached", 1, true) or t:find("can't", 1, true), "make " .. i .. " ends well\n" .. t:sub(-700)); check(empty(z) and heldOf(z, P, "t.ruby") >= 1, "make " .. i .. ": a Ruby princess is left") end
-- a pair that also gives something else
z, t = make({ rival = true }, nil, nil, "dry"); has(t, "CAREFUL: this pair gives Ocean only about 50% of the time, and otherwise Other thing", "rival"); has(t, "add hand to the command", "rival")
z, t = make(nil, nil, nil, "dry"); lacksText(t, "CAREFUL", "a pair with one result")
do
  -- a wrong bee stands out, and doesn't stop the run
  local wrong, limit = 0, 0
  for i = 1, 30 do
    z, t = make({ rival = true, degrade = 0 })
    local n = select(2, t:gsub("WRONG BEE: the Mutatron gave Other Queen, not Ocean", ""))
    check(n == heldOf(z, Q, "t.other"), "wrong bees: " .. n .. " said, " .. heldOf(z, Q, "t.other") .. " made")
    if n > 0 and t:find("Done: you have the Ocean", 1, true) then wrong = wrong + 1 end
    if n == 3 then limit = limit + 1; has(t, "To cross it yourself instead, type: beeloop hand", "three wrong bees") end
  end
  check(wrong > 0 and limit > 0, "wrong bees, then the right one: " .. wrong .. ", only wrong ones: " .. limit)
  -- by hand: the pair is made ready, never goes into the Mutatron, and it goes on once she's there
  local function her(queen) return queen and { bee(Q, "Ocean", { g = ocean(), mate = ocean() }) } or { bee(P, "Ocean", { g = ocean() }), bee(D, "Ocean", { g = ocean() }) } end
  for i = 0, 12 do
    z = lab({ rival = true, degrade = 0, deaths = { i % 3 == 1 } })
    t = play(z, { "make", "ocean", "12", "hand" }, { hand = her(i % 2 == 1), crashAt = i > 0 and i * 30 or nil })
    if i > 0 then t = t .. play(z, {}, { hand = her(i % 2 == 1) }) end
    has(t, "BY HAND: Cross Ruby Princess + Opal Drone yourself. Then put a purebred Ocean princess and drone, or a queen,", "by hand " .. i); has(t, "Needs a thing.", "by hand " .. i); has(t, "It can also give Other thing", "by hand " .. i)
    has(t, "Done: you have the Ocean species gene", "by hand " .. i); check(z.muts == 0 and empty(z), "by hand " .. i .. ": the Mutatron wasn't used"); check(heldOf(z, P, "t.ruby") >= 3, "by hand " .. i .. ": princesses kept")
    if i == 0 and arg[1] == "-v" then print(t) end
  end
  -- the last princess isn't risked for it; a pair with one result goes to the Mutatron as always
  z = lab({ rival = true }, { bee(P, "Ruby", { g = ruby }), bee(D, "Opal", { g = opal }, 6) }); put(z, geneSample(0, "t.ruby")); z.genes[geneSample(0, "t.ruby").tag] = "t.ruby"
  t = play(z, { "make", "ocean", "12", "hand" }, { hand = her(), crafter = true }); check(z.muts == 0 and heldOf(z, P, "t.ruby") <= 1, "by hand, her last one")
  z, t = make(nil, nil, nil, "hand"); lacksText(t, "BY HAND", "by hand, one result"); check(z.muts >= 1, "by hand, one result: the Mutatron")
  -- restarted while the pair is out being crossed: it says again what to do
  z = lab({ rival = true, degrade = 0 }, { bee(P, "Ruby", { g = ruby }, 2), bee(D, "Opal", { g = opal }, 2) })
  t = play(z, { "make", "ocean", "12", "hand" }, { crashAt = z.clock + 400 })
  for i = #z.ME, 1, -1 do if z.ME[i].name == P or z.ME[i].name == D then table.remove(z.ME, i) end end
  t = play(z, {}, { hand = her() }); has(t, "BY HAND: Cross Ruby Princess + Opal Drone", "by hand, pair out"); has(t, "Queen 1 left", "by hand, pair out")
  -- stopped while it waits, then the Mutatron after all
  z = lab({ rival = true, degrade = 0 }); t = play(z, { "make", "ocean", "12", "hand" }, { quitAt = z.clock + 400 }); has(t, "It still waits for an Ocean princess and drone when you carry on", "by hand, stopped"); has(t, "type: beeloop nohand", "by hand, stopped")
  t = play(z, { "nohand", "tries=9" }); check(z.muts >= 1 and empty(z), "nohand: the Mutatron\n" .. t:sub(-600))
end
-- the last princess is only used with her template held
local one = function() return { bee(P, "Ruby", { g = ruby }), bee(D, "Opal", { g = opal }, 6) } end
z, t = make(nil, one()); has(t, "it would use up your last Ruby princess", "last parent"); check(z.muts == 0 and heldOf(z, P, "t.ruby") == 1, "last parent kept")
z = lab(nil, one()); put(z, template({ [0] = "t.ruby" })); t = play(z, { "make", "ocean", "12" }); check(z.muts >= 1, "last parent with a template is used")
z = lab(nil, one()); put(z, geneSample(0, "t.ruby")); t = play(z, { "make", "ocean", "12" }, { quitAt = 60 }); has(t, "PAUSED: making Ocean uses up the last Ruby princess", "last parent, sample only"); has(t, "Stopped.", "last parent, Q"); check(z.muts == 0 and empty(z), "paused: nothing made")
z, t = make(nil, { bee(P, "Ruby", { g = ruby }, 3), bee(D, "Opal", { g = opal }) }); has(t, "it would use up your last Opal drone", "last drone"); check(z.muts == 0, "last drone kept")
z, t = make(nil, { bee(P, "Ruby", { g = ruby, ignoble = true }, 3), bee(D, "Opal", { g = opal }, 5) }); has(t, "80% of those die", "ignoble parent"); check(z.muts == 0, "ignoble parent kept")
-- the other way round, and hybrids never
z, t = make(nil, { bee(P, "Opal", { g = opal }, 3), bee(D, "Ruby", { g = ruby }, 5) }); has(t, "Making Ocean: Opal Princess + Ruby Drone", "other way round")
do local mix = kind("t.ruby", "Ruby"); mix[0] = { "t.ruby", "t.opal" }; z, t = make(nil, { bee(P, "Ruby", { g = mix }, 3), bee(D, "Opal", { g = opal }, 5) }); has(t, "no purebred Ruby princess", "hybrid parent") end
-- a new queen who needs a risky imprint: only while the pair can be crossed again
for i = 1, 12 do
  local dies = i % 3 == 0
  z, t = make({ harm = true, deaths = dies and { true } or nil }, nil, nil, "lose=3"); check(z.imprints > 0, "harm " .. i .. ": imprinted"); check(empty(z), "harm: machines empty"); if dies then check(z.muts >= 2, "harm: made again after she died") end
end
z, t = make({ harm = true }, { bee(P, "Ruby", { g = ruby }, 2), bee(D, "Opal", { g = opal }, 6) }); has(t, "and no spare pair to make her again", "can't be made again"); check(heldOf(z, Q, "t.harm") == 1 and z.imprints == 0, "the new queen waits unharmed")
-- with the genes of both parents held, samples will do, she's only a spare princess away, so it goes ahead
z = lab({ harm = true, degrade = 0 }, { bee(P, "Ruby", { g = ruby }, 2), bee(D, "Opal", { g = opal }, 6) }); put(z, geneSample(0, "t.ruby")); put(z, geneSample(0, "t.opal")); t = play(z, { "make", "harm", "12" }); lacksText(t, "and no spare pair to make her again", "parents' genes held"); check(z.imprints > 0, "parents' genes held: imprinted")
-- a princess of the new species, but no drone for her: the Mutatron's queen brings drones
z, t = make(nil, { bee(P, "Ocean", { g = ocean() }), bee(P, "Ruby", { g = ruby }, 4), bee(D, "Opal", { g = opal }, 6) }); has(t, "Making Ocean", "princess without drones"); check(z.lives >= 1, "princess without drones: goes on")
-- trouble
z, t = make({ noMutatron = true }); has(t, "doesn't touch a basic Mutatron", "no Mutatron"); z, t = make({ advanced = true }); has(t, "doesn't touch a basic Mutatron", "Advanced Mutatron")
z, t = make({ tank = 3000 }); has(t, "still has only 3000 of the 5000 mB", "mutagen"); check(empty(z) and z.muts == 0, "no mutagen: nothing loaded")
z, t = make({ mutOff = true }); has(t, "the Mutatron hasn't started", "unpowered"); z.o.mutOff = nil; t = play(z, {}); has(t, "Finishing the pair in the Mutatron", "carries on once powered"); check(empty(z), "carried on: empty")
z, t = make({ refuses = true }); has(t, "didn't take the princess", "refused"); check(heldOf(z, P, "t.ruby") == 4 and not z.mut[1], "refused: she's safe")
z, t = make(nil, { bee(D, "Opal", { g = opal }, 5) }); has(t, "no purebred Ruby princess", "no parents")
t = play(lab(), { "make", "nothing", "12" }); has(t, "no species starting with", "unknown"); t = play(lab(), { "make", "ruby", "12" }); has(t, "no mutation gives it", "no mutation"); t = play(lab(), { "make" }); has(t, "make what?", "make alone")
t = play(lab(), { "make", "other t", "12", "dry" }); has(t, "No pair to make Other thing", "start of a name, no mutation")
-- restarts: nothing lost, nothing made twice, and it still ends
do
  local cuts = 0
  local moments = {}
  for at = 1, 330, 3.5 do moments[#moments + 1] = at end
  for at = 1, 70, 0.5 do moments[#moments + 1] = at end -- every moment around the Mutatron's run
  for _, at in ipairs(moments) do
    local z = lab({ degrade = 0 }); t = play(z, { "make", "ocean", "8" }, { crashAt = at })
    if t:find("CRASH", 1, true) or not t:find("Done:", 1, true) then cuts = cuts + 1; t = play(z, {}) end
    check((t:find("Done: you have the Ocean", 1, true) or t:find("runs is reached", 1, true)) and empty(z), "make, restart at " .. at .. "\n" .. t:sub(-900))
    lacksText(t, "hasn't finished", "make, restart at " .. at)
    check(heldOf(z, P, "t.ruby") == 4 - z.muts and heldOf(z, D, "t.opal") == 6 - z.muts, "make, restart at " .. at .. ": parents " .. heldOf(z, P, "t.ruby") .. " after " .. z.muts .. " runs")
  end
  check(cuts > 40, "the restarts of make happened: " .. cuts)
end

-- bringing a species back: its template on a marked spare princess
local function full(uid) local t = { [0] = uid }; for c, a in pairs(UTILITY) do t[c] = a end return template(t) end
local MARK = "forestry.flowersVanilla=yes\nsky=yes\nspare=t.ruby\n"
local function lost(o, bees, held) -- Ocean is lost; Ruby is the spare
  o = o or {}; o.cfg = o.cfg or MARK
  local z = lab(o, bees or { bee(P, "Ruby", { g = ruby }, 4), bee(D, "Ruby", { g = ruby }, 3) })
  if held ~= false then put(z, held or full(OCEAN)) end
  return z
end
z = lost(); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "so Ruby Princess is turned into Ocean with the Ocean template", "restore"); has(t, "Done: ", "restore"); check(heldOf(z, D, OCEAN) >= 12 and heldOf(z, P, OCEAN) == 1 and empty(z) and z.converted == 2, "restore: a princess and a drone turned")
check(heldOf(z, P, "t.ruby") == 3 and heldOf(z, D, "t.ruby") == 2, "restore: one of each used"); if arg[1] == "-v" then print(t) end
t = play(lost(), { "restore", "ocean", "12", "dry" }, { safe = true }); has(t, "a spare Ruby Princess, turned into Ocean (20% chance she dies", "restore dry"); if arg[1] == "-v" then print(t) end
z = lost({ deaths = { true, true } }); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "Done: ", "spares die, the third lives"); check(z.deaths == 2 and heldOf(z, P, "t.ruby") == 1, "two spares lost")
z = lost({ deaths = { true, true, true, true } }); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "Ruby has only its last one, which is kept", "the last spare is kept"); check(heldOf(z, P, "t.ruby") == 1 and empty(z), "one Ruby princess kept")
z = lost({ deaths = { true, true } }); t = play(z, { "restore", "ocean", "12", "spares=2" }, { safe = true }); has(t, "the limit of 2 spare princesses is used up", "spares=2")
z = lost({ cfg = "forestry.flowersVanilla=yes\nsky=yes\n" }); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "you haven't said which species' princesses may be used up", "none marked"); check(z.imprints == 0, "none marked: nothing done")
z = lost(nil, nil, false); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "no Ocean sample or template to make one with", "no template"); check(z.imprints == 0, "no template: nothing done")
z = lost(nil, nil, geneSample(0, OCEAN)); t = play(z, { "restore", "ocean", "12" }, { safe = true, craftAt = 200 }); has(t, "PAUSED: there's no Ocean princess left", "sample only"); has(t, "Done:", "sample only: carries on")
-- a template with only the species gene: she keeps the spare's other genes
z = lost(nil, nil, template({ [0] = OCEAN })); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "Done: ", "bare template")
-- drones still held: only a princess is turned; no marked drones: a plentiful species gives one
z = lost(nil, { bee(P, "Ruby", { g = ruby }, 2), bee(D, "Ocean", { g = ocean() }, 3) }); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "Done: ", "drones held"); check(z.converted == 1, "only a princess turned")
z = lost(nil, { bee(P, "Ruby", { g = ruby }, 2), bee(D, "Opal", { g = opal }, 30), bee(D, "Other", { g = other }, 5) }); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "so Opal Drone is turned into Ocean", "plentiful drone"); check(heldOf(z, D, "t.opal") == 29, "one Opal drone")
z = lost(nil, { bee(P, "Ruby", { g = ruby }, 2), bee(D, "Other", { g = other }, 5) }); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "there's no drone to turn into one", "no drone to spare")
z = lost(nil, { bee(P, "Ruby", { g = ruby }, 3), bee(D, "Ocean", { g = ocean() }, 45) }); t = play(z, { "restore", "ocean", "12" }, { safe = true }); has(t, "Done: you have an Ocean princess or queen and 45", "enough drones, no princess"); check(z.converted == 1 and heldOf(z, P, OCEAN) == 1 and z.lives == 0, "enough drones: only the princess is made")
-- an ordinary run that loses its last princess carries on with a spare
z = lost({ deaths = { true } }, { bee(P, "Ocean", { g = ocean(HARM) }), bee(D, "Ocean", { g = ocean() }, 3), bee(P, "Ruby", { g = ruby }, 3) }); t = play(z, { "ocean", "12" }, { safe = true }); has(t, "she died", "ordinary run"); has(t, "is turned into Ocean", "ordinary run"); has(t, "Done: ", "ordinary run")
-- the Mutatron's parents are brought back too
z = lab({ cfg = MARK:gsub("t.ruby", "t.other"), degrade = 0 }, { bee(P, "Other", { g = other }, 5), bee(D, "Opal", { g = opal }, 6) }); put(z, full("t.ruby")); t = play(z, { "make", "ocean", "12", "lose=3" }); has(t, "so Other Princess is turned into Ruby with the Ruby template", "lost parent"); has(t, "Making Ocean: Ruby Princess + Opal Drone", "lost parent"); check(z.muts >= 1 and empty(z), "lost parent: crossed")
z = lab({ cfg = MARK:gsub("t.ruby", "t.other") }, { bee(P, "Ruby", { g = ruby, ignoble = true }), bee(P, "Other", { g = other }, 5), bee(D, "Other", { g = other }, 5) }); put(z, full("t.ruby")); put(z, full("t.opal")); t = play(z, { "make", "ocean", "12" }, { crafter = true }); has(t, "Making Ocean", "ignoble parent and lost drone"); check(heldOf(z, P, "t.ruby") >= 1, "the ignoble one stays")
z = lab({ cfg = MARK:gsub("t.ruby", "t.other") }, { bee(P, "Other", { g = other, ignoble = true }, 5), bee(D, "Opal", { g = opal }, 5) }); put(z, full("t.ruby")); t = play(z, { "make", "ocean", "12" }); has(t, "has only ignoble ones", "only ignoble spares"); check(z.imprints == 0, "ignoble spares aren't used for the Mutatron")
-- last princess with a template, last drone without: he isn't used up
z = lab(nil, { bee(P, "Ruby", { g = ruby }), bee(D, "Opal", { g = opal }) }); put(z, full("t.ruby")); t = play(z, { "make", "ocean", "12" }); has(t, "it would use up your last Opal drone", "last drone, princess with a template"); check(z.muts == 0, "last drone kept, princess with a template")
-- marking
z = lost({ cfg = "forestry.flowersVanilla=yes\nsky=yes\n" }); t = play(z, { "spare", "ruby,", "other", "thing" }, { safe = true }); has(t, "Ruby, Other thing", "marking"); has(z.files["beeloop.cfg"], "spare=t.ruby,t.other", "marking"); has(z.files["beeloop.cfg"], "flowersVanilla=yes", "marking keeps the flowers")
t = play(z, { "setup" }, { safe = true, answers = { "1", "y" } }); has(z.files["beeloop.cfg"], "spare=t.ruby,t.other", "setup keeps the marks"); t = play(z, { "spare", "none" }, { safe = true }); has(t, "none. For example", "clearing")
t = play(z, { "spare" }, { safe = true }); has(t, "none. For example", "listing")
-- restarts at every moment: never the wrong template, never two bees for one
do
  local cuts = 0
  for at = 1, 130, 0.5 do
    local z = lost(); t = play(z, { "restore", "ocean", "8" }, { safe = true, crashAt = at })
    if not t:find("Done: ", 1, true) then cuts = cuts + 1; t = play(z, {}) end
    check(t:find("Done: ", 1, true) and empty(z), "restore, restart at " .. at .. "\n" .. t:sub(-900))
    check(heldOf(z, P, "t.ruby") == 3 and heldOf(z, P, OCEAN) == 1, "restore, restart at " .. at .. ": one spare used")
    check(inTemplate(z, OCEAN), "restore, restart at " .. at .. ": the template is back")
  end
  check(cuts > 100, "the restarts of restore happened: " .. cuts)
end

-- whole routes
-- Aa + Bb -> Cc; Cc + Dd -> Ee; Ee + Bb -> Goal. Also Aa + Dd -> Goal, but that pair gives Xx and Yy too, and Zz needs a block.
local R = {}
for _, n in ipairs({ "Aa", "Bb", "Cc", "Dd", "Ee", "Goal", "Xx", "Yy", "Zz", "Far", "Wild" }) do R[n] = kind("r." .. n, n); KINDS["r." .. n] = R[n] end
KINDS["r.Ee"] = kind("r.Ee", "Ee", HARM)
local function road(o, bees, crosses)
  o = o or {}; o.crosses, o.species, o.mutations, o.cfg = {}, "", "", o.cfg or "forestry.flowersVanilla=yes\nsky=yes\nspare=r.Aa\n"
  for _, x in ipairs(crosses or { { "Aa", "Bb", "Cc" }, { "Cc", "Dd", "Ee" }, { "Ee", "Bb", "Goal" }, { "Aa", "Dd", "Goal" }, { "Aa", "Dd", "Xx" }, { "Dd", "Aa", "Yy" }, { "Goal", "Wild", "Far" } }) do
    o.crosses[#o.crosses + 1] = { "r." .. x[1], "r." .. x[2], "r." .. x[3] }
    o.mutations = o.mutations .. (',{"aId":"r.%s","bId":"r.%s","resultId":"r.%s","chance":5,"conditions":["Needs a thing."]}'):format(x[1], x[2], x[3])
  end
  for n in pairs(R) do o.species = o.species .. (',{"uid":"r.%s","name":"%s","temperature":"Normal","humidity":"Normal"}'):format(n, n) end
  o.labware, o.blanks = 3000, 3000
  o.bees = bees or { bee(P, "Aa", { g = R.Aa }, 12), bee(D, "Aa", { g = R.Aa }, 4), bee(D, "Bb", { g = R.Bb }, 12), bee(D, "Dd", { g = R.Dd }, 12) }
  return world(o)
end
local function goes(z, ...) return play(z, { "route", ... }, { safe = true, crafter = true }) end
local clean = { { "Aa", "Bb", "Cc" }, { "Cc", "Dd", "Ee" }, { "Ee", "Bb", "Goal" } }
z = road(nil, nil, clean); t = goes(z, "goal", "12", "dry"); has(t, " 1  make Cc: Aa princess + Bb drone", "route dry"); has(t, " 3  make Goal: Ee princess + Bb drone", "route dry"); has(t, "3 steps, 3 in the Mutatron", "route dry"); check(z.muts == 0, "route dry: nothing done"); if arg[1] == "-v" then print(t) end
z = road(nil, nil, clean); t = goes(z, "goal", "12", "lose=9", "tries=9"); if arg[1] == "-v" then print(t) end
has(t, "Route finished: you have the Goal gene", "route"); check(empty(z) and not z.files["beeloop.state"], "route: machines empty, state gone"); check(z.crafted and z.crafted >= 2, "route: templates crafted " .. tostring(z.crafted))
-- with a spare princess of every parent there's nothing to craft
z = road(nil, { bee(P, "Aa", { g = R.Aa }, 5), bee(P, "Dd", { g = R.Dd }, 5), bee(P, "Bb", { g = R.Bb }, 5), bee(D, "Bb", { g = R.Bb }, 12) }, clean); t = goes(z, "goal", "12", "dry"); has(t, "No templates to craft", "new species as drones"); has(t, "make Ee: Dd princess + Cc drone", "new species as drones")
-- a pair with other results is shorter but worse than two clean steps only if it costs more
t = goes(road(), "goal", "12", "dry"); has(t, "make Goal: Aa princess + Dd drone (can also give Xx or Yy)", "short but risky")
-- a held species with one princess is sampled first
z = road(nil, { bee(P, "Aa", { g = R.Aa }), bee(D, "Aa", { g = R.Aa }, 30), bee(D, "Bb", { g = R.Bb }, 12) }, { { "Aa", "Bb", "Goal" } }); t = goes(z, "goal", "12", "dry"); has(t, " 1  sample Aa (you have 30 drones)", "sample first"); has(t, "needs the Aa template", "sample first")
t = goes(z, "goal", "12", "lose=9", "tries=9"); check(t:find("Route finished", 1, true) or t:find("no route", 1, true) or t:find("No pair", 1, true), "sample first ends well\n" .. t:sub(-500)); check(empty(z), "sample first: empty")
-- two steps that can only give the right bee beat one that gives any of three
t = goes(road(nil, nil, { { "Aa", "Bb", "Cc" }, { "Cc", "Dd", "Goal" }, { "Aa", "Dd", "Goal" }, { "Aa", "Dd", "Xx" }, { "Dd", "Aa", "Yy" } }), "goal", "12", "dry"); has(t, "make Goal: Cc princess + Dd drone", "clean beats risky")
-- a last princess with a harmful effect can't be imprinted, so her species can't be bred up to sample it
t = goes(road(nil, { bee(P, "Aa", { g = kind("r.Aa", "Aa", HARM) }), bee(D, "Aa", { g = R.Aa }, 2), bee(D, "Bb", { g = R.Bb }, 12) }, { { "Aa", "Bb", "Goal" } }), "goal", "12", "dry"); check(t:find("needs a spare pristine princess", 1, true) and t:find("turn into: Bb (none left)", 1, true) and not t:find("sample Aa", 1, true), "a last harmful princess isn't bred for sampling\n" .. t:sub(-600))
-- two princesses and one drone are enough to start from, and so is a mated queen alone
z = road(nil, { bee(P, "Aa", { g = R.Aa }, 2), bee(D, "Aa", { g = R.Aa }), bee(P, "Bb", { g = R.Bb }, 3) }, { { "Aa", "Bb", "Goal" } }); t = goes(z, "goal", "12", "lose=9", "tries=9"); has(t, " 1  sample Aa (you have 1 drone)", "one drone"); has(t, "make Goal: Bb princess + Aa drone", "one drone"); has(t, "Route finished", "one drone")
z = road(nil, { bee(Q, "Aa", { g = R.Aa, mate = R.Aa }), bee(P, "Bb", { g = R.Bb }, 3) }, { { "Aa", "Bb", "Goal" } }); t = goes(z, "goal", "12", "lose=9", "tries=9"); has(t, "Route finished", "a queen alone")
t = goes(road(nil, { bee(P, "Aa", { g = R.Aa }, 4), bee(P, "Bb", { g = R.Bb }, 3) }, { { "Aa", "Bb", "Goal" } }), "goal", "12"); has(t, "Aa drones (you only have princesses)", "only princesses")
-- no way there
t = goes(road(nil, nil), "far", "12"); has(t, "no route to Far", "no route"); has(t, "Missing: Wild", "no route")
t = goes(road(nil, { bee(P, "Aa", { g = R.Aa }), bee(D, "Aa", { g = R.Aa }, 2), bee(D, "Bb", { g = R.Bb }, 12) }, { { "Aa", "Bb", "Goal" } }), "goal", "12"); check(t:find("no route to Goal", 1, true) or t:find("sample Aa", 1, true), "a single princess")
z = road({ cfg = "forestry.flowersVanilla=yes\nsky=yes\n" }, nil, clean); put(z, geneSample(0, "r.Goal")); t = goes(z, "goal", "12"); has(t, "is there already", "goal held")
t = goes(road({ noMutatron = true }, nil, clean), "goal", "12"); has(t, "doesn't touch a basic Mutatron", "route needs the Mutatron"); t = goes(road(), "goal"); has(t, "how many drones", "route without a number")
-- many runs, deaths and all: never ends with a traceback, full machines or a lost last princess (the SAFETY alarms)
do
  local won = 0
  for i = 1, 14 do
    local d = {}; for k = 1, 60 do d[k] = math.random(5) == 1 end
    z = road({ deaths = d }, nil, clean); t = goes(z, "goal", "12")
    for _ = 1, 6 do if t:find("Route finished", 1, true) then break end; t = play(z, {}, { safe = true, crafter = true }) end
    if t:find("Route finished", 1, true) then won = won + 1 end
    check(empty(z), "route " .. i .. ": machines are empty\n" .. t:sub(-600))
  end
  check(won >= 10, "most routes get there: " .. won .. " of 14")
end
-- every bee the Mutatron gives is ignoble: they're bred and sampled all the same, and the goal ends up pristine
do
  local done, gambles = 0, 0
  for i = 1, 8 do
    z = road({ degrade = 100 }, nil, clean); t = goes(z, "goal", "12", "lose=9", "tries=9")
    has(t, "ignoble: she breeds drones just as well", "ignoble"); check(empty(z), "ignoble: empty")
    if t:find("Route finished", 1, true) then
      done = done + 1; has(t, "and a pristine princess", "ignoble goal"); check(heldOf(z, P, "r.Goal", true) == 1, "the goal's princess is pristine\n" .. t:sub(-900))
    end
    gambles = gambles + (z.gambled or 0)
  end
  check(done >= 6, "ignoble routes finish: " .. done .. " of 8"); print("ignoble ones risked on the way: " .. gambles)
  -- a pristine goal costs no spare
  z = road({ degrade = 0 }, nil, { { "Aa", "Bb", "Goal" } }); t = goes(z, "goal", "12", "lose=9"); has(t, "and a pristine princess", "pristine goal"); check((z.converted or 0) == 0, "pristine goal: nobody turned")
  -- nobody to spare: it says so and still finishes; later, only the princess is made
  z = road({ degrade = 100, cfg = "forestry.flowersVanilla=yes\nsky=yes\n" }, nil, { { "Aa", "Bb", "Goal" } }); t = goes(z, "goal", "12", "lose=9", "tries=9")
  has(t, "You have no pristine Goal princess, and you haven't said which species", "no spare"); has(t, "but no pristine princess", "no spare")
  t = goes(z, "goal", "12"); has(t, "is there already", "still no spare")
  z.files["beeloop.cfg"] = z.files["beeloop.cfg"] .. "spare=r.Aa\n"; local muts = z.muts
  t = goes(z, "goal", "12", "dry"); has(t, "no pristine princess. A spare Aa Princess is turned into one", "only the princess, dry")
  t = goes(z, "goal", "12"); has(t, "Route finished", "only the princess"); check(z.muts == muts and heldOf(z, P, "r.Goal", true) == 1 and empty(z), "only the princess")
  -- a route stopped only by the lack of a spare names the princess it needs, and who could be marked
  for _, way in ipairs({ { "Cc", "Dd", "Ee" }, { "Dd", "Cc", "Ee" } }) do
    z = road(nil, { bee(P, "Cc", { g = R.Cc, ignoble = true }), bee(D, "Dd", { g = R.Dd }, 12), bee(P, "Xx", { g = R.Xx }, 2), bee(P, "Yy", { g = R.Yy }) }, { way, { "Ee", "Dd", "Goal" } }); put(z, full("r.Cc"))
    t = goes(z, "goal", "12"); has(t, "needs a spare pristine princess", "no spare for the route"); has(t, "turn into: Cc (ignoble)", "no spare for the route"); has(t, "You have pristine princesses to spare of: Xx.", "no spare for the route"); check(z.muts == 0, "no spare for the route")
    t = play(z, { "spare", "aa,", "xx" }, { safe = true }); t = goes(z, "goal", "12", "dry"); has(t, "make Ee: Cc princess + Dd drone", "once Xx is marked")
  end
  -- the same for make, with spares that die, restarts and Q
  for i = 1, 24 do
    z = road({ degrade = 100, deaths = { i % 3 == 0, i % 4 == 0 } }, nil, { { "Aa", "Bb", "Goal" } })
    t = play(z, { "make", "goal", "10", "lose=9", "tries=9" }, { safe = true, crafter = true, crashAt = i % 2 == 0 and i * 30 or nil, quitAt = i % 2 == 1 and i * 30 or nil })
    for _ = 1, 4 do if t:find("Done: you have the Goal", 1, true) then break end; t = play(z, {}, { safe = true, crafter = true }) end
    check(empty(z), "make, ignoble, cut " .. i); check(not t:find("Done: you have the Goal", 1, true) or heldOf(z, P, "r.Goal", true) == 1, "make, ignoble, cut " .. i .. ": one pristine princess\n" .. t:sub(-900))
    check(t:find("Done: you have the Goal", 1, true) or t:find("No pair", 1, true) or t:find("runs is reached", 1, true), "make, ignoble, cut " .. i .. " gets there\n" .. t:sub(-900))
  end
end
-- restarts and Q at many moments
do
  local won, cuts = 0, 0
  for i = 1, 40 do
    z = road({ degrade = 0 }, nil, clean); t = play(z, { "route", "goal", "10", "lose=9", "tries=9" }, { safe = true, crafter = true, crashAt = i % 2 == 0 and i * 37.5 or nil, quitAt = i % 2 == 1 and i * 37.5 or nil })
    for _ = 1, 4 do if t:find("Route finished", 1, true) then break end; cuts = cuts + 1; t = play(z, {}, { safe = true, crafter = true }) end
    if t:find("Route finished", 1, true) then won = won + 1 end
    check(empty(z), "route cut at " .. i * 37.5 .. "\n" .. t:sub(-600))
    check(not t:find("STOPPED", 1, true), "route cut at " .. i * 37.5 .. " isn't stopped by an error\n" .. t:sub(-400))
  end
  check(won >= 34 and cuts > 12, "cut routes get there: " .. won .. " of 40, cuts " .. cuts)
end

-- the robot crafts the templates: the utility template and the samples are kept, nobody is asked
do
  local function utilityHeld(z) local n = 0; for _, s in ipairs(z.ME) do local g = TEMPLATES[s.tag]; if g and not g[0] and g[2] == UTILITY[2] then n = n + s.size end end return n end
  local function samplesOf(z, u) local n = 0; for _, s in ipairs(z.ME) do if SAMPLES[s.tag] and SAMPLES[s.tag][1] == 0 and SAMPLES[s.tag][2] == u then n = n + s.size end end return n end
  z = road({ robot = true }, nil, clean); t = goes(z, "goal", "12", "dry"); has(t, "The robot crafts: Cc, Ee, Goal templates.", "robot, dry: every species on the way"); has(t, "the robot crafts templates: Genetic Transposer on side 1, robot on side 4 of transposer tp2-seco", "robot found")
  has(t, "40 blank Genetic Templates for the robot", "robot, blanks counted")
  -- crafting on its own: beeloop template
  z = road({ robot = true }, nil, clean)
  for _, u in ipairs({ "r.Aa", "r.Bb", "r.Dd" }) do local x = geneSample(0, u); z.genes[x.tag] = u; put(z, x) end
  t = play(z, { "template", "all", "dry" }, { safe = true }); has(t, "The robot crafts 3 templates: Aa, Bb, Dd.", "template all, dry"); check(z.robotCrafts == 0, "template dry: nothing crafted")
  t = play(z, { "template", "aa,", "dd" }, { safe = true }); has(t, "Done: 2 templates crafted.", "template two"); check(inTemplate(z, "r.Aa") and inTemplate(z, "r.Dd") and not inTemplate(z, "r.Bb"), "template two: those two")
  check(samplesOf(z, "r.Aa") == 1 and samplesOf(z, "r.Dd") == 1 and utilityHeld(z) == 1 and empty(z), "template two: samples and utility kept, machines empty")
  t = play(z, { "template", "all" }, { safe = true }); has(t, "Done: 1 template crafted.", "template all"); check(inTemplate(z, "r.Bb"), "template all: Bb")
  t = play(z, { "template", "aa" }, { safe = true }); has(t, "The Aa template is held already.", "template held"); has(t, "Nothing to craft.", "template held")
  t = play(road(nil, nil, clean), { "template", "aa" }, { safe = true }); has(t, "no robot to craft with", "template without a robot")
  for i = 1, 6 do
    z = road({ robot = true, deaths = i > 3 and { true, false, true } or nil }, nil, clean); t = play(z, { "route", "goal", "12", "lose=9", "tries=9" }, { safe = true })
    for _ = 1, 4 do if t:find("Route finished", 1, true) then break end; t = play(z, {}, { safe = true }) end
    if i == 1 then has(t, "Route finished", "robot route"); has(t, "The robot crafts the ", "robot route"); if arg[1] == "-v" then print(t) end end
    lacksText(t, "sample into a copy of the utility template", "robot route " .. i)
    check(z.robotCrafts >= 1 and not z.crafted, "robot route " .. i .. ": the robot crafted " .. z.robotCrafts)
    check(empty(z), "robot route " .. i .. ": machines and robot empty\n" .. t:sub(-600)); check(utilityHeld(z) >= 1, "robot route " .. i .. ": the utility template is kept: " .. utilityHeld(z))
    for _, u in ipairs({ "r.Aa", "r.Cc", "r.Ee" }) do if inTemplate(z, u) then check(samplesOf(z, u) >= 1, "robot route " .. i .. ": the " .. u .. " sample is kept") end end
  end
  -- sampling makes each template as soon as the gene is gained, and stops making them once the blanks run out
  local function sampled(n)
    z = road({ robot = true, blankTemplates = n }, { bee(P, "Aa", { g = R.Aa }, 2), bee(D, "Aa", { g = R.Aa }, 40), bee(P, "Bb", { g = R.Bb }, 2), bee(D, "Bb", { g = R.Bb }, 40) }, clean)
    return play(z, { "all", "12", "sample" }, { safe = true })
  end
  t = sampled(nil); has(t, "Finished: 2 species genes gained", "sample all, robot"); has(t, "The Aa gene is held. The robot crafts the Aa template.", "sample all, robot")
  check(inTemplate(z, "r.Aa") and inTemplate(z, "r.Bb") and samplesOf(z, "r.Aa") == 1 and samplesOf(z, "r.Bb") == 1 and utilityHeld(z) == 1 and empty(z), "sample all, robot: both templates, samples kept, empty")
  lacksText(t, "not crafted into a template yet", "sample all, robot")
  t = sampled(1); has(t, "Finished: 2 species genes gained", "sample all, one blank"); has(t, "Sampled, but not crafted into a template yet: ", "sample all, one blank"); check(z.robotCrafts == 1 and empty(z), "sample all, one blank: one crafted")
  -- the robot's interface has no Adapter: found out at the start, and crafted by hand
  z = road({ robot = true, noAdapter2 = true }, nil, clean); t = play(z, { "route", "goal", "12", "lose=9", "tries=9" }, { safe = true, crafter = true })
  has(t, "didn't stock a test labware", "no second Adapter"); has(t, "Route finished", "no second Adapter"); check(z.robotCrafts == 0 and z.crafted and empty(z), "no second Adapter: crafted by hand, empty")
  -- no blank templates: the player crafts, as before
  z = road({ robot = true, blankTemplates = 0 }, nil, clean); t = play(z, { "route", "goal", "12", "lose=9", "tries=9" }, { safe = true, crafter = true })
  has(t, "no blank Genetic Templates in the bees' ME system: the robot needs them", "no blank templates"); has(t, "there are no blank Genetic Templates", "no blank templates"); has(t, "Route finished", "no blank templates"); check(z.crafted and z.robotCrafts == 0 and empty(z), "no blank templates: crafted by hand")
  -- beecraft isn't running: it stops, and carries on once it is
  z = road({ robot = true, robotOff = true }, nil, clean); t = play(z, { "route", "goal", "12", "lose=9", "tries=9" }, { safe = true })
  has(t, "is beecraft running on it", "robot off"); z.o.robotOff = nil; t = play(z, {}, { safe = true })
  for _ = 1, 3 do if t:find("Route finished", 1, true) then break end; t = play(z, {}, { safe = true }) end
  has(t, "Route finished", "robot off, then on"); check(empty(z) and utilityHeld(z) >= 1, "robot off, then on: empty, utility template kept")
  -- the transposer is at the robot's side
  z = road({ robot = true, robotSide = true }, nil, clean); t = play(z, { "route", "goal", "12", "lose=9", "tries=9" }, { safe = true }); has(t, "not at its side", "robot side")
  -- restarts and Q while it copies and crafts
  local won = 0
  for i = 1, 80 do
    z = road({ robot = true, degrade = 0 }, nil, clean); t = play(z, { "route", "goal", "10", "lose=9", "tries=9" }, { safe = true, crashAt = i % 2 == 0 and 150 + i * 11.5 or nil, quitAt = i % 2 == 1 and 150 + i * 11.5 or nil })
    for _ = 1, 4 do if t:find("Route finished", 1, true) then break end; t = play(z, {}, { safe = true }) end
    if t:find("Route finished", 1, true) then won = won + 1 end
    check(empty(z), "robot, cut " .. i .. ": empty\n" .. t:sub(-600)); check(utilityHeld(z) >= 1, "robot, cut " .. i .. ": the utility template is kept: " .. utilityHeld(z)) -- a copy cut short comes back as a second one
    lacksText(t, "STOPPED", "robot, cut " .. i)
  end
  check(won >= 72, "robot, cut routes get there: " .. won .. " of 80"); print("robot routes cut and finished: " .. won .. " of 80")
end

-- a parent's sample is taken out to be crafted while the new queen's daughters need imprints
do
  local waited = 0
  for i = 1, 24 do
    z = road({ degrade = 0 }, { bee(P, "Cc", { g = R.Cc }), bee(D, "Cc", { g = R.Cc }, 6), bee(D, "Dd", { g = R.Dd }, 6) }, { { "Cc", "Dd", "Ee" } })
    for _, u in ipairs({ "r.Cc", "r.Dd" }) do local s = geneSample(0, u); z.genes[s.tag] = u; put(z, s) end
    t = play(z, { "route", "ee", "12", "lose=9" }, { safe = true, crafter = true, takeAt = 20 + i * 9, take = "r.Dd", away = i % 4 == 0 and 3000 or 120 })
    if t:find("can't be found now", 1, true) then waited = waited + 1; has(t, "The Dd gene was in the bees' ME system earlier", "gene taken out"); if i % 4 ~= 0 then has(t, "Back again.", "gene taken out") end end
    check(empty(z), "gene taken out: empty"); lacksText(t, "HUNG", "gene taken out")
  end
  check(waited > 0, "a gene was missed: " .. waited); print("waited for a gene: " .. waited)
end
-- beeplan names a species by its UID: two can share a name
do
  KINDS["r.twin"] = kind("r.twin", "Aa")
  z = road(nil, { bee(D, "Aa", { g = R.Aa }, 30), bee(D, "Aa", { g = KINDS["r.twin"] }, 200) }, clean); t = play(z, { "r.twin", "20", "sample" }, { safe = true })
  has(t, "Done: you have the Aa species gene", "by UID"); check(heldOf(z, D, "r.Aa") == 30 and heldOf(z, D, "r.twin") < 200, "by UID: only that species is sampled")
end
-- species that need something at the Mutatron: a block under it, or a date
do
  local AM, ME = "gregtech.bee.speciesAmericium", "forestry.speciesMerry"
  KINDS[AM], KINDS[ME] = kind(AM, "Americium"), kind(ME, "Merry")
  local function strict(uid, cond, refuses, rival)
    local o = { refuses = refuses, degrade = 0, crosses = { { "r.Aa", "r.Bb", uid } }, labware = 3000, blanks = 3000, cfg = "forestry.flowersVanilla=yes\nsky=yes\n",
      bees = { bee(P, "Aa", { g = R.Aa }, 4), bee(D, "Bb", { g = R.Bb }, 6) }, species = "" }
    for u, n in pairs({ ["r.Aa"] = "Aa", ["r.Bb"] = "Bb", ["r.Xx"] = "Xx", [AM] = "Americium", [ME] = "Merry" }) do o.species = o.species .. (',{"uid":"%s","name":"%s","temperature":"Normal","humidity":"Normal"}'):format(u, n) end
    o.mutations = (',{"aId":"r.Aa","bId":"r.Bb","resultId":"%s","chance":5,"conditions":["%s","Inspired by ","[someone, "]}'):format(uid, cond)
    if rival then o.mutations = o.mutations .. ',{"aId":"r.Aa","bId":"r.Bb","resultId":"r.Xx","chance":5,"conditions":[]}' end
    return world(o)
  end
  local block = "Requires Block of Americium as a foundation."
  z = strict(AM, block, 900); t = play(z, { "route", "americium", "12" }, { safe = true })
  has(t, "PAUSED: Americium needs this at the Mutatron: " .. block .. " Put that block directly under the Mutatron.", "block"); lacksText(t, "Inspired", "block"); has(t, "Route finished", "block"); check(empty(z) and z.refused > 5 and z.muts >= 1, "block: tried again until it was there")
  z = strict(AM, block, 1e9); t = play(z, { "route", "americium", "12" }, { safe = true, quitAt = 300 })
  has(t, "is safe in the ME system; the drone waits", "block, Q"); check(heldOf(z, P, "r.Aa") == 4 and z.mut[2] and not z.mut[1], "block, Q: she's safe, he waits")
  z.o.refuses = nil; t = play(z, {}, { safe = true }); has(t, "Route finished", "block, carried on"); check(empty(z) and heldOf(z, D, "r.Bb") == 6 - z.muts, "block, carried on with the same drone")
  for i = 1, 12 do -- restarts while it waits and tries again
    z = strict(AM, block, 250); t = play(z, { "route", "americium", "12" }, { safe = true, crashAt = 5 + i * 21.5 }); t = play(z, {}, { safe = true }); has(t, "Route finished", "block, restart " .. i); check(empty(z), "block, restart: empty")
  end
  -- without its date this pair gives another bee, and the Mutatron takes it all the same
  z = strict(ME, "Occurs between December 21 and December 27.", nil, true); t = play(z, { "route", "merry", "12" }, { safe = true, quitAt = 3000 })
  has(t, "PAUSED: Making Merry only works if this is met at the Mutatron: Occurs between December 21", "date"); has(t, "Otherwise this pair gives Xx", "date"); check(z.muts == 0 and heldOf(z, P, "r.Aa") == 4 and empty(z), "date: nothing used before you say so")
  z = strict(ME, "Occurs between December 21 and December 27.", nil, true); t = play(z, { "route", "merry", "12" }, { safe = true, yAt = 500 }); has(t, "Route finished", "date, Y"); check(z.muts >= 1, "date, Y: made")
end

-- first run asks for the surroundings
w = world({ bees = stock() }); w.files["beeloop.cfg"] = nil
t = play(w, { "setup" }, { answers = { "1 2 4", "y" } }); has(t, "Saved: 3 kinds", "setup"); has(w.files["beeloop.cfg"], "extrabees.flower.rock=yes", "setup file")
t = play(w, { "setup" }, { answers = { "2", "y" } }); has(t, "needs a vanilla flower", "setup without one")

-- the server restarts at every moment of a run: nothing is lost and it always finishes
local crashes = 0
for at = 1, 150, 1.5 do
  local g = ocean({ [13] = F .. "effectIgnition" })
  w = world({ bees = { bee(P, "Ocean", { g = g }), bee(D, "Ocean", { g = g }, 4) }, life = 9 })
  t = play(w, { "ocean", "14" }, { crashAt = at })
  if t:find("CRASH", 1, true) or not t:find("Done:", 1, true) then
    crashes = crashes + 1
    t = play(w, {})
  end
  check(t:find("Done:", 1, true) and empty(w), "restart at " .. at .. " finishes\n" .. t:sub(-900))
  check(count(w, P) == 1, "restart at " .. at .. ": one princess, not " .. count(w, P))
end
check(crashes > 40, "the restarts happened: " .. crashes)
print(("%s: beeloop %d checks, %d failed"):format(_VERSION, checks, fails))
if fails > 0 then os.exit(1) end
