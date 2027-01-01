-- view_breed.lua -- the Breeding view: what beeloop is doing, with its buttons. Draws S.m (see breed.lua).
local unicode = require("unicode")
local cv = require("plan.canvas")

local W, H, K = cv.W, cv.H, cv.K
local put, fill, wrap, button = cv.put, cv.fill, cv.wrap, cv.button
local WIDE = W >= 120
local LW = WIDE and 46 or W -- width of the numbers, left of the messages or above them
local TOP = 8

local RESULT = { done = { "FINISHED", K.ok }, quit = { "STOPPED", K.warn }, cancelled = { "NOT STARTED", K.dim }, nothing = { "NOTHING STARTED", K.warn } }
local function state(m)
  if m.on then
    if m.need then return "WAITING FOR YOU", K.warn end
    if m.phase == "checking" then return "CHECKING THE MACHINES…", K.acc end
    if m.phase == "ask" then return "READY TO START", K.warn end
    if m.phase == "stopping" then return "STOPPING AFTER THIS BEE…", K.warn end
    return "BREEDING", K.ok
  end
  if m.result then local r = RESULT[m.result] or { "STOPPED: NEEDS YOU", K.bad }; return r[1], r[2] end
  return "NOT BREEDING", K.dim
end

local function lineColor(l)
  if l:find("^WRONG BEE") then return K.bad end
  if l:find("^CAREFUL") or l:find("^BY HAND") then return K.warn end
  if l:find("^STOPPED") or l:find("^%[FIX%]") or l:find("^  she died") or l:find("^There's no route") then return K.bad end
  if l:find("^PAUSED") or l:find("^Craft the") or l:find("^It pauses") or l:find("AT THE MUTATRON", 1, true) then return K.warn end
  if l:find("^Done") or l:find("^Route finished") or l:find("^Finished") or l:find("^  she survived") then return K.ok end
  if l:find("^Next species") or l:find("^Sampling ") or l:find("^Route to") then return K.hi end
  return l:find("^  ") and K.dim or K.fg
end

local function buttons(S, act)
  local m, x, y = S.m, 2, 6
  if m.on then
    if m.phase == "ask" then
      x = button(x, y, "Start", true, function() act.answer(true) end)
      button(x, y, "Cancel", false, function() act.answer(false) end)
    elseif not m.stop then
      if m.need and m.ready then x = button(x, y, "It's ready", true, act.ready) end
      button(x, y, "Stop after this bee", false, act.stopBreeding)
    end
    return
  end
  if m.left then x = button(x, y, "Carry on with " .. m.left, true, act.carryOn) end
  local fx = 2
  for _, f in ipairs(m.fixes or {}) do fx = button(fx, 7, f.label, true, function() act.fix(f) end) end -- what the message says to press
  local goal = act.goal()
  if goal then
    x = button(x, y, "Make " .. goal, not m.left and not m.fixes, act.make)
    x = x + put(x, y, WIDE and "Drones of each species: " or "Drones: ", K.dim)
    for _, n in ipairs({ 10, 20, 32, 64 }) do x = button(x, y, n, n == m.drones, function() m.drones = n end) end
    if not m.left and not m.fixes then -- what to do with a pair that can give several bees
      x = 2 + put(2, 7, WIDE and "Pairs that can give the wrong bee: " or "Pairs with several results: ", K.dim)
      x = button(x, 7, "Mutatron", not m.hand, function() m.hand = nil end)
      button(x, 7, "By hand", m.hand, function() m.hand = true end)
    end
  elseif not m.left then put(x, y, #S.targets > 0 and "You have the gene of every target." or "Pick a target in Plan first.", K.dim) end
end

-- a row of the numbers: what, and a value
local function numbers(m)
  local r, rows = m.run, {}
  local function add(k, v, col) rows[#rows + 1] = { k, v, col } end
  if not r then return rows end
  if r.route == "yes" then add("Goal", r.goalName) end
  if r.all == "yes" then
    add("Goal", "sample every species")
    add("Genes gained", tostring(select(2, r.got:gsub("[^,]+", ""))), K.ok)
  end
  if r.uid ~= "" then add(m.on and "Now" or "Last", (r.make == "yes" and "making " or r.sample == "yes" and "sampling " or "breeding ") .. tostring(r.name), K.hi) end
  if m.held and r.uid ~= "" then add("Drones", m.held .. " of " .. r.target, m.held >= r.target and K.ok or nil) end
  if r.sample == "yes" then add("Samples taken", tostring(r.sampled)) end
  add("Queens bred", tostring(r.lives))
  add("Princesses lost", r.lost .. ", at most " .. r.lose, r.lost > 0 and K.warn or nil)
  if r.make == "yes" then add("Mutatron runs", r.runs .. ", at most " .. r.tries) end
  if (tonumber(r.wrong) or 0) > 0 then add("Wrong bees", tostring(r.wrong), K.bad) end
  if r.spent > 0 then add("Spares used", r.spent .. ", at most " .. r.spares, K.warn) end
  return rows
end

local function body(S, act)
  local m = S.m
  local title, col = state(m)
  put(2, WIDE and 4 or 3, title, col)
  local x = 4 + unicode.len(title)
  -- the one thing to read: what to do, or how it ended
  local say = m.on and m.phase == "checking" and m.title or m.need
    or not m.on and m.text or m.phase == "ask" and (m.craft and #m.craft > 0 and not m.robot and "It will stop and ask you to craft " .. #m.craft .. " template" .. (#m.craft == 1 and "" or "s") .. " on the way." or "Nothing has been moved yet.") or ""
  local l = wrap(say, WIDE and W - x - 2 or W - 4)
  if WIDE then put(x, 4, l[1] or "", K.fg); put(x, 5, l[2] or "", K.fg) else put(2, 4, l[1] or "", K.fg, nil, W - 2); put(2, 5, (l[2] or "") .. (l[3] and " …" or ""), K.fg, nil, W - 2) end
  buttons(S, act)

  local rows, half = numbers(m), math.floor(W / 2)
  local top = TOP
  if WIDE then
    fill(1, TOP, LW, H - TOP - 1, K.panel)
    local y = TOP + 1
    for _, r in ipairs(rows) do put(2, y, r[1], K.dim, K.panel); put(20, y, r[2], r[3] or K.fg, K.panel, LW - 20); y = y + 1 end
    if m.held and m.run and m.run.uid ~= "" then
      local w = LW - 3
      fill(2, y + 1, w, 1, K.input)
      fill(2, y + 1, math.floor(w * math.min(1, m.held / math.max(1, m.run.target))), 1, K.ok)
      y = y + 2
    end
    local function list(head, names)
      if not names or #names == 0 then return end
      put(2, y + 1, head, K.acc, K.panel); y = y + 2
      for i, n in ipairs(names) do
        if y > H - 4 and i < #names then put(3, y, "+" .. #names - i + 1 .. " more", K.dim, K.panel); y = y + 1; break end
        put(3, y, i .. ". " .. n, i == 1 and K.hi or K.fg, K.panel, LW - 3); y = y + 1
      end
    end
    if m.on then list("Steps left", m.steps); if y < H - 6 then list(m.robot and "Templates the robot crafts" or "Templates to craft on the way", m.craft) end end
  else
    for i, r in ipairs(rows) do
      local rx, y = i % 2 == 1 and 2 or half, TOP + math.floor((i - 1) / 2)
      put(rx, y, r[1] .. ": ", K.dim); put(rx + unicode.len(r[1]) + 2, y, r[2], r[3] or K.fg, nil, half - unicode.len(r[1]) - 3)
      top = y + 1
    end
  end

  -- messages, the newest at the bottom
  local lx, ly = WIDE and LW + 2 or 2, WIDE and TOP or top
  local lw, vis = W - lx, H - 1 - ly
  local lines = {}
  for i = 1, #m.log do for k, t in ipairs(wrap(m.log[i], lw - 2)) do lines[#lines + 1] = { ((k > 1 or m.log[i]:find("^  ")) and "  " or "") .. t, lineColor(m.log[i]) } end end
  m.scroll = math.max(0, math.min(m.scroll, #lines - vis))
  local first = math.max(0, #lines - vis - m.scroll)
  for i = 1, vis do local t = lines[first + i]; if t then put(lx, ly + i - 1, t[1], t[2], nil, lw) end end
  if m.scroll > 0 then put(W - 16, H - 1, "newer below ↓", K.dim) end
  if #m.log == 0 and not m.on then
    put(lx, ly, "Makes a target with the machines: the Mutatron, Imprinter, Industrial Apiary and Sampler.", K.dim, nil, lw)
    put(lx, ly + 1, "It shows the route first, and nothing moves until you press Start.", K.dim, nil, lw)
  end
end

return { body = body, help = WIDE and "Enter make or start · Q stop or cancel · ↑↓ PgUp/PgDn messages · Tab next view · F10 quit beeplan (after this bee)"
  or "Enter start · Q stop · ↑↓ messages · F10 quit" }
