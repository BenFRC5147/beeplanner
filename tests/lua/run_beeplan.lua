-- Runs the bundled oc/beeplan.lua against a fake GPU, keyboard and filesystem, with real
-- beedump files, and writes what the screen shows to <outDir>/screen_*.txt.
-- usage: lua tests/lua/run_beeplan.lua <outDir> [mutations.json stock.json genes.json]
local outDir = assert(arg[1], "usage: run_beeplan.lua <outDir> [mutations stock genes]")
os.execute('mkdir -p "' .. outDir .. '"')
local function cp(src, dst)
  local f = assert(io.open(src, "rb")); local s = f:read("*a"); f:close()
  f = assert(io.open(dst, "wb")); f:write(s); f:close()
end
cp(arg[2] or "tests/fixtures/real_mutations.json", outDir .. "/bee_mutations.json")
cp(arg[3] or "tests/fixtures/real_stock.json", outDir .. "/bee_stock.json")
cp(arg[4] or "tests/fixtures/real_genes.json", outDir .. "/bee_genes.json")
os.remove(outDir .. "/beeplan.state")

local fails, checks = 0, 0
local function check(cond, what)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL: " .. what) end
end

local rig = dofile("tests/mock/rig.lua")(outDir, { W = tonumber(os.getenv("BP_W")), H = tonumber(os.getenv("BP_H")) })
local key, typeText, shot, say, shots = rig.key, rig.type, rig.shot, rig.say, rig.shots

-- the script: an empty start, a search, add two targets, move down the route, a product search
shot("start")
typeText("xeno")
shot("search")
key(13, 28) -- Enter picks the first suggestion
shot("xenon")
key(0, 208); key(0, 208)
shot("step3")
typeText("?neutron")
shot("products")
key(0, 211) -- Del clears what was typed
typeText("@95F 90%")
key(13, 28)
shot("climate")
typeText("@cold")
key(13, 28)
shot("cold")
key(0, 211) -- Del: any climate again
shot("closed")
rig.push({ "touch", "screen", 3, 2 }) -- the Plan button
shot("back")
key(0, 211) -- Delete removes the target
say("Stranger", "!bee xenon")
say("Tester", "!bee xeno")
say("Tester", "!bee next")
say("Tester", "!bee route")
say("Tester", "!bee climate 35C 90%")
say("Tester", "!bee clear")

local chunk = assert(loadfile("oc/beeplan.lua"))
local t0 = os.clock()
local abs = outDir:sub(1, 1) == "/" and outDir or (os.getenv("PWD") .. "/" .. outDir)
-- the other views: by button, by typing, by clicking what's on the screen
local function click(text, nth) -- clicks the nth place that shows this text
  rig.push(function()
    local left = nth or 1
    local y = 0
    for line in (rig.screen() .. "\n"):gmatch("(.-)\n") do
      y = y + 1
      local at = 1
      while true do
        local i, j = line:find(text, at, true)
        if not i then break end
        left = left - 1
        if left == 0 then table.insert(rig.queue, 1, { "touch", "screen", package.loaded.unicode.len(line:sub(1, i)), y }) return end
        at = j + 1
      end
    end
    check(false, "nothing to click: " .. text)
  end)
end
click(" Biomes ")
shot("biomes")
click("2. Hot/Arid")
shot("hotarid_row")
key(0, 211)
click(" Hellish")
click(" Damp")
shot("hellishdamp")
click(" Any ", 2)
click(" Hot ")
click(" Any ", 1)
click(" Normal ", 2) -- the humidity
shot("anynormal")
rig.push({ "scroll", "screen", 5, 20, -1 })
rig.push({ "scroll", "screen", rig.W - 5, 20, -1 })
key(0, 209)
shot("biomes_scrolled")
key(9, 15) -- Tab
shot("checklist")
click(" Missing ")
shot("missing")
click(" All species ")
click(" Any ")
shot("all")
key(0, 209); key(0, 205); key(0, 208)
shot("all2")
rig.push({ "scroll", "screen", 5, 20, 1 })
typeText("`xeno")
shot("filtered")
rig.push(function() rig.mtimes[(outDir:sub(1, 1) == "/" and outDir or (os.getenv("PWD") .. "/" .. outDir)) .. "/bee_stock.json"] = 40 end)
rig.push({ "idle" })
shot("filtered_reloaded")
click("Plan a route to")
shot("planned")
key(0, 211)
typeText("@hel")
key(13, 28)
shot("athel")
click(" Plan ")

-- a half-copied stock file shows an error, and the planner recovers once the file is whole
typeText("xeno"); key(13, 28)
local whole
rig.push(function()
  local f = io.open(abs .. "/bee_stock.json", "rb"); whole = f:read("*a"); f:close()
  f = io.open(abs .. "/bee_stock.json", "wb"); f:write(whole:sub(1, 5000)); f:close()
  rig.mtimes[abs .. "/bee_stock.json"] = 50
end)
rig.push({ "idle" })
shot("badfile")
rig.push(function() local f = io.open(abs .. "/bee_stock.json", "wb"); f:write(whole); f:close() end)
for _ = 1, 5 do rig.push({ "idle" }) end
shot("recovered")
rig.push({ "touch", "screen", 20, 12 }) -- the fourth step in the list
shot("clicked")
key(0, 211)
-- conditions: which ones the Mutatron needs
typeText("kevlar"); key(13, 28)
for _ = 1, 80 do key(0, 208) end
shot("strict")
key(0, 211)

local ok, e = pcall(chunk, abs)
check(ok, "beeplan ran: " .. tostring(e))
collectgarbage()
print(("%s: beeplan ran in %.2fs CPU, %d GPU calls, peak-ish memory %d KB after the run"):format(_VERSION, os.clock() - t0, rig.calls, math.floor(collectgarbage("count"))))

check(shots.start and shots.start:find("Targets: none yet", 1, true), "start screen asks for a target")
check(shots.search and shots.search:find("Xenon", 1, true), "typing 'xeno' suggests Xenon")
check(shots.xenon and shots.xenon:find("Route: %d+ steps"), "Xenon gets a route")
check(shots.xenon and shots.xenon:find("Step 1:", 1, true), "the first step is shown in detail")
check(shots.xenon and shots.xenon:find("✓ 1 condition", 1, true) and shots.xenon:find("Not needed in the Mutatron", 1, true), "a condition the Mutatron ignores")
check(shots.strict and shots.strict:find("needs 1 condition", 1, true) and shots.strict:find("! Requires Epic Elemental", 1, true) and shots.strict:find("right under", 1, true), "a condition the Mutatron needs")
do -- loop.lua keeps its own copy of the list
  local f = io.open("oc/plan/loop.lua"); local s = f:read("*a"); f:close()
  local n, C = 0, dofile("oc/beecore.lua")
  for u in s:match("local STRICT = (%b{})"):gmatch('%["(.-)"%]') do n = n + 1; check(C.STRICT[u], "strict in both: " .. u) end
  for _ in pairs(C.STRICT) do n = n - 1 end
  check(n == 0, "the two lists of strict species match")
end
check(shots.step3 and shots.step3:find("Step 3:", 1, true), "Down moves to step 3")
check(shots.products and shots.products:find("makes", 1, true), "? searches products")
local st = io.open(outDir .. "/beeplan.state"); local state = st and st:read("*a") or ""; if st then st:close() end
check(shots.badfile and shots.badfile:find("couldn't read the bee files: bee_stock.json", 1, true), "a half-copied file is reported")
check(shots.recovered and shots.recovered:find("Step 1:", 1, true), "the planner recovers when the file is whole")
check(shots.clicked and shots.clicked:find("Step 4:", 1, true), "a click selects a step")
check(state == "", "Delete and !bee clear leave no targets saved: " .. state)

local chatText = table.concat(rig.chat, "\n")
local cf = io.open(outDir .. "/chat.txt", "w"); cf:write(chatText); cf:close()
check(#rig.chat == 5, "chat answered the linked player only: " .. #rig.chat .. " replies")
check((rig.chat[1] or ""):find("^Xenon: %d+ steps%. Step 1/"), "!bee xeno adds Xenon: " .. tostring(rig.chat[1]))
check((rig.chat[2] or ""):find("^Step 2/"), "!bee next: " .. tostring(rig.chat[2]))
check((rig.chat[3] or ""):find("Route to Xenon", 1, true), "!bee route")
check((rig.chat[4] or ""):find("^Climate: temperature Warm %(raw 0%.95%), humidity Damp %(raw 0%.90%): p%d+ "), "!bee climate: " .. tostring(rig.chat[4]))
check(rig.chat[5] == "Targets cleared.", "!bee clear")
check(shots.climate and shots.climate:find("p%d+ Jungle") and not shots.climate:find("p%d+ Desert"), "@95F 90% lists Warm/Damp biomes")
check(shots.cold and shots.cold:find("Cold/Normal", 1, true) and shots.cold:find("Cold/Damp", 1, true) and not shots.cold:find("Warm/Damp", 1, true), "@cold lists every Cold biome with its humidity")
check(shots.closed and shots.closed:find("190 pages in the Book of Biomes", 1, true), "Del goes back to every biome")
check(shots.back and shots.back:find("Step 3:", 1, true), "the Plan button goes back to the same step")
check(shots.xenon and shots.xenon:find("Book of Biomes for the new", 1, true) and shots.xenon:find("princess, Icy/Normal:%s*\n[^\n]*p26 Cold Taiga"), "step details list the new princess's Book of Biomes pages")
check(shots.xenon and not shots.xenon:find("Fertility", 1, true), "the default-gene block is gone from the Plan view")
local function has(name, ...)
  for _, t in ipairs({ ... }) do check(shots[name] and shots[name]:find(t, 1, true), name .. " shows " .. t) end
end
has("biomes", "Fewest climates", "Normal/Normal", "No biome suits:", "Neutronium")
has("hotarid_row", "18 pages", "Own climate: ", "Modest")
has("hellishdamp", "No biome has this climate", "Hell + 7", "Drake")
has("anynormal", "Own climate: ")
check(shots.anynormal ~= shots.biomes_scrolled, "the page list scrolls")
has("checklist", "species you hold have a sample or template", "✓", "✗", "Plan a route to")
check(shots.missing and not shots.missing:find("\n ✓"), "Missing leaves out the ones with a sample")
has("all", "of 449 species in the pack", "page 1 of")
check(shots.all and shots.all2 and shots.all2:find("page %d+ of %d+") and shots.all:match("page %d+") ~= shots.all2:match("page %d+"), "PgDn turns the page")
has("filtered", "Xenon", "> xeno_")
check(shots.filtered == shots.filtered_reloaded, "new data keeps the filter and the selection")
has("planned", "Targets:  Xenon", "Route: ")
has("athel", "Hellish/Arid", "Own climate: ")
local hudText = table.concat(rig.hud, "\n")
local hf = io.open(outDir .. "/hud.txt", "w"); hf:write(hudText); hf:close()
check(hudText:find("step 3/", 1, true), "glasses show the selected step")
check(hudText:find("→", 1, true), "glasses show the cross")
check((rig.hud.items or 0) > 0, "glasses show bee icons from the database")

print(("%s: beeplan %d checks, %d failed"):format(_VERSION, checks, fails))
if fails > 0 then os.exit(1) end
