-- breed.lua -- runs beeloop.lua inside beeplan, for the Breeding view. beeloop stays a program of its own: it
-- does all the breeding, and here it only gets a screen, buttons and alerts instead of the command line.
--   S.m is what the view draws:
--     job       what to run next: beeloop's words, such as { "route", uid, "20" }; main.lua runs it
--     on, phase running, and "checking", "ask", "breeding", "stopping" or "over"
--     title, run, held, steps, craft, need, ready     what beeloop last told (see `host` in loop.lua)
--     log, scroll                               its messages
--     result, text                              how it ended
--     fixes     what would let it go on: { label, job } or { label, view }, as buttons
local computer = require("computer")
local event = require("event")

local KEEP = 150 -- log lines
local Breed = {}

-- checks on the setup are only worth showing when something is wrong
local function noise(s) return s:find("^%[ok%]") or s:find("^       transposer ") or s:find("^         side ") end

local function add(m, s)
  for l in (s .. "\n"):gmatch("(.-)\n") do
    if not noise(l) then
      -- "  mutating (60 s)" takes the place of "  mutating (30 s)"
      local what = l:match("^  ([%a ]+) %(%d+ s%)$")
      local last = m.log[#m.log]
      if what and last and last:match("^  ([%a ]+) %(%d+ s%)$") == what then m.log[#m.log] = l
      elseif l ~= "" or last and last ~= "" then m.log[#m.log + 1] = l end
      if #m.log > KEEP then table.remove(m.log, 1) end
    end
  end
  m.dirty = true
end

-- an unfinished run, from beeloop.state: its name, or nil
function Breed.unfinished(home)
  local f = io.open(home .. "/beeloop.state", "r")
  if not f then return nil end
  local t = {}
  for l in f:lines() do local k, v = l:match("^([^=]+)=(.*)$"); if k then t[k] = v end end
  f:close()
  return t.all == "yes" and "sampling every species" or t.route == "yes" and t.goalName or t.name
end

-- ui: draw(), input(event...) for keys, clicks and chat, alert(text) for the glasses and chat
function Breed.run(home, m, ui)
  local args = m.job
  m.job, m.on, m.phase, m.log, m.scroll = nil, true, "checking", {}, 0
  for _, k in ipairs({ "run", "held", "steps", "craft", "robot", "need", "ready", "go", "result", "text", "fixes", "answer", "stop", "leave" }) do m[k] = nil end

  local drawn = computer.uptime()
  -- a fault in the screen must not stop the breeding halfway through a bee
  local function draw()
    m.dirty = false
    drawn = computer.uptime()
    local ok, e = pcall(ui.draw)
    if not ok then m.fault = tostring(e) end
  end
  local host = {}
  function host.event(...)
    local name = (...)
    if name == "interrupted" then m.stop = true
    elseif name == "key_down" or name == "touch" or name == "scroll" or name == "chat_message" then
      local ok, e = pcall(ui.input, ...)
      if not ok then m.fault = tostring(e) end
      m.dirty = true
    end
    if m.stop and m.phase == "breeding" then m.phase = "stopping"; m.dirty = true end
    if m.dirty or computer.uptime() - drawn > 10 then draw() end
    local go = m.go
    m.go = nil
    return m.stop and m.phase ~= "ask", go
  end
  function host.ask()
    if m.stop then return false end
    m.phase = "ask"
    if #args == 0 or args.carry then m.answer = true end -- "Carry on" was the answer
    draw()
    while m.answer == nil and not m.stop do host.event(event.pull(2)) end
    local yes = m.answer and not m.stop
    m.phase = "breeding"
    draw()
    return yes
  end
  function host.tell(t)
    for k, v in pairs(t) do m[k] = v end
    if t.need == false then m.need = nil end
    if t.need or t.alert then pcall(ui.alert, t.need or t.alert) end
    m.alert = nil
    m.dirty = true
  end
  draw()

  local path = home .. "/beeloop.lua"
  local e
  local f = io.open(path, "r")
  if not f then e = "There's no " .. path .. ": copy beeloop.lua there, it does the breeding."
  else
    local first = f:read("*l") or ""
    f:close()
    if not first:find("For beeplan: 4", 1, true) then e = path .. " is too old for this beeplan: copy the new beeloop.lua too, or run beeupdate." end
  end
  if not e then
    -- both programs have modules of these names
    local names, loaded, preload = { "json", "inflate", "nbt", "machines" }, {}, {}
    for _, n in ipairs(names) do loaded[n], preload[n] = package.loaded[n], package.preload[n] end
    local env = { BEEPLAN_HOST = host, print = function(s) add(m, tostring(s)) end }
    env.os = setmetatable({ getenv = function(k) if k == "HOME" then return home end return os.getenv and os.getenv(k) end }, { __index = os })
    local chunk, why = loadfile(path, "t", setmetatable(env, { __index = _G }))
    if not chunk then e = "beeloop.lua doesn't load: " .. tostring(why)
    else
      local ok, why2 = pcall(chunk, table.unpack(args))
      if not ok then e = "beeloop crashed: " .. tostring(why2) end
    end
    for _, n in ipairs(names) do package.loaded[n], package.preload[n] = loaded[n], preload[n] end
  end
  if e then add(m, e); m.result, m.text = "error", e end
  if not m.result then -- it ended before there was anything to do, and said why
    m.result, m.text = "nothing", m.log[#m.log] or "Nothing to do."
  end
  m.text = tostring(m.text):gsub("^%s+", "")
  m.on, m.phase, m.need, m.ready, m.dirty = false, "over", nil, nil, nil
  if m.run then -- numbers and names only, so nothing of beeloop stays in memory
    local r = {}
    for k, v in pairs(m.run) do r[k] = v end
    m.run = r
  end
  if m.result ~= "cancelled" and m.result ~= "nothing" then pcall(ui.alert, (m.result == "done" and "" or "Breeding stopped. ") .. m.text) end
end

return Breed
