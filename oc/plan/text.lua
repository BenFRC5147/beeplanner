-- text.lua -- phrases that the screen, the glasses and chat share.
local C = require("beecore")
local T = {}

function T.pct(x) if x >= 10 or x == math.floor(x) then return ("%d%%"):format(math.floor(x + 0.5)) end return ("%.1f%%"):format(x) end
function T.chance(m) return T.pct(C.eff(m.src or m, 1e9)) end
function T.attempts(m)
  local e = C.eff(m.src or m, 1e9)
  if e <= 0 then return "never" end
  local n = 100 / e
  if n <= 1 then return "1 try" end
  return ("~%d tries"):format(math.floor(n + 0.5))
end
local function climName(cl) return (cl and cl.t or "?") .. "/" .. (cl and cl.h or "?") end
T.climate = climName
-- a biome page; "?" marks pages that haven't been checked in the book in game
function T.page(b) return ("p%d%s %s"):format(b.pg, b.q and "?" or "", b.n) end
-- "p208 Desert · p209 Desert M · +3 more"
function T.pageList(l)
  local parts = {}
  for i, b in ipairs(l) do parts[i] = T.page(b) end
  if l.total > #l then parts[#parts + 1] = "+" .. (l.total - #l) .. " more" end
  return table.concat(parts, " · ")
end

-- Where a princess of `name` with default genes can live: what to look up in the Book of Biomes.
-- `who` is how the heading names her; add(text, colour) takes each line, K has the colours.
function T.pageLines(name, who, pages, add, K)
  if not pages then add("Book of Biomes: the data has no climate for " .. name .. ".", K.dim) return end
  add(("Book of Biomes for %s, %s:"):format(who, climName(pages.native)), K.acc)
  if pages.home.total > 0 then add(T.pageList(pages.home), K.fg)
  else
    add("No page has " .. climName(pages.native) .. "."
      .. (pages.upgrades and (" Industrial Apiary upgrades that make it: " .. pages.upgrades .. ".") or ""), K.warn)
  end
  if #pages.also > 0 then
    local parts = {}
    for i, a in ipairs(pages.also) do
      parts[i] = climName(a) .. " (" .. T.page(a.biome) .. (a.total > 1 and (", +" .. (a.total - 1)) or "") .. ")"
    end
    add("She also tolerates: " .. table.concat(parts, " · "), K.dim)
  elseif not pages.tol then add("Her tolerance isn't known, so only her own climate is listed.", K.dim) end
end

-- "Climate: temperature Warm (raw 0.95), humidity Damp"
function T.climateQuery(q)
  return ("Climate: temperature %s%s, humidity %s%s"):format(q.t or "any", q.tRaw and (" (raw %.2f)"):format(q.tRaw) or "",
    q.h or "any", q.hRaw and (" (raw %.2f)"):format(q.hRaw) or "")
end

-- can she work in the mutation's climate: ok, why, the climate it needs
function T.fit(f, s)
  local need = {}
  if f.need.t then need[#need + 1] = C.TEMPS[f.need.t[1] + 1] .. (f.need.t[2] ~= f.need.t[1] and ("–" .. C.TEMPS[f.need.t[2] + 1]) or "") end
  if f.need.h then need[#need + 1] = C.HUMS[f.need.h[1] + 1] .. (f.need.h[2] ~= f.need.h[1] and ("–" .. C.HUMS[f.need.h[2] + 1]) or "") end
  local who = f.known and ("your " .. s .. " princess") or (s .. " princess (" .. (f.def and "species default genes" or "default genes unknown") .. ")")
  local tol = "temp " .. C.tolName(f.g.t) .. ", humidity " .. C.tolName(f.g.h)
  if f.ok then return true, ("%s works there: native %s, %s"):format(who, climName(f.native), tol), table.concat(need, ", ") end
  local fix = {}
  if f.t and not f.t.ok then fix[#fix + 1] = f.t.up and ("temp Up " .. f.t.up) or ("temp Down " .. f.t.down) end
  if f.h and not f.h.ok then fix[#fix + 1] = f.h.up and ("humidity Up " .. f.h.up) or ("humidity Down " .. f.h.down) end
  return false, ("%s can't work there (native %s, %s): needs %s"):format(who, climName(f.native), tol, table.concat(fix, " and ")), table.concat(need, ", ")
end

-- a step's conditions: { text, kind }, kind "need" when they must hold even in the Mutatron, "free" when it ignores them, or "bonus"
function T.conditions(m)
  m = m.src or m
  local out = {}
  for _, c in ipairs(m.cond) do out[#out + 1] = { c, C.condKind(c) == "bonus" and "bonus" or m.strict and "need" or "free" } end
  return out
end

-- a step on one line, for chat
function T.step(p, i)
  local m = p.steps[i]
  if not m then return nil end
  if m.multiply then return ("Step %d/%d: multiply %s drones, %d rounds"):format(i, #p.steps, m.r, m.multiply.cycles) end
  local t = ("Step %d/%d: %s princess × %s drones → %s (%s, %s)"):format(i, #p.steps, p.info[i].princess, p.info[i].drone, m.r,
    T.chance(m), T.attempts(m))
  for _, c in ipairs(T.conditions(m)) do
    if c[2] ~= "bonus" then t = t .. "; " .. c[1]:gsub("%.$", "") .. (c[2] == "need" and " (the Mutatron needs this)" or " (not in the Mutatron)") end
  end
  return t
end

-- how beeloop is doing, in one line; m is S.m (see breed.lua)
function T.breeding(m)
  local r = m.run
  if m.need then return "Waiting for you. " .. m.need end
  if m.phase == "ask" then return "Ready: press Start on the computer." end
  if not r or r.uid == "" then return m.title or "Working out the route." end
  local goal = r.route == "yes" and r.goal ~= r.uid and " on the way to " .. r.goalName or ""
  return ("%s%s: %s of %d drones%s, %d of %d princesses lost"):format(r.name, goal, m.held or "?", r.target,
    r.sample == "yes" and ", " .. r.sampled .. " samples taken" or "", r.lost, r.lose)
end

return T
