-- end_screen of a route's end node: its own end of the trail (the game's menu 0x3E). The screen
-- copies five lines of text 0xFD as it opens and opens its pictures, the lords' videos and their
-- speech by file name. The win of an end with an end_screen sets them up for the end of the trail
-- that follows; they show while it is open, and the game's own are back once another view opens.
-- What an end_screen doesn't give stays the game's.

local memory = require("customskirmishtrails.memory")
local patches = require("customskirmishtrails.patches")
local settingsModule = require("customskirmishtrails.settings")
local texts = require("customskirmishtrails.texts")
local tgx = require("customskirmishtrails.tgx")

local endscreen = {}

local END_VIEW = 0x3E
local LORDS = 8
-- the screen copies a line of at most 1023 bytes
local LINE_SIZE = 0x400

-- The files the screen opens, the game's names: per lord (Rat, Snake, Pig, Wolf, Saladin, Sultan,
-- Richard, Caliph) its frame, video and speech. The jester's one video plays in every frame.
local BACKGROUND, JESTER, JESTER_VIDEO = "sktrail_win.tgx", "jesterlast.tgx", "action_jester.bik"
local VIDEOS = { "rt_vict1.bik", "sn_vict2.bik", "pg_taunt2.bik", "wf_anger1.bik", "saladin_angry.bik",
  "sultan_natural.bik", "richard_taunting.bik", "bad_arab_taunt.bik" }
local SPEECH = { "rt_anger_04.wav", "sn_add_player.wav", "pg_add_player.wav", "wf_anger_04.wav",
  "sa_extra_01.wav", "su_congrats_01.wav", "ri_congrats_01.wav", "ca_add_player_01.wav" }

-- the list fields of an end_screen: their size and the game's file of each entry (none for text)
local LISTS = {
  text = { size = patches.END_TEXT_LINES },
  frames = { size = LORDS, name = function(lord) return string.format("endframe%d.tgx", lord) end },
  videos = { size = LORDS, name = function(lord) return VIDEOS[lord] end },
  speech = { size = LORDS, name = function(lord) return SPEECH[lord] end },
}
local FILES = { background = BACKGROUND, jester = JESTER, jester_video = JESTER_VIDEO }

local screens = {}   -- trailName -> row -> { id, row, text, files = { game name -> path } }
local languages = {} -- trailName -> { texts, keys }
local pending = nil  -- { trail, screen } after the win of an end with an end_screen
local shown = nil    -- game name -> path of the files of the end of the trail open now
local lineTable = nil -- per line, the address of the shown line in the game's encoding, or 0
local viewHooked, overrideRegistered = false, false

---`value` when it is a list of at most `size` texts (null for none), otherwise nil.
local function textList(value, size)
  if type(value) ~= "table" then return nil end
  for index, entry in pairs(value) do
    if math.type(index) ~= "integer" or index < 1 or index > size or type(entry) ~= "string" then
      return nil
    end
  end
  return value
end

---The end_screen `value` of node `id` of the trail settings file `settingsPath`, or nil; a field
---it can't use is reported and left out.
local function read(settingsPath, id, value)
  local where = string.format("%s: node '%s': end_screen", settingsPath, id)
  if type(value) ~= "table" then
    log(WARNING, where .. " must be an object; the game's end of the trail is shown")
    return nil
  end
  local directory = settingsModule.directoryOf(settingsPath)
  local result = { id = id, text = {}, files = {} }
  local function file(name, path)
    if path ~= "" then
      result.files[name] = settingsModule.resolveRelative(directory, path)
    end
  end
  for key, entry in pairs(value) do
    local list = LISTS[key]
    if list ~= nil and textList(entry, list.size) ~= nil then
      for index, text in pairs(entry) do
        if list.name == nil then
          result.text[index] = text
        else
          file(list.name(index), text)
        end
      end
    elseif FILES[key] ~= nil and type(entry) == "string" then
      file(FILES[key], entry)
    elseif list ~= nil or FILES[key] ~= nil then
      log(WARNING, string.format("%s: %s must be %s; the game's is shown", where, key,
        list and string.format("a list of at most %d texts", list.size) or "a file name"))
    else
      log(WARNING, string.format("%s: '%s' is not a field this version knows", where, tostring(key)))
    end
  end
  return result
end

---The files of `screen` the game can open, by the game's name: a picture that isn't a .tgx is
---turned into one in the user data folder, the first time it shows.
local function readyFiles(trailName, screen)
  if screen.ready ~= nil then return screen.ready end
  screen.ready = {}
  for name, path in pairs(screen.files) do
    local ok, result, problem = true, path, nil
    if name:match("%.tgx$") then
      result, problem = tgx.ready(path, string.format("endscreen-%s-%s-%s", trailName, screen.id, name),
        "gfx/" .. name)
      ok, result = result ~= nil, result or problem
    else
      local opened, handle = pcall(io.open, path, "rb")
      ok, result = opened and handle ~= nil, opened and handle ~= nil and path or "cannot open " .. path
      if ok then handle:close() end
    end
    if ok then
      screen.ready[name] = result
    else
      log(WARNING, string.format("end_screen of node '%s': %s; the game's %s is shown",
        screen.id, tostring(result), name))
    end
  end
  return screen.ready
end

---The lines of `screen` in the game's encoding, by line: the game language's text of the node,
---else its own; written the first time they show.
local function readyLines(trailName, screen)
  if screen.lines ~= nil then return screen.lines end
  screen.lines = {}
  local language = languages[trailName]
  local translated = language and language.texts
    and language.texts.missions[texts.missionKey(screen.row + 1, language.keys)] or {}
  for line = 1, patches.END_TEXT_LINES do
    local text = translated[string.format("end_screen_line_%02d", line)] or screen.text[line]
    if text ~= nil then
      text = modules.textResourceModifier:TransformText(text):sub(1, LINE_SIZE - 1)
      screen.lines[line] = core.allocate(#text + 1, true)
      core.writeString(screen.lines[line], text)
    end
  end
  return screen.lines
end

---Shows the end_screen `screen` of `trailName` in the end of the trail opening now, or the game's
---own with nil.
local function show(trailName, screen)
  shown = screen and readyFiles(trailName, screen) or nil
  if lineTable ~= nil then
    local lines = screen and readyLines(trailName, screen) or {}
    for line = 1, patches.END_TEXT_LINES do
      core.writeInteger(lineTable + (line - 1) * 4, lines[line] or 0)
    end
  end
end

local function onView(view)
  if core.readInteger(view + patches.VIEW_ID_OFFSET) == END_VIEW then
    local trailName = memory.TRAIL_TYPES[core.readInteger(memory.CURRENT_TRAIL_TYPE)]
    local screen = pending ~= nil and pending.trail == trailName and pending.screen or nil
    pending = nil
    show(trailName, screen)
  elseif shown ~= nil then
    show(nil, nil)
  end
end

local function registerOverride()
  if overrideRegistered then return true end
  local files = modules.files
  if files == nil or files.registerOverrideFunction == nil then return false end
  files:registerOverrideFunction(function(file)
    if shown == nil then return nil end
    local name = tostring(file):lower():match("([^/\\]+)$")
    return name ~= nil and shown[name] or nil
  end)
  overrideRegistered = true
  return true
end

---Reads the end_screen of each end of the route `r` of `trailName` (`settings`: its trail settings
---file's). False when the game code or a module it needs is not there.
function endscreen.install(trailName, r, settings)
  local own, hasFiles = {}, false
  for id, entry in pairs(settings.route) do
    if type(entry) == "table" and entry.end_screen ~= nil then
      local node = r.nodes[id]
      if not node.ending then
        log(WARNING, string.format("%s: node '%s' is not an end; its end_screen is not used", settings.path, id))
      else
        local screen = read(settings.path, id, entry.end_screen)
        if screen ~= nil then
          screen.row, own[node.row] = node.row, screen
          hasFiles = hasFiles or next(screen.files) ~= nil
        end
      end
    end
  end
  if next(own) == nil then return end
  if not memory.bindTrailType() then return false end
  -- the lines may come from the language file alone
  if lineTable == nil then
    if modules.textResourceModifier.TransformText == nil then return false end
    local lines = core.allocate(patches.END_TEXT_LINES * 4, true)
    if patches.redirectEndTexts(lines) == false then return false end
    lineTable = lines
  end
  if hasFiles and not registerOverride() then return false end
  if not viewHooked then
    viewHooked = patches.onViewOpen(onView, "the end of the trail")
    if not viewHooked then return false end
  end
  screens[trailName] = own
end

---The language file texts (texts.load) of `trailName` and the keys of its missions in it.
function endscreen.setLanguage(trailName, languageTexts, keys)
  languages[trailName] = { texts = languageTexts, keys = keys }
end

---Called at every win of a route of `trailName`: the end of the trail that follows the win of row
---`row` shows its end_screen when it is an end with one.
function endscreen.won(trailName, row)
  local screen = screens[trailName] and screens[trailName][row]
  pending = screen and { trail = trailName, screen = screen } or nil
end

return endscreen
