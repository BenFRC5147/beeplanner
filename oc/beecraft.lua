-- beecraft.lua -- runs on the robot that crafts species templates for beeloop.
-- beeloop puts a copy of the utility template in the robot's slot 1 and a species gene sample in slot 2;
-- this crafts them into the species template, which lands in slot 16 for beeloop to take.
-- The robot needs a Crafting Upgrade and an Inventory Upgrade, and a Charger next to it.
-- The transposer that reaches it must be at its front, back, top or bottom: its sides are other slots.
-- To start it whenever the robot boots, add the line  beecraft  to /home/.shrc
local component = require("component")
local event = require("event")
local robot = require("robot")
if not component.isAvailable("crafting") then io.stderr:write("This robot has no Crafting Upgrade.\n") return end
if robot.inventorySize() < 16 then io.stderr:write("This robot needs an Inventory Upgrade (16 slots).\n") return end
local craft = component.crafting.craft
robot.select(16) -- the result goes to the selected slot first
print("beecraft: crafts what beeloop puts in slots 1 and 2. Ctrl+C stops.")
local failed -- the counts that didn't craft, so it doesn't try them again and again
while true do
  local key = robot.count(1) .. "/" .. robot.count(2)
  if robot.count(1) > 0 and robot.count(2) > 0 and robot.count(16) == 0 and key ~= failed then
    local ok, n = craft(1)
    if ok and (n or 0) > 0 then print("Crafted a template.") failed = nil
    else print("Slots 1 and 2 don't craft into anything: take them out.") failed = key end
  elseif robot.count(1) == 0 or robot.count(2) == 0 then failed = nil end
  if event.pull(1, "interrupted") then print("beecraft stopped.") break end
end
