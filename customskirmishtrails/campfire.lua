-- scenario_campfire "signpost": in a scenario mission whose human player has no keep, his peasants
-- gather at the signpost nearest his stockpile as they gather at a keep's campfire.
--
-- The game keeps a player's campfire as a building entry in his player data (id, entry x/y,
-- tile, area). Peasants without a campfire are removed; jobs, new peasants, popularity, taxes and
-- food need a keep and a campfire. Here the signpost becomes the player's campfire entry, written
-- by the game's own entry routine. Then:
--   * the campfire lookups (moveUnitAroundCampfire, playerHasACampground) accept that signpost,
--     which is neither a campfire nor the player's building;
--   * the seats around it come from the campfire's seat offsets (placeKeep), kept in a table here,
--     because a signpost's tile list is its footprint;
--   * jobs are handed out for that player without a keep, without the lord/lady/jester upkeep that
--     removes them when there is no keep;
--   * the build menu's keep and granary check passes for that player;
--   * the economy steps skip a player without a keep; they go on for that player: food types,
--     food eaten by rations, taxes at his tax setting, the ale rate his inns pour at, the monthly
--     popularity, and peasants leaving by popularity;
--   * no new peasants arrive for that player: his arrival takes the game's path for full housing,
--     where the arrival clock stays at its maximum until popularity runs it down to a departure.
-- The AI's target choice, approach tile and attack location read the target's campfire entry, so
-- they aim at the signpost. The attack zone the approach search needs is flooded from that entry
-- and skipped for a target without a keep; it is flooded for that player. The AI's walking and
-- climbing keep tests count a target without a keep as open before they compare the path areas of
-- the two campfire entries; for that player they compare them as for a keep. His castle is open
-- only when the attacker's area reaches the signpost: until then the attack assaults his walls and
-- gates, after a breach it goes for the living lord. These two gates go in when a mission first
-- sets the signpost campfire; until then the tests stay as the game has them for extensions that
-- bind them.
--
-- Every game start resets the values the patches read (signpost building, player, keep entry); a
-- mission start and a loaded save of the mission set them again. Every function is found by an AOB
-- that matches once in Stronghold Crusader.exe and Stronghold_Crusader_Extreme.exe 1.41.

local patches = require("customskirmishtrails.patches")

local campfire = {}

local AOBS = {
  -- moveUnitAroundCampfire (thiscall gameState, unit, peasants)
  moveAround = "56 8B 74 24 08 69 F6 90 04 00 00 0F BF 96 ? ? ? ? 8B C2 69 C0 F4 39 00 00 8B 84 08 I(? ? ? ?)"
    .. " 85 C0 0F 8E ? ? ? ? 8B C8 69 C9 2C 03 00 00 57 0F BF B9 ? ? ? ? 3B FA 5F 0F 85 ? ? ? ?"
    .. " 66 83 B9 ? ? ? ? 37 75",
  -- playerHasACampground (thiscall gameState, player)
  hasCampground = "8B 54 24 04 8B C2 69 C0 F4 39 00 00 8B 84 08 ? ? ? ? 85 C0 7E 23 69 C0 2C 03 00 00"
    .. " 0F BF 88 ? ? ? ? 3B CA 75 12 66 83 B8 ? ? ? ? 37 75 08",
  -- determinePeasantSitPosition (thiscall buildingsState, building, seat)
  sitPosition = "53 8B 5C 24 0C 83 FB 18 56 57 8B F9 7C 05 BB 17 00 00 00 8B 44 24 10 8B C8 69 C0 CB 00 00 00"
    .. " 69 C9 2C 03 00 00 0F BF B1 ? ? ? ? 0F BF 91 ? ? ? ? 03 C3 8B 04 85 I(? ? ? ?)",
  -- processPeasantsForBuildings (thiscall gameState): "lea edi, [ecx + player 1 campfire]", the keep
  -- and campfire checks, then "mov ecx, buildingsState / call updateLordLadyJesterAndGhostUnits"
  jobs = "83 3D ? ? ? ? 06 74 7B 56 57 BE 01 00 00 00 8D B9 I(? ? ? ?) 83 BF C0 FE FF FF 00 7E 55 83 3F 00"
    .. " 7E 50 56 B9 I(? ? ? ?) E8 ? ? ? ? 83 3D ? ? ? ? 01 74 3C",
  -- singlePlayerHasKeepAndGranaryCheck (thiscall gameState)
  keepCheck = "8B 15 I(? ? ? ?) 83 FA 01 A1 I(? ? ? ?) 74 51 83 FA 06 74 4C 83 FA 02 74 05 83 FA 04 75 05"
    .. " 83 F8 02 74 3D",
  -- placeKeep, the campfire's entry: "push 8 / ... / push player / push building / mov ecx,
  -- gameState / call computeBuildingCategoryEntryPoint"
  campEntry = "6A 08 89 44 24 38 89 4C 24 48 66 89 91 ? ? ? ? 55 50 B9 I(? ? ? ?) E8 I(? ? ? ?)",
  -- placeKeep, the campfire's seats: tile(y + dy[k], x + dx[k]) for k = 0..23
  campSeats = "0F BF 82 I(? ? ? ?) 03 04 CD I(? ? ? ?) 0F BF 92 ? ? ? ? 8D 04 40 8B 04 85 I(? ? ? ?) 03 C2"
    .. " 8B 54 24 ? 03 04 CD ? ? ? ? 69 D2 CB 00 00 00 03 D1 89 04 95",
  -- computeAIZoneLayer (thiscall pathFindingState, target, ...): "cmp [target's keep entry], 0 / ...
  -- / je return", then the flood from the target's campfire entry
  zone = "51 8B 44 24 08 69 C0 F4 39 00 00 55 33 ED 39 A8 I(? ? ? ?) 56 8B F1 0F 84",
}

local PLAYER_SIZE = 0x39F4
local BUILDING_SIZE = 0x32C
local BUILDINGS_OFFSET = 0x14  -- the building array in the buildings state
local BUILDING_COUNT = 0x08    -- the buildings state's slot count
local BUILDING_STATE = 0xD0
local BUILDING_TYPE = 0xD2
local BUILDING_X = 0xEE
local BUILDING_Y = 0xF0
local STATE_NORMAL = 2
local TYPE_SIGNPOST = 0x34
local KEEP_FROM_CAMPFIRE = -0x140      -- player data: keep entry +0x94, campfire entry +0x1D4
local STOCKPILE_FROM_CAMPFIRE = -0x118 -- stockpile entry +0xBC
local ENTRY_X, ENTRY_Y = 4, 8
local CAMPFIRE_CATEGORY = 8            -- the campfire's slot in the player's building entries
local ENTRY_CALL = 0x18                -- the campEntry AOB's call
local SEATS = 24
local MAX_PLAYERS = 8

-- offsets inside the functions found above, with the bytes expected there
local SITES = {
  moveAround = { offset = 0x29, bytes = "8B C8 69 C9 2C 03 00 00", pass = 0x4C },
  hasCampground = { offset = 0x17, bytes = "69 C0 2C 03 00 00", pass = 0x32 },
  sitPosition = { offset = 0x35, bytes = "8B 04 85 ? ? ? ?" },
  jobs = { offset = 0x16, bytes = "83 BF C0 FE FF FF 00 7E ?", afterUpkeep = 0x2F },
  keepCheck = { offset = 0, bytes = "8B 15 ? ? ? ?" },
  entryFlag = { offset = 0x10, bytes = "C7 05 ? ? ? ? 01 00 00 00" },
  zone = { offset = 0x17, bytes = "0F 84 ? ? ? ?" },
}
local RESET_BYTES = "56 33 F6 57 56" -- push esi / xor esi, esi / push edi / push esi

-- The economy steps, each a loop over the players that skips one without a keep or campfire
local ECONOMY_AOBS = {
  -- updateFoodTypesInStockForAllPlayers (thiscall gameState)
  foodTypes = "8D 81 ? ? ? ? B9 08 00 00 00 EB 03 8D 49 00 83 B8 F4 DF FF FF 00 7E ? 83 B8 34 E1 FF FF 00 7E",
  -- processFoodConsumption (thiscall gameState): "mov ebx, 1 / lea esi, [edx + player 1 food clock]"
  foodUse = "BB 01 00 00 00 8D B2 ? ? ? ? 39 AE E4 DF FF FF 0F 8E ? ? ? ? 39 AE 24 E1 FF FF 0F 8E",
  -- updateTaxing (thiscall gameState)
  taxes = "BF 01 00 00 00 8D B3 ? ? ? ? 33 ED 39 AE 0C DF FF FF 0F 8E ? ? ? ? 39 AE 4C E0 FF FF 0F 8E",
  -- updateAleRate (thiscall gameState), unrolled for players 1..8
  aleRate = "83 B9 ? ? ? ? 00 B8 24 00 00 00 7E 0F 83 B9 ? ? ? ? 00 7E 06 89 81",
  -- updatePopularity (thiscall gameState): esi = player * 0x39F4, edi = gameState
  popularity = "83 BC 3E ? ? ? ? 00 0F 8E ? ? ? ? 83 BC 3E ? ? ? ? 00 0F 8E ? ? ? ? 83 3D",
  -- processPeasantSpawnAndDespawnCycle (thiscall gameState): esi = the player's vclock increment,
  -- edi = player, eax = his campfire; then the arrival's "mov ecx, [population] / cmp ecx,
  -- [housing] / jge next player"
  arrivals = "39 5E 24 0F 8E ? ? ? ? 8B 86 64 01 00 00 3B C3 0F 8E ? ? ? ? 8B 4E FC 81 F9 A0 0F 00 00"
    .. " 0F 8C ? ? ? ? 8B 8E 10 21 00 00 3B 4E 04 0F 8D",
}
local ARRIVAL = 0x26      -- the arrival's population load in the arrivals AOB
local ARRIVAL_JUMP = 0x2F -- its jge when housing is full

-- Their keep checks, "cmp dword [keep entry], 0 / jle next player": `jump` is the jle's offset,
-- `keep` the keep entry operand, with the displacement at `disp` for the player `player`.
local KEEP_CHECKS = {
  { fn = "foodTypes", offset = 0x10, bytes = "83 B8 F4 DF FF FF 00 7E", jump = 7, keep = "eax - 0x200C" },
  { fn = "foodUse", offset = 0x0B, bytes = "39 AE E4 DF FF FF 0F 8E", jump = 6, keep = "esi - 0x201C" },
  { fn = "taxes", offset = 0x0D, bytes = "39 AE 0C DF FF FF 0F 8E", jump = 6, keep = "esi - 0x20F4" },
  { fn = "popularity", offset = 0, bytes = "83 BC 3E ? ? ? ? 00 0F 8E", jump = 8, keep = "esi + edi + 0x%X",
    disp = 3, player = 0 },
  { fn = "arrivals", offset = 0, bytes = "39 5E 24 0F 8E", jump = 3, keep = "esi + 0x24" },
  -- player 1's compare is followed by "mov eax, aleRate"
  { fn = "aleRate", offset = 0, bytes = "83 B9 ? ? ? ? 00 B8 ? ? ? ? 7E", jump = 12, keep = "ecx + 0x%X",
    disp = 2, player = 1, rate = 8 },
}
for player = 2, MAX_PLAYERS do
  KEEP_CHECKS[#KEEP_CHECKS + 1] = { fn = "aleRate", offset = 0x1D + 0x18 * (player - 2),
    bytes = "83 B9 ? ? ? ? 00 7E", jump = 7, keep = "ecx + 0x%X", disp = 2, player = player }
end

-- The AI's walking and climbing keep tests (thiscall gameState, AI, target), the same code apart
-- from the path mode they pass (+0x6B: 0 and 2; a module can change the walking test's); their
-- no-keep check (+0x2D, 9 bytes) and the mode are wildcards
local KEEP_TEST = "56 8B 74 24 08 8B C6 69 C0 F4 39 00 00 03 C1 83 B8 ? ? ? ? 00 75 09 B8 01 00 00 00 5E C2 08 00"
  .. " 8B 54 24 0C 69 D2 F4 39 00 00 03 CA ? ? ? ? ? ? ? ? ? 8B 89 ? ? ? ? 8B 90 ? ? ? ?"
  .. " 0F B7 04 4D ? ? ? ? 66 85 C0 75 06 33 C0 5E C2 08 00 0F B7 0C 55 ? ? ? ? 66 85 C9 74 ED"
  .. " 66 3B C8 74 B1 0F BF C9 6A ? 51 0F BF D0 52 56 B9 ? ? ? ? E8"
-- In each test, "cmp dword [target's keep entry], 0 / je open" before the areas of the two campfire
-- entries are compared
local KEEP_TEST_CHECK = { offset = 0x2D, bytes = "83 B9 ? ? ? ? 00 74", jump = 7, keep = "ecx + 0x%X",
  disp = 2, player = 0 }
local KEEP_TESTS_FEATURE = "The AI's keep tests for the signpost campfire"

local bindings = nil

---The keep check `check` at `address` as a gate { address, size, skip, keep, rate }, or nil.
---`campfire0` is player 0's campfire entry in the game state.
local function gateAt(address, check, campfire0)
  if not patches.matches(address, check.bytes) then
    log(WARNING, string.format("signpost campfire: unexpected game code at 0x%X", address))
    return nil
  end
  local keep = check.keep
  if check.disp ~= nil then
    local disp = core.readInteger(address + check.disp)
    keep = string.format(keep, disp)
    if disp ~= campfire0 + check.player * PLAYER_SIZE + KEEP_FROM_CAMPFIRE then
      log(WARNING, string.format("signpost campfire: no keep check at 0x%X", address))
      return nil
    end
  end
  local jump = address + check.jump
  local size, skip
  if core.readByte(jump) == 0x0F then
    size = check.jump + 6
    skip = (address + size + core.readInteger(jump + 2)) & 0xFFFFFFFF
  else
    size = check.jump + 2
    skip = address + size + string.unpack("b", string.char(core.readByte(jump + 1)))
  end
  return { address = address, size = size, skip = skip, keep = keep,
    rate = check.rate and core.readInteger(address + check.rate) }
end

local function resolve(resetAddress)
  local found = {}
  for name, aob in pairs(AOBS) do
    local address, a, b, c, d = patches.extract(aob)
    if address == nil then
      log(WARNING, "signpost campfire: " .. name .. " not found")
      return nil
    end
    found[name] = { address = address, a, b, c, d }
  end
  local entryCall = found.campEntry.address + ENTRY_CALL
  local entryPoint = (entryCall + 5 + found.campEntry[2]) & 0xFFFFFFFF
  local sites = {}
  for name, site in pairs(SITES) do
    local base = name == "entryFlag" and entryPoint or found[name].address
    sites[name] = base + site.offset
    if not patches.matches(sites[name], site.bytes) then
      log(WARNING, string.format("signpost campfire: unexpected game code at 0x%X", sites[name]))
      return nil
    end
  end
  if not patches.matches(resetAddress, RESET_BYTES) then
    log(WARNING, string.format("signpost campfire: unexpected game code at 0x%X", resetAddress))
    return nil
  end
  local gameState = found.campEntry[1]
  local campfire0 = found.moveAround[1]
  local buildingsState = found.jobs[2]
  local seats = found.campSeats
  -- the bindings must describe the same player data and buildings
  if found.jobs[1] ~= campfire0 + PLAYER_SIZE
      or found.zone[1] ~= gameState + campfire0 + KEEP_FROM_CAMPFIRE
      or seats[1] ~= buildingsState + BUILDINGS_OFFSET + BUILDING_Y then
    log(WARNING, "signpost campfire: player data or buildings don't match")
    return nil
  end
  local economy = {}
  for name, aob in pairs(ECONOMY_AOBS) do
    economy[name] = patches.find(aob)
    if economy[name] == nil then
      log(WARNING, "signpost campfire: " .. name .. " not found")
      return nil
    end
  end
  local gates = {}
  for index, check in ipairs(KEEP_CHECKS) do
    gates[index] = gateAt(economy[check.fn] + check.offset, check, campfire0)
    if gates[index] == nil then return nil end
  end
  local arrivalJump = economy.arrivals + ARRIVAL_JUMP
  return {
    gates = gates,
    arrival = economy.arrivals + ARRIVAL,
    housingFull = (arrivalJump + 6 + core.readInteger(arrivalJump + 2)) & 0xFFFFFFFF,
    gameState = gameState,
    campfire0 = gameState + campfire0,
    buildings = buildingsState + BUILDINGS_OFFSET,
    buildingCount = buildingsState + BUILDING_COUNT,
    entryPoint = core.exposeCode(entryPoint, 4, 1),
    entryFlag = core.readInteger(sites.entryFlag + 2),
    seatDy = seats[2],
    rowStart = seats[3],
    seatDx = seats[2] - 4,
    tileRefs = found.sitPosition[1],
    current = found.keepCheck[2],
    gameMode = found.keepCheck[1],
    sites = sites,
    reset = resetAddress,
  }
end

---The gates of the AI's two keep tests, found for the player data of `b`, or nil.
local function resolveKeepTests(b)
  local tests = { patches.find(KEEP_TEST) }
  if tests[1] ~= nil then
    local ok, second = pcall(core.AOBScan, KEEP_TEST, tests[1] + 1)
    tests[2] = ok and second or nil
  end
  if tests[2] == nil then
    log(WARNING, "signpost campfire: keep tests not found")
    return nil
  end
  local gates = {}
  for index, test in ipairs(tests) do
    gates[index] = gateAt(test + KEEP_TEST_CHECK.offset, KEEP_TEST_CHECK, b.campfire0 - b.gameState)
    if gates[index] == nil then return nil end
  end
  return gates
end

---Lets the signpost player through `gate`: he passes while his keep entry is KEEP_ENTRY and his
---campfire is the signpost.
local function insertGate(b, gate)
  local rate = gate.rate and string.format("mov eax, 0x%X", gate.rate) or ""
  core.insertCode(gate.address, gate.size, { core.AssemblyLambda(string.format([[
  %s
  cmp dword [%s], 0
  jg pass
  push eax
  lea eax, [%s]
  cmp eax, dword [KEEP_ENTRY]
  jne other
  mov eax, dword [eax + 0x140]
  cmp eax, dword [SIGNPOST]
other:
  pop eax
  jne near SKIP
pass:
  ]], rate, gate.keep, gate.keep), { KEEP_ENTRY = b.keepEntry, SIGNPOST = b.signpost, SKIP = gate.skip }) })
end

local function install(b)
  b.signpost = core.allocate(4, true)
  b.player = core.allocate(4, true)
  b.keep = core.allocate(1, true)
  b.keepEntry = core.allocate(4, true)
  b.seats = core.allocate(4 * SEATS, true)
  local s = b.sites
  local base = function(name) return s[name] - SITES[name].offset end
  local guardedSites = {
    { address = s.moveAround, size = 8 },
    { address = s.hasCampground, size = 6 },
    { address = s.sitPosition, size = 7 },
    { address = s.jobs, size = 9 },
    { address = s.keepCheck, size = 6 },
    { address = s.zone, size = 6 },
    { address = b.reset, size = 5 },
    { address = b.arrival, size = 6 },
  }
  for _, gate in ipairs(b.gates) do
    guardedSites[#guardedSites + 1] = { address = gate.address, size = gate.size }
  end
  local jobsSkip = s.jobs + 9 + string.unpack("b", string.char(core.readByte(s.jobs + 8)))
  local zoneSkip = (s.zone + 6 + core.readInteger(s.zone + 2)) & 0xFFFFFFFF
  patches.guarded(guardedSites, function()
    -- the signpost passes the owner and campfire type checks
    core.insertCode(s.moveAround, 8, { core.AssemblyLambda([[
      mov ecx, eax
      imul ecx, ecx, 0x32C
      cmp eax, dword [SIGNPOST]
      je near PASS
    ]], { SIGNPOST = b.signpost, PASS = base("moveAround") + SITES.moveAround.pass }) })
    core.insertCode(s.hasCampground, 6, { core.AssemblyLambda([[
      cmp eax, dword [SIGNPOST]
      je near PASS
      imul eax, eax, 0x32C
    ]], { SIGNPOST = b.signpost, PASS = base("hasCampground") + SITES.hasCampground.pass }) })
    -- seat `ebx` of the signpost comes from the seat table
    core.insertCode(s.sitPosition, 7, { core.AssemblyLambda([[
      cmp dword [SIGNPOST], 0
      je native
      push edx
      mov edx, dword [SIGNPOST]
      imul edx, edx, 0xCB
      add edx, ebx
      cmp eax, edx
      pop edx
      jne native
      mov eax, dword [ebx*4 + SEATS]
      jmp done
    native:
      mov eax, dword [eax*4 + TILE_REFS]
    done:
    ]], { SIGNPOST = b.signpost, SEATS = b.seats, TILE_REFS = b.tileRefs }) })
    -- esi = player, edi = his campfire entry; without a keep only the signpost player goes on,
    -- past the lord/lady/jester upkeep
    core.insertCode(s.jobs, 9, { core.AssemblyLambda([[
      cmp dword [edi - 0x140], 0
      jg near KEEP
      cmp esi, dword [PLAYER]
      jne near SKIP
      mov eax, dword [edi]
      cmp eax, dword [SIGNPOST]
      jne near SKIP
      jmp near AFTER_UPKEEP
    ]], { PLAYER = b.player, SIGNPOST = b.signpost, KEEP = s.jobs + 9, SKIP = jobsSkip,
      AFTER_UPKEEP = base("jobs") + SITES.jobs.afterUpkeep }) })
    core.insertCode(s.keepCheck, 6, { core.AssemblyLambda([[
      mov eax, dword [PLAYER]
      test eax, eax
      je native
      cmp eax, dword [CURRENT]
      jne native
      imul eax, eax, 0x39F4
      mov eax, dword [eax + ecx + CAMPFIRE0]
      cmp eax, dword [SIGNPOST]
      jne native
      mov eax, 1
      ret
    native:
      mov edx, dword [GAME_MODE]
    ]], { PLAYER = b.player, CURRENT = b.current, CAMPFIRE0 = b.campfire0 - b.gameState,
      SIGNPOST = b.signpost, GAME_MODE = b.gameMode }) })
    -- eax = target * player size, flags from the keep entry compare; a target without a keep gets
    -- its zone only when it is the signpost player
    core.insertCode(s.zone, 6, { core.AssemblyLambda([[
      jne native
      mov edx, dword [esp + 0x10]
      cmp edx, dword [PLAYER]
      jne near SKIP
      mov edx, dword [eax + CAMPFIRE0]
      test edx, edx
      jle near SKIP
      cmp edx, dword [SIGNPOST]
      jne near SKIP
    native:
    ]], { PLAYER = b.player, CAMPFIRE0 = b.campfire0, SIGNPOST = b.signpost, SKIP = zoneSkip }) })
    -- every game start: off, unless a loaded save of the mission set it just before
    core.insertCode(b.reset, 5, { core.AssemblyLambda([[
      cmp byte [KEEP], 0
      jne kept
      mov dword [SIGNPOST], 0
      mov dword [PLAYER], 0
      mov dword [KEEP_ENTRY], 0
    kept:
      mov byte [KEEP], 0
      push esi
      xor esi, esi
      push edi
      push esi
    ]], { KEEP = b.keep, SIGNPOST = b.signpost, PLAYER = b.player, KEEP_ENTRY = b.keepEntry }) })
    -- the economy steps go on for the signpost player
    for _, gate in ipairs(b.gates) do
      insertGate(b, gate)
    end
    -- the signpost player's arrival goes where full housing goes
    core.insertCode(b.arrival, 6, { core.AssemblyLambda([[
      cmp edi, dword [PLAYER]
      jne native
      cmp eax, dword [SIGNPOST]
      je near HOUSING_FULL
    native:
      mov ecx, dword [esi + 0x2110]
    ]], { PLAYER = b.player, SIGNPOST = b.signpost, HOUSING_FULL = b.housingFull }) })
  end)
end

---Installs the signpost campfire. `resetAddress` is the game's reset that runs at every game start.
function campfire.enable(resetAddress)
  local on = patches.apply("Signpost campfire in scenario missions", function()
    local b = resolve(resetAddress)
    if b == nil then return false end
    install(b)
    bindings = b
  end)
  if on then
    patches.apply(KEEP_TESTS_FEATURE, function()
      bindings.keepTests = resolveKeepTests(bindings)
      return bindings.keepTests ~= nil
    end)
  end
  return on
end

---The keep tests' gates go in when a mission first sets the signpost campfire; until then the
---tests stay as the game has them for extensions that bind them.
local function installKeepTests(b)
  if b.keepTests == nil or b.keepTestsInstalled then return end
  b.keepTestsInstalled = true
  patches.apply(KEEP_TESTS_FEATURE, function()
    patches.guarded(b.keepTests, function()
      for _, gate in ipairs(b.keepTests) do
        insertGate(b, gate)
      end
    end)
  end)
end

local function off()
  core.writeInteger(bindings.signpost, 0)
  core.writeInteger(bindings.player, 0)
  core.writeInteger(bindings.keepEntry, 0)
end

---The signpost nearest `x`, `y`, or nil.
local function nearestSignpost(x, y)
  local b = bindings
  local best, bestDistance = nil, nil
  for id = 1, core.readInteger(b.buildingCount) - 1 do
    local building = b.buildings + id * BUILDING_SIZE
    if core.readSmallInteger(building + BUILDING_TYPE) == TYPE_SIGNPOST
        and core.readSmallInteger(building + BUILDING_STATE) == STATE_NORMAL then
      local dx = core.readSmallInteger(building + BUILDING_X) - x
      local dy = core.readSmallInteger(building + BUILDING_Y) - y
      local distance = dx * dx + dy * dy
      if bestDistance == nil or distance < bestDistance then
        best, bestDistance = id, distance
      end
    end
  end
  return best
end

---The campfire's seat tiles around `signpost`, as placeKeep places them around a campfire.
local function writeSeats(signpost)
  local b = bindings
  local building = b.buildings + signpost * BUILDING_SIZE
  local x = core.readSmallInteger(building + BUILDING_X)
  local y = core.readSmallInteger(building + BUILDING_Y)
  for k = 0, SEATS - 1 do
    local row = y + core.readInteger(b.seatDy + 8 * k)
    local tile = core.readInteger(b.rowStart + 12 * row) + x + core.readInteger(b.seatDx + 8 * k)
    core.writeInteger(b.seats + 4 * k, tile)
  end
end

---Applies a mission's scenario_campfire `mode` ("signpost" or "keep") for `player` once the map or
---a save of it has loaded (`loaded`: a save, read before the game start's reset). `mission` names
---the mission in the log.
function campfire.apply(mode, player, loaded, mission)
  if bindings == nil then
    if mode == "signpost" then
      log(WARNING, mission .. ": scenario_campfire signpost, and the signpost campfire is switched off")
    end
    return
  end
  off()
  if mode ~= "signpost" then return end
  local b = bindings
  if type(player) ~= "number" or player < 1 or player > MAX_PLAYERS then
    log(WARNING, string.format("%s: no signpost campfire for player %s", mission, tostring(player)))
    return
  end
  local entry = b.campfire0 + player * PLAYER_SIZE
  if core.readInteger(entry + KEEP_FROM_CAMPFIRE) > 0 then
    log(WARNING, mission .. ": the human player has a keep; his campfire stays")
    return
  end
  local stockpile = entry + STOCKPILE_FROM_CAMPFIRE
  if core.readInteger(stockpile) <= 0 then
    log(WARNING, mission .. ": the human player has no stockpile; no signpost campfire")
    return
  end
  local signpost = nearestSignpost(core.readInteger(stockpile + ENTRY_X), core.readInteger(stockpile + ENTRY_Y))
  if signpost == nil then
    log(WARNING, mission .. ": the map has no signpost; no signpost campfire")
    return
  end
  if core.readInteger(entry) ~= signpost then
    local flag = core.readInteger(b.entryFlag)
    b.entryPoint(b.gameState, signpost, player, CAMPFIRE_CATEGORY)
    core.writeInteger(b.entryFlag, flag)
    if core.readInteger(entry) ~= signpost then
      log(WARNING, mission .. ": the tile in front of the signpost is blocked; no signpost campfire")
      return
    end
  end
  writeSeats(signpost)
  core.writeInteger(b.signpost, signpost)
  core.writeInteger(b.player, player)
  core.writeInteger(b.keepEntry, entry + KEEP_FROM_CAMPFIRE)
  core.writeByte(b.keep, loaded and 1 or 0)
  installKeepTests(b)
  log(INFO, string.format("%s: player %d gathers at signpost %d", mission, player, signpost))
end

return campfire
