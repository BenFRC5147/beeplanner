-- loop.lua -- beeloop: breeds one species in the Industrial Apiary until enough drones are held.
-- Bundled into oc/beeloop.lua by tools/bundle.mjs.
--   beeloop <bee> <drones>   options: lose=1 keep=1 risk dry
--   beeloop <bee> <drones> sample   then samples drones until the species gene is held, breeding more as needed
--   beeloop all <drones> sample     does that for every species held without a species sample
--   beeloop make <bee> <drones>     makes a new species in the Mutatron, breeds it and samples it
--   beeloop route <bee> <drones>    makes every species on the way to one, step by step
--   beeloop restore <bee> <drones>  brings a lost species back: its template is imprinted on a spare princess
--   beeloop spare <bee>, <bee>      which species' princesses may be used for that (none to clear)
--   beeloop template <bee>, <bee>   the robot crafts their species templates (all: every sample without one)
--   ... hand                 a pair that can give several bees is made ready for you to cross in an apiary; nohand turns it off
--   beeloop                  carries on an unfinished run
--   beeloop setup            asks again about the sky and the flowers
--
-- Everything is put back in the ME system between steps and each step is chosen from what the ME
-- system holds, so after a restart it only has to empty the machines and choose again.
--
-- A bee in the apiary's queen slot can't be taken out by the computer, so she is judged first
-- (`needs`): both her effect genes must be harmless, and she must suit the apiary. If not, she is imprinted.
local computer = require("computer")
local event = require("event")
local J = require("json")
local N = require("nbt")
local M = require("machines")
local stop, wait, genome = M.stop, M.wait, M.genome
-- \1 marks where a message starts to say what the player could do about it: see `bare`
local function plain(s) return (tostring(s):gsub("\1", "")) end
local function bare(s) s = tostring(s):gsub("%s*\1.*$", ""); return s:find("%.$") and s or s .. "." end
local function say(s) M.say(plain(s)) end
local IMP, API, SAM, MUT = M.IMP, M.API, M.SAM, M.MUT
pcall(function() -- the last run's log is kept, for when it stopped and a new one was started
  if not M.exists("beeloop.log") then return end
  os.remove(M.home .. "/beeloop.old.log"); os.rename(M.home .. "/beeloop.log", M.home .. "/beeloop.old.log")
end)
M.log("beeloop.log")
M.quiet = true -- each move goes to the log only

-- Set when beeplan runs this program (see plan/breed.lua):
--   event(...)  gets every event; true once the player wants to stop, and true if they said it's ready
--   ask()       shows what's planned and waits; true to start
--   tell(t)     how it's going: run (the table itself), held, steps and craft (names), need (what the
--               player must do), ready (a button can say it's done), result and text
local host = BEEPLAN_HOST
local function tell(t)
  if not host then return end
  if t.text then t.text = plain(t.text) end
  host.tell(t)
end
local CARRY = host and "Nothing is lost: press Carry on to go on from here." or "To carry on: beeloop"
local ON = host and "press Carry on" or "type beeloop to carry on"
local STOPS = host and "" or " Q stops."
-- What would let a stopped run go on: an option on the command line, a button in beeplan. Said only for the limits that
-- count: a route starts them again at every step, and sampling every species goes on with the next one.
local saved = false -- is there a run to carry on with?
local ending = false -- it is about to end well, so what is offered needs a new run
local typed = { ... } -- the command
local fixes = {} -- { label, word } for beeplan's buttons, or { label, view }
local function offer(label, word, view)
  for _, x in ipairs(fixes) do if x.word == word and x.view == view then return x.label end end
  fixes[#fixes + 1] = { label = label, word = word, view = view }
  return label
end
local function allow(label, word)
  if host then return 'press "' .. offer(label, word) .. '"' end
  return saved and not ending and "type: beeloop " .. word or "add " .. word .. " to the command"
end
local function chooseSpares(more)
  if host then return 'press "' .. offer("Choose spares", nil, "checklist") .. '"' end
  return more and "type the whole list, for example: beeloop spare ocean, forest" or "type, for example: beeloop spare ocean"
end
local function an(s) return (s:find("^[AEIOUaeiou]") and "an " or "a ") .. s end
-- fn(), without what it offers
local function quietly(fn, ...) local was = fixes; fixes = {}; local a, b, c = fn(...); fixes = was; return a, b, c end
local function ask()
  if not host then return M.ask("Start? While it runs, Q stops it after the current bee.") end
  if not host.ask() then error({ why = "Cancelled.", calm = true }, 0) end
end

---------------------------------------------------------------- stopping
local quit = false
local ready = false -- the player says that what it waits for is there
function M.sleep(t)
  local till = computer.uptime() + t
  repeat
    local ev = { event.pull(math.max(0, till - computer.uptime())) }
    local e, ch = ev[1], ev[3]
    local enough
    if host then
      local r
      enough, r = host.event(table.unpack(ev, 1, 6))
      ready = ready or r
    elseif e == "key_down" and (ch == 121 or ch == 89) then ready = true
    else enough = e == "interrupted" or e == "key_down" and (ch == 113 or ch == 81) end
    if enough and not quit then
      quit = true
      say("Stopping as soon as the machines are done with the current bee.")
    end
  until computer.uptime() >= till
end

---------------------------------------------------------------- small files of key=value lines
local function readFile(name)
  local f, why
  for i = 1, 5 do -- a file that's there but can't be opened mustn't pass for a missing one
    f, why = io.open(M.home .. "/" .. name, "r")
    if f then break end
    if not why or why:lower():find("not found", 1, true) or why:find("No such file", 1, true) then return nil end
    if i < 5 then os.sleep(0.5) end -- Lua may close forgotten files meanwhile
  end
  if not f then stop("can't open " .. M.home .. "/" .. name .. " (" .. why .. "). The file is still there, so nothing is lost: " .. (host and "press F10 to close beeplan, then start it again." or "restart the computer, then type it again.")) end
  local t = {}
  for l in f:lines() do local k, v = l:match("^([^=]+)=(.*)$"); if k then t[k] = v end end
  f:close()
  return t
end
local function writeFile(name, t)
  local f = io.open(M.home .. "/" .. name, "w")
  if not f then stop("can't write " .. M.home .. "/" .. name) end
  for k, v in pairs(t) do f:write(k, "=", tostring(v), "\n") end
  f:close()
end
local function forget(name) if M.exists(name) then os.remove(M.home .. "/" .. name) end end

---------------------------------------------------------------- what stands round the apiary
-- flower gene -> is it there. Fire (GregTech's Flaming) is left out on purpose.
local FLOWERS = {
  { "dandelion, poppy or another vanilla flower", "forestry.flowersVanilla", "forestry.flowersSnow" },
  { "cobblestone", "extrabees.flower.rock" },
  { "fern, tall grass or vines", "forestry.flowersJungle" },
  { "nether wart", "forestry.flowersNether" },
  { "cactus", "forestry.flowersCacti" },
  { "bookshelf", "extrabees.flower.book", "magicbees.flowerBookshelf" },
  { "chorus flower or dragon egg", "forestry.flowersEnd" },
  { "wheat", "forestry.flowersWheat" },
  { "Botania mystical flower", "magicbees.flowerflowerBotania" },
  { "shimmerleaf or cinderpearl", "magicbees.flowerThaumcraftPlant" },
  { "dead bush", "extrabees.flower.dead" },
  { "red or brown mushroom", "forestry.flowersMushrooms" },
  { "lily pad", "extrabees.flower.water" },
  { "sugar cane", "extrabees.flower.sugar" },
  { "redstone torch", "extrabees.flower.redstone" },
}
local function setup()
  if host then stop("It doesn't know yet which flowers are near the apiary, and beeplan can't ask. Once only: press F10 to close beeplan, type beeloop setup, answer its questions, then start beeplan again.") end
  say("What stands within 13 blocks of the apiary sideways, and 8 up or down?")
  for i, f in ipairs(FLOWERS) do say(("  %2d  %s"):format(i, f[1])) end
  io.write("Numbers, with spaces between: ")
  local t, n = {}, 0
  for d in (io.read() or ""):gmatch("%d+") do
    local f = FLOWERS[tonumber(d)]
    if f then n = n + 1; for i = 2, #f do t[f[i]] = "yes" end end
  end
  if not t["forestry.flowersVanilla"] then stop("the utility template needs a vanilla flower (number 1) near the apiary") end
  io.write("Is the sky open above the apiary? Glass counts as open. [y/N] ")
  t.spare = (readFile("beeloop.cfg") or {}).spare
  t.sky = (io.read() or ""):lower():sub(1, 1) == "y" and "yes" or "no"
  io.write("Does it ever get dark there? Say no if the sun never sets, as in some personal dimensions. [y/N] ")
  t.night = (io.read() or ""):lower():sub(1, 1) == "y" and "yes" or "no"
  writeFile("beeloop.cfg", t)
  say("Saved: " .. n .. " kinds of flower, " .. (t.sky == "yes" and "open sky" or "no sky") .. (t.night == "yes" and ", nights" or ", always day") .. ". Change it with: beeloop setup")
  return t
end

---------------------------------------------------------------- judging a bee
local near, climate -- the settings, and the target's climate
local TEMP = { Icy = 1, Cold = 2, Normal = 3, Warm = 4, Hot = 5, Hellish = 6 }
local HUMID = { Arid = 1, Normal = 2, Damp = 3 }
-- The gene that works is the first copy, unless only the second is dominant (Forestry's Chromosome).
-- Read from ForestryMC, Extra Bees, MagicBees and GregTech: true dominant, false recessive.
local DOMINANT = {
  ["forestry.boolTrue"] = false, ["forestry.boolFalse"] = false,
  ["forestry.flowersVanilla"] = true, ["forestry.flowersSnow"] = true, ["forestry.flowersWheat"] = true, ["forestry.flowersGourd"] = true,
  ["forestry.flowersNether"] = false, ["forestry.flowersCacti"] = false, ["forestry.flowersMushrooms"] = false, ["forestry.flowersEnd"] = false, ["forestry.flowersJungle"] = false,
  ["magicbees.flowerBookshelf"] = true, ["magicbees.flowerAuraNode"] = true, ["magicbees.flowerflowerBotania"] = true, ["magicbees.flowerThaumcraftPlant"] = false,
}
for _, w in ipairs({ "Both", "Up", "Down" }) do for n = 1, 5 do DOMINANT["forestry.tolerance" .. w .. n] = n == 1 end end
DOMINANT["forestry.toleranceNone"] = false
local function dominant(a) if tostring(a):find("^extrabees%.flower%.") then return true end return DOMINANT[a] end
-- does test() hold for the gene that works? When a copy isn't known, both must do.
local function works(pair, test)
  if not pair then return false end
  local a, b = pair[1], pair[2]
  local da, db = dominant(a), dominant(b)
  if a == b or da then return test(a), a end
  if da == false and db ~= nil then local x = db and b or a; return test(x), x end
  if test(a) then return test(b), b end
  return false, a
end
-- can a bee from climate `own`, with these two tolerance genes, live where it is `here`?
local function suits(own, here, pair)
  return own ~= nil and (works(pair, function(gene)
    local way, n = tostring(gene):match("tolerance(%a+)(%d)")
    n = tonumber(n) or 0
    local up, down = (way == "Up" or way == "Both") and n or 0, (way == "Down" or way == "Both") and n or 0
    return own - down <= here and here <= own + up
  end))
end
-- The only effects a bee may take into the apiary: they touch players or hostile mobs, never blocks or machines.
-- Read from the mods' code. Anything else, or anything new, means an imprint: Radioactive, for one, deletes blocks.
local HARMLESS = {}
for _, e in ipairs({ "forestry.effectNone", "forestry.effectFestiveEaster", "forestry.effectBeatific", "forestry.effectExploration",
  "forestry.effectHeroic", "forestry.effectRepulsion", "magicbees.effectMoveSpeed", "magicbees.effectDigSpeed",
  "magicbees.effectInvisibility", "magicbees.effectCurative", "extrabees.effect.fireworks", "extrabees.effect.birthday" }) do HARMLESS[e] = true end
-- Why this bee must be imprinted before she goes into the apiary; nil when she's fine as she is.
-- The apiary is Normal/Normal with a Seal upgrade, so rain doesn't count. Working hours (Bee.getCanWork): without the nocturnal
-- gene, a night-only bee works by day only with a Night upgrade, and a day bee works in the dark only with a Light one. Both go in
-- the same slot, and the computer can put upgrades in but not take them out. Unless the settings say that night falls there
-- (night=yes), no bee is left to wait for it. The night-only species, from the mods' code:
local NIGHT = { ["magicbees.speciesBigBad"] = true, ["magicbees.speciesBotDreaming"] = true, ["magicbees.speciesBotSomnolent"] = true }
for n in ([[
  Phosphorus Mica Glowstone Sunnarium Uranium Plutonium Naquadah Naquadria Dob Thorium Lutetium Americium Urghast Snowqueen
  Space Meteoriciron Desh Mytryl Quantium Infusedgold Mysteriouscrystal Blackplutonium Trinium Moon Mars Phobos Deimos Ceres
  Jupiter Europa Callisto Miranda Neptune Proteus Triton Pluto Tceti Cosmicneutronium Infinitycatalyst Infinity Helium Argon
  Neon Krypton Xenon Oxygen Hydrogen Nitrogen Fluorine Europium Endshard Unknownwater Jaegermeister
]]):gmatch("%S+") do NIGHT["gregtech.bee.species" .. n] = true end
local run -- see below
local function needs(st)
  local g = genome(st)
  if not g then return "her genes can't be read" end
  local e = g[13]
  if not e then return "her effect can't be read" end
  for i = 1, 2 do if not HARMLESS[e[i]] then return "she carries a harmful effect (" .. tostring(e[i]):gsub("^.*effect%.?", "") .. ")" end end
  if not climate then return "her climate isn't known" end
  if not suits(TEMP[climate.temperature], TEMP.Normal, g[4]) then return "it's the wrong temperature for her" end
  if not suits(HUMID[climate.humidity], HUMID.Normal, g[7]) then return "it's the wrong humidity for her" end
  if not works(g[5], function(a) return a == "forestry.boolTrue" end) then
    if NIGHT[run.uid] and not M.night and near.night ~= "yes" then return "she only works at night, and the apiary has no Night Upgrade" end
    if not NIGHT[run.uid] and M.night and near.sky ~= "yes" then return "she only works by day, and it's dark under the roof with a Night Upgrade" end
  end
  if near.sky ~= "yes" and not works(g[9], function(a) return a == "forestry.boolTrue" end) then return "she needs to see the sky" end
  local there, flower = works(g[10], function(a) return near[a] ~= nil end)
  if not there then return "her flowers aren't there (" .. tostring(flower):gsub("^.*flowers?%.?", "") .. ")" end
end
-- does she already have every gene of the template, in both copies?
local function finished(st)
  local g = genome(st)
  local _, _, has = M.utility(M.template)
  for c, a in pairs(has) do if not (g and g[c] and g[c][1] == a and g[c][2] == a) then return false end end
  return true
end

---------------------------------------------------------------- what the ME system holds
local best, idle = 0, 0 -- the most drones held in this run, and lives since that rose
-- run, the run: name, uid, target, keep, lose, lost, lives, going ("yes" while a queen lives, "out" once she has finished, "left" when she was left waiting inside);
-- for sampling also: sample = "yes", phase ("breed" or "sample"), sampling ("yes" while the Sampler has a drone), sampled;
-- for all species: all = "yes", skipped and got (",uid,uid,"), total. risk = "yes" lets the last princess be imprinted
-- for a new species: make = "yes", runs of the Mutatron so far, tries allowed,
-- mutating ("yes" from just before the princess goes in, "out" once the result is there)
-- wrong = other bees it gave; hand and handing, see `handWait`
-- for bringing one back: restore = "yes" when it isn't done without a princess; restoring = the species whose template is in use, or "no"; spent and spares = spare princesses used and allowed
-- for a route: route = "yes", goal and goalName; uid, name and make are those of the current step (uid is empty between steps)
local function save() saved = true; writeFile("beeloop.state", run) end
-- the fixes as beeplan's buttons: each with what to run. carry: it was started before, so it isn't asked about again
local function buttons(done)
  local t = {}
  for i, x in ipairs(fixes) do
    local job = { carry = saved and not done }
    if done then job[1], job[2], job[3] = run.route == "yes" and "route" or "make", run.route == "yes" and run.goal or run.uid, tostring(run.target)
    elseif not saved then for k, a in ipairs(typed) do job[k] = a end end
    job[#job + 1] = x.word
    t[i] = { label = x.label, view = x.view, job = not x.view and job or nil }
  end
  return #t > 0 and t or nil
end

-- Purebred is 2; a hybrid is 1 if the target is the species that shows, which its name tells.
local known, unread = {}, 0 -- bee tag -> its two species: reading a bee's NBT is slow, and there can be hundreds
local function speciesOf(st)
  local k = known[st.tag]
  if k == nil then
    unread = unread + 1
    if unread % 500 == 0 then known = {} end
    if unread % 20 == 0 then M.sleep(0) end -- a computer that never yields is shut down
    local g = genome(st)
    k = g and g[0] and { g[0][1], g[0][2] } or false
    known[st.tag] = k
  end
  return k
end
local function breed(st)
  local s = speciesOf(st)
  if not s then return nil end
  local a, b = s[1] == run.uid, s[2] == run.uid
  if a and b then return 2 end
  return (a or b) and tostring(st.label):gsub(" %a+$", "") == run.name and 1 or nil
end
-- purebred drones held; the best one to mate: one that needs no imprint if there is one, and whether
-- he does; the best one to sample: one that does, as he's no use as a mate
local function drones()
  local n, best, ready, spare = 0, nil, false, nil
  for _, st in ipairs(M.inME(M.DRONE)) do
    if st.tag and breed(st) == 2 then
      n = n + (st.size or 1)
      local f = finished(st)
      if not best or f and not ready then best, ready = st, f end
      if not f then spare = spare or st end
    end
  end
  return n, best, ready, spare or best
end
-- every species whose gene is held, as a sample or inside a template: crafting a template uses up its samples
local seenGenes = {} -- every species gene seen since the program started
local function speciesGenes()
  local has = {}
  for _, name in ipairs({ M.SAMPLE, M.TEMPLATE }) do
    for _, st in ipairs(M.inME(name)) do
      local i = st.tag and N.geneInfo(M.nbtOf(st))
      for _, g in ipairs(i and (i.samples or { i }) or {}) do
        if g.chromosome == 0 and g.allele then has[g.allele] = i.kind; seenGenes[g.allele] = true end
      end
    end
  end
  return has -- "template" if it's held both ways
end
local function geneHeld() return speciesGenes()[run.uid] end
local function ignoble(st) local _, t = genome(st); return t and (t.NA == 0 or t.NA == false) end
-- the best princess or queen: purebred first, then one that needs no imprint, then one that already has
-- the template's genes, then a pristine one. Also why she needs an imprint, and how many purebreds are held
local function selfMated(st, uid)
  local _, t = genome(st)
  local mate = {}
  for _, c in ipairs(t and t.Mate and t.Mate.Chromosomes or {}) do if (c.Slot or 0) == 0 then mate = c end end
  return mate.UID0 == uid and (mate.UID1 or mate.UID0) == uid
end
local function mother()
  local best, score, why, pure = nil, -1, nil, 0
  -- a princess without a drone can't go on, but a mated queen can, such as the Mutatron's
  local single = run.sample == "yes" and drones() == 0
  for _, name in ipairs({ M.PRINCESS, M.QUEEN }) do
    for _, st in ipairs(M.inME(name)) do
      local b = st.tag and breed(st)
      local w = b and needs(st)
      if b and name == M.QUEEN then
        local _, t = genome(st)
        -- another species' drone was her mate; or imprinting her now could leave her no life
        if not selfMated(st, run.uid) or w and (t.Health or 0) < (t.MaxH or 0) then b = nil end
      end
      if b then
        -- a queen mated to another species isn't counted: her daughters would be hybrids
        if b == 2 then pure = pure + (st.size or 1) end
        local s = (b == 2 and 16 or 0) + (w and 0 or 8) + (finished(st) and 4 or 0) + (ignoble(st) and 0 or 2) + (name == M.PRINCESS and 1 or 0)
        if s > score and not (single and name == M.PRINCESS) then best, score, why = st, s, w end
      end
    end
  end
  return best, why, pure
end

---------------------------------------------------------------- the machines
local function imp(s) return M.tp.getStackInSlot(M.side.imprinter, s) end
local function api(s) return M.tp.getStackInSlot(M.side.apiary, s) end
-- waits for the interface to pass on what it was given, so the ME system's list is up to date
local function settle()
  if not wait(20, function()
    for s = 1, M.tp.getInventorySize(M.side.interface) do if M.tp.getStackInSlot(M.side.interface, s) then return false end end
    return true
  end) then stop("the ME Interface isn't emptying: is the bees' ME system full?") end
end
local function putBack(from, slot)
  local st = M.tp.getStackInSlot(from, slot)
  if st and M.store(from, slot) < (st.size or 1) then stop("the ME system didn't take it: is it full?") end
end

-- a template as the ME system holds it now: its data can come back in another order
local function current(tpl)
  for _, st in ipairs(M.inME(M.TEMPLATE)) do if M.same(st, tpl) then return st end end
  stop("a template is missing from the bees' ME system")
end
local function speciesIn(tpl)
  local i = N.geneInfo(M.nbtOf(tpl))
  for _, g in ipairs(i and i.samples or {}) do if g.chromosome == 0 then return g.allele, #i.samples end end
end
-- waits for the bee in the Imprinter; leaves the result in the output slot and returns it
local function imprinted()
  local t = imp(IMP.template)
  if t and not M.utility(t) and (speciesIn(t) or "") ~= run.restoring then stop("the Imprinter holds another template: take it out by hand") end
  if not t then M.fetch(current(M.template), M.side.imprinter, IMP.template, "template") end
  if not imp(IMP.labware) and imp(IMP.bee) then
    local l = M.inME(M.LABWARE)[1]
    if not l then stop("no Genetic Labware left") end
    M.fetch(l, M.side.imprinter, IMP.labware, "labware")
  end
  if not wait(60, function() return not imp(IMP.bee) end) then stop("the Imprinter hasn't started after 60 s: is it powered?") end
  local out = wait(900, function() return imp(IMP.out) end, "imprinting")
  return out or stop("the Imprinter hasn't finished after 15 minutes: is it getting enough power?")
end
-- with the utility template, or `tpl`
local function imprint(st, what, tpl)
  if #M.inME(M.LABWARE) == 0 and not imp(IMP.labware) then stop("no Genetic Labware left") end
  -- it starts as soon as the bee is in, so the right template has to be there before her
  local t = imp(IMP.template)
  if t and not M.same(t, tpl or M.template) then putBack(M.side.imprinter, IMP.template); settle(); t = nil end
  if not t and tpl then M.fetch(tpl, M.side.imprinter, IMP.template, "species template") end
  M.fetch(st, M.side.imprinter, IMP.bee, what)
  return imprinted()
end

local function sam(s) return M.tp.getStackInSlot(M.side.sampler, s) end
-- loads what the drone in (or about to go into) the Sampler needs; what's missing, or nil
local function loadSampler()
  for _, x in ipairs({ { SAM.blank, M.BLANK, "Blank Gene Samples" }, { SAM.labware, M.LABWARE, "Genetic Labware" } }) do
    if not sam(x[1]) then
      local st = M.inME(x[2])[1]
      if not st then return x[3] end
      M.fetch(st, M.side.sampler, x[1], x[3])
    end
  end
end
-- waits for the sample and puts it into the ME system; gives its gene
local function sampled()
  if not wait(120, function() return not sam(SAM.bee) end) then stop("the Sampler hasn't started after 2 minutes: is it powered?") end
  local out = wait(900, function() return sam(SAM.out) end, "sampling")
  if not out then stop("the Sampler hasn't finished after 15 minutes: is it getting enough power?") end
  putBack(M.side.sampler, SAM.out)
  run.sampling = "no"; run.sampled = run.sampled + 1; save()
  settle()
  return N.geneInfo(M.nbtOf(out))
end

-- waits out a life and puts everything it leaves into the ME system
local function collect()
  local from, waiting, warned, last = computer.uptime(), nil, false, nil
  local got = { drones = 0, princess = 0 }
  while true do
    local now = computer.uptime()
    for s = API.out1, API.out2 do
      local st = api(s)
      if st and st.name == M.QUEEN then
        -- auto-queen is off: put her in by hand
        if not api(API.queen) then M.tp.transferItem(M.side.apiary, M.side.apiary, 1, s, API.queen) end
      elseif st then
        -- noted before anything moves, so a restart doesn't wait for a queen who has finished
        if run.going == "yes" and (st.name == M.DRONE or st.name == M.PRINCESS) then run.going = "out"; save() end
        if st.name == M.DRONE then got.drones = got.drones + (st.size or 1); last = now
        elseif st.name == M.PRINCESS then got.princess = got.princess + 1; last = now end
        putBack(M.side.apiary, s)
      end
    end
    if api(API.queen) then waiting = waiting or now else waiting = nil end
    if last and not waiting and now - last >= 3 then return got end
    if waiting and now - waiting >= 60 and not warned then
      warned = true
      say("  the queen hasn't started after a minute: hover over the apiary's warning icon to see why." .. (M.night and "" or " If she only works at night, give it a Night Upgrade."))
    end
    if waiting and now - waiting >= 1500 then run.going = "left"; save(); stop("the queen in the apiary hasn't started in 25 minutes. Hover over the apiary's warning icon and fix what it says (power, flowers or climate)" .. (M.night and "" or "; if she only works at night, give it a Night Upgrade") .. ". Or take her out by hand. Then " .. ON) end
    if now - from >= 5400 then run.going = "no"; save(); stop("the queen has given no drones in 90 minutes: look at the apiary for a warning, then " .. ON) end
    M.sleep(0.5)
  end
end

---------------------------------------------------------------- the Mutatron
local function mut(s) return M.tp.getStackInSlot(M.side.mutatron, s) end
-- species whose mutation conditions count even in the Mutatron (its REQUIREMENTS overrides); beecore.lua has the same list
local STRICT = { ["forestry.speciesLeporine"] = 1, ["forestry.speciesMerry"] = 1, ["forestry.speciesTipsy"] = 1, ["forestry.speciesTricky"] = 1, ["extrabees.species.chad"] = 1,
  ["gregtech.bee.speciesCosmicneutronium"] = 1, ["gregtech.bee.speciesInfinitycatalyst"] = 1, ["gregtech.bee.speciesInfinity"] = 1, ["gregtech.bee.speciesAmericium"] = 1,
  ["gregtech.bee.speciesEuropium"] = 1, ["gregtech.bee.speciesKevlar"] = 1, ["gregtech.bee.speciesDrake"] = 1, ["computronics.speciesScummy"] = 1 }
-- "secret" ones, of those that share their pair: when another bee can come too, the Mutatron picks a secret one only 10% of the time
local SECRET = { ["forestry.speciesLeporine"] = 1, ["forestry.speciesMerry"] = 1, ["forestry.speciesTipsy"] = 1 }
local climates -- uid -> temperature, humidity, name
local crosses  -- the mutations: a, b, r, rivals (how many others the pair can give), cond (what it takes in an apiary, if it has rivals) and, for strict ones, when
-- how often, in %, the Mutatron gives m.r from its pair: it picks evenly from what the pair can give, whatever the mutations' own
-- chances and, but for the strict ones, conditions. A strict rival only counts on its date, so it's left out
local function odds(m)
  local n = 1
  for _, o in ipairs(crosses) do if o.r ~= m.r and not STRICT[o.r] and (o.a == m.a and o.b == m.b or o.a == m.b and o.b == m.a) then n = n + 1 end end
  return n == 1 and 100 or SECRET[m.r] and 10 or math.floor(100 / n + 0.5)
end
local function nameOf(uid) return climates and climates[uid] and climates[uid].name or uid end
---------------------------------------------------------------- the robot crafts templates
-- On a transposer of its own (M.crafter): the Genetic Transposer copies the utility template onto a blank
-- template, and the species sample onto a blank sample; the robot, running beecraft, crafts the two copies
-- into the species template. Crafting uses up both, so the utility template and the sample are kept.
local GT, ROB = M.GT, M.ROB
local function cr(what, s) local h = M.crafter; return h.tp.getStackInSlot(h.side[what], s) end
local function back(what, s)
  local h = M.crafter
  local st = h.tp.getStackInSlot(h.side[what], s)
  if st and M.store(h.side[what], s, h) < (st.size or 1) then stop("the ME system didn't take it: is it full?") end
end
local function blankTemplate()
  for _, st in ipairs(M.inME(M.TEMPLATE)) do if not (st.tag and N.geneInfo(M.nbtOf(st))) then return st end end
end
local function sampleOf(uid)
  for _, st in ipairs(M.inME(M.SAMPLE)) do
    local i = st.tag and N.geneInfo(M.nbtOf(st))
    if i and i.chromosome == 0 and i.allele == uid then return st end
  end
end
local function labware(to, slot, h)
  local l = M.inME(M.LABWARE)[1]
  if not l then stop("no Genetic Labware left") end
  M.fetch(l, to, slot, "labware", h)
end
-- copies `st` onto `blank` and puts the copy into the robot's slot `to`; the original goes back
local function copy(st, blank, to, what)
  local h = M.crafter
  local g = h.side.gtransposer
  if not cr("gtransposer", GT.labware) then labware(g, GT.labware, h) end
  if not cr("gtransposer", GT.blank) then M.fetch(blank, g, GT.blank, "blank", h) end
  M.fetch(st, g, GT.template, what, h)
  if not wait(60, function() return not cr("gtransposer", GT.blank) end) then stop("the Genetic Transposer hasn't started after 60 s: is it powered?") end
  if not wait(600, function() return cr("gtransposer", GT.out) end, "copying the " .. what) then stop("the Genetic Transposer hasn't finished after 10 minutes: is it getting enough power?") end
  if (h.tp.transferItem(g, h.side.robot, 1, GT.out, to) or 0) < 1 then
    stop("the robot didn't take the copy: put the transposer at the robot's front, back, top or bottom, not at its side, and empty the robot's slots 1, 2 and 16")
  end
  back("gtransposer", GT.template)
end
-- puts back what an earlier run left in the Genetic Transposer and the robot
local function tidyCrafter()
  if not M.crafter then return end
  local h = M.crafter
  if cr("gtransposer", GT.template) and not cr("gtransposer", GT.blank) and not cr("gtransposer", GT.out) then
    -- it may be copying, and the original can't come out until it's done
    if not wait(600, function() return cr("gtransposer", GT.out) or (h.tp.transferItem(h.side.gtransposer, h.side.interface, 1, GT.template) or 0) > 0 end, "finishing the copy in the Genetic Transposer") then
      stop("the Genetic Transposer hasn't finished after 10 minutes: is it powered?")
    end
  end
  if cr("gtransposer", GT.blank) and cr("gtransposer", GT.template) then
    -- the Genetic Transposer only lets the original go once the blank is used: so it finishes the copy
    if not cr("gtransposer", GT.labware) then labware(M.crafter.side.gtransposer, GT.labware, M.crafter) end
    if not wait(600, function() return cr("gtransposer", GT.out) end, "finishing the copy in the Genetic Transposer") then stop("the Genetic Transposer hasn't finished after 10 minutes: is it powered?") end
  end
  back("gtransposer", GT.out); back("gtransposer", GT.template)
  if cr("robot", ROB.a) and cr("robot", ROB.b) then wait(10, function() return cr("robot", ROB.out) end) end
  for _, s in ipairs({ ROB.out, ROB.a, ROB.b }) do back("robot", s) end
end
-- true once the robot has crafted the template; false if it can't
local function robotCraft(uid, name, why)
  local h = M.crafter
  tidyCrafter()
  local s, blank = sampleOf(uid), blankTemplate()
  if not s then return false end
  local first = why ~= "" and why:sub(1, 1):upper() .. why:sub(2) .. " " or ""
  if not blank then say(first .. "The robot can't craft the " .. name .. " template: there are no blank Genetic Templates in the bees' ME system."); return false end
  say(first .. "The robot crafts the " .. name .. " template.")
  local bs = M.inME(M.BLANK)[1]
  local function sample()
    if bs then copy(s, bs, ROB.b, name .. " sample")
    else say("  No blank gene samples, so the " .. name .. " sample itself is used: the template keeps the gene."); M.fetch(s, h.side.robot, ROB.b, name .. " sample", h) end
  end
  local function utility()
    -- it's kept in the Imprinter between imprints
    if imp(IMP.template) then putBack(M.side.imprinter, IMP.template); settle() end
    copy(current(M.template), blank, ROB.a, "utility template")
  end
  -- a blank left in the Genetic Transposer can't be taken out: what it fits goes first
  local left = cr("gtransposer", GT.blank)
  if left and left.name == M.BLANK and bs then sample(); utility() else utility(); sample() end
  if not wait(30, function() return cr("robot", ROB.out) end) then stop("the robot hasn't crafted the template after 30 s: is beecraft running on it, and has it a Crafting Upgrade?") end
  back("robot", ROB.out)
  if not wait(30, function() return speciesGenes()[uid] == "template" end) then stop("the robot's template isn't in the bees' ME system: is the robot's ME Interface emptying?") end
  say("The " .. name .. " template is there.")
  run.crafted = (tonumber(run.crafted) or 0) + 1
  return true
end
local function firstCraft(name) return M.crafter and "First the robot crafts the " .. name .. " template." or "First it pauses for you to craft the " .. name .. " template." end

-- waits for the player to craft a template; nil once it's there, or how and why it's over
local function askTemplate(uid, why)
  local name = climates and climates[uid] and climates[uid].name or uid == run.uid and run.name or uid
  if M.crafter and robotCraft(uid, name, why) then return end
  local what = "Craft the " .. name .. " sample into a copy of your utility template in a crafting grid, and put the result in the bees' ME system. A Genetic Transposer makes the copy: don't use up your only utility template."
  say("PAUSED: " .. why .. " To get " .. name .. " back after that, it needs a " .. name .. " template, and you only have the sample.")
  say(what .. " It goes on by itself once the template is there." .. STOPS)
  tell({ need = "Craft the " .. name .. " sample into a copy of your utility template, and put it in the bees' ME system." })
  while speciesGenes()[uid] ~= "template" do
    M.sleep(5)
    if quit then return "quit", "Stopped. " .. CARRY end
  end
  tell({ need = false })
  say("The " .. name .. " template is there.")
end
-- waits until the player says it's ready, or for at most `limit` seconds
local function pause(limit)
  local till = limit and computer.uptime() + limit
  ready = false
  while not (ready or quit or till and computer.uptime() >= till) do M.sleep(1) end
end
-- the purebred bees held of a species
local function census(uid)
  local c = { females = 0, drones = 0 }
  for _, name in ipairs({ M.PRINCESS, M.QUEEN, M.DRONE }) do
    for _, st in ipairs(M.inME(name)) do
      local s = st.tag and speciesOf(st)
      if s and s[1] == uid and s[2] == uid then
        local n = st.size or 1
        if name == M.DRONE then
          c.drones = c.drones + n
          if not c.drone or n > (c.drone.size or 1) then c.drone = st end
        elseif name == M.PRINCESS then
          c.females = c.females + n
          if ignoble(st) then c.ignoble = st else c.pristine = st end
        elseif selfMated(st, uid) then
          c.females = c.females + n
          if not ignoble(st) then c.noble = true end -- a mated queen gives a pristine princess
        end
      end
    end
  end
  return c
end
---------------------------------------------------------------- bringing a species back
-- the template with a species' gene that fixes the most other genes too
local function speciesTemplate(uid)
  local best, most
  for _, st in ipairs(M.inME(M.TEMPLATE)) do
    local s, n = speciesIn(st)
    if s == uid and (not best or n > most) then best, most = st, n end
  end
  return best
end
local function marked() local t = {}; for uid in (near.spare or ""):gmatch("[^,]+") do t[#t + 1] = uid end return t end
-- a princess who may be turned into `uid`: of a marked species, and not its last without a template. Or nil and why
local function spareFor(uid, pristine)
  local list = marked()
  if #list == 0 then return nil, "you haven't said which species' princesses may be used up as spares.\1 To choose, " .. chooseSpares() end
  if run.spent >= run.spares then return nil, "the limit of " .. run.spares .. " spare princesses is used up" .. (run.route == "yes" and "" or ".\1 To allow 3 more, " .. allow("Allow 3 more spares", "spares=" .. run.spares + 3)) end
  local genes, best, score = speciesGenes(), nil, nil
  for _, s in ipairs(list) do
    local c = s ~= uid and census(s)
    local st = c and (c.pristine or not pristine and c.ignoble)
    if st and (c.females > 1 or genes[s] == "template" or run.risk == "yes") then
      local v = (c.pristine and 1000 or 0) + math.min(c.females, 900)
      if not best or v > score then best, score = st, v end
    end
  end
  if best then return best end
  local kept = {}
  for i, s in ipairs(list) do
    local c = census(s)
    local bee = c.pristine or c.ignoble or c.drone
    kept[i] = (climates and nameOf(s) or bee and tostring(bee.label):gsub(" %a+$", "") or tostring(s):gsub("^.*%.", ""):gsub("^species", "")) .. " has " .. (s == uid and "the same species" or not c.pristine and c.females > 0 and pristine and "only ignoble ones" or c.females == 0 and "none" or "only its last one, which is kept")
  end
  return nil, "your spares are used up: " .. table.concat(kept, ", ") .. ".\1 Add " .. (pristine and "pristine " or "") .. "princesses of a spare species, or to choose another species, " .. chooseSpares(true)
end
-- a drone to turn into `uid`: of a marked species, or else of the one with the most, if that's 20 or more
local function donor(uid)
  local genes, by, best, score, is = speciesGenes(), {}, nil, nil, {}
  for _, s in ipairs(marked()) do is[s] = true end
  for _, st in ipairs(M.inME(M.DRONE)) do
    local s = st.tag and speciesOf(st)
    if s and s[1] == s[2] and s[1] ~= uid then
      local x = by[s[1]] or { n = 0, st = st }
      by[s[1]] = x; x.n = x.n + (st.size or 1)
    end
  end
  for s, x in pairs(by) do
    if x.n >= 20 or is[s] and (x.n > 1 or genes[s] == "template") then
      local v = (is[s] and 100000 or 0) + x.n
      if not best or v > score then best, score = x.st, v end
    end
  end
  if best then return best end
  return nil, "there's no drone to turn into one: that takes 2 drones of a spare species, or 20 of any other"
end
-- imprints a species' template on another species' bee
local function convert(uid, st)
  local name = climates and climates[uid] and climates[uid].name or uid == run.uid and run.name or uid
  local lady = st.name == M.PRINCESS
  say(("There's no %s %s, so %s is turned into %s with the %s template.%s"):format(name, lady and "princess to use" or "drone to use", st.label, name, name, lady and (" %d%% chance she dies."):format(ignoble(st) and 40 or 20) or ""))
  run.restoring = uid
  if lady then run.spent = run.spent + 1 end
  save()
  local out = imprint(st, lady and "princess" or "drone", speciesTemplate(uid))
  if lady then say(out.name == st.name and "  she survived, and is " .. name .. " now" or "  she died (" .. run.spent .. " spare" .. (run.spent == 1 and "" or "s") .. " used, " .. run.spares .. " at most)") end
  putBack(M.side.imprinter, IMP.out)
  putBack(M.side.imprinter, IMP.template) -- never left there: the next bee would turn into this species
  settle()
  run.restoring = "no"; save()
  local now = out.name == st.name and speciesOf(out)
  if now and (now[1] ~= uid or now[2] ~= uid) then stop("the bee that came out isn't " .. name .. ": she's in the ME system. Look at the template") end
end

-- The pair to cross: { princess, drone, x, y, rivals }, where x and y are their species. She is always used up,
-- so there must be another, or her species template; likewise for the last drone. `ask` is the species whose
-- template is needed first; newPrincess and newDrone are spare bees to be turned into x and y first.
-- Without any pair: nil and why.
local function pair(inside)
  local genes, best, score, no = speciesGenes(), nil, nil, {}
  for _, m in ipairs(crosses) do
    if m.r == run.uid then
      local rivals = {}
      for _, o in ipairs(crosses) do if o.r ~= m.r and (o.a == m.a and o.b == m.b or o.a == m.b and o.b == m.a) then rivals[#rivals + 1] = nameOf(o.r) end end
      for turn = 1, m.a == m.b and 1 or 2 do
        local x, y = m.a, m.b
        if turn == 2 then x, y = y, x end
        local cx, cy = census(x), census(y)
        local o = { x = x, y = y, rivals = rivals, odds = #rivals > 0 and odds(m) or 100, cond = m.cond, when = m.when, drone = cy.drone, princess = cx.pristine or run.risk == "yes" and cx.ignoble or nil }
        local why
        if not o.princess and genes[x] then
          o.newPrincess, why = spareFor(x, true)
          if o.newPrincess and genes[x] == "sample" then o.ask, o.lost = x, true end
        elseif not o.princess then
          why = cx.ignoble and "the only " .. nameOf(x) .. " princess is ignoble, and 80% of those die in the Mutatron. To use her anyway, " .. allow("Allow the risk", "risk") or "you have no purebred " .. nameOf(x) .. " princess"
        end
        if why and not o.princess and genes[x] then why = (cx.ignoble and "the " .. nameOf(x) .. " princess is ignoble" or "there's no " .. nameOf(x) .. " princess left") .. ", and " .. why end
        if not why and inside and inside ~= y then why = "the Mutatron holds another drone"
        elseif not why and not inside and not o.drone then
          if genes[y] then
            o.newDrone, why = donor(y)
            if o.newDrone and genes[y] == "sample" then o.ask, o.lost = y, true end
          else why = "you have no purebred " .. nameOf(y) .. " drone" end
        end
        if not why and run.risk ~= "yes" then
          for _, l in ipairs({ { x, o.princess and cx.females < 2, " princess" }, { y, not inside and o.drone and cy.drones < 2, " drone" } }) do
            local last = l[1]
            if not l[2] or genes[last] == "template" then -- fine
            elseif genes[last] == "sample" then o.ask, o.lost = last, false
            else why = "it would use up your last " .. nameOf(last) .. l[3] .. ". Breed more " .. nameOf(last) .. " or sample it first. To use it anyway, " .. allow("Allow the risk", "risk") end
          end
        end
        if why then no[#no + 1] = nameOf(x) .. " princess + " .. nameOf(y) .. " drone: " .. why
        else
          local s = (o.ask and 0 or (o.newPrincess or o.newDrone) and 1000 or 2000) - 100 * #rivals + (o.princess and ignoble(o.princess) and 0 or 50) + math.min(cx.females, 40)
          if not best or s > score then best, score = o, s end
        end
      end
    end
  end
  return best, table.concat(no, "\n  ")
end
-- could the new queen be made again if she died?
local function canRemake()
  if run.make ~= "yes" then return false end
  local genes, o = speciesGenes(), quietly(pair)
  if o and not o.ask and run.runs < run.tries then return true end
  for _, m in ipairs(crosses) do if m.r == run.uid and genes[m.a] and genes[m.b] then return true end end -- with a spare princess, now or later
  return false
end
-- waits for the result and puts it into the ME system
local function mutated()
  if not mut(MUT.out) then
    if not wait(120, function() return not mut(MUT.princess) end) then stop("the Mutatron hasn't started after 2 minutes: check its power and its mutagen (5,000 mB a run)") end
    say("The Mutatron is running. On little power this can take over 10 minutes.")
    if not wait(5400, function() return mut(MUT.out) end, "mutating") then stop("the Mutatron hasn't finished after 90 minutes: is it getting enough power?") end
  end
  local out = mut(MUT.out)
  if run.mutating == "yes" then run.mutating = "out"; run.runs = run.runs + 1; save() end
  putBack(M.side.mutatron, MUT.out)
  settle()
  run.mutating = "no"; save()
  local s = out.name == M.QUEEN and speciesOf(out)
  if not s then say("  she died in the Mutatron: it gave " .. tostring(out.label))
  elseif s[1] ~= run.uid then
    run.wrong = (run.wrong or 0) + 1; save()
    local text = "WRONG BEE: the Mutatron gave " .. tostring(out.label) .. ", not " .. run.name .. ". She's in the ME system, and both parents are used up."
    M.warn(text)
    tell({ alert = text })
  else
    run.phase = "breed"; best, idle = 0, 0; save()
    say("  it gave " .. tostring(out.label) .. ", " .. (ignoble(out) and "ignoble: she breeds drones just as well" or "pristine"))
  end
end
local function noRuns()
  local gamble = false
  for _, m in ipairs(crosses) do if m.r == run.uid and m.rivals > 0 and odds(m) < 100 then gamble = true end end
  return "stuck", "The limit of " .. run.tries .. " Mutatron runs is reached, and no " .. run.name .. " princess is left." .. (run.route == "yes" and "" or " To allow 2 more runs, " .. allow("Allow 2 more runs", "tries=" .. run.runs + 2) .. ".")
    .. (gamble and " Its pair can also give another bee. To cross it yourself instead, " .. allow("Cross by hand", "hand") .. "." or "")
end
-- hand = "yes": a pair that can give several bees is crossed by the player, in an apiary, where a wrong one doesn't cost the parents.
-- handing = "yes" while it waits for the new bees: a princess needs a drone of her own species, a queen from an Advanced Mutatron has mated already
local function handWait()
  local function there() return mother() or geneHeld() end
  if not there() then -- said again after a restart
    local o, others = {}, {}
    for _, m in ipairs(crosses) do
      if m.a == run.hx and m.b == run.hy or m.a == run.hy and m.b == run.hx then if m.r == run.uid then o = m else others[#others + 1] = nameOf(m.r) end end
    end
    local what = ("Cross %s Princess + %s Drone yourself. Then put a purebred %s princess and drone, or a queen, in the bees' ME system."):format(nameOf(run.hx), nameOf(run.hy), run.name)
    M.warn("BY HAND: " .. what)
    say("The pair was left in the bees' ME system, imprinted" .. (run.bare == "yes" and ", except the princess, as that could kill her: check that the apiary suits her." or "."))
    say("In an apiary: " .. (o.cond and o.cond ~= "" and o.cond .. (o.cond:find("foundation", 1, true) and " The foundation is the block right under the apiary." or "") or "no special block or climate is needed.")
      .. " It can also give " .. table.concat(others, " or ") .. ", so keep breeding until you have a purebred " .. run.name .. " princess and drone.")
    say("In an Advanced Mutatron: you can pick " .. run.name .. " as the result, and its queen is enough by herself." .. (o.when and " It needs the same conditions." or ""))
    say("It goes on by itself once they're there." .. STOPS)
    tell({ need = what })
  end
  while not there() do
    pause(10)
    if quit then
      return "quit", "Stopped. It still waits for " .. an(run.name) .. " princess and drone when you carry on. To use the Mutatron after all, put the pair back in the bees' ME system and " .. allow("Use the Mutatron", "nohand") .. "."
    end
  end
  tell({ need = false, ready = false })
  run.handing, run.phase = "no", "breed"; best, idle = 0, 0; save()
  say(geneHeld() and "The " .. run.name .. " gene is there." or "The " .. run.name .. " bees are there.")
end
local function handStep(o)
  local function imprintedOne(name, uid)
    for _, st in ipairs(M.inME(name)) do local s = st.tag and speciesOf(st); if s and s[1] == uid and s[2] == uid and finished(st) then return st end end
  end
  local lady, mate = imprintedOne(M.PRINCESS, o.x), imprintedOne(M.DRONE, o.y)
  local plain = "no"
  if not lady then
    if run.lost < run.lose and (run.risk == "yes" or census(o.x).females > 1 or speciesGenes()[o.x] == "template") then
      say(("Imprinting %s, for an apiary of your own. %d%% chance she dies."):format(o.princess.label, ignoble(o.princess) and 40 or 20))
      local out = imprint(o.princess, "bee")
      local alive = out.name == M.PRINCESS
      if not alive then run.lost = run.lost + 1; save() end
      say(alive and "  she survived" or "  she died (" .. run.lost .. " lost, " .. run.lose .. " at most)")
      putBack(M.side.imprinter, IMP.out)
      settle()
      if not alive then return end
    else plain = "yes" end
  end
  if not mate then
    say("Imprinting " .. o.drone.label .. " (drones always survive it).")
    imprint(o.drone, "drone")
    putBack(M.side.imprinter, IMP.out)
    settle()
  end
  putBack(M.side.imprinter, IMP.template) -- the player may need it
  settle()
  run.handing, run.hx, run.hy, run.bare = "yes", o.x, o.y, plain; save()
  return handWait()
end
local function makeStep()
  if run.handing == "yes" then return handWait() end
  if run.runs >= run.tries and run.hand ~= "yes" then return noRuns() end
  local inside = mut(MUT.drone)
  if mut(MUT.princess) and not inside then stop("there's a princess in the Mutatron without a drone: take her out by hand") end
  local s = inside and speciesOf(inside)
  local o, no = pair(inside and (s and s[1] == s[2] and s[1] or "?"))
  if not o then return "stuck", "No pair to make " .. run.name .. " from:\n  " .. no end
  if o.ask and o.lost then return askTemplate(o.ask, "making " .. run.name .. " takes " .. (o.ask == o.x and "a pristine " .. nameOf(o.ask) or an(nameOf(o.ask))) .. (o.ask == o.x and " princess" or " drone") .. ", and you have none.") end
  if o.ask then return askTemplate(o.ask, "making " .. run.name .. " uses up the last " .. nameOf(o.ask) .. (o.ask == o.x and " princess." or " drone.")) end
  if o.newPrincess then return convert(o.x, o.newPrincess) end
  if o.newDrone then return convert(o.y, o.newDrone) end
  if run.hand == "yes" and o.odds < 100 and not inside then return handStep(o) end
  if run.runs >= run.tries then return noRuns() end
  local mb = M.mutagen()
  if mb and mb < M.MUTAGEN then
    say(("The Mutatron has %d of the %d mB mutagen it needs: waiting up to 10 minutes for more."):format(mb, M.MUTAGEN))
    if not wait(600, function() return quit or (M.mutagen() or 0) >= M.MUTAGEN end, "mutagen") then return "out", ("The Mutatron still has only %d of the %d mB mutagen it needs. Add some, then " .. ON .. "."):format(M.mutagen() or 0, M.MUTAGEN) end
    return
  end
  if o.when and #o.rivals > 0 then -- it takes this pair anyway, so she'd be wasted on another bee
    local what = "Making " .. run.name .. " only works if this is met at the Mutatron: " .. o.when .. " Otherwise this pair gives " .. table.concat(o.rivals, " or ") .. "." .. (o.odds < 100 and " Even then it gives " .. run.name .. " only about " .. o.odds .. "% of the time." or "")
    say("PAUSED: " .. what .. (host and "" or " Press Y once that's done. Q stops."))
    tell({ need = what, ready = true })
    pause()
    tell({ need = false, ready = false })
    if quit then return "quit", "Stopped. " .. CARRY end
  end
  if not mut(MUT.labware) then
    local lab = M.inME(M.LABWARE)[1]
    if not lab then return "out", "No Genetic Labware left in the bees' ME system. Add some, then " .. ON .. "." end
    M.fetch(lab, M.side.mutatron, MUT.labware, "labware")
  end
  say(("Making %s: %s + %s."):format(run.name, o.princess.label, (inside or o.drone).label))
  -- neither can be taken out again, so he goes first: if the pair is refused, she isn't the one stuck
  if not inside then M.fetch(o.drone, M.side.mutatron, MUT.drone, "drone") end
  run.mutating = "yes"; save()
  local ok, e = pcall(M.fetch, o.princess, M.side.mutatron, MUT.princess, "princess")
  local asked = false
  while not ok do
    if type(e) ~= "table" then error(e, 0) end
    run.mutating = "no"; save()
    if o.when and tostring(e.why):find("into the machine", 1, true) then
      if not asked then
        asked = true
        local what = run.name .. " needs this at the Mutatron: " .. o.when .. (o.when:find("foundation", 1, true) and " Put that block directly under the Mutatron." or "")
        say("PAUSED: " .. what .. " It tries again every 30 seconds." .. (host and "" or " Y tries at once, Q stops."))
        tell({ need = what, ready = true })
      end
      pause(30)
      settle()
      if quit then return "quit", "Stopped. " .. o.princess.label .. " is safe in the ME system; the drone waits in the Mutatron for when you carry on." end
      run.mutating = "yes"; save()
      ok, e = pcall(M.fetch, o.princess, M.side.mutatron, MUT.princess, "princess")
      if ok then tell({ need = false, ready = false }); say("The Mutatron took her.") end
    else stop("the Mutatron didn't take the princess (" .. tostring(e.why) .. "). She's safe, but take the drone out of it by hand")
    end
  end
  mutated()
end

-- empties the machines, finishing whatever was under way when the computer stopped
local function recover()
  if imp(IMP.bee) then say("Finishing the bee in the Imprinter"); imprinted()
  elseif imp(IMP.template) and not imp(IMP.out) and (M.tp.transferItem(M.side.imprinter, M.side.interface, 1, IMP.template) or 0) < 1 then
    -- a working Imprinter shows no bee, but it doesn't let go of its template
    say("Waiting for the bee in the Imprinter")
    if not wait(900, function() return imp(IMP.out) end, "imprinting") then stop("the Imprinter hasn't finished after 15 minutes: is it getting enough power?") end
  end
  putBack(M.side.imprinter, IMP.out)
  local left = imp(IMP.template)
  if left and not M.utility(left) then putBack(M.side.imprinter, IMP.template) end
  settle()
  tidyCrafter()
  run.restoring = "no"; save()
  if run.make == "yes" then
    if mut(MUT.princess) and mut(MUT.drone) and not mut(MUT.labware) then
      local lab = M.inME(M.LABWARE)[1]
      if not lab then stop("there's a pair in the Mutatron, but no labware left") end
      M.fetch(lab, M.side.mutatron, MUT.labware, "labware")
    end
    -- he's in before "yes" is saved, so once both are gone it must be running
    if mut(MUT.out) or mut(MUT.princess) and mut(MUT.drone) or run.mutating == "yes" and not mut(MUT.princess) and not mut(MUT.drone) then
      say("Finishing the pair in the Mutatron")
      if not mut(MUT.out) then run.mutating = "yes"; save() end
      mutated()
    end
    run.mutating = "no"; save()
  end
  if run.sample == "yes" then
    if sam(SAM.bee) then
      say("Finishing the drone in the Sampler")
      putBack(M.side.sampler, SAM.out)
      local no = loadSampler()
      if no then stop("there's a drone in the Sampler, but no " .. no .. " left") end
      sampled()
    elseif run.sampling == "yes" and not sam(SAM.out) then
      -- a working Sampler shows no drone; but he may never have got there, so this isn't an error
      say("Waiting up to 5 minutes in case the Sampler is still working")
      wait(300, function() return sam(SAM.out) end, "sampling")
    end
    putBack(M.side.sampler, SAM.out)
    run.sampling = "no"; save()
  end
  if api(API.queen) and api(API.queen).name == M.PRINCESS and not api(API.drone) then
    stop("there's a princess in the apiary without a drone: take her out by hand")
  end
  if run.going == "left" and not api(API.queen) then
    -- taken out by hand, or at work since: a working apiary shows no queen
    say("Waiting up to 10 minutes in case the queen left in the apiary is at work now." .. STOPS)
    wait(600, function() for s = API.out1, API.out2 do if api(s) then return true end end return quit end)
    if quit then error({ why = "Stopped. " .. CARRY, calm = true }, 0) end
  end
  if api(API.queen) or run.going == "yes" then
    say("Waiting for the queen already in the apiary")
    collect()
    run.going = "no"; save()
  end
  for s = API.out1, API.out2 do putBack(M.side.apiary, s) end
  run.going = "no"; save()
  settle()
end

---------------------------------------------------------------- one step
local function tooFew(held, keep)
  return ("You have only %d %s drone%s, and the last %s never used.\1 To use one anyway, %s."):format(held, run.name, held == 1 and "" or "s", keep == 1 and "one is" or keep .. " are", allow("Use one of them", "keep=" .. math.max(0, held - 1)))
end
-- both return why it's over, or nil to go on
local function breedStep()
  M.upgrades() -- the player may have swapped one
  local held, drone, ready = drones()
  local back = run.restore == "yes"
  if held >= run.target and not (back and not mother()) then return "done", "Done: you have " .. (back and an(run.name) .. " princess or queen and " or "") .. held .. " purebred " .. run.name .. " drones." end
  if quit then return "quit", "Stopped with " .. held .. " drones. " .. CARRY end
  if held > best then best, idle = held, 0 end
  if idle >= 10 then return "stuck", "Ten queens in a row haven't raised the number of drones. Check the fertility of your " .. run.name .. " bees and of the utility template." end
  local bee, why, pure = mother()
  if not bee then
    local gene = geneHeld()
    if not gene then return "stuck", "You have no " .. run.name .. " princess or queen to breed, and no " .. run.name .. " sample or template to make one with.\1 Put one in the bees' ME system, then " .. ON .. "." end
    local st, no = spareFor(run.uid)
    if not st then return "stuck", "You have no " .. run.name .. " princess or queen to breed. The " .. run.name .. " " .. gene .. " could make one from a spare princess, but " .. no .. "." end
    if gene == "sample" then return askTemplate(run.uid, "there's no " .. run.name .. " princess left.") end
    return convert(run.uid, st)
  end

  if why then
    if run.lost >= run.lose then
      return "stuck", "The next " .. run.name .. " princess must be imprinted first (" .. why .. "). That could kill her, and the limit of " .. run.lose .. " dead princess" .. (run.lose == 1 and "" or "es") .. " is reached."
        .. ((run.route == "yes" or run.all == "yes") and "" or "\1 To allow one more, " .. allow("Allow one more loss", "lose=" .. run.lost + 1) .. ".")
    end
    -- only a template can bring her back: a loose sample can't be imprinted
    if run.risk ~= "yes" and pure < 2 and geneHeld() == "sample" then
      return askTemplate(run.uid, "the last " .. run.name .. " princess must be imprinted first (" .. why .. "), and that could kill her.")
    end
    -- on the way to another species, an ignoble one is only there for her drones, so she may die
    local passing = run.route == "yes" and run.make == "yes" and run.uid ~= run.goal and ignoble(bee)
    if run.risk ~= "yes" and pure < 2 and not geneHeld() and not passing and not canRemake() then
      return "stuck", "Your " .. (pure == 1 and "only" or "last") .. " " .. run.name .. " princess must be imprinted first (" .. why .. "). That could kill her, and then you couldn't get " .. run.name .. " back: you have no " .. run.name .. " template"
        .. (run.make == "yes" and ", and no spare pair to make her again" or "") .. "." .. (run.all == "yes" and "" or "\1 To do it anyway, " .. allow("Allow the risk", "risk") .. ".")
    end
    say(("Imprinting %s: %s. %d%% chance she dies."):format(bee.label, why, ignoble(bee) and 40 or 20))
    local out = imprint(bee, "bee")
    local alive = out.name == bee.name
    local still = alive and needs(out)
    if not alive then run.lost = run.lost + 1; save(); say("  she died (" .. run.lost .. " lost, " .. run.lose .. " at most)") end
    putBack(M.side.imprinter, IMP.out)
    settle()
    if still then stop("she's imprinted, but " .. still .. ". She's back in the ME system") end
    if alive then say("  she survived") end
    return
  end

  if bee.name == M.PRINCESS then
    local there = api(API.drone)
    if there and breed(there) ~= 2 then stop("the apiary's drone slot holds " .. tostring(there.label) .. ": take it out by hand") end
    if not there then
      local gene = geneHeld()
      if not drone and gene == "sample" then return askTemplate(run.uid, "there's no " .. run.name .. " drone left.") end
      if not drone then
        local st, no = nil, "no " .. run.name .. " sample or template to make one with"
        if gene then st, no = donor(run.uid) end
        if not st then return "stuck", "You have no purebred " .. run.name .. " drone for the princess, and " .. no .. "." end
        return convert(run.uid, st)
      end
      -- when sampling, the reserve only limits the sampling: breeding is what fills it up again, even from the last drone
      local keep = run.sample == "yes" and 0 or run.keep
      if keep <= 1 and gene == "template" then keep = 0 end -- even the last one can be brought back
      if held <= keep then return "stuck", tooFew(held, keep) end
      if ready then M.fetch(drone, M.side.apiary, API.drone, "drone")
      else
        say("Imprinting her mate (drones always survive it).")
        imprint(drone, "drone")
        if (M.tp.transferItem(M.side.imprinter, M.side.apiary, 1, IMP.out, API.drone) or 0) < 1 then stop("the apiary didn't accept the drone") end
      end
    end
  end
  -- the last look before she goes where she can't come back from
  local no = needs(bee)
  if no then stop("not putting her in the apiary: " .. no) end
  M.fetch(bee, M.side.apiary, API.queen, "bee")
  run.going = "yes"; save()
  local got = collect()
  run.going = "no"; run.lives = run.lives + 1; save()
  idle = idle + 1
  settle()
  say(("Queen %d left %d drones%s. You have %d, the target is %d."):format(run.lives, got.drones, got.princess > 0 and " and a princess" or " but no princess", (drones()), run.target))
end

local GENE = { [0] = "species", "speed", "lifespan", "fertility", "temperature tolerance", "nocturnal", [7] = "humidity tolerance", [8] = "tolerant flyer",
  [9] = "cave dwelling", [10] = "flowers", [11] = "flowering", [12] = "territory", [13] = "effect" }
local function sampleStep(drone)
  putBack(M.side.sampler, SAM.out)
  local no = loadSampler()
  if no then return "out", "No " .. no .. " left in the bees' ME system. Add some, then " .. ON .. "." end
  run.sampling = "yes"; save() -- before he goes in: a restart may not see him there
  M.fetch(drone, M.side.sampler, SAM.bee, "drone")
  local g = sampled()
  local what = g and (GENE[g.chromosome] or "gene " .. tostring(g.chromosome)) or "an unreadable gene"
  local value = g and tostring(g.allele):match("([^%.]*)$") or ""
  local left = drones()
  tell({ held = left })
  say(("Sample %d gave %s (%s). %d drones left."):format(run.sampled, what, value, left))
end

-- sampling stops at this many drones: what's to be kept, and at least one to mate and one over
local function reserve() return math.max(run.keep, 2) end
-- The species a run is for should end with a pristine princess: only those can go on to the Mutatron. If she's ignoble or
-- lost, a marked pristine spare is turned into one. True when there's nothing (more) to do; or why it can't be done
local function pristine(uid) local c = census(uid); return c.pristine or c.noble end
local function ennoble()
  if not (run.make == "yes" and run.route ~= "yes" or run.route == "yes" and run.uid == run.goal) or pristine(run.uid) then return true end
  ending = true
  local st, no = spareFor(run.uid, true)
  ending = false
  if not st then return true, "You have no pristine " .. run.name .. " princess, and " .. no .. ". Once that's done, make " .. run.name .. " again: it then only does this last part." end
  if quit then return false, "quit", "Stopped. " .. CARRY end
  if geneHeld() == "sample" then return false, askTemplate(run.uid, "you have no pristine " .. run.name .. " princess, and a spare " .. st.label .. " can be turned into one.") end
  return false, convert(run.uid, st)
end
-- Nothing here uses up a gene. So if one is gone when a run gets stuck, the player has it, most likely to craft a template:
-- waits up to 10 minutes for it. True when they're all back
local function genesBack(why)
  local function gone()
    local now, t = speciesGenes(), {}
    for uid in pairs(seenGenes) do if not now[uid] then t[#t + 1] = climates and climates[uid] and climates[uid].name or uid end end
    table.sort(t)
    return t
  end
  local t = gone()
  if #t == 0 or quit then return false end
  local what = "The " .. table.concat(t, ", ") .. " gene" .. (#t == 1 and " was" or "s were") .. " in the bees' ME system earlier and can't be found now. Put the sample" .. (#t == 1 and "" or "s") .. " back, or the crafted template" .. (#t == 1 and "" or "s") .. "."
  say(why)
  say("PAUSED: " .. what .. " It goes on by itself then, and waits 10 minutes at most." .. STOPS)
  tell({ need = what })
  wait(600, function() return quit or #gone() == 0 end)
  tell({ need = false })
  if #gone() == 0 then say("Back again."); return true end
  seenGenes = {}
  return false
end
local function step()
  fixes = {}
  if run.sample ~= "yes" then return breedStep() end
  -- a gene just gained: the robot makes its template at once, while there are blank templates
  if geneHeld() == "sample" and M.crafter and blankTemplate() and sampleOf(run.uid) then
    robotCraft(run.uid, run.name, "the " .. run.name .. " gene is held.")
  end
  if geneHeld() then
    local over, how, text = ennoble()
    if not over then return how, text end
    if how then say(how) end
  end
  if geneHeld() then return "done", "Done: you have the " .. run.name .. " species gene, after " .. run.sampled .. " sample" .. (run.sampled == 1 and "" or "s") .. "." end
  local held, _, _, spare = drones()
  tell({ held = held })
  local floor = reserve()
  if quit then return "quit", "Stopped with " .. held .. " drones. " .. CARRY end
  if run.make == "yes" and held <= floor and not mother() then return makeStep() end
  if run.phase == "sample" and held <= floor then
    run.phase = "breed"; save()
    best, idle = held, 0
    say("No species gene yet, and only " .. held .. " drones left: breeding more.")
  elseif run.phase ~= "sample" and held >= run.target then
    run.phase = "sample"; save()
    say("You have " .. held .. " drones: sampling them until " .. floor .. " are left.")
  elseif run.phase ~= "sample" and held > floor then
    local bee, why = mother()
    if bee and why then -- the species sample would make her replaceable, so try for it first
      run.phase = "sample"; save()
      say("Breeding more takes an imprint that could kill the princess (" .. why .. "), so the drones are sampled first, until " .. floor .. " are left.")
    end
  end
  if run.phase == "sample" then return sampleStep(spare) end
  local how, text = breedStep()
  if how ~= "stuck" or held <= floor then return how, text end
  run.phase = "sample"; save()
  fixes = {}
  say(bare(text) .. " For now it samples the drones you have, until " .. floor .. " are left.")
end

---------------------------------------------------------------- every species
-- what the Mutatron itself must meet: some mutations list credits among their conditions
local function conditions(l)
  local t = {}
  for _, c in ipairs(l or {}) do if c:find("^Requires") or c:find("^Occurs") or c:find("^During") then t[#t + 1] = c end end
  return #t > 0 and table.concat(t, " ") or table.concat(l or {}, " ")
end
local function readClimates()
  climates, crosses = {}, {}
  local f = io.open(M.home .. "/bee_mutations.json", "rb")
  if not f then return end
  local n = 0
  local ok, e = pcall(J.each, function() return f:read(4096) end, function(key, v)
    if key == "species" and v.uid then climates[v.uid] = { temperature = v.temperature, humidity = v.humidity, name = v.name } end
    if key == "mutations" and v.resultId then
      crosses[#crosses + 1] = { a = v.aId, b = v.bId, r = v.resultId, when = STRICT[v.resultId] and conditions(v.conditions) or nil, cond = conditions(v.conditions) }
    end
    n = n + 1
    if n % 50 == 0 then M.sleep(0) end
  end)
  f:close()
  local pairsSeen = {}
  local function key(m) return m.a < m.b and m.a .. " " .. m.b or m.b .. " " .. m.a end
  for _, m in ipairs(crosses) do pairsSeen[key(m)] = (pairsSeen[key(m)] or 0) + 1 end
  for _, m in ipairs(crosses) do m.rivals = pairsSeen[key(m)] - 1; if m.rivals == 0 then m.cond = nil end end
  if not ok then say("bee_mutations.json is damaged (" .. (host and "close this run and press F6" or "run beedump") .. " to write it again): " .. tostring(e)) end
end
-- Species with purebred drones and no species sample or template, most drones first: those to do now, and those with too
-- few drones to sample and no princess who can breed more without a risk. Leaves `run` as it found it.
local function todo()
  local sampledAlready, by, list, few = speciesGenes(), {}, {}, {}
  for _, st in ipairs(M.inME(M.DRONE)) do
    local s = st.tag and speciesOf(st)
    if s and s[1] == s[2] and not sampledAlready[s[1]] and not run.skipped:find("," .. s[1] .. ",", 1, true) then
      local x = by[s[1]]
      if not x then x = { uid = s[1], name = tostring(st.label):gsub(" %a+$", ""), drones = 0 }; by[s[1]] = x; list[#list + 1] = x end
      x.drones = x.drones + (st.size or 1)
    end
  end
  table.sort(list, function(a, b) if a.drones ~= b.drones then return a.drones > b.drones end return a.uid < b.uid end)
  local uid, name, was = run.uid, run.name, climate
  for i = #list, 1, -1 do
    local x = list[i]
    if x.drones <= reserve() then
      run.uid, run.name, climate = x.uid, x.name, climates[x.uid]
      local bee, why, pure = mother()
      if not bee or why and pure < 2 and run.risk ~= "yes" then table.insert(few, 1, table.remove(list, i)) end
    end
  end
  run.uid, run.name, climate = uid, name, was
  return list, few
end
-- makes the next species the current one; nil when there's none left
local function nextSpecies()
  local x = todo()[1]
  if not x then return nil end
  run.uid, run.name, run.phase, run.sampled = x.uid, x.name, "breed", 0
  climate, best, idle = climates[x.uid], 0, 0
  save()
  say("")
  say("Next: " .. x.name .. ", with " .. x.drones .. " purebred drones.")
  return true
end
local function names(list)
  local t = {}
  for i, x in ipairs(list) do t[i] = x.name .. " " .. x.drones end
  return table.concat(t, ", ")
end
-- the species still to be crafted into a template by hand
local function toCraft()
  local t = {}
  for uid, kind in pairs(speciesGenes()) do if kind == "sample" then t[#t + 1] = climates[uid] and climates[uid].name or uid end end
  table.sort(t)
  if #t > 0 then say("Sampled, but not crafted into a template yet: " .. table.concat(t, ", ")) end
end
local function tally(s) return select(2, s:gsub("[^,]+", "")) end

---------------------------------------------------------------- a whole route
-- Finds the cheapest steps to the goal's gene. Each step samples a species held or makes one in the Mutatron. A made or
-- sampled species gives drones for the next cross freely; its princess is the last one, so using her takes a template.
-- Gives the steps in order and the templates to craft, or nil, and what's missing.
local CRAFT, SAMPLING = 0.2, 0.3 -- in Mutatron runs
local function planRoute()
  local genes, held = speciesGenes(), {}
  for _, name in ipairs({ M.PRINCESS, M.QUEEN, M.DRONE }) do
    for _, st in ipairs(M.inME(name)) do
      local s = st.tag and speciesOf(st)
      if s and s[1] == s[2] then
        local c = held[s[1]] or { females = 0, drones = 0, name = tostring(st.label):gsub(" %a+$", "") }
        held[s[1]] = c
        if name == M.DRONE then c.drones = c.drones + (st.size or 1)
        elseif name == M.PRINCESS or selfMated(st, s[1]) then
          c.females = c.females + (st.size or 1)
          if name == M.PRINCESS and not ignoble(st) then c.pristine = true end
        end
      end
    end
  end
  local spare, anyDonor = quietly(spareFor, "", true) ~= nil, donor("") ~= nil
  local cost, via = {}, {}
  for uid in pairs(genes) do cost[uid] = 0 end
  -- those that can be sampled as they are
  local uid, name, was, mk = run.uid, run.name, climate, run.make
  run.make = "no"
  for s, c in pairs(held) do
    if not genes[s] and not run.skipped:find("," .. s .. ",", 1, true) then
      local ok = c.drones > reserve()
      if not ok and c.females > 0 then
        run.uid, run.name, climate = s, c.name, climates[s]
        local bee, why, pure = mother()
        ok = bee and (not why or pure > 1 or run.risk == "yes")
      end
      if ok then cost[s], via[s] = SAMPLING, "sample" end
    end
  end
  run.uid, run.name, climate, run.make = uid, name, was, mk
  -- what using a species costs as the princess, and as the drone
  local function asPrincess(x)
    local c = held[x]
    if c and c.pristine and (c.females > 1 or genes[x] == "template") then return 0 end
    local made = via[x] and via[x] ~= "sample"
    return cost[x] and (c and c.pristine or made or spare) and cost[x] + (genes[x] == "template" and 0.1 or CRAFT) or nil
  end
  local function asDrone(y)
    local c = held[y]
    if c and (c.drones > 1 or c.drones > 0 and genes[y] == "template") then return 0 end
    if not genes[y] then return cost[y] end
    return (anyDonor or c and c.drones > 0) and (genes[y] == "template" and 0.1 or CRAFT) or nil
  end
  local function solve()
  local changed, rounds = true, 0
  while changed and rounds < 100 do
    changed, rounds = false, rounds + 1
    for i, m in ipairs(crosses) do
      if i % 100 == 0 then M.sleep(0) end
      if not genes[m.r] then
        local step = 1 + (m.when and 5 or 0) + 0.8 * m.rivals
        for turn = 1, 2 do
          local x, y = m.a, m.b
          if turn == 2 then x, y = y, x end
          local p, d = asPrincess(x), asDrone(y)
          local total = p and d and step + p + d
          if total and x ~= m.r and y ~= m.r and (not cost[m.r] or total < cost[m.r] - 1e-9) then
            cost[m.r], via[m.r], changed = total, { m = m, x = x, y = y }, true
          end
        end
      end
    end
  end
  end
  solve()
  if not cost[run.goal] and not spare then -- is a pristine spare all that's missing?
    spare = true; solve()
    if cost[run.goal] then
      local need, seen, can = {}, {}, {}
      local function look(u)
        if seen[u] or genes[u] or not via[u] or via[u] == "sample" then return end
        seen[u] = true
        local x, c = via[u].x, held[via[u].x]
        if (asPrincess(x) or 0) > 0 and (genes[x] or via[x] == "sample") and not (c and c.pristine) then need[#need + 1] = nameOf(x) .. (c and c.females > 0 and " (ignoble)" or " (none left)") end
        look(x); look(via[u].y)
      end
      look(run.goal)
      for u, c in pairs(held) do
        if c.pristine and (c.females > 1 or genes[u] == "template") and not ((near.spare or "") .. ","):find(u .. ",", 1, true) then can[#can + 1] = nameOf(u) end
      end
      table.sort(can)
      local t = marked()
      for i, u in ipairs(t) do t[i] = nameOf(u) end
      return nil, "The route to " .. run.goalName .. " needs a spare pristine princess, to turn into: " .. table.concat(need, ", ") .. ". (Ignoble ones mostly die in the Mutatron.)\n"
        .. (#t > 0 and "Your spare species, " .. table.concat(t, ", ") .. ", " .. (#t == 1 and "has" or "have") .. " no pristine princess beyond the last one, which is kept. Add more of them, or to choose another species, " or "You haven't said which species' princesses may be used up as spares. To choose, ")
        .. chooseSpares(#t > 0) .. ". Then " .. (saved and ON or "start the route again") .. ".\n" .. (#can > 0 and "You have pristine princesses to spare of: " .. table.concat(can, ", ") .. "." or "No other species you have has one to spare, so add at least 2 pristine princesses of any species.")
    end
    spare = false
  end
  if not cost[run.goal] then
    -- the species on the way that can't be had
    local seen, lack, level = { [run.goal] = true }, {}, { run.goal }
    while #level > 0 and #lack == 0 do
      local nextLevel = {}
      for _, r in ipairs(level) do
        local any = false
        for _, m in ipairs(crosses) do if m.r == r then
          any = true
          for _, s in ipairs({ m.a, m.b }) do if not cost[s] and not seen[s] then seen[s] = true; nextLevel[#nextLevel + 1] = s end end
        end end
        if not any then
          local c = held[r]
          lack[#lack + 1] = nameOf(r) .. (c and (c.drones == 0 and " drones (you only have princesses)" or c.females == 0 and " princesses (you only have drones)" or " (you have too few to breed more safely)") or "")
        end
      end
      level = nextLevel
    end
    table.sort(lack)
    return nil, "There's no route to " .. run.goalName .. " from the bees you have." .. (#lack > 0 and " Missing: " .. table.concat(lack, ", ") .. "." or " A parent on the way has a single princess and too few drones to sample.")
      .. (spare and "" or " You also have no spare princess to replace a used-up parent with: to choose spares, " .. chooseSpares() .. ".")
  end
  local steps, done, craft, crafted = {}, {}, {}, {}
  local function template(x) if genes[x] ~= "template" and not crafted[x] then crafted[x] = true; craft[#craft + 1] = nameOf(x); return true end end
  local function visit(r)
    if done[r] or genes[r] then return end
    done[r] = true
    local v = via[r]
    if v == "sample" then steps[#steps + 1] = { uid = r, sample = true, drones = held[r].drones } return end
    local o = { uid = r, x = v.x, y = v.y, m = v.m }
    if asPrincess(v.x) > 0 then visit(v.x); if template(v.x) then o.craft = v.x end end
    if asDrone(v.y) > 0 then visit(v.y); if genes[v.y] and template(v.y) then o.craft2 = v.y end end
    steps[#steps + 1] = o
  end
  visit(run.goal)
  -- with the robot, every species gained on the way gets its template too, not only those the route needs
  if M.crafter then
    local seen = {}
    for _, n in ipairs(craft) do seen[n] = true end
    for _, o in ipairs(steps) do local n = nameOf(o.uid); if not seen[n] then seen[n] = true; craft[#craft + 1] = n end end
  end
  if host then
    local l = {}
    for i, o in ipairs(steps) do l[i] = (o.sample and "sample " or "make ") .. nameOf(o.uid) end
    tell({ steps = l, craft = craft, robot = M.crafter ~= nil })
  end
  return steps, craft
end
-- the warning for a pair that can give several bees
local function gamble(name, others, p, what)
  M.warn(("CAREFUL: %s gives %s only about %d%% of the time, and otherwise %s. Every try uses up a princess and a drone. To cross it yourself instead, %s."):format(what, name, p, others,
    host and 'cancel and pick "By hand"' or saved and "type: beeloop hand" or "add hand to the command"))
end
local function rivalNames(m)
  local t = {}
  for _, o in ipairs(crosses) do if o.r ~= m.r and (o.a == m.a and o.b == m.b or o.a == m.b and o.b == m.a) then t[#t + 1] = nameOf(o.r) end end
  return table.concat(t, " or ")
end
local function showRoute(steps, craft)
  local makes = 0
  for i, s in ipairs(steps) do
    if s.sample then say(("%2d  sample %s (you have %d drone%s)"):format(i, nameOf(s.uid), s.drones, s.drones == 1 and "" or "s"))
    else
      makes = makes + 1
      local t = {}
      for _, c in ipairs({ s.craft or false, s.craft2 or false }) do if c then t[#t + 1] = "needs the " .. nameOf(c) .. " template" end end
      if s.m.rivals > 0 then t[#t + 1] = "can also give " .. rivalNames(s.m) end
      if s.m.when then t[#t + 1] = "AT THE MUTATRON: " .. s.m.when end
      say(("%2d  make %s: %s princess + %s drone%s"):format(i, nameOf(s.uid), nameOf(s.x), nameOf(s.y), #t > 0 and " (" .. table.concat(t, "; ") .. ")" or ""))
    end
  end
  for i, s in ipairs(steps) do
    local p = s.m and s.m.rivals > 0 and odds(s.m) or 100
    if p < 100 then
      if run.hand == "yes" then M.warn(("BY HAND: step %d. It gets the %s + %s pair ready, and you cross it."):format(i, nameOf(s.x), nameOf(s.y))); makes = makes - 1
      else gamble(nameOf(s.uid), rivalNames(s.m), p, "step " .. i) end
    end
  end
  say(("%d step%s, %d in the Mutatron: at least %d mB mutagen. About %d blank samples."):format(#steps, #steps == 1 and "" or "s", makes, makes * M.MUTAGEN, #steps * 13))
  if M.crafter and #craft > 0 then
    local n = 0
    for _, st in ipairs(M.inME(M.TEMPLATE)) do if not (st.tag and N.geneInfo(M.nbtOf(st))) then n = n + (st.size or 1) end end
    if n < #craft then say(("You have %d blank Genetic Templates for %d templates: if they run out, it may pause for you to craft one."):format(n, #craft)) end
  end
  say(#craft > 0 and (M.crafter and "The robot crafts: " or "It pauses for you to craft: ") .. table.concat(craft, ", ") .. (#craft == 1 and " template." or " templates.") or "No templates to craft on the way.")
end
-- sets the next step up; or how and why the route is over
local function nextStep()
  if speciesGenes()[run.goal] then
    return "done", "Route finished: you have the " .. run.goalName .. " gene" .. (pristine(run.goal) and " and a pristine princess" or ", but no pristine princess") .. ". " .. tally(run.got) .. " species gained on the way."
  end
  run.runs, run.lost, run.spent = 0, 0, 0 -- the limits are for each step
  fixes = {}
  local steps, no = planRoute()
  if not steps then run.uid = ""; save(); return "stuck", no end
  local s = steps[1]
  run.uid, run.name, run.make, run.phase = s.uid, nameOf(s.uid), s.sample and "no" or "yes", "breed"
  run.sampled = 0
  climate, best, idle = climates[s.uid], 0, 0
  save()
  say("")
  say(("%s %s%s."):format(s.sample and "Sampling" or "Next species:", run.name, #steps > 1 and ", " .. #steps - 1 .. " more after it to " .. run.goalName or ""))
end

---------------------------------------------------------------- starting
-- the species whose name is, or starts with, what was typed, from the bees held
local function find(q)
  q = q:lower()
  local hits, n, exact, mixed = {}, 0, nil, nil
  for _, name in ipairs({ M.PRINCESS, M.QUEEN, M.DRONE }) do
    for _, st in ipairs(M.inME(name)) do
      local label = tostring(st.label):gsub(" %a+$", "")
      local byUid = st.tag and q:find("%.") and speciesOf(st) -- beeplan gives the UID: two species can share a name
      if byUid and byUid[1] == byUid[2] and tostring(byUid[1]):lower() == q then return label, byUid[1] end
      if st.tag and label:lower():sub(1, #q) == q then
        local g = genome(st)
        if g and g[0] and g[0][1] ~= g[0][2] then mixed = label -- which of the two it's named after isn't known
        elseif g and g[0] then
          if label:lower() == q then exact = { label, g[0][1] } end
          if not hits[label] then hits[label] = g[0][1]; n = n + 1 end
        end
      end
    end
  end
  if exact then return exact[1], exact[2] end
  if n == 0 and mixed then stop("you only have hybrids of " .. mixed .. ": it takes one purebred bee to start from") end
  if n == 0 then stop("no bee starting with \"" .. q .. "\" in the bees' ME system") end
  if n > 1 then
    local l = {}
    for k in pairs(hits) do l[#l + 1] = k end
    table.sort(l)
    stop("which one? " .. table.concat(l, ", "))
  end
  return next(hits)
end
local function climateOf(uid)
  local f = io.open(M.home .. "/bee_mutations.json", "rb")
  if not f then return nil end
  local hit
  pcall(J.each, function() return f:read(4096) end, function(key, v)
    if key == "species" and v.uid == uid then hit = { temperature = v.temperature, humidity = v.humidity }; error("found", 0) end
  end)
  f:close()
  return hit
end

-- the species to make, from its name, the start of it, or its uid
local function findResult(q)
  q = q:lower()
  local exact, start = {}, {}
  for uid, c in pairs(climates) do
    local n = tostring(c.name):lower()
    if uid:lower() == q then return c.name, uid end
    if n == q then exact[#exact + 1] = uid elseif n:sub(1, #q) == q then start[#start + 1] = uid end
  end
  local l = #exact > 0 and exact or start
  table.sort(l)
  if #l == 0 then stop("no species starting with \"" .. q .. "\" in bee_mutations.json") end
  if #l > 1 then
    for i, uid in ipairs(l) do l[i] = nameOf(uid) .. " (" .. uid .. ")" end
    stop("which one? Two with the same name can be told apart by typing what's in brackets: " .. table.concat(l, ", "))
  end
  return nameOf(l[1]), l[1]
end

local hand -- "yes" or "no" when it's asked for
local words, opt, dry, redo, sample, risk, make, restore, mark, route, tmpl = {}, {}, false, false, false, false, false, false, false, false, false
for _, a in ipairs({ ... }) do
  local k, v = a:match("^(%a+)=(%d+)$")
  if k then opt[k] = tonumber(v) elseif a == "dry" then dry = true elseif a == "setup" then redo = true elseif a == "sample" then sample = true elseif a == "risk" then risk = true elseif a == "hand" then hand = "yes" elseif a == "nohand" then hand = "no"
  elseif a == "route" and #words == 0 then route, sample = true, true
  elseif a == "restore" and #words == 0 then restore = true elseif a == "spare" and #words == 0 then mark = true
  elseif a == "template" and #words == 0 then tmpl = true
  elseif a == "make" and #words == 0 then make, sample = true, true else words[#words + 1] = a end
end

local ok, e = xpcall(function()
  for k in pairs(opt) do if k ~= "lose" and k ~= "keep" and k ~= "tries" and k ~= "spares" then stop("there's no option " .. k .. "=: only lose=, keep=, tries= and spares=") end end
  near = not redo and readFile("beeloop.cfg") or setup()
  if redo then return end
  if mark then
    readClimates()
    local t = {}
    for q in table.concat(words, " "):gmatch("[^,]+") do
      q = q:match("^%s*(.-)%s*$")
      if q ~= "" and q:lower() ~= "none" then local _, uid = findResult(q); t[#t + 1] = uid end
    end
    if #words > 0 then near.spare = table.concat(t, ","); writeFile("beeloop.cfg", near) end
    local l = marked()
    for i, uid in ipairs(l) do l[i] = nameOf(uid) end
    say("Spare species, whose princesses may be used up: " .. (#l > 0 and table.concat(l, ", ") or "none. For example: beeloop spare ocean, forest"))
    return
  end
  if tmpl then
    readClimates()
    if M.look({ loose = true }) > 0 then stop("fix those first") end
    if not M.crafter then stop("no robot to craft with: run beecheck to see what's missing") end
    run = { crafted = 0, uid = "", name = "" }
    local genes, want, q = speciesGenes(), {}, table.concat(words, " ")
    if q == "" then stop("which? For example: beeloop template ocean, forest   or: beeloop template all") end
    if q:lower() == "all" then for uid, kind in pairs(genes) do if kind == "sample" then want[#want + 1] = uid end end
    else for p in q:gmatch("[^,]+") do p = p:match("^%s*(.-)%s*$"); if p ~= "" then local _, uid = findResult(p); want[#want + 1] = uid end end end
    table.sort(want, function(a, b) return nameOf(a) < nameOf(b) end)
    local todo = {}
    for _, uid in ipairs(want) do
      if genes[uid] == "template" then say("The " .. nameOf(uid) .. " template is held already.")
      elseif not genes[uid] then say("No " .. nameOf(uid) .. " sample is held.")
      else todo[#todo + 1] = uid end
    end
    if #todo == 0 then say("Nothing to craft."); return end
    local l = {}; for i, uid in ipairs(todo) do l[i] = nameOf(uid) end
    say("The robot crafts " .. #todo .. " template" .. (#todo == 1 and "" or "s") .. ": " .. table.concat(l, ", ") .. ". The samples and the utility template are kept.")
    if dry then return end
    for i, uid in ipairs(todo) do
      if not robotCraft(uid, nameOf(uid), "") then stop("add blank Genetic Templates, then type the same command again") end
      if quit and i < #todo then say("Stopped: " .. i .. " of " .. #todo .. " templates crafted. Type the same command for the rest."); return end
    end
    say("Done: " .. run.crafted .. " template" .. (run.crafted == 1 and "" or "s") .. " crafted.")
    return
  end
  local old = readFile("beeloop.state")
  local target = tonumber(words[#words])
  if target then table.remove(words) end
  local name = table.concat(words, " ")
  if route and name == "" then stop("a route to what? For example: beeloop route ocean 20") end
  if restore and sample then stop("restore doesn't sample: its gene is already in the template") end
  if restore and name == "" then stop("restore what? For example: beeloop restore ocean 20") end
  if make and name == "" then stop("make what? For example: beeloop make ocean 20") end
  if name == "" and not old then stop("usage: beeloop <bee> <drones>   options: sample lose=1 keep=1 risk dry\n   or: beeloop make <bee> <drones>\n   or: beeloop route <bee> <drones>\n   or: beeloop restore <bee> <drones>\n   or: beeloop spare <bee>, <bee>\n   or: beeloop template <bee>, <bee>") end
  if name ~= "" and not target then stop("how many drones? For example: beeloop " .. name .. " 20") end

  if name == "" and sample and old.sample ~= "yes" then old.sample, old.keep = "yes", 5 end
  local all = name:lower() == "all"
  if all and not sample then stop("all only works for sampling: beeloop all " .. target .. " sample") end
  if M.look({ loose = true, tidy = old ~= nil and not dry, sampler = sample or name == "" and old.sample == "yes", mutatron = make or route or name == "" and (old.make == "yes" or old.route == "yes") }) > 0 then stop("fix those first") end
  if name == "" then
    run, saved = old, true
    for _, k in ipairs({ "target", "keep", "lose", "lost", "lives", "sampled", "total", "runs", "tries", "spent", "spares", "wrong" }) do run[k] = tonumber(run[k]) or 0 end
    if run.spares == 0 then run.spares = 5 end -- a run saved by an older version
    run.target = target or run.target
  else
    if old and old.going ~= "no" then stop("a run of " .. tostring(old.name) .. " isn't finished, and its queen may still be in the apiary: " .. (host and "press Carry on first" or "type beeloop first, to finish it")) end
    local label, uid
    if all then label, uid = "every species", "" elseif make or restore or route then readClimates(); label, uid = findResult(name) else label, uid = find(name) end
    run = { name = label, uid = uid, target = target, keep = sample and 5 or 1, lose = route and 3 or 1, lost = 0, lives = 0, going = "no",
      sample = sample and "yes" or "no", phase = "breed", sampling = "no", sampled = 0,
      all = all and "yes" or "no", skipped = ",", got = ",", total = 0, risk = "no",
      make = make and "yes" or "no", runs = 0, tries = 3, mutating = "no", wrong = 0, hand = "no", handing = "no",
      route = route and "yes" or "no", goal = uid, goalName = label, restore = restore and "yes" or "no", restoring = "no", spent = 0, spares = 5 }
  end
  for k, v in pairs(opt) do run[k] = v end
  if risk then run.risk = "yes" end
  if hand then run.hand = hand; if hand == "no" then run.handing = "no" end end
  tell({ run = run })
  all, make, route = run.all == "yes", run.make == "yes", run.route == "yes"
  if route and name ~= "" then run.uid = "" end
  local only = false -- is a pristine princess all that's missing?
  if name ~= "" and (route or make) and speciesGenes()[run.goal] and not pristine(run.goal) then
    local st, no = spareFor(run.goal, true)
    if st then only = st; run.uid = run.goal
    else say("You have no pristine " .. run.goalName .. " princess, and " .. no .. ".") end
  end
  if run.sample == "yes" then
    if run.target <= reserve() then stop("to sample, the number of drones has to be above " .. reserve() .. ", as that many are always kept") end
    if name ~= "" and route and speciesGenes()[run.goal] and not only then say("The " .. run.goalName .. " species " .. speciesGenes()[run.goal] .. " is there already, so there's nothing to do."); return end
    if name ~= "" and not all and geneHeld() and not only then say("The " .. run.name .. " species " .. geneHeld() .. " is there already, so there's nothing to do."); return end
  end
  if all or (make or route) and not climates then readClimates() end
  if climates then climate = climates[run.uid] else climate = climateOf(run.uid) end
  if not climate and not all and not route then say("No climate for " .. run.name .. " in bee_mutations.json, so every princess is imprinted. " .. (host and "To fix that, cancel and press F6." or "To fix that, run beedump.")) end

  local _, _, has = M.utility(M.template)
  local lacks = {}
  for c, what in pairs({ [1] = "speed", [11] = "flowering", [12] = "territory" }) do if not has[c] then lacks[#lacks + 1] = what end end
  table.sort(lacks)
  if #lacks > 0 then say("The template has no " .. table.concat(lacks, ", ") .. " gene, so the drones may not all stack.") end

  say("")
  if name == "" and not dry then
    say("Carrying on with " .. (route and run.uid == "" and "the route to " .. run.goalName or run.name) .. (all and " and the species after it" or route and run.uid ~= "" and " on the way to " .. run.goalName or "") .. ", up to " .. run.target .. " drones each. First it empties the machines.")
    ask()
    save()
    recover()
  end
  if all then
    local list, few = todo()
    local blanks = 0
    for _, st in ipairs(M.inME(M.BLANK)) do blanks = blanks + (st.size or 1) end
    say(#list .. " species to sample: " .. (#list > 0 and names(list) or "none"))
    if #few > 0 then say(#few .. " left out, with too few drones and no princess who can breed more without risking the species: " .. names(few)) end
    say(("Each species is sampled until %d drones are left, then bred back up to %d where possible, until its species gene turns up."):format(reserve(), run.target))
    say(("That takes about 13 blank samples and 13 labware per species: about %d in all. You have %d blank samples."):format(#list * 13, blanks))
    say(("At most %d princess%s may die in the Imprinter, over all species" .. (host and "" or " (lose=)") .. "%s."):format(run.lose, run.lose == 1 and "" or "es", run.risk == "yes" and ", even the last of a species" or ", and never the last of a species"))
    toCraft()
  elseif only then
    say("You have the " .. run.goalName .. " gene, but no pristine princess. A spare " .. only.label .. " is turned into one: 20% chance she dies, then the next spare is used, " .. run.spares .. " at most.")
    if geneHeld() == "sample" then say(firstCraft(run.goalName)) end
  elseif route then
    local steps, craft = planRoute()
    if not steps then say(craft); if name ~= "" then tell({ result = "nothing", text = craft, fixes = buttons() }); return end
    else
      say("Route to " .. run.goalName .. ":")
      showRoute(steps, craft)
      say(("Each species is bred to %d drones and sampled before the next one. After each step the route is worked out again."):format(run.target))
      say(("Limits for each step: %d princess%s lost in the Imprinter%s, %d Mutatron runs%s, %d spare princesses%s."):format(run.lose, run.lose == 1 and "" or "es", host and "" or " (lose=)", run.tries, host and "" or " (tries=)", run.spares, host and "" or " (spares=)"))
      say("Ignoble princesses are only used to breed drones. If there's no pristine " .. run.goalName .. " princess at the end, a pristine spare is turned into one.")
    end
  else
    local held, drone, ready = drones()
    local bee, why = mother()
    say(("%s: you have %d purebred drones, the target is %d. " .. (run.keep == 1 and "The last one is" or "The last " .. run.keep .. " are") .. " never used up."):format(run.name, held, run.target))
    if make and not bee and held <= reserve() and run.handing ~= "yes" then
      local o, no = pair()
      if o then
        local byHand = run.hand == "yes" and o.odds < 100
        say(("Made from: %s + %s." .. (byHand and "" or " Both are used up, with 5,000 mB mutagen and a labware.")):format(o.princess and o.princess.label or nameOf(o.x) .. " Princess", o.drone and o.drone.label or o.newDrone and nameOf(o.y) .. " Drone" or "the drone in the Mutatron"))
        if o.newPrincess then say("You have no pristine " .. nameOf(o.x) .. " princess, so a spare " .. o.newPrincess.label .. " is turned into one first.") end
        if o.newDrone then say("You have no " .. nameOf(o.y) .. " drone, so " .. o.newDrone.label .. " is turned into one first.") end
        if byHand then M.warn("BY HAND: this pair can also give " .. table.concat(o.rivals, " or ") .. ", so it's made ready and you cross it.")
        elseif o.odds < 100 then gamble(run.name, table.concat(o.rivals, " or "), o.odds, "this pair")
        elseif #o.rivals > 0 then say("This pair can also give " .. table.concat(o.rivals, " or ") .. ", but only on its own date.") end
        if o.when and not byHand then say("The Mutatron itself must meet this pair's conditions: " .. o.when .. " Without them it refuses the princess.") end
        if o.ask then say(firstCraft(nameOf(o.ask)):sub(1, -2) .. ", as " .. (o.lost and "there is none left." or "this uses up the last one.")) end
        if not byHand then say(("It runs the Mutatron at most %d times" .. (host and "" or " (tries=)") .. "."):format(run.tries)) end
        if #no > 0 then say("Other pairs that won't do:\n  " .. no) end
      else
        local text = "No pair to make " .. run.name .. " from:\n  " .. (no ~= "" and no or "no mutation gives it")
        say(text); tell({ result = "nothing", text = text, fixes = buttons() }); return
      end
    end
    local back, no
    if not make and not bee and (restore or geneHeld()) then
      if geneHeld() then back, no = spareFor(run.uid) else no = "no " .. run.name .. " sample or template to make one with" end
      if not back and restore then
        local text = "You have no " .. run.name .. " princess, and " .. no .. "."
        say(text); tell({ result = "nothing", text = text, fixes = buttons() }); return
      end
      if back and geneHeld() == "sample" then say(firstCraft(run.name)) end
    end
    say("First bee: " .. (back and "a spare " .. back.label .. ", turned into " .. run.name .. (" (%d%% chance she dies; %d spares at most)"):format(ignoble(back) and 40 or 20, run.spares) or bee and bee.label .. (why and ", to be imprinted: " .. why or ", fine as she is") or make and (held <= reserve() and "the new queen" or "none yet, your drones are sampled first") or "none, as you have no " .. run.name .. " princess" .. (sample and held > reserve() and ": it only samples the drones you have" or "")))
    if bee and bee.name == M.PRINCESS then say("Her mate: " .. (drone and drone.label .. (ready and ", fine as he is" or ", to be imprinted") or "none")) end
    if make and not bee and held <= reserve() then say("If the new queen needs an imprint, which could kill her, she only gets it if she could be made again.") end
    say(("At most %d princess%s may die in the Imprinter%s%s."):format(run.lose, run.lose == 1 and "" or "es", host and "" or " (lose=)", run.lost > 0 and "; " .. run.lost .. " already did" or ""))
    if run.risk ~= "yes" and not make then say("It never risks the last " .. run.name .. " princess, unless you have a template to get her back with.") end
    if run.sample == "yes" then
      say(("Then it samples drones until %d are left, and breeds more, until the species gene turns up: a 1 in 13 chance per drone."):format(reserve()))
      say("Each sample uses up the drone, a blank sample and a labware.")
    end
  end
  if name ~= "" and not (all or make or route or only) then -- no use in asking when the first step can't be done
    local held, _, _ = drones()
    local bee = mother()
    local no
    if not bee and not (geneHeld() and quietly(spareFor, run.uid)) and held <= (sample and reserve() or -1) then no = true
    elseif not bee and not sample and not (geneHeld() and quietly(spareFor, run.uid)) then no = held < run.target or restore
    elseif bee and bee.name == M.PRINCESS and not sample and held > 0 and held <= run.keep and held < run.target and geneHeld() ~= "template" then no = true end
    if no then
      fixes = {}
      local text
      if bee then text = tooFew(held, run.keep)
      elseif geneHeld() then text = select(2, spareFor(run.uid)); text = "It can't start: " .. text .. "."
      else text = "It can't start: there's no " .. run.name .. " princess or queen to breed. Put one in the bees' ME system first." end
      say(text); tell({ result = "nothing", text = text, fixes = buttons() })
      return
    end
  end
  if dry then say("Dry run: nothing was moved."); return end
  if name ~= "" then
    ask()
    save()
    recover()
  end
  local how, text
  if all and run.uid == "" and not nextSpecies() then how, text = "done", "Nothing to sample." end
  if route and run.uid == "" then how, text = nextStep() end
  while not how do
    local before = run.sampled
    how, text = step()
    if how == "stuck" and genesBack(text) then how, text = nil, nil end
    run.total = run.total + run.sampled - before
    if route and how == "done" or route and how == "stuck" and run.make ~= "yes" then
      say(text)
      local k = how == "done" and "got" or "skipped"
      run[k] = run[k] .. run.uid .. ","; save()
      repeat how, text = nextStep() until how ~= "stuck" or not genesBack(text)
    elseif route and how == "stuck" then
      run.uid = ""; text = text .. "\nTo go on, " .. (host and "press Carry on" or "type beeloop") .. ": the limits start again, and the route is worked out again with the bees you have then."
    end
    if all and (how == "done" or how == "stuck") then
      say(text)
      local k = how == "done" and "got" or "skipped"
      run[k] = run[k] .. run.uid .. ","; save()
      how = nil
      if not nextSpecies() then
        how, text = "done", ("\nFinished: %d species gene%s gained from %d drones."):format(tally(run.got), tally(run.got) == 1 and "" or "s", run.total)
        local skipped = {}
        for uid in run.skipped:gmatch("[^,]+") do skipped[#skipped + 1] = nameOf(uid) end
        if #skipped > 0 then
          text = text .. " Skipped, for the reasons above: " .. table.concat(skipped, ", ") .. ". To try those again, " .. (host and 'press "Sample every missing one" in the Checklist.' or "type the same command" .. (run.lost >= run.lose and " with a higher lose=" or "") .. ".")
        end
      end
    end
  end
  putBack(M.side.imprinter, IMP.template)
  if how == "done" then forget("beeloop.state") else save() end
  tell({ result = how, text = text, fixes = buttons(how == "done") })
  say(text)
  if run.sample == "yes" and how ~= "done" then say(((all or route) and run.total or run.sampled) .. " drones sampled so far" .. (all and ", " .. tally(run.got) .. " species genes gained." or ".")) end
  if all and how == "done" then toCraft()
  elseif run.sample == "yes" and how == "done" and not route and geneHeld() == "sample" then say("Tip: crafted into a copy of your utility template, the sample can turn a spare princess into " .. run.name .. " if you ever lose yours.") end
  if run.lives > 0 then say(run.lives .. " queen" .. (run.lives == 1 and "" or "s") .. " bred" .. (route and "." or ", " .. run.lost .. " princess" .. (run.lost == 1 and "" or "es") .. " lost in the Imprinter.")) end
end, function(x) return type(x) == "table" and x or { why = debug.traceback(tostring(x)) } end)
M.clearConfig()
if not ok then
  if e.calm then say(e.why) else say("STOPPED: " .. tostring(e.why or e.reason)) end
  tell({ fixes = buttons(), result = e.calm and "cancelled" or "error", text = tostring(e.why or e.reason) })
  if saved and not dry and not host and not tostring(e.why):find(ON, 1, true) then say("Once that's fixed, carry on with: beeloop") end
end
M.closeLog()
for _, n in ipairs({ "json", "inflate", "nbt", "machines" }) do package.loaded[n], package.preload[n] = nil, nil end
