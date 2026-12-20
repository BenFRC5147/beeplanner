-- A fake OpenOS computer for running the bundled beeplan: GPU, keyboard, glasses, database,
-- ME system, chat box and filesystem, with a queue of events to feed it.
-- usage: local rig = dofile("tests/mock/rig.lua")(outDir, { W=, H=, grid=false })
return function(outDir, o)
  o = o or {}
  local rig = { W = o.W or 160, H = o.H or 50, queue = {}, shots = {}, hud = {}, chat = {}, calls = 0, mtimes = {}, freeKB = 1500 }

  -- utf8 helpers standing in for OpenOS's unicode library
  local CH = "[%z\1-\127\194-\244][\128-\191]*"
  local function chars(s) local t = {}; for c in s:gmatch(CH) do t[#t + 1] = c end return t end
  package.loaded.unicode = {
    len = function(s) return select(2, s:gsub(CH, "")) end,
    sub = function(s, i, j)
      local t = chars(s); local n = #t
      j = j or n
      if i < 0 then i = n + i + 1 end
      if j < 0 then j = n + j + 1 end
      if i < 1 then i = 1 end
      if j > n then j = n end
      return table.concat(t, "", i, j)
    end,
    char = function(c) return string.char(c) end,
  }

  -- GPU: a grid of cells (or nothing, for memory tests)
  local W, H = rig.W, rig.H
  local grid = {}
  if o.grid ~= false then for y = 1, H do grid[y] = {}; for x = 1, W do grid[y][x] = " " end end end
  local function count() rig.calls = rig.calls + 1 end
  local gpu = {
    maxResolution = function() return W, H end,
    setResolution = function() return true end,
    setForeground = count,
    setBackground = count,
    fill = function(x, y, w, h, ch)
      for yy = y, y + h - 1 do for xx = x, x + w - 1 do if grid[yy] and xx <= W then grid[yy][xx] = ch end end end
    end,
    set = function(x, y, s)
      count()
      if grid[y] then for i, c in ipairs(chars(s)) do if x + i - 1 <= W then grid[y][x + i - 1] = c end end end
    end,
  }
  function rig.screen()
    local t = {}
    for y = 1, H do t[y] = (table.concat(grid[y]):gsub("%s+$", "")) end
    return table.concat(t, "\n")
  end

  -- OpenGlasses terminal, recording what the panel draws
  local function widget(kind)
    local w = { kind = kind }
    for _, m in ipairs({ "setPosition", "setSize", "setColor", "setAlpha", "setScale", "setItem" }) do w[m] = function() end end
    w.setText = function(t) rig.hud[#rig.hud + 1] = t end
    return w
  end
  local dbSlots = {}
  rig.comps = {
    gpu = gpu,
    glasses = {
      addRect = function() return widget("rect") end,
      addTextLabel = function() return widget("text") end,
      addItem = function() rig.hud.items = (rig.hud.items or 0) + 1; return widget("item") end,
      removeAll = function() if o.grid == false then rig.hud = {} end end,
      getBindPlayers = function() return "Tester" end,
    },
    database = { address = "db-1", clear = function(s) dbSlots[s] = nil end, get = function(s) return dbSlots[s] end },
    me_interface = { store = function(f, _, slot)
      if f.label:find("Drone") then dbSlots[slot] = { label = f.label }; return true end
      return false
    end },
    chat_box = { setName = function() end, say = function(t) rig.chat[#rig.chat + 1] = t end },
  }
  package.loaded.component = setmetatable({
    list = function(kind, exact)
      local ks, i = {}, 0
      for k in pairs(rig.comps) do if not kind or k == kind or (not exact and k:find(kind, 1, true)) then ks[#ks + 1] = k end end
      table.sort(ks)
      return function() i = i + 1; return ks[i], ks[i] end
    end,
    proxy = function(a) return rig.comps[a] end,
    methods = function(a) local t = {}; for k in pairs(rig.comps[a]) do t[k] = false end return t end,
    isAvailable = function(k) return rig.comps[k] ~= nil end,
  }, { __index = rig.comps })

  local clock = 0
  os.sleep = function(s) clock = clock + (s or 0) end
  package.loaded.computer = { uptime = function() return clock end,
    freeMemory = function() return rig.freeMemory and rig.freeMemory() or 1500 * 1024 end }
  local function exists(p) local f = io.open(p, "rb"); if f then f:close(); return true end return false end
  package.loaded.filesystem = {
    concat = function(a, b) return (a:gsub("/+$", "")) .. "/" .. (b:gsub("^/+", "")) end,
    exists = exists,
    remove = os.remove,
    -- a real write changes the time; tests can also set rig.mtimes[path] themselves
    rename = function(a, b) rig.mtimes[b] = (rig.mtimes[b] or 1) + 1; return os.rename(a, b) end,
    lastModified = function(p) return exists(p) and (rig.mtimes[p] or 1) or 0 end,
  }
  package.loaded.term = { setCursor = function() end }

  -- events: {"key_down", ...}, {"idle"} (nothing within the timeout), or a function to run in between
  function rig.push(e) rig.queue[#rig.queue + 1] = e end
  function rig.key(ch, code) rig.push({ "key_down", "kbd", ch, code }) end
  function rig.type(s) for c in s:gmatch(".") do rig.key(c:byte(), 0) end end
  function rig.say(user, msg) rig.push({ "chat_message", "chat-addr", user, msg }) end
  function rig.shot(name)
    rig.push(function()
      rig.shots[name] = rig.screen()
      local f = io.open(outDir .. "/screen_" .. name .. ".txt", "w"); f:write(rig.shots[name], "\n"); f:close()
    end)
  end
  package.loaded.event = { pull = function()
    while true do
      local e = table.remove(rig.queue, 1)
      if not e then return "interrupted" end
      if type(e) == "function" then e()
      elseif e[1] == "idle" then return nil
      else return table.unpack(e) end
    end
  end }

  -- OpenOS adds each chunk of a file to a string, so read("*a") briefly needs twice the file
  -- size, and loadfile joins 1 KB pieces. Only wanted when memory is measured.
  function rig.openosIo()
    local open = io.open
    io.open = function(p, mode)
      local f, e = open(p, mode)
      if not f or (mode or "r"):find("w") then return f, e end
      return setmetatable({}, { __index = {
        read = function(_, fmt)
          if fmt ~= "*a" then return f:read(fmt) end
          local s = ""
          while true do
            local c = f:read(8192)
            if not c then return s end
            s = s .. c
          end
        end,
        lines = function() return f:lines() end,
        close = function() return f:close() end,
      } })
    end
    loadfile = function(p, ...)
      local f, e = open(p, "r")
      if not f then return nil, e end
      local t = {}
      while true do local c = f:read(1024); if not c then break end t[#t + 1] = c end
      f:close()
      return load(table.concat(t), "=" .. p, ...)
    end
  end
  return rig
end
