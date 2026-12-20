-- Runs oc/beeupdate.lua, and beeplan's start (oc/plan/boot.lua), against a fake Internet Card that serves a fake
-- repository from memory, with /home in a temporary folder. Also checks the real oc/manifest.txt.
-- usage: lua tests/lua/run_update.lua <out dir>
local out = arg[1] or "tests/out/update"
local fails, checks = 0, 0
local function check(c, what) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. what) end end
local realOpen, realRemove, realRename, realPrint, realSleep, realLoadfile = io.open, os.remove, os.rename, print, os.sleep, loadfile

-- the fake repository and network
local repo, served, down, slow = {}, {}, false, false
local function publish(version, files)
  repo = {}
  local m = { "version " .. version }
  for _, f in ipairs(files) do m[#m + 1] = f[1] .. " oc/" .. f[2] .. " " .. f[2]; repo["oc/" .. f[2]] = f[3] end
  repo["oc/manifest.txt"] = table.concat(m, "\n") .. "\n"
end
local clock = 0
local inet = {
  request = function(url)
    local path = url:match("^https://raw%.githubusercontent%.com/me/bees/main/(.*)$")
    served[#served + 1] = path or url
    local body, pos, tries = path and repo[path], 1, 0
    return {
      finishConnect = function() if down then return nil, "unknown host" end; if slow then return false end; tries = tries + 1; return tries > 1 end,
      response = function() return body and 200 or 404, body and "OK" or "Not Found" end,
      read = function(n)
        if not body then return nil end
        if pos > #body then return nil end
        local c = body:sub(pos, pos + 999); pos = pos + 1000; return c
      end,
      close = function() end,
    }
  end,
}
local hasInternet = true
package.loaded.component = { isAvailable = function(k) return k == "internet" and hasInternet end, internet = inet }
package.loaded.computer = { uptime = function() return clock end }
os.sleep = function(t) clock = clock + (t or 0) end

-- /home is a folder under `out`
os.execute('rm -rf "' .. out .. '" && mkdir -p "' .. out .. '"')
local function map(p) return (p:gsub("^/home/", out .. "/")) end
io.open = function(p, m) return realOpen(map(p), m) end
os.remove = function(p) return realRemove(map(p)) end
os.rename = function(a, b) return realRename(map(a), map(b)) end
loadfile = function(p, ...) return realLoadfile(map(p), ...) end
local function file(name) local f = realOpen(out .. "/" .. name, "r"); if not f then return nil end; local s = f:read("*a"); f:close(); return s end
local function put(name, s) local f = realOpen(out .. "/" .. name, "w"); f:write(s); f:close() end
local function clean() os.execute('rm -f "' .. out .. '"/* "' .. out .. '"/.shrc') end

local text
local function run(...)
  local said = {}
  print = function(...) local t = { ... }; for i = 1, #t do t[i] = tostring(t[i]) end; said[#said + 1] = table.concat(t, " ") end
  local chunk = assert(loadfile("oc/beeupdate.lua"))
  local ok, res = pcall(chunk, ...)
  print = realPrint
  text = table.concat(said, "\n")
  check(ok, "beeupdate " .. table.concat({ ... }, " ") .. " ran: " .. tostring(res))
  return res
end
local function has(s, what) check(text:find(s, 1, true), what .. " says: " .. s .. "\n" .. text) end

local V1 = { { "file", "beeplan.lua", "-- beeplan 1\n" }, { "file", "beeloop.lua", "-- beeloop 1\n" }, { "robot", "beecraft.lua", "-- beecraft 1\n" }, { "file", "beeupdate.lua", "-- up 1\n" }, { "robot", "beeupdate.lua", "-- up 1\n" } }
publish("v1", V1)

-- first time: needs to know where from
check(run() == "off", "no repository yet"); has("Where from?", "no repository yet")
check(run("quiet") == "off" and text == "", "quiet with no repository says nothing")
check(run("nonsense") == nil, "a bad name"); has("Not a repository", "a bad name")
-- install
check(run("me/bees") == "updated", "install"); has("Getting version v1", "install"); has("beeplan.lua (0 KB)", "install")
check(file("beeplan.lua") == "-- beeplan 1\n" and file("beeloop.lua") == "-- beeloop 1\n" and not file("beecraft.lua"), "install: the computer's files, not the robot's")
check(file("beeupdate.cfg"):find("repo=me/bees", 1, true) and file("beeupdate.ver") == "v1\n", "install: remembered")
-- the forms of the address
for _, a in ipairs({ "https://github.com/me/bees", "https://raw.githubusercontent.com/me/bees/main/oc/beeupdate.lua" }) do
  clean(); check(run(a) == "updated", "address " .. a); check(file("beeplan.lua") == "-- beeplan 1\n", "address " .. a)
end
-- nothing new: only the list is read
served = {}
check(run() == "same", "up to date"); has("Up to date (v1)", "up to date"); check(#served == 1, "up to date: only the list is read")
-- a new version
publish("v2", { { "file", "beeplan.lua", "-- beeplan 2\n" }, { "file", "beeloop.lua", "-- beeloop 2\n" } })
check(run("quiet") == "updated", "quiet update"); check(file("beeplan.lua") == "-- beeplan 2\n" and file("beeupdate.ver") == "v2\n", "quiet update: new files")
-- a missing file or a page that isn't Lua: the old one is kept, and the version isn't taken
publish("v3", { { "file", "beeplan.lua", "-- beeplan 3\n" }, { "file", "beeloop.lua", "<html>rate limited</html>" } })
repo["oc/beeplan.lua"] = nil
check(run() == "failed", "a bad download"); has("beeplan.lua: not got (HTTP 404)", "a bad download"); has("not a Lua file", "a bad download")
check(file("beeplan.lua") == "-- beeplan 2\n" and file("beeloop.lua") == "-- beeloop 2\n" and file("beeupdate.ver") == "v2\n", "a bad download: old files and version kept")
check(not file("beeloop.lua.new"), "a bad download: no leftovers")
-- no network, or a slow one: beeplan's start isn't held up
publish("v4", V1)
down = true; check(run("quiet") == "failed" and text == "", "no network, quiet"); check(run() == "failed", "no network"); has("Couldn't read the file list", "no network"); down = false
slow = true; local t0 = clock; check(run("quiet") == "failed", "slow network"); check(clock - t0 <= 6, "slow network: gives up within 5 s, took " .. (clock - t0)); slow = false
hasInternet = false; check(run() == "failed", "no card"); has("no Internet Card", "no card"); hasInternet = true
-- an unfinished breeding run: beeplan doesn't update then
put("beeloop.state", "going=no\n"); check(run("quiet") == "busy", "unfinished run"); check(file("beeupdate.ver") == "v2\n", "unfinished run: not updated")
check(run() == "updated", "by hand it updates all the same"); realRemove(out .. "/beeloop.state")
-- off
check(run("off") == nil and not file("beeupdate.cfg"), "off"); check(run("quiet") == "off", "off: beeplan stops checking")
-- the robot: only its files, and started on boot
clean(); put(".shrc", "echo hi")
check(run("robot", "me/bees") == "updated", "robot install"); check(file("beecraft.lua") == "-- beecraft 1\n" and not file("beeplan.lua"), "robot: only beecraft")
check(file(".shrc") == "echo hi\nbeeupdate quiet\nbeecraft\n", "robot: .shrc starts it: " .. tostring(file(".shrc")))
publish("v5", V1); check(run("quiet") == "updated", "robot quiet update"); check(file(".shrc") == "echo hi\nbeeupdate quiet\nbeecraft\n", "robot: .shrc not added to twice")

-- beeplan's start: it updates, then starts the new beeplan.lua instead of itself
do
  local boot = assert(loadfile("oc/plan/boot.lua"))
  clean(); run("me/bees")
  publish("v6", { { "file", "beeplan.lua", "-- new beeplan\nNEWRAN = (NEWRAN or 0) + 1\nreturn 'new ran', ...\n" } })
  local appRan = false
  local real = realOpen("oc/beeupdate.lua", "r"); put("beeupdate.lua", real:read("*a")); real:close()
  print = function() end
  local r, h, after = boot({}, function() appRan = true; return "quit" end, "/home")
  print = realPrint
  check(NEWRAN == 1 and r == "new ran" and after == "updated" and not appRan, "boot: the new beeplan starts after an update: " .. tostring(r))
  -- the new one doesn't check again; nor does one with nothing to update
  appRan = false; boot({}, function() appRan = true; return "quit" end, "/home", "updated"); check(appRan and NEWRAN == 1, "boot: no second check")
  served = {}; appRan = false; print = function() end; boot({}, function() appRan = true; return "quit" end, "/home"); print = realPrint
  check(appRan and #served == 1, "boot: up to date, it starts as before")
  hasInternet = false; served = {}; appRan = false; boot({}, function() appRan = true; return "quit" end, "/home"); hasInternet = true
  check(appRan and #served == 0, "boot: no card, no check")
end

-- the real list: every file exists and is Lua
io.open, os.remove, os.rename, os.sleep, loadfile = realOpen, realRemove, realRename, realSleep, realLoadfile
local m = assert(realOpen("oc/manifest.txt", "r")):read("*a")
check(m:match("^version %x+\n"), "manifest has a version")
local n = 0
for kind, from, to in m:gmatch("(%a+) (%S+) (%S+)") do
  n = n + 1
  local f = realOpen(from, "r"); check(f, "manifest: " .. from .. " exists")
  if f then check(f:read(2) == "--", "manifest: " .. from .. " is Lua"); f:close() end
  check(kind == "file" or kind == "robot", "manifest: kind " .. kind)
end
check(n == 7, "manifest lists 7 entries: " .. n)
print(("%s: beeupdate %d checks, %d failed"):format(_VERSION, checks, fails))
if fails > 0 then os.exit(1) end
