-- nbt.lua -- read Minecraft's binary NBT (after gunzip), and pull the bee and gene facts
-- the planner needs out of it. Lua 5.2/5.3, no bit operators.
local N = {}
local byte, sub = string.byte, string.sub

local function reader(s)
  local p = 1
  local R = {}
  local function u8() local b = byte(s, p); p = p + 1; return b end
  local function int(nb)
    local v = 0
    for _ = 1, nb do v = v * 256 + u8() end
    local lim = 2 ^ (8 * nb - 1)
    if v >= lim then v = v - 2 * lim end
    return v
  end
  local function float(nb)
    -- IEEE big-endian; NBT floats in bee data aren't used, so a rough decode is enough
    local bytes = { byte(s, p, p + nb - 1) }
    p = p + nb
    if nb == 4 then
      local b1, b2, b3, b4 = bytes[1], bytes[2], bytes[3], bytes[4]
      local sign = b1 >= 128 and -1 or 1
      local e = (b1 % 128) * 2 + math.floor(b2 / 128)
      local m = ((b2 % 128) * 256 + b3) * 256 + b4
      if e == 0 then return sign * m * 2 ^ -149 end
      if e == 255 then return sign * math.huge end
      return sign * (1 + m / 2 ^ 23) * 2 ^ (e - 127)
    end
    local b1, b2 = bytes[1], bytes[2]
    local sign = b1 >= 128 and -1 or 1
    local e = (b1 % 128) * 16 + math.floor(b2 / 16)
    local m = b2 % 16
    for i = 3, 8 do m = m * 256 + bytes[i] end
    if e == 0 then return sign * m * 2 ^ -1074 end
    if e == 2047 then return sign * math.huge end
    return sign * (1 + m / 2 ^ 52) * 2 ^ (e - 1023)
  end
  local function str() local n = int(2) % 65536; local v = sub(s, p, p + n - 1); p = p + n; return v end
  local val
  function val(t)
    if t == 1 then return int(1)
    elseif t == 2 then return int(2)
    elseif t == 3 then return int(4)
    elseif t == 4 then return int(8)
    elseif t == 5 then return float(4)
    elseif t == 6 then return float(8)
    elseif t == 7 then local n = int(4); local v = { byte(s, p, p + n - 1) }; p = p + n; return v
    elseif t == 8 then return str()
    elseif t == 9 then
      local et, n = u8(), int(4)
      local a = {}
      for i = 1, n do a[i] = val(et) end
      return a
    elseif t == 10 then
      local o = {}
      while true do
        local ct = u8()
        if ct == 0 then return o end
        local k = str()
        o[k] = val(ct)
      end
    elseif t == 11 then
      local n = int(4)
      local a = {}
      for i = 1, n do a[i] = int(4) end
      return a
    elseif t == 12 then
      local n = int(4)
      local a = {}
      for i = 1, n do a[i] = int(8) end
      return a
    end
    error("NBT: unknown tag " .. tostring(t), 0)
  end
  R.root = function()
    if u8() ~= 10 then error("NBT: root is not a compound", 0) end
    str()
    return val(10)
  end
  return R
end

function N.parse(bytes) return reader(bytes).root() end

-- Forestry genome: Genome.Chromosomes[{Slot, UID0 (active), UID1 (inactive)}]; slot 0 is the species
function N.beeSpecies(t)
  local ch = t and t.Genome and t.Genome.Chromosomes
  if type(ch) ~= "table" then return nil end
  local function at(n) for _, c in ipairs(ch) do if c.Slot == n then return c end end end
  local s = at(0)
  if not s or not s.UID0 then return nil end
  local o = { activeId = s.UID0, inactiveId = s.UID1 or s.UID0 }
  local tt, h, f = at(4), at(7), at(3)
  if tt and tt.UID0 then o.tTol = tt.UID0 end
  if h and h.UID0 then o.hTol = h.UID0 end
  if f and f.UID0 then o.fert = f.UID0 end
  return o
end

-- Gendustry sample {species, chromosome, allele} or template {species, samples = [...]}
function N.geneInfo(t)
  if type(t) ~= "table" then return nil end
  if t.samples then
    local o = { kind = "template", samples = {} }
    for _, x in ipairs(t.samples) do o.samples[#o.samples + 1] = { chromosome = x.chromosome, allele = x.allele } end
    return o
  end
  if t.chromosome then return { kind = "sample", chromosome = t.chromosome, allele = t.allele } end
  return nil
end

return N
