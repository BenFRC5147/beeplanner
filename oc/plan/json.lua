-- json.lua -- a small JSON decoder for beedump's files (Lua 5.2/5.3, no OC APIs).
-- Objects become tables with string keys, arrays become sequences; null becomes nil
-- (a key holding null is left out). Numbers keep integer form when they have no fraction.
local J = {}

local byte, sub, find, char = string.byte, string.sub, string.find, string.char
local tointeger = math.tointeger or function(x) return x end

local ESC = { [34] = '"', [92] = "\\", [47] = "/", [98] = "\b", [102] = "\f", [110] = "\n", [114] = "\r", [116] = "\t" }

-- arithmetic, not bit operators, so it also runs on OC's Lua 5.2
local function utf8char(c)
  local f = math.floor
  if c < 0x80 then return char(c)
  elseif c < 0x800 then return char(0xC0 + f(c / 64), 0x80 + c % 64)
  elseif c < 0x10000 then return char(0xE0 + f(c / 4096), 0x80 + f(c / 64) % 64, 0x80 + c % 64)
  else return char(0xF0 + f(c / 262144), 0x80 + f(c / 4096) % 64, 0x80 + f(c / 64) % 64, 0x80 + c % 64) end
end

function J.decode(s, yield)
  local pos, n = 1, 0
  local function fail(what) error(("JSON: %s at byte %d"):format(what, pos), 0) end
  local function ws()
    pos = find(s, "[^ \t\r\n]", pos) or #s + 1
  end
  local value
  local function str()
    pos = pos + 1
    local parts, start = {}, pos
    while true do
      local q = find(s, '["\\]', pos)
      if not q then fail("unterminated string") end
      if byte(s, q) == 34 then
        parts[#parts + 1] = sub(s, start, q - 1)
        pos = q + 1
        return table.concat(parts)
      end
      parts[#parts + 1] = sub(s, start, q - 1)
      local e = byte(s, q + 1)
      if e == 117 then
        local c = tonumber(sub(s, q + 2, q + 5), 16) or fail("bad \\u escape")
        pos = q + 6
        if c >= 0xD800 and c <= 0xDBFF and sub(s, pos, pos + 1) == "\\u" then
          local lo = tonumber(sub(s, pos + 2, pos + 5), 16)
          if lo and lo >= 0xDC00 and lo <= 0xDFFF then c = 0x10000 + (c - 0xD800) * 1024 + (lo - 0xDC00); pos = pos + 6 end
        end
        parts[#parts + 1] = utf8char(c)
      else
        parts[#parts + 1] = ESC[e] or fail("bad escape")
        pos = q + 2
      end
      start = pos
    end
  end
  function value()
    ws()
    n = n + 1
    if yield and n % 2000 == 0 then yield() end
    local c = byte(s, pos)
    if c == 123 then -- {
      local t = {}
      pos = pos + 1
      ws()
      if byte(s, pos) == 125 then pos = pos + 1; return t end
      while true do
        ws()
        if byte(s, pos) ~= 34 then fail("expected a key") end
        local k = str()
        ws()
        if byte(s, pos) ~= 58 then fail("expected ':'") end
        pos = pos + 1
        t[k] = value()
        ws()
        c = byte(s, pos)
        pos = pos + 1
        if c == 125 then return t end
        if c ~= 44 then fail("expected ',' or '}'") end
      end
    elseif c == 91 then -- [
      local t, i = {}, 0
      pos = pos + 1
      ws()
      if byte(s, pos) == 93 then pos = pos + 1; return t end
      while true do
        i = i + 1
        t[i] = value()
        ws()
        c = byte(s, pos)
        pos = pos + 1
        if c == 93 then return t end
        if c ~= 44 then fail("expected ',' or ']'") end
      end
    elseif c == 34 then return str()
    elseif c == 116 and sub(s, pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif c == 102 and sub(s, pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif c == 110 and sub(s, pos, pos + 3) == "null" then pos = pos + 4; return nil
    else
      local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      if not num or num == "" then fail("unexpected character") end
      pos = pos + #num
      local v = tonumber(num) or fail("bad number")
      if not num:find("[.eE]") then v = tointeger(v) or v end
      return v
    end
  end
  local v = value()
  ws()
  if pos <= #s then fail("trailing data") end
  return v
end

-- Reads an object whose arrays are large, holding one array element at a time:
-- {"bees":[{..},{..}]} calls on("bees", {..}) for each. Other values are skipped.
-- `read` returns the next piece of the file, or nil at the end.
function J.each(read, on)
  local s, pos = "", 1
  local function more()
    local c = read()
    if not c or c == "" then error("JSON: the file ends early", 0) end
    s, pos = sub(s, pos) .. c, 1
  end
  local function peek()
    while true do
      local q = find(s, "[^ \t\r\n]", pos)
      if q then pos = q; return byte(s, q) end
      pos = #s + 1
      more()
    end
  end
  local function expect(c)
    if peek() ~= c then error(("JSON: expected '%s', got '%s'"):format(char(c), char(byte(s, pos))), 0) end
    pos = pos + 1
  end
  -- find, but reading on when the pattern isn't in what's been read yet
  local function seek(pat, i)
    while true do
      local q = find(s, pat, i)
      if q then return q end
      i = math.max(i, #s + 1) - pos + 1
      more()
    end
  end
  -- the value starting at pos, as text
  local function text()
    local from, depth = 0, 0 -- `from` counts from pos, as reading on moves pos
    while true do
      local q = seek('["{}%[%],]', pos + from)
      local c = byte(s, q)
      if c == 34 then
        from = q - pos + 1
        while true do
          q = seek('["\\]', pos + from)
          from = q - pos + 1
          if byte(s, q) == 34 then break end
          from = from + 1 -- skip the escaped character
        end
      elseif c == 123 or c == 91 then depth = depth + 1
      elseif depth == 0 then q = q - 1 -- the end of a number or word
      elseif c ~= 44 then depth = depth - 1
      end
      if depth == 0 then
        local v = sub(s, pos, q)
        pos = q + 1
        return v
      end
      from = q - pos + 1
    end
  end
  expect(123)
  while peek() ~= 125 do
    local key = J.decode(text())
    expect(58)
    if peek() == 91 then
      pos = pos + 1
      while peek() ~= 93 do
        on(key, J.decode(text()))
        if peek() ~= 93 then expect(44) end
      end
      pos = pos + 1
    else text() end
    if peek() ~= 125 then expect(44) end
  end
end

return J
