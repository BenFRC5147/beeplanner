-- OpenComputers lets a computer have 16 files open on a disk (maxHandles); the next open fails with a reason.
-- An unclosed file counts until Lua happens to collect it, so here it counts for good.
-- usage: local open, count = dofile("tests/mock/handles.lua")(io.open)
return function(real)
  local n = 0
  local function open(p, mode)
    if n >= 16 then
      if not (mode or "r"):find("[wa]") then local f = real(p, mode); if not f then return nil, "file not found" end f:close() end
      return nil, "too many open handles"
    end
    local f, e = real(p, mode)
    if not f then return nil, "file not found" end
    n = n + 1
    local o = {}
    return setmetatable(o, { __index = function(_, k)
      return function(_, ...)
        if k == "close" and not rawget(o, "shut") then rawset(o, "shut", true); n = n - 1 end
        return f[k](f, ...)
      end
    end })
  end
  return open, function() return n end
end
