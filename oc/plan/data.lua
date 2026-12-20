-- data.lua -- everything beeplan knows, read from beedump's files: one record per species, the
-- route engine's inputs, and the Book of Biomes. The views only read what this returns.
--
-- A species record (d.species[name]):
--   name, uid    the planner's name for it, and its Forestry UID (nil in old dumps)
--   climate      { t = "Hot", h = "Arid" }, nil when the dump doesn't say
--   princesses   princesses and queens held
--   drones       drones held
--   sample       species gene samples held
--   template     gene templates held with the species gene in them (crafting one uses up the sample)
local C = require("beecore")
local J = require("json")
local Z = require("inflate")
local N = require("nbt")
local D = require("beedata")
local fs = require("filesystem")

local Data = {}
local NOTHING = {}

---------------------------------------------------------------- reading beedump's files
-- Calls on(key, element) for each element of the file's arrays. Only one element is in memory
-- at a time: a whole decoded file doesn't fit beside the planner on a 2 MB computer.
local function each(path, on, yield)
  local f = io.open(path, "rb")
  if not f then return false end
  local n = 0
  local ok, err = pcall(J.each, function() return f:read(4096) end, function(key, v)
    on(key, v)
    n = n + 1
    if n % 20 == 0 then yield() end
  end)
  f:close()
  if not ok then error(path:match("[^/]*$") .. ": " .. tostring(err), 0) end
  return true
end

local function decodeNbt(hex)
  if type(hex) ~= "string" then return nil end
  local ok, t = pcall(function() return N.parse(Z.gunzip(Z.unhex(hex))) end)
  return ok and t or nil
end

function Data.stamp(home)
  return fs.lastModified and fs.lastModified(home .. "/bee_stock.json") or 0
end

function Data.load(home, yield)
  yield = yield or function() end
  local at = Data.stamp(home)
  local list, natives = {}, {}
  local found = each(home .. "/bee_mutations.json", function(key, v)
    if key == "mutations" then list[#list + 1] = v
    elseif key == "species" then natives[#natives + 1] = { uid = v.uid, name = v.name, temperature = v.temperature, humidity = v.humidity } end
  end, yield)
  if not found then return nil, "no " .. home .. "/bee_mutations.json yet: press F6 to run beedump" end
  local M = C.normMutations(list)
  list = nil
  local ids = C.speciesKeys(M)
  local climate = C.speciesClimate(natives, ids)
  natives = nil

  local bees = {}
  each(home .. "/bee_stock.json", function(key, b)
    if key ~= "bees" then return end
    local r = { label = b.label, size = b.size, role = b.role, active = b.active, inactive = b.inactive }
    for k, v in pairs(N.beeSpecies(decodeNbt(b.nbt)) or NOTHING) do r[k] = v end
    bees[#bees + 1] = r
  end, yield)
  bees = C.orientBees(bees, ids)
  local my = C.resolveStock(C.normStock(bees, ids), C.variants(M), {})

  local d = { at = at, M = M, my = my, own = C.owned(my, {}), climate = climate,
    tol = C.princessTol(bees, ids), fert = C.princessFert(bees, ids),
    info = C.speciesInfo(ids, D), species = {}, names = {}, samples = 0 }
  d.defTol = C.speciesTol(d.info)
  bees = nil

  local function record(name)
    local r = d.species[name]
    if not r then
      r = { name = name, climate = climate[name], princesses = 0, drones = 0, sample = 0, template = 0 }
      d.species[name] = r
    end
    return r
  end
  -- names: every species in the mutation list, which is what can be searched and planned
  for _, m in ipairs(M) do for _, k in ipairs({ "a", "b", "r" }) do
    if not d.species[m[k]] then record(m[k]); d.names[#d.names + 1] = m[k] end
  end end
  table.sort(d.names)
  for uid, name in pairs(ids) do if d.species[name] then d.species[name].uid = uid end end
  for _, name in ipairs(my.keys) do
    local r, v = record(name), C.oget(my, name)
    r.princesses, r.drones = v.princess + v.queen, v.drone
  end

  -- chromosome 0 of a Gendustry sample, or of a template, holds a species
  each(home .. "/bee_genes.json", function(key, it)
    local g = key == "items" and N.geneInfo(decodeNbt(it.nbt))
    for _, s in ipairs(g and (g.samples or { g }) or {}) do
      if s.chromosome == 0 and s.allele then
        local r = record(ids[s.allele] or s.allele)
        if not Data.gene(r) then d.samples = d.samples + 1 end
        r[g.kind] = r[g.kind] + (it.size or 1)
      end
    end
  end, yield)
  return d
end

-- what holds a species' gene, such as "2 species samples and 1 species template", or nil
function Data.gene(r)
  local t = {}
  for _, k in ipairs({ "sample", "template" }) do
    if r[k] > 0 then t[#t + 1] = ("%d species %s%s"):format(r[k], k, r[k] == 1 and "" or "s") end
  end
  return t[1] and table.concat(t, " and ")
end

-- princesses and drones held of a species
function Data.held(d, name)
  local r = d.species[name]
  if not r then return 0, 0 end
  return r.princesses, r.drones
end

-- the species a typed name means: exact, or the only one starting with it
function Data.find(d, q)
  q = q:lower()
  local hit
  for _, n in ipairs(d and d.names or NOTHING) do
    local l = n:lower()
    if l == q then return n end
    if l:sub(1, #q) == q then
      if hit then hit = false elseif hit == nil then hit = n end
    end
  end
  return hit or nil
end

---------------------------------------------------------------- products
function Data.makes(d, name) return d.info[name] end
function Data.whoMakes(d, q) return C.whoMakes(d.info, q, D) end

---------------------------------------------------------------- Book of Biomes
-- the first `max` biomes of a list, and how many there were
local function short(list, max)
  local out = { total = #list }
  for i = 1, math.min(max, #list) do
    local b = list[i]
    out[i] = { pg = b.pg, n = b.n, q = b.q }
  end
  return out
end

-- Where a princess with her species' default genes (so a newly made one) can work; nil when the
-- dump has no climate for her:
--   native   her own climate
--   home     biomes with exactly that climate
--   also     other climates she tolerates: { t=, h=, biome = one of them, total = how many }
--   tol      her tolerance, nil when it isn't known (then `also` is empty)
--   upgrades when no page has her climate: what makes it in a GregTech Industrial Apiary
-- No biome in the pack has the climates in UPGRADES. Worked out from GT5-Unofficial 5.09.54.277:
-- Hell makes the biome the Nether (Hellish, rainfall 0) and Winter makes it Taiga (0.25, 0.8);
-- each Humidifier adds 0.125 rainfall and each Cooler takes off 0.125 temperature.
local UPGRADES = {
  ["Hellish/Normal"] = "Hell + 3 Humidifiers",
  ["Hellish/Damp"] = "Hell + 7 Humidifiers",
  ["Icy/Damp"] = "Winter + 1 Humidifier + 2 Coolers",
}
local PLAIN = { cond = {} }
-- a species' default tolerance; nil when its genes aren't known
local function tolerance(r)
  local g = r.uid and D.genes(r.uid)
  return g and { t = C.tolRange("tolerance" .. g.tt:gsub(" ", "")), h = C.tolRange("tolerance" .. g.ht:gsub(" ", "")) } or nil
end
-- (worked out each time, not kept: pages for all 449 species would take about 1 MB)
function Data.pages(d, name, book)
  local r = d.species[name]
  if not r or not r.climate then return nil end
  local tol = tolerance(r)
  local home, also, byClimate = {}, {}, {}
  for _, b in ipairs(C.stepBiomes(name, PLAIN, { climate = d.climate, defTol = { [name] = tol } }, nil, book or D.biomeList()) or NOTHING) do
    if b.t == r.climate.t and b.h == r.climate.h then home[#home + 1] = b
    else
      local k = b.t .. "/" .. b.h
      if not byClimate[k] then
        byClimate[k] = { t = b.t, h = b.h, biome = { pg = b.pg, n = b.n, q = b.q }, total = 0 }
        also[#also + 1] = byClimate[k]
      end
      byClimate[k].total = byClimate[k].total + 1
    end
  end
  return { native = r.climate, tol = tol, home = short(home, 8), also = also,
    upgrades = #home == 0 and UPGRADES[r.climate.t .. "/" .. r.climate.h] or nil }
end
function Data.upgrades(t, h) return UPGRADES[tostring(t) .. "/" .. tostring(h)] end

-- "95F 90%", "warm damp", "0.95 0.9", "35C" -> { t = "Warm", h = "Damp", tRaw=, hRaw= }, or nil and why not.
-- Numbers are a biome's raw values, or as the info overlay shows them (95°F = 0.95, 90% = 0.9);
-- the categories use Forestry's cut-offs.
local TEMP_WORDS = { icy = 1, cold = 2, normal = 3, warm = 4, hot = 5, hellish = 6, nether = 6 }
local HUM_WORDS = { arid = 1, dry = 1, normal = 2, damp = 3, humid = 3, wet = 3 }
local function word(words, tok) -- "norm" will do for "normal"
  if words[tok] or #tok < 3 then return words[tok] end
  for w, i in pairs(words) do if w:sub(1, #tok) == tok then return i, w end end
end
local function tempIndex(raw)
  if raw > 1.0 then return 5 elseif raw > 0.85 then return 4 elseif raw > 0.35 then return 3 elseif raw > 0 then return 2 end
  return 1
end
local function humIndex(raw)
  if raw > 0.85 then return 3 elseif raw >= 0.3 then return 2 end
  return 1
end
function Data.parseClimate(q)
  local t, h, tRaw, hRaw
  for tok in q:lower():gmatch("[^%s,/+&]+") do
    local num, unit, pctSign = (tok:gsub("\194\176", "")):match("^(-?[%d.]+)(%a*)(%%?)$") -- "\194\176" is °
    num = tonumber(num)
    local tw, hw = word(TEMP_WORDS, tok), word(HUM_WORDS, tok)
    if tw and not (hw and t) then t = tw
    elseif hw then h = hw
    elseif num and (pctSign == "%" or (t and not h and unit == "")) then
      hRaw = (pctSign == "%" or num > 1.5) and num / 100 or num
      h = humIndex(hRaw)
    elseif num then
      local f
      if unit == "c" then f = num * 9 / 5 + 32
      elseif unit == "k" then f = (num - 273.15) * 9 / 5 + 32
      elseif unit == "f" or num > 2.5 then f = num end
      tRaw = f and f / 100 or num
      t = tempIndex(tRaw)
    else
      return nil, "didn't understand \"" .. tok .. "\": use a climate name or a number (95F, 35C, 308K, 0.95, 90%)"
    end
  end
  if not t and not h then return nil, "give a temperature and/or humidity, e.g. @warm damp or @95F 90%" end
  return { t = t and C.TEMPS[t], h = h and C.HUMS[h], tRaw = tRaw, hRaw = hRaw }
end

-- every biome with that climate, by page; nil for either means any
function Data.biomes(t, h)
  local hits = {}
  for _, b in ipairs(D.biomeList()) do
    if (not t or b.t == t) and (not h or b.h == h) then hits[#hits + 1] = b end
  end
  table.sort(hits, function(a, b) return a.pg < b.pg end)
  return hits
end

---------------------------------------------------------------- which species live where
-- Every species' climate range with default genes, as one number each to save memory: the digits
-- are its lowest and highest temperature, lowest and highest humidity, and own temperature and
-- humidity, as indexes into C.TEMPS and C.HUMS.
local function ranges(d, yield)
  if d.ranges then return d.ranges end
  local out = {}
  for i, name in ipairs(d.names) do
    local r = d.species[name]
    local l = r.climate and C.livesIn(r.climate, tolerance(r))
    if l then out[name] = ((((l.t[1] * 10 + l.t[2]) * 10 + l.h[1]) * 10 + l.h[2]) * 10 + l.nt[1]) * 10 + l.nh[1] end
    if yield and i % 20 == 0 then yield() end
  end
  d.ranges = out
  return out
end
local function digit(v, n) return math.floor(v / 10 ^ n) % 10 end
-- 2: the climate (0-based indexes, nil for any) is its own, 1: it tolerates it, 0: neither
local function suits(v, t, h)
  if (not t or digit(v, 1) == t) and (not h or digit(v, 0) == h) then return 2 end
  if (not t or (t >= digit(v, 5) and t <= digit(v, 4))) and (not h or (h >= digit(v, 3) and h <= digit(v, 2))) then return 1 end
  return 0
end

-- names of the species whose own climate it is, and of those that only tolerate it; held ones first
function Data.livesAt(d, t, h, yield)
  local rs = ranges(d, yield)
  local ti, hi = t and C.ix(C.TEMPS, t), h and C.ix(C.HUMS, h)
  local own, also = {}, {}
  for pass = 1, 2 do
    for _, name in ipairs(d.names) do
      local p, dr = Data.held(d, name)
      local s = rs[name] and (p + dr > 0) == (pass == 1) and suits(rs[name], ti, hi) or 0
      if s == 2 then own[#own + 1] = name elseif s == 1 then also[#also + 1] = name end
    end
  end
  return own, also
end

-- The fewest climates that suit the most species, best first: { t=, h=, biome=, adds=, total= },
-- and the names no biome suits. Takes the climate that adds the most species each time.
function Data.fewest(d, yield)
  local rs = ranges(d, yield)
  local climates, left = {}, {}
  do
    local seen = {}
    for _, b in ipairs(Data.biomes()) do
      local k = b.t .. "/" .. b.h
      if not seen[k] then
        seen[k] = true
        climates[#climates + 1] = { t = b.t, h = b.h, ti = C.ix(C.TEMPS, b.t), hi = C.ix(C.HUMS, b.h), biome = { pg = b.pg, n = b.n, q = b.q } }
      end
    end
  end
  for _, name in ipairs(d.names) do if rs[name] then left[#left + 1] = name end end
  local out, total = {}, 0
  while true do
    local best, most = nil, 0
    for _, c in ipairs(climates) do
      local n = 0
      for _, name in ipairs(left) do if suits(rs[name], c.ti, c.hi) > 0 then n = n + 1 end end
      if n > most then best, most = c, n end
      if yield then yield() end
    end
    if not best then return out, left end
    total = total + most
    out[#out + 1] = { t = best.t, h = best.h, biome = best.biome, adds = most, total = total }
    local rest = {}
    for _, name in ipairs(left) do if suits(rs[name], best.ti, best.hi) == 0 then rest[#rest + 1] = name end end
    left = rest
  end
end

---------------------------------------------------------------- the checklist
-- Names for the checklist, sorted, and how many have a species gene held.
--   all      every species, not only those with a bee held
--   sample   "yes" or "no": only those with or without a species gene held; nil for both
--   q        only names containing this
function Data.checklist(d, all, sample, q)
  local out, sampled, total = {}, 0, 0
  q = q:lower()
  for name, r in pairs(d.species) do
    if all or r.princesses + r.drones > 0 then
      total = total + 1
      if Data.gene(r) then sampled = sampled + 1 end
      if (not sample or (sample == "yes") == (Data.gene(r) ~= nil)) and name:lower():find(q, 1, true) then out[#out + 1] = name end
    end
  end
  table.sort(out)
  return out, sampled, total
end

-- how many recipes make a species
function Data.recipes(d, name)
  local n = 0
  for _, m in ipairs(d.M) do if m.r == name then n = n + 1 end end
  return n
end

---------------------------------------------------------------- planning
-- The route to the targets, as the engine gives it, plus p.info[i] for each step:
--   princess, drone   the two sides of the cross (nil when multiplying drones)
--   fit               whether the princess can work in the mutation's climate (nil: none needed)
--   breedIn           biomes for doing the cross, when it needs a climate or biome (nil: anywhere)
--   pages             Data.pages of the princess the step makes
--   recipes           how many other recipes make the same bee
function Data.plan(d, targets)
  if not d or #targets == 0 then return nil end
  local o = { mult = 1e9, mode = "ignore", met = {}, hiveCost = C.HIVE, princess = C.princesses(d.my, {}),
    princessCount = C.princessCounts(d.my, {}), droneCount = C.droneCounts(d.my, {}), fert = d.fert,
    hybrid = C.hybridSets(d.my), climate = d.climate, tol = d.tol, defTol = d.defTol }
  local p = C.plan(d.M, d.own, targets, o)
  local book = D.biomeList()
  local stay
  p.info = {}
  for i, m in ipairs(p.steps) do
    local x = { recipes = 0 }
    if not m.multiply then
      local src, oo = m.src or m, o
      x.princess, x.drone = m.queen, m.queen == m.a and m.b or m.a
      if m.fresh then oo = {}; for k, v in pairs(o) do oo[k] = v end; oo.tol = {} end
      x.fit = C.princessFit(m.queen, src, oo)
      -- keep the same biome from step to step while it still fits
      local l = C.stepBiomes(m.queen, src, oo, stay, book)
      if l and #l > 0 then stay = l[1].n end
      local needsBiome = x.fit ~= nil
      for _, c in ipairs(src.cond) do if C.condKind(c) == "biome" then needsBiome = true end end
      if l and needsBiome then x.breedIn = short(l, 8) end
      for _, y in ipairs(d.M) do if y.r == m.r and y ~= m.src then x.recipes = x.recipes + 1 end end
    end
    x.pages = Data.pages(d, m.r, book)
    p.info[i] = x
  end
  return p
end

return Data
