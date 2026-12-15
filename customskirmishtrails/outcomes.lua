-- Trail memory. A format-2 mission's `remember` names outcomes, each with a Scenario Events
-- condition. At every win of the mission each outcome is kept when its condition holds and dropped
-- when it doesn't, so the mission's last win counts. A mission's `remembered` gives its rules the
-- values listed under each outcome kept, in the order of the outcomes' names. A trail keeps its
-- outcomes in a user data file, one name per line.

local memory = require("customskirmishtrails.memory")
local storage = require("customskirmishtrails.storage")

local outcomes = {}

local paths = {} -- trailName -> the user data file of its outcomes
local kept = {}  -- trailName -> { [name] = true }, read on first use
local missions = setmetatable({}, { __mode = "k" }) -- mission entry -> { trail, remember, remembered }

---Gives the mission `entry` of `trail` its memory fields ({ remember, remembered }, nil for none).
function outcomes.set(entry, trail, fields)
  if fields ~= nil then
    missions[entry] = { trail = trail, remember = fields.remember, remembered = fields.remembered }
  end
end

---True when a mission of `trail` (of any trail for nil) has memory fields.
function outcomes.used(trail)
  for _, mission in pairs(missions) do
    if trail == nil or mission.trail == trail then return true end
  end
  return false
end

---Keeps the outcomes of `trail` in the user data file `path`.
function outcomes.install(trail, path)
  paths[trail] = path
end

local function namesOf(trail)
  if kept[trail] == nil and paths[trail] ~= nil then
    local names = {}
    for name in (storage.read(paths[trail]) or ""):gmatch("[^\r\n]+") do
      names[name] = true
    end
    kept[trail] = names
  end
  return kept[trail]
end

---At a win of `trail`'s mission at `row`: keeps each outcome of its remember whose condition holds
---now and drops each whose condition doesn't.
function outcomes.record(trail, row)
  local registry = memory.REGISTRY[trail]
  local mission = registry and missions[registry[row + 1]]
  local names = mission and mission.remember and namesOf(trail)
  if names == nil then return end
  local changed = false
  for name, condition in pairs(mission.remember) do
    local holds = modules["scenario-events"]:holds(condition, "remember." .. name)
    if holds ~= nil and (names[name] == true) ~= holds then
      names[name], changed = holds or nil, true
    end
  end
  if not changed then return end
  local lines = {}
  for name in pairs(names) do
    lines[#lines + 1] = name
  end
  table.sort(lines)
  local ok, err = storage.write(paths[trail], table.concat(lines, "\n") .. "\n")
  if not ok then
    log(WARNING, "could not save the trail's outcomes: " .. tostring(err))
  end
end

---The rules of the mission `entry` (`rules`, nil for none) with the values its remembered gives for
---the outcomes kept.
function outcomes.rules(entry, rules)
  local mission = missions[entry]
  local remembered = mission and mission.remembered
  local names = remembered and namesOf(mission.trail)
  if names == nil then return rules end
  local ordered = {}
  for name in pairs(remembered) do
    if names[name] then ordered[#ordered + 1] = name end
  end
  if #ordered == 0 then return rules end
  table.sort(ordered)
  local result = {}
  for key, value in pairs(rules or {}) do
    result[key] = value
  end
  for _, name in ipairs(ordered) do
    for key, value in pairs(remembered[name]) do
      result[key] = value
    end
  end
  return result
end

return outcomes
