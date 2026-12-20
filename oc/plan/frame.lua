-- frame.lua -- what every view shares: the header, the view buttons, the footer and messages.
local computer = require("computer")
local unicode = require("unicode")
local cv = require("plan.canvas")

local W, H, K = cv.W, cv.H, cv.K
local put, fill = cv.put, cv.fill
local VERSION = BEEPLAN_VERSION or "dev"

local VIEWS = { -- in button order
  { id = "plan", name = "Plan", view = require("plan.view_plan") },
  { id = "biomes", name = "Biomes", view = require("plan.view_biomes") },
  { id = "checklist", name = "Checklist", view = require("plan.view_checklist") },
  { id = "breed", name = "Breeding", view = require("plan.view_breed") },
}

local function drawHeader(d)
  fill(1, 1, W, 1, K.bar)
  local x = 2
  x = x + put(x, 1, "beeplan", K.bee, K.bar)
  local right = ("mem %d KB free  v%s "):format(math.floor(computer.freeMemory() / 1024), VERSION)
  if W < 120 then right = ("%d KB free "):format(math.floor(computer.freeMemory() / 1024)) end
  local rx = W - unicode.len(right) + 1
  put(rx, 1, right, K.dim, K.bar)
  if d then
    local nsp, ns = #d.names, d.samples
    local t = W >= 120 and ("  %d species · %d mutations · %d held · %d species genes"):format(nsp, #d.M, #d.own.list, ns)
      or ("  %d held · %d genes"):format(#d.own.list, ns)
    x = x + put(x, 1, t, K.dim, K.bar, rx - x - 1)
  end
end

local function drawTabs(S, act)
  local x = 2
  for _, v in ipairs(VIEWS) do x = cv.button(x, 2, v.name, v.id == S.view, function() act.setView(v.id) end) end
end

-- the view after this one, for the Tab key
local function nextView(id)
  for i, v in ipairs(VIEWS) do if v.id == id then return VIEWS[i % #VIEWS + 1].id end end
  return VIEWS[1].id
end

local function draw(S, act)
  cv.newFrame()
  drawHeader(S.data)
  drawTabs(S, act)
  local help = ""
  for _, v in ipairs(VIEWS) do
    if v.id == S.view then
      help = v.view.help
      if not S.err or v.id == "breed" then v.view.body(S, act) end
    end
  end
  if S.err and S.view ~= "breed" then for k, l in ipairs(cv.wrap(S.err, W - 4)) do put(3, 6 + k, l, K.bad) end end
  fill(1, H, W, 1, K.bar)
  put(2, H, S.status ~= "" and S.status or help, S.status ~= "" and K.warn or K.dim, K.bar, W - 2)
  cv.flush()
end

return { draw = draw, nextView = nextView }
