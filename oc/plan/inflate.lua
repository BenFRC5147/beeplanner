-- inflate.lua -- gunzip in plain Lua (5.2 and 5.3: arithmetic only, no bit operators).
-- Small and slow, which is fine for item NBT (a few hundred bytes per stack).
local Z = {}

local byte, char, floor = string.byte, string.char, math.floor
local POW = {}
for i = 0, 31 do POW[i] = 2 ^ i end

-- Huffman table from code lengths: returns {count[len], symbols in code order}
local function build(lengths, n)
  local count, offs, sym = {}, {}, {}
  for i = 0, 15 do count[i] = 0 end
  for i = 0, n - 1 do count[lengths[i] or 0] = count[lengths[i] or 0] + 1 end
  count[0] = 0
  offs[1] = 0
  for i = 1, 14 do offs[i + 1] = offs[i] + count[i] end
  for i = 0, n - 1 do
    local l = lengths[i] or 0
    if l > 0 then sym[offs[l]] = i; offs[l] = offs[l] + 1 end
  end
  return { count = count, sym = sym }
end

local LBASE = { [0] = 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LEXT = { [0] = 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DBASE = { [0] = 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073,
  4097, 6145, 8193, 12289, 16385, 24577 }
local DEXT = { [0] = 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local FIXED_L, FIXED_D
do
  local l = {}
  for i = 0, 143 do l[i] = 8 end
  for i = 144, 255 do l[i] = 9 end
  for i = 256, 279 do l[i] = 7 end
  for i = 280, 287 do l[i] = 8 end
  FIXED_L = build(l, 288)
  local d = {}
  for i = 0, 29 do d[i] = 5 end
  FIXED_D = build(d, 30)
end

-- raw deflate stream starting at byte `start` of s
function Z.inflate(s, start)
  local pos, bitbuf, bitcnt = start or 1, 0, 0
  local out, n = {}, 0
  local function need(k)
    while bitcnt < k do
      local b = byte(s, pos)
      if not b then error("inflate: unexpected end of data", 0) end
      pos = pos + 1
      bitbuf = bitbuf + b * POW[bitcnt]
      bitcnt = bitcnt + 8
    end
  end
  local function bits(k)
    if k == 0 then return 0 end
    need(k)
    local v = bitbuf % POW[k]
    bitbuf = floor(bitbuf / POW[k])
    bitcnt = bitcnt - k
    return v
  end
  local function decode(h)
    local code, first, index = 0, 0, 0
    for len = 1, 15 do
      code = code + bits(1)
      local c = h.count[len]
      if code - c < first then return h.sym[index + (code - first)] end
      index = index + c
      first = (first + c) * 2
      code = code * 2
    end
    error("inflate: bad code", 0)
  end
  repeat
    local final = bits(1)
    local kind = bits(2)
    if kind == 0 then
      bitbuf, bitcnt = 0, 0
      local len = byte(s, pos) + byte(s, pos + 1) * 256
      pos = pos + 4
      for i = 0, len - 1 do n = n + 1; out[n] = byte(s, pos + i) end
      pos = pos + len
    elseif kind == 1 or kind == 2 then
      local lt, dt = FIXED_L, FIXED_D
      if kind == 2 then
        local hlit, hdist, hclen = bits(5) + 257, bits(5) + 1, bits(4) + 4
        local cl = {}
        for i = 1, 19 do cl[ORDER[i]] = 0 end
        for i = 1, hclen do cl[ORDER[i]] = bits(3) end
        local ct = build(cl, 19)
        local lens, i = {}, 0
        while i < hlit + hdist do
          local sym = decode(ct)
          if sym < 16 then lens[i] = sym; i = i + 1
          else
            local rep, val = 0, 0
            if sym == 16 then
              if i == 0 then error("inflate: bad repeat", 0) end
              val, rep = lens[i - 1], 3 + bits(2)
            elseif sym == 17 then rep = 3 + bits(3)
            else rep = 11 + bits(7) end
            for _ = 1, rep do lens[i] = val; i = i + 1 end
          end
        end
        local ll, dl = {}, {}
        for j = 0, hlit - 1 do ll[j] = lens[j] end
        for j = 0, hdist - 1 do dl[j] = lens[hlit + j] end
        lt, dt = build(ll, hlit), build(dl, hdist)
      end
      while true do
        local sym = decode(lt)
        if sym < 256 then n = n + 1; out[n] = sym
        elseif sym == 256 then break
        else
          sym = sym - 257
          local len = LBASE[sym] + bits(LEXT[sym])
          local ds = decode(dt)
          local dist = DBASE[ds] + bits(DEXT[ds])
          for _ = 1, len do n = n + 1; out[n] = out[n - dist] end
        end
      end
    else
      error("inflate: bad block type", 0)
    end
  until final == 1
  -- bytes back to a string, in chunks (string.char takes a limited number of arguments)
  local parts = {}
  for i = 1, n, 4096 do parts[#parts + 1] = char(table.unpack(out, i, math.min(n, i + 4095))) end
  return table.concat(parts)
end

-- gzip member -> its contents
function Z.gunzip(s)
  if byte(s, 1) ~= 0x1f or byte(s, 2) ~= 0x8b then error("gunzip: not gzip data", 0) end
  local flg, pos = byte(s, 4), 11
  if flg % 8 >= 4 then pos = pos + 2 + byte(s, pos) + byte(s, pos + 1) * 256 end -- FEXTRA
  if flg % 16 >= 8 then pos = (s:find("\0", pos, true) or #s) + 1 end -- FNAME
  if flg % 32 >= 16 then pos = (s:find("\0", pos, true) or #s) + 1 end -- FCOMMENT
  if flg % 4 >= 2 then pos = pos + 2 end -- FHCRC
  return Z.inflate(s, pos)
end

-- "1f8b08..." -> bytes
function Z.unhex(h)
  return (h:gsub("%x%x", function(x) return char(tonumber(x, 16)) end))
end

return Z
