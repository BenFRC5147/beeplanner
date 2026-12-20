-- chat.lua -- "!bee" commands in game chat (Computronics chat box), from players wearing the
-- linked glasses, or anyone when there are no glasses to check against. Answers go out through
-- the chat box when the computer has one, else privately through the linked glasses.
local component = require("component")
local unicode = require("unicode")
local Data = require("plan.data")
local T = require("plan.text")

local function players()
  if not component.isAvailable("glasses") then return nil end
  local ok, names = pcall(component.glasses.getBindPlayers)
  return ok and names and tostring(names) or nil
end

local function say(text)
  if unicode.len(text) > 200 then text = unicode.sub(text, 1, 199) .. "…" end
  if component.isAvailable("chat_box") then
    local cb = component.chat_box
    pcall(cb.setName, "beeplan")
    if pcall(cb.say, text) then return end
  end
  for name in (players() or ""):gmatch("[^,%s]+") do
    pcall(component.glasses.sendMessageTo, name, "[beeplan] " .. text)
  end
end

local function allowed(user)
  local names = players()
  if not names then return true end
  for name in names:gmatch("[^,%s]+") do if name == user then return true end end
  return false
end

-- while beeloop runs, the planner's data is put away: only how it goes, and stopping
local function onBreeding(m, act, a)
  if a == "stop" then
    act.stopBreeding()
    say("Stopping as soon as the machines are done with this bee.")
  elseif a == "" or a == "now" then say(T.breeding(m))
  else say("Breeding is under way. !bee: how it's going · !bee stop") end
end

-- act: the planner's actions (main.lua): addTarget, clearTargets, select
local function onChat(S, act, user, msg)
  local arg = type(msg) == "string" and msg:match("^!bee%s*(.-)%s*$")
  if not arg or not allowed(user) then return end
  local p = S.plan
  local a = arg:lower()
  if S.m.on then return onBreeding(S.m, act, a) end
  if a == "help" then
    say("!bee: current step · !bee next / back · !bee <bee>: add a target · !bee clear · !bee route · !bee climate 95F 90%")
  elseif a == "" or a == "now" then
    say(p and T.step(p, S.sel) or (#S.targets == 0 and "No target yet: !bee <bee name>" or "Nothing to breed: you hold every target."))
  elseif a == "next" or a == "back" then
    if p and #p.steps > 0 then
      act.select(S.sel + (a == "next" and 1 or -1))
      say(T.step(p, S.sel))
    end
  elseif a:match("^climate%s") or a:match("^@") then
    local q, err = Data.parseClimate((a:gsub("^climate%s+", ""):gsub("^@", "")))
    if not q then say(err) return end
    local pages = {}
    for _, b in ipairs(Data.biomes(q.t, q.h)) do pages[#pages + 1] = "p" .. b.pg .. " " .. b.n end
    say(T.climateQuery(q) .. ": " .. (#pages > 0 and table.concat(pages, ", ") or "no biome in the book"))
  elseif a == "clear" then
    act.clearTargets()
    say("Targets cleared.")
  elseif a == "route" then
    if p and #p.steps > 0 then
      local t = {}
      for _, m in ipairs(p.steps) do t[#t + 1] = m.multiply and ("×" .. m.r) or m.r end
      say(("Route to %s: %s"):format(table.concat(S.targets, ", "), table.concat(t, " → ")))
    else say("No route.") end
  else
    local n = Data.find(S.data, arg)
    if not n then say("No bee called \"" .. arg .. "\" (or more than one starts with it).") return end
    act.addTarget(n)
    p = S.plan
    if p and #p.steps > 0 then say(("%s: %d steps. %s"):format(n, #p.steps, T.step(p, 1)))
    else say(n .. ": nothing to breed, you already hold it.") end
  end
end

return { handle = onChat, say = say }
