-- The Breeding view: the bundled beeplan.lua running the bundled beeloop.lua, with a scripted player, on
-- run_beeloop.lua's simulated machines (and its SAFETY checks).
-- usage: lua tests/lua/run_breed.lua <outDir>
local outDir = assert(arg[1], "usage: run_breed.lua <outDir>")
if outDir:sub(1, 1) ~= "/" then outDir = os.getenv("PWD") .. "/" .. outDir end
local f = assert(io.open("tests/lua/run_beeloop.lua")); local src = f:read("*a"); f:close()
src = src:sub(1, assert(src:find("local function stock(over", 1, true)) - 1) .. [[
return { world = world, play = play, bee = bee, empty = empty, P = P, D = D, Q = Q, UTILITY = UTILITY, KINDS = KINDS, NAMES = NAMES, pure = pure, put = put, check = check, count = function() return checks, fails end }]]
local sim = assert(load(src, "=run_beeloop"))()
local check = sim.check
local realOpen = io.open
local function write(name, s) local h = assert(realOpen(outDir .. "/" .. name, "wb")); h:write(s); h:close() end
local function read(name) local h = realOpen(outDir .. "/" .. name, "rb"); if not h then return nil end local s = h:read("*a"); h:close(); return s end

local AM = "gregtech.bee.speciesAmericium"
local ALL = { "Aa", "Bb", "Cc", "Dd", "Ee", "Goal", "Far", "Wild" }
for _, n in ipairs(ALL) do
  local t = { [0] = "r." .. n }
  for c, a in pairs(sim.UTILITY) do t[c] = a end
  if n == "Ee" then t[13] = "forestry.effectIgnition" end
  sim.KINDS["r." .. n], sim.NAMES["r." .. n] = sim.pure(t), n
end
local CROSS = { { "Aa", "Bb", "Cc" }, { "Cc", "Dd", "Ee" }, { "Ee", "Bb", "Goal" }, { "Goal", "Wild", "Far" } }
local t = { [0] = AM }; for c, a in pairs(sim.UTILITY) do t[c] = a end
sim.KINDS[AM], sim.NAMES[AM] = sim.pure(t), "Americium"
local function newWorld(o)
  local K, B = sim.KINDS, sim.bee
  o = o or {}
  o.crosses, o.labware, o.blanks = {}, 3000, 3000
  for i, x in ipairs(CROSS) do o.crosses[i] = { "r." .. x[1], "r." .. x[2], "r." .. x[3] } end
  o.bees = { B(sim.P, "Aa", { g = K["r.Aa"] }, 12), B(sim.D, "Aa", { g = K["r.Aa"] }, 4), B(sim.D, "Bb", { g = K["r.Bb"] }, 12), B(sim.D, "Dd", { g = K["r.Dd"] }, 12) }
  o.cfg = "forestry.flowersVanilla=yes\nsky=yes\nspare=r.Aa\n"
  o.crosses[#o.crosses + 1] = { "r.Aa", "r.Dd", AM }
  os.execute('rm -rf "' .. outDir .. '" && mkdir -p "' .. outDir .. '"')
  local w = sim.world(o)
  local m, s = {}, {}
  for i, x in ipairs(CROSS) do m[i] = ('{"a":"%s","aId":"r.%s","b":"%s","bId":"r.%s","result":"%s","resultId":"r.%s","chance":5,"conditions":[]}'):format(x[1], x[1], x[2], x[2], x[3], x[3]) end
  for i, n in ipairs(ALL) do s[i] = ('{"uid":"r.%s","name":"%s","temperature":"Normal","humidity":"Normal"}'):format(n, n) end
  m[#m + 1] = ('{"a":"Aa","aId":"r.Aa","b":"Dd","bId":"r.Dd","result":"Americium","resultId":"%s","chance":5,"conditions":["Requires Block of Americium as a foundation."]}'):format(AM)
  s[#s + 1] = ('{"uid":"%s","name":"Americium","temperature":"Normal","humidity":"Normal"}'):format(AM)
  write("bee_mutations.json", '{"version":1,"mutations":[' .. table.concat(m, ",") .. '],"species":[' .. table.concat(s, ",") .. "]}")
  write("bee_stock.json", '{"version":1,"bees":[]}'); write("bee_genes.json", '{"version":1,"items":[]}')
  write("beeloop.cfg", o.cfg)
  for _, n in ipairs({ "beeplan.lua", "beeloop.lua", "beedump.lua" }) do local h = assert(realOpen("oc/" .. n, "rb")); write(n, h:read("*a")); h:close() end
  w.files = setmetatable({}, { __index = function(_, n) return read(n) end })
  return w
end

-- steps: { text to wait for on the screen, what to do: "click:<button>", "key:<code>", "type:<letters>", "chat:<message>", "crash" or a function }
os.execute('rm -rf "' .. outDir .. '-screens" && mkdir -p "' .. outDir .. '-screens"')
local shots
local function run(w, steps, o)
  o = o or {}
  local rig, why, scr
  local t0 = os.clock()
  shots = {}
  sim.play(w, {}, { crafter = not o.lazy, within = function(comps, advance, out)
    rig = dofile("tests/mock/rig.lua")(outDir, { W = o.W, H = o.H })
    for k, c in pairs(comps) do rig.comps[k] = c end
    comps.me_interface.address = "me"
    package.loaded.computer.uptime = function() return w.clock end
    os.sleep = function(t) advance(t or 0) end
    local at, idle, queue, over = 1, 0, {}, false
    package.loaded.event.pull = function(t)
      if queue[1] then return table.unpack(table.remove(queue, 1)) end
      if why then error("STUCK", 0) end
      scr = rig.screen()
      local st = steps[at]
      if not st then if not over then over = true; return "interrupted" end advance(t or 0.5) return nil end
      local want = scr:match("Craft the (%a+) sample into")
      if want then out[#out + 1] = "Craft the " .. want .. " sample into" end
      if scr:find(st[1], 1, true) and not (st.unless and scr:find(st.unless, 1, true)) then
        at, idle = at + 1, 0
        shots[#shots + 1] = scr
        if st.name then local h = realOpen(outDir .. "-screens/" .. st.name .. ".txt", "w"); h:write(scr, "\n"); h:close() end
        local a = st[2]
        if type(a) == "function" then a(rig) return nil end
        local kind, v = a:match("^(%a+):?(.*)$")
        if kind == "crash" then error("CRASH", 0) end
        if kind == "key" then return "key_down", "kbd", 0, tonumber(v) end
        if kind == "chat" then return "chat_message", "c", "Tester", v end
        if kind == "type" then for c in v:gmatch(".") do queue[#queue + 1] = { "key_down", "kbd", c:byte(), 0 } end queue[#queue + 1] = { "key_down", "kbd", 13, 28 } return nil end
        if kind == "click" then
          local y = 0
          for l in (scr .. "\n"):gmatch("(.-)\n") do
            y = y + 1
            local i = l:find(v, 1, true)
            if i then return "touch", "screen", package.loaded.unicode.len(l:sub(1, i)), y end
          end
          check(false, "no button " .. v .. "\n" .. scr)
        end
        return nil
      end
      idle = idle + math.max(0.5, t or 0)
      if idle > 60000 then why = "waited in vain for: " .. st[1] .. "\n" .. scr; error("STUCK", 0) end
      advance(t or 0)
    end
    local real = getmetatable("").__index and loadfile
    rig.ok, rig.e = pcall(function() return assert(real(outDir .. "/beeplan.lua"))(outDir) end)
    rig.left = #steps - at + 1
    return ""
  end })
  if arg[2] then print(("%.1f s, clock %s, %s"):format(os.clock() - t0, w.clock, steps[#steps][1])) end
  check(not why, tostring(why))
  check(rig.ok or rig.e == "CRASH" or why, "beeplan ran: " .. tostring(rig.e))
  if rig.e ~= "CRASH" and not why then check(rig.left == 0, rig.left .. " steps of the script left; screen:\n" .. tostring(scr)) end
  if why then return rig end
  check(not (scr or ""):find("crashed", 1, true), "no crash:\n" .. tostring(scr))
  rig.chatText = table.concat(rig.chat, "\n"); rig.hudText = table.concat(rig.hud, "\n")
  return rig
end
local function has(t, s, what) check((t or ""):find(s, 1, true), what .. " shows: " .. s .. "\n" .. tostring(t)) end
math.randomseed(7)

local F5, F7, F10, ESC, TAB, ENTER = 63, 65, 68, 1, 15, 28
local pick = { { "Pick a target", "key:" .. F5, unless = "rescanning" }, { "3 held", "type:goal" }, { "Make Goal", "click:Make Goal", name = "plan" } }
local function script(...) local t = {}; for _, s in ipairs(pick) do t[#t + 1] = s end for _, s in ipairs({ ... }) do t[#t + 1] = s end return t end

for _, size in ipairs({ { 160, 50 }, { 80, 25 } }) do
  local o = { W = size[1], H = size[2] }
  local tag = size[1] .. ""
  -- a whole route, started with the button; the player crafts the templates when asked
  local w = newWorld({ degrade = 0 })
  local rig = run(w, script(
    { "READY TO START", "key:" .. TAB, name = "ask" .. tag },
    { "The other views come back", "click:Start" },
    { "BREEDING", "chat:!bee", name = "run" .. tag },
    { "WAITING FOR YOU", "chat:!bee", name = "wait" .. tag },
    { "FINISHED", function() end, name = "done" .. tag },
    { "FINISHED", "click: Plan " },
    { "gene", function() end }), o)
  has(table.concat(shots, "\n"), "make Cc: Aa princess + Bb drone", "the route"); has(table.concat(shots, "\n"), "Route finished: the Goal gene is held", "the end")
  has(rig.chatText, "Craft the Cc sample into", "chat " .. tag); has(rig.chatText, "Route finished", "chat " .. tag); has(rig.chatText, "on the way to Goal", "chat " .. tag)
  has(rig.hudText, "waiting for you", "glasses"); has(rig.hudText, "breeding", "glasses")
  check(sim.empty(w) and not read("beeloop.state"), "route: machines empty, state gone"); check(w.muts == 3, "three Mutatron runs: " .. w.muts)
  check(not shots[#shots]:find("Make Goal", 1, true), "nothing left to make")
  -- Cancel moves nothing, and another number can be picked
  w = newWorld()
  run(w, script({ "READY TO START", "click:Cancel" }, { "NOT STARTED", "click: 32 " }, { "NOT STARTED", "click:Make Goal", name = "cancelled" .. tag }, { "bred to 32 drones", "key:" .. ESC }, { "NOT STARTED", "key:" .. F10 }), o)
  check(w.muts == 0 and w.imprints == 0 and not read("beeloop.state"), "cancelled: nothing happened")
  -- Stop, then carry on
  w = newWorld({ degrade = 0 })
  run(w, script({ "READY TO START", "key:" .. ENTER }, { "Life 2", "click:Stop after" }, { "Carry on with Goal", "click:Carry on with", name = "stopped" .. tag }, { "FINISHED", "key:" .. F10 }), o)
  check(sim.empty(w), "stopped and carried on: empty"); has(table.concat(shots, "\n"), "STOPPED", "stop")
end
-- no way there, a missing or old beeloop.lua, a missing machine, no setup
local w = newWorld()
run(w, { { "Pick a target", "key:" .. F5 }, { "3 held", "type:far" }, { "Make Far", "key:" .. F7 }, { "NOTHING DONE", "key:" .. F10, name = "noroute" } }); has(shots[4], "Missing: Wild", "no route")
w = newWorld(); run(w, script({ "READY", "key:" .. ESC }, { "NOT STARTED", function() os.remove(outDir .. "/beeloop.lua") end }, { "NOT STARTED", "click:Make Goal" }, { "copy beeloop.lua there", function() write("beeloop.lua", "-- old\nprint('x')\n") end }, { "copy beeloop.lua there", "click:Make Goal" }, { "is too old", "key:" .. F10 }))
w = newWorld({ noSampler = true }); run(w, script({ "NEEDS A LOOK", "key:" .. F10, name = "fix" })); has(shots[4], "[FIX]", "a missing machine")
w = newWorld(); os.remove(outDir .. "/beeloop.cfg"); run(w, script({ "type beeloop setup once", "key:" .. F10 }))
-- sampling from the Checklist: one bee, then all that are missing
for _, size in ipairs({ { 160, 50 }, { 80, 25 } }) do
  local o = { W = size[1], H = size[2] }
  w = newWorld()
  run(w, { { "Pick a target", "key:" .. F5 }, { "3 held", "click:Checklist" }, { "0 of 3 species", "key:208", name = "checklist" .. size[1] }, { "Bb: 0 princesses", "click:" .. (size[1] > 100 and "Sample Bb" or "Sample it") },
    { "READY TO START", "key:" .. ESC, name = "sampleone" .. size[1] }, { "NOT STARTED", "click:Checklist" }, { "Bb: 0 princesses", "key:200" }, { "Aa: 12 princesses", "key:66" }, { "READY TO START", "click:Start" },
    { "Aa species sample is held", "click:Checklist" }, { "1 of 3 species", "key:66" }, { "Only a species you hold", "click:Sample every missing one" },
    { "READY TO START", "click:Start", name = "sampleall" .. size[1] }, { "FINISHED", "click:Checklist", name = "sampled" .. size[1] }, { "of 3 species", "key:" .. F10 } }, o)
  has(table.concat(shots, "\n"), "species to sample: Bb 12, Dd 12", "sample all"); check(sim.empty(w) and w.muts == 0, "sampling: machines empty")
end
-- stopped while sampling all, then beeplan is started again
w = newWorld(); run(w, { { "Pick a target", "key:" .. F5 }, { "3 held", "click:Checklist" }, { "0 of 3 species", "click:Sample every missing one" }, { "READY", "key:" .. ENTER }, { "Sample 2", "key:" .. F10 } })
run(w, { { "A run isn't finished (sampling every species)", "click:Breeding" }, { "Carry on with sampling every species", "click:Carry on with" }, { "FINISHED", "key:" .. F10 } }); check(sim.empty(w), "sampling carried on: empty")
-- a bee that needs a block under the Mutatron
w = newWorld({ degrade = 0, refuses = 1e9 }); local rigB = run(w, { { "Pick a target", "key:" .. F5 }, { "3 held", "type:amer" }, { "Make Americium", "click:Make Americium" }, { "READY", "click:Start" },
  { "Put that block directly under the Mutatron.", function() w.o.refuses = nil end, name = "block" }, { "It's ready", "click:It's ready" }, { "FINISHED", "key:" .. F10 } })
check(w.muts >= 1 and sim.empty(w), "block: made"); has(rigB.chatText, "directly under the Mutatron", "block, chat")
-- F10 closes beeplan after the bee, and chat can stop it
w = newWorld({ degrade = 0 }); local rig = run(w, script({ "READY", "key:" .. ENTER }, { "Life 1", "key:" .. F10 })); check(sim.empty(w), "F10: empty"); check(read("beeloop.state"), "F10: can carry on")
w = newWorld({ degrade = 0 }); rig = run(w, script({ "READY", "key:" .. ENTER }, { "Life 1", "chat:!bee stop" }, { "Carry on with Goal", "key:" .. F10 })); has(rig.chatText, "Stopping as soon as", "chat stop")
-- the computer restarts at many moments; beeplan is started again and carries on
local won = 0
for i = 1, 24 do
  w = newWorld({ degrade = 0 })
  local stopAt = i * 55
  run(w, script({ "READY", "key:" .. ENTER }, { "BREEDING", function()
    local pull = package.loaded.event.pull
    package.loaded.event.pull = function(t) if w.clock > stopAt then error("CRASH", 0) end return pull(t) end
  end }, { "FINISHED", "key:" .. F10 }))
  if read("beeloop.state") then
    run(w, { { "carry on with it in the Breeding view", "click:Breeding" }, { "Carry on with Goal", "click:Carry on with" }, { "FINISHED", "key:" .. F10 } })
  end
  if not read("beeloop.state") and sim.empty(w) then won = won + 1 end
end
check(won >= 22, "restarted runs get there: " .. won .. " of 24")

local checks, fails = sim.count()
print(("%s: breeding view %d checks, %d failed"):format(_VERSION, checks, fails))
if fails > 0 then os.exit(1) end
