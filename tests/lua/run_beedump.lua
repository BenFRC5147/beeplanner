-- Runs oc/beedump.lua against mocked OC components, one scenario per output folder.
-- usage: lua tests/lua/run_beedump.lua <outRoot>
package.path = "tests/mock/?.lua;" .. package.path
local outRoot = assert(arg[1], "usage: run_beedump.lua <outRoot>")

local sleeps = 0
os.sleep = function() sleeps = sleeps + 1 end

local function m(a, b, r, c, cond) return { allele1 = a, allele2 = b, result = r, chance = c, specialConditions = cond } end
local function bee(label, size, ind) return { name = "x", label = label, size = size, individual = ind } end
local function ind(act, inact, analyzed)
  return { isAnalyzed = analyzed, active = { species = act }, inactive = { species = inact } }
end
local BASIC = { m("Forest", "Meadows", "Common", 15, {}), m("Common", "Forest", "Cultivated", 12, {}) }

local function house(data) return { getBeeBreedingData = function() return data end } end
local function me(byItem)
  return { getItemsInNetwork = function(filter)
    local v = byItem[filter.name]
    if type(v) == "function" then return v() end
    return v or {}
  end }
end
local DRONE, PRIN, QUEEN = "Forestry:beeDroneGE", "Forestry:beePrincessGE", "Forestry:beeQueenGE"
local STOCK = me({ [DRONE] = { bee("Forest Drone", 8) }, [PRIN] = { bee("Meadows Princess", 1) } })

local big = {}
for i = 1, 1234 do big[i] = m("A" .. i, "B" .. i, "C" .. i, 5, {}) end

local scenarios = {
  flat = { bee_housing = house(BASIC), me_interface = STOCK },
  -- what GTNH 2.9 really shows: the Adapter names the bee house after the block
  block_named = { tile_for_apiculture_2_name = house(BASIC), me_interface = STOCK, gpu = {}, screen = {} },
  nested = { bee_housing = house({ BASIC }), me_interface = STOCK },
  nfield = { bee_housing = house({ n = 2, BASIC[1], BASIC[2] }), me_interface = STOCK },
  nested_nfield = { bee_housing = house({ n = 1, { n = 2, BASIC[1], BASIC[2] } }), me_interface = STOCK },
  map_keyed = { bee_housing = house({ x = BASIC[1], y = BASIC[2] }), me_interface = STOCK },
  name_tables = {
    bee_housing = house({ m({ name = "Forest" }, { displayName = "Meadows" }, { uid = "forestry.speciesCommon" }, 15, nil) }),
    me_interface = me({ [DRONE] = { bee("Forest Drone", 3, ind({ name = "Forest" }, { name = "Meadows" }, true)) } }),
  },
  conditions = {
    bee_housing = house({
      m("A", "B", "StrCond", 10, "Requires a Nether biome."),
      m("A", "B", "NCond", 10, { n = 2, "Temperature between Hot and Hellish.", "Time: night" }),
      m("A", "B", "NoCond", 10, nil),
      m("A", "B", "Fraction", 0.15, {}),
      { allele1 = "A", allele2 = "B" }, -- no result: skipped
      "junk",                            -- not a table: skipped
    }),
    me_interface = STOCK,
  },
  evil_strings = {
    bee_housing = house({ m('Quo"te', "Back\\slash", "Ctl\1\2\127\r\n\tX", 10, { "\0nul", "§6Gold" }) }),
    me_interface = me({ [DRONE] = { bee('Quo"te Drone', 1) } }),
  },
  individual = {
    bee_housing = house(BASIC),
    me_interface = me({
      [DRONE] = { bee("Forest Drone", 8, ind("Forest", "Forest", true)), bee("Drone", 2, ind("Common", "Meadows", true)) },
      [PRIN] = { n = 1, bee("Princess", 1, { isAnalyzed = false }) },
      [QUEEN] = { bee("Cultivated Queen", 1, ind("Cultivated", "Cultivated", true)) },
    }),
  },
  -- two species share the name "Diamond"; OC gives allele tables with uids
  uids = {
    bee_housing = {
      getBeeBreedingData = function() return {
        m({ name = "Cultivated", uid = "forestry.speciesCultivated" }, { name = "Lapis", uid = "gregtech.bee.speciesLapis" },
          { name = "Diamond", uid = "extrabees.species.diamond" }, 5, {}),
        m({ name = "Certus", uid = "gregtech.bee.speciesCertus" }, { name = "Coal", uid = "gregtech.bee.speciesCoal" },
          { name = "Diamond", uid = "gregtech.bee.speciesDiamond" }, 3, { "Requires Block of Diamond as a foundation." }),
      } end,
      listAllSpecies = function() return {
        { name = "Diamond", uid = "extrabees.species.diamond", temperature = "Normal", humidity = "Normal", nested = {} },
        { name = "Diamond", uid = "gregtech.bee.speciesDiamond", temperature = "Hot", humidity = "Arid" },
      } end,
    },
    me_interface = STOCK,
  },
  -- what GTNH 2.9 really does: breeding data has names only; getBeeParents(uid) has the ids
  parents = {
    bee_housing = (function()
      local function sp(n, u) return { name = n, uid = u, temperature = "Normal", humidity = "Normal" } end
      local P = {
        ["extrabees.species.diamond"] = { { allele1 = sp("Cultivated", "forestry.speciesCultivated"), allele2 = sp("Lapis", "extrabees.species.lapis"), chance = 5.0, specialConditions = {} } },
        ["gregtech.bee.speciesDiamond"] = { { allele1 = sp("Certus", "gregtech.bee.speciesCertus"), allele2 = sp("Coal", "gregtech.bee.speciesCoal"), chance = 3.0, specialConditions = { "Requires Block of Diamond as a foundation." } } },
        ["gregtech.bee.speciesRedGarnet"] = { n = 1, { allele1 = sp("Diamond", "gregtech.bee.speciesDiamond"), allele2 = sp("Ruby", "gregtech.bee.speciesRuby"), chance = 4.0, specialConditions = {} } },
        ["gregtech.bee.speciesRuby"] = {},
      }
      return {
        getBeeBreedingData = function() return {
          m("Cultivated", "Lapis", "Diamond", 5.0, {}), m("Certus", "Coal", "Diamond", 3.0, {}),
          m("Diamond", "Ruby", "Red Garnet", 4.0, {}), m("A", "B", "Secret", 1.0, {}), m("C", "D", "Broken", 2.0, {}),
        } end,
        listAllSpecies = function() return {
          sp("Diamond", "extrabees.species.diamond"), sp("Diamond", "gregtech.bee.speciesDiamond"),
          sp("Red Garnet", "gregtech.bee.speciesRedGarnet"), sp("Ruby", "gregtech.bee.speciesRuby"), sp("Broken", "x.broken"),
        } end,
        getBeeParents = function(u)
          if P[u] then return P[u] end
          error("no species " .. tostring(u))
        end,
      }
    end)(),
    me_interface = STOCK,
  },
  -- GTNH with allowItemStackNBTTags: every stack carries gzip NBT bytes in "tag"
  nbt_tag = {
    bee_housing = house(BASIC),
    me_interface = me({ [DRONE] = { { label = "Lapis Drone", size = 1, tag = "\31\139\8\0\0\255\0\10\"x" } } }),
  },
  me_controller_only = { bee_housing = house(BASIC), me_controller = STOCK },
  pcall_fail = {
    bee_housing = { getBeeBreedingData = function() error("adapter lost") end },
    me_interface = me({ [DRONE] = function() error("network down") end, [PRIN] = { bee("Forest Princess", 1) } }),
  },
  nil_data = { bee_housing = house(nil), me_interface = STOCK },
  no_components = {},
  big = { bee_housing = house(big), me_interface = STOCK },
}
-- gene samples and templates: from ME, and from a filing cabinet beside a transposer
local SAMPLE, TEMPLATE = "gendustry:GeneSample", "gendustry:GeneTemplate"
local GENES_ME = me({
  [DRONE] = { bee("Forest Drone", 8) },
  [SAMPLE] = { { name = SAMPLE, label = "Gene Sample", size = 2, tag = "\31\139\8\0" } },
  [TEMPLATE] = { { name = TEMPLATE, label = "Genetic Template", size = 1 } },
})
local cabinet = {
  [2] = { size = 4, slots = {
    [1] = { name = SAMPLE, label = "Gene Sample", size = 1, tag = "\1\2" },
    [3] = { name = "minecraft:dirt", label = "Dirt", size = 64 },
    [4] = { name = TEMPLATE, label = "Genetic Template", size = 1, tag = "\255" },
  } },
}
local transposer = {
  getInventorySize = function(side)
    if side == 5 then error("no inventory") end
    return cabinet[side] and cabinet[side].size or nil
  end,
  getStackInSlot = function(side, slot) return cabinet[side].slots[slot] end,
}
scenarios.genes = { bee_housing = house(BASIC), me_interface = GENES_ME, transposer = transposer }
scenarios.genes_only = { me_interface = GENES_ME, transposer = transposer }
scenarios.genes_no_nbt = { me_interface = me({ [SAMPLE] = { { name = SAMPLE, label = "Gene Sample", size = 1 } } }) }

local modes = { stock_only = "stock", mutations_only = "mutations", genes_only = "genes", genes_no_nbt = "genes" }
scenarios.stock_only = scenarios.flat
scenarios.mutations_only = scenarios.flat

local names = {}
for k in pairs(scenarios) do names[#names + 1] = k end
table.sort(names)

local realStderr = io.stderr
local fails = 0
for _, nm in ipairs(names) do
  local dir = outRoot .. "/" .. nm
  os.execute('mkdir -p "' .. dir .. '"')
  _G.MOCK = { components = scenarios[nm] }
  package.loaded.component, package.loaded.filesystem = nil, nil
  local errs = {}
  io.stderr = { write = function(_, s) errs[#errs + 1] = s end }
  sleeps = 0
  local chunk = assert(loadfile("oc/beedump.lua"))
  local ok, err = pcall(chunk, dir, modes[nm])
  io.stderr = realStderr
  local ef = io.open(dir .. "/stderr.txt", "w"); ef:write(table.concat(errs)); ef:close()
  local sf = io.open(dir .. "/sleeps.txt", "w"); sf:write(tostring(sleeps)); sf:close()
  if not ok then
    fails = fails + 1
    print("CRASH " .. nm .. ": " .. tostring(err))
  end
end
print(("%s: ran %d scenarios, %d crashed"):format(_VERSION, #names, fails))
os.exit(fails == 0 and 0 or 1)
