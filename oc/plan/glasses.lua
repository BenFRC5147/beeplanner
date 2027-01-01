-- glasses.lua -- the selected step on linked OpenGlasses.
local component = require("component")
local unicode = require("unicode")
local C = require("beecore")
local Data = require("plan.data")
local T = require("plan.text")

-- The selected step on the glasses: a small panel at the top left with bee icons, copied
-- from the ME system into the Database Upgrade (an item icon needs a stack in a database).
-- Every call is guarded: a missing or unplugged terminal must never take the planner down.
local HUD = { key = nil, w = {}, icons = {}, nextSlot = 2, err = nil }
-- which parts are drawn. The rectangle widget is off: in game it blacked out the whole view.
local HUD_PARTS = { text = true, rect = false, blocks = true, items = true }
local SEC = "\194\167" -- §, Minecraft's colour code prefix
local function glasses() return component.isAvailable("glasses") and component.glasses or nil end
local function hudCall(f, ...)
  local ok, e = pcall(f, ...)
  if not ok then HUD.err = tostring(e) end
  return ok and e or nil
end
local function hudClear()
  local g = glasses()
  if g then hudCall(g.removeAll) end
  HUD.w, HUD.key = {}, nil
end
-- an icon for "<species> Drone"/"Princess": copy one matching stack from the ME system into the database
local function iconSlot(species, role)
  local label = species:gsub("%s*%(.-%)$", "") .. (role == "princess" and " Princess" or " Drone")
  local hit = HUD.icons[label]
  if hit ~= nil then return hit or nil end
  if not component.isAvailable("database") then return nil end
  local db = component.database
  local me
  for _, k in ipairs({ "me_interface", "me_controller" }) do
    if component.isAvailable(k) then me = component[k]; break end
  end
  if not me or not me.store then return nil end
  local slot = HUD.nextSlot
  HUD.nextSlot = slot % 9 + 1 -- 9 slots fit every Database Upgrade tier
  if HUD.nextSlot == 1 then HUD.nextSlot = 2 end -- beeloop and beecheck copy bees into slot 1
  for l, s in pairs(HUD.icons) do if s == slot then HUD.icons[l] = nil end end
  pcall(db.clear, slot)
  local name = role == "princess" and "Forestry:beePrincessGE" or "Forestry:beeDroneGE"
  local ok, stored = pcall(me.store, { name = name, label = label }, db.address, slot, 1)
  if not (ok and stored) and role == "princess" then
    -- no princess of it in the ME system: a drone shows the same bee
    ok, stored = pcall(me.store, { name = "Forestry:beeDroneGE", label = (label:gsub(" Princess$", " Drone")) }, db.address, slot, 1)
  end
  local okGet, st = pcall(db.get, slot)
  if ok and stored and okGet and st then HUD.icons[label] = slot; return slot end
  HUD.icons[label] = false
  return nil
end

local function hudUpdate(S)
  local d, p = S.data, S.plan
  local g = glasses()
  if not g then return end
  local m = p and p.steps[S.sel]
  local lines, icons = {}, {}
  local function add(t) lines[#lines + 1] = t end
  local tg = table.concat(S.targets, ", ")
  if S.m.on then -- no icons: beeloop needs the database
    local b = S.m
    add(SEC .. "ebeeplan " .. SEC .. "7· " .. (b.need and SEC .. "6waiting for you" or b.phase == "ask" and SEC .. "6ready to start" or b.phase == "stopping" and SEC .. "6stopping" or SEC .. "abreeding"))
    local text = T.breeding(b)
    while unicode.len(text) > 70 do -- in lines of at most 70 letters, broken at spaces
      local at = unicode.sub(text, 1, 70):match("^.*() ") or 70
      add(SEC .. "f" .. text:sub(1, at - 1)); text = text:sub(at + 1)
    end
    add(SEC .. "f" .. text)
    if b.steps and #b.steps > 1 then add(SEC .. "7then: " .. b.steps[2] .. (#b.steps > 2 and ", and " .. #b.steps - 2 .. " more" or "")) end
  elseif #S.targets == 0 then
    add(SEC .. "ebeeplan " .. SEC .. "7· pick a target on the computer")
  elseif not m then
    add(SEC .. "ebeeplan " .. SEC .. "7· " .. SEC .. "f" .. tg .. SEC .. "7 · " .. SEC .. "anothing to breed")
  else
    add(SEC .. "ebeeplan " .. SEC .. "7· " .. SEC .. "f" .. tg .. SEC .. "7 · step " .. S.sel .. "/" .. #p.steps)
    if m.multiply then
      add(SEC .. "6Multiply " .. m.r .. " drones: " .. m.multiply.cycles .. " rounds")
      icons = { { m.r, "princess" }, { m.r, "drone" } }
    else
      local x = p.info[S.sel]
      local q, dr = x.princess, x.drone
      add(SEC .. "f" .. q .. SEC .. "d♀" .. SEC .. "7 × " .. SEC .. "f" .. dr .. SEC .. "7 → " .. SEC .. "a" .. m.r)
      icons = { { q, "princess" }, { dr, "drone" }, { m.r, "drone" } }
      local qp = Data.held(d, q)
      local _, dd = Data.held(d, dr)
      add(SEC .. "7" .. T.chance(m) .. " · " .. T.attempts(m) .. " · you hold " .. qp .. (qp == 1 and " princess, " or " princesses, ") .. dd .. " drones")
      for _, c in ipairs(T.conditions(m)) do
        if c[2] ~= "bonus" then add(SEC .. (c[2] == "need" and "c! " or "a✓ ") .. c[1] .. (c[2] == "need" and "" or SEC .. "7 (not in the Mutatron)")) end
      end
      if x.fit then
        local ok, text = T.fit(x.fit, q)
        add((ok and (SEC .. "a✓ ") or (SEC .. "c✗ ")) .. text)
      end
    end
    local n = p.steps[S.sel + 1]
    local nx = p.info[S.sel + 1]
    if n and not n.multiply then add(SEC .. "7next: " .. nx.princess .. SEC .. "d♀" .. SEC .. "7 × " .. nx.drone .. " → " .. n.r) end
  end
  local key = table.concat(lines, "\n")
  for _, ic in ipairs(icons) do key = key .. "|" .. ic[1] .. ic[2] end
  if key == HUD.key then return end
  hudClear()
  HUD.key, HUD.err = key, nil
  local x0, y0, lh = 4, 75, 10 -- below the info pane in the top left
  local iconRow = #icons > 0 and 2 or nil
  -- The glasses draw item icons before all text, and the background is text, so icons on it
  -- would be hidden: they go in a strip just left of the background instead.
  local slots = {}
  if iconRow and HUD_PARTS.items then
    for k, ic in ipairs(icons) do slots[#slots + 1] = iconSlot(ic[1], ic[2]) or false end
  end
  local nIcons = 0
  for _, sl in ipairs(slots) do if sl then nIcons = nIcons + 1 end end
  -- icons sit at the left of the cross line, in a gap left in the background
  local bx = x0
  local iconW = nIcons > 0 and (#icons * 18 + 2) or 0
  local iy = y0 + 4 + lh - 1
  local hole = nIcons > 0 and { x2 = x0 + iconW + 1, y1 = iy - 1, y2 = iy + 17 } or nil
  for k, sl in ipairs(slots) do
    if sl then
      local it = hudCall(g.addItem)
      if it then
        hudCall(it.setPosition, x0 + 1 + (k - 1) * 18, iy)
        hudCall(it.setItem, component.database.address, sl)
        hudCall(it.setScale, 1)
      end
    end
  end
  local wmax = 0
  for _, l in ipairs(lines) do wmax = math.max(wmax, unicode.len((l:gsub(SEC .. ".", "")))) end
  local height = #lines * lh + 6 + (nIcons > 0 and 8 or 0)
  local width = math.min(440, wmax * 6 + 10 + iconW)
  local bg = HUD_PARTS.rect and hudCall(g.addRect)
  if bg then
    hudCall(bg.setPosition, bx, y0); hudCall(bg.setSize, width, height)
    hudCall(bg.setColor, 0.06, 0.08, 0.1); hudCall(bg.setAlpha, 0.7)
  elseif HUD_PARTS.blocks then
    -- The rectangle widget blacked out the whole view in game, so the background is made of
    -- "█" text labels scaled up into squares (8×8 at scale 1), overlapping to cover an area.
    -- Item icons can't be drawn over text, so the background leaves a gap where they go.
    local function cover(x, y, w, h)
      if w <= 0 or h <= 0 then return end
      local side = math.min(w, h)
      local n = math.max(1, math.ceil(math.max(w, h) / side))
      local step = n > 1 and (math.max(w, h) - side) / (n - 1) or 0
      for k = 0, n - 1 do
        local b = hudCall(g.addTextLabel)
        if b then
          hudCall(b.setText, "█")
          hudCall(b.setScale, side / 8)
          if w >= h then hudCall(b.setPosition, x + k * step, y) else hudCall(b.setPosition, x, y + k * step) end
          hudCall(b.setColor, 0.07, 0.09, 0.12)
        end
      end
    end
    if hole then
      cover(hole.x2, y0, x0 + width - hole.x2, height)          -- right of the icons
      cover(x0, y0, hole.x2 - x0, hole.y1 - y0)                  -- above them
      cover(x0, hole.y2, hole.x2 - x0, y0 + height - hole.y2)    -- below them
    else
      cover(x0, y0, width, height)
    end
  end
  local y = y0 + 4
  for i, l in ipairs(lines) do
    local t = hudCall(g.addTextLabel)
    -- scale 1 = Minecraft's normal 8-pixel font; labels default to something larger
    if t then hudCall(t.setPosition, bx + 5 + (i == iconRow and iconW or 0), y + (i == iconRow and nIcons > 0 and 4 or 0)); hudCall(t.setText, l); hudCall(t.setScale, 1); hudCall(t.setColor, 1, 1, 1) end
    y = y + lh + ((i == iconRow and nIcons > 0) and 8 or 0)
  end
end

return {
  clear = function() pcall(hudClear) end,
  forgetIcons = function() HUD.icons, HUD.key = {}, nil end,
  -- a missing or broken terminal must not stop the planner
  update = function(S)
    local ok, e = pcall(hudUpdate, S)
    if not ok then HUD.err = "hudUpdate: " .. tostring(e) end
  end,
}
