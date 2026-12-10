-- The trail editor's files: the mission files of a trail's route, read and written with the editor's
-- own strict JSON codec, so that every object, array and null of a file comes back as it was. Edits
-- replace only the paths they change. Drafts and exports go to the user data folder:
-- drafts/<trail>/ keeps the edited mission files, exports/<trail>-edited/ a plugin folder with the
-- trail settings file and all its mission files. Checks use Scenario Events' checkRules.

local settingsModule = require("customskirmishtrails.settings")
local storage = require("customskirmishtrails.storage")

local editor = {}

local codec = json:new({ strictTypes = true })
local SENTINEL = {} -- a JSON null of a file
local PLAY_FIELDS = { "win", "lose", "map_events", "events", "pillage" }

-- trailName -> { settings, keys, files, labels } of the trails with a route of mission files
local trails = {}
local session = nil

-- Nulls -------------------------------------------------------------------------------------

-- `text` with each null outside strings replaced by the quoted `token`.
local function replaceNulls(text, token)
  local out, i, n, inString = {}, 1, #text, false
  while i <= n do
    local c = text:sub(i, i)
    if inString then
      out[#out + 1] = c
      if c == "\\" then
        out[#out + 1] = text:sub(i + 1, i + 1)
        i = i + 1
      elseif c == '"' then
        inString = false
      end
      i = i + 1
    elseif c == '"' then
      inString, out[#out + 1], i = true, c, i + 1
    elseif text:sub(i, i + 3) == "null" then
      out[#out + 1], i = '"' .. token .. '"', i + 4
    else
      out[#out + 1], i = c, i + 1
    end
  end
  return table.concat(out)
end

local function strings(value, set)
  if type(value) == "string" then
    set[value] = true
  elseif type(value) == "table" then
    for k, v in pairs(value) do
      strings(k, set)
      strings(v, set)
    end
  end
  return set
end

local function markNulls(value, token)
  if type(value) ~= "table" then return value end
  for k, v in pairs(value) do
    if v == token then value[k] = SENTINEL else markNulls(v, token) end
  end
  return value
end

---The tree of JSON `text`, each null as the editor's null marker.
local function decode(text)
  local used = strings(codec:decode(text), {})
  local token, n = "EDITOR_NULL", 0
  while used[token] do
    n = n + 1
    token = "EDITOR_NULL_" .. n
  end
  return markNulls(codec:decode(replaceNulls(text, token)), token)
end

local function encode(tree)
  return codec:encode(tree, nil, { null = SENTINEL })
end

---A copy of `value` with each null marker left out, as the game reads a null.
local function plain(value)
  if value == SENTINEL then return nil end
  if type(value) ~= "table" then return value end
  local copy = {}
  for k, v in pairs(value) do copy[k] = plain(v) end
  return copy
end

-- Paths ---------------------------------------------------------------------------------------

local function isAbsolute(path)
  return path:match("^%a:[/\\]") or path:match("^[/\\]") or path:lower():match("^ucp[/\\]")
end

local function draftName(file)
  return string.format("drafts/%s/%s", session.name, file)
end

-- Session --------------------------------------------------------------------------------------

---Records the trails whose missions the editor can open: `settings` of a trail source with a route
---of mission files (settings.routeFiles).
function editor.register(trailName, settings)
  local route = settings.routeFiles
  if route == nil then return end
  local labels = {}
  for row = 0, route.count - 1 do labels[row + 1] = route.rows[row] and route.rows[row].label end
  trails[trailName] = { settings = settings, keys = route.keys, files = route.files, labels = labels }
end

local function pillageSummary(mission)
  local pillage = mission.tree.pillage
  if type(pillage) ~= "table" then return "" end
  local percent = math.tointeger(pillage.percent)
  return string.format("%d %%", percent or 50)
end

local function row(mission)
  local marks = (mission.problem and "! " or "") .. (mission.edited and "* " or "")
  return { text = mission.text, summary = marks .. pillageSummary(mission) }
end

local function view()
  local missions = {}
  for index, mission in ipairs(session.missions) do
    missions[index] = row(mission)
    missions[index].pillage = plain(mission.tree.pillage)
  end
  return { title = session.title, draft = session.dirty and "unsaved" or session.draft and "saved" or "none",
    missions = missions }
end

---Opens the trail `trailName` in the editor, its saved draft where there is one. The view: { title,
---draft ("none", "saved" or "unsaved"), missions = { { text, summary, pillage } } }, or nil and the
---reason.
function editor.open(trailName)
  local trail = trailName and trails[trailName]
  if trail == nil then return nil, "no_route" end
  local settings = trail.settings
  local directory = settingsModule.directoryOf(settings.path)
  session = { trail = trail, directory = directory, name = settings.fileName, title = settings.title or "",
    missions = {}, draft = false, dirty = false }
  for index, file in ipairs(trail.files) do
    local draft = storage.read(draftName(file))
    local text = draft or settingsModule.readText(settingsModule.resolveRelative(directory, file))
    if text == nil then
      session = nil
      return nil, "unreadable", file
    end
    local ok, tree = pcall(decode, text)
    if not ok then
      session = nil
      return nil, "unreadable", file
    end
    session.draft = session.draft or draft ~= nil
    session.missions[index] = { file = file, key = trail.keys[index], source = text, tree = tree,
      edited = draft ~= nil, text = trail.labels[index] or (type(tree.mission_name) == "string"
        and tree.mission_name ~= "" and tree.mission_name) or trail.keys[index] }
  end
  return view()
end

local function integer(value)
  return type(value) == "number" and math.tointeger(value) or value
end

-- A selector of the picker as a JSON value: a text, { team }, or a list of these.
local function selector(value)
  if type(value) ~= "table" then return value end
  if value.team ~= nil then return codec:newObject({ team = integer(value.team) }) end
  local list = codec:newArray({})
  for i, part in ipairs(value) do list[i] = selector(part) end
  return list
end

local function same(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do
    if not same(v, b[k]) then return false end
  end
  for k in pairs(b) do
    if a[k] == nil then return false end
  end
  return true
end

local function setFormat(tree)
  for _, field in ipairs(PLAY_FIELDS) do
    if tree[field] ~= nil then
      tree.format = 2
      return
    end
  end
end

---Sets the pillage rule of mission `index` (`rule` from the editor's pillage panel, nil for none),
---changing only the fields that differ. Returns the mission's outline row and the draft state.
function editor.setPillage(index, rule)
  local mission = session and session.missions[index]
  if mission == nil then return nil end
  local tree = mission.tree
  if rule == nil then
    tree.pillage = nil
  else
    local pillage = tree.pillage
    if type(pillage) ~= "table" then
      pillage = codec:newObject({})
      tree.pillage = pillage
    end
    local percent = integer(rule.percent)
    if integer(pillage.percent) ~= percent and not (pillage.percent == nil and percent == 50) then
      pillage.percent = percent
    end
    local structures = {}
    for i, name in ipairs(rule.structures or {}) do structures[i] = name end
    if not same(plain(pillage.structures), structures) then
      pillage.structures = codec:newArray(structures)
    end
    if rule.players == nil then
      pillage.players = nil
    elseif not same(plain(pillage.players), rule.players) then
      pillage.players = selector(rule.players)
    end
  end
  setFormat(tree)
  mission.edited, mission.problem, session.dirty = true, nil, true
  return row(mission), "unsaved"
end

-- The problems of mission `mission`'s rules: { where, problem } from Scenario Events.
local function problemsOf(mission)
  if mission.tree.pillage == nil then return {} end
  return modules["scenario-events"]:checkRules({ pillage = plain(mission.tree.pillage) })
end

---Checks every mission: { count, problems = { { mission, where, problem } } }, and marks the missions
---with a problem in their outline rows.
function editor.check()
  local result = { count = 0, problems = {}, rows = {} }
  if session == nil then return result end
  for index, mission in ipairs(session.missions) do
    local problems = problemsOf(mission)
    mission.problem = #problems > 0 or nil
    for _, p in ipairs(problems) do
      result.count = result.count + 1
      result.problems[result.count] = { mission = index, text = mission.text, where = p.where, problem = p.problem }
    end
    result.rows[index] = row(mission)
  end
  return result
end

---Writes the edited mission files to the draft folder. True and the folder, or false and the reason.
function editor.saveDraft()
  if session == nil then return false, "" end
  for _, mission in ipairs(session.missions) do
    if mission.edited then
      local ok, err = storage.write(draftName(mission.file), encode(mission.tree))
      if not ok then return false, err end
    end
  end
  session.draft, session.dirty = true, false
  return true, storage.path(string.format("drafts/%s/", session.name))
end

-- The trail settings file of the export: its paths outside the export point to the trail's own
-- files.
local function exportedSettings(text)
  local tree = decode(text)
  local directory = session.directory
  local function absolute(value)
    if type(value) == "string" and value ~= "" and not isAbsolute(value) then
      return settingsModule.resolveRelative(directory, value)
    end
    return value
  end
  local files = tree.trail_text_files
  if type(files) == "string" then
    tree.trail_text_files = absolute(files)
  elseif type(files) == "table" then
    for language, file in pairs(files) do files[language] = absolute(file) end
  end
  for key, value in pairs(type(tree.trail_visuals) == "table" and tree.trail_visuals or {}) do
    if type(value) == "string" then
      tree.trail_visuals[key] = absolute(value)
    elseif type(value) == "table" and value.x == nil then
      for i, entry in ipairs(value) do value[i] = absolute(entry) end
    end
  end
  return encode(tree)
end

local DEFINITION = [[
name: %s
display-name: "%s"
author: Custom Skirmish Trails
version: 1.0.0
type: plugin
dependencies:
  custom-skirmish-trails: ^1.7.0
]]

---Writes the plugin folder of the trail when every mission passes the check. True and the folder,
---or false and the number of problems (or the reason a file can't be written).
function editor.export()
  if session == nil then return false, "" end
  local result = editor.check()
  if result.count > 0 then return false, result.count end
  local settings = session.trail.settings
  local folder = string.format("exports/%s-edited/", session.name)
  local text = settingsModule.readText(settings.path)
  if text == nil then return false, settings.path end
  local writes = {
    { "definition.yml", DEFINITION:format(session.name .. "-edited", (session.title:gsub('"', "'")) .. " (edited)") },
    { settings.path:match("([^/\\]+)$"), exportedSettings(text) },
  }
  for _, mission in ipairs(session.missions) do
    writes[#writes + 1] = { mission.file, mission.edited and encode(mission.tree) or mission.source }
  end
  for _, entry in ipairs(writes) do
    local ok, err = storage.write(folder .. entry[1], entry[2])
    if not ok then return false, err end
  end
  return true, storage.path(folder)
end

function editor.close()
  session = nil
end

---Whether the open trail has changes since its draft was saved.
function editor.dirty()
  return session ~= nil and session.dirty
end

return editor
