-- beediag.lua -- show what this OpenComputers computer can see, to debug
-- beedump setup. Run it and paste the whole output back.
--
-- Usage:  beediag          -> list components, memory, probe the bee housing and ME
--         beediag me       -> only the ME / Database / Transposer probes
--         beediag > /home/diag.txt   (OpenOS redirect, if the list scrolls off)

local component = require("component")
local computer = require("computer")

local args = { ... }
local meOnly = args[1] == "me"

local function line(s) io.write(s, "\n") end

-- print a value's structure a few levels deep (keys, types, short values)
local function show(v, ind, depth, max)
  ind, depth, max = ind or "    ", depth or 0, max or 2
  if type(v) ~= "table" then line(ind .. type(v) .. ": " .. tostring(v):sub(1, 60)); return end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for i, k in ipairs(keys) do
    if i > 24 then line(ind .. "... " .. (#keys - 24) .. " more keys"); break end
    local x = v[k]
    if type(x) == "table" and depth < max then
      line(ind .. tostring(k) .. " = {")
      show(x, ind .. "  ", depth + 1, max)
      line(ind .. "}")
    else
      line(ind .. tostring(k) .. " = " .. type(x) .. ": " .. tostring(x):sub(1, 50))
    end
  end
end

line("== OpenComputers bee diagnostic ==")
line(("Lua: %s   memory: %d KB free of %d KB"):format(
  _VERSION, math.floor(computer.freeMemory() / 1024), math.floor(computer.totalMemory() / 1024)))
line("")

-- every component, grouped by type
local byType, total = {}, 0
for addr, kind in component.list() do
  byType[kind] = byType[kind] or {}
  table.insert(byType[kind], addr)
  total = total + 1
end
local kinds = {}
for k in pairs(byType) do kinds[#kinds + 1] = k end
table.sort(kinds)
line(("Components (%d):"):format(total))
for _, k in ipairs(kinds) do
  line(("  %-22s x%d  %s"):format(k, #byType[k], byType[k][1]:sub(1, 8)))
end
line("")

-- anything that exposes bee methods, whatever its component name is.
-- component.methods() maps name -> isDirect (often false), so test for nil.
local STD = { computer = 1, eeprom = 1, filesystem = 1, gpu = 1, keyboard = 1, screen = 1,
  me_interface = 1, me_controller = 1, internet = 1, modem = 1, redstone = 1 }
local beeLike = {}
for addr, kind in component.list() do
  local ok, methods = pcall(component.methods, addr)
  if ok and type(methods) == "table" then
    if methods.getBeeBreedingData ~= nil then
      beeLike[#beeLike + 1] = { addr = addr, kind = kind }
    end
    if not STD[kind] then
      local names = {}
      for m in pairs(methods) do names[#names + 1] = m end
      table.sort(names)
      line(("Methods of %s (%s):"):format(kind, addr:sub(1, 8)))
      line("  " .. table.concat(names, ", "))
      line("")
    end
  end
end

local function has(kind) return byType[kind] ~= nil end
line("Checks:")
line("  bee_housing     : " .. (has("bee_housing") and "FOUND" or "missing"))
line("  me_interface    : " .. (has("me_interface") and "FOUND" or "missing"))
line("  me_controller   : " .. (has("me_controller") and "FOUND" or "missing"))
line("  bee-like methods: " .. (#beeLike > 0 and (#beeLike .. " component(s): " .. beeLike[1].kind) or "none"))
line("")

if meOnly then
  line("(bee housing probe skipped: beediag me)")
elseif #beeLike > 0 then
  local p = component.proxy(beeLike[1].addr)
  line("Probing " .. beeLike[1].kind .. " ...")
  local ok, data = pcall(p.getBeeBreedingData)
  if not ok then
    line("  getBeeBreedingData() error: " .. tostring(data))
  elseif type(data) ~= "table" then
    line("  getBeeBreedingData() returned " .. type(data))
  else
    local set = data
    if set[1] and type(set[1]) == "table" and set[1].result == nil and set[1].allele1 == nil then set = set[1] end
    local n, sample = 0, nil
    for _, v in pairs(set) do
      if type(v) == "table" then n = n + 1; sample = sample or v end
    end
    line(("  %d mutations. memory now: %d KB free"):format(n, math.floor(computer.freeMemory() / 1024)))
    if sample then
      line(("  sample: %s + %s -> %s, chance %s"):format(
        tostring(sample.allele1), tostring(sample.allele2), tostring(sample.result), tostring(sample.chance)))
      local c = sample.specialConditions
      line("  conditions type: " .. type(c))
      line("  raw sample entry (look for uid under allele1/result):")
      show(sample)
    end
  end
  if p.listAllSpecies ~= nil then
    local ok2, sp = pcall(p.listAllSpecies)
    if not ok2 or type(sp) ~= "table" then
      line("  listAllSpecies() failed: " .. tostring(sp))
    else
      local first = sp[1]
      if type(first) == "table" and first.name == nil and first.uid == nil then sp = first end
      local uids, n, dups, s1 = {}, 0, {}, nil
      for _, v in pairs(sp) do
        if type(v) == "table" then
          n = n + 1; s1 = s1 or v
          local nm = tostring(v.name)
          uids[nm] = uids[nm] or {}
          table.insert(uids[nm], tostring(v.uid))
          if #uids[nm] == 2 then dups[#dups + 1] = nm end
        end
      end
      table.sort(dups)
      line(("  listAllSpecies(): %d species, %d repeated names%s"):format(n, #dups, #dups > 0 and ":" or ""))
      for _, nm in ipairs(dups) do line("    " .. nm .. ": " .. table.concat(uids[nm], ", ")) end
      if s1 then line("  raw species entry:"); show(s1) end

      -- Can getBeeParents tell same-name species apart? Try a shared name, then each of its uids.
      if p.getBeeParents ~= nil and #dups > 0 then
        local nm = dups[1]
        local tries = { nm }
        for _, u in ipairs(uids[nm]) do tries[#tries + 1] = u end
        for _, arg in ipairs(tries) do
          local ok3, r = pcall(p.getBeeParents, arg)
          if not ok3 then
            line(("  getBeeParents(%q) error: %s"):format(arg, tostring(r)))
          elseif type(r) ~= "table" then
            line(("  getBeeParents(%q) returned %s"):format(arg, type(r)))
          else
            local set = r
            if type(set[1]) == "table" and set[1].result == nil and set[1].allele1 == nil then set = set[1] end
            local cnt, e1 = 0, nil
            for _, v in pairs(set) do if type(v) == "table" then cnt = cnt + 1; e1 = e1 or v end end
            line(("  getBeeParents(%q): %d entries"):format(arg, cnt))
            for _, v in pairs(set) do
              if type(v) == "table" then
                local function nm2(x) return type(x) == "table" and (tostring(x.name) .. "/" .. tostring(x.uid)) or tostring(x) end
                line(("    %s + %s -> %s"):format(nm2(v.allele1), nm2(v.allele2), nm2(v.result)))
              end
            end
            if e1 then line("    raw first entry:"); show(e1, "      ") end
          end
        end
      end
    end
  else
    line("  no listAllSpecies() on this component")
  end
else
  line("No bee housing seen. Most likely causes:")
  if total == 0 or (not has("me_interface") and not has("me_controller")) then
    line("  * The Adapters may not be connected: an Adapter must touch the")
    line("    computer case directly or be joined to it with OC Cable.")
  end
  line("  * The block next to the Adapter must be a Forestry Bee House or")
  line("    Apiary. GT / Gendustry Industrial Apiaries and Alvearies don't count.")
  line("  * Break and re-place the Adapter after the bee house is placed.")
end

---------------------------------------------------------------- ME probes
-- Can we tell which species an ME bee stack is? Three ways to look:
--  1. the raw getItemsInNetwork() entry (all fields, incl. "tag" if the server allows NBT)
--  2. me.store() a stack into a Database upgrade, then database.get() it back as a real stack
--  3. a Transposer next to a chest of bees: getStackInSlot()
line("")
line("== ME probes ==")
local DRONE = "Forestry:beeDroneGE"
local function first(kind)
  for addr in component.list(kind, true) do return component.proxy(addr), addr end
end
local me = first("me_interface") or first("me_controller")
if not me then
  line("No me_interface / me_controller.")
else
  local names = {}
  for k in pairs(me) do if type(k) == "string" and k ~= "address" and k ~= "type" and k ~= "slot" then names[#names + 1] = k end end
  table.sort(names)
  line("ME methods: " .. table.concat(names, ", "))

  local ok, list = pcall(me.getItemsInNetwork, { name = DRONE })
  if not ok or type(list) ~= "table" then
    line("getItemsInNetwork failed: " .. tostring(list))
    list = {}
  end
  local stacks = {}
  for i = 1, (list.n or #list) do if type(list[i]) == "table" then stacks[#stacks + 1] = list[i] end end
  local withTag, byLabel, pair = 0, {}, nil
  for _, st in ipairs(stacks) do
    if st.tag ~= nil then withTag = withTag + 1 end
    local l = tostring(st.label)
    if byLabel[l] and not pair then pair = { byLabel[l], st } end
    byLabel[l] = byLabel[l] or st
  end
  line(("%d drone stacks; %d have a 'tag' field (NBT; needs OC allowItemStackNBTTags)"):format(#stacks, withTag))
  if pair then
    line("Two stacks with the same label (" .. tostring(pair[1].label) .. "): what tells them apart?")
    line("  stack A:"); show(pair[1], "    ", 0, 3)
    line("  stack B:"); show(pair[2], "    ", 0, 3)
  elseif stacks[1] then
    line("  raw stack:"); show(stacks[1], "    ", 0, 3)
  end

  -- 2. Database upgrade
  local db, dbAddr = first("database")
  if not db then
    line("Database: none. Put a Database upgrade in the ME Adapter's upgrade slot to test this.")
  elseif me.store == nil then
    line("Database found, but this ME component has no store() method.")
  else
    local label = pair and pair[1].label or (stacks[1] and stacks[1].label)
    local filter = { name = DRONE, label = label }
    local okS, res = pcall(me.store, filter, dbAddr, 1, 2)
    line(("me.store({name=%s, label=%s}, db, 1, 2) -> %s %s"):format(DRONE, tostring(label), tostring(okS), tostring(res)))
    for slot = 1, 2 do
      local okG, st = pcall(db.get, slot)
      if okG and type(st) == "table" then
        line(("  database slot %d:"):format(slot)); show(st, "    ", 0, 4)
      else
        line(("  database slot %d: %s"):format(slot, tostring(st)))
      end
      if db.clear ~= nil then pcall(db.clear, slot) end
    end
  end
end

-- 3. Transposer: first bee it can see in any adjacent inventory
local tp = first("transposer")
if not tp then
  line("Transposer: none. Optional: a Transposer touching a chest with a bee in it.")
else
  local found = false
  for side = 0, 5 do
    local okN, n = pcall(tp.getInventorySize, side)
    if okN and type(n) == "number" then
      for slot = 1, n do
        local okS, st = pcall(tp.getStackInSlot, side, slot)
        if okS and type(st) == "table" and tostring(st.name):find("bee") then
          line(("Transposer side %d slot %d:"):format(side, slot)); show(st, "    ", 0, 4)
          found = true; break
        end
      end
    end
    if found then break end
  end
  if not found then line("Transposer: no bee found in adjacent inventories.") end
end
