-- beedump.lua -- export Forestry bee mutations + ME bee stock as JSON
-- for the Bee Route Planner page.
--
-- Hardware (OpenComputers, GTNH):
--   * Adapter touching a Forestry Bee House or Apiary. OC names it after the
--     block (e.g. "tile_for_apiculture_2_name"); it is found by method.
--     (the GT Industrial Apiary does NOT expose breeding data)
--   * Adapter touching an ME Interface or ME Controller -> "me_interface"/"me_controller"
--   * A T2+ computer is recommended; the mutation list is large.
--
-- Usage:   beedump                   -> writes both files to /home
--          beedump /mnt/abc          -> writes to another folder (e.g. a floppy)
--          beedump /home stock       -> only refresh the stock file
--          beedump /home mutations   -> only refresh the mutation file
--          beedump /home genes       -> only refresh the gene sample file
--
-- Output:  bee_mutations.json, bee_stock.json, bee_genes.json
--
-- bee_genes.json lists Gendustry gene samples and templates. They are read
-- from ME, and from any inventory next to a Transposer (for example a filing
-- cabinet that is not on ME).

local component = require("component")
local fs = require("filesystem")

local args = { ... }
local outDir = args[1] or "/home"
local only = args[2]

local function yield()
  if os.sleep then os.sleep(0) end
end

---------------------------------------------------------------- JSON
local function esc(s)
  s = tostring(s)
  s = s:gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"'
    elseif c == "\\" then return "\\\\"
    elseif c == "\n" then return "\\n"
    elseif c == "\r" then return "\\r"
    elseif c == "\t" then return "\\t"
    else return string.format("\\u%04x", c:byte()) end
  end)
  return '"' .. s .. '"'
end

local function enc(v, depth)
  depth = depth or 0
  if depth > 6 then return "null" end
  local t = type(v)
  if t == "nil" then return "null"
  elseif t == "boolean" then return tostring(v)
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    if v == math.floor(v) and v > -1e15 and v < 1e15 then
      return string.format("%d", v)
    end
    return string.format("%.6g", v)
  elseif t == "string" then return esc(v)
  elseif t == "table" then
    local isArr = true
    for k in pairs(v) do
      if type(k) ~= "number" and k ~= "n" then isArr = false; break end
    end
    local parts = {}
    if isArr then
      for i = 1, (v.n or #v) do parts[#parts + 1] = enc(v[i], depth + 1) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    for k, x in pairs(v) do
      if k ~= "n" and type(x) ~= "function" then
        parts[#parts + 1] = esc(k) .. ":" .. enc(x, depth + 1)
      end
    end
    return "{" .. table.concat(parts, ",") .. "}"
  else
    return esc(tostring(v)) -- userdata etc.
  end
end

---------------------------------------------------------------- helpers
local function pick(kind)
  for addr in component.list(kind, true) do return component.proxy(addr) end
end

-- An Adapter names a component after the block unless a driver supplies a
-- name, so a Forestry Bee House shows up as e.g. "tile_for_apiculture_2_name",
-- not "bee_housing". Find it by method instead. component.methods() maps
-- name -> isDirect, so test for nil, not truthiness.
local function pickByMethod(method)
  for addr in component.list() do
    local ok, ms = pcall(component.methods, addr)
    if ok and type(ms) == "table" and ms[method] ~= nil then return component.proxy(addr) end
  end
end

-- species/allele value -> display name string (or nil)
local function name(x)
  if type(x) == "table" then x = x.name or x.displayName or x.uid end
  if x == nil then return nil end
  return tostring(x)
end

-- species/allele value -> unique id (Forestry UID), when OC gives a table.
-- Several mods register species with the same display name (two "Diamond"s),
-- so the page keys species by this id when it is present.
local function uid(x)
  if type(x) ~= "table" then return nil end
  local u = x.uid or x.UID or x.ident
  if u == nil then return nil end
  return tostring(u)
end

-- iterate the entries of an OC-converted collection: arrays (with or
-- without an `n` field) in order, otherwise any table values.
local function entries(t)
  local out = {}
  local len = t.n or #t
  if len > 0 then
    for i = 1, len do if t[i] ~= nil then out[#out + 1] = t[i] end end
  else
    for k, v in pairs(t) do if k ~= "n" then out[#out + 1] = v end end
  end
  return out
end

-- specialConditions -> array of strings
local function conds(c)
  if c == nil then return {} end
  if type(c) ~= "table" then return { tostring(c) } end
  local out = {}
  for _, v in ipairs(entries(c)) do out[#out + 1] = tostring(v) end
  return out
end

-- every species the housing knows (name, uid and simple fields such as
-- temperature/humidity), if the driver offers listAllSpecies().
local function speciesList(house)
  -- OC proxy methods are callable tables, not functions: test for nil
  if house.listAllSpecies == nil then return nil end
  local ok, list = pcall(house.listAllSpecies)
  if not ok or type(list) ~= "table" then return nil end
  local first = entries(list)[1]
  if type(first) == "table" and first.name == nil and first.uid == nil then list = first end
  local out = {}
  for _, sp in ipairs(entries(list)) do
    if type(sp) == "table" then
      local rec = {}
      for k, v in pairs(sp) do
        local t = type(v)
        if type(k) == "string" and (t == "string" or t == "number" or t == "boolean") then rec[k] = v end
      end
      if rec.name ~= nil or rec.uid ~= nil then out[#out + 1] = rec end
    end
  end
  return out
end

-- Each file is written as <name>.tmp and renamed over the old one when it's closed, so a
-- program reading it at the same time (beeplan) never sees half a file.
local function openOut(file)
  local path = fs.concat(outDir, file)
  local tmp = path .. ".tmp"
  local f, err = io.open(tmp, "w")
  if not f then
    io.stderr:write("Cannot write " .. path .. ": " .. tostring(err) .. "\n")
    return nil
  end
  local w = {}
  function w:write(...) return f:write(...) end
  function w:close()
    f:close()
    if fs.exists(path) then fs.remove(path) end
    fs.rename(tmp, path)
  end
  return w, path
end

---------------------------------------------------------------- mutations
-- unwrap a set that came back nested one level deeper
local function unwrap(data)
  local first = entries(data)[1]
  if type(first) == "table" and first.result == nil and first.allele1 == nil then return first end
  return data
end

--[[ Mutations. getBeeBreedingData() gives names only, and several mods register
species with the same name (GT and Extra Bees both have a "Diamond"). So when the
driver has listAllSpecies() and getBeeParents(), ask for each species' recipes by its
UID: those come back with the parents' UIDs too. Anything that route misses
(species not in the list, or a lookup that fails) comes from getBeeBreedingData(). ]]
local function dumpMutations()
  local house = pick("bee_housing") or pickByMethod("getBeeBreedingData")
  if not house then
    io.stderr:write("No component with getBeeBreedingData(). Put an Adapter next to a Forestry Bee House or Apiary.\n")
    return false
  end
  print("Reading mutations...")
  local ok, data = pcall(house.getBeeBreedingData)
  if not ok then
    io.stderr:write("getBeeBreedingData() failed: " .. tostring(data) .. "\n")
    return false
  end
  if type(data) ~= "table" then
    io.stderr:write("getBeeBreedingData() returned nothing.\n")
    return false
  end
  data = unwrap(data)
  local sp = speciesList(house)

  local f, path = openOut("bee_mutations.json")
  if not f then return false end
  f:write('{"version":1,"mutations":[')
  local n = 0
  local function put(rec)
    if n > 0 then f:write(",\n") end
    f:write(enc(rec))
    n = n + 1
    if n % 100 == 0 then yield() end
  end

  -- listAllSpecies() only has species that some mutation makes. The others (Forest, Meadows and
  -- the like) turn up as parents, so add them from there: they come with their climate too.
  local known, nParents = {}, 0
  for _, s in ipairs(sp or {}) do if s.uid ~= nil then known[tostring(s.uid)] = true end end
  local extra = {}
  local function parent(x)
    local u = uid(x)
    if not u or known[u] or x.temperature == nil then return end
    known[u] = true
    nParents = nParents + 1
    extra[nParents] = { name = name(x), uid = u, temperature = tostring(x.temperature),
      humidity = x.humidity ~= nil and tostring(x.humidity) or nil }
  end

  local byName, nById = {}, 0 -- species name -> recipes found by UID
  if sp and house.getBeeParents ~= nil then
    print(("Reading recipes for %d species by ID..."):format(#sp))
    for i, s in ipairs(sp) do
      if s.uid ~= nil and s.name ~= nil then
        local ok2, r = pcall(house.getBeeParents, tostring(s.uid))
        if ok2 and type(r) == "table" then
          for _, m in ipairs(entries(unwrap(r))) do
            if type(m) == "table" and m.allele1 ~= nil and m.allele2 ~= nil then
              put({
                a = name(m.allele1), b = name(m.allele2), result = tostring(s.name),
                aId = uid(m.allele1), bId = uid(m.allele2), resultId = tostring(s.uid),
                chance = tonumber(m.chance) or 0,
                conditions = conds(m.specialConditions),
              })
              parent(m.allele1)
              parent(m.allele2)
              nById = nById + 1
              byName[tostring(s.name)] = (byName[tostring(s.name)] or 0) + 1
            end
          end
        end
      end
      if i % 50 == 0 then print(("  %d/%d species"):format(i, #sp)) end
    end
  end

  local nByName = 0
  for _, m in ipairs(entries(data)) do
    if type(m) == "table" and m.result ~= nil and not byName[name(m.result)] then
      put({
        a = name(m.allele1),
        b = name(m.allele2),
        result = name(m.result),
        aId = uid(m.allele1),
        bId = uid(m.allele2),
        resultId = uid(m.result),
        chance = tonumber(m.chance) or 0,
        conditions = conds(m.specialConditions),
      })
      nByName = nByName + 1
    end
  end
  f:write("]")
  if sp then
    for _, rec in ipairs(extra) do sp[#sp + 1] = rec end
    f:write(',\n"species":[')
    for i, rec in ipairs(sp) do
      if i > 1 then f:write(",\n") end
      f:write(enc(rec))
      if i % 100 == 0 then yield() end
    end
    f:write("]")
  end
  f:write("}\n")
  f:close()
  print(("Wrote %d mutations (%d with species IDs, %d by name only)%s to %s"):format(
    n, nById, nByName, sp and (" and " .. #sp .. " species") or "", path))
  return true
end

---------------------------------------------------------------- stock
local ROLES = {
  { "Forestry:beeDroneGE", "drone" },
  { "Forestry:beePrincessGE", "princess" },
  { "Forestry:beeQueenGE", "queen" },
}

-- OC gives a stack's NBT as a gzip byte string in "tag" when the server allows
-- it (allowItemStackNBTTags). It holds the bee's genome with species UIDs; the
-- page unpacks it. Write it as hex so the JSON stays valid UTF-8.
local function hex(s)
  return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

local function dumpStock()
  local me = pick("me_interface") or pick("me_controller") or pickByMethod("getItemsInNetwork")
  if not me then
    io.stderr:write("No ME component. Put an Adapter next to an ME Interface or Controller.\n")
    return false
  end
  print("Reading bees from ME...")
  local f, path = openOut("bee_stock.json")
  if not f then return false end
  f:write('{"version":1,"bees":[')
  local n = 0
  for _, r in ipairs(ROLES) do
    local item, role = r[1], r[2]
    local ok, list = pcall(me.getItemsInNetwork, { name = item })
    if ok and type(list) == "table" then
      for _, it in ipairs(entries(list)) do
        if type(it) == "table" then
          local ind = it.individual
          local rec = { role = role, label = name(it.label), size = tonumber(it.size) or 1 }
          if type(it.tag) == "string" and #it.tag > 0 then rec.nbt = hex(it.tag) end
          if type(ind) == "table" then
            if ind.isAnalyzed ~= nil then rec.analyzed = ind.isAnalyzed and true or false end
            if type(ind.active) == "table" then rec.active = name(ind.active.species) end
            if type(ind.inactive) == "table" then rec.inactive = name(ind.inactive.species) end
          end
          if n > 0 then f:write(",\n") end
          f:write(enc(rec))
          n = n + 1
          if n % 100 == 0 then yield() end
        end
      end
    elseif not ok then
      io.stderr:write("ME query failed for " .. item .. ": " .. tostring(list) .. "\n")
    end
  end
  f:write("]}\n")
  f:close()
  print(("Wrote %d bee stacks to %s"):format(n, path))
  return true
end

---------------------------------------------------------------- genes
local GENE_ITEMS = {
  { "gendustry:GeneSample", "sample" },
  { "gendustry:GeneTemplate", "template" },
}

local function geneRec(kind, it)
  local rec = { kind = kind, label = name(it.label), size = tonumber(it.size) or 1 }
  if type(it.tag) == "string" and #it.tag > 0 then rec.nbt = hex(it.tag) end
  return rec
end

local function dumpGenes()
  local f, path = openOut("bee_genes.json")
  if not f then return false end
  f:write('{"version":1,"items":[')
  local n, nTag = 0, 0
  local function put(rec)
    if n > 0 then f:write(",\n") end
    f:write(enc(rec))
    n = n + 1
    if rec.nbt then nTag = nTag + 1 end
    if n % 100 == 0 then yield() end
  end
  local kinds = {}
  for _, g in ipairs(GENE_ITEMS) do kinds[g[1]] = g[2] end

  local me = pick("me_interface") or pick("me_controller") or pickByMethod("getItemsInNetwork")
  if me then
    print("Reading gene samples from ME...")
    for _, g in ipairs(GENE_ITEMS) do
      local ok, list = pcall(me.getItemsInNetwork, { name = g[1] })
      if ok and type(list) == "table" then
        for _, it in ipairs(entries(list)) do
          if type(it) == "table" then
            local rec = geneRec(g[2], it)
            rec.from = "me"
            put(rec)
          end
        end
      elseif not ok then
        io.stderr:write("ME query failed for " .. g[1] .. ": " .. tostring(list) .. "\n")
      end
    end
  end

  -- Inventories beside each Transposer, slot by slot.
  for addr in component.list("transposer") do
    local tp = component.proxy(addr)
    for side = 0, 5 do
      local ok, size = pcall(tp.getInventorySize, side)
      if ok and type(size) == "number" and size > 0 then
        print(("Reading %d slots beside transposer %s, side %d..."):format(size, addr:sub(1, 8), side))
        for slot = 1, size do
          local ok2, it = pcall(tp.getStackInSlot, side, slot)
          if ok2 and type(it) == "table" and kinds[it.name] then
            local rec = geneRec(kinds[it.name], it)
            rec.from = "transposer:" .. addr:sub(1, 8) .. ":" .. side
            put(rec)
          end
          if slot % 50 == 0 then yield() end
        end
      end
    end
  end

  f:write("]}\n")
  f:close()
  print(("Wrote %d gene sample/template stacks (%d with NBT) to %s"):format(n, nTag, path))
  if n > 0 and nTag == 0 then
    io.stderr:write("No NBT came back, so the genes cannot be read. The server needs allowItemStackNBTTags.\n")
  end
  return true
end

if only == nil or only == "mutations" then dumpMutations() end
if only == nil or only == "stock" then dumpStock() end
if only == nil or only == "genes" then dumpGenes() end
