-- beecore.lua -- the route planner's engine, ported from web/index.html's <script id="core">.
-- No OC APIs here, so it runs (and is tested) on plain Lua 5.2/5.3.
--
-- Sets that the JavaScript iterates in insertion order are "osets" here ({list=, has=}),
-- so that ties between equally good routes break the same way as on the web page.

local C = {}

local INF = math.huge
local yieldHook = function() end
-- beeplan sets this to something that yields now and then (long solves trip OC's timeout)
function C.setYield(f) yieldHook = f or function() end end

---------------------------------------------------------------- small helpers
local function oset(items)
  local s = { list = {}, has = {} }
  if items then for _, k in ipairs(items.list or items) do
    if not s.has[k] then s.has[k] = true; s.list[#s.list + 1] = k end
  end end
  return s
end
local function oadd(s, k) if not s.has[k] then s.has[k] = true; s.list[#s.list + 1] = k end end
C.oset, C.oadd = oset, oadd

-- ordered map: keys in first-insertion order
local function omap() return { keys = {}, val = {} } end
local function oget(m, k) return m.val[k] end
local function oput(m, k, v) if m.val[k] == nil then m.keys[#m.keys + 1] = k end m.val[k] = v end
local function oinc(m, k, n) oput(m, k, (m.val[k] or 0) + (n or 1)) end
local function ocopy(m) local n = omap(); for _, k in ipairs(m.keys) do oput(n, k, m.val[k]) end return n end
C.omap, C.oput, C.oget = omap, oput, oget

local function copy(t, extra)
  local o = {}
  for k, v in pairs(t) do o[k] = v end
  if extra then for k, v in pairs(extra) do o[k] = v end end
  return o
end
-- JS `{...m, swapped: x}` with x undefined leaves the key out; `false` here stands for that
local function with(t, k, v) local o = copy(t); if v == false then o[k] = nil else o[k] = v end return o end

local function trim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
local function lower(s) return tostring(s):lower() end

---------------------------------------------------------------- conditions
local function isCredit(c)
  if c:match("^%s*Inspired by") then return true end
  return c:find("§r", 1, true) and (c:match("^%s*%[") or c:match(",%s*$") or c:match("%]%s*$")) and true or false
end
local function cleanCond(c) return trim((c:gsub("§.", ""):gsub("%s+", " "))) end

function C.normConds(raw)
  local arr = {}
  if type(raw) == "table" then
    local n = raw.n or #raw
    if n > 0 then for i = 1, n do arr[#arr + 1] = raw[i] end
    else for k, v in pairs(raw) do if k ~= "n" then arr[#arr + 1] = v end end end
  elseif raw ~= nil then arr[1] = raw end
  local out = {}
  for _, c in ipairs(arr) do
    c = tostring(c)
    if not isCredit(c) then c = cleanCond(c); if c ~= "" then out[#out + 1] = c end end
  end
  return out
end

-- kinds in display order; first matching test wins
C.KINDS = {
  { "foundation", "Foundation blocks", function(c) return lower(c):match("as a foundation%.?$") end },
  { "dimension", "Dimensions", function(c) return lower(c):match("^required dimension") end },
  { "biome", "Biomes", function(c) return lower(c):find("biome", 1, true) end },
  { "temperature", "Temperature", function(c) return lower(c):find("temperature", 1, true) end },
  { "humidity", "Humidity", function(c) return lower(c):find("humidity", 1, true) end },
  { "time", "Time, moon and date", function(c)
      local l = lower(c)
      return l:match("^during ") or l:match("^occurs between") or l:match("%f[%w]night%f[%W]")
        or l:match("%f[%w]day%f[%W]") or l:find("moon", 1, true)
    end },
  { "machine", "Machines", function(c) return lower(c):find("machine", 1, true) end },
  { "other", "Other", function() return false end },
}
local function isBonus(c) return lower(c):match("^better success") ~= nil end
function C.condKind(c)
  if isBonus(c) then return "bonus" end
  for _, k in ipairs(C.KINDS) do if k[3](c) then return k[1] end end
  return "other"
end
-- Species whose conditions all count in the Mutatron too, at its own block, biome and hour (Gendustry's REQUIREMENTS:
-- the pack's tuning.cfg, and Scummy from Computronics). It ignores every other species' conditions. loop.lua has the same list.
C.STRICT = {}
for _, u in ipairs({ "forestry.speciesLeporine", "forestry.speciesMerry", "forestry.speciesTipsy", "forestry.speciesTricky", "extrabees.species.chad",
  "gregtech.bee.speciesCosmicneutronium", "gregtech.bee.speciesInfinitycatalyst", "gregtech.bee.speciesInfinity", "gregtech.bee.speciesAmericium",
  "gregtech.bee.speciesEuropium", "gregtech.bee.speciesKevlar", "gregtech.bee.speciesDrake", "computronics.speciesScummy" }) do C.STRICT[u] = true end
function C.isReq(c) return not isBonus(c) end
function C.condLabel(c)
  local x = c:match("^[Rr]equires (.-) as a foundation%.?$")
  if x then c = x end
  c = c:gsub("^[Rr]equired [Dd]imension ", ""):gsub("^[Rr]equired [Bb]iome ", "")
  return (c:gsub("%.$", ""))
end
function C.unmet(m, met)
  local out = {}
  for _, c in ipairs(m.cond) do if C.isReq(c) and not (met and met[c]) then out[#out + 1] = c end end
  return out
end

---------------------------------------------------------------- mutations and stock
C.MODS = { gregtech = "GT", gt = "GT", gtpp = "GT++", miscutils = "GT++", forestry = "Forestry", extrabees = "Extra Bees",
  binnie = "Extra Bees", magicbees = "Magic Bees", gendustry = "Gendustry", morebees = "More Bees", computronics = "Computronics",
  bartworks = "BartWorks", thaumicbases = "Thaumic Bases", tconstruct = "Tinkers'", gtnh = "GTNH", careerbees = "Career Bees",
  meatballcraft = "MeatballCraft" }
local function modTag(id) local p = tostring(id):match("^([^.:]*)"); return C.MODS[p:lower()] or p end
local function nameOf(x) if type(x) == "table" then return x.name or x.displayName or x.uid end return x end
local function idOf(x) if type(x) == "table" then return x.uid or x.UID end return nil end

-- beedump rows -> {a,b,r,c,cond, aId,bId,rId, aName,bName,rName}
function C.normMutations(list)
  local ms = {}
  for _, m in ipairs(list) do
    if type(m) == "table" then
      local a = m.aName or nameOf(m.a or m.allele1)
      local b = m.bName or nameOf(m.b or m.allele2)
      local r = m.rName or nameOf(m.result or m.r)
      if a and b and r and a ~= "" and b ~= "" and r ~= "" then
        local aId, bId, rId = m.aId or idOf(m.allele1), m.bId or idOf(m.allele2), m.rId or m.resultId or idOf(m.result)
        ms[#ms + 1] = { a = trim(a), b = trim(b), r = trim(r),
          aId = aId and tostring(aId), bId = bId and tostring(bId), rId = rId and tostring(rId),
          c = tonumber(m.chance or m.c) or 0, cond = C.normConds(m.conditions or m.specialConditions or m.cond) }
      end
    end
  end
  local mx = 0
  for _, m in ipairs(ms) do mx = math.max(mx, m.c) end
  if mx > 0 and mx <= 1 then for _, m in ipairs(ms) do m.c = m.c * 100 end end
  -- name -> distinct ids, in first-seen order; only names with 2+ ids get relabelled
  local ids = omap()
  for _, m in ipairs(ms) do for _, k in ipairs({ "a", "b", "r" }) do
    local id = m[k .. "Id"]
    if id then
      local s = oget(ids, m[k]) or oset(); oadd(s, id); oput(ids, m[k], s)
    end
  end end
  local lab = {}
  for _, n in ipairs(ids.keys) do
    local set = oget(ids, n)
    if #set.list >= 2 then
      local tags = {}
      for _, id in ipairs(set.list) do tags[#tags + 1] = modTag(id) end
      local function clash(t) local c = 0; for _, x in ipairs(tags) do if x == t then c = c + 1 end end return c > 1 end
      for _, id in ipairs(set.list) do
        lab[n .. "\1" .. id] = ("%s (%s)"):format(n, clash(modTag(id)) and id or modTag(id))
      end
    end
  end
  -- Each mutation keeps only what planning reads (a, b, r, c, cond): OC is short of memory.
  -- The species ids and shared names are kept once for the whole list instead
  -- (out.keys for speciesKeys, out.vars for variants).
  local out, keys, vars, varSeen = {}, {}, {}, {}
  local EMPTY = {}
  for i, m in ipairs(ms) do
    local o = { a = m.a, b = m.b, r = m.r, c = m.c, cond = #m.cond > 0 and m.cond or EMPTY, strict = C.STRICT[m.rId or ""] }
    for _, k in ipairs({ "a", "b", "r" }) do
      local id = m[k .. "Id"]
      if id then
        local name = m[k]
        o[k] = lab[name .. "\1" .. id] or name
        keys[id] = o[k]
        if o[k] ~= name then
          vars[name] = vars[name] or {}
          if not varSeen[o[k]] then varSeen[o[k]] = true; table.insert(vars[name], o[k]) end
        end
      end
    end
    out[i] = o
  end
  for _, l in pairs(vars) do table.sort(l) end
  out.keys, out.vars = keys, vars
  return out
end

-- species UID -> the name the planner uses for it
function C.speciesKeys(M)
  if M.keys then return M.keys end
  local k = {}
  for _, m in ipairs(M) do for _, x in ipairs({ "a", "b", "r" }) do
    if m[x .. "Id"] then k[m[x .. "Id"]] = m[x] end
  end end
  return k
end

-- display name -> sorted list of its labelled species, for names shared by several species
function C.variants(M)
  if M.vars then return M.vars end
  local v, order = {}, {}
  for _, m in ipairs(M) do for _, k in ipairs({ "a", "b", "r" }) do
    local n = m[k .. "Name"]
    if n and m[k] ~= n then
      if not v[n] then v[n] = oset(); order[#order + 1] = n end
      oadd(v[n], m[k])
    end
  end end
  local out = {}
  for n, s in pairs(v) do local l = {}; for i, x in ipairs(s.list) do l[i] = x end table.sort(l); out[n] = l end
  return out
end

local ROLES = { drone = "drone", princess = "princess", queen = "queen" }
local function splitLabel(label)
  local sp, role = label:match("^(.-)%s+(%a+)$")
  if sp and ROLES[role:lower()] then return trim(sp), ROLES[role:lower()] end
  return trim(label), nil
end
C.splitLabel = splitLabel

local function newCounts() return { princess = 0, drone = 0, queen = 0, hybrid = 0, hp = 0, hd = 0, mix = {} } end

-- bee stacks -> ordered map species -> counts (see the page's normStock)
function C.normStock(bees, ids)
  ids = ids or {}
  local stock = omap()
  for _, b in ipairs(bees) do
    local label = tostring(b.label or "")
    local base, lrole = splitLabel(label)
    local sp = trim((b.activeId and ids[b.activeId]) or b.active or b.species or base)
    if sp ~= "" then
      local role = tostring(b.role or lrole or "drone"):lower()
      if role ~= "princess" and role ~= "drone" and role ~= "queen" then role = "drone" end
      local s = oget(stock, sp)
      if not s then s = newCounts(); oput(stock, sp, s) end
      local n = tonumber(b.size) or 1
      s[role] = s[role] + n
      local other
      if b.activeId and b.inactiveId then
        if b.inactiveId ~= b.activeId then other = ids[b.inactiveId] or b.inactiveId end
      elseif b.inactive and trim(b.inactive) ~= sp then other = trim(b.inactive) end
      if other then
        s.hybrid = s.hybrid + n
        if role == "drone" then s.hd = s.hd + n else s.hp = s.hp + n end
        local seen = false
        for _, x in ipairs(s.mix) do if x == other then seen = true end end
        if not seen then s.mix[#s.mix + 1] = other end
      end
    end
  end
  return stock
end

-- the label always names the shown species: swap genes when it names the second one
function C.orientBees(bees, ids)
  ids = ids or {}
  local function base(s) return lower(trim(tostring(s or ""):gsub("%s+%([^)]*%)$", ""))) end
  local out = {}
  for i, b in ipairs(bees) do
    if b.activeId and b.inactiveId and b.activeId ~= b.inactiveId then
      local L = base((splitLabel(tostring(b.label or ""))))
      local a, n = base(ids[b.activeId]), base(ids[b.inactiveId])
      if L ~= "" and n == L and a ~= L then b = with(with(b, "activeId", b.inactiveId), "inactiveId", b.activeId) end
    end
    out[i] = b
  end
  return out
end

-- stock with shared names mapped to the chosen variant; unchosen shared names are left out
function C.resolveStock(stock, V, choice)
  choice = choice or {}
  local out, open = omap(), {}
  local function put(k, v)
    local s = oget(out, k)
    if not s then s = newCounts(); oput(out, k, s) end
    for _, r in ipairs({ "princess", "drone", "queen", "hybrid", "hp", "hd" }) do s[r] = s[r] + (v[r] or 0) end
    for _, x in ipairs(v.mix or {}) do
      local seen = false
      for _, y in ipairs(s.mix) do if y == x then seen = true end end
      if not seen then s.mix[#s.mix + 1] = x end
    end
  end
  for _, k in ipairs(stock.keys) do
    local v, vs = oget(stock, k), V[k]
    if not vs then put(k, v)
    else
      local ok = false
      for _, x in ipairs(vs) do if x == choice[k] then ok = true end end
      if ok then put(choice[k], v) else open[#open + 1] = k end
    end
  end
  return out, open
end

local function inList(l, x) for _, y in ipairs(l or {}) do if y == x then return true end end return false end

function C.owned(stock, o)
  o = o or {}
  local s = oset()
  for _, k in ipairs(stock.keys) do
    if not inList(o.drop, k) then
      local v = oget(stock, k)
      local p, d = v.princess + v.queen, v.drone
      if (o.both and (p > 0 and d > 0)) or (not o.both and p + d > 0) then oadd(s, k) end
    end
  end
  for _, k in ipairs(o.add or {}) do oadd(s, k) end
  return s
end
function C.princesses(stock, o)
  o = o or {}
  local s = oset()
  for _, k in ipairs(stock.keys) do
    local v = oget(stock, k)
    if not inList(o.drop, k) and v.princess + v.queen > 0 then oadd(s, k) end
  end
  for _, k in ipairs(o.add or {}) do oadd(s, k) end
  return s
end
function C.princessCounts(stock, o)
  o = o or {}
  local c = omap()
  for _, k in ipairs(stock.keys) do
    local v = oget(stock, k)
    if not inList(o.drop, k) and v.princess + v.queen > 0 then oput(c, k, v.princess + v.queen) end
  end
  for _, k in ipairs(o.add or {}) do if oget(c, k) == nil then oput(c, k, 1) end end
  return c
end
function C.droneCounts(stock, o)
  o = o or {}
  local c = omap()
  for _, k in ipairs(stock.keys) do if not inList(o.drop, k) then oput(c, k, oget(stock, k).drone) end end
  for _, k in ipairs(o.add or {}) do if oget(c, k) == nil then oput(c, k, INF) end end
  return c
end
function C.hybridSets(stock)
  local p, d = {}, {}
  for _, k in ipairs(stock.keys) do
    local v = oget(stock, k)
    if v.princess + v.queen > 0 and (v.hp or 0) >= v.princess + v.queen then p[k] = true end
    if v.drone > 0 and (v.hd or 0) >= v.drone then d[k] = true end
  end
  return { p = p, d = d }
end

-- species no mutation produces: their princesses come from hives
function C.hiveSpecies(M)
  local r, h = {}, {}
  for _, m in ipairs(M) do r[m.r] = true end
  for _, m in ipairs(M) do for _, s in ipairs({ m.a, m.b }) do if not r[s] then h[s] = true end end end
  return h
end

---------------------------------------------------------------- climate
C.TEMPS = { "Icy", "Cold", "Normal", "Warm", "Hot", "Hellish" }
C.HUMS = { "Arid", "Normal", "Damp" }
-- 0-based like the JavaScript; -1 when not found
local function ix(list, w)
  w = lower(w)
  for i, x in ipairs(list) do if x:lower() == w then return i - 1 end end
  return -1
end
C.ix = ix

local needCache = setmetatable({}, { __mode = "k" })
function C.climateNeed(m)
  local hit = needCache[m.cond]
  if hit then return hit end
  local need = {}
  for _, c in ipairs(m.cond) do
    local l = lower(c)
    local x, y = l:match("temperature between (%w+) and (%w+)")
    if x then
      local a, b = ix(C.TEMPS, x), ix(C.TEMPS, y)
      if a >= 0 and b >= 0 then need.t = { math.min(a, b), math.max(a, b) } end
    else
      x = l:match("requires (%w+) temperature")
      if x and ix(C.TEMPS, x) >= 0 then local a = ix(C.TEMPS, x); need.t = { a, a }
      else
        x = l:match("requires (%w+) humidity")
        if x and ix(C.HUMS, x) >= 0 then local a = ix(C.HUMS, x); need.h = { a, a } end
      end
    end
  end
  needCache[m.cond] = need
  return need
end

-- "forestry.toleranceBoth3" -> {down, up}
function C.tolRange(uid)
  local k, n = tostring(uid or ""):lower():match("tolerance(%a+)(%d*)")
  if not k then return { 0, 0 } end
  n = tonumber(n) or 0
  if k == "both" then return { n, n } elseif k == "up" then return { 0, n } elseif k == "down" then return { n, 0 } end
  return { 0, 0 }
end
function C.tolName(r)
  if r[1] == 0 and r[2] == 0 then return "None" end
  if r[1] == r[2] then return "Both " .. r[1] end
  if r[1] > 0 then return "Down " .. r[1] .. (r[2] > 0 and (" Up " .. r[2]) or "") end
  return "Up " .. r[2]
end

-- planner name -> GT_BEES entry, for GregTech bees. With the compact in-game data (data.bee
-- decodes on demand) this is a lazy table: entries are decoded when read, and pairs() walks
-- the names (Lua 5.2+ __pairs), so nothing big stays in memory.
function C.speciesInfo(ids, data)
  local o = {}
  if not data then return o end
  if not data.bee then
    for u, n in pairs(ids) do local b = data.bees[u]; if b then o[n] = b end end
    return o
  end
  local uidOf, names = {}, {}
  for u, n in pairs(ids) do if data.bee(u) then uidOf[n] = u; names[#names + 1] = n end end
  table.sort(names)
  return setmetatable(o, {
    __index = function(_, n) local u = uidOf[n]; return u and data.bee(u) end,
    __pairs = function(t)
      local i = 0
      return function() i = i + 1; local n = names[i]; if n then return n, t[n] end end, t, nil
    end,
  })
end
function C.speciesTol(info)
  if getmetatable(info) then
    return setmetatable({}, { __index = function(_, n) local b = info[n]; return b and { t = b.t, h = b.h } end })
  end
  local o = {}
  for n, b in pairs(info) do o[n] = { t = b.t, h = b.h } end
  return o
end

function C.livesIn(cl, tol)
  tol = tol or { t = { 0, 0 }, h = { 0, 0 } }
  local t, h = ix(C.TEMPS, cl.t), ix(C.HUMS, cl.h)
  if t < 0 or h < 0 then return nil end
  return { t = { math.max(0, t - tol.t[1]), math.min(5, t + tol.t[2]) }, h = { math.max(0, h - tol.h[1]), math.min(2, h + tol.h[2]) },
    nt = { t, t }, nh = { h, h } }
end

local function axisFit(n, du, need)
  if not need then return { ok = true } end
  local lo, hi = need[1], need[2]
  if hi < n - du[1] then return { ok = false, down = n - hi } end
  if lo > n + du[2] then return { ok = false, up = lo - n } end
  return { ok = true }
end

-- can a princess of species s work in m's climate? nil: no climate needed, or s's climate unknown
function C.princessFit(s, m, opts)
  opts = opts or {}
  local need = C.climateNeed(m)
  if not need.t and not need.h then return nil end
  local cl = opts.climate and opts.climate[s]
  if not cl then return nil end
  local nt, nh = ix(C.TEMPS, cl.t), ix(C.HUMS, cl.h)
  local function check(g)
    local t = axisFit(nt, g.t, nt >= 0 and need.t or nil)
    local h = axisFit(nh, g.h, nh >= 0 and need.h or nil)
    return { ok = t.ok and h.ok, t = t, h = h, g = g }
  end
  local mine = (opts.tol and opts.tol[s]) or {}
  if #mine > 0 then
    local pick
    for _, g in ipairs(mine) do local r = check(g); if r.ok then pick = r; break end end
    pick = pick or check(mine[1])
    pick.known, pick.native, pick.need = true, cl, need
    return pick
  end
  local def = opts.defTol and opts.defTol[s]
  local r = check(def or { t = { 0, 0 }, h = { 0, 0 } })
  r.known, r.def, r.native, r.need = false, def ~= nil, cl, need
  return r
end

C.CLIMATE = 25
local function fitCost(s, m, opts)
  local f = C.princessFit(s, m, opts)
  return (f and not f.ok) and C.CLIMATE or 0
end
local function hybCost(q, d, A, opts)
  local h = opts.hybrid
  return A * (((h and h.p[q]) and 1 or 0) + ((h and h.d[d]) and 1 or 0))
end

local T_CUT, H_CUT = { 0, 0.35, 0.85, 1.0 }, { 0.3, 0.85 }
local function f2(x) return ("%.2f"):format(x) end
function C.biomeRange(axis, r)
  local lo, hi = r[1], r[2]
  if axis == "t" then
    local nether = hi == 5
    if nether and lo == 5 then return "a Nether biome" end
    local top = math.min(hi, 4)
    local a = lo > 0 and T_CUT[lo] or nil
    local b = top < 4 and T_CUT[top + 1] or nil
    if not a and not b then return nether and "any temp" or "any temp except a Nether biome" end
    local s = (a and b) and (">" .. f2(a) .. " to " .. f2(b)) or a and (">" .. f2(a)) or ("≤" .. f2(b))
    return "temp " .. s .. (nether and ", or a Nether biome" or "")
  end
  local a = lo == 1 and f2(H_CUT[1]) or lo == 2 and (">" .. f2(H_CUT[2])) or nil
  local b = hi == 0 and ("<" .. f2(H_CUT[1])) or hi == 1 and f2(H_CUT[2]) or nil
  if not a and not b then return "any humidity" end
  local s
  if a and b then s = a .. " to " .. b
  elseif a then s = lo == 1 and ("≥" .. a) or a
  else s = hi == 1 and ("≤" .. b) or b end
  return "humidity " .. s
end
function C.biomeText(m)
  local n, parts = C.climateNeed(m), {}
  if n.t then parts[#parts + 1] = C.biomeRange("t", n.t) end
  if n.h then parts[#parts + 1] = C.biomeRange("h", n.h) end
  return table.concat(parts, ", ")
end

local BOOK_MODS = { MC = 0, BoP = 1, RWG = 2, TF = 3, TC = 4 }
local function bareBiome(n) return (lower(n):gsub(" biome$", ""):gsub("[^a-z]", "")) end
-- biomes (with Book of Biomes page) where step m can run; nil = can't say; {} = none fits
function C.stepBiomes(s, m, opts, stay, book)
  opts = opts or {}
  local cl = opts.climate and opts.climate[s]
  if not cl or not book then return nil end
  local need, rules = C.climateNeed(m), {}
  for _, c in ipairs(m.cond) do
    if C.condKind(c) == "biome" then
      local x = c:match("^[Rr]equired [Bb]iome (.-)%.?$")
      local list = c:match("within biomes like: %[(.+)%]") or c:match("within an? (%w+) biome")
      if x then local n = bareBiome(x); rules[#rules + 1] = function(b) return bareBiome(b.n) == n end
      elseif list then
        local ts = {}
        for t in lower(list):gmatch("[^,]+") do ts[#ts + 1] = trim(t) end
        rules[#rules + 1] = function(b) for _, t in ipairs(ts) do if not inList(b.y, t) then return false end end return true end
      else return nil end
    end
  end
  local held = opts.tol and opts.tol[s] or {}
  local guess = { opts.defTol and opts.defTol[s] or { t = { 0, 0 }, h = { 0, 0 } } }
  local function meets(a, b) return not b or (a[1] <= b[2] and b[1] <= a[2]) end
  local L = {}
  for _, g in ipairs(#held > 0 and held or guess) do
    local l = C.livesIn(cl, g)
    if l and meets(l.t, need.t) and meets(l.h, need.h) then L[#L + 1] = l end
  end
  if #L == 0 then
    if ix(C.TEMPS, cl.t) < 0 or ix(C.HUMS, cl.h) < 0 then return nil end
    return {}
  end
  local function within(v, r) return not r or (v >= r[1] and v <= r[2]) end
  local fit = {}
  for _, b in ipairs(book) do
    local t, h = ix(C.TEMPS, b.t), ix(C.HUMS, b.h)
    local ok = within(t, need.t) and within(h, need.h)
    if ok then for _, l in ipairs(L) do if not (within(t, l.t) and within(h, l.h)) then ok = false end end end
    if ok then for _, f in ipairs(rules) do if not f(b) then ok = false end end end
    if ok then fit[#fit + 1] = b end
  end
  local function rank(b)
    local r = (b.n == stay and -100 or 0) + (b.q and 10 or 0)
    if b.n:match(" M$") then r = r + 9.5
    elseif b.n:match("Hills$") or b.n:find("Plateau", 1, true) or b.n:match("Shore$") or b.n:match("Edge$") or b.n:find("(", 1, true) then r = r + 0.5 end
    return r + (BOOK_MODS[b.mod] or 9)
  end
  for i, b in ipairs(fit) do b._i = i end
  table.sort(fit, function(a, b)
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then return ra < rb end
    if a.pg ~= b.pg then return a.pg < b.pg end
    return a._i < b._i
  end)
  return fit
end

-- species -> tolerance ranges of the princesses/queens you hold
function C.princessTol(bees, ids)
  ids = ids or {}
  local t = {}
  for _, b in ipairs(bees) do
    local role = tostring(b.role or ""):lower()
    if b.activeId and (role:match("princess") or role:match("queen")) then
      local s = ids[b.activeId]
      if s then
        t[s] = t[s] or {}
        t[s][#t[s] + 1] = { t = C.tolRange(b.tTol), h = C.tolRange(b.hTol) }
      end
    end
  end
  return t
end
local FERT = { low = 1, normal = 2, high = 3, maximum = 4 }
function C.fertN(u) local m = tostring(u or ""):lower():match("fertility(%a+)"); return m and FERT[m] or nil end
function C.princessFert(bees, ids)
  ids = ids or {}
  local f = {}
  for _, b in ipairs(bees) do
    local role = tostring(b.role or ""):lower()
    if b.activeId and (role:match("princess") or role:match("queen")) then
      local s, n = ids[b.activeId], C.fertN(b.fert)
      if s and n then f[s] = math.max(f[s] or 0, n) end
    end
  end
  return f
end
-- species -> native climate, from beedump's species list
function C.speciesClimate(species, ids)
  ids = ids or {}
  local c = {}
  for _, x in ipairs(species or {}) do
    if type(x) == "table" and x.temperature then
      local k = (x.uid and ids[tostring(x.uid)]) or tostring(x.name)
      if c[k] == nil or ids[tostring(x.uid)] then c[k] = { t = x.temperature, h = x.humidity } end
    end
  end
  return c
end

---------------------------------------------------------------- cost of a step
C.PENALTY, C.HIVE = 50, 30
function C.eff(m, mult) return math.min(100, m.c * (mult or 1)) end
function C.att(m, o)
  o = o or {}
  if m.multiply then return m.multiply.cycles end
  local e = C.eff(m, o.mult or 1)
  local base = e > 0 and 100 / e or INF
  local mode = o.mode or (o.avoid and "penalty" or "ignore")
  if mode == "ignore" then return base end
  local u = #C.unmet(m, o.met)
  if mode == "exclude" then return u > 0 and INF or base end
  return base + C.PENALTY * u
end

---------------------------------------------------------------- the solver
local function PK(s) return s .. "\1P" end
local function DK(s) return s .. "\1D" end
C.PK, C.DK = PK, DK

-- min-heap of {cost, seq, key}
local function hpush(h, e)
  h[#h + 1] = e
  local i = #h
  while i > 1 do
    local p = math.floor(i / 2)
    local a, b = h[p], h[i]
    if a[1] < b[1] or (a[1] == b[1] and a[2] <= b[2]) then break end
    h[p], h[i] = b, a
    i = p
  end
end
local function hpop(h)
  local top = h[1]
  local last = table.remove(h)
  if #h > 0 then
    h[1] = last
    local i, n = 1, #h
    while true do
      local l, r, m = 2 * i, 2 * i + 1, i
      local function less(x, y) return h[x][1] < h[y][1] or (h[x][1] == h[y][1] and h[x][2] < h[y][2]) end
      if l <= n and less(l, m) then m = l end
      if r <= n and less(r, m) then m = r end
      if m == i then break end
      h[i], h[m] = h[m], h[i]
      i = m
    end
  end
  return top
end

-- own, opts.princess: osets. Returns via (item -> recipe), cost (species -> drones cost), itemCost.
function C.solve(M, own, opts)
  opts = opts or {}
  local prin = opts.princess or own
  local H = opts.hiveCost or C.HIVE
  local hives = C.hiveSpecies(M)
  local rec, species = {}, oset(own)
  for _, m in ipairs(M) do
    oadd(species, m.a); oadd(species, m.b); oadd(species, m.r)
    local A = C.att(m, opts)
    if A ~= INF then
      rec[#rec + 1] = { inp = { PK(m.a), DK(m.b) }, out = PK(m.r), cost = A + fitCost(m.a, m, opts) + hybCost(m.a, m.b, A, opts), m = m, queen = m.a }
      if m.a ~= m.b then
        rec[#rec + 1] = { inp = { DK(m.a), PK(m.b) }, out = PK(m.r), cost = A + fitCost(m.b, m, opts) + hybCost(m.b, m.a, A, opts), m = m, queen = m.b }
      end
    end
  end
  for _, s in ipairs(species.list) do
    rec[#rec + 1] = { inp = { PK(s) }, out = DK(s), cost = 0 }
    if hives[s] and H < INF then rec[#rec + 1] = { inp = {}, out = PK(s), cost = H, hive = s } end
  end
  local byIn = {}
  for _, r in ipairs(rec) do
    local seen = {}
    for _, k in ipairs(r.inp) do
      if not seen[k] then seen[k] = true; byIn[k] = byIn[k] or {}; local l = byIn[k]; l[#l + 1] = r end
    end
  end
  local cost, seq, via, set, done = {}, {}, {}, {}, {}
  local nseq, heap = 0, {}
  local function setCost(k, c)
    if seq[k] == nil then nseq = nseq + 1; seq[k] = nseq end
    cost[k] = c
    hpush(heap, { c, seq[k], k })
  end
  local ops = 0
  local function offer(r)
    if done[r.out] then return end
    for _, k in ipairs(r.inp) do if not done[k] then return end end
    -- the recipes needed, each once, in order. Only the list is kept for each item: the sets
    -- were most of what planning took, and OC is short of memory.
    local S, has, n, c = {}, {}, 0, 0
    for _, k in ipairs(r.inp) do for _, x in ipairs(set[k]) do
      if not has[x] then has[x] = true; n = n + 1; S[n] = x; c = c + x.cost end
    end end
    if not has[r] then S[n + 1] = r; c = c + r.cost end
    if c < (cost[r.out] or INF) then setCost(r.out, c); via[r.out] = r; set[r.out] = S end
    ops = ops + 1
    if ops % 500 == 0 then yieldHook() end
  end
  for _, s in ipairs(own.list) do setCost(DK(s), 0); set[DK(s)] = {} end
  for _, s in ipairs(prin.list) do setCost(PK(s), 0); set[PK(s)] = {} end
  for _, r in ipairs(rec) do if #r.inp == 0 then offer(r) end end
  while #heap > 0 do
    local e = hpop(heap)
    local k = e[3]
    if not done[k] and cost[k] == e[1] then
      done[k] = true
      for _, r in ipairs(byIn[k] or {}) do offer(r) end
    end
  end
  local spCost = {}
  for k, c in pairs(cost) do if k:sub(-2) == "\1D" then spCost[k:sub(1, -3)] = c end end
  return { via = via, cost = spCost, itemCost = cost }
end

local function stepOf(r) return { a = r.m.a, b = r.m.b, r = r.m.r, c = r.m.c, cond = r.m.cond, src = r.m, queen = r.queen } end

-- ordered recipes (inputs before outputs) that produce item k from what's held
local function route(k, held, via, out, seen, miss)
  if held[k] or seen[k] then return end
  seen[k] = true
  local r = via[k]
  if not r then miss[#miss + 1] = k:sub(1, -3); return end
  for _, i in ipairs(r.inp) do route(i, held, via, out, seen, miss) end
  out[#out + 1] = r
end

-- princesses get used up: see the page's budget()
local function budget(M, own, steps, hives, opts)
  local H = opts.hiveCost or C.HIVE
  local hv = C.hiveSpecies(M)
  local pc = omap()
  local function add(s, n) oinc(pc, s, n or 1) end
  local function has(s) return (oget(pc, s) or 0) > 0 end
  if opts.princessCount then for _, s in ipairs(opts.princessCount.keys) do add(s, oget(opts.princessCount, s)) end
  else for _, s in ipairs((opts.princess or own).list) do add(s) end end
  local mine = ocopy(pc)
  local out, outHives, queue = {}, {}, {}
  for i, m in ipairs(steps) do queue[i] = copy(m) end
  for _, h in ipairs(hives) do outHives[#outHives + 1] = h; add(h) end
  local function later(i, s) local n = 0; for j = i, #queue do if queue[j].queen == s then n = n + 1 end end return n end
  local bred = oset(own)
  local guard = 0

  local function refill(q)
    local prin = oset()
    for _, s in ipairs(pc.keys) do if oget(pc, s) > 0 then oadd(prin, s) end end
    local o = copy(opts); o.princess = prin
    local sol = C.solve(M, bred, o)
    local c = sol.itemCost[PK(q)] or INF
    local hc = (hv[q] and H < INF) and H or INF
    if hc == INF and c == INF then return nil end
    if hc <= c then return { hive = q, steps = {} } end
    local held = {}
    for _, s in ipairs(bred.list) do held[DK(s)] = true end
    for _, s in ipairs(prin.list) do held[PK(s)] = true end
    local rs, miss = {}, {}
    route(PK(q), held, sol.via, rs, {}, miss)
    if #miss > 0 then return nil end
    local st = {}
    for _, r in ipairs(rs) do
      if r.m then st[#st + 1] = stepOf(r) elseif r.hive then return { hive = r.hive, steps = {} } end
    end
    return #st > 0 and { steps = st } or nil
  end

  local i = 1
  while i <= #queue do
    local m = queue[i]
    local again = false
    if not has(m.queen) then
      local o = m.queen == m.a and m.b or m.a
      if o ~= m.queen and (oget(pc, o) or 0) > later(i + 1, o) then
        m = copy(m, { queen = o, swapped = m.queen }); queue[i] = m
      elseif guard < 200 then
        guard = guard + 1
        local fix = refill(m.queen)
        if fix then
          if fix.hive then outHives[#outHives + 1] = fix.hive; add(fix.hive) end
          for j, x in ipairs(fix.steps) do
            table.insert(queue, i + j - 1, with(x, "extra", x.r == m.queen and m.queen or false))
          end
          again = true
        else
          m = copy(m, { short = true }); queue[i] = m
        end
      else
        guard = guard + 1
        m = copy(m, { short = true }); queue[i] = m
      end
    end
    if not again then
      if not m.short then
        oput(pc, m.queen, oget(pc, m.queen) - 1)
        if (oget(mine, m.queen) or 0) > 0 then oput(mine, m.queen, oget(mine, m.queen) - 1)
        else m = copy(m, { fresh = true }); queue[i] = m end
      end
      add(m.r); oadd(bred, m.r); out[#out + 1] = m
      i = i + 1
    end
  end
  return { steps = out, hives = outHives }
end

-- drones get used up too: see the page's drones()
C.DRONE_BRED, C.DRONE_HIVE, C.DRONE_SLACK = 2, 1, 2
local function drones(M, b, opts)
  if not opts.droneCount then return b end
  local steps, hives = b.steps, b.hives
  local H = opts.hiveCost or C.HIVE
  local hv = C.hiveSpecies(M)
  local function fert(s) return (opts.fert and opts.fert[s]) or C.DRONE_BRED end
  local p0, dc = {}, {}
  for _, k in ipairs(opts.droneCount.keys) do dc[k] = oget(opts.droneCount, k) end
  local function padd(t, s, n) t[s] = (t[s] or 0) + n end
  if opts.princessCount then for _, s in ipairs(opts.princessCount.keys) do padd(p0, s, oget(opts.princessCount, s)) end
  else for _, s in ipairs((opts.princess or oset()).list) do padd(p0, s, 1) end end
  local outH = {}
  for i, h in ipairs(hives) do outH[i] = h end
  for _, h in ipairs(hives) do padd(p0, h, 1); padd(dc, h, C.DRONE_HIVE) end
  local out = {}
  for i, m in ipairs(steps) do out[i] = copy(m) end
  local function side(m) return m.queen == m.a and m.b or m.a end
  local function use(m) local e = C.eff(m.src or m, opts.mult or 1); return e > 0 and 100 / e or INF end
  local hist = {}
  local function cp(t) local o = {}; for k, v in pairs(t) do o[k] = v end return o end
  local function prinBefore(j, s)
    local n = p0[s] or 0
    for k = 1, j - 1 do
      local m = out[k]
      if not m.multiply then
        if m.queen == s and not m.short then n = n - 1 end
        if m.r == s then n = n + 1 end
      end
    end
    return n
  end
  local function future(i, s)
    local n = 0
    for k = i, #out do if not out[k].multiply and side(out[k]) == s then n = n + use(out[k]) end end
    return n
  end
  local i = 1
  while i <= #out do
    local m = out[i]
    hist[i] = cp(dc)
    local skip = false
    if m.multiply then padd(dc, m.r, m.multiply.gain); i = i + 1; skip = true end
    if not skip then
      local d, u = side(m), use(m)
      local redo = false
      if (dc[d] or 0) < u - C.DRONE_SLACK and u < INF then
        local short, F = future(i, d) - (dc[d] or 0), fert(d)
        local j = -1
        if F > 1 then for k = i, 1, -1 do if prinBefore(k, d) > 0 and ((hist[k][d] or 0) >= 1) then j = k; break end end end
        local hasH = false
        for _, h in ipairs(outH) do if h == d then hasH = true end end
        if j < 0 and F > 1 and hv[d] and H < INF and not hasH then
          outH[#outH + 1] = d; padd(p0, d, 1); padd(dc, d, C.DRONE_HIVE)
          for _, h in pairs(hist) do padd(h, d, C.DRONE_HIVE) end
          redo = true
        elseif j >= 0 then
          local cycles = math.ceil(short / (F - 1))
          local gain = cycles * (F - 1)
          table.insert(out, j, { a = d, b = d, r = d, c = 100, cond = {}, queen = d,
            multiply = { cycles = cycles, gain = gain, fert = F, need = math.ceil(future(i, d)), have = math.floor(dc[d] or 0) } })
          table.insert(hist, j, cp(hist[j]))
          for k = j + 1, i + 1 do padd(hist[k], d, gain) end
          padd(dc, d, gain)
          i = i + 1
          m = out[i]
        else
          m = copy(m, { droneShort = { have = math.floor(dc[d] or 0), need = math.ceil(u), later = math.ceil(future(i + 1, d)), fert = F } })
          out[i] = m
        end
      end
      if not redo then
        dc[d] = math.max(0, (dc[d] or 0) - u)
        padd(dc, m.r, C.DRONE_BRED)
        i = i + 1
      end
    end
  end
  return { steps = out, hives = outH }
end

local function planFrom(M, own, targets, opts, first)
  local have, prin = oset(own), oset(opts.princess or own)
  local steps, hives, miss = {}, {}, {}
  local function held()
    local h = {}
    for _, s in ipairs(have.list) do h[DK(s)] = true end
    for _, s in ipairs(prin.list) do h[PK(s)] = true end
    return h
  end
  local left = {}
  do local seen = {} for _, t in ipairs(targets) do if not seen[t] and not have.has[t] then seen[t] = true; left[#left + 1] = t end end end
  while #left > 0 do
    local o = copy(opts); o.princess = prin
    local sol = C.solve(M, have, o)
    local bt, bc = nil, INF
    local inLeft = false
    for _, t in ipairs(left) do if t == first then inLeft = true end end
    if first ~= nil and inLeft and sol.cost[first] ~= nil then bt = first; first = nil
    else for _, t in ipairs(left) do local c = sol.cost[t] or INF; if c < bc then bc = c; bt = t end end end
    if bt == nil then for _, t in ipairs(left) do miss[#miss + 1] = t end break end
    local rs = {}
    route(DK(bt), held(), sol.via, rs, {}, miss)
    for _, r in ipairs(rs) do
      if r.m then steps[#steps + 1] = stepOf(r); oadd(have, r.m.r); oadd(prin, r.m.r)
      elseif r.hive then hives[#hives + 1] = r.hive; oadd(prin, r.hive); oadd(have, r.hive) end
    end
    local nl = {}
    for _, t in ipairs(left) do if not have.has[t] then nl[#nl + 1] = t end end
    left = nl
  end
  local b = drones(M, budget(M, own, steps, hives, opts), opts)
  local H = opts.hiveCost or C.HIVE
  local cost = #b.hives * H
  for _, m in ipairs(b.steps) do cost = cost + C.att(m, opts) end
  return { steps = b.steps, hives = b.hives, miss = miss, cost = cost }
end

-- own: oset of species held; targets: list of names
function C.plan(M, own, targets, opts)
  opts = opts or {}
  local best = planFrom(M, own, targets, opts, nil)
  local ts, seen = {}, {}
  for _, t in ipairs(targets) do if not seen[t] and not own.has[t] then seen[t] = true; ts[#ts + 1] = t end end
  if #ts > 1 and #ts <= 6 then
    for _, t in ipairs(ts) do
      local p = planFrom(M, own, targets, opts, t)
      if #p.miss < #best.miss or (#p.miss == #best.miss and p.cost < best.cost - 1e-9) then best = p end
    end
  end
  return best
end

function C.total(steps, opts)
  local t = 0
  for _, m in ipairs(steps) do t = t + C.att(m.src or m, opts) end
  return t
end

---------------------------------------------------------------- products
-- "Which bees make…": whole words first, then word starts
function C.whoMakes(info, q, data)
  local ws = {}
  for w in lower(q):gmatch("%S+") do ws[#ws + 1] = w end
  if #ws == 0 or not data then return {} end
  local names = {}
  for n in pairs(info) do names[#names + 1] = n end
  table.sort(names)
  for pass = 1, 2 do
    local function same(x, w) if pass == 1 then return x == w end return x:sub(1, #w) == w end
    local function hit(n)
      local toks = {}
      for t in lower(n):gmatch("[a-z0-9]+") do toks[#toks + 1] = t end
      for _, w in ipairs(ws) do
        local ok = false
        for _, t in ipairs(toks) do if same(t, w) then ok = true; break end end
        if not ok then return false end
      end
      return true
    end
    local out = {}
    for _, name in ipairs(names) do
      local b = info[name]
      local all = {}
      for _, p in ipairs(b.p) do all[#all + 1] = { n = p[1], c = p[2] } end
      for _, p in ipairs(b.q or {}) do all[#all + 1] = { n = p[1], c = p[2], special = true } end
      local direct = {}
      for _, x in ipairs(all) do if hit(x.n) then direct[#direct + 1] = x end end
      local via = {}
      if #direct == 0 then
        for _, x in ipairs(all) do
          local k = data.comb and data.comb(x.n) or data.combs[x.n]
          if k then
            local outs = {}
            for _, y in ipairs(k.c or {}) do outs[#outs + 1] = y[1] end
            if k.r then outs[#outs + 1] = k.r[1] end
            if k.f then outs[#outs + 1] = k.f end
            for _, y in ipairs(outs) do
              if hit((y:gsub("^[%d,]+ L ", ""):gsub("^%d+ ", ""))) then via[#via + 1] = x; break end
            end
          end
        end
      end
      local m = #direct > 0 and direct or via
      if #m > 0 then
        local hits, best = {}, -INF
        for _, x in ipairs(m) do hits[#hits + 1] = x.n; best = math.max(best, x.c) end
        out[#out + 1] = { name = name, b = b, hits = hits, via = #direct == 0, best = best }
      end
    end
    if #out > 0 then
      table.sort(out, function(x, y)
        if x.via ~= y.via then return not x.via end
        if x.best ~= y.best then return x.best > y.best end
        return x.name < y.name
      end)
      return out
    end
  end
  return {}
end

-- what a comb gives, as text lines
function C.combText(n, data)
  local k = data and (data.comb and data.comb(n) or data.combs[n])
  if not k then return {} end
  local o = {}
  if k.r then o[#o + 1] = ("4 combs → %s (chemical reactor, %s)"):format(k.r[1], k.r[2]) end
  if k.f then o[#o + 1] = ("1 comb → %s (fluid extractor)"):format(k.f) end
  if k.c and #k.c > 0 then
    local parts = {}
    for _, x in ipairs(k.c) do parts[#parts + 1] = ("%s %s%%"):format(x[1], tostring(x[2])) end
    o[#o + 1] = "1 comb → " .. table.concat(parts, ", ") .. (k.more and " and more" or "") .. " (centrifuge)"
  end
  return o
end

return C
