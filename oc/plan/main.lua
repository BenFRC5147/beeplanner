-- main.lua -- beeplan itself: what's selected, keys and clicks, rescans and reloads.
-- Bundled into oc/beeplan.lua by tools/bundle.mjs, which also unloads it (see plan/boot.lua).
--   data.lua       reads beedump's files, plans the route
--   frame.lua      draws the screen, on canvas.lua: one of view_plan, view_biomes, view_checklist, view_breed
--   breed.lua      runs beeloop.lua, for view_breed
--   glasses.lua, chat.lua   the same step on OpenGlasses, and "!bee" in chat
-- Returns "reload" when a newer beeplan.lua should take over.
local event = require("event")
local fs = require("filesystem")
local unicode = require("unicode")

local C = require("beecore")
local cv = require("plan.canvas")
local Data = require("plan.data")
local T = require("plan.text")
local Breed = require("plan.breed")
local frame = require("plan.frame")
local biomesView = require("plan.view_biomes")
local checkView = require("plan.view_checklist")
local glasses = require("plan.glasses")
local chat = require("plan.chat")

local HOME, SELF = ...

local lastYield = os.clock()
local function maybeYield()
  if os.clock() - lastYield > 1 then os.sleep(0); lastYield = os.clock() end
end
C.setYield(maybeYield)

---------------------------------------------------------------- state
local S = {
  targets = {}, query = "", sug = {}, sugSel = 1, sel = 1, scroll = 0, dscroll = 0,
  status = "", -- shown in the footer instead of the key help
  err = nil, -- shown instead of the route
  data = nil, plan = nil, -- Data.load, Data.plan
  view = "plan", -- or "biomes", "checklist", "breed"
  -- Both hold names and text only, never S.data's records: those must go before a reload.
  -- Biomes: the climate picked (nil = any) and what matches it, see act.climate
  b = { t = nil, h = nil, scroll = 0, dscroll = 0 },
  -- Checklist: its filters (see Data.checklist), the names they leave and the selected one's details
  c = { all = false, sample = nil, q = "", sel = 1, list = nil },
  -- Breeding: see breed.lua. drones: how many of each species; left: the name of an unfinished run
  m = { drones = 20, log = {}, scroll = 0 },
}
local STATE_FILE = HOME .. "/beeplan.state"
local function saveState()
  local f = io.open(STATE_FILE, "w")
  if f then for _, t in ipairs(S.targets) do f:write(t, "\n") end f:close() end
end
local function loadState()
  local f = io.open(STATE_FILE, "r")
  if not f then return end
  for line in f:lines() do if line ~= "" then S.targets[#S.targets + 1] = line end end
  f:close()
end

local function replan()
  S.plan = nil -- the old plan's memory can go before the new one is made
  S.plan = Data.plan(S.data, S.targets)
  if S.plan and S.sel > #S.plan.steps then S.sel = math.max(1, #S.plan.steps) end
end

---------------------------------------------------------------- actions, for keys, clicks and chat
local act = {}
local function retarget()
  saveState()
  replan()
  S.sel, S.scroll, S.dscroll = 1, 0, 0
end
function act.addTarget(n)
  for _, t in ipairs(S.targets) do if t == n then return end end
  S.targets[#S.targets + 1] = n
  retarget()
end
function act.removeTarget(i) table.remove(S.targets, i); retarget() end
function act.clearTargets() S.targets = {}; retarget() end
function act.select(i)
  if not S.plan then return end
  S.sel = math.max(1, math.min(#S.plan.steps, i))
  S.dscroll = 0
end
function act.pickSuggestion(i)
  local s, q = S.sug[i], S.query
  S.query, S.sug = "", {}
  if not s.lookup then act.addTarget(s.name) return end
  local c, err = Data.parseClimate(q:sub(2))
  if not c then S.status = err return end
  S.view = "biomes"
  act.climate(c.t, c.h)
end

-- Biomes: shows the pages with a climate and the species that live there; nil means any
function act.climate(t, h)
  local b, d = S.b, S.data
  b.t, b.h, b.scroll, b.dscroll = t, h, 0, 0
  if not d then return end
  b.rows, b.counts, b.own, b.also = {}, { t = {}, h = {} }, nil, nil
  for _, x in ipairs(Data.biomes()) do
    local isT, isH = not t or x.t == t, not h or x.h == h
    if isT and isH then
      b.rows[#b.rows + 1] = T.page(x) .. ((x.mod and x.mod ~= "MC") and (" (" .. x.mod .. ")") or "") .. "\t" .. ((t and h) and "" or T.climate(x))
    end
    -- on each button, the pages you'd get by pressing it
    if isH then b.counts.t[x.t] = (b.counts.t[x.t] or 0) + 1 end
    if isT then b.counts.h[x.h] = (b.counts.h[x.h] or 0) + 1 end
  end
  b.upgrades = Data.upgrades(t, h)
  if t or h then b.own, b.also = Data.livesAt(d, t, h, maybeYield)
  elseif not b.fewest then b.fewest, b.left = Data.fewest(d, maybeYield) end
end

-- Checklist: selects the i-th species of the list
function act.pickBee(i)
  local c = S.c
  c.sel = math.max(1, math.min(#c.list, i))
  c.name = c.list[c.sel]
  c.pages = c.name and Data.pages(S.data, c.name)
  c.recipes = c.name and Data.recipes(S.data, c.name)
end
-- lists the species again, keeping the same one selected if it's still there
local function relist()
  local c = S.c
  if not S.data then return end
  c.list, c.sampled, c.total = Data.checklist(S.data, c.all, c.sample, c.q)
  local at = 1
  for i, n in ipairs(c.list) do if n == c.name then at = i end end
  act.pickBee(at)
end
function act.filter(k, v) S.c[k] = v; relist() end
function act.showBee(name)
  local c = S.c
  c.all, c.sample, c.q, c.name, S.view = true, nil, "", name, "checklist"
  act.readSpares()
  relist()
end

-- Breeding: the first target whose gene isn't held yet, and its UID
function act.goal()
  for _, t in ipairs(S.data and S.targets or {}) do
    local r = S.data.species[t]
    if r and r.uid and not Data.gene(r) then return t, r.uid end
  end
end
-- The main loop runs the job: not here, inside a click
function act.make()
  local goal, uid = act.goal()
  if goal then S.m.job, S.m.title, S.view = { "route", uid, tostring(S.m.drones), S.m.hand and "hand" or nil }, "Working out the route to " .. goal .. ".", "breed"
  else S.status = #S.targets == 0 and "Pick a target first." or "You have the gene of every target." end
end
-- sampling, from the Checklist: a species held without its gene, or all of those
function act.canSample(name)
  local r = S.data and S.data.species[name]
  return r and r.uid and r.princesses + r.drones > 0 and not Data.gene(r)
end
function act.sample(name)
  if not act.canSample(name) then S.status = "Only a species you hold without its gene can be sampled." return end
  S.m.job, S.m.title, S.view = { S.data.species[name].uid, tostring(S.m.drones), "sample" }, "Looking at your " .. name .. " bees.", "breed"
end
function act.sampleAll() S.m.job, S.m.title, S.view = { "all", tostring(S.m.drones), "sample" }, "Working out what to sample.", "breed" end
function act.carryOn() S.m.job, S.m.title, S.view = {}, "Carrying on with " .. S.m.left .. ".", "breed" end
-- a button that lets a stopped run go on, or shows where to choose
function act.fix(f)
  if f.view then
    act.setView(f.view)
    S.status = 'Pick a species whose princesses may be used up, then press "Use as spare".'
    return
  end
  S.m.job, S.m.title, S.view = f.job, "Going on: " .. f.label .. ".", "breed"
end
-- Species whose princesses beeloop may use up: the spare= line of its settings
local function settings()
  local f, why = io.open(HOME .. "/beeloop.cfg", "r")
  if not f then return nil, nil, why end
  local lines, spare = {}, {}
  for l in f:lines() do
    local v = l:match("^spare=(.*)$")
    if v then for uid in v:gmatch("[^,]+") do spare[#spare + 1] = uid end elseif l ~= "" then lines[#lines + 1] = l end
  end
  f:close()
  return lines, spare
end
function act.readSpares()
  local _, l = settings()
  S.c.spare = {}
  for _, uid in ipairs(l or {}) do S.c.spare[uid] = true end
end
function act.isSpare(name) local r = S.data.species[name]; return r and r.uid and S.c.spare and S.c.spare[r.uid] or false end
function act.toggleSpare(name)
  local uid = S.data.species[name].uid
  if not uid then return end
  local lines, l, why = settings()
  if not lines then
    S.status = tostring(why):find("too many", 1, true) and "can't open beeloop's settings (" .. why .. "): close beeplan with F10 and start it again" or "First close beeplan with F10 and type: beeloop setup"
    return
  end
  local on = true
  for i = #l, 1, -1 do if l[i] == uid then table.remove(l, i); on = false end end
  if on then l[#l + 1] = uid end
  if #l > 0 then lines[#lines + 1] = "spare=" .. table.concat(l, ",") end
  local f = io.open(HOME .. "/beeloop.cfg", "w")
  if not f then S.status = "can't write " .. HOME .. "/beeloop.cfg" return end
  f:write(table.concat(lines, "\n"), "\n"); f:close()
  act.readSpares()
  S.status = on and name .. " may be used as spares, never the last one." .. (S.m.left and " Now press Carry on in Breeding." or "") or name .. " princesses are no longer used as spares."
end
function act.answer(yes) S.m.answer = yes end
function act.ready() S.m.go = true end
function act.stopBreeding() S.m.stop = true end
function act.planBee(name) S.view = "plan"; act.addTarget(name) end

-- works out what the open view shows, if that's not done yet
local function prepare()
  if S.view == "biomes" and not S.b.rows then act.climate(S.b.t, S.b.h) end
  if S.view == "checklist" then act.readSpares(); if not S.c.list then relist() end end
  if S.view == "breed" then S.m.left = Breed.unfinished(HOME) end
end
function act.setView(v)
  if S.m.on then -- its data is put away, to leave the memory to beeloop
    if v ~= "breed" then S.status = "The other views come back once breeding is over, or stopped with Q." end
    return
  end
  S.view, S.status, S.query, S.sug = v, "", "", {}
  prepare()
end

local function draw()
  frame.draw(S, act)
  if not S.err then glasses.update(S) end
end

---------------------------------------------------------------- suggestions
local MAX_SUG = 12
local function suggest()
  S.sug, S.sugSel = {}, 1
  local q = S.query:lower()
  if q == "" or not S.data then return end
  if q:sub(1, 1) == "@" then
    local c, err = Data.parseClimate(q:sub(2))
    S.sug[1] = { name = "@", lookup = true, note = c and ("Enter: %s — %d biomes"):format(T.climateQuery(c), #Data.biomes(c.t, c.h)) or err }
    return
  end
  if q:sub(1, 1) == "?" then
    for i, h in ipairs(Data.whoMakes(S.data, q:sub(2))) do
      if i > MAX_SUG then break end
      S.sug[i] = { name = h.name, note = (h.via and "comb gives " or "makes ") .. table.concat(h.hits, ", ") }
    end
    return
  end
  -- names starting with it first, then names containing it
  local mid = {}
  for _, n in ipairs(S.data.names) do
    local at = n:lower():find(q, 1, true)
    if at then
      local p, dn = Data.held(S.data, n)
      local l = at == 1 and S.sug or mid
      if #l < MAX_SUG then l[#l + 1] = { name = n, note = (p > 0 or dn > 0) and ("held: %d♀ %d drones"):format(p, dn) or nil } end
    end
  end
  for _, r in ipairs(mid) do if #S.sug < MAX_SUG then S.sug[#S.sug + 1] = r end end
end

---------------------------------------------------------------- reading the data files
-- Lets go of everything read before, then reads it again: the computer hasn't the memory for
-- two copies. Nothing else may hold on to S.data or S.plan (a local in the main loop once did,
-- and the planner ran out of memory on its first or second reload).
local function forget()
  S.data, S.plan = nil, nil
  for _, k in ipairs({ "rows", "own", "also", "fewest", "left" }) do S.b[k] = nil end
  S.c.list, S.c.pages = nil, nil
end
local function reload()
  forget()
  S.err = nil
  S.at = Data.stamp(HOME)
  local ok, d, err = pcall(Data.load, HOME, maybeYield)
  if not ok then d, err = nil, "couldn't read the bee files: " .. tostring(d) .. "\nF6 runs beedump again." end
  S.data, S.err = d, err
  replan()
  prepare()
end

-- runs beedump in this program, without its messages
local function runBeedump(modes)
  local path = HOME .. "/beedump.lua"
  local noop = function() end
  local env = setmetatable({ print = noop, io = setmetatable({ stderr = { write = noop } }, { __index = io }) }, { __index = _G })
  local chunk, e = loadfile(path, "t", env)
  if not chunk then return false, "cannot load " .. path .. ": " .. tostring(e) end
  for _, mode in ipairs(modes) do
    local ok, e2 = pcall(chunk, HOME, mode)
    if not ok then return false, "beedump " .. mode .. ": " .. tostring(e2) end
  end
  return true
end

local function rescan(full)
  S.status = full and "full rescan: reading mutations, stock and genes…" or "rescanning stock and genes…"
  draw()
  -- the mutation list arrives from the bee house in one piece, so make room for it
  forget()
  local ok, e = runBeedump(full and { "mutations", "stock", "genes" } or { "stock", "genes" })
  reload()
  S.status = ok and "" or e
end

---------------------------------------------------------------- keys
local KEY = { back = 14, tab = 15, enter = 28, up = 200, down = 208, left = 203, right = 205, pgup = 201, pgdn = 209, delete = 211,
  f5 = 63, f6 = 64, f7 = 65, f8 = 66, f10 = 68 }

-- the key's character, when it types one
local function typed(ch) return ch and ch >= 32 and ch ~= 127 and unicode.char(ch) or nil end

local onKeyIn = {}
function onKeyIn.plan(ch, code)
  if code == KEY.enter then
    if S.sug[S.sugSel] then act.pickSuggestion(S.sugSel)
    elseif S.query ~= "" then S.status = "no bee called " .. S.query; S.query = "" end
  elseif code == KEY.back then
    if S.query ~= "" then S.query = unicode.sub(S.query, 1, -2); suggest() end
  elseif code == KEY.delete then if S.query ~= "" then S.query, S.sug = "", {} elseif #S.targets > 0 then act.removeTarget(#S.targets) end
  elseif code == KEY.up or code == KEY.down then
    local dir = code == KEY.up and -1 or 1
    if #S.sug > 0 then S.sugSel = (S.sugSel - 1 + dir) % #S.sug + 1 else act.select(S.sel + dir) end
  elseif code == KEY.pgdn then S.dscroll = S.dscroll + 10
  elseif code == KEY.pgup then S.dscroll = math.max(0, S.dscroll - 10)
  elseif typed(ch) then
    S.query = S.query .. typed(ch)
    S.status = ""
    suggest()
  end
end

function onKeyIn.biomes(ch, code)
  local by = ({ [KEY.up] = -1, [KEY.down] = 1, [KEY.pgup] = -20, [KEY.pgdn] = 20 })[code]
  if by then S.b.scroll = S.b.scroll + by -- the view keeps it in range
  elseif code == KEY.delete or code == KEY.back then act.climate(nil, nil)
  elseif typed(ch) == "@" then act.setView("plan"); S.query = "@"; suggest() -- another climate search
  elseif typed(ch) then S.status = "Click a temperature and a humidity; type names in Plan or Checklist." end
end

function onKeyIn.checklist(ch, code)
  local c = S.c
  if not c.list then return end
  local by = ({ [KEY.up] = -1, [KEY.down] = 1, [KEY.left] = -checkView.rows, [KEY.right] = checkView.rows,
    [KEY.pgup] = -checkView.per, [KEY.pgdn] = checkView.per })[code]
  if by then act.pickBee(c.sel + by)
  elseif code == KEY.enter then if c.name then act.planBee(c.name) end
  elseif code == KEY.back then if c.q ~= "" then act.filter("q", unicode.sub(c.q, 1, -2)) end
  elseif code == KEY.delete then act.filter("q", "")
  elseif typed(ch) and typed(ch):match("[%w %-()']") then act.filter("q", c.q .. typed(ch)) end -- only what names contain
end

-- Esc can't be used: Minecraft closes the screen with it, and the computer never hears of it
function onKeyIn.breed(ch, code)
  local m = S.m
  local by = ({ [KEY.up] = 1, [KEY.down] = -1, [KEY.pgup] = 20, [KEY.pgdn] = -20 })[code]
  if by then m.scroll = math.max(0, m.scroll + by)
  elseif code == KEY.enter then
    if m.on then if m.phase == "ask" then m.answer = true elseif m.ready then m.go = true end
    elseif m.left then act.carryOn() else act.make() end
  elseif (ch == 113 or ch == 81) and m.on then if m.phase == "ask" then m.answer = false else m.stop = true end end
end

local function onKey(ch, code)
  if S.m.on then -- only what the Breeding view does
    S.status = ""
    if code == KEY.f10 then S.m.stop, S.m.leave = true, true; S.status = "Closing beeplan as soon as the machines are done with the current bee."
    elseif code == KEY.tab then act.setView("plan")
    else onKeyIn.breed(ch, code) end
    return
  end
  if code == KEY.f10 then return "quit" end
  if code == KEY.f7 then act.make() return end
  if code == KEY.f8 and S.view == "checklist" then if S.c.name then act.sample(S.c.name) end return end
  if code == KEY.f5 or code == KEY.f6 then rescan(code == KEY.f6)
  elseif code == KEY.tab then
    if S.view == "plan" and #S.sug > 0 then S.sugSel = S.sugSel % #S.sug + 1 else act.setView(frame.nextView(S.view)) end
  else onKeyIn[S.view](ch, code) end
end

local function onScroll(x, dir)
  if S.view == "plan" then S.dscroll = math.max(0, S.dscroll - dir * 3)
  elseif S.view == "breed" then S.m.scroll = math.max(0, S.m.scroll + dir * 3)
  elseif S.view == "checklist" then if S.c.list then act.pickBee(S.c.sel - dir * checkView.per) end
  elseif x <= biomesView.left then S.b.scroll = S.b.scroll - dir * 3
  else S.b.dscroll = S.b.dscroll - dir * 3 end
end

---------------------------------------------------------------- breeding
local function onChat(user, msg)
  local ok, e = pcall(chat.handle, S, act, user, msg)
  if not ok then S.status = "chat: " .. tostring(e) end
end
-- runs the job in S.m; "quit" if beeplan should close after it
local function breed()
  S.status = ""
  forget()
  Breed.run(HOME, S.m, {
    draw = draw,
    input = function(name, _, a, b, c)
      if name == "key_down" then onKey(a, b)
      elseif name == "touch" then S.status = ""; cv.click(a, b)
      elseif name == "scroll" then onScroll(a or 1, c or 0)
      elseif name == "chat_message" then onChat(a, b) end
    end,
    alert = chat.say,
  })
  glasses.forgetIcons()
  if S.m.leave then return "quit" end
  -- what's held has changed, unless it never started
  if S.m.run and S.m.result ~= "cancelled" and S.m.result ~= "nothing" then rescan(false) else reload() end
end

---------------------------------------------------------------- main loop
local function stamp() return fs.lastModified and fs.lastModified(SELF) or 0 end

local function main()
  cv.blank()
  loadState()
  S.status = "reading bee data…"
  frame.draw(S, act)
  reload()
  S.m.left = Breed.unfinished(HOME)
  S.status = S.m.left and "A run isn't finished (" .. S.m.left .. "): carry on with it in the Breeding view." or ""
  local born = stamp()
  local idle = 0
  draw()
  while true do
    local ev = { event.pull(2) }
    local name = ev[1]
    if name == "key_down" then
      if onKey(ev[3], ev[4]) == "quit" then return "quit" end
      draw()
    elseif name == "touch" then
      cv.click(ev[3], ev[4]); draw()
    elseif name == "scroll" then
      onScroll(ev[3] or 1, ev[5] or 0); draw()
    elseif name == "chat_message" then
      onChat(ev[3], ev[4])
      draw()
    elseif name == "interrupted" then
      return "quit"
    elseif name == nil then
      -- idle: pick up a newer beeplan.lua (after an update), and new data files
      idle = idle + 1
      local now = stamp()
      if now ~= born and now ~= 0 then return "reload" end
      -- after a failed read, try again every 10 seconds: the file may have been half copied
      if Data.stamp(HOME) ~= S.at or (S.err and idle % 5 == 0) then reload(); draw()
      elseif idle % 5 == 0 then draw() end -- header: free memory
    end
    if S.m.job then
      if breed() == "quit" then return "quit" end
      draw()
    end
  end
end

local ok, res = xpcall(main, debug.traceback)
if not ok then
  -- show the error and wait for a fixed beeplan.lua (it reloads by itself) or a key press
  S = { targets = {}, query = "", sug = {}, status = "", m = { log = {} },
    err = "beeplan crashed:\n" .. tostring(res) .. "\n\nSave a fixed beeplan.lua (it reloads by itself) or press any key to quit." }
  pcall(frame.draw, S, act)
  local born = stamp()
  while true do
    local e = event.pull(2)
    if e == "key_down" or e == "interrupted" then res = "quit"; break end
    if stamp() ~= born then res = "reload"; break end
  end
end
glasses.clear()
cv.close()
return res
