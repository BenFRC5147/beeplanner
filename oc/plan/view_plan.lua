-- view_plan.lua -- the Plan view: targets and search, the route, and the selected step.
-- Like every view, draws the planner's state (S, see main.lua) and changes nothing but scroll
-- positions; clicks call the planner's actions (act).
local unicode = require("unicode")
local C = require("beecore")
local cv = require("plan.canvas")
local Data = require("plan.data")
local T = require("plan.text")

local W, H, K = cv.W, cv.H, cv.K
local put, fill, wrap, zone = cv.put, cv.fill, cv.wrap, cv.zone

-- Where things go: the route list on the left with the details beside it on wide screens,
-- or above them on narrow ones such as a tier 2 GPU's 80×25.
local LIST_TOP = 6
local LW -- width of the route list
local LB -- its last line
local DX, DT, DW -- the details' left edge, top line and width
if W >= 120 then
  LW = math.max(60, math.floor(W * 0.45))
  LB, DX, DT, DW = H - 2, LW + 2, LIST_TOP - 1, W - LW - 2
else
  LW = W
  LB = LIST_TOP + 2 * math.max(2, math.floor((H - LIST_TOP - 3) / 4)) - 1
  DX, DT, DW = 2, LB + 2, W - 2
end

local function drawTargets(S, act)
  local x, y = 2, 3
  x = x + put(x, y, "Targets: ", K.dim)
  if #S.targets == 0 then put(x, y, W >= 120 and "none yet — type a bee below and press Enter (start with ? to search products)" or "type a bee, Enter (? searches products)", K.dim) end
  for i, t in ipairs(S.targets) do
    local w = unicode.len(t) + 4
    if x + w > W then break end
    put(x, y, " " .. t .. " × ", K.hi, K.sel)
    put(x + w - 2, y, "×", K.bad, K.sel)
    local ii = i
    zone(x, y, x + w - 1, y, function() act.removeTarget(ii) end)
    x = x + w + 1
  end
  fill(2, 4, W - 2, 1, K.input)
  put(2, 4, "> " .. S.query .. "_", K.hi, K.input)
end

local function routeRows(p)
  -- each step: two lines in the left column
  local rows = {}
  if #p.hives > 0 then
    local seen, list = {}, {}
    for _, h in ipairs(p.hives) do if not seen[h] then seen[h] = 0; list[#list + 1] = h end seen[h] = seen[h] + 1 end
    for i, h in ipairs(list) do list[i] = (seen[h] > 1 and (seen[h] .. "× ") or "") .. h end
    rows[#rows + 1] = { hive = true, text = "From hives first: " .. table.concat(list, ", ") .. " princess" }
  end
  for i, m in ipairs(p.steps) do rows[#rows + 1] = { step = i, m = m } end
  if #p.miss > 0 then rows[#rows + 1] = { miss = true, text = "Can't reach yet: " .. table.concat(p.miss, ", ") } end
  return rows
end

local function drawList(S, act)
  local d, p = S.data, S.plan
  local top, bottom = LIST_TOP, LB
  fill(1, top - 1, LW, bottom - top + 2, K.panel)
  put(2, top - 1, p and ("Route: %d steps, %d hive princesses"):format(#p.steps, #p.hives) or "Route", K.acc, K.panel)
  local goal = act.goal()
  if goal then
    local label = "Make " .. goal
    cv.button(math.max(45, LW - unicode.len(label) - 2), top - 1, label, true, act.make)
  end
  if not p then
    put(2, top + 1, #S.targets == 0 and "Pick a target to see the route." or "Nothing to plan.", K.dim, K.panel)
    return
  end
  if #p.steps == 0 and #p.hives == 0 and #p.miss == 0 then
    put(2, top + 1, "You already hold every target (drones count).", K.ok, K.panel, LW - 2)
    return
  end
  local rows = routeRows(p)
  local per = 2
  local vis = math.floor((bottom - top + 1) / per)
  -- keep the selected step visible
  local selRow = 1
  for i, r in ipairs(rows) do if r.step == S.sel then selRow = i end end
  if selRow <= S.scroll then S.scroll = selRow - 1 end
  if selRow > S.scroll + vis then S.scroll = selRow - vis end
  local y = top
  for i = S.scroll + 1, math.min(#rows, S.scroll + vis) do
    local r = rows[i]
    if r.hive or r.miss then
      put(2, y, r.text, r.miss and K.bad or K.warn, K.panel, LW - 2)
    else
      local m = r.m
      local bg = (r.step == S.sel) and K.sel or K.panel
      fill(1, y, LW, 2, bg)
      local x = 2
      x = x + put(x, y, ("%2d. "):format(r.step), K.dim, bg)
      if m.multiply then
        put(x, y, ("Multiply %s drones: %d rounds"):format(m.r, m.multiply.cycles), K.warn, bg, LW - x)
        put(x, y + 1, ("need ~%d, have %d; +%d per round"):format(m.multiply.need, m.multiply.have, m.multiply.fert - 1), K.dim, bg, LW - x)
      else
        local col = d.own.has[m.r] and K.ok or K.hi
        x = x + put(x, y, m.a, d.own.has[m.a] and K.ok or K.fg, bg)
        if m.queen == m.a then x = x + put(x, y, "♀", K.queen, bg) end
        x = x + put(x, y, " × ", K.dim, bg)
        x = x + put(x, y, m.b, d.own.has[m.b] and K.ok or K.fg, bg)
        if m.queen == m.b and m.a ~= m.b then x = x + put(x, y, "♀", K.queen, bg) end
        x = x + put(x, y, " → ", K.dim, bg)
        put(x, y, m.r, col, bg, LW - x)
        local meta = T.chance(m) .. " · " .. T.attempts(m)
        local f = p.info[r.step].fit
        local flags = {}
        if f then flags[#flags + 1] = f.ok and "✓ climate" or "✗ climate" end
        local nreq = #C.unmet(m.src or m, {})
        if nreq > 0 then flags[#flags + 1] = ((m.src or m).strict and "needs " or "✓ ") .. nreq .. " condition" .. (nreq > 1 and "s" or "") end
        if m.extra then flags[#flags + 1] = "another princess" end
        if m.short then flags[#flags + 1] = "no princess left" end
        if m.droneShort then flags[#flags + 1] = "short of drones" end
        local mx = put(6, y + 1, meta .. (#flags > 0 and "  " or ""), K.dim, bg)
        local fx = 6 + mx
        for _, fl in ipairs(flags) do
          local c = (fl:sub(1, 3) == "✓" and K.ok) or ((fl == "no princess left" or fl == "short of drones" or fl:sub(1, 3) == "✗" or fl:sub(1, 6) == "needs ") and K.bad) or K.warn
          fx = fx + put(fx, y + 1, fl .. "  ", c, bg, LW - fx)
        end
      end
      local step = r.step
      zone(1, y, LW, y + 1, function() act.select(step) end)
    end
    y = y + per
  end
  if #rows > vis then put(LW - 12, bottom + 1, ("%d–%d of %d"):format(S.scroll + 1, math.min(#rows, S.scroll + vis), #rows), K.dim, K.panel) end
end

local function detailLines(d, p, i)
  local m, x = p.steps[i], p.info[i]
  local L = {}
  local function add(text, col) L[#L + 1] = { text = text, col = col } end
  if m.multiply then
    add(("Step %d: multiply %s drones"):format(i, m.r), K.hi)
    add(("Breed your %s princess with a %s drone, %d rounds. The next steps use about %d %s drones and you'll have %d. Each round gives back the princess and %d drones for the one it uses (+%d)."):format(
      m.r, m.r, m.multiply.cycles, m.multiply.need, m.r, m.multiply.have, m.multiply.fert, m.multiply.fert - 1))
    T.pageLines(m.r, "the new " .. m.r .. " princess", x.pages, add, K)
    return L
  end
  add(("Step %d: %s × %s → %s"):format(i, m.a, m.b, m.r), K.hi)
  local q, dr = x.princess, x.drone
  local qp = Data.held(d, q)
  local _, dd = Data.held(d, dr)
  add(("Princess: %s (you hold %d)   Drones: %s (you hold %d)"):format(q, qp, dr, dd))
  add(("Chance %s per attempt with frenzy, %s"):format(T.chance(m), T.attempts(m)), K.dim)
  if m.extra then add("Another " .. m.extra .. " princess: the one you had is used up by an earlier step.", K.warn) end
  if m.swapped then add("Princess side swapped: no " .. m.swapped .. " princess left.", K.warn) end
  if m.short then add("No " .. q .. " princess left and no way to breed another: get one yourself (hive or Swarmer).", K.bad) end
  if m.droneShort then
    local x = m.droneShort
    add(("Needs about %d %s drones%s; you'll have %d%s"):format(x.need, dr, x.later > 0 and (" (and " .. x.later .. " more later)") or "", x.have,
      x.fert <= 1 and ". Your princess of it has Low fertility, so a pure pair won't multiply them." or ", with no princess of it to multiply them."), K.bad)
  end
  if d.own.has[m.r] and not m.extra then add("You have drones of " .. m.r .. "; this gets its princess.", K.dim) end
  if m.fresh then add("Uses a princess bred earlier in this route, with her species' default genes.", K.dim) end
  T.pageLines(m.r, "the new " .. m.r .. " princess", x.pages, add, K)
  local cond = T.conditions(m)
  if #cond > 0 then
    add("Conditions:", K.acc)
    for _, c in ipairs(cond) do
      if c[2] == "need" then add("  ! " .. c[1] .. " Needed in the Mutatron too" .. (C.condKind(c[1]) == "foundation" and ": put it right under the Mutatron." or "."), K.bad)
      elseif c[2] == "free" then add("  ✓ " .. c[1] .. " Not needed in the Mutatron, only in an apiary.", K.ok)
      else add("  • " .. c[1], K.dim) end
    end
  end
  if x.fit then
    local ok, text, need = T.fit(x.fit, q)
    add("Climate for this cross in an apiary: " .. need .. " (" .. C.biomeText(m.src or m) .. ")", K.acc)
    add((ok and "✓ " or "✗ ") .. text, ok and K.ok or K.bad)
  end
  if x.breedIn then
    if x.breedIn.total > 0 then add("Do this cross in: " .. T.pageList(x.breedIn), K.fg)
    else add("Do this cross in: no biome in the book fits this princess and climate.", K.dim) end
  end
  local b = Data.makes(d, m.r)
  if b then
    local parts = {}
    for _, y in ipairs(b.p) do parts[#parts + 1] = ("%s %s"):format(y[1], T.pct(y[2])) end
    for _, y in ipairs(b.q or {}) do parts[#parts + 1] = ("*%s %s"):format(y[1], T.pct(y[2])) end
    add(m.r .. " makes: " .. table.concat(parts, ", ") .. "   (* only in its exact native climate)", K.fg)
  end
  local gene = Data.gene(d.species[m.r])
  add(gene and ("✓ You hold the %s gene: %s."):format(m.r, gene) or ("No " .. m.r .. " species sample or template yet."), gene and K.ok or K.dim)
  if x.recipes > 0 then add(("%d other recipe%s for %s."):format(x.recipes, x.recipes > 1 and "s" or "", m.r), K.dim) end
  return L
end

local function drawDetail(S)
  local d, p = S.data, S.plan
  local x0, top, bottom = DX, DT, H - 2
  local w = DW
  if not p or not p.steps[S.sel] then return end
  local src = detailLines(d, p, S.sel)
  local lines = {}
  for _, l in ipairs(src) do
    for _, t in ipairs(wrap(l.text, w)) do lines[#lines + 1] = { text = t, col = l.col } end
  end
  local vis = bottom - top + 1
  if S.dscroll > math.max(0, #lines - vis) then S.dscroll = math.max(0, #lines - vis) end
  for k = 1, vis do
    local l = lines[k + S.dscroll]
    if l then put(x0, top + k - 1, l.text, l.col or K.fg, nil, w) end
  end
  if #lines > vis then put(W - 20, bottom + 1, "PgUp/PgDn for more", K.dim) end
  if W < 120 then fill(1, DT - 1, W, 1, K.bar) end
end

local function drawSuggestions(S, act)
  if #S.sug == 0 then return end
  local w = 70
  fill(2, 5, w, #S.sug, K.bar)
  for i, s in ipairs(S.sug) do
    local bg = i == S.sugSel and K.sel or K.bar
    fill(2, 4 + i, w, 1, bg)
    local x = 3 + put(3, 4 + i, s.name, K.hi, bg)
    if s.note then put(x + 2, 4 + i, s.note, K.dim, bg, w - x - 2) end
    zone(2, 4 + i, w + 1, 4 + i, function() act.pickSuggestion(i) end)
  end
end

local function body(S, act)
  drawTargets(S, act)
  drawList(S, act)
  drawDetail(S)
  drawSuggestions(S, act)
end

return { body = body, help = W >= 120
  and "Enter add target · ?product · @climate (e.g. @95F 90%) · Del remove last · ↑↓ step · PgUp/PgDn details · Tab next view · F5 rescan · F6 full · F7 make · F10 quit"
  or "Enter add · ?product · @climate · Del remove · F7 make · ↑↓ step · Tab view · F10 quit" }
