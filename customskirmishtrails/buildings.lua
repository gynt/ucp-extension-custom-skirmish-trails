-- buildable_<building> of a mission: 1 makes the building available, 0 forbids it; empty keeps the
-- map's choice. A map keeps which buildings can be built in its building availability (map section
-- 1073, saved with the map and with every save). Once the mission's map has loaded, its values go
-- into that list and the game applies it to the build menu, so the mission's saves keep them.

local patches = require("customskirmishtrails.patches")

local buildings = {}

-- The buildings of the map's list in its order (Scenario Events' list of 66 entries); false for the
-- keeps, which a mission can't change.
buildings.NAMES = modules["scenario-events"]:buildingNames()

local KNOWN = {}
for _, name in ipairs(buildings.NAMES) do
  if name then KNOWN["buildable_" .. name] = true end
end

---True when `column` is a buildable_ column of a building this version knows.
function buildings.known(column)
  return KNOWN[column] == true
end

local list, commit = nil, nil

function buildings.enable()
  if list == nil then
    list, commit = patches.bindBuildingAvailability()
  end
  return list ~= nil
end

---Applies the buildable_ values of the mission `entry` to the map that has just loaded.
function buildings.apply(entry)
  if list == nil or entry == nil then return end
  local changed = false
  for index, name in ipairs(buildings.NAMES) do
    local value = name and entry["buildable_" .. name] or nil
    if value ~= nil then
      core.writeSmallInteger(list + 2 * (index - 1), value)
      changed = true
    end
  end
  if changed then commit() end
end

return buildings
