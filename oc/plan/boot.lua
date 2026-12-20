-- boot.lua -- starts the bundled beeplan, unloads it when it ends, and starts the new one when
-- beeplan.lua has changed. It's a tail call from the bundle, so that nothing keeps the old
-- program in memory while the new one loads.
-- `names` are the bundle's modules: OpenOS keeps loaded modules after a program quits.
local names, app, home, after = ...
home = (home and home:match("^/")) and home or "/home"
local self = home .. "/beeplan.lua"
-- beeupdate, once set up and with an Internet Card, gets newer programs first; then the new beeplan starts
if after ~= "updated" then
  local okC, component = pcall(require, "component")
  local up = home .. "/beeupdate.lua"
  local has = io.open(home .. "/beeupdate.cfg", "r")
  if has then has:close() end
  if has and okC and component.isAvailable and component.isAvailable("internet") then
    local chunk = loadfile(up)
    local ok, res = false, nil
    if chunk then ok, res = pcall(chunk, "quiet") end
    if ok and res == "updated" then
      for _, n in ipairs(names) do package.loaded[n], package.preload[n] = nil, nil end
      app, names = nil, nil
      local new, err = loadfile(self)
      if new then return new(home, "updated") end
      print("beeplan: the new " .. self .. " doesn't load: " .. tostring(err))
      return
    elseif ok and res == "busy" then print("beeupdate: a breeding run isn't finished, so no update now")
    elseif not ok then print("beeupdate: " .. tostring(res)) end
  end
end
local res = app(home, self)
app = nil
for _, n in ipairs(names) do package.loaded[n], package.preload[n] = nil, nil end
names = nil
if res ~= "reload" then return end
local chunk, err = loadfile(self)
if not chunk then
  print("beeplan: the new " .. self .. " doesn't load: " .. tostring(err))
  return
end
return chunk(home)
