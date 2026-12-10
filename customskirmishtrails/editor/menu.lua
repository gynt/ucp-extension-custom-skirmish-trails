-- The trail editor's menus, in ui's LuaJIT state: Edit on the trail screen, and the editor itself, a
-- modal with the trail's missions on the left, the mission's groups, of which Pillage is the one
-- edited here (Scenario Events' pillage panel), and Check, Save draft, Export and Close. Closing with
-- unsaved changes asks first, also on Esc and a right-click. The files are read and written by the
-- module (customskirmishtrails/editor.lua).

local C = api.ui.Controls
local manager = remote.interface.manager
local TRAILS = remote.interface.modules["custom-skirmish-trails"]
local pillagePanel = require("ucp/modules/scenario-events/editor/pillage")

local texts = remote.interface.modules.ui:texts("custom-skirmish-trails", "editor.")
local TRAIL_SCREEN = 57
local WIDTH, HEIGHT = 1000, 720
local LEFT, LIST_WIDTH = 20, 240
local MAIN = LEFT + LIST_WIDTH + 20
local MAIN_WIDTH = 714
local ROW, LINE = 28, 18
-- The Edit button on the trail screen, counted from the trail view's origin: at the top right, under
-- the date. Every trail type draws the date's month ending at (690, 16) and its year and era after
-- it, unless the trail's layout moves the date. Where a trail's own background shows around the view,
-- the trail screen's layout (screen.lua) moves Edit to its top right.
local EDIT = { x = 690, y = 48, width = 100, height = 28 }
local GROUPS = { "basics", "players", "start", "texts", "rules", "events", "pillage", "advanced" }

local menuID = manager.getAvailableMenuID(2150)
local modalID = manager.getAvailableModalMenuID(2150)

local view, current = nil, 1
local group = C:createGroup()

local title = group:add(C:createLabel({ text = texts.title }), { x = LEFT, y = 14, width = 500, height = LINE })
local draft = group:add(C:createLabel({ text = "", dim = true }), { x = 700, y = 14, width = WIDTH - 720, height = LINE })
group:add(C:createLabel({ text = texts.missions, dim = true }), { x = LEFT, y = 44, width = LIST_WIDTH, height = LINE })

local panel
local list = group:add(C:createList({ rows = {}, rowHeight = 22, onSelect = function(index)
  current = index
  panel:set(view.missions[index].pillage)
end }), { x = LEFT, y = 64, width = LIST_WIDTH, height = 550 })
group:add(C:createLabel({ text = texts.legend, dim = true }), { x = LEFT, y = 620, width = LIST_WIDTH, height = LINE })

-- The mission's groups under their captions; only Pillage is edited here.
local groupOptions = {}
for i, key in ipairs(GROUPS) do
  groupOptions[i] = { text = texts["group_" .. key], value = key, disabled = key ~= "pillage",
    info = key ~= "pillage" and texts.group_inactive or nil }
end
local groups = C:createChoice({ value = "pillage", options = groupOptions })
group:addRow(groups.options, { x = MAIN, y = 58, width = MAIN_WIDTH, height = ROW },
  { captions = { [1] = texts.caption_mission, [5] = texts.caption_play } })

local info = C:createInfoLine({ text = "" })

local function draftText(state)
  return texts["draft_" .. state] or ""
end

local function setRow(index, row)
  if row == nil then return end
  view.missions[index].text, view.missions[index].summary = row.text, row.summary
  list.rows[index] = { text = row.text, summary = row.summary }
end

panel = pillagePanel.create({ group = group, x = MAIN, y = 94, width = MAIN_WIDTH, height = 556,
  onChange = function(rule)
    if view == nil or view.missions[current] == nil then return end
    local result = TRAILS:editorSetPillage(current, rule)
    view.missions[current].pillage = rule
    setRow(current, result.row)
    draft.text = draftText(result.state or "unsaved")
  end })

group:add(info, { x = LEFT, y = 652, width = WIDTH - 2 * LEFT, height = 36 })

local check
local function problemText(p)
  local key = p.where == "pillage.structures" and (p.problem:match("^'(.-)'") and "problem_structures_unknown"
    or "problem_structures_empty") or p.where == "pillage.players" and "problem_players"
    or p.where == "pillage.percent" and "problem_percent" or "problem_other"
  if key == "problem_structures_unknown" then return string.format(texts[key], p.text, p.problem:match("^'(.-)'")) end
  if key == "problem_structures_empty" or key == "problem_percent" then return string.format(texts[key], p.text) end
  return string.format(texts[key], p.text, p.problem)
end

local function runCheck()
  local result = TRAILS:editorCheck()
  for index, row in ipairs(result.rows or {}) do setRow(index, row) end
  check.text = result.count > 0 and string.format(texts.check_count, result.count) or texts.check
  if result.count > 0 then
    local first = result.problems[1]
    info.text = problemText(first)
    current, list.selected = first.mission, first.mission
    list:scrollTo(first.mission)
    panel:set(view.missions[first.mission].pillage)
  else
    info.text = texts.check_clean
  end
  return result
end


check = group:add(C:createButton({ text = texts.check, info = texts.check_info, onClick = function()
  if view ~= nil then runCheck() end
end }), { x = LEFT, y = 690, width = 150, height = 26 })
group:add(C:createButton({ text = texts.save_draft, info = texts.save_draft_info, onClick = function()
  if view == nil then return end
  local saved = TRAILS:editorSaveDraft()
  info.text = saved.ok and string.format(texts.saved, saved.result)
    or string.format(texts.write_failed, tostring(saved.result))
  if saved.ok then
    draft.text = draftText("saved")
    for index, mission in ipairs(view.missions) do list.rows[index] = { text = mission.text, summary = mission.summary } end
  end
end }), { x = LEFT + 160, y = 690, width = 170, height = 26 })
group:add(C:createButton({ text = texts.export, info = texts.export_info, onClick = function()
  if view == nil then return end
  local exported = TRAILS:editorExport()
  if exported.ok then
    info.text = string.format(texts.exported, exported.result)
  elseif type(exported.result) == "number" then
    runCheck()
    info.text = string.format(texts.export_blocked, exported.result)
  else
    info.text = string.format(texts.write_failed, tostring(exported.result))
  end
end }), { x = LEFT + 340, y = 690, width = 150, height = 26 })
local requestClose
group:add(C:createButton({ text = texts.close, onClick = function() requestClose() end }),
  { x = WIDTH - LEFT - 150, y = 690, width = 150, height = 26 })

local items = group:menuItems()
local menu = api.ui.Menu:createMenu({ menuID = menuID, menuItemsCount = #items })
for _, item in ipairs(items) do menu:addMenuItem(item) end
local editor = api.ui.ModalMenu:createModalMenu({ modalMenuID = modalID, menu = menu, width = WIDTH,
  height = HEIGHT, x = -1, y = -1, borderStyle = api.ui.ModalMenu.SOLID,
  onCancel = function() requestClose() end })
local dialog = api.ui.Dialog:create({ width = 720 })

local function close()
  TRAILS:editorClose()
  view = nil
  editor:close()
end

local closeButtons = {
  { text = texts.save_draft, onClick = function()
    local saved = TRAILS:editorSaveDraft()
    if saved.ok then
      close()
    else
      info.text = string.format(texts.write_failed, tostring(saved.result))
    end
  end },
  { text = texts.close_discard, onClick = close },
  { text = texts.close_back, onClick = function() end, cancel = true },
}

-- Close, Esc and a right-click: with unsaved changes, the dialog asks over the editor.
function requestClose()
  panel.share:blur(true)
  if not TRAILS:editorDirty() then return close() end
  dialog:show(texts.close_unsaved, closeButtons)
end

-- Opens the editor on the trail the trail screen shows.
local function open()
  local result = TRAILS:editorOpen()
  local opened, reason, file = result.view, result.reason, result.file
  view, current = opened, 1
  check.text = texts.check
  local rows = {}
  if opened ~= nil then
    title.text = opened.title ~= "" and (texts.title .. ": " .. opened.title) or texts.title
    draft.text = draftText(opened.draft)
    for index, mission in ipairs(opened.missions) do rows[index] = { text = mission.text, summary = mission.summary } end
    info.text = ""
  else
    title.text, draft.text = texts.title, ""
    info.text = string.format(texts[reason] or "%s", tostring(file))
  end
  list.rows, list.selected, list.first = rows, opened and #rows > 0 and 1 or nil, 0
  panel:set(opened and opened.missions[1] and opened.missions[1].pillage or nil)
  editor:show()
end

-- Edit, put ahead of the trail screen's own menu items so that it takes its clicks first, behind the
-- game's stop item (type 9): while a modal menu is shown, the game handles none of the screen's
-- items after it, so they are neither drawn nor clicked under the editor.
local trailScreen = TRAILS:editorMenu()
if trailScreen == nil then error("the trail screen's menu is not found") end
local trailMenu = api.ui.Menu:fromPointer(trailScreen, TRAIL_SCREEN)
local editGroup = C:createGroup()
editGroup:add(C:createButton({ text = texts.edit, onClick = function()
  local ok, err = pcall(open)
  if not ok then log(ERROR, "The trail editor failed to open: " .. tostring(err)) end
end }), EDIT)
local editItems = editGroup:menuItems()
table.insert(editItems, 1, { menuItemType = 9 })
for index, item in ipairs(editItems) do trailMenu:insertMenuItem(index - 1, item) end
registerObject(trailMenu)

log(INFO, string.format("Trail editor: modal %d", modalID))
