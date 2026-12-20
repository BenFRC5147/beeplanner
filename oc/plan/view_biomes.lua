-- view_biomes.lua -- the Biomes view: pick a temperature and a humidity with buttons, and see the
-- Book of Biomes pages with that climate and the species that can live there.
local C = require("beecore")
local cv = require("plan.canvas")
local Data = require("plan.data")
local T = require("plan.text")

local W, H, K = cv.W, cv.H, cv.K
local put, fill, zone = cv.put, cv.fill, cv.zone

local WIDE = W >= 120
local TOP, BOTTOM = 7, H - 2
local LW = WIDE and 66 or 40 -- width of the page list
local DX = LW + 2
local DW = W - DX
local CELL = 23 -- a species name and a gap
local COLS = math.max(1, math.floor(DW / CELL))

local function drawButtons(S, act)
  local b = S.b
  local n = b.counts or { t = {}, h = {} }
  local function row(y, label, list, counts, on, pick)
    put(2, y, label, K.dim)
    local x = cv.button(WIDE and 15 or 8, y, "Any", not on, function() pick(nil) end)
    for _, v in ipairs(list) do
      local c = counts[v] or 0
      x = cv.button(x, y, WIDE and (v .. " " .. c) or v, on == v, function() pick(v) end, c == 0)
    end
  end
  row(3, WIDE and "Temperature" or "Temp", C.TEMPS, n.t, b.t, function(t) act.climate(t, b.h) end)
  row(4, WIDE and "Humidity" or "Humid", C.HUMS, n.h, b.h, function(h) act.climate(b.t, h) end)
end

local function drawPages(S)
  local b = S.b
  local rows = b.rows or {}
  fill(1, TOP - 1, LW, BOTTOM - TOP + 2, K.panel)
  put(2, TOP - 1, ("%d page%s in the Book of Biomes"):format(#rows, #rows == 1 and "" or "s"), K.acc, K.panel, LW - 2)
  local vis = BOTTOM - TOP + 1
  b.scroll = math.max(0, math.min(b.scroll, #rows - vis))
  for k = 1, vis do
    local r = rows[k + b.scroll]
    if r then -- name, tab, climate
      local name, climate = r:match("^(.-)\t(.*)$")
      local cx = WIDE and 42 or LW - 13
      put(2, TOP + k - 1, name, K.fg, K.panel, climate == "" and LW - 2 or cx - 3)
      put(cx, TOP + k - 1, climate, K.dim, K.panel)
    end
  end
  if #rows > vis then put(2, BOTTOM + 1, ("%d–%d of %d, PgDn for more"):format(b.scroll + 1, b.scroll + vis, #rows), K.dim) end
  if #rows == 0 then
    put(2, TOP + 1, "No biome has this climate.", K.warn, K.panel, LW - 2)
    if b.upgrades then
      for k, l in ipairs(cv.wrap("Industrial Apiary upgrades that make it: " .. b.upgrades, LW - 3)) do put(2, TOP + 1 + k, l, K.fg, K.panel) end
    end
  end
end

-- nothing picked: the fewest climates for the most species
local function fewestLines(b, act)
  local L = { { WIDE and "Fewest climates for the most species (click one)" or "Fewest climates, most species (click)", K.acc } }
  for i, c in ipairs(b.fewest or {}) do
    L[#L + 1] = { WIDE and ("%2d. %-15s +%-4d %d in all   e.g. %s"):format(i, T.climate(c), c.adds, c.total, T.page(c.biome))
        or ("%2d. %-14s +%-4d %d in all"):format(i, T.climate(c), c.adds, c.total), K.fg,
      fn = function() act.climate(c.t, c.h) end }
  end
  if b.left and #b.left > 0 then
    for _, l in ipairs(cv.wrap("No biome suits: " .. table.concat(b.left, ", "), DW)) do L[#L + 1] = { l, K.warn } end
  end
  L[#L + 1] = { "" }
  for _, l in ipairs(cv.wrap("Climate only, with each species' default genes. Flowers, night, rain and sky matter too.", DW)) do L[#L + 1] = { l, K.dim } end
  return L
end

local function beeLines(b)
  local L = {}
  local function names(title, list)
    L[#L + 1] = { title, K.acc }
    for i = 1, #list, COLS do L[#L + 1] = { from = i, list = list } end
  end
  names(("Own climate: %d species"):format(#b.own), b.own)
  L[#L + 1] = { "" }
  names(("Can also live there: %d species"):format(#b.also), b.also)
  return L
end

local function drawBees(S, act)
  local b, d = S.b, S.data
  if not d then return end
  local picked = b.t or b.h
  if picked and not b.own then return end
  local L = picked and beeLines(b) or fewestLines(b, act)
  local vis = BOTTOM - TOP + 2
  b.dscroll = math.max(0, math.min(b.dscroll, #L - vis))
  for k = 1, vis do
    local l, y = L[k + b.dscroll], TOP - 2 + k
    if l and l.list then
      for c = 0, COLS - 1 do
        local name = l.list[l.from + c]
        if name then
          local p, dr = Data.held(d, name)
          local x = DX + c * CELL
          local w = put(x, y, name, p + dr > 0 and K.ok or K.dim, nil, CELL - 1)
          zone(x, y, x + w - 1, y, function() act.showBee(name) end)
        end
      end
    elseif l then
      put(DX, y, l[1], l[2], nil, DW)
      if l.fn then zone(DX, y, W, y, l.fn) end
    end
  end
  if not picked then if #L > vis then put(DX, BOTTOM + 1, "Scroll here for more.", K.dim, nil, DW) end
  elseif #L > vis then put(DX, BOTTOM + 1, WIDE and "Green = you hold it. Scroll here for more; click a bee for its details." or "Green = held. Scroll for more.", K.dim, nil, DW)
  else put(DX, BOTTOM + 1, WIDE and "Green = you hold it. Click a bee for its details." or "Green = held.", K.dim, nil, DW) end
end

local function body(S, act)
  drawButtons(S, act)
  drawPages(S)
  drawBees(S, act)
end

return { body = body, help = WIDE
  and "Click a temperature and a humidity · ↑↓ PgUp/PgDn pages · wheel scrolls either side · Tab next view · F5 rescan · F6 full rescan · F10 quit"
  or "Click a climate · ↑↓ PgUp/PgDn pages · Tab view · F10 quit", left = LW }
