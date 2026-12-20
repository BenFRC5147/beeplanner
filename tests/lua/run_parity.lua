-- Plans tests/parity.mjs's cases with oc/beecore.lua and prints them in the same summary format.
package.path = "oc/?.lua;" .. package.path
local C = require("beecore")
local IN = dofile(assert(arg[1], "usage: run_parity.lua <parity_in.lua>"))

local function omapOf(pairsList)
  local m = C.omap()
  for _, kv in ipairs(pairsList) do C.oput(m, kv[1], kv[2]) end
  return m
end
local function setOf(list) local s = {}; for _, k in ipairs(list) do s[k] = true end return s end

local own = C.oset(IN.own)
local out = {}
for _, c in ipairs(IN.cases) do
  local o = c.o
  local opts = { mult = o.mult, mode = o.mode, met = {}, hiveCost = o.hiveCost, princess = C.oset(o.princess),
    princessCount = omapOf(o.princessCount), droneCount = omapOf(o.droneCount), fert = o.fert,
    hybrid = { p = setOf(o.hybrid.p), d = setOf(o.hybrid.d) }, climate = o.climate, tol = o.tol, defTol = o.defTol }
  local p = C.plan(IN.M, own, c.targets, opts)
  local lines = {}
  for _, m in ipairs(p.steps) do
    local mu, ds = "", ""
    if m.multiply then mu = ("mul=%d/%d/%d/%d"):format(m.multiply.cycles, m.multiply.gain, m.multiply.need, m.multiply.have) end
    if m.droneShort then ds = ("ds=%d/%d/%d"):format(m.droneShort.have, m.droneShort.need, m.droneShort.later) end
    lines[#lines + 1] = table.concat({ m.a, m.b, m.r, "q=" .. m.queen, m.extra and ("x=" .. m.extra) or "",
      m.swapped and ("s=" .. m.swapped) or "", m.fresh and "f" or "", m.short and "short" or "", mu, ds }, "|")
  end
  lines[#lines + 1] = "hives=" .. table.concat(p.hives, ",")
  lines[#lines + 1] = "miss=" .. table.concat(p.miss, ",")
  lines[#lines + 1] = ("cost=%.4f"):format(p.cost)
  out[#out + 1] = table.concat(lines, "\n")
end
io.write(table.concat(out, "\n====\n"))
