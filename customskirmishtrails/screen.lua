-- The layout of each trail's screen, set when the trail screen opens: where its doors take clicks,
-- where its title, date, "trail finished" line and buttons are, and, on a screen smaller than the
-- trail's 1024 x 768 background, the trail's 800 x 600 picture of it with everything scaled to it.
-- What a trail doesn't set stays where the game has it.

local markers = require("customskirmishtrails.markers")
local memory = require("customskirmishtrails.memory")
local menutext = require("customskirmishtrails.menutext")
local patches = require("customskirmishtrails.patches")
local visuals = require("customskirmishtrails.visuals")

local screen = {}

-- A menu view keeps its prepare function at +0xC; the trail screen's prepare is "open".
local VIEW_PREPARE_OFFSET = 0xC

-- A screen smaller than the background shows the trail's picture of 800 x 600, the background
-- scaled by 800 / 1024 = 600 / 768.
local SCALE = 0.78125
local OFFSET = { x = -patches.AREA.left, y = -patches.AREA.top }
-- the trail screen's buttons and the size of their pictures
local BUTTONS = { chicken = { 185, 185 }, back = { 180, 180 }, next = { 180, 180 }, skirmishMasters = { 96, 88 } }

-- trailName -> { label, positions, halves, layout, small, positionTable, boxes, shifts }
local trails = {}
local native = nil

local function scaled(point)
  return { x = math.floor((point.x + OFFSET.x) * SCALE + 0.5), y = math.floor((point.y + OFFSET.y) * SCALE + 0.5) }
end

local function placeChickenHover(trailName, point, origin)
  local anchor, chicken = patches.CHICKEN_HOVER_ANCHOR, native.menu.chicken
  local texts = modules.textResourceModifier
  local skip = menutext.measure(native.chickenText, texts:GetText(0x100, 0) or "", 0x12)
  local noSkips = menutext.measure(native.chickenText, texts:GetText(0x100, 1) or "", 0x12)
  local half = math.min(400 + origin.x, math.max(skip, noSkips) // 2 + 1)
  local x = math.max(half - origin.x, math.min(point.x + anchor.x - chicken.x, 800 + origin.x - half))
  -- Keep the game's clearance under this font on an 800 x 600 screen.
  local y = math.min(point.y + anchor.y - chicken.y, anchor.y + origin.y)
  local shifts = native.chickenHover + 8 * patches.TRAIL_INDEX[trailName]
  core.writeInteger(shifts, x - anchor.x)
  core.writeInteger(shifts + 4, y - anchor.y)
end

---Lays out `trail` (an entry of trails) on a screen whose trail view sits at `origin`; true when it
---shows the small picture.
local function apply(trailName, trail, origin)
  local small = trail.small and (origin.x < OFFSET.x or origin.y < OFFSET.y)
    and markers.hasSmallPictures(trailName) and visuals.hasSmallBackground(trailName)
  ---`point` as the trail screen shows it, or `default` where it would leave the screen; with the
  ---`size` of a picture placed at `point`, scaled to the small picture and kept inside the view.
  local function place(point, default, size)
    if point == nil then return default end
    local width, height = table.unpack(size or { 0, 0 })
    if small then
      point = point.small or scaled(point)
      return { x = math.max(0, math.min(point.x, 800 - width)), y = math.max(0, math.min(point.y, 600 - height)) }
    end
    local onScreen = point.x >= -origin.x and point.y >= -origin.y
      and point.x + width <= 800 + origin.x and point.y + height <= 600 + origin.y
    return onScreen and point or default
  end

  local map = native.menu.map
  local left, top, right, bottom = map.x, map.y, map.x + map.width, map.y + map.height
  local halves = {}
  if trail.positions ~= nil then
    for index, position in ipairs(trail.positions) do
      local half = trail.halves[index]
      if trail.small then
        position = small and scaled(position) or position
        half = small and math.ceil(half * SCALE) or half
        core.writeInteger(trail.positionTable + (index - 1) * 8, position.x)
        core.writeInteger(trail.positionTable + (index - 1) * 8 + 4, position.y)
      end
      halves[index] = half
      left, top = math.min(left, position.x - half), math.min(top, position.y - half)
      right, bottom = math.max(right, position.x + half + 1), math.max(bottom, position.y + half + 1)
    end
    -- the clicks reach the missions from the menu item that covers their boxes, on the background
    left, top = math.max(left, patches.AREA.left), math.max(top, patches.AREA.top)
    right, bottom = math.min(right, patches.AREA.right), math.min(bottom, patches.AREA.bottom)
    for index, half in ipairs(halves) do
      patches.setClickBox(trail.boxes, trailName, index - 1, half, left, top)
    end
    markers.setGeometry(trailName, small, halves)
  end
  patches.placeMenuItem(map, left, top, right - left, bottom - top)

  local layout = trail.layout
  for name, size in pairs(BUTTONS) do
    local item = native.menu[name]
    local point = place(layout[name], item, size)
    patches.placeMenuItem(item, point.x, point.y)
    if name == "chicken" and layout.chicken ~= nil and native.chickenHover ~= nil then
      placeChickenHover(trailName, point, origin)
    end
  end
  if trail.shifts ~= nil then
    local title = place(layout.title, patches.TITLE_ANCHOR)
    local date = place(layout.date, patches.DATE_ANCHOR)
    local year = place(layout.year, { x = title.x - patches.TITLE_ANCHOR.x + patches.YEAR_ANCHOR.x,
      y = title.y - patches.TITLE_ANCHOR.y + patches.YEAR_ANCHOR.y })
    core.writeInteger(trail.shifts, title.x - patches.TITLE_ANCHOR.x)
    core.writeInteger(trail.shifts + 4, title.y - patches.TITLE_ANCHOR.y)
    core.writeInteger(trail.shifts + 8, date.x - patches.DATE_ANCHOR.x)
    core.writeInteger(trail.shifts + 12, date.y - patches.DATE_ANCHOR.y)
    core.writeInteger(trail.shifts + 16, year.x - patches.YEAR_ANCHOR.x)
    core.writeInteger(trail.shifts + 20, year.y - patches.YEAR_ANCHOR.y)
  end
  if native.finished ~= nil then
    local finished = place(layout.finished, patches.FINISHED_ANCHOR)
    local places = native.finished + 8 * patches.TRAIL_INDEX[trailName]
    core.writeInteger(places, finished.x)
    core.writeInteger(places + 4, finished.y)
  end
  return small
end

---Puts the menu items shared by all trails back where the game has them.
local function applyGame()
  for name in pairs(BUTTONS) do
    local item = native.menu[name]
    patches.placeMenuItem(item, item.x, item.y)
  end
  local map = native.menu.map
  patches.placeMenuItem(map, map.x, map.y, map.width, map.height)
end

-- Follows the trail screen's menu items to a new array once menu items are inserted ahead of them,
-- and finds the editor's Edit button there, keeping the place the editor gave it.
local function followMenu()
  local array = native.struct and core.readInteger(native.struct)
  if array ~= nil and array ~= native.array and patches.moveTrailMenu(native.menu, array) then
    native.array = array
  end
  native.edit = patches.editButton(native.array)
  if native.edit ~= nil and native.editAt == nil then
    native.editAt = { x = core.readInteger(native.edit.address + 4), y = core.readInteger(native.edit.address + 8) }
  end
end

-- Edit sits at the top right of the trail's picture: the view's, or that of the part of the trail's
-- own 1024 x 768 background the screen shows.
local function placeEdit(trailName, small, origin)
  if native.edit == nil then return end
  local at = native.editAt
  if trailName ~= nil and not small and visuals.hasBackground(trailName) then
    patches.placeMenuItem(native.edit, at.x + math.min(patches.AREA.right, 800 + origin.x) - 800,
      at.y + math.max(patches.AREA.top, -origin.y))
  else
    patches.placeMenuItem(native.edit, at.x, at.y)
  end
end

local function onOpen(trailName)
  followMenu()
  local trail = trailName and trails[trailName]
  local origin = { x = core.readInteger(native.origin.x), y = core.readInteger(native.origin.y) }
  local small = false
  if trail ~= nil then
    small = apply(trailName, trail, origin)
  elseif trailName ~= nil and next(trails) ~= nil then
    applyGame()
  end
  placeEdit(trailName, small, origin)
  visuals.showTrailScreen(trailName, small)
end

---Lays out the trail screens of `layouts` (trailName -> { label, positions, halves, layout, small }:
---the trail's type, positions and click half-sizes of its doors (nil for the game's), its
---trail_visuals positions and whether it has its pictures for small screens) whenever the screen
---opens. Call while extensions are enabled.
function screen.install(layouts)
  if next(layouts) == nil and not visuals.hasScreenPictures() then return end
  local open = patches.functionAddress("open")
  if open == nil or not memory.bindTrailType() then return false end
  native = { origin = patches.viewOrigin(), menu = patches.trailMenu(), struct = patches.trailMenuStruct() }
  if native.origin == nil or native.menu == nil then return false end
  native.array = native.menu.map.address - patches.TRAIL_MENU_MAP_OFFSET
  if not patches.onViewOpen(function(view)
    local opening = core.readInteger(view + VIEW_PREPARE_OFFSET) == open
    onOpen(opening and memory.TRAIL_TYPES[core.readInteger(memory.CURRENT_TRAIL_TYPE)] or nil)
  end, "the trail screen") then
    return false
  end

  local moveFinished, moveChicken
  for trailName, trail in pairs(layouts) do
    if trail.positions ~= nil and not patches.apply(trail.label .. " trail door click area", function()
      trail.positionTable, trail.boxes = patches.positionTable(trailName), patches.ownClickBoxes(trailName)
      return trail.positionTable ~= nil and trail.boxes ~= nil
    end) then
      trail.positions, trail.small = nil, false
    end
    if trail.layout.title ~= nil or trail.layout.date ~= nil or trail.layout.year ~= nil then
      local yearPlaced
      patches.apply(trail.label .. " trail title and date layout", function()
        trail.shifts, yearPlaced = patches.shiftTrailTexts(trailName, native.origin)
        return trail.shifts ~= nil
      end)
      if trail.shifts ~= nil and trail.layout.year ~= nil then
        patches.apply(trail.label .. " trail year line layout", function() return yearPlaced end)
      end
    end
    moveFinished = moveFinished or trail.layout.finished ~= nil
    moveChicken = moveChicken or trail.layout.chicken ~= nil
    trails[trailName] = trail
  end
  if moveFinished then
    patches.apply("Trail finished line layout", function()
      native.finished = patches.placeFinishedLine(memory.CURRENT_TRAIL_TYPE)
      return native.finished ~= nil
    end)
  end
  if moveChicken then
    patches.apply("Trail chicken hover text layout", function()
      if modules.textResourceModifier.GetText == nil or not menutext.bindMeasure() then return false end
      native.chickenHover, native.chickenText = patches.shiftChickenHover(memory.CURRENT_TRAIL_TYPE)
      return native.chickenHover ~= nil
    end)
  end

  if visuals.hasAnimation() then
    patches.apply("Trail chicken animation", markers.onFrame, visuals.tick)
  end
end

return screen
