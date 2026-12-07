-- Scenario missions: a trail mission with mission_type "scenario" or "skirmish_scenario" plays a
-- custom scenario map (map type 0). "scenario" is a map made as a scenario, for example an
-- Invasion map from the editor (sync mode 0); "skirmish_scenario" is a skirmish game saved as a map
-- and then edited as a scenario (sync mode 99). Both start the way Custom Scenarios -> Play a Map
-- starts a map, so the map's events, goals, invasions, placed units and AI lords run as they do
-- from Play a Map, and the game's briefing follows; its Back returns to the trail screen, which
-- ends the session. difficulty_scaling "none" skips Play a Map's starting-army cut for one
-- mission. The scenario the trail started ends as the trail's skirmish mission: its end screen
-- shows the skirmish statistics, and leaving it returns to the trail map through the game's own
-- trail code, which advances the trail after a win.
--
-- The trail's Start records which mission it started (the session): its trail, number and map.
-- The session holds while that map is played in this run of the game, through Restart and loaded
-- saves of it; the next trail Start, opening the Play a Map list or loading a save of another map
-- (or one that names no map) ends it. A save of another game on the same map, loaded while the session holds, counts as the
-- session's mission. A skirmish_scenario is also the game's trail mission once its map is loaded,
-- so Restart, its saves, its troop limit and its win go by the game's trail state as well. The
-- sync mode the map loads with is checked against the mission_type.
--
-- Every game site is found by an AOB that matches once in Stronghold Crusader.exe and
-- Stronghold_Crusader_Extreme.exe 1.41, with the same layout in both. If one is missing or
-- has unexpected bytes, scenario missions are switched off and start nothing. The section
-- decoder is used only for a scenario mission's briefing gold: without it, the briefing shows no
-- gold amounts.

local patches = require("customskirmishtrails.patches")
local memory = require("customskirmishtrails.memory")
local unitlimits = require("customskirmishtrails.unitlimits")
local description = require("customskirmishtrails.description")
local common = require("customskirmishtrails.common")
local buildings = require("customskirmishtrails.buildings")
local campfire = require("customskirmishtrails.campfire")

local scenario = {}

-- addresses only
local SCANS = {
  -- the Play a Map launcher (cdecl, one int): any value but 0 loads the map named in the chosen
  -- map name, and every value but 1 opens the briefing afterwards for an Invasion map
  launcher = "81 EC E8 07 00 00 A1 ? ? ? ? 33 C4 89 84 24 E4 07 00 00 53 55 56 8B 35 ? ? ? ? 57 BF 01 00 00 00 6A 04 B9",
  -- the Custom Scenarios menu's click handler (cdecl, one int); 4 is Play a Map
  customScenarios = "8B 44 24 04 83 C0 FF 83 F8 04 0F 87 ? ? ? ? FF 24 85 ? ? ? ? 6A 09 B9",
  -- Play a Map's starting-army cut: "cmp eax, 3 / jne / cmp [difficulty], ebx / je skip / call
  -- mapHasCertainEvent". Unless the difficulty is the lowest or the map has an invasion event,
  -- it deletes every 4th (Normal) of the human player's military units until about a quarter of
  -- their troop value is gone.
  armyCut = "83 F8 03 0F 85 ? ? ? ? 39 1D ? ? ? ? 0F 84 ? ? ? ? B9 ? ? ? ? E8 ? ? ? ? 85 C0 0F 85",
  -- the Play a Map list's DoEveryFrame
  listFrame = "81 EC F8 03 00 00 A1 ? ? ? ? 33 C4 89 84 24 F4 03 00 00 A1 ? ? ? ? 2B 05 ? ? ? ? 53 99 55 2B C2 56",
  -- the Load Game button's read of the save: "push / mov ecx / mov [callback], / call read"; after
  -- it the chosen map holds the save's map name. Map Extensions replaces the call with a jump, so
  -- its opcode is any byte, and its own pattern reaches up to SAVE_LOADED_OFFSET, the "mov [x],
  -- ebx" this module hooks.
  saveRead = "68 ? ? ? ? B9 ? ? ? ? C7 05 ? ? ? ? ? ? ? ? ? ? ? ? ? B9 ? ? ? ? 89 2D ? ? ? ? 89 1D ? ? ? ? 89 1D",
  -- the end screens' Prepare (cdecl, no arguments): the mission finished screen's and the game
  -- lost screen's
  wonPrepare = "81 EC 04 01 00 00 A1 ? ? ? ? 33 C4 89 84 24 00 01 00 00 53 FF 15 ? ? ? ? 2B 05 ? ? ? ? 33 DB 83 3D ? ? ? ? 01 A3",
  lostPrepare = "53 FF 15 ? ? ? ? 2B 05 ? ? ? ? 33 DB 53 6A FF B9 ? ? ? ? A3 ? ? ? ? 89 1D ? ? ? ? 89 1D ? ? ? ? 89 1D ? ? ? ? 88 1D",
  -- the briefing's click handler (cdecl, one int): in a single-player Play a Map game, Back
  -- (BRIEFING_BACK) opens the Play a Map list
  briefingClick = "83 EC 68 A1 ? ? ? ? 33 C4 89 44 24 64 56 33 F6 39 35 ? ? ? ? 0F 85 ? ? ? ? 8B 44 24 70 83 C0 04 83 F8 11",
  -- the trail selection's click handler (cdecl, one int): SELECT_TRAIL opens a trail's screen, as
  -- leaving a trail mission's end screen does
  selectTrail = "8B 44 24 04 83 F8 FF 75 0F 6A 00 6A 29 B9 ? ? ? ? E8 ? ? ? ? C3 53 56 BE 01 00 00 00 3B C6",
}
-- with operands
local EXTRACTS = {
  -- inside Custom Scenarios' Play a Map case: "mov byte [chosenMap], 0" and "mov [difficulty], eax"
  playAMap = "C7 05 ? ? ? ? 03 00 00 00 89 35 ? ? ? ? C6 05 I(? ? ? ?) 00 A3 I(? ? ? ?)",
  -- the Play a Map list's Prepare (cdecl, no arguments): it resets the game for Play a Map when
  -- opened from the menu, including the single-player game mode and the human player's slot
  listPrepare = "53 33 DB 83 C8 FF 39 1D ? ? ? ? 89 1D ? ? ? ? 89 1D ? ? ? ? A3 ? ? ? ? 89 1D I(? ? ? ?)"
    .. " C7 05 ? ? ? ? 02 00 00 00 74 61 68 80 38 01 00 53 68 ? ? ? ? 89 1D ? ? ? ?"
    .. " C7 05 ? ? ? ? 01 00 00 00 C7 05 I(? ? ? ?) 01 00 00 00 89 1D ? ? ? ? A3 ? ? ? ?"
    .. " A3 ? ? ? ? 88 1D ? ? ? ?",
  -- in the Play a Map list's DoEveryFrame, once it has faded out after the launcher: "mov
  -- [menuSwitchDelay], 0", then "cmp [reparse], 0": on its first frame the list reads the maps,
  -- selects the chosen map's row and empties the chosen map
  listFaded = "C7 05 ? ? ? ? 20 00 00 00 89 1D I(? ? ? ?) 39 1D I(? ? ? ?) 0F 84",
  -- Restart of a Play a Map game: "mov [currentMenuView], 0x31 / call ResetSomeValues (cdecl, no
  -- arguments)", then the launcher with 1
  restart = "C7 05 I(? ? ? ?) 31 00 00 00 E8 I(? ? ? ?) 0F B7 05",
  -- FilePackager::readMapOrSavFile reads the map's description: "read(file, flag, 4)", "read(file,
  -- index, 4)", then it decodes the text into the text buffer. The game's briefings show the
  -- buffer while the flag is 0, and the index's text otherwise.
  description = "6A 04 68 I(? ? ? ?) 57 E8 ? ? ? ? 6A 04 68 ? ? ? ? 57 E8 ? ? ? ? 8B 44 24 28 8B 4C 24 2C"
    .. " 83 C0 F8 50 51 57 E8 ? ? ? ? 8B 54 24 38 83 C4 24 68 I(? ? ? ?) 52 B9",
  -- the skirmish start, once the map has loaded: "mov ecx, units / mov [syncMode], edx / call
  -- countDeer (thiscall) / mov ecx, x / mov [deer], eax". Unless the sync mode is 0, the build menu
  -- offers the hunter's post only while deer is nonzero; maps and saves keep deer.
  deer = "B9 I(? ? ? ?) 89 15 ? ? ? ? E8 ? ? ? ? B9 ? ? ? ? A3 I(? ? ? ?)",
}

-- the map header reader (thiscall, one int) of the screens that preview a map or a save: it copies
-- the map name stored in the file into the chosen map. Loading a save reads the file elsewhere.
local HEADER = "81 EC 58 04 00 00 A1 ? ? ? ? 33 C4 89 84 24 54 04 00 00 53 33 DB 39 9C 24 60 04 00 00 55"
  .. " 8B E9 89 5C 24 0C 74 2C 68 A0 86 01 00 E8"
local HEADER_SIZE = 6 -- sub esp, 0x458

local ARMY_CUT_JE_OFFSET = 0x0F
local RESTART_CALL_END = 15 -- the end of the restart AOB's call, from which its operand counts
local DEER_CALL_END = 16 -- the end of the deer AOB's call
local TRAIL_BRIEFING_VIEW = 0x38 -- the trail's mission briefing (CrusadeMissionIntro)
-- The Play a Map list's selection, which the map previews of other screens also read. The list's
-- Prepare sets the selected row to -1 ("mov [row], eax") and empties the selected map's name
-- ("mov byte [name], bl"); reading the maps in its DoEveryFrame sets the scroll offset to 0 and
-- the row to -1 ("mov [scroll], edx / mov [row], -1").
local LIST_ROW_SITE = { offset = 0x5F, bytes = "A3 ? ? ? ?" }
local LIST_NAME_SITE = { offset = 0x64, bytes = "88 1D ? ? ? ?" }
local LIST_SCROLL_SITE = { offset = 0x222, bytes = "89 15 ? ? ? ? C7 05 ? ? ? ? FF FF FF FF" }
local RESTART_VIEW = 0x31
local SAVE_LOADED_OFFSET = 0x2A
local SAVE_LOADED_SIZE = 6
local DESCRIPTION_SIZE = 1000 -- the text buffer, with its final 0
local BRIEFING_CLICK_SIZE = 8 -- sub esp, 0x68 / mov eax, [cookie]
local BRIEFING_BACK = { [12] = true, [13] = true }
local SELECT_TRAIL = { firstEditionTrail = 1, warchestTrail = 3, extremeTrail = 4 }

-- The end screens' Prepare reads the game mode: the mission finished screen's skips Play a Map's
-- score file for a skirmish ("cmp [gameMode], 3 / je"), the game lost screen's picks the campaign's
-- video for mode 0 ("cmp [gameMode], ebx / jne").
local WON_PREPARE_SIZE = 6  -- sub esp, 0x104
local LOST_PREPARE_SIZE = 7 -- push ebx / call [import]
local WON_PREPARE_MODE = { offset = 0x288, bytes = "83 3D ? ? ? ? 03 74" }
local LOST_PREPARE_MODE = { offset = 0xED, bytes = "39 1D ? ? ? ? 75" }
-- In the mission finished screen's DoEveryFrame ("win" in patches.lua) a skirmish shows its
-- statistics until the player leaves them; then the branch that picks the follow-up by game mode
-- takes the game's trail branch, which credits a win and opens the trail map. The values the trail
-- branch reads follow.
local WIN_BRANCH_SITE = { fn = "win", offset = 0xEF, bytes = "A1 ? ? ? ? 3B C7 0F 85" }   -- mov eax, [gameMode]
local WIN_SYNC_MODE_SITE = { fn = "win", offset = 0xFC, bytes = "A1 ? ? ? ? 83 F8 63 0F 85" } -- mov eax, [syncMode]; cmp eax, 99
local WIN_WINNERS_SITE = { fn = "win", offset = 0x1B0, bytes = "A1 ? ? ? ? 66 39 2C 45 ? ? ? ?" } -- mov eax, [humanSlot]; cmp word [eax*2 + winners], bp

local GAME_MODE_SCENARIO = 2 -- custom scenario (Play a Map)
local GAME_MODE_SKIRMISH = 3
local SYNC_MODE_SINGLE_PLAYER = 0
local SYNC_MODE_SKIRMISH = 99
local PLAY_A_MAP = 4
local LAUNCH_WITH_BRIEFING = 2
local LAUNCH_RESTART = 1
local DIFFICULTY_NORMAL = 1
local MAX_PLAYERS = 8
-- The game resolves "maps\<name>.map" and "<Documents>\Stronghold Crusader\Maps\<name>.map"
-- into 1001-byte path buffers, so names stay well below that.
local MAX_MAP_NAME = 200
local NAME_BUFFER = MAX_MAP_NAME + 1
local MAP_RESOURCE = 15
local RESOURCE_PATH_SIZE = 1001
local RESOURCE_TYPE_OFFSET = 0xBC4
local MAP_PATH_OFFSET = 0x7AEE0 + MAP_RESOURCE * RESOURCE_PATH_SIZE

-- Map body section 1124 (uncompressed): the AI lord of each slot (dwords from +0x84, slot 0
-- first; 0 is none) and each slot's team (bytes from +0x62 for slots 1 .. 8; -1 unused, 0 none).
-- The file layout before the sections is sourcehold-maps'.
local LORDS_SECTION = 1124
local LORDS_AI_OFFSET = 0x84
local LORDS_TEAM_OFFSET = 0x62
local LORDS_SIZE = LORDS_AI_OFFSET + 4 * (MAX_PLAYERS + 1)
-- A map file starts with its section directory, or with a negative number and blocks of a size and
-- its data (preview, description, U1 .. U4) up to a size 0, after which the directory follows.
-- The directory: its size, the payload's size and the section count, then per section slot arrays
-- of sizes, stored sizes, section numbers, compressed flags and payload offsets; by directory size,
-- the number of slots. The payload follows the directory.
local MAP_DIRECTORY_SLOTS = { [2036] = 100, [3036] = 150 }
local DIRECTORY_ROWS = 32 -- the slot arrays start here
local READ_BUFFER_SIZE = 20 * 150
local OPEN_READ_BINARY = 0x8000
local SEEK_END = 2

-- What a Play a Map start gives each lord, from the map: the treasury (section 1022, compressed:
-- the player record of each slot 0 .. 8, PLAYER_SIZE bytes each, its current goods ints from +0x4D0
-- in the order of common.resources), which the scenario options (section 1023) replace with their
-- starting gold (a short at +0xDE8) while their flag (a short at +0xDEA) is set; then a start gold
-- paid into the treasury over the first seconds, which the keep pays only while it is positive. With
-- sync mode 99 (section 1106) that is the start gold table's value (5 * intensity + advantage, from
-- sections 1116 and 1117) for the human lord and every slot with an AI (section 1100, compressed: an
-- int per slot 0 .. 8, 0 for none), else the gold of the map's starting goods (section 1058: an int
-- per good in the order of common.resources).
local TREASURY_SECTION = 1022
local PLAYER_SIZE = 0x39F4
local GOLD_OFFSET = 0x4D0 + 4 * common.resources.gold
local TREASURY_SIZE = PLAYER_SIZE * (MAX_PLAYERS + 1)
local OPTIONS_SECTION = 1023
local OPTIONS_GOLD = 0xDE8
local OPTIONS_FLAG = 0xDEA
local START_GOODS_SECTION = 1058
local ROSTER_SECTION = 1100
local SYNC_SECTION = 1106
local INTENSITY_SECTION = 1116
local ADVANTAGE_SECTION = 1117
local INTENSITIES, ADVANTAGES = 3, 5
local HUMAN_SLOT = 1 -- the human lord's slot, as the Play a Map list's Prepare sets it
local MAX_GOLD = 0x7FFFFFFF -- a treasury is a signed 32-bit int
local PACKED_HEADER = 12 -- size, packed size, CRC-32; the packed data follows
-- The game's explode wrapper calls the PKWARE explode (cdecl: read, write, work, param) with the
-- game's read and write callbacks: "push write / push read / mov [param + 0x24], 2 / mov [param +
-- 0x28], -1 / mov [param + 0x18], output / mov [param + 0x20], size / call explode". The wrapper
-- doesn't return the length written, and the section decoder (decodeData) discards the wrapper's
-- result, so the module calls explode itself.
local EXPLODE = "68 I(? ? ? ?) 68 I(? ? ? ?) C7 44 24 4C 02 00 00 00 C7 44 24 50 FF FF FF FF 89 44 24 40"
  .. " 89 4C 24 48 E8 I(? ? ? ?)"
local EXPLODE_CALL_END = 0x27
local EXPLODE_WORK_SIZE = 0x8DD8 -- as the game allocates it
-- explode's param as the callbacks use it: the input and the output, each { address, position,
-- size }; the mode (2: decode, with a CRC-32 of the output); the CRC; the flag "output overflow"
local PARAM = { input = 0x0C, output = 0x18, mode = 0x24, crc = 0x28, overflow = 0x30, size = 0x34 }
local PARAM_MODE_DECODE = 2

-- The start setup, after the map has loaded, sets each player's taxes to 3 (no taxes) and rations
-- to 2, then reads the human player's rations: "mov [esi + 0xE0], 3 / mov [esi + 0xE4], 2 / mov
-- edx, [humanSlot] / imul edx, edx, player size / mov eax, [edx + player 0's rations]". The taxes
-- are the int before the rations. The tax slider's levels are 0 .. MAX_TAX.
local START_TAXES = "C7 86 E0 00 00 00 03 00 00 00 C7 86 E4 00 00 00 02 00 00 00 8B 15 I(? ? ? ?)"
  .. " 69 D2 F4 39 00 00 8B 82 I(? ? ? ?)"
local TAXES_FROM_RATIONS = -4
local MAX_TAX = 11

local bindings = nil
local mapLookup = nil
local mapReader = nil -- { open, read, seek, close, path, buffer } once the map lookup is bound
-- { explode, read, write, work, param, packed, data } once the section decoder is bound
local treasury = nil
-- per scenario mission entry: `read`, true once its lords were read; `gold`, what its map gives
-- (readGold), false when that can't be read; `shown`, the briefing's gold; `open`, whether its date
-- had come when its briefing last opened
local mapData = setmetatable({}, { __mode = "k" })
local trailOf = nil -- function(trailName) -> missions of that trail, set by enable
local active = nil  -- the session: { trailName, index, entry, fileName }

local function asciiLower(text)
  return (text:gsub("[A-Z]", string.lower))
end

---The file name of a scenario map as the game's file functions spell it, or nil and a reason.
---Map files in the game's folders have Windows code page names; a UTF-8 name from a csv,
---mission or plugin file is written in its Latin-1 form, the same rule the files module uses for
---availability.json. A trailing ".map" is dropped, because the launcher adds it.
function scenario.mapFileName(name, skirmish)
  if type(name) ~= "string" then
    return nil, "no map name"
  end
  if not skirmish and name:lower():sub(-4) == ".map" then
    name = name:sub(1, -5)
  end
  if name == "" or name:find("[%c/\\:*?\"<>|]") then
    return nil, "not a map file name"
  end
  if not skirmish and name:find("[\128-\255]") and utf8 ~= nil and utf8.len(name) ~= nil then
    local bytes = {}
    for _, codepoint in utf8.codes(name) do
      if codepoint > 255 then
        return nil, "letters outside Latin-1"
      end
      bytes[#bytes + 1] = string.char(codepoint)
    end
    name = table.concat(bytes)
  end
  if #name > MAX_MAP_NAME then
    return nil, string.format("longer than %d bytes", MAX_MAP_NAME)
  end
  return name
end

local MISSION_TYPES = { skirmish = true, scenario = true, skirmish_scenario = true }
local DIFFICULTY_SCALINGS = { vanilla = true, none = true }
local PLAYER_NAMES = { map = true, profile = true }
local CAMPFIRES = { keep = true, signpost = true }
-- the sync mode the map of each scenario mission_type loads with
local TYPE_SYNC_MODE = { scenario = SYNC_MODE_SINGLE_PLAYER, skirmish_scenario = SYNC_MODE_SKIRMISH }

---`entry[field]` in lower case (`default` when empty), or nil for a value not in `known`.
local function choice(entry, field, known, default)
  local value = type(entry) == "table" and entry[field] or nil
  if value == nil or value == "" then
    return default
  end
  value = type(value) == "string" and asciiLower(value:match("^%s*(.-)%s*$")) or nil
  return known[value] and value or nil
end

---The mission_type ("skirmish" when empty), or nil for a type this version doesn't know.
function scenario.missionType(entry)
  return choice(entry, "mission_type", MISSION_TYPES, "skirmish")
end

---The difficulty_scaling ("vanilla" when empty), or nil for a value this version doesn't know.
function scenario.difficultyScaling(entry)
  return choice(entry, "difficulty_scaling", DIFFICULTY_SCALINGS, "vanilla")
end

---True when `entry` starts as Play a Map starts a map (mission_type scenario or skirmish_scenario).
function scenario.isScenario(entry)
  return TYPE_SYNC_MODE[scenario.missionType(entry)] ~= nil
end

---Whether a scenario mission's map can be played today, and the date it opens when it is dated
---in an availability.json of the files module. Dates come with files 1.5.0
---(getMapAvailability); without that function no map is dated. A failing lookup counts as not
---open yet.
function scenario.availability(entry)
  local files = modules.files
  if files == nil or files.getMapAvailability == nil then
    return true, nil
  end
  local game = data.version.isExtreme() and "extreme" or "crusader"
  local ok, result = pcall(function() return files:getMapAvailability(entry.map_name, game) end)
  if not ok or type(result) ~= "table" or type(result.available) ~= "boolean" then
    log(WARNING, string.format("map availability of %s: %s", tostring(entry.map_name),
      tostring(ok and "no answer" or result)))
    return false, nil
  end
  return result.available, result.from
end

local function resolve()
  local header = patches.find(HEADER)
  assert(header ~= nil, "map header reader: not found")
  local found = {}
  for name, aob in pairs(SCANS) do
    local address = patches.find(aob)
    assert(address ~= nil, "could not bind scenario " .. name .. ": not found")
    found[name] = { address = address }
  end
  for name, aob in pairs(EXTRACTS) do
    local address, a, b = patches.extract(aob)
    assert(address ~= nil, "could not bind scenario " .. name)
    found[name] = { address = address, a, b }
  end
  local branch = patches.siteAddress(WIN_BRANCH_SITE, "the mission finished screen")
  local syncModeSite = patches.siteAddress(WIN_SYNC_MODE_SITE, "the mission finished screen")
  local winnersSite = patches.siteAddress(WIN_WINNERS_SITE, "the mission finished screen")
  local jeSite = found.armyCut.address + ARMY_CUT_JE_OFFSET
  local wonMode = found.wonPrepare.address + WON_PREPARE_MODE.offset
  local lostMode = found.lostPrepare.address + LOST_PREPARE_MODE.offset
  if branch == nil or syncModeSite == nil or winnersSite == nil or not patches.matches(jeSite, "0F 84 ? ? ? ?")
      or not patches.matches(wonMode, WON_PREPARE_MODE.bytes) or not patches.matches(lostMode, LOST_PREPARE_MODE.bytes) then
    log(WARNING, "unexpected game code; scenario missions are switched off")
    return nil
  end
  local list = found.listPrepare
  local gameMode = core.readInteger(branch + 1)
  local deer = found.deer
  -- the list, the skirmish start and the end screens must name the same sync mode, human slot and
  -- game mode
  if core.readInteger(syncModeSite + 1) ~= list[1] or core.readInteger(deer.address + 7) ~= list[1]
      or core.readInteger(winnersSite + 1) ~= list[2]
      or core.readInteger(wonMode + 2) ~= gameMode or core.readInteger(lostMode + 2) ~= gameMode then
    log(WARNING, "the game's mode and player slot don't match; scenario missions are switched off")
    return nil
  end
  return {
    header = header,
    launcher = core.exposeCode(found.launcher.address, 1, 0),
    customScenarios = core.exposeCode(found.customScenarios.address, 1, 0),
    briefingClick = found.briefingClick.address,
    selectTrail = core.exposeCode(found.selectTrail.address, 1, 0),
    listPrepare = list.address,
    listFrame = found.listFrame.address,
    saveLoaded = found.saveRead.address + SAVE_LOADED_OFFSET,
    chosenMap = found.playAMap[1],
    difficulty = found.playAMap[2],
    syncMode = list[1],
    humanSlot = list[2],
    menuSwitchDelay = found.listFaded[1],
    currentView = found.restart[1],
    resetGame = core.exposeCode(found.restart.address + RESTART_CALL_END + found.restart[2], 0, 0),
    resetAddress = found.restart.address + RESTART_CALL_END + found.restart[2],
    listReparse = found.listFaded[2],
    gameMode = gameMode,
    wonPrepare = found.wonPrepare.address,
    lostPrepare = found.lostPrepare.address,
    winners = core.readInteger(winnersSite + 9),
    armyCutJe = jeSite,
    armyCutSkip = jeSite + 6 + core.readInteger(jeSite + 2),
    descriptionFlag = found.description[1],
    descriptionText = found.description[2],
    units = deer[1],
    countDeer = core.exposeCode(deer.address + DEER_CALL_END + core.readInteger(deer.address + DEER_CALL_END - 4),
      1, 1),
    deer = deer[2],
  }
end

---A routine (call, no arguments) that sets ZF when the chosen map is the session's map; it keeps
---every register.
local function installSameMap(b)
  local code = {
    0x50,                                    -- push eax
    0x56,                                    -- push esi
    0x57,                                    -- push edi
    0xBE, core.itob(b.trailMap),             -- mov esi, trailMap
    0xBF, core.itob(b.chosenMap),            -- mov edi, chosenMap
    "compare",
    0x8A, 0x06,                              -- mov al, [esi]
    0x3A, 0x07,                              -- cmp al, [edi]
    0x0F, 0x85, core.relTo("done", -4),      -- jne done (ZF clear)
    0x46,                                    -- inc esi
    0x47,                                    -- inc edi
    0x84, 0xC0,                              -- test al, al
    0x0F, 0x85, core.relTo("compare", -4),   -- jnz compare (at the end ZF is set)
    "done",
    0x5F,                                    -- pop edi
    0x5E,                                    -- pop esi
    0x58,                                    -- pop eax
    0xC3,                                    -- ret
  }
  b.sameMap = core.allocateCode(core.calculateCodeSize(code))
  core.writeCode(b.sameMap, code)
end

---Starting-army cut: a Play a Map start skips it when it loads the session's map and the
---session's mission has difficulty_scaling "none" (Restart of it too).
local function installArmyCutSkip(b)
  local skip = b.armyCutSkip
  core.insertCode(b.armyCutJe, 6, {
    core.jeTo(skip),
    0x80, 0x3D, core.itob(b.keepArmy), 0x00, -- cmp byte [keepArmy], 0
    0x0F, 0x84, core.relTo("cut", -4),       -- je cut
    core.callTo(b.sameMap),
    0x0F, 0x85, core.relTo("cut", -4),       -- jne cut
    core.jmpTo(skip),
    "cut",
  })
end

local function writeName(address, name)
  core.writeString(address, name)
  core.writeByte(address + #name, 0)
end

---`size` bytes of zeroed native memory.
local function allocated(size)
  local address = core.allocate(size, true)
  assert(address ~= nil and address ~= 0, "out of memory")
  return address
end

local function bindMapLookup()
  -- ResourceManager: resolve a map through the game folder and Documents. The native
  -- existence check opens through the Files module's existing redirect.
  local managerPattern = "A1 I(? ? ? ?) 89 46 74 33 C0 39 ? ? ? ? ? 7E 15"
  local resolvePattern = "83 EC 24 A1 ? ? ? ? 33 C4 89 44 24 20 53 55 8B 6C 24 34 56 8B 74 24 34"
    .. " 8D 46 FF 83 F8 12 8B D9 57 89 B3 C4 0B 00 00"
  local existsPattern = "8B 44 24 04 6A 00 68 00 80 00 00 50 E8 ? ? ? ? 83 C4 0C 83 F8 FF 75 05 33 C0 C2 04 00 50"
  local managerAddress = patches.find(patches.plain(managerPattern))
  assert(managerAddress ~= nil, "resource manager: not found")
  local resolveAddress = patches.find(resolvePattern)
  assert(resolveAddress ~= nil, "map filename resolver: not found")
  local existsAddress = patches.find(existsPattern)
  assert(existsAddress ~= nil, "map file existence check: not found")
  local _, manager = utils.AOBExtract(managerPattern, managerAddress, managerAddress)
  local resolveMap = core.exposeCode(resolveAddress, 3, 1)
  local fileExists = core.exposeCode(existsAddress, 2, 1)
  -- the existence check's "call _open": the game's open, which the Files module redirects and
  -- answers with a ucrt file descriptor
  local openCall = existsAddress + 12
  mapReader = {
    open = core.exposeCode(openCall + 5 + core.readInteger(openCall + 1), 3, 0),
    read = core.exposeCode(io.ucrt._read, 3, 0),
    seek = core.exposeCode(io.ucrt._lseek, 3, 0),
    close = core.exposeCode(io.ucrt._close, 1, 0),
    path = allocated(RESOURCE_PATH_SIZE),
    buffer = allocated(READ_BUFFER_SIZE),
  }
  local nameBuffer = allocated(NAME_BUFFER + #".map")
  local resourceType = manager + RESOURCE_TYPE_OFFSET
  local mapPath = manager + MAP_PATH_OFFSET
  return function(name)
    writeName(nameBuffer, name .. ".map")
    local savedType = core.readInteger(resourceType)
    local savedPath = core.readBytes(mapPath, RESOURCE_PATH_SIZE)
    local ok, path = pcall(function()
      resolveMap(manager, MAP_RESOURCE, nameBuffer)
      return fileExists(manager, mapPath) == 1 and core.readString(mapPath) or nil
    end)
    core.writeBytes(mapPath, savedPath)
    core.writeInteger(resourceType, savedType)
    if not ok then error(path, 0) end
    return path
  end
end

---The game's section decoding (PKWARE explode and its callbacks) and the buffers of a treasury
---read.
local function bindTreasury()
  local site, write, read, call = patches.extract(EXPLODE)
  if site == nil then return false end
  return {
    explode = core.exposeCode(site + EXPLODE_CALL_END + call, 4, 0),
    read = read,
    write = write,
    work = allocated(EXPLODE_WORK_SIZE),
    param = allocated(PARAM.size),
    packed = allocated(TREASURY_SIZE),
    data = allocated(TREASURY_SIZE),
  }
end

---Decodes the compressed section of `length` bytes at `offset` (`at` reads the file) into
---treasury.data and returns that address, or nil unless its header gives `size` ..
---TREASURY_SIZE bytes and the rest of the section as packed data, and explode succeeds, writes
---exactly that size and its CRC-32 matches.
local function decoded(at, offset, length, size)
  local t = treasury
  if t == nil or length <= PACKED_HEADER then
    return nil
  end
  at(offset, PACKED_HEADER)
  local header = mapReader.buffer
  local unpacked, packed, crc = core.readInteger(header), core.readInteger(header + 4), core.readInteger(header + 8)
  if unpacked < size or unpacked > TREASURY_SIZE or packed ~= length - PACKED_HEADER or packed > TREASURY_SIZE then
    return nil
  end
  at(offset + PACKED_HEADER, packed, t.packed)
  local p = t.param
  for field = 0, PARAM.size - 4, 4 do
    core.writeInteger(p + field, 0)
  end
  core.writeInteger(p + PARAM.input, t.packed)
  core.writeInteger(p + PARAM.input + 8, packed)
  core.writeInteger(p + PARAM.output, t.data)
  core.writeInteger(p + PARAM.output + 8, unpacked)
  core.writeInteger(p + PARAM.mode, PARAM_MODE_DECODE)
  core.writeInteger(p + PARAM.crc, -1)
  if t.explode(t.read, t.write, t.work, p) ~= 0 or core.readInteger(p + PARAM.overflow) ~= 0
      or core.readInteger(p + PARAM.output + 4) ~= unpacked
      or (~core.readInteger(p + PARAM.crc) & 0xFFFFFFFF) ~= (crc & 0xFFFFFFFF) then
    return nil
  end
  return t.data
end

---Reads sections of the map file at `path`: `wanted` lists { section, size, use }, and
---use(address) gets `size` bytes of that section. A compressed section (any nonzero flag) is
---decoded into treasury.data; an uncompressed one, at least `size` bytes long by its size, is read
---into mapReader.buffer, or into treasury.data when it is larger. True when every section was
---read; false when the file can't be opened or read, a section is missing, shorter or lies outside
---the payload or the file.
local function readMapSections(path, wanted)
  local r = mapReader
  writeName(r.path, path)
  local fd = r.open(r.path, OPEN_READ_BINARY, 0)
  if fd < 0 or fd == 0xFFFFFFFF then
    return false
  end
  local function at(offset, count, into)
    if r.seek(fd, offset, 0) ~= offset or r.read(fd, into or r.buffer, count) ~= count then
      error("the map file ends early")
    end
  end
  local function int(offset)
    at(offset, 4)
    return core.readInteger(r.buffer)
  end
  local ok, result = pcall(function()
    local fileSize = r.seek(fd, 0, SEEK_END)
    local pos = 0
    if int(0) < 0 then
      pos = 4
      local size = int(pos)
      while size ~= 0 do
        if size < 0 then return false end
        pos = pos + 4 + size
        size = int(pos)
      end
      pos = pos + 4
    end
    at(pos, 12)
    local directorySize, payload, count = core.readInteger(r.buffer), core.readInteger(r.buffer + 4),
      core.readInteger(r.buffer + 8)
    local slots = MAP_DIRECTORY_SLOTS[directorySize]
    if slots == nil or payload < 0 or count < 0 or count > slots then
      return false
    end
    at(pos + DIRECTORY_ROWS, 20 * slots) -- sizes, stored sizes, numbers, compressed flags, offsets
    local function row(array, i) return core.readInteger(r.buffer + 4 * (array * slots + i)) end
    local rows = {}
    for i = 0, count - 1 do
      rows[row(2, i)] = { size = row(0, i), length = row(1, i), compressed = row(3, i) ~= 0,
        offset = row(4, i) }
    end
    local body = pos + directorySize
    for _, w in ipairs(wanted) do
      local s = rows[w.section]
      if s == nil then return false end
      local length = s.compressed and s.length or s.size
      if length < 0 or s.offset < 0 or s.offset > payload or length > payload - s.offset
          or body + s.offset + length > fileSize then
        return false
      end
      local address
      if s.compressed then
        address = decoded(at, body + s.offset, length, w.size)
      elseif length >= w.size then
        address = w.size <= READ_BUFFER_SIZE and r.buffer or treasury ~= nil and w.size <= TREASURY_SIZE
          and treasury.data or nil
        if address ~= nil then at(body + s.offset, w.size, address) end
      end
      if address == nil then return false end
      w.use(address)
    end
    return true
  end)
  r.close(fd)
  if not ok then
    log(VERBOSE, string.format("map %s: %s", path, tostring(result)))
  end
  return ok and result
end

local function signedByte(address)
  local value = core.readByte(address) & 0xFF
  return value >= 0x80 and value - 0x100 or value
end

local function signedShort(address)
  local value = core.readSmallInteger(address) & 0xFFFF
  return value >= 0x8000 and value - 0x10000 or value
end

local function isEmpty(value)
  return value == nil or value == ""
end

---A scenario mission's briefing shows the AI lords and teams of its map: player2 .. player8 and
---team1 .. team8 come from the map where the mission leaves them empty or the slot lies past
---num_players (the game ignores those columns), and num_players then counts up to the map's last
---AI lord. The scenario start doesn't use these columns. The map is read once, when its date has
---come. True when it was read now.
function scenario.applyMapLords(entry, fileName)
  local known = mapData[entry]
  if known == nil then
    known = {}
    mapData[entry] = known
  end
  if known.read or mapLookup == nil or not scenario.availability(entry) then
    return false
  end
  local found, path = pcall(mapLookup, fileName)
  if not found or path == nil then
    log(VERBOSE, string.format("map %s is not found: %s", fileName, tostring(path)))
    return false
  end
  known.read = true
  local read = readMapSections(path, { { section = LORDS_SECTION, size = LORDS_SIZE, use = function(buffer)
    local last = 0
    local players = math.tointeger(tonumber(entry.num_players)) or 0
    for slot = 1, MAX_PLAYERS do
      local ai = slot > 1 and core.readInteger(buffer + LORDS_AI_OFFSET + 4 * slot) or 0
      local playerColumn, teamColumn = "player" .. slot, "team" .. slot
      if slot > 1 and (slot > players or isEmpty(entry[playerColumn])) then
        entry[playerColumn] = ai
        if ai ~= 0 then
          last = slot
        end
      end
      if slot > players or isEmpty(entry[teamColumn]) then
        entry[teamColumn] = math.max(signedByte(buffer + LORDS_TEAM_OFFSET + slot - 1), 0)
      end
    end
    if last > players then
      entry.num_players = last
    end
  end } })
  if not read then
    log(VERBOSE, string.format("no lords from map %s", fileName))
  end
  return true
end

---What a Play a Map start of the map `fileName` gives each lord (see TREASURY_SECTION):
---{ treasury = { [slot] = gold }, ai = { [slot] = true }, paid = gold of the map's starting goods,
---index = the start gold table's index or nil, table = true with sync mode 99 }, or nil when the
---map can't be read or holds values the start doesn't take.
local function readGold(fileName)
  local found, path = pcall(mapLookup, fileName)
  if not found or path == nil then
    return nil
  end
  local gold = { treasury = {}, ai = {} }
  local sync, intensity, advantage, options
  local read = readMapSections(path, {
    { section = TREASURY_SECTION, size = TREASURY_SIZE, use = function(address)
      for slot = 1, MAX_PLAYERS do
        gold.treasury[slot] = core.readInteger(address + slot * PLAYER_SIZE + GOLD_OFFSET)
      end
    end },
    { section = OPTIONS_SECTION, size = OPTIONS_FLAG + 2, use = function(address)
      options = signedShort(address + OPTIONS_FLAG) ~= 0 and signedShort(address + OPTIONS_GOLD) or nil
    end },
    { section = START_GOODS_SECTION, size = 4 * (common.resources.gold + 1), use = function(address)
      gold.paid = core.readInteger(address + 4 * common.resources.gold)
    end },
    { section = ROSTER_SECTION, size = 4 * (MAX_PLAYERS + 1), use = function(address)
      for slot = 1, MAX_PLAYERS do
        gold.ai[slot] = slot ~= HUMAN_SLOT and core.readInteger(address + 4 * slot) ~= 0 or nil
      end
    end },
    { section = SYNC_SECTION, size = 4, use = function(address) sync = core.readInteger(address) end },
    { section = INTENSITY_SECTION, size = 4, use = function(address) intensity = core.readInteger(address) end },
    { section = ADVANTAGE_SECTION, size = 4, use = function(address) advantage = core.readInteger(address) end },
  })
  if not read then
    return nil
  end
  if options ~= nil then
    for slot = 1, MAX_PLAYERS do
      gold.treasury[slot] = options
    end
  end
  gold.table = sync == SYNC_MODE_SKIRMISH
  if gold.table then
    if intensity < 1 or intensity > INTENSITIES or advantage < 1 or advantage > ADVANTAGES then
      return nil
    end
    gold.index = 5 * intensity + advantage
  end
  return gold
end

---As a scenario mission's briefing opens: its gold shows only while its date has come, and its map
---is read if its date has come since the trail's missions were loaded. True when its lords were
---read now, so its lords and teams may have changed.
function scenario.prepareBriefing(entry)
  local known = mapData[entry]
  if known == nil then
    return false
  end
  known.open = scenario.availability(entry)
  if not known.open then
    return false
  end
  local lords = not known.read and scenario.applyMapLords(entry, entry.map_name)
  if known.gold == nil and treasury ~= nil then
    known.gold = readGold(entry.map_name) or false
    if not known.gold then
      log(WARNING, string.format("the start gold of map %s can't be read; its briefing shows no gold",
        tostring(entry.map_name)))
    end
  end
  return lords
end

---The gold a scenario mission's briefing shows: the human lord's, then a list of the AI lords' in
---slot order, as the game gives them at the start (`humanTable`, `aiTable`: the start gold table's
---human and AI column, by table index), each up to MAX_GOLD. False while that isn't known, nil for
---any other mission.
function scenario.briefingGold(entry, humanTable, aiTable)
  local known = mapData[entry]
  if known == nil then
    if scenario.isScenario(entry) then
      return false
    end
    return nil
  end
  local gold = known.gold
  if not gold or not known.open then
    return false
  end
  if known.shown == nil then
    local function total(slot, column)
      local paid = gold.table and core.readInteger(column + 8 * gold.index) or gold.paid
      return math.min(gold.treasury[slot] + math.max(paid, 0), MAX_GOLD)
    end
    local ai = {}
    for slot = 1, MAX_PLAYERS do
      if gold.ai[slot] then
        table.insert(ai, total(slot, aiTable))
      end
    end
    known.shown = { total(HUMAN_SLOT, humanTable), ai }
  end
  return known.shown[1], known.shown[2]
end

---True when the mission keeps the player's whole starting army (difficulty_scaling "none").
local function keepsStartArmy(entry)
  return scenario.difficultyScaling(entry) == "none"
end

---The session, or nil when there is none or the Play a Map list ended it.
local function session()
  if active ~= nil and core.readByte(bindings.trailMap) ~= 0 then
    return active
  end
  return nil
end

---Makes `trailName` mission `index` (a scenario mission playing `fileName`) the session, or ends
---the session (no arguments).
local function setSession(trailName, index, entry, fileName)
  local b = bindings
  active = trailName and { trailName = trailName, index = index, entry = entry, fileName = fileName } or nil
  writeName(b.trailMap, active and fileName or "")
  core.writeByte(b.keepArmy, active and keepsStartArmy(entry) and 1 or 0)
  core.writeByte(b.cap, active and unitlimits.policy(entry) ~= nil and 1 or 0)
end

---scenario_campfire of `entry` ("keep" when empty or unknown) for `trailName` mission `index`.
local function applyCampfire(entry, trailName, index, loaded)
  local mission = string.format("%s mission %s", tostring(trailName), tostring(index))
  local mode = choice(entry, "scenario_campfire", CAMPFIRES, "keep")
  if mode == nil then
    log(WARNING, string.format("%s: unknown scenario_campfire '%s'; keep is used", mission,
      tostring(entry.scenario_campfire)))
    mode = "keep"
  end
  campfire.apply(mode, core.readInteger(bindings.humanSlot), loaded, mission)
end

---player_tax of `mission`: the human player's tax level once its map has loaded.
local function applyTax(b, mission)
  local value = mission.entry.player_tax
  if value == nil then return end
  local where = string.format("%s mission %d", mission.trailName, mission.index)
  local tax = math.tointeger(tonumber(value))
  if tax == nil or tax < 0 or tax > MAX_TAX then
    log(WARNING, string.format("%s: player_tax %s is not a tax level 0-%d; ignored", where, tostring(value), MAX_TAX))
  elseif b.taxes == nil then
    log(WARNING, where .. ": player_tax, and the start taxes of trail scenarios are switched off")
  else
    core.writeInteger(b.taxes + core.readInteger(b.humanSlot) * PLAYER_SIZE, tax)
  end
end

---Binds the players' taxes (START_TAXES); false when the start setup reads another human slot.
local function bindTaxes(b)
  local _, slot, rations = patches.extract(START_TAXES)
  if slot == nil or slot ~= b.humanSlot then return false end
  b.taxes = rations + TAXES_FROM_RATIONS
end

local TRAIL_INDEX = {}
for index, name in pairs(memory.TRAIL_TYPES) do
  TRAIL_INDEX[name] = index
end

---Makes the game's trail state name `trailName` mission `mission` as the trail mission played.
local function selectTrailMission(trailName, mission)
  core.writeInteger(memory.CURRENT_TRAIL_TYPE, TRAIL_INDEX[trailName])
  core.writeInteger(memory.TRAIL_PROGRESS_ADDRESSES[trailName], mission - 1)
  core.writeInteger(memory.IS_SKIRMISH_TRAIL, 1)
end

---Launches `mission` as the Play a Map list's Start (`how` LAUNCH_WITH_BRIEFING) or Restart
---(LAUNCH_RESTART) does: the session, the chosen map, Normal difficulty, the launcher; its next
---screen opens at once. The map of a skirmish_scenario keeps the skirmish mode and its rules (for
---example, winning when every enemy lord is dead); the game then takes it for the trail mission,
---as for a skirmish mission: Restart starts it again from the trail, and the troop limit, a win and
---its saves go by the game's trail state. A map whose sync mode doesn't match the mission_type is
---reported, and only a skirmish_scenario on a skirmish map becomes the game's trail mission.
local function launch(b, mission, how)
  setSession(mission.trailName, mission.index, mission.entry, mission.fileName)
  core.writeInteger(memory.IS_SKIRMISH_TRAIL, 0)
  writeName(b.chosenMap, mission.fileName)
  core.writeInteger(b.difficulty, DIFFICULTY_NORMAL)
  b.launcher(how)
  -- scenario_player_name "profile": the human player keeps the profile name instead of the map's
  local profileSlot = nil
  if choice(mission.entry, "scenario_player_name", PLAYER_NAMES, "map") == "profile" then
    profileSlot = core.readInteger(b.humanSlot)
  end
  patches.applyPlayerNames(mission.entry, profileSlot)
  patches.moveScenarioDate(mission.trailName, mission.index)
  buildings.apply(mission.entry)
  -- scenario_campfire "signpost": the human player's peasants gather at a signpost
  applyCampfire(mission.entry, mission.trailName, mission.index, false)
  applyTax(b, mission)
  -- scenario_briefing: the mission's own briefing text instead of the map's description
  local briefing = mission.entry.scenario_briefing
  if type(briefing) == "string" and briefing ~= "" then
    core.writeInteger(b.descriptionFlag, 0)
    description.writeGameText(b.descriptionText, DESCRIPTION_SIZE, briefing)
  end
  local missionType = scenario.missionType(mission.entry)
  local syncMode = core.readInteger(b.syncMode)
  if syncMode ~= TYPE_SYNC_MODE[missionType] then
    log(WARNING, string.format("%s mission %d is a %s, and its map %s loads with sync mode %d",
      mission.trailName, mission.index, missionType, mission.fileName, syncMode))
  elseif missionType == "skirmish_scenario" then
    selectTrailMission(mission.trailName, mission.index)
    core.writeInteger(b.deer, b.countDeer(b.units))
  end
  core.writeInteger(b.menuSwitchDelay, 0)
end

-- the scenario mission the Play a Map list starts when it opens: { trailName, index, entry, fileName }
local pending = nil

local missingMapReported = {}
local function hasMap(fileName)
  if mapLookup ~= nil and mapLookup(fileName) then
    return true
  end
  if mapLookup ~= nil and not missingMapReported[fileName] then
    missingMapReported[fileName] = true
    log(ERROR, string.format("This trail mission cannot start. Map %s could not be found.", fileName))
  end
  log(WARNING, string.format("cannot find map '%s'; the mission doesn't start", fileName))
  return false
end

---Starts `trailName` mission `index` (a scenario mission playing `fileName`) as Play a Map does.
---From the trail's briefing, which loads its own mission every frame until it closes, the Custom
---Scenarios handler's Play a Map case opens the Play a Map list, whose first frame launches it.
---Restart in the game launches it as Play a Map's Restart does.
local function start(trailName, index, entry, fileName)
  local b = bindings
  local mission = { trailName = trailName, index = index, entry = entry, fileName = fileName }
  if core.readInteger(b.currentView) ~= TRAIL_BRIEFING_VIEW then
    core.writeInteger(b.currentView, RESTART_VIEW)
    b.resetGame()
    launch(b, mission, LAUNCH_RESTART)
    return
  end
  -- The briefing shows the door's preview until it closes. The list's selection still names the
  -- map selected last, so it is emptied here as the list empties it when it opens.
  local selection = b.listSelection
  if selection ~= nil then
    core.writeInteger(selection.row, -1)
    core.writeInteger(selection.scroll, 0)
    core.writeByte(selection.name, 0)
  end
  b.customScenarios(PLAY_A_MAP)
  pending = mission
end

---The addresses of the Play a Map list's selection (row, scroll offset, name of the selected map)
---from its Prepare and its DoEveryFrame; false when their code is not as expected.
local function bindListSelection(b)
  local rowSite = b.listPrepare + LIST_ROW_SITE.offset
  local nameSite = b.listPrepare + LIST_NAME_SITE.offset
  local scrollSite = b.listFrame + LIST_SCROLL_SITE.offset
  if not patches.matches(rowSite, LIST_ROW_SITE.bytes) or not patches.matches(nameSite, LIST_NAME_SITE.bytes)
      or not patches.matches(scrollSite, LIST_SCROLL_SITE.bytes)
      or core.readInteger(scrollSite + 8) ~= core.readInteger(rowSite + 1) then
    return false
  end
  b.listSelection = { row = core.readInteger(rowSite + 1), scroll = core.readInteger(scrollSite + 2),
    name = core.readInteger(nameSite + 2) }
end

local reportedLaunchFailures = {}

local function reportLaunchFailure(trailName, index, err)
  if trailName ~= nil then
    local mission = trailName .. ":" .. index
    if not reportedLaunchFailures[mission] then
      reportedLaunchFailures[mission] = true
      log(ERROR, string.format("Custom trail mission %d could not start.", index))
    end
  end
  log(WARNING, "starting a scenario mission failed: " .. tostring(err))
end

---The Play a Map list's first frame, after its Prepare (which ends a session), launches the
---pending mission. Then the list doesn't read the maps, which would empty the chosen map that
---Restart and saves need.
local function installListStart(b)
  core.detourCode(function(registers)
    local mission = pending
    if mission == nil then
      return registers
    end
    pending = nil
    local ok, err = pcall(function()
      launch(b, mission, LAUNCH_WITH_BRIEFING)
      core.writeInteger(b.listReparse, 0)
    end)
    if not ok then
      reportLaunchFailure(mission.trailName, mission.index, err)
      setSession()
    end
    return registers
  end, b.listFrame, 6)
end

---The trail and mission the game's trail state names, when that mission is a skirmish_scenario
---playing the chosen map; else nil and the state found.
local function trailStateMission()
  local ok, isTrail, _, trailName, mission = pcall(memory.fetchCurrentTrail)
  local missions = ok and isTrail and trailOf(trailName) or nil
  local entry = missions and missions[mission] or nil
  if scenario.missionType(entry) ~= "skirmish_scenario" or not scenario.isPlayedMission(entry) then
    return nil, string.format("trail %s %s mission %s map '%s'", tostring(isTrail), tostring(trailName),
      tostring(mission), tostring(entry and entry.map_name))
  end
  return trailName, mission
end

---The trail and mission of the scenario played, or nil and the check that failed. It is the
---session's mission while the chosen map name is the session's map. Otherwise a skirmish map (sync
---99) is the trail mission the game's trail state names, when that mission is a skirmish_scenario
---playing the chosen map.
local function playedMission()
  local syncMode = core.readInteger(bindings.syncMode)
  if syncMode ~= SYNC_MODE_SINGLE_PLAYER and syncMode ~= SYNC_MODE_SKIRMISH then
    return nil, "sync " .. syncMode
  end
  local current = session()
  local chosen = core.readString(bindings.chosenMap) or ""
  if current ~= nil and chosen == current.fileName then
    return current.trailName, current.index
  end
  local sessionCheck = current == nil and "session" or string.format("name '%s' (session '%s')", chosen,
    current.fileName)
  if syncMode ~= SYNC_MODE_SKIRMISH then
    return nil, sessionCheck
  end
  local trailName, mission = trailStateMission()
  if trailName == nil then
    return nil, sessionCheck .. ", " .. mission
  end
  return trailName, mission
end

local function declined(check)
  log(INFO, "end screen without trail hand-over: " .. check)
end

---Before an end screen of a trail scenario prepares (`won`: the mission finished screen, else the
---game lost screen), the game takes it for the trail's skirmish mission: the screen shows the
---skirmish statistics, and leaving it takes the game's trail branch to the trail map, which
---credits a win. That branch counts a win only when the human player's winner flag is set, which
---skirmish games set and scenarios don't.
local function handOver(b, won)
  local mode = core.readInteger(b.gameMode)
  if mode ~= GAME_MODE_SCENARIO then
    if session() ~= nil then
      declined("mode " .. mode)
    end
    return
  end
  local slot = core.readInteger(b.humanSlot)
  if slot < 1 or slot > MAX_PLAYERS then
    declined("slot " .. slot)
    return
  end
  local trailName, mission = playedMission()
  if trailName == nil then
    declined(mission)
    return
  end
  log(INFO, string.format("%s mission %d %s", trailName, mission, won and "won" or "lost"))
  selectTrailMission(trailName, mission)
  core.writeInteger(b.syncMode, SYNC_MODE_SKIRMISH)
  if won then
    core.writeSmallInteger(b.winners + 2 * slot, 1)
  end
  core.writeInteger(b.gameMode, GAME_MODE_SKIRMISH)
end

---The hand-over runs at the start of both end screens' Prepare, before it reads the game mode.
local function installEndScreens(b)
  core.detourCode(function(registers)
    handOver(b, true)
    return registers
  end, b.wonPrepare, WON_PREPARE_SIZE)
  core.detourCode(function(registers)
    handOver(b, false)
    return registers
  end, b.lostPrepare, LOST_PREPARE_SIZE)
end

---A save keeps the deer count its skirmish start took. A loaded save of a trail skirmish_scenario
---(the session's mission, or the one the trail state names) whose count is 0 gets its deer counted
---as that start does.
local function recountDeer(b)
  if core.readInteger(b.deer) ~= 0 then
    return
  end
  local current = session()
  local skirmishScenario
  if current ~= nil then
    skirmishScenario = scenario.missionType(current.entry) == "skirmish_scenario"
  else
    skirmishScenario = trailStateMission() ~= nil
  end
  if skirmishScenario then
    core.writeInteger(b.deer, b.countDeer(b.units))
  end
end

---Opening the Play a Map list ends the session, and so does loading a save of another map.
local function installSessionEnd(b)
  local clear = {
    0xC6, 0x05, core.itob(b.trailMap), 0x00, -- mov byte [trailMap], 0
    0xC6, 0x05, core.itob(b.keepArmy), 0x00, -- mov byte [keepArmy], 0
    0xC6, 0x05, core.itob(b.cap), 0x00,      -- mov byte [cap], 0
  }
  core.insertCode(b.listPrepare, 6, { clear }, nil, "after")
  core.detourCode(function(registers)
    if (core.readString(b.chosenMap) or "") ~= (core.readString(b.trailMap) or "") then
      setSession()
    end
    recountDeer(b)
    local current = session()
    local trailName, index = trailStateMission()
    if current ~= nil then
      trailName, index = current.trailName, current.index
    end
    local missions = trailName ~= nil and trailOf(trailName) or nil
    applyCampfire(missions and missions[index] or nil, trailName, index, true)
    return registers
  end, b.saveLoaded, SAVE_LOADED_SIZE)
end

---Previews of a map or a save (the trail roster, the Load screen) put the map name stored in that
---file into the chosen map that Restart, saves, the troop limit and the end screen need. While a
---session holds, they leave the chosen map as it was.
local function installHeaderKeep(b)
  local original
  original = core.hookCode(function(this, flag)
    local kept = session() ~= nil and core.readString(b.chosenMap) or nil
    local result = original(this, flag)
    if kept ~= nil then writeName(b.chosenMap, kept) end
    return result
  end, b.header, 2, 1, HEADER_SIZE)
  assert(original ~= nil, "the map header reader has no original handler")
end

---Back on the briefing of the session's mission ends the session and opens its trail's screen
---instead of the Play a Map list.
local function installBriefingBack(b)
  local original
  original = core.hookCode(function(item)
    local current = BRIEFING_BACK[item] and session() or nil
    if current ~= nil and core.readInteger(b.gameMode) == GAME_MODE_SCENARIO then
      setSession()
      b.selectTrail(SELECT_TRAIL[current.trailName])
      return 0
    end
    return original(item)
  end, b.briefingClick, 1, 0, BRIEFING_CLICK_SIZE)
  assert(original ~= nil, "the briefing's click handler has no original handler")
end

---Starts `entry` (`trailName` mission `index`) when it is a scenario mission. Returns true when
---the trail's own skirmish setup must not run: the scenario started, or it can't start (switched
---off, invalid map name, not open yet, troop limit unavailable).
function scenario.startIfScenario(trailName, index, entry)
  local missionType = scenario.missionType(entry)
  if missionType == "skirmish" then
    if entry ~= nil and entry.map_name ~= nil then
      local fileName, reason = scenario.mapFileName(entry.map_name, true)
      if fileName == nil then
        log(WARNING, string.format("skirmish map '%s': %s",
          tostring(entry.map_name), reason))
        return true
      end
      if not hasMap(fileName) then return true end
    end
    if not unitlimits.available(entry, false) then
      log(WARNING, string.format("%s has a unit_limit, and the troop limit is switched off; "
        .. "the mission doesn't start", tostring(entry.map_name)))
      return true
    end
    return false
  end
  if missionType == nil then
    log(WARNING, string.format("%s: unknown mission_type '%s'; the mission doesn't start",
      tostring(entry.map_name), tostring(entry.mission_type)))
    return true
  end
  if bindings == nil then
    log(WARNING, string.format("%s is a scenario mission, and scenario missions are switched off",
      tostring(entry.map_name)))
    return true
  end
  local fileName, reason = scenario.mapFileName(entry.map_name)
  if fileName == nil then
    log(WARNING, string.format("scenario map '%s': %s; the mission doesn't start",
      tostring(entry.map_name), reason))
    return true
  end
  local available, from = scenario.availability(entry)
  if not available then
    log(INFO, string.format("%s opens on %s", fileName, tostring(from)))
    return true
  end
  if not hasMap(fileName) then return true end
  if not unitlimits.available(entry, true) then
    log(WARNING, string.format("%s has a unit_limit, and the troop limit of scenario missions "
      .. "is switched off; the mission doesn't start", fileName))
    return true
  end
  start(trailName, index, entry, fileName)
  return true
end

---True when the trail's Start can play `entry` today as far as its map goes: a valid map name,
---the date has come (scenario missions) and the map is installed. Logs nothing.
function scenario.isOpen(entry)
  local missionType = scenario.missionType(entry)
  local isScenario = scenario.isScenario(entry)
  if missionType == "skirmish" and entry.map_name == nil then
    return true
  end
  if missionType == nil or (isScenario and bindings == nil) or mapLookup == nil then
    return false
  end
  local fileName = scenario.mapFileName(entry.map_name, not isScenario)
  if fileName == nil or (isScenario and not scenario.availability(entry)) then
    return false
  end
  local ok, path = pcall(mapLookup, fileName)
  return ok and path ~= nil
end

---The mission as its briefing shows it: a scenario mission that isn't open yet shows
---`lockedText` ({date} becomes the date it opens) instead of its description. Asking files also
---gives a dated map that is due its file redirect, which the trail's Start needs to find the map.
function scenario.briefingEntry(entry, lockedText)
  if not scenario.isScenario(entry) then
    return entry
  end
  local available, from = scenario.availability(entry)
  if available or type(lockedText) ~= "string" then
    return entry
  end
  local shown = {}
  for key, value in pairs(entry) do
    shown[key] = value
  end
  local text = lockedText:gsub("{date}", function() return tostring(from or "") end)
  for line = 1, 8 do
    shown[string.format("text_description_line_%02d", line)] = line == 1 and text or ""
  end
  return shown
end

---The trail's Start (SetupSkirmishMode, cdecl, the selected mission's index): scenario missions
---start as above, every other mission runs the game's skirmish setup.
local function installStartHook()
  local setup = patches.functionAddress("setup")
  if setup == nil or not patches.matches(setup, "8B 44 24 04 8B 0D ? ? ? ?") then
    return false
  end
  local original
  local function onStart(index)
    local trailName = memory.TRAIL_TYPES[core.readInteger(memory.CURRENT_TRAIL_TYPE)]
    local missions = trailName and trailOf(trailName) or nil
    local entry = missions and missions[index + 1] or nil
    pending = nil
    if active ~= nil then
      setSession()
    end
    local ok, handled = pcall(scenario.startIfScenario, trailName, index + 1, entry)
    if not ok then
      reportLaunchFailure(entry ~= nil and trailName or nil, index + 1, handled)
      if bindings ~= nil then setSession() end
      return 0
    end
    if handled then
      return 0
    end
    return original(index)
  end
  patches.guarded({ { address = setup, size = 10 } }, function()
    original = core.hookCode(onStart, setup, 1, 0, 10)
    assert(original ~= nil, "the trail's Start has no original handler")
  end)
  return true
end

---Installs scenario missions. `missionsOf(trailName)` gives a trail's missions (1-based);
---`briefingGold` is true when the briefing's gold lines are installed, which a scenario
---mission's briefing gold needs; `campfires` is true when a mission sets scenario_campfire.
---Returns true when they can be played and whether the Start hook was installed.
function scenario.enable(missionsOf, scenarios, maps, limits, briefingGold, campfires)
  if not (scenarios or maps or limits) then return true, false end
  trailOf = missionsOf
  if maps or scenarios then
    local found, lookup = patches.apply("Custom trail map lookup", bindMapLookup)
    if found then mapLookup = lookup end
  end
  if scenarios and briefingGold and mapLookup ~= nil then
    local bound, decoder = patches.apply("Scenario gold in trail briefings", bindTreasury)
    if bound then treasury = decoder end
  end
  local ready, result
  if scenarios and mapLookup ~= nil then
    ready, result = patches.apply("Scenario trail missions", function()
      return resolve() or false
    end)
  end
  if ready then
    patches.apply("Player profile name in trail scenarios", patches.bindScenarioPlayerName)
  end
  -- The Start hook also stops an unavailable custom mission from running as a skirmish.
  local started = patches.apply("Custom trail Start control", installStartHook)
  if not started or not ready then return false, started end
  local installed = patches.apply("Scenario trail missions", function()
    result.trailMap = core.allocate(NAME_BUFFER, true)
    result.keepArmy = core.allocate(1, true)
    result.cap = core.allocate(1, true)
    local sites = {
      { address = result.header, size = HEADER_SIZE },
      { address = result.armyCutJe, size = 6 },
      { address = result.listPrepare, size = 6 },
      { address = result.saveLoaded, size = SAVE_LOADED_SIZE },
      { address = result.listFrame, size = 6 },
      { address = result.wonPrepare, size = WON_PREPARE_SIZE },
      { address = result.lostPrepare, size = LOST_PREPARE_SIZE },
      { address = result.briefingClick, size = BRIEFING_CLICK_SIZE },
    }
    patches.guarded(sites, function()
      installSameMap(result)
      installHeaderKeep(result)
      installArmyCutSkip(result)
      installSessionEnd(result)
      installEndScreens(result)
      installListStart(result)
      installBriefingBack(result)
    end)
  end)
  if not installed then return false, true end
  patches.apply("Door previews at a scenario mission's Start", bindListSelection, result)
  bindings = result
  patches.apply("Start taxes in trail scenarios", bindTaxes, result)
  if campfires then campfire.enable(result.resetAddress) end
  return true, true
end

---False when `entry` is a scenario mission whose map isn't the chosen map (a save from before the
---mission got another map, for example) or can't be checked (scenario missions switched off);
---true for a scenario mission playing it and for any other mission.
function scenario.isPlayedMission(entry)
  if not scenario.isScenario(entry) then
    return true
  end
  return bindings ~= nil and scenario.mapFileName(entry.map_name) == core.readString(bindings.chosenMap)
end

---The trail mission being played: the session's mission, or in a skirmish (`kind` "skirmish") the
---game's trail mission. nil for any other game.
function scenario.playedEntry(kind)
  if bindings ~= nil then
    local trailName, mission = playedMission()
    if trailName ~= nil then
      local missions = trailOf(trailName)
      return missions and missions[mission] or nil
    end
  end
  if kind ~= "skirmish" then return nil end
  local entry, isTrail = memory.currentEntry()
  return isTrail and scenario.isPlayedMission(entry) and entry or nil
end

---The session for the troop limit, or nil when scenario missions are switched off: the addresses
---of the routine "the chosen map is the session's" (sameMap), the game mode and the flag "the
---session's mission has a troop limit", and entry() for the session's mission.
function scenario.session()
  if bindings == nil then
    return nil
  end
  return {
    sameMap = bindings.sameMap,
    gameMode = bindings.gameMode,
    cap = bindings.cap,
    entry = function()
      local current = session()
      return current and current.entry or nil
    end,
  }
end

return scenario
