-- canvas.lua -- drawing on the screen: text, boxes, wrapping and clickable zones.
local component = require("component")
local unicode = require("unicode")

local gpu = component.gpu
local W, H = gpu.maxResolution()
if W > 160 then W = 160 end
if H > 50 then H = 50 end
gpu.setResolution(W, H)

local K = {
  bg = 0x101418, panel = 0x181e24, bar = 0x24303c, fg = 0xd8dee4, dim = 0x7a8894, hi = 0xffffff,
  sel = 0x2e4a66, ok = 0x6fcf6f, bad = 0xff6f5f, warn = 0xffc04a, acc = 0x5fb4ff, bee = 0xffd24a,
  input = 0x0c1014, queen = 0xff7fd0,
}

-- Draws straight into a GPU video buffer when the GPU has them (then copies it to the screen
-- in one go, so nothing flickers), or onto the screen. Only the plain text of each line is
-- kept in Lua, for screen dumps: OC is short of memory.
local buf
if gpu.allocateBuffer then
  local ok, id = pcall(gpu.allocateBuffer, W, H)
  if ok and id then buf = id end
end
local lines = {}
local curFg, curBg
local function colors(fg, bg)
  if fg ~= curFg then gpu.setForeground(fg); curFg = fg end
  if bg ~= curBg then gpu.setBackground(bg); curBg = bg end
end
local function overlay(y, x, s, n)
  local l = lines[y]
  lines[y] = unicode.sub(l, 1, x - 1) .. s .. unicode.sub(l, x + n)
end
local zones = {}
local function newFrame()
  zones = {}
  if buf then gpu.setActiveBuffer(buf) end
  colors(K.fg, K.bg)
  gpu.fill(1, 1, W, H, " ")
  local blank = string.rep(" ", W)
  for y = 1, H do lines[y] = blank end
end
local function put(x, y, s, fg, bg, maxw)
  if y < 1 or y > H or x > W then return 0 end
  s = tostring(s)
  local n = unicode.len(s)
  if maxw and n > maxw then
    s = maxw > 1 and (unicode.sub(s, 1, maxw - 1) .. "…") or unicode.sub(s, 1, maxw)
    n = unicode.len(s)
  end
  if x + n - 1 > W then s = unicode.sub(s, 1, W - x + 1); n = W - x + 1 end
  if n <= 0 then return 0 end
  colors(fg or K.fg, bg or K.bg)
  gpu.set(x, y, s)
  overlay(y, x, s, n)
  return n
end
local function fill(x, y, w, h, bg)
  if w <= 0 or h <= 0 then return end
  colors(curFg or K.fg, bg)
  gpu.fill(x, y, w, h, " ")
  local sp = string.rep(" ", w)
  for yy = y, math.min(H, y + h - 1) do overlay(yy, x, sp, w) end
end
local function flush()
  if buf then
    gpu.bitblt(0, 1, 1, W, H, buf, 1, 1)
  end
end
-- wrap text to width w, returns lines
local function wrap(s, w)
  local out = {}
  for para in (tostring(s) .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in para:gmatch("%S+") do
      if line == "" then line = word
      elseif unicode.len(line) + 1 + unicode.len(word) <= w then line = line .. " " .. word
      else out[#out + 1] = line; line = word end
      while unicode.len(line) > w do out[#out + 1] = unicode.sub(line, 1, w); line = unicode.sub(line, w + 1) end
    end
    out[#out + 1] = line
  end
  return out
end

-- clickable areas {x1,y1,x2,y2,fn}; the last one drawn is on top
local function zone(x1, y1, x2, y2, fn) zones[#zones + 1] = { x1, y1, x2, y2, fn } end
local function click(x, y)
  for i = #zones, 1, -1 do
    local z = zones[i]
    if x >= z[1] and x <= z[3] and y >= z[2] and y <= z[4] then z[5](); return end
  end
end

-- a button; returns the x after it, with a gap. `faint` ones lead nowhere but still work.
local function button(x, y, label, on, fn, faint)
  local w = put(x, y, " " .. label .. " ", on and K.bg or faint and K.dim or K.hi, on and K.acc or K.bar)
  zone(x, y, x + w - 1, y, fn)
  return x + w + 1
end

local function blank()
  gpu.setBackground(K.bg)
  gpu.fill(1, 1, W, H, " ")
end
-- leave the screen as OpenOS expects it
local function close()
  if buf then pcall(gpu.setActiveBuffer, 0); pcall(gpu.freeBuffer, buf); buf = nil end
  gpu.setForeground(0xffffff)
  gpu.setBackground(0x000000)
  gpu.fill(1, 1, W, H, " ")
  require("term").setCursor(1, 1)
end

return { W = W, H = H, K = K, newFrame = newFrame, put = put, fill = fill, flush = flush, wrap = wrap,
  zone = zone, click = click, button = button, blank = blank, close = close }
