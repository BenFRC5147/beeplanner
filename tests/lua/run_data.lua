-- Checks beeplan's data module (oc/plan/data.lua) and the streaming JSON reader on the real dumps.
-- usage: lua tests/lua/run_data.lua <outDir>
local outDir = assert(arg[1], "usage: run_data.lua <outDir>")
os.execute('mkdir -p "' .. outDir .. '"')
package.path = "oc/?.lua;oc/plan/?.lua;" .. package.path
package.loaded.filesystem = {}
local J = require("json")
local Data = dofile("oc/plan/data.lua")
local C = require("beecore")

local fails, checks = 0, 0
local function check(cond, what)
  checks = checks + 1
  if not cond then fails = fails + 1; print("FAIL: " .. what) end
end
local function read(p) local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s end
local function write(p, s) local f = assert(io.open(p, "wb")); f:write(s); f:close() end
local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end
-- text in pieces of n bytes
local function pieces(s, n)
  local i = 1
  return function() if i > #s then return nil end local c = s:sub(i, i + n - 1); i = i + n; return c end
end
local function collect(s, n)
  local got = {}
  J.each(pieces(s, n), function(k, v) got[k] = got[k] or {}; table.insert(got[k], v) end)
  return got
end

---------------------------------------------------------------- streaming reads what decode reads
local tricky = [[ { "version" : 1, "a":[ {"s":"br]ace{ \" \\", "n":[1,[2,3],{}]} , "x,]", -1.5e3, true ,[ ] ],"skip":{"deep":[1,{"q":"]"}]},
  "empty":[], "b":[{"u":"café"}], "last":"}" } ]]
for _, n in ipairs({ 1, 2, 3, 7, 1000 }) do
  local want, got = J.decode(tricky), collect(tricky, n)
  check(same(got.a, want.a) and same(got.b, want.b) and got.empty == nil and got.skip == nil, "streaming in " .. n .. "-byte pieces")
end
for _, name in ipairs({ "mutations", "stock", "genes" }) do
  local s = read("tests/fixtures/real_" .. name .. ".json")
  local want, got = J.decode(s), collect(s, 4096)
  for k, v in pairs(want) do if type(v) == "table" then check(same(v, got[k]), name .. "." .. k .. " streams the same") end end
  write(outDir .. "/bee_" .. name .. ".json", s)
end
for _, bad in ipairs({ '{"a":[1,2', '{"a":[1 2]}', '[1]', "", '{"a":[{"b":}]}' }) do
  check(not pcall(collect, bad, 4), "rejects " .. bad)
end

---------------------------------------------------------------- species records
local d = assert(Data.load(outDir))
check(#d.names == 449, "a record for each of the 449 species in the mutation list: " .. #d.names)
local held, samples = 0, 0
for name, r in pairs(d.species) do
  check(r.name == name, "record name " .. name)
  if r.princesses + r.drones > 0 then held = held + 1 end
  if r.sample + r.template > 0 then samples = samples + 1 end
end
check(held == #d.own.list, ("records held %d, engine %d"):format(held, #d.own.list))
check(samples == d.samples and samples > 0, "species samples: " .. samples)
do -- a species held only in a template counts; one held both ways counts once
  local only, loose, both = 0, 0, 0
  for _, r in pairs(d.species) do
    if r.template > 0 and r.sample == 0 then only = only + 1 elseif r.template > 0 then both = both + 1 elseif r.sample > 0 then loose = loose + 1 end
  end
  check(only > 0 and only + loose + both == d.samples, ("only in a template %d, only a sample %d, both %d"):format(only, loose, both))
  check(Data.gene({ sample = 2, template = 1 }) == "2 species samples and 1 species template" and Data.gene({ sample = 0, template = 1 }) == "1 species template" and not Data.gene({ sample = 0, template = 0 }), "gene text")
  if arg[1] == "-v" then for n, r in pairs(d.species) do if r.template > 0 then print(n, Data.gene(r)) end end end
end
local mine = C.oget(d.my, "Mysterious")
check(d.species.Mysterious.princesses == mine.princess + mine.queen and d.species.Mysterious.drones == mine.drone, "Mysterious counts")
check(Data.find(d, "xeno") == "Xenon" and Data.find(d, "x-none") == nil and Data.find(d, "a") == nil, "finding a typed name")

---------------------------------------------------------------- biome pages for a new princess
local function pages(n) return Data.pages(d, n) end
local xe = pages("Helium")
check(xe.native.t == "Icy" and xe.native.h == "Normal" and xe.home[1].pg == 26, "Helium: Icy/Normal, p26 first")
local t, h = C.ix(C.TEMPS, "Icy"), C.ix(C.HUMS, "Normal")
for _, a in ipairs(xe.also) do
  local dt, dh = C.ix(C.TEMPS, a.t) - t, C.ix(C.HUMS, a.h) - h
  check(-dt <= xe.tol.t[1] and dt <= xe.tol.t[2] and -dh <= xe.tol.h[1] and dh <= xe.tol.h[2], "Helium tolerates " .. a.t .. "/" .. a.h)
end
local noPage, unknown = 0, 0
for _, n in ipairs(d.names) do
  local p = pages(n)
  if not p then unknown = unknown + 1 elseif p.home.total == 0 then
    noPage = noPage + 1
    check(p.upgrades, n .. " has an upgrade recipe")
  else check(not p.upgrades, n .. " needs no upgrades") end
end
check(unknown == 0, "every species has a climate: " .. unknown .. " without")
check(pages("Soul").upgrades == "Hell + 3 Humidifiers" and pages("Drake").upgrades == "Hell + 7 Humidifiers"
  and pages("Triton").upgrades == "Winter + 1 Humidifier + 2 Coolers", "upgrade recipes")
check(noPage == 10, "species whose climate has no page: " .. noPage)

---------------------------------------------------------------- climate lookup
local q = Data.parseClimate("95F 90%")
check(q.t == "Warm" and q.h == "Damp", "95F 90%")
check(Data.parseClimate("35C").t == "Warm" and Data.parseClimate("nonsense") == nil, "35C, and nonsense")
check(#Data.biomes("Hot", "Arid") == 18, "Hot/Arid has 18 pages")

for q, want in pairs({ ["hot+arid"] = "Hot/Arid", norm = "Normal/nil", ["hell"] = "Hellish/nil", ["hot normal"] = "Hot/Normal",
  ["normal normal"] = "Normal/Normal", ["icy hum"] = "Icy/Damp", ["warm, damp"] = "Warm/Damp" }) do
  local c = Data.parseClimate(q)
  check(c and tostring(c.t) .. "/" .. tostring(c.h) == want, q .. " is " .. want)
end

---------------------------------------------------------------- species by climate
local function set(l) local s = {}; for _, n in ipairs(l) do check(not s[n], n .. " listed once"); s[n] = true end return s end
for _, t in ipairs(C.TEMPS) do for _, h in ipairs(C.HUMS) do
  local own, also = Data.livesAt(d, t, h)
  local o, a = set(own), set(also)
  for _, n in ipairs(d.names) do -- the same as each species' own pages say
    local p, tol = pages(n), false
    local mine = p.native.t == t and p.native.h == h
    for _, x in ipairs(p.also) do if x.t == t and x.h == h then tol = true end end
    local book = #Data.biomes(t, h) > 0
    if (o[n] or false) ~= mine or (book and (a[n] or false) ~= tol) then check(false, n .. " at " .. t .. "/" .. h) end
  end
end end
check(#Data.livesAt(d, "Hot", nil) > #Data.livesAt(d, "Hot", "Arid"), "Hot with any humidity has more species")
local few, left = Data.fewest(d)
check(#few == 12 and few[1].t == "Normal" and few[1].h == "Normal" and few[12].total == 446, "twelve climates suit 446 species")
table.sort(left)
check(table.concat(left, ",") == "Infused Gold,Neutronium,Smouldering", "no biome suits " .. table.concat(left, ","))

---------------------------------------------------------------- the checklist
local mineL, sampled, total = Data.checklist(d, false, nil, "")
check(#mineL == held and total == held, "lists every species held")
local yes, no = Data.checklist(d, false, "yes", ""), Data.checklist(d, false, "no", "")
check(#yes == sampled and #yes + #no == held and #yes > 0, "with and without a sample")
for _, n in ipairs(yes) do check(d.species[n].sample + d.species[n].template > 0, n .. " has a sample") end
check(#Data.checklist(d, true, nil, "") >= 449 and Data.checklist(d, true, nil, "XENO")[1] == "Xenon", "all species, and by name")
check(Data.recipes(d, "Forest") == 0 and Data.recipes(d, "Xenon") > 0, "recipes")

---------------------------------------------------------------- failures
check(select(2, Data.load(outDir .. "/nowhere")):find("press F6", 1, true), "no files yet")
write(outDir .. "/bee_stock.json", read("tests/fixtures/real_stock.json"):sub(1, 5000))
local ok, err = pcall(Data.load, outDir)
check(not ok and err:find("bee_stock.json", 1, true), "a half-written file is an error: " .. tostring(err))

print(("%s: data %d checks, %d failed"):format(_VERSION, checks, fails))
if fails > 0 then os.exit(1) end
