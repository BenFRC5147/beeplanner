-- Fake OpenOS `filesystem` API: only what beedump uses.
local M = {}
function M.concat(a, b) return (a:gsub("/+$", "")) .. "/" .. (b:gsub("^/+", "")) end
function M.exists(p) local f = io.open(p, "rb"); if f then f:close(); return true end return false end
function M.remove(p) return os.remove(p) end
function M.rename(a, b) return os.rename(a, b) end
return M
