-- view_checklist.lua -- the Checklist view: which species have a bee held and a species gene
-- sample held, several columns to a page, with the selected one's details below.
local unicode = require("unicode")
local cv = require("plan.canvas")
local Data = require("plan.data")
local T = require("plan.text")

local W, H, K = cv.W, cv.H, cv.K
local put, fill, zone = cv.put, cv.fill, cv.zone

local TOP, DT = 7, H - (W >= 120 and 8 or 7) -- the list's first line, and the details'
local ROWS = DT - 1 - TOP
local CELL = 39
local COLS = math.floor((W - 1) / CELL)
local PER = ROWS * COLS

local function drawFilters(S, act)
  local c = S.c
  local x = 2 + put(2, 3, "Show", K.dim) + 1
  x = cv.button(x, 3, "Bees I hold", not c.all, function() act.filter("all", false) end)
  x = cv.button(x, 3, "All species", c.all, function() act.filter("all", true) end)
  x = x + 2
  x = x + put(x, 3, "Sample", K.dim) + 1
  x = cv.button(x, 3, "Any", not c.sample, function() act.filter("sample", nil) end)
  x = cv.button(x, 3, "Missing", c.sample == "no", function() act.filter("sample", "no") end)
  cv.button(x, 3, "Held", c.sample == "yes", function() act.filter("sample", "yes") end)
  fill(2, 4, W - 2, 1, K.input)
  local w = put(2, 4, "> " .. c.q .. "_", K.hi, K.input)
  if c.q == "" then put(3 + w, 4, "type part of a name to narrow the list", K.dim, K.input) end
end

local function drawList(S, act)
  local c, d = S.c, S.data
  local list = c.list
  put(2, 5, ("%d of %d species %s have a sample or template, %d to go"):format(c.sampled, c.total, c.all and "in the pack" or "you hold", c.total - c.sampled), K.acc)
  if #list == 0 then put(2, TOP, c.q == "" and "No species match." or ("No species match \"" .. c.q .. "\". Del clears it."), K.dim) return end
  local first = math.floor((c.sel - 1) / PER) * PER
  if #list > PER then
    local t = ("page %d of %d "):format(first / PER + 1, math.ceil(#list / PER))
    put(W - unicode.len(t), 5, t, K.dim)
  end
  for col = 0, COLS - 1 do
    if list[first + col * ROWS + 1] then
      put(2 + col * CELL + 2, TOP - 1, "species", K.dim)
      put(2 + col * CELL + 24, TOP - 1, "♀  drones", K.dim)
    end
  end
  for i = first + 1, math.min(#list, first + PER) do
    local r = d.species[list[i]]
    local k = i - first - 1
    local x, y = 2 + math.floor(k / ROWS) * CELL, TOP + k % ROWS
    local bg = i == c.sel and K.sel or K.bg
    local held = r.princesses + r.drones > 0
    fill(x, y, CELL - 2, 1, bg)
    put(x, y, Data.gene(r) and "✓" or "✗", Data.gene(r) and K.ok or held and K.bad or K.dim, bg)
    put(x + 2, y, r.name, held and K.hi or K.dim, bg, 21)
    if held then
      put(x + 24, y, ("%-3d%d"):format(r.princesses, r.drones), K.fg, bg, CELL - 26)
    end
    zone(x, y, x + CELL - 3, y, function() act.pickBee(i) end)
  end
end

local function drawDetail(S, act)
  local c, d = S.c, S.data
  fill(1, DT - 1, W, 1, K.bar)
  local name = c.list[c.sel]
  if not name then put(2, DT - 1, "✓ species gene held, in a sample or template   ✗ not held", K.dim, K.bar) return end
  local r = d.species[name]
  local wide = W >= 120
  local x = cv.button(2, DT - 1, wide and "Plan a route to " .. name or "Plan a route", true, function() act.planBee(name) end)
  if r.uid and r.princesses > 0 or act.isSpare(name) then
    local on = act.isSpare(name)
    x = cv.button(x, DT - 1, on and (wide and "Stop using as spare" or "Unmark spare") or "Use as spare", on, function() act.toggleSpare(name) end)
  end
  if act.canSample(name) then x = cv.button(x, DT - 1, wide and "Sample " .. name or "Sample it", true, function() act.sample(name) end) end
  x = cv.button(x, DT - 1, "Sample every missing one", true, act.sampleAll)
  if wide then put(x + 1, DT - 1, "✓ gene held   ✗ not held", K.dim, K.bar) end
  local L = {}
  local function add(text, col) for _, l in ipairs(cv.wrap(text, W - 3)) do L[#L + 1] = { l, col } end end
  local function n(v, one) return v .. " " .. one .. (v == 1 and "" or "s") end
  add(("%s: %s, %s, %s. %s"):format(name, r.princesses == 1 and "1 princess" or (r.princesses .. " princesses"), n(r.drones, "drone"),
    (Data.gene(r) or "no species sample or template") .. (act.isSpare(name) and ", princesses may be used as spares" or ""),
    c.recipes == 0 and "No mutation makes it." or ("Made by " .. n(c.recipes, "mutation") .. ".")), K.hi)
  T.pageLines(name, "a new " .. name .. " princess", c.pages, add, K)
  for k = 1, math.min(#L, H - DT) do put(2, DT + k - 1, L[k][1], L[k][2] or K.fg) end
end

local function body(S, act)
  drawFilters(S, act)
  if not S.data or not S.c.list then return end
  drawList(S, act)
  drawDetail(S, act)
end

return { body = body, rows = ROWS, per = PER, help = W >= 120
  and "Type to narrow the list · ↑↓←→ or click to select · PgUp/PgDn or wheel turns the page · Tab next view · F5 rescan · F6 full · F8 sample it · F10 quit"
  or "Type to narrow · arrows select · PgUp/PgDn page · F8 sample it · Tab view · F10 quit" }
