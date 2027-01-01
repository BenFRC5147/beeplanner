-- beeupdate.lua -- installs and updates the bee programs from their GitHub repository. Needs an Internet Card.
--   beeupdate <owner>/<repo>   first time: remembers where they are, and installs them
--   beeupdate                  updates them to the newest version
--   beeupdate robot <owner>/<repo>   on the crafting robot: only beecraft, started on boot
--   beeupdate off              forgets the repository: beeplan stops checking for updates
-- beeplan runs it with `quiet` when it starts. It reads oc/manifest.txt from the repository: a version and the files.
local component = require("component")
local computer = require("computer")

local HOME = "/home/"
local CFG, VER = HOME .. "beeupdate.cfg", HOME .. "beeupdate.ver"
local args = { ... }
local quiet = args[1] == "quiet"
local function say(s) if not quiet then print(s) end end

local function readAll(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a"); f:close()
  return s
end
local function writeAll(path, s)
  local f = assert(io.open(path, "w")); f:write(s); f:close()
end
local function readCfg()
  local s = readAll(CFG)
  if not s then return nil end
  local c = {}
  for k, v in s:gmatch("(%w+)=([^\n]*)") do c[k] = v end
  return c.repo and c or nil
end

-- the response body, written to `path` if given; or nil and why. Gives up after `limit` seconds without data.
local function get(url, path, limit)
  local inet = component.isAvailable("internet") and component.internet
  if not inet then return nil, "no Internet Card" end
  local ok, h = pcall(inet.request, url)
  if not ok or not h then return nil, tostring(h) end
  local till = computer.uptime() + limit
  while true do
    local done, e = h.finishConnect()
    if done then break end
    if done == nil then h.close(); return nil, tostring(e) end
    if computer.uptime() > till then h.close(); return nil, "no answer" end
    os.sleep(0.1)
  end
  local code = h.response and h.response()
  if code and code ~= 200 then h.close(); return nil, "HTTP " .. tostring(code) end
  local out, parts, n = path and io.open(path, "w"), {}, 0
  while true do
    local c, e = h.read(65536)
    if c == nil then
      if e then h.close(); if out then out:close() end; return nil, tostring(e) end
      break
    end
    if c == "" then
      if computer.uptime() > till then h.close(); if out then out:close() end; return nil, "no answer" end
      os.sleep(0.05)
    else
      till = computer.uptime() + limit
      n = n + #c
      if out then out:write(c) else parts[#parts + 1] = c end
    end
  end
  h.close()
  if out then out:close(); return n end
  return table.concat(parts)
end

if args[1] == "off" then
  os.remove(CFG); os.remove(VER)
  print("Forgotten. beeplan won't check for updates. To start again: beeupdate <owner>/<repo>")
  return
end

local cfg = readCfg() or {}
local robot = args[1] == "robot"
local repo = robot and args[2] or (not quiet and args[1]) or nil
if repo then
  local o, r, b = repo:match("^https?://raw%.githubusercontent%.com/([^/]+)/([^/]+)/([^/]+)")
  if not o then o, r = repo:match("^https?://github%.com/([^/]+)/([^/%.]+)") end
  if not o then o, r = repo:match("^([%w%-_%.]+)/([%w%-_%.]+)$") end
  if not o then print("Not a repository: " .. repo .. ". For example: beeupdate someone/gtnhbees"); return end
  cfg = { repo = o .. "/" .. r, branch = b or "main", robot = robot and "yes" or "no" }
  writeAll(CFG, ("repo=%s\nbranch=%s\nrobot=%s\n"):format(cfg.repo, cfg.branch, cfg.robot))
  os.remove(VER) -- a new place: everything is fetched again
end
if not cfg.repo then
  if not quiet then print("Where from? For example: beeupdate someone/gtnhbees   (on the robot: beeupdate robot someone/gtnhbees)") end
  return "off"
end
-- a run left unfinished could meet a program that reads its state differently
if quiet and cfg.robot ~= "yes" then
  local f = io.open(HOME .. "beeloop.state", "r")
  if f then f:close(); return "busy" end
end

local base = ("https://raw.githubusercontent.com/%s/%s/"):format(cfg.repo, cfg.branch)
local man, why = get(base .. "oc/manifest.txt", nil, quiet and 5 or 20)
if not man or not man:match("^version ") then
  if quiet then return "failed" end
  print("Couldn't read the file list from " .. base .. ": " .. tostring(why or "it isn't one")); return "failed"
end
local version = man:match("^version (%S+)")
if version == (readAll(VER) or ""):match("%S+") then say("Up to date (" .. version .. ")."); return "same" end

local want = cfg.robot == "yes" and "robot" or "file"
local list = {}
for kind, from, to in man:gmatch("(%a+) (%S+) (%S+)") do if kind == want then list[#list + 1] = { from, to } end end
if quiet then print("beeupdate: getting version " .. version .. " (" .. #list .. " files)") else print("Getting version " .. version .. ":") end
local failed = 0
for _, f in ipairs(list) do
  local tmp = HOME .. f[2] .. ".new"
  local n, e = get(base .. f[1], tmp, 20)
  local head = n and (readAll(tmp) or ""):sub(1, 2)
  if n and n > 0 and head == "--" then
    os.remove(HOME .. f[2]); os.rename(tmp, HOME .. f[2])
    print(("  %s (%d KB)"):format(f[2], math.floor(n / 1024 + 0.5)))
  else
    os.remove(tmp); failed = failed + 1
    print("  " .. f[2] .. ": not got (" .. tostring(e or "not a Lua file") .. "), the old one is kept")
  end
end
if failed > 0 then print(failed .. " file(s) not updated: try beeupdate again."); return "failed" end
writeAll(VER, version .. "\n")
if cfg.robot == "yes" then
  local shrc = readAll(HOME .. ".shrc") or ""
  if not shrc:find("beecraft", 1, true) then writeAll(HOME .. ".shrc", shrc .. (shrc ~= "" and not shrc:find("\n$") and "\n" or "") .. "beeupdate quiet\nbeecraft\n") end
  print("Done. The robot updates and starts beecraft when it boots.")
else
  print("Done. beeplan checks for updates when it starts" .. (component.isAvailable("internet") and "." or ", with an Internet Card in."))
end
return "updated"
