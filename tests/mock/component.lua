-- Fake OpenComputers `component` API. Tests set _G.MOCK.components = { kind = proxyTable }.
-- Like real OC: list(filter) does a substring match unless exact is true, list() lists all,
-- and methods() maps method name -> isDirect (false for normal callbacks).
local M = {}
local function comps() return (_G.MOCK and _G.MOCK.components) or {} end
function M.list(filter, exact)
  local kinds = {}
  for k in pairs(comps()) do
    if not filter or (exact and k == filter) or (not exact and k:find(filter, 1, true)) then kinds[#kinds + 1] = k end
  end
  table.sort(kinds)
  local i = 0
  return function()
    i = i + 1
    if kinds[i] then return kinds[i] .. "-addr", kinds[i] end
  end
end
function M.proxy(addr)
  return comps()[(addr:gsub("%-addr$", ""))]
end
function M.methods(addr)
  local p = M.proxy(addr)
  if not p then error("no such component") end
  local out = {}
  for k, v in pairs(p) do if type(v) == "function" then out[k] = false end end
  return out
end
function M.isAvailable(kind) return comps()[kind] ~= nil end
-- component.<kind> is the primary component of that kind, as in OpenOS
return setmetatable(M, { __index = function(_, k) return comps()[k] end })
