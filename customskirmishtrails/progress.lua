local endscreen = require("customskirmishtrails.endscreen")
local memory = require("customskirmishtrails.memory")
local outcomes = require("customskirmishtrails.outcomes")
local patches = require("customskirmishtrails.patches")
local storage = require("customskirmishtrails.storage")

local progress = {}

-- Each native victory branch computes the new furthest row in EAX, then stores it.
-- These sites are downstream of the winner check and the scenario win handover.
local WIN_STORES = {
  firstEditionTrail = { fn = "win", offset = 0x359, bytes = "8D 41 01 A3 ? ? ? ? 7D" },
  warchestTrail = { fn = "win", offset = 0x2F7, bytes = "8D 47 01 A3 ? ? ? ? 7D" },
  extremeTrail = { fn = "win", offset = 0x286, bytes = "8D 42 01 A3 ? ? ? ? 7D" },
}
-- After a win both branches store the next selected row from a register: "mov [selected], reg".
local SELECT_STORES = {
  firstEditionTrail = { fn = "win", offset = 0x374, bytes = "89 0D ? ? ? ? 66 85 D2", register = "ECX" },
  warchestTrail = { fn = "win", offset = 0x312, bytes = "89 3D ? ? ? ? 66 85 C9", register = "EDI" },
  extremeTrail = { fn = "win", offset = 0x2A1, bytes = "89 15 ? ? ? ? 66 85 C9", register = "EDX" },
}
-- Every win of a trail mission, a replay and the end included, reaches "cmp row, [furthest]" before
-- the game branches on them, after it stored the months the mission took when they are fewer than
-- its months taken or these are negative (-1 before it is played, -1200 when a chicken skipped it).
-- The trail screen spends a chicken for each -1200, so a skipped mission's win gives it back.
local WIN_COMPARES = {
  firstEditionTrail = { fn = "win", offset = 0x34E, bytes = "3B 0D ? ? ? ? 7C 11" },
  warchestTrail = { fn = "win", offset = 0x2EC, bytes = "3B 3D ? ? ? ? 7C 11" },
  extremeTrail = { fn = "win", offset = 0x27B, bytes = "3B 15 ? ? ? ? 7C 11" },
}
-- A chicken has advanced the selected and the furthest row of every trail and marked the skipped
-- row in the months taken when the click handler reaches "mov ecx, trails / call dates" (the
-- trail's number is pushed), the call that recomputes the trails' dates from the months taken.
local CHICKEN_SITE = { fn = "click", offset = 0x71, bytes = "B9 ? ? ? ? E8 ? ? ? ? 29 2D" }
-- Where the user config writer saves each trail's furthest row, selected row and months taken:
-- "push esi / push count / push 4 / push address / call fwrite".
local CONFIG_ROWS = {
  firstEditionTrail = { furthest = 0x00, selected = 0x1E, months = 0x4E },
  warchestTrail = { furthest = 0x6F, selected = 0x7E, months = 0x9C },
  extremeTrail = { furthest = 0xAE, selected = 0xBD, months = 0xDB },
}

local stores = {} -- trailName -> { trail, furthest, selected, path, count, route, months } once the win store is detoured
local chickenHooked = false
local chickenSite = nil
local recomputeDates = nil -- thiscall (trails, trail number), once found

---True while Recorder plays a replay or seeks in it: the trail's files and rewards are left alone.
local function replaying()
  local recorder = modules.recorder
  if recorder == nil or type(recorder.getInputState) ~= "function" then return false end
  local ok, activity = pcall(recorder.getInputState, recorder)
  return ok and type(activity) == "table" and activity.mode == "play"
end

---The furthest row and the months taken of each row kept in the progress file `name`: the
---furthest row on the first line, the rows' months taken on the second. Without that line a row
---before the furthest took 0 months.
local function readProgress(name, count)
  local text = storage.read(name) or ""
  local value = tonumber(text:match("^%s*(%d+)"))
  local furthest = value and math.min(value, count) or 0
  local months, line = {}, text:match("^%s*%d+%s*\n([^\n]*)") or ""
  for number in line:gmatch("%-?%d+") do
    if #months == count then break end
    table.insert(months, tonumber(number))
  end
  for row = 1, count do
    months[row] = months[row] or (row <= furthest and 0 or -1)
  end
  return furthest, months
end

local function saveProgress(state, furthest)
  if replaying() then return end
  local months = {}
  for row = 0, state.count - 1 do
    months[row + 1] = tostring(core.readInteger(state.months + row * 4))
  end
  local ok, err = storage.write(state.path, string.format("%d\n%s\n", furthest, table.concat(months, " ")))
  if not ok then
    log(WARNING, "could not save trail progress: " .. tostring(err))
  end
end

---A node's reward of `chickens` on `trail`, added to its chicken budget for the next trail screen.
local function giveChickens(trail, chickens)
  for index, name in pairs(memory.TRAIL_TYPES) do
    if name == trail and patches.addChickens(index, chickens) then
      return
    end
  end
  log(WARNING, "the trail screen's chicken code was not found; a reward of chickens is not given")
end

---Keeps the win of the route's node at `row` with the players alive now and gives its reward.
local function recordWin(state, row)
  if replaying() then return end
  local chickens = state.route:recordResult(row, modules["scenario-events"]:playerFacts())
  if chickens > 0 then
    giveChickens(state.trail, chickens)
  end
end

---The win store of `trail`, detoured once: with a route the won row is passed and, for a route of
---side missions or parallel paths or the win of an end, the furthest row becomes its frontier; the
---furthest row is saved when a path is set.
local function winStore(trail, purpose)
  if stores[trail] ~= nil then
    return stores[trail]
  end
  local site = patches.siteAddress(WIN_STORES[trail], purpose)
  local selected = memory.TRAIL_PROGRESS_ADDRESSES[trail]
  if site == nil or selected == nil then return nil end
  local store = site + 3
  local state = { trail = trail, furthest = core.readInteger(store + 1), selected = selected }
  local stub = patches.luaStub(function(registers)
    local r = state.route
    if r ~= nil then
      local row = core.readInteger(state.selected)
      r:pass(row)
      if r.graph or r:isEnd(row) then
        registers.EAX = r:frontier()
      end
    end
    local value = registers.EAX
    if state.path ~= nil and value >= 1 and value <= state.count then
      saveProgress(state, value)
    end
    return registers
  end)
  -- pushfd / call stub / popfd, then the store: the jge after the store reads the flags of the
  -- row's compare before it, which a Lua detour doesn't keep
  core.insertCode(store, 5, { 0x9C, core.callTo(stub), 0x9D }, nil, "after")
  stores[trail] = state
  return state
end

---Calls before the compare of the won row of `state`'s trail with its furthest row, once: with a
---route the row is passed, its win kept and an end ends the trail; a win before the furthest row,
---which doesn't reach the win store, saves the progress file. False when the site is not found.
local function hookWins(state, purpose)
  if state.winsHooked then return true end
  local compare = patches.siteAddress(WIN_COMPARES[state.trail], purpose)
  if compare == nil then return false end
  local won = patches.luaStub(function(registers)
    local row = core.readInteger(state.selected)
    local r = state.route
    if r ~= nil then
      r:pass(row)
      recordWin(state, row)
      endscreen.won(state.trail, row)
      if state.endAt ~= nil then
        state.endAt(r:isEnd(row) and row or r.count - 1)
      end
    end
    if state.outcomes and not replaying() then
      outcomes.record(state.trail, row)
    end
    local furthest = core.readInteger(state.furthest)
    if state.path ~= nil and row < furthest then
      saveProgress(state, math.min(furthest, state.count))
    end
    return registers
  end)
  -- the call runs before the compare, so the branch after it reads the compare's flags
  core.insertCode(compare, 6, { core.callTo(won) }, nil, "after")
  state.winsHooked = true
  return true
end

local function onChicken()
  local trail = memory.TRAIL_TYPES[core.readInteger(memory.CURRENT_TRAIL_TYPE)]
  local state = trail and stores[trail]
  local r = state and state.route
  if r ~= nil then
    -- the game skipped its furthest row and moved past it
    r:pass(core.readInteger(state.furthest) - 1)
    if r.graph then
      core.writeInteger(state.furthest, r:frontier())
      core.writeInteger(state.selected, r:suggest())
    end
  end
  if state ~= nil and state.path ~= nil then
    saveProgress(state, math.min(core.readInteger(state.furthest), state.count))
  end
end

---Detours the chicken site once and binds the game's date recompute that it calls.
local function hookChicken()
  if chickenHooked then return true end
  chickenSite = chickenSite or patches.siteAddress(CHICKEN_SITE, "chicken skips")
  local dates = patches.functionAddress("dates")
  if chickenSite == nil or dates == nil or not memory.bindTrailType()
      or (chickenSite + 10 + core.readInteger(chickenSite + 6)) & 0xFFFFFFFF ~= dates then
    return false
  end
  local trails = core.readInteger(chickenSite + 1)
  local call = core.exposeCode(dates, 2, 1)
  recomputeDates = function(trail) call(trails, patches.TRAIL_INDEX[trail] + 1) end
  core.detourCode(function(registers)
    onChicken()
    return registers
  end, chickenSite, 5)
  chickenHooked = true
  return true
end

---The operands of the config writer's pushes of the furthest row, the selected row and the months
---taken of `state`'s trail, or nil when one doesn't push the address the trail uses.
local function configRows(state)
  local operands = {}
  for field, offset in pairs(CONFIG_ROWS[state.trail]) do
    local count = field == "months" and patches.CAPACITY[state.trail] or 1
    local site = patches.siteAddress({ fn = "configrows", offset = offset,
      bytes = string.format("56 6A %02X 6A 04 68 ? ? ? ? E8", count) }, "the game's own trail progress")
    if site == nil or core.readInteger(site + 6) ~= state[field] then return nil end
    operands[field] = site + 6
  end
  return operands
end

---Keeps the furthest row and the months taken of `trail` in the user data file `path` instead of
---the game's own progress; the game's dates of the trail follow them. The game's config saves the
---game's own rows, as loaded at startup. `start`: the trail's start date in months; `chicken`: the
---months a chicken skip adds.
function progress.install(trail, path, count, start, chicken)
  local state = winStore(trail, "the trail's own progress file")
  local months = patches.monthsTaken(trail)
  if state == nil or months == nil or not hookChicken() then return false end
  state.months = months
  local config = configRows(state)
  if config == nil or not hookWins(state, "the trail's own progress file") then return false end
  state.count = count
  state.path = path
  local monthsSize = patches.CAPACITY[trail] * 4
  local own = core.allocate(8 + monthsSize, true)

  hooks.registerHookCallback("afterInit", function()
    core.writeInteger(own, core.readInteger(state.furthest))
    core.writeInteger(own + 4, core.readInteger(state.selected))
    core.copyMemory(own + 8, months, monthsSize)
    core.writeCodeInteger(config.furthest, own)
    core.writeCodeInteger(config.selected, own + 4)
    core.writeCodeInteger(config.months, own + 8)
    local value, taken = readProgress(state.path, count)
    core.writeInteger(state.furthest, value)
    core.writeInteger(state.selected, math.min(value, count - 1))
    -- months taken that are a date hold the date at the win: the months from the row's date, or 0
    -- months when that is no count
    local date, repaired = start, false
    for row = 0, patches.CAPACITY[trail] - 1 do
      local rowMonths = taken[row + 1] or -1
      if rowMonths >= patches.DATE_MONTHS then
        local played = rowMonths - date
        rowMonths, repaired = (played >= 0 and played < patches.DATE_MONTHS) and played or 0, true
      end
      core.writeInteger(months + row * 4, rowMonths)
      date = date + (rowMonths == -1200 and chicken or math.max(rowMonths, 0))
    end
    recomputeDates(trail)
    if repaired then
      saveProgress(state, value)
    end
  end)
end

---Records the outcomes of `trail`'s won mission at each of its wins (outcomes.record). False when
---the game code for it is not found.
function progress.installOutcomes(trail)
  local state = winStore(trail, "trail memory")
  if state == nil or not hookWins(state, "trail memory") then return false end
  state.outcomes = true
end

---For a route of side missions or parallel paths the furthest row becomes its frontier, and a
---selected row that can't be played its suggestion. Otherwise the game's furthest row leads, and a
---selected row past it becomes that row.
local function follow(state)
  local r = state.route
  local selected = core.readInteger(state.selected)
  if not r.graph then
    local furthest = math.min(core.readInteger(state.furthest), r.count - 1)
    if selected < 0 or selected > furthest then
      core.writeInteger(state.selected, furthest)
    end
    return
  end
  core.writeInteger(state.furthest, r:frontier())
  if selected < 0 or selected >= r.count or not r:isOpen(selected) then
    core.writeInteger(state.selected, r:suggest())
  end
end

---Makes the win of each end node of the route of `trail` (installRoute) end the trail; the game
---ends it only at the last row. False when the game code for it is not found.
function progress.installEndings(trail)
  local state = stores[trail]
  local endAt = state ~= nil and patches.bindTrailEnd(trail)
  if not endAt then return false end
  state.endAt = endAt
end

---Without door pictures the route `r` of `trail` (nil for none) can't show side missions and
---parallel paths: a route that has them plays its rows in order from now on.
function progress.withoutPictures(trail, r)
  if r == nil or not r.graph then
    return
  end
  log(WARNING, string.format("%s: side missions and parallel paths need door pictures "
    .. "(mission_icons); the trail plays its missions in their order", trail))
  r:playLinear()
  local state = stores[trail]
  if state ~= nil and state.route == r then
    -- the game's rows from before the route's frontier replaced them
    core.writeInteger(state.furthest, state.gameRows.furthest)
    core.writeInteger(state.selected, state.gameRows.selected)
    follow(state)
  end
end

---Plays `trail` by the route `r` (route.lua): every win and chicken skip passes its node; for a
---route of side missions or parallel paths the furthest row is the route's frontier and the next
---playable main mission is selected. Each node's win is kept with the players alive then, and its
---reward of chickens is given at its first win. False when a game site is not found.
function progress.installRoute(trail, r)
  local selectSite = SELECT_STORES[trail]
  local selected = memory.TRAIL_PROGRESS_ADDRESSES[trail]
  local select = patches.siteAddress(selectSite, "side missions")
  if selected == nil or select == nil or not hookChicken() or core.readInteger(select + 2) ~= selected then
    return false
  end
  local state = winStore(trail, "side missions")
  if state == nil or not hookWins(state, "trail results") then return false end
  core.detourCode(function(registers)
    if r.graph then
      registers[selectSite.register] = r:suggest()
    end
    return registers
  end, select, 6)
  -- the trail's wins and chickens come after afterInit, when the game has loaded its progress
  hooks.registerHookCallback("afterInit", function()
    r:readFiles()
    if state.path ~= nil then
      -- a won mission's chicken skip mark becomes 0 months, as for a row kept without its months
      local repaired = false
      for row = 0, r.count - 1 do
        local address = state.months + row * 4
        if r.results[r.rows[row].id] ~= nil and core.readInteger(address) == -1200 then
          core.writeInteger(address, 0)
          repaired = true
        end
      end
      if repaired then
        recomputeDates(trail)
        saveProgress(state, math.min(core.readInteger(state.furthest), state.count))
      end
    end
    state.route = r
    r:seed(core.readInteger(state.furthest))
    state.gameRows = { furthest = core.readInteger(state.furthest), selected = core.readInteger(state.selected) }
    follow(state)
  end)
  return true
end

return progress
