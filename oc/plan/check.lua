-- check.lua -- beecheck: proves, one step at a time, that the computer can run the bee machines.
-- Bundled into oc/beecheck.lua by tools/bundle.mjs.
--   beecheck                 looks at the setup; moves nothing
--   beecheck fetch <bee>     takes one exact bee out of the ME system and puts it back
--   beecheck run <bee>       fetches a princess (or queen), imprints her, runs her in the apiary
-- Every step that moves something asks first. What it prints also goes to beecheck.log.
local M = require("machines")

local args = { ... }
local mode = table.remove(args, 1) or "look"
local species = table.concat(args, " ")

local DRONE, PRINCESS, QUEEN, LABWARE, IMP, API = M.DRONE, M.PRINCESS, M.QUEEN, M.LABWARE, M.IMP, M.API
local say, stop, ask, wait, genome, inME, stock, fetch, store = M.say, M.stop, M.ask, M.wait, M.genome, M.inME, M.stock, M.fetch, M.store
local tp, side
M.log("beecheck.log")

local function pick(names, what)
  for _, name in ipairs(names) do
    for _, st in ipairs(inME(name)) do
      if tostring(st.label):lower():find(species:lower(), 1, true) == 1 and st.tag then return st end
    end
  end
  stop("no " .. what .. " starting with \"" .. species .. "\" in the ME system")
end
local function describe(st)
  local _, t = genome(st)
  if not t then return "its genes can't be read" end
  return (t.NA == 0 or t.NA == false) and "ignoble: 40% chance the Imprinter kills her" or "pristine: 20% chance the Imprinter kills her"
end

---------------------------------------------------------------- the checks
local function checkFetch()
  local st = pick({ PRINCESS, DRONE, QUEEN }, "bee")
  say("Picked 1 of " .. (st.size or 1) .. " " .. tostring(st.label))
  ask("Stock it in the ME Interface, then let it go back?")
  stock(st)
  M.clearConfig()
  local gone = wait(15, function()
    for s = 1, tp.getInventorySize(side.interface) do if M.same(tp.getStackInSlot(side.interface, s), st) then return false end end
    return true
  end)
  if not gone then stop("it's still in the interface") end
  say("  it went back into the ME system")
  say("PASSED: one exact bee can be fetched.")
end

local function checkRun()
  local bee = pick({ PRINCESS, QUEEN }, "princess or queen")
  local drone = bee.name == PRINCESS and pick({ DRONE }, "drone") or nil
  local labware = inME(LABWARE)[1]
  say("Bee: " .. tostring(bee.label) .. ", " .. describe(bee))
  if drone then say("Drone: " .. tostring(drone.label)) end
  ask("Imprint this bee? She may die.")

  fetch(M.template, side.imprinter, IMP.template, "template")
  fetch(labware, side.imprinter, IMP.labware, "labware")
  fetch(bee, side.imprinter, IMP.bee, "bee")
  local function slot(s) return tp.getStackInSlot(side.imprinter, s) end
  if not wait(60, function() return not slot(IMP.bee) end) then stop("the Imprinter hasn't started after 60 s: is it powered?") end
  say("  the Imprinter has started")
  local out = wait(900, function() return slot(IMP.out) end, "imprinting")
  if not out then stop("the Imprinter hasn't finished after 15 minutes: is it getting enough power?") end
  if store(side.imprinter, IMP.template) > 0 then say("  template is back in the ME system") end
  if out.name ~= bee.name then
    store(side.imprinter, IMP.out)
    say("The bee died: out came " .. tostring(out.label) .. ". Every move worked; run it again with another bee.")
    return
  end
  local g, wrong = genome(out) or {}, {}
  for _, w in ipairs(M.WANT) do
    local c = g[w[1]]
    if not (c and w[3](c[1]) and w[3](c[2])) then wrong[#wrong + 1] = w[2] end
  end
  if #wrong > 0 then stop("imprinted, but these genes are wrong: " .. table.concat(wrong, ", ")) end
  say("PASSED: she survived, with every utility gene in both copies.")

  ask("Run her in the apiary?")
  if drone then fetch(drone, side.apiary, API.drone, "drone") end
  if (tp.transferItem(side.imprinter, side.apiary, 1, IMP.out, API.queen) or 0) < 1 then
    stop("the apiary didn't accept her: is the transposer on its main (front) face?")
  end
  local function apiary(s) return tp.getStackInSlot(side.apiary, s) end
  if not wait(60, function() return not apiary(API.queen) end) then
    stop("she hasn't started after 60 s. Hover over the apiary's warning icon: power, flowers, sky or climate")
  end
  say("  the apiary has started; a life takes about 7 minutes without speed upgrades")
  local done = wait(1500, function()
    for s = API.out1, API.out2 do local st = apiary(s); if st and st.name == DRONE then return true end end
  end, "working")
  if not done then stop("no drones after 25 minutes: look for a warning in the apiary") end
  os.sleep(3) -- the rest of the outputs
  local princess = false
  for s = API.out1, API.out2 do
    local st = apiary(s)
    if st then
      if st.name == PRINCESS then princess = true end
      say("  out: " .. (st.size or 1) .. "x " .. tostring(st.label))
      store(side.apiary, s)
    end
  end
  say("PASSED: she lived and left drones" .. (princess and " and a princess" or ", but no princess") .. ". They're in the ME system.")
end

---------------------------------------------------------------- run
local ok, e = xpcall(function()
  if mode ~= "look" and mode ~= "fetch" and mode ~= "run" or (mode ~= "look" and species == "") then
    stop("usage: beecheck   or   beecheck fetch <bee>   or   beecheck run <bee>")
  end
  local bad = M.look()
  tp, side = M.tp, M.side
  if mode == "look" then
    say(bad == 0 and "Ready for beeplan and beeloop. (To test moving one bee there and back: beecheck fetch <bee>)" or bad .. " to fix before a run.")
  elseif mode == "fetch" then
    if not (M.me and M.db and tp and side.interface) then stop("fix the interface, database and transposer first") end
    checkFetch()
  else
    if bad > 0 then stop(bad .. " to fix first") end
    checkRun()
  end
end, function(x) return type(x) == "table" and x or { why = debug.traceback(tostring(x)) } end)
M.clearConfig()
if not ok then
  say("STOPPED: " .. tostring(e.why))
  if mode == "run" then say("Look in the Imprinter and the apiary for anything left inside.") end
end
M.closeLog()
for _, n in ipairs({ "inflate", "nbt", "machines" }) do package.loaded[n], package.preload[n] = nil, nil end
