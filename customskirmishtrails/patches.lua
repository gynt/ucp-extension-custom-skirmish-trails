-- Game code changes for the trail settings file and the per-mission player options:
-- how many missions a trail has, where their buttons are, the year a trail starts in,
-- player names and the human player's lord.
--
-- Every function is found by an AOB that is unique in both Stronghold Crusader.exe and
-- Stronghold_Crusader_Extreme.exe; the patch sites sit at the same offsets inside these
-- functions in both. Each site's bytes are checked before anything is written, so a game
-- version or another module that changed them only switches that one feature off.

local patches = {}

-- The game keeps 50 progress slots per trail in memory, but saves only 30 for the Warchest and
-- the Extreme trail. The button position tables hold 50 / 30 / 30 entries (the Extreme one is
-- padded), and the mission name texts of the three trails meet each other at 50 / 30 / 30.
patches.CAPACITY = { firstEditionTrail = 50, warchestTrail = 30, extremeTrail = 30 }
patches.VANILLA_COUNT = { firstEditionTrail = 50, warchestTrail = 30, extremeTrail = 20 }

local TRAIL_INDEX = { firstEditionTrail = 0, warchestTrail = 1, extremeTrail = 2 }

local FUNCTION_AOBS = {
  open = "A1 ? ? ? ? 56 57 33 FF 83 F8 02 89 3D ? ? ? ? 75 07 68 ? ? ? ?",
  click = "8B 44 24 04 3D E8 03 00 00 55 ? ? ? ? ? ? 83 3D ? ? ? ? 00 ? ? ? ? ? ?",
  win = "55 56 57 BF 03 00 00 00 33 ED 39 3D ? ? ? ? BE 9A 02 00 00 74 14 39 2D ? ? ? ?",
  brief = "81 EC 0C 01 00 00 53 33 DB 38 1D ? ? ? ? 0F 84 ? ? ? ? 56 57 53",
  render = "83 EC 08 F6 05 ? ? ? ? ? 53 55 8B 2D ? ? ? ? 56 57 75 0E 83 0D ? ? ? ? ?",
  setup = "8B 44 24 04 8B 0D ? ? ? ? 8D 04 C0 C1 E0 04 83 F9 02 56 8D B0 ? ? ? ?",
  setup2 = "8B 44 24 04 8B 0D ? ? ? ? 8D 04 C0 55 C1 E0 04 83 F9 02 56 8D A8 ? ? ? ?",
  dates = "53 55 56 57 8B 7C 24 14 85 FF 74 05 83 FF 01 75 0A C7 81 8C 1F 00 00 90 33 00 00",
  startbutton = "8B 0D ? ? ? ? 33 D2 33 C0 83 F9 02 89 15 ? ? ? ? 75 09 83 3D ? ? ? ? 14",
  restart = "8B 44 24 04 83 E8 16 53 56 57 74 7E BF 01 00 00 00 2B C7 0F 85 ? ? ? ?",
  ainames = "56 57 BF ? ? ? ? BE ? ? ? ? 8D 64 24 00 83 BE 70 FF FF FF FF ? ? ? ? ? ?",
  syncnames = "83 EC 08 53 55 56 57 89 4C 24 14 BE 01 00 00 00 C7 44 24 10 ? ? ? ? BB ? ? ? ? BD ? ? ? ?",
  -- stops before +0x1A, where aiSwapper detours the AI part of this function
  lordtype = "8B 44 24 04 83 3C 85 ? ? ? ? FF 75 2F 69 C0",
  configdefaults = "C7 05 ? ? ? ? 90 33 00 00 C7 05 ? ? ? ? F8 34 00 00 C7 05 ? ? ? ? 60 36 00 00",
  -- as a map loads: the year of each of its events that has passed (a repeating invasion's)
  eventyears = "83 EC 10 A1 ? ? ? ? 33 C4 89 44 24 0C 81 3D ? ? ? ? E8 03 00 00 56 57 8B F1 7D 0A",
  -- RenderCurrentMenuView, which calls the prepare function of a menu view that opens
  menuview = "56 8B 35 ? ? ? ? 57 33 FF 3B F7 74 ? 8B FF 8B 46 04 39 05",
  -- the end of the trail's prepare (menu 0x3E) as it reads its first two lines
  endtexts = "6A 00 68 FD 00 00 00 B9 ? ? ? ? C7 05 ? ? ? ? 00 00 00 00 E8 ? ? ? ? 50 E8 ? ? ? ? 83 C4 04 6A 01 68 FD 00 00 00",
  -- the user config writer's rows of the first trail: "push esi / push count / push 4 / push
  -- address / call fwrite"; the other two trails' rows follow (the reader pushes ebp as the count)
  configrows = "56 6A 01 6A 04 68 ? ? ? ? E8 ? ? ? ? 56 6A 01 6A 04 68 ? ? ? ? E8 ? ? ? ? 56 6A 01 6A 04 68 ? ? ? ? E8 ? ? ? ? 83 C4 40 56 6A 01 6A 04 68 ? ? ? ? E8 ? ? ? ? 56 6A 01 6A 04 68 ? ? ? ? E8 ? ? ? ? 56 6A 32 6A 04 68",
}

-- Every hardcoded mission count in the trail screens. "N-1" sites hold the last mission's
-- index, "N" sites the mission count. After a win the "win" sites "cmp row, N-1 / jge" keep the
-- won row as the selected one, and the `finished` one, "cmp row, N-1 / jne / cmp ebx, row / je",
-- then opens the game's end of the trail (menu 0x3E). The trail screen draws "trail finished"
-- while the `finished` "cmp [furthest], N" holds.
local COUNT_SITES = {
  { fn = "open", offset = 0x41, trail = "firstEditionTrail", value = "N-1", bytes = "B8 31 00 00 00", immOffset = 1, immSize = 4, old = 0x31 },
  { fn = "open", offset = 0x53, trail = "warchestTrail", value = "N-1", bytes = "B8 1D 00 00 00", immOffset = 1, immSize = 4, old = 0x1D },
  { fn = "open", offset = 0x65, trail = "extremeTrail", value = "N-1", bytes = "B8 13 00 00 00", immOffset = 1, immSize = 4, old = 0x13 },
  { fn = "click", offset = 0x2B, trail = "firstEditionTrail", value = "N-1", bytes = "83 F8 31", immOffset = 2, immSize = 1, old = 0x31 },
  { fn = "click", offset = 0x52, trail = "firstEditionTrail", value = "N-1", bytes = "83 3D ? ? ? ? 31", immOffset = 6, immSize = 1, old = 0x31 },
  { fn = "click", offset = 0x220, trail = "firstEditionTrail", value = "N", bytes = "83 FA 32", immOffset = 2, immSize = 1, old = 0x32 },
  { fn = "click", offset = 0xAD, trail = "warchestTrail", value = "N-1", bytes = "83 F8 1D", immOffset = 2, immSize = 1, old = 0x1D },
  { fn = "click", offset = 0xD4, trail = "warchestTrail", value = "N-1", bytes = "83 3D ? ? ? ? 1D", immOffset = 6, immSize = 1, old = 0x1D },
  { fn = "click", offset = 0x271, trail = "warchestTrail", value = "N", bytes = "83 FA 1E", immOffset = 2, immSize = 1, old = 0x1E },
  { fn = "click", offset = 0xFF, trail = "extremeTrail", value = "N-1", bytes = "83 F8 13", immOffset = 2, immSize = 1, old = 0x13 },
  { fn = "click", offset = 0x126, trail = "extremeTrail", value = "N-1", bytes = "83 3D ? ? ? ? 13", immOffset = 6, immSize = 1, old = 0x13 },
  { fn = "click", offset = 0x2C0, trail = "extremeTrail", value = "N", bytes = "83 FA 14", immOffset = 2, immSize = 1, old = 0x14 },
  { fn = "win", offset = 0x356, trail = "firstEditionTrail", value = "N-1", bytes = "83 F9 31", immOffset = 2, immSize = 1, old = 0x31 },
  { fn = "win", offset = 0x36C, trail = "firstEditionTrail", value = "N-1", bytes = "83 F9 31", immOffset = 2, immSize = 1, old = 0x31 },
  { fn = "win", offset = 0x37F, trail = "firstEditionTrail", value = "N-1", bytes = "83 F9 31", immOffset = 2, immSize = 1, old = 0x31, finished = true },
  { fn = "win", offset = 0x2F4, trail = "warchestTrail", value = "N-1", bytes = "83 FF 1D", immOffset = 2, immSize = 1, old = 0x1D },
  { fn = "win", offset = 0x30A, trail = "warchestTrail", value = "N-1", bytes = "83 FF 1D", immOffset = 2, immSize = 1, old = 0x1D },
  { fn = "win", offset = 0x31D, trail = "warchestTrail", value = "N-1", bytes = "83 FF 1D", immOffset = 2, immSize = 1, old = 0x1D, finished = true },
  { fn = "win", offset = 0x283, trail = "extremeTrail", value = "N-1", bytes = "83 FA 13", immOffset = 2, immSize = 1, old = 0x13 },
  { fn = "win", offset = 0x299, trail = "extremeTrail", value = "N-1", bytes = "83 FA 13", immOffset = 2, immSize = 1, old = 0x13 },
  { fn = "win", offset = 0x2AC, trail = "extremeTrail", value = "N-1", bytes = "83 FA 13", immOffset = 2, immSize = 1, old = 0x13, finished = true },
  { fn = "brief", offset = 0xE7, trail = "firstEditionTrail", value = "N", bytes = "83 FF 32", immOffset = 2, immSize = 1, old = 0x32 },
  { fn = "brief", offset = 0x93, trail = "warchestTrail", value = "N", bytes = "83 FE 1E", immOffset = 2, immSize = 1, old = 0x1E },
  { fn = "brief", offset = 0x3E, trail = "extremeTrail", value = "N", bytes = "83 FA 14", immOffset = 2, immSize = 1, old = 0x14 },
  { fn = "render", offset = 0x143, trail = "firstEditionTrail", value = "N-1", bytes = "83 FD 31", immOffset = 2, immSize = 1, old = 0x31 },
  { fn = "render", offset = 0x306, trail = "firstEditionTrail", value = "N-1", bytes = "83 FA 31", immOffset = 2, immSize = 1, old = 0x31 },
  { fn = "render", offset = 0x382, trail = "firstEditionTrail", value = "N-1", bytes = "83 FE 31", immOffset = 2, immSize = 1, old = 0x31 },
  { fn = "render", offset = 0x387, trail = "firstEditionTrail", value = "N-1", bytes = "BE 31 00 00 00", immOffset = 1, immSize = 4, old = 0x31 },
  { fn = "render", offset = 0x63C, trail = "firstEditionTrail", value = "N", bytes = "83 3D ? ? ? ? 32", immOffset = 6, immSize = 1, old = 0x32, finished = true },
  { fn = "render", offset = 0x667, trail = "warchestTrail", value = "N-1", bytes = "83 FD 1D", immOffset = 2, immSize = 1, old = 0x1D },
  { fn = "render", offset = 0x7AC, trail = "warchestTrail", value = "N-1", bytes = "83 FA 1D", immOffset = 2, immSize = 1, old = 0x1D },
  { fn = "render", offset = 0x828, trail = "warchestTrail", value = "N-1", bytes = "83 FE 1D", immOffset = 2, immSize = 1, old = 0x1D },
  { fn = "render", offset = 0x82D, trail = "warchestTrail", value = "N-1", bytes = "BE 1D 00 00 00", immOffset = 1, immSize = 4, old = 0x1D },
  { fn = "render", offset = 0xAE3, trail = "warchestTrail", value = "N", bytes = "83 3D ? ? ? ? 1E", immOffset = 6, immSize = 1, old = 0x1E, finished = true },
  { fn = "render", offset = 0xB10, trail = "extremeTrail", value = "N-1", bytes = "83 FD 13", immOffset = 2, immSize = 1, old = 0x13 },
  { fn = "render", offset = 0xC55, trail = "extremeTrail", value = "N-1", bytes = "83 FA 13", immOffset = 2, immSize = 1, old = 0x13 },
  { fn = "render", offset = 0xCD1, trail = "extremeTrail", value = "N-1", bytes = "83 FE 13", immOffset = 2, immSize = 1, old = 0x13 },
  { fn = "render", offset = 0xCD6, trail = "extremeTrail", value = "N-1", bytes = "BE 13 00 00 00", immOffset = 1, immSize = 4, old = 0x13 },
  -- the briefing's Start button: greyed out (draw) and refusing to start (click) when the
  -- selected mission is past the last one
  { fn = "startbutton", offset = 0x15, trail = "extremeTrail", value = "N", bytes = "83 3D ? ? ? ? 14", immOffset = 6, immSize = 1, old = 0x14 },
  { fn = "startbutton", offset = 0x23, trail = "warchestTrail", value = "N", bytes = "83 3D ? ? ? ? 1E", immOffset = 6, immSize = 1, old = 0x1E },
  { fn = "startbutton", offset = 0x30, trail = "firstEditionTrail", value = "N", bytes = "83 3D ? ? ? ? 32", immOffset = 6, immSize = 1, old = 0x32 },
  { fn = "startbutton", offset = 0x99, trail = "extremeTrail", value = "N", bytes = "83 F8 14", immOffset = 2, immSize = 1, old = 0x14 },
  { fn = "startbutton", offset = 0xA8, trail = "warchestTrail", value = "N", bytes = "83 F8 1E", immOffset = 2, immSize = 1, old = 0x1E },
  { fn = "startbutton", offset = 0xB2, trail = "firstEditionTrail", value = "N", bytes = "83 F8 32", immOffset = 2, immSize = 1, old = 0x32 },
  -- restarting a trail mission from the game's menu sets the mission up again the same way
  { fn = "restart", offset = 0x2F3, trail = "extremeTrail", value = "N", bytes = "83 F8 14", immOffset = 2, immSize = 1, old = 0x14 },
  { fn = "restart", offset = 0x31B, trail = "warchestTrail", value = "N", bytes = "83 F8 1E", immOffset = 2, immSize = 1, old = 0x1E },
  { fn = "restart", offset = 0x33F, trail = "firstEditionTrail", value = "N", bytes = "83 F8 32", immOffset = 2, immSize = 1, old = 0x32 },
  -- The date recompute's Extreme loop (five rows a step) and the date of the row it stops at.
  { fn = "dates", offset = 0x47A, trail = "extremeTrail", value = "N", bytes = "83 FE 14", immOffset = 2, immSize = 1, old = 0x14 },
  { fn = "dates", offset = 0x497, trail = "extremeTrail", value = "N", bytes = "83 FE 14", immOffset = 2, immSize = 1, old = 0x14 },
  -- The vanilla code compares the Extreme trail's furthest mission with 30 here, a leftover
  -- that never matched with 20 missions. With a mission count of our own it gets that count.
  { fn = "render", offset = 0xF8C, trail = "extremeTrail", value = "N", bytes = "83 3D ? ? ? ? 1E", immOffset = 6, immSize = 1, old = 0x1E, finished = true },
}

-- Where the trail screen reads each trail's button positions (x at +0, y at +4, 8 bytes each):
-- "mov eax, [edx*8 + table]" in its click handler.
local POSITION_SITES = {
  firstEditionTrail = { fn = "click", offset = 0x1F4, bytes = "8B 04 D5 ? ? ? ?" },
  warchestTrail = { fn = "click", offset = 0x245, bytes = "8B 04 D5 ? ? ? ?" },
  extremeTrail = { fn = "click", offset = 0x294, bytes = "8B 04 D5 ? ? ? ?" },
}

-- The 800 x 600 trail view sits at (112, 84) on the trail's 1024 x 768 background. Positions on
-- the trail screen count from the view's top left corner, so the background spans these.
patches.AREA = { left = -112, top = -84, right = 912, bottom = 684 }

---True when `point` ({ x, y } on the trail screen) lies inside the 800 x 600 view.
function patches.inView(point)
  return point.x >= 0 and point.y >= 0 and point.x <= 800 and point.y <= 600
end

-- The trail screen's menu items (0x50 bytes each: type, x, y, width, height, handler, parameter)
-- start with one naming the click handler, which every item calls with its parameter. The game
-- gives a click to the first item that takes it, so the buttons come before the item that passes
-- clicks on the trail view to the mission click test (parameter 1). Items count from the view's
-- origin; a button's width and height come from its picture.
local MENU_HEADER = "00 00 00 01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 %02X %02X %02X %02X"
local MENU_ITEMS = {
  skirmishMasters = { offset = 0x50, parameter = 99 },
  next = { offset = 0xA0, parameter = 10 },
  chicken = { offset = 0xF0, parameter = 1000 },
  back = { offset = 0x140, parameter = 11 },
  map = { offset = 0x190, parameter = 1 },
}
patches.TRAIL_MENU_MAP_OFFSET = MENU_ITEMS.map.offset
local MENU_ITEM_BYTES = "03 00 00 02 ? ? ? ? ? ? ? ? ? ? ? ? ? ? ? ? ? ? ? ? %02X %02X %02X %02X"
local MENU_ITEM_SIZE = 0x50
local MENU_GROUP_START = 0x01000000
local MENU_STOP = 9
-- the menu items another extension may put ahead of the game's
local MENU_MAX_INSERTED = 8

-- The render code's "mov ecx, [originX] / mov eax, [originY]": the trail view's origin on the
-- screen, ((width - 800) / 2, (height - 600) / 2).
local ORIGIN_SITE = { fn = "render", offset = 0xF5, bytes = "8B 0D ? ? ? ? A1 ? ? ? ?" }

-- The mission click test's box around each position: "sub eax, 10 / sub ecx, 10 / cmp esi, eax /
-- jl miss / add eax, 20 / cmp esi, eax / jg miss / cmp edi, ecx / jl miss / add ecx, 20". The mouse
-- in ESI / EDI counts from the origin of the menu item clicked, the mission is in EDX.
local CLICK_BOX_SITES = {
  firstEditionTrail = { fn = "click", offset = 0x202 },
  warchestTrail = { fn = "click", offset = 0x253 },
  extremeTrail = { fn = "click", offset = 0x2A2 },
}
local CLICK_BOX_BYTES = "83 E8 0A 83 E9 0A 3B F0 7C ? 83 C0 14 3B F0 7F ? 3B F9 7C ? 83 C1 14"
local CLICK_BOX_SIZE = 24
patches.CLICK_HALF = 10

-- Each trail's copy of the render code draws the selected mission's title (number and name), its
-- year line and then the trail's date, each text at the view's origin plus a fixed offset: title at
-- the title's first "mov reg, [originY]", year at the year line's first, date at the date's first,
-- done at "mov ecx, textWriter" before the date's last draw. The game's places: the mission number
-- at (10, 16), the year at (16, 48), the month ending at (690, 16).
local TEXT_SITES = {
  firstEditionTrail = { title = { 0x3F8, "A1 ? ? ? ?" }, year = { 0x4A9, "8B 15 ? ? ? ?" },
    date = { 0x548, "8B 15 ? ? ? ?" }, done = { 0x632, "B9 ? ? ? ?" } },
  warchestTrail = { title = { 0x89E, "8B 0D ? ? ? ?" }, year = { 0x950, "A1 ? ? ? ?" },
    date = { 0x9EF, "8B 15 ? ? ? ?" }, done = { 0xAD9, "B9 ? ? ? ?" } },
  extremeTrail = { title = { 0xD47, "8B 0D ? ? ? ?" }, year = { 0xDF9, "A1 ? ? ? ?" },
    date = { 0xE98, "8B 15 ? ? ? ?" }, done = { 0xF82, "B9 ? ? ? ?" } },
}
-- The same copies draw the mission number, the year and the era after the year with the text
-- writer (thiscall: number or text, x, y, align, color, font, append, 0; ret 0x20): "mov ecx,
-- textWriter / mov [..], 1 / call drawNumber", "push x / mov ecx, textWriter / call drawNumber" and
-- "mov ecx, textWriter / call drawString". Each site ends with its call. drawNumber writes the number
-- as text and ends with "call drawString / pop esi / ret 0x20", passing on its other arguments.
local TITLE_DRAW_SITES = {
  firstEditionTrail = { number = 0x422, year = 0x4E6, era = 0x53E },
  warchestTrail = { number = 0x8C8, year = 0x98D, era = 0x9E5 },
  extremeTrail = { number = 0xD71, year = 0xE36, era = 0xE8E },
}
local TITLE_DRAW_BYTES = {
  number = "B9 ? ? ? ? C7 05 ? ? ? ? 01 00 00 00 E8 ? ? ? ?",
  year = "50 B9 ? ? ? ? E8 ? ? ? ?",
  era = "B9 ? ? ? ? E8 ? ? ? ?",
}
local DRAW_NUMBER_PASS = { offset = 0x39, bytes = "E8 ? ? ? ? 5E C2 20 00" }
patches.TITLE_ANCHOR = { x = 10, y = 16 }
patches.YEAR_ANCHOR = { x = 16, y = 48 }
patches.DATE_ANCHOR = { x = 690, y = 16 }

-- All trails draw "trail finished" (text 0xF2 line 6) at the view's origin + (220, 574): "add eax,
-- 574 / push eax / add ecx, 220".
local FINISHED_SITE = { fn = "render", offset = 0xFAD, bytes = "05 3E 02 00 00 50 81 C1 DC 00 00 00" }
patches.FINISHED_ANCHOR = { x = 220, y = 574 }

-- The hover callback before the click handler draws text 0x100, line 0 or 1, in font 0x12.
local CHICKEN_HOVER_SITE = { fn = "click", offset = -0x4D,
  bytes = "05 47 02 00 00 6A 01 81 C1 90 01 00 00 83 3D ? ? ? ? 00 50 51 B9 ? ? ? ? 7E 18 6A 00 68 00 01 00 00" }
local CHICKEN_HOVER_SIZE = 13
local CHICKEN_TEXT_MANAGER_OFFSET = 0x17
patches.CHICKEN_HOVER_ANCHOR = { x = 400, y = 583 }

-- The first trail's marker drawing moves mission 35's flag 30 pixels left at one screen size
-- ("cmp ebp, 0x22"). With positions of our own that shift is wrong, so it is switched off.
local FIRST_TRAIL_FLAG_SHIFT_SITES = {
  { fn = "render", offset = 0x154, bytes = "83 FD 22" },
  { fn = "render", offset = 0x205, bytes = "83 FD 22" },
}

-- Opening the trail screen clamps the selected Extreme mission into the Warchest's slot
-- ("mov [warchestSelected], eax"), a vanilla slip. With more Extreme missions it matters.
local EXTREME_CLAMP_SITE = { fn = "open", offset = 0x72, bytes = "A3 ? ? ? ?" }
local EXTREME_SELECTED_SITE = { fn = "click", offset = 0x108, bytes = "A3 ? ? ? ?" }

-- The Extreme mission table holds 20 entries of 144 bytes and other data follows it, so for
-- more missions it moves to memory of our own: "lea esi/ebp, [eax + extremeTable]".
local EXTREME_TABLE_SITES = {
  { fn = "setup", offset = 0x1C, bytes = "8D B0 ? ? ? ?" },
  { fn = "setup2", offset = 0x1D, bytes = "8D A8 ? ? ? ?" },
}
local MISSION_SIZE = 144

-- Start dates, in months: the function that recomputes every trail's mission dates sets the
-- first trail to 13200 (1100 AD) and the Warchest and the Extreme trail both to 13560 (1130 AD,
-- through eax); the user config reader has its own defaults for a missing config.
local DATES_FIRST_SITE = { fn = "dates", offset = 0x11, bytes = "C7 81 8C 1F 00 00 90 33 00 00", immOffset = 6 }
local DATES_WARCHEST_SITE = { fn = "dates", offset = 0x1D, bytes = "B8 F8 34 00 00", immOffset = 1 }
local DATES_EXTREME_SITE = { fn = "dates", offset = 0x38, bytes = "89 81 D8 22 00 00" }
local VANILLA_START_MONTHS = { firstEditionTrail = 13200, warchestTrail = 13560, extremeTrail = 13560 }
patches.VANILLA_START_MONTHS = VANILLA_START_MONTHS
-- The same function adds 1200 months (mov ebx, 1200) to a trail's date for each mission a chicken
-- skipped; each trail's part starts with "lea eax, [ecx + scores]".
local CHICKEN_MONTHS_SITES = {
  firstEditionTrail = { fn = "dates", offset = 0x52, bytes = "8D 81 FC 1D 00 00" },
  warchestTrail = { fn = "dates", offset = 0x1B8, bytes = "8D 81 A4 1F 00 00" },
  extremeTrail = { fn = "dates", offset = 0x356, bytes = "8D 81 48 21 00 00" },
}
-- A map's dates, in eventyears: "cmp [startYear], 1000" (the map's start year and month, 0x80 into
-- the map's state), "cmp [state + 0x5AC], edi" (its number of events), "mov [state + 0x14540], eax"
-- (a copy of its start year), "lea eax, [state + 0x5B4]" (the events from 0x5B0, 0xE4 bytes each:
-- month, year, type; an invasion (type 1) keeps a copy of its year at 0x7C, 0 when none), "mov ecx,
-- [year]" and "mov ecx, [month]" (the game's date, compared with each event's).
local MAP_DATE_SITES = {
  start = { fn = "eventyears", offset = 0xE, bytes = "81 3D ? ? ? ? E8 03 00 00" },
  count = { fn = "eventyears", offset = 0x78, bytes = "39 BE AC 05 00 00" },
  copy = { fn = "eventyears", offset = 0x7E, bytes = "89 86 40 45 01 00" },
  events = { fn = "eventyears", offset = 0x86, bytes = "8D 86 B4 05 00 00" },
  year = { fn = "eventyears", offset = 0x92, bytes = "8B 0D ? ? ? ? 3B CA" },
  month = { fn = "eventyears", offset = 0x9E, bytes = "8B 0D ? ? ? ? 3B 48 FC" },
  stride = { fn = "eventyears", offset = 0xC6, bytes = "05 E4 00 00 00" },
}
local MAP_STATE = { start = 0x80, count = 0x5AC, copy = 0x14540, events = 0x5B0, stride = 0xE4, invasionYear = 0x7C,
  buildings = 0x15C }
-- eventyears ends with "mov ecx, esi / call commitBuildingAvailability" (thiscall on the map's
-- state), which turns the map's building availability (map section 1073 at `buildings`: a short per
-- building, nonzero when it can be built) into the build menu's flags.
local COMMIT_BUILDINGS_SITE = { fn = "eventyears", offset = 0xD3, bytes = "8B CE E8 ? ? ? ?" }
local INVASION = 1
-- The trail's Start: "mov ecx, [selected*4 + missionDates] / mov [missionStart], ecx" for each trail
-- (a win counts the mission's months from missionStart), and the game's date and
-- start date set from the selected mission's: "mov [year], eax / mov [month], edx / mov [startYear],
-- eax / mov [startMonth], edx".
local MISSION_DATE_SITES = {
  firstEditionTrail = { fn = "setup", offset = 0x21D, bytes = "8B 0C 8D ? ? ? ? 89 0D" },
  warchestTrail = { fn = "setup", offset = 0x1FA, bytes = "8B 0C 95 ? ? ? ? 89 0D" },
  extremeTrail = { fn = "setup", offset = 0x1D1, bytes = "8B 0C 85 ? ? ? ? 89 0D" },
}
local GAME_DATE_SITE = { fn = "setup", offset = 0x238, bytes = "A3 ? ? ? ? 89 15 ? ? ? ? A3 ? ? ? ? 89 15 ? ? ? ?" }
local scenarioDates = nil -- { missions, starts, year, month, startYear, startMonth, state } once bound
-- A win stores the months the mission took: "sub eax, [missionStart]" (the date now minus the
-- mission's trail date), then "mov reg, [row*4 + monthsTaken]".
local MONTHS_TAKEN_SITES = {
  firstEditionTrail = { fn = "win", offset = 0x223, bytes = "2B 05 ? ? ? ? 8B 2C 8D ? ? ? ?" },
  warchestTrail = { fn = "win", offset = 0x1FF, bytes = "2B 05 ? ? ? ? 8B 0C BD ? ? ? ?" },
  extremeTrail = { fn = "win", offset = 0x1DA, bytes = "2B 05 ? ? ? ? 8B 0C 95 ? ? ? ?" },
}
-- eventyears sets a map's start year below 1000 to 1181, so every date played is at least 12000
-- months: months taken of this many or more are a date counted from 0, not a mission's months.
patches.DATE_MONTHS = 12000

-- The end of the loop that gives every AI player its name ("cmp esi, end / jl loop").
local AINAMES_EXIT_SITE = { fn = "ainames", offset = 0x30D, bytes = "81 FE ? ? ? ? 0F 8C F7 FC FF FF 5F 5E C3" }
local AINAMES_LOOP_OFFSET = 0x10
-- setup2 builds the players of the mission briefing; this is where it calls the naming loop.
local BRIEFING_NAMES_CALL = { fn = "setup2", offset = 0xF0, bytes = "E8 ? ? ? ?" }

-- The briefing draws the crusader shield of interface_icons2 (gm 46) for the crusader start mode
-- only: "cmp [startMode], 2", "jne" past the drawing, ..., "push 604", "push 46", "call picture".
local START_MODE_CHECK_SITE = { fn = "brief", offset = 0x462, bytes = "39 3D ? ? ? ? 75 29" }
local START_MODE_SKIP = 8 + 0x29
local START_MODE_FRAME_SITE = { fn = "brief", offset = 0x482, bytes = "68 5C 02 00 00 6A 2E" }
-- The skirmish menu's start mode buttons in gm 46, highlighted, as the draw routine counts frames
-- (from 1): normal (sword), crusader (crossed swords), deathmatch (skull).
local START_MODE_FRAMES = { 685, 688, 691 }

-- The briefing lists its lords sorted by team and draws the team separator before a lord whose
-- team is higher than the last one's. It keeps the lords' teams in the order it lists the lords
-- ("mov ecx, [esi*4 + teams]", "mov [esp + edi*4 + 0x2C], ecx") but reads them back by player
-- slot ("mov eax, [esp + esi*4 + 0x28]", "cmp eax, [esp + 0x28]"), so a free slot before a lord
-- moves the separator. The game mode ("mov eax, [mode]") is 1 in a multiplayer game.
local BRIEFING_MODE_SITE = { fn = "brief", offset = 0x839, bytes = "A1 ? ? ? ?" }
local BRIEFING_TEAMS_SITE = { fn = "brief", offset = 0x905, bytes = "8B 0C B5 ? ? ? ? 89 4C BC 2C" }
local BRIEFING_SEPARATOR_SITE = { fn = "brief", offset = 0x9EC, bytes = "8B 44 B4 28 3B 44 24 28" }

-- A mission index no trail has.
local NO_ROW = 0x7F

local NAME_STRIDE = 0xFA
local SHORT_NAME_STRIDE = 0x5A

local state = {
  namesHookInstalled = false,
  originalLord = nil,
}

---`aob` (as for utils.AOBExtract) without its capture marks, as core.scanForAOB and core.matchesAOB take it.
function patches.plain(aob)
  return (aob:gsub("[I@]%(", ""):gsub("%)", ""))
end

local matchesByPattern = {}

---The address of `pattern`, or nil if it is not found.
function patches.find(pattern)
  if matchesByPattern[pattern] == nil then
    local ok, address = pcall(core.AOBScan, pattern)
    matchesByPattern[pattern] = ok and address
  end
  return matchesByPattern[pattern] or nil
end

---Capture only at the found match.
function patches.extract(pattern)
  local address = patches.find(patches.plain(pattern))
  if address ~= nil then
    return utils.AOBExtract(pattern, address, address)
  end
end

---Report an unavailable feature at the installation boundary.
function patches.apply(feature, install, ...)
  local ok, result = pcall(install, ...)
  if not ok or result == false then
    log(ERROR, feature .. " is off.")
    if not ok then log(WARNING, tostring(result)) end
    return false
  end
  return true, result
end

local function locate(name)
  return patches.find(FUNCTION_AOBS[name])
end

---True when the bytes at `address` match `pattern` ("8B 04 D5 ? ? ? ?").
local function matches(address, pattern)
  return core.matchesAOB(pattern, address)
end

---The address of a patch site, or nil (with a warning) when its bytes are not what we expect.
local function siteAddress(site, purpose)
  local base = locate(site.fn)
  if base == nil then
    return nil
  end
  local address = base + site.offset
  if not matches(address, site.bytes) then
    log(WARNING, string.format("unexpected game code for %s at 0x%X; that part is disabled",
      purpose, address))
    return nil
  end
  return address
end

patches.matches = matches
patches.siteAddress = siteAddress
patches.functionAddress = locate

---Runs `install`, which patches the game code at `sites` ({ address, size } each). When it fails,
---every site gets its original bytes back and the error is raised again.
function patches.guarded(sites, install)
  local originals = {}
  for index, site in ipairs(sites) do
    originals[index] = core.readBytes(site.address, site.size)
  end
  local ok, err = pcall(install)
  if ok then
    return
  end
  for index, site in ipairs(sites) do
    if not pcall(core.writeCode, site.address, originals[index]) then
      err = string.format("%s; the game code at 0x%X could not be restored", tostring(err), site.address)
    end
  end
  error(err, 0)
end

-- The trail briefing ("brief", one read per trail and a second for the first trail) and the trail
-- screen ("render", one per trail) read the selected mission's name: "push 0xF5 / [mov ecx,
-- textManager] / call getText" (thiscall, the text's group and slot, ret 8). The game's map lists
-- name its own maps with the same texts.
local NAME_READ_SITES = {
  { fn = "brief", offset = 0x4E5, bytes = "68 F5 00 00 00 E8 ? ? ? ?", call = 5 },
  { fn = "brief", offset = 0x5F2, bytes = "68 F5 00 00 00 E8 ? ? ? ?", call = 5 },
  { fn = "brief", offset = 0x6F7, bytes = "68 F5 00 00 00 E8 ? ? ? ?", call = 5 },
  { fn = "brief", offset = 0x80B, bytes = "68 F5 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 10 },
  { fn = "render", offset = 0x48F, bytes = "68 F5 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 10 },
  { fn = "render", offset = 0x936, bytes = "68 F5 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 10 },
  { fn = "render", offset = 0xDDF, bytes = "68 F5 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 10 },
}

-- The end of the trail (menu 0x3E) copies its five lines, text 0xFD slots 0 to 4, as it opens:
-- "push slot / push 0xFD / mov ecx, textManager / [mov [lines], 0] / call getText".
local END_TEXT_SITES = {
  { fn = "endtexts", offset = 0x00, bytes = "6A 00 68 FD 00 00 00 B9 ? ? ? ? C7 05 ? ? ? ? 00 00 00 00 E8 ? ? ? ?", call = 0x16 },
  { fn = "endtexts", offset = 0x24, bytes = "6A 01 68 FD 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 0x0C },
  { fn = "endtexts", offset = 0x3E, bytes = "6A 02 68 FD 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 0x0C },
  { fn = "endtexts", offset = 0x58, bytes = "6A 03 68 FD 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 0x0C },
  { fn = "endtexts", offset = 0x72, bytes = "6A 04 68 FD 00 00 00 B9 ? ? ? ? E8 ? ? ? ?", call = 0x0C },
}

---Makes the getText calls of `sites` read their text from `names`: `slots` addresses by text slot
---of texts in the game's encoding, 0 for the game's own text.
local function redirectTexts(sites, purpose, names, slots)
  local calls, getText = {}, nil
  for index, site in ipairs(sites) do
    local address = siteAddress(site, purpose)
    if address == nil then return false end
    local call = address + site.call
    local target = call + 5 + core.readInteger(call + 1)
    if getText ~= nil and target ~= getText then
      log(WARNING, string.format("unexpected game code for %s at 0x%X", purpose, call))
      return false
    end
    getText = target
    calls[index] = { address = call, size = 5 }
  end
  -- the text of the slot when there is one, otherwise the game's text
  local code = {
    0x8B, 0x44, 0x24, 0x08,       -- mov eax, [esp + 8] (the slot)
    0x3D, core.itob(slots),       -- cmp eax, slots
    0x73, 0x0E,                   -- jae game
    0x8B, 0x04, 0x85, core.itob(names), -- mov eax, [eax*4 + names]
    0x85, 0xC0,                   -- test eax, eax
    0x74, 0x03,                   -- jz game
    0xC2, 0x08, 0x00,             -- ret 8
    0xE9,                         -- game: jmp getText
  }
  local size = core.calculateCodeSize(code) + 4
  local stub = core.allocateCode(size)
  table.insert(code, core.itob(core.getRelativeAddress(stub + size - 5, getText, -5)))
  core.writeCode(stub, code)
  patches.guarded(calls, function()
    for _, call in ipairs(calls) do
      core.writeCodeInteger(call.address + 1, core.getRelativeAddress(call.address, stub, -5))
    end
  end)
end

---Makes the trail briefing and the trail screen read the missions' names from `names`: `slots`
---addresses by text slot of names in the game's encoding, 0 for the game's own text.
function patches.redirectMissionNames(names, slots)
  return redirectTexts(NAME_READ_SITES, "the trail's mission names", names, slots)
end

patches.END_TEXT_LINES = #END_TEXT_SITES

---Makes the end of the trail read its lines from `lines`: per line the address of a text in the
---game's encoding, 0 for the game's own text.
function patches.redirectEndTexts(lines)
  return redirectTexts(END_TEXT_SITES, "the end of the trail's texts", lines, patches.END_TEXT_LINES)
end

patches.NATIVE_CHICKENS = 3
local chickenTable = nil

---The trail screen starts its chicken tally at 3 and subtracts a token for each
---skipped mission. Supply the configured budget before that native tally.
function patches.setChickenBudgets(budgets)
  if next(budgets) == nil then return end
  local site = siteAddress({
    fn = "open", offset = 0x93,
    bytes = "BA 03 00 00 00 89 15 ? ? ? ? 75 2A 8B 0D ? ? ? ? 33 C0",
  }, "the trails' chicken budgets")
  if site == nil then return false end
  local tableAddress = core.allocate(12, true)
  for index = 0, 2 do
    core.writeInteger(tableAddress + index * 4, budgets[index] or patches.NATIVE_CHICKENS)
  end
  -- EAX holds the trail selector. Keep the flags from cmp eax, edi for the native jne.
  patches.guarded({ { address = site, size = 5 } }, function()
    core.insertCode(site, 5, {
      0x9C,                                      -- pushfd
      0xBA, 0x03, 0x00, 0x00, 0x00,              -- mov edx, 3
      0x83, 0xF8, 0x02,                          -- cmp eax, 2
      0x0F, 0x87, core.relTo("done", -4),        -- ja done
      0x8B, 0x14, 0x85, core.itob(tableAddress), -- mov edx, [eax*4 + tableAddress]
      "done",
      0x9D,                                      -- popfd
    })
  end)
  chickenTable = tableAddress
end

---Adds `count` tokens to the budget of trail `index` (0-2) that setChickenBudgets set; false when
---it set none.
function patches.addChickens(index, count)
  if chickenTable == nil then
    return false
  end
  local address = chickenTable + index * 4
  core.writeInteger(address, core.readInteger(address) + count)
  return true
end

local function writeImmediate(address, size, value)
  if size == 1 then
    core.writeCodeByte(address, value)
  else
    core.writeCodeInteger(address, value)
  end
end

---The address of the button position table of `trailName` (x, y pairs of 4-byte integers).
function patches.positionTable(trailName)
  local address = siteAddress(POSITION_SITES[trailName], trailName .. " button positions")
  if address == nil then
    return nil
  end
  return core.readInteger(address + 3)
end

---The addresses of the trail view's origin on the screen ({ x, y }), or nil.
function patches.viewOrigin()
  local site = siteAddress(ORIGIN_SITE, "the trail screen's origin")
  return site and { x = core.readInteger(site + 2), y = core.readInteger(site + 7) } or nil
end

local function menuHeader()
  local click = locate("click")
  return click and patches.find(MENU_HEADER:format(table.unpack(core.itob(click))))
end

---The trail screen's Menu, whose first field points to its menu items, or nil. Its constructor
---call at start is "push items / mov ecx, menu".
function patches.trailMenuStruct()
  local header = menuHeader()
  local site = header and patches.find(string.format("68 %02X %02X %02X %02X B9 ? ? ? ?", table.unpack(core.itob(header))))
  return site and core.readInteger(site + 6)
end

-- The trail screen's first item in the menu item array at `array` and its slot, or nil.
local function trailMenuHeader(array)
  for slot = 0, MENU_MAX_INSERTED do
    local header = array + slot * MENU_ITEM_SIZE
    if core.readInteger(header) == MENU_GROUP_START and core.readInteger(header + 20) == locate("click") then
      return header, slot
    end
  end
end

---Points the addresses of `items` (from trailMenu) at the trail screen's menu items in the array at
---`array`, which items were inserted into ahead of the game's, keeping their game values.
function patches.moveTrailMenu(items, array)
  local header = trailMenuHeader(array)
  if header == nil then return false end
  for name, item in pairs(MENU_ITEMS) do items[name].address = header + item.offset end
  return true
end

---The editor's Edit button in the menu item array at `array`, as { address }, or nil. The editor
---puts a stop item, its group start and Edit right ahead of the trail screen's items.
function patches.editButton(array)
  local header, slot = trailMenuHeader(array)
  if header == nil or slot < 3 then return nil end
  local stop = header - 3 * MENU_ITEM_SIZE
  if core.readInteger(stop) ~= MENU_STOP or core.readInteger(stop + MENU_ITEM_SIZE) ~= MENU_GROUP_START then return nil end
  return { address = header - MENU_ITEM_SIZE }
end

---The trail screen's menu items by name (map, chicken, back, next, skirmishMasters), each
---{ address, x, y, width, height } with the game's values, or nil.
function patches.trailMenu()
  local header = menuHeader()
  if header == nil then return nil end
  local items = {}
  for name, item in pairs(MENU_ITEMS) do
    local address = header + item.offset
    if not matches(address, MENU_ITEM_BYTES:format(table.unpack(core.itob(item.parameter)))) then return nil end
    items[name] = { address = address, x = core.readInteger(address + 4), y = core.readInteger(address + 8),
      width = core.readInteger(address + 12), height = core.readInteger(address + 16) }
  end
  return items
end

---Places menu item `item` (from trailMenu) at `x`, `y`, and gives it `width` x `height` when set.
function patches.placeMenuItem(item, x, y, width, height)
  core.writeInteger(item.address + 4, x)
  core.writeInteger(item.address + 8, y)
  if width ~= nil then
    core.writeInteger(item.address + 12, width)
    core.writeInteger(item.address + 16, height)
  end
end

---Gives `trailName`'s mission click test a box of its own per mission; returns the box table
---(4-byte left, top and size per mission: a mission is hit from position - left to position - left
---+ size, measured from the clicked item's origin), first the game's box.
function patches.ownClickBoxes(trailName)
  local site = siteAddress({ fn = CLICK_BOX_SITES[trailName].fn, offset = CLICK_BOX_SITES[trailName].offset,
    bytes = CLICK_BOX_BYTES }, trailName .. " mission clicks")
  if site == nil then return nil end
  -- "jl miss": the next mission
  local miss = site + 10 + core.readByte(site + 9)
  local capacity = patches.CAPACITY[trailName]
  local boxes = core.allocate(12 * capacity, true)
  for index = 0, capacity - 1 do
    patches.setClickBox(boxes, trailName, index, patches.CLICK_HALF, 0, 0)
  end
  patches.guarded({ { address = site, size = CLICK_BOX_SIZE } }, function()
    core.insertCode(site, CLICK_BOX_SIZE, { core.AssemblyLambda([[
      sub eax, dword [edx*4 + LEFT]
      sub ecx, dword [edx*4 + TOP]
      cmp esi, eax
      jl near MISS
      add eax, dword [edx*4 + SIZE]
      cmp esi, eax
      jg near MISS
      cmp edi, ecx
      jl near MISS
      add ecx, dword [edx*4 + SIZE]
    ]], { LEFT = boxes, TOP = boxes + 4 * capacity, SIZE = boxes + 8 * capacity, MISS = miss }) })
  end)
  return boxes
end

---A mission click box of `half` pixels around mission `index`'s position, for clicks measured from
---a menu item at (itemX, itemY) on the trail view.
function patches.setClickBox(boxes, trailName, index, half, itemX, itemY)
  local capacity = patches.CAPACITY[trailName]
  core.writeInteger(boxes + 4 * index, half + itemX)
  core.writeInteger(boxes + 4 * (capacity + index), half + itemY)
  core.writeInteger(boxes + 4 * (2 * capacity + index), 2 * half)
end

---Lets `trailName`'s trail screen draw its title, date and year line moved by the offsets at the
---returned address (4-byte title x, title y, date x, date y, year x, year y; 0 at first), or nil;
---then true when the year line has a place of its own, false when it moves with the title.
function patches.shiftTrailTexts(trailName, origin)
  local sites = {}
  for name, site in pairs(TEXT_SITES[trailName]) do
    local size = select(2, site[2]:gsub("%S+", ""))
    local address = siteAddress({ fn = "render", offset = site[1], bytes = site[2] }, trailName .. " title and date")
    if address ~= nil and (name == "done" or core.readInteger(address + size - 4) == origin.y) then
      sites[name] = { address = address, size = size }
    elseif address ~= nil then
      log(WARNING, "unexpected game code for " .. trailName .. " title and date")
    end
    if sites[name] == nil and name ~= "year" then return nil end
  end
  local shifts = core.allocate(24, true)
  local code = {
    title = "mov eax, dword [SHIFTS]\nadd dword [ORIGIN_X], eax\nmov eax, dword [SHIFTS + 4]\nadd dword [ORIGIN_Y], eax",
    year = "mov eax, dword [SHIFTS + 16]\nsub eax, dword [SHIFTS]\nadd dword [ORIGIN_X], eax\n"
      .. "mov eax, dword [SHIFTS + 20]\nsub eax, dword [SHIFTS + 4]\nadd dword [ORIGIN_Y], eax",
    date = "mov eax, dword [SHIFTS + 8]\nsub eax, dword [YEAR]\nadd dword [ORIGIN_X], eax\n"
      .. "mov eax, dword [SHIFTS + 12]\nsub eax, dword [YEAR + 4]\nadd dword [ORIGIN_Y], eax",
    done = "mov eax, dword [SHIFTS + 8]\nsub dword [ORIGIN_X], eax\nmov eax, dword [SHIFTS + 12]\nsub dword [ORIGIN_Y], eax",
  }
  local guardedSites = {}
  for _, site in pairs(sites) do table.insert(guardedSites, site) end
  patches.guarded(guardedSites, function()
    for name, site in pairs(sites) do
      core.insertCode(site.address, site.size, { core.AssemblyLambda("pushfd\npush eax\n" .. code[name] .. "\npop eax\npopfd",
        { SHIFTS = shifts, YEAR = sites.year and shifts + 16 or shifts, ORIGIN_X = origin.x, ORIGIN_Y = origin.y }) },
        nil, "after")
    end
  end)
  return shifts, sites.year ~= nil
end

local function callTarget(call)
  return select(2, utils.AOBExtract("@(E8 ? ? ? ?)", call, call))
end

---The calls in `trailName`'s render code that draw the mission number, the year and the era
---({ number, year, era }), drawNumber and drawString; nil when the game code differs. Found once per
---trail, before the year line and the labels redirect these calls.
local titleDrawsFound = {}
local function titleDraws(trailName)
  local found = titleDrawsFound[trailName]
  if found ~= nil then return found.calls, found.drawNumber, found.drawString end
  local calls = {}
  for name, offset in pairs(TITLE_DRAW_SITES[trailName]) do
    local bytes = TITLE_DRAW_BYTES[name]
    local site = siteAddress({ fn = "render", offset = offset, bytes = bytes }, trailName .. " title")
    if site == nil then return nil end
    calls[name] = site + select(2, bytes:gsub("%S+", "")) - 5
  end
  local drawNumber, drawString = callTarget(calls.number), callTarget(calls.era)
  local pass = drawNumber + DRAW_NUMBER_PASS.offset
  if callTarget(calls.year) ~= drawNumber or not matches(pass, DRAW_NUMBER_PASS.bytes)
      or callTarget(pass) ~= drawString then
    log(WARNING, "unexpected game code for " .. trailName .. " title")
    return nil
  end
  titleDrawsFound[trailName] = { calls = calls, drawNumber = drawNumber, drawString = drawString }
  return calls, drawNumber, drawString
end

local function redirectCalls(calls, targets)
  local sites = {}
  for name in pairs(targets) do table.insert(sites, { address = calls[name], size = 5 }) end
  patches.guarded(sites, function()
    for name, target in pairs(targets) do
      core.writeCodeInteger(calls[name] + 1, core.getRelativeAddress(calls[name], target, -5))
    end
  end)
end

---`trailName`'s title shows the text of `labels` (mission number -> UTF-8 text) in place of that
---mission's number; the other missions keep their number.
function patches.labelMissions(trailName, labels)
  local modifier = modules.textResourceModifier
  local calls, drawNumber, drawString = titleDraws(trailName)
  if calls == nil or modifier.TransformText == nil then return false end
  local capacity = patches.CAPACITY[trailName]
  local texts = core.allocate(4 * capacity, true)
  -- the game's text encoding is known once its texts are loaded (afterInit)
  hooks.registerHookCallback("afterInit", function()
    for mission, label in pairs(labels) do
      local text = modifier:TransformText(label)
      local address = core.allocate(#text + 1, true)
      core.writeString(address, text)
      core.writeInteger(texts + 4 * (mission - 1), address)
    end
  end)
  local stub = core.allocateAssembly([[
    mov eax, dword [esp + 4]
    dec eax
    cmp eax, CAPACITY
    jae game
    mov eax, dword [eax*4 + TEXTS]
    test eax, eax
    jz game
    mov dword [esp + 4], eax
    jmp near DRAW_STRING
  game:
    jmp near DRAW_NUMBER
  ]], { CAPACITY = capacity, TEXTS = texts, DRAW_STRING = drawString, DRAW_NUMBER = drawNumber })
  redirectCalls(calls, { number = stub })
end

local yearStubs = nil -- { year, era }: the draws of the year and its era, skipped for year 0

---`trailName`'s title draws no year line for a mission of year 0.
function patches.hideYearZero(trailName)
  local calls, drawNumber, drawString = titleDraws(trailName)
  if calls == nil then return false end
  if yearStubs == nil then
    local noYear = core.allocate(4, true)
    yearStubs = {
      year = core.allocateAssembly([[
        cmp dword [esp + 4], 0
        sete byte [NO_YEAR]
        je skip
        jmp near DRAW_NUMBER
      skip:
        ret 0x20
      ]], { NO_YEAR = noYear, DRAW_NUMBER = drawNumber }),
      era = core.allocateAssembly([[
        cmp byte [NO_YEAR], 0
        jne skip
        jmp near DRAW_STRING
      skip:
        ret 0x20
      ]], { NO_YEAR = noYear, DRAW_STRING = drawString }),
    }
  end
  redirectCalls(calls, yearStubs)
end

---Lets each trail draw "trail finished" where the returned table says (4-byte x and y per trail,
---in the order of TRAIL_INDEX; the game's place at first), or nil. `trailType` is the address of the
---trail shown.
function patches.placeFinishedLine(trailType)
  local site = siteAddress(FINISHED_SITE, "the trail finished line")
  if site == nil then return nil end
  local places = core.allocate(24, true)
  for index = 0, 2 do
    core.writeInteger(places + 8 * index, patches.FINISHED_ANCHOR.x)
    core.writeInteger(places + 8 * index + 4, patches.FINISHED_ANCHOR.y)
  end
  patches.guarded({ { address = site, size = 12 } }, function()
    core.insertCode(site, 12, { core.AssemblyLambda([[
      push edx
      mov edx, dword [TRAIL_TYPE]
      add eax, dword [edx*8 + PLACES + 4]
      add ecx, dword [edx*8 + PLACES]
      pop edx
      push eax
    ]], { TRAIL_TYPE = trailType, PLACES = places }) })
  end)
  return places
end

---Returns the chicken hover text's offsets (4-byte x and y per trail, zero at first) and text manager.
function patches.shiftChickenHover(trailType)
  local site = siteAddress(CHICKEN_HOVER_SITE, "the chicken hover text")
  if site == nil then return nil end
  local textManager = core.readInteger(site + CHICKEN_TEXT_MANAGER_OFFSET)
  local shifts = core.allocate(24, true)
  patches.guarded({ { address = site, size = CHICKEN_HOVER_SIZE } }, function()
    core.insertCode(site, CHICKEN_HOVER_SIZE, { core.AssemblyLambda([[
      push edx
      mov edx, dword [TRAIL_TYPE]
      add eax, dword [edx*8 + SHIFTS + 4]
      add ecx, dword [edx*8 + SHIFTS]
      pop edx
    ]], { TRAIL_TYPE = trailType, SHIFTS = shifts }) }, nil, "after")
  end)
  return shifts, textManager
end

---Preflights and applies the count and button layout together.
function patches.setMissionLayout(trailName, positions, missionTable)
  local count = #positions
  local changedCount = count ~= patches.VANILLA_COUNT[trailName]
  local positionTable = patches.positionTable(trailName)
  if positionTable == nil then return false end
  local edits = {}
  for index, position in ipairs(positions) do
    local address = positionTable + (index - 1) * 8
    table.insert(edits, { address = address, size = 4, value = position.x })
    table.insert(edits, { address = address + 4, size = 4, value = position.y })
  end
  if trailName == "firstEditionTrail" then
    for _, site in ipairs(FIRST_TRAIL_FLAG_SHIFT_SITES) do
      local address = siteAddress(site, "the first trail's flag shift")
      if address == nil then return false end
      table.insert(edits, { address = address + 2, size = 1, value = NO_ROW })
    end
  end
  if changedCount then
    for _, site in ipairs(COUNT_SITES) do
      if site.trail == trailName then
        local address = siteAddress(site, trailName .. " mission count")
        if address == nil then return false end
        table.insert(edits, { address = address + site.immOffset, size = site.immSize,
          value = site.value == "N" and count or count - 1 })
      end
    end
  end
  local clamp, selected, tableSites
  if changedCount and trailName == "extremeTrail" then
    clamp = siteAddress(EXTREME_CLAMP_SITE, "the Extreme trail's selected mission")
    selected = siteAddress(EXTREME_SELECTED_SITE, "the Extreme trail's selected mission")
    if clamp == nil or selected == nil then return false end
    selected = core.readInteger(selected + 1)
    if count > patches.VANILLA_COUNT.extremeTrail then
      if missionTable == nil then return false end
      tableSites = {}
      for _, site in ipairs(EXTREME_TABLE_SITES) do
        local address = siteAddress(site, "the Extreme trail's mission table")
        if address == nil or core.readInteger(address + 2) ~= missionTable then return false end
        table.insert(tableSites, address + 2)
      end
    end
  end

  if clamp ~= nil then
    table.insert(edits, { address = clamp + 1, size = 4, value = selected })
  end
  if tableSites ~= nil then
    local newTable = core.allocate(patches.CAPACITY.extremeTrail * MISSION_SIZE, true)
    for index = 0, patches.CAPACITY.extremeTrail - 1 do
      local source = math.min(index, patches.VANILLA_COUNT.extremeTrail - 1)
      core.copyMemory(newTable + index * MISSION_SIZE, missionTable + source * MISSION_SIZE, MISSION_SIZE)
    end
    missionTable = newTable
    for _, address in ipairs(tableSites) do
      table.insert(edits, { address = address, size = 4, value = missionTable })
    end
  end
  patches.guarded(edits, function()
    for _, edit in ipairs(edits) do
      writeImmediate(edit.address, edit.size, edit.value)
    end
  end)
  if changedCount then log(INFO, string.format("%s has %d missions", trailName, count)) end
  return missionTable or true
end

---The immediates of the count sites of `trailName` that `pick` selects, as edits to `value`; nil
---when one is not found.
local function countEdits(trailName, pick, value)
  local edits = {}
  for _, site in ipairs(COUNT_SITES) do
    if site.trail == trailName and pick(site) then
      -- the immediate, the site's last byte, may hold the trail's mission count already
      local address = siteAddress({ fn = site.fn, offset = site.offset, bytes = (site.bytes:gsub("%x%x$", "?")) },
        trailName .. " end")
      if address == nil then return nil end
      table.insert(edits, { address = address + site.immOffset, size = site.immSize, value = value })
    end
  end
  return edits
end

---Keeps `trailName` open after its last mission is won: the win returns to the trail screen as
---other wins do, without the game's end of the trail, and the screen shows no "trail finished".
function patches.keepTrailOpen(trailName)
  local edits = countEdits(trailName, function(site) return site.finished end, NO_ROW)
  if edits == nil then return false end
  patches.guarded(edits, function()
    for _, edit in ipairs(edits) do
      writeImmediate(edit.address, edit.size, edit.value)
    end
  end)
end

---A function that makes the next win of `trailName` end the trail when its row is `row`: it sets
---the "win" sites to `row`, which hold the last row; nil when the game code is not found.
function patches.bindTrailEnd(trailName)
  local edits = countEdits(trailName, function(site) return site.fn == "win" end)
  if edits == nil then return nil end
  return function(row)
    for _, edit in ipairs(edits) do
      writeImmediate(edit.address, edit.size, row)
    end
  end
end

---The address of the months-taken array of `trailName` (one 4-byte entry per mission: the months
---its win took, -1200 when a chicken skipped it, -1 before it is played), or nil. Read once, before
---guardMonthsTaken changes the site.
local monthsTakenAt = {}
function patches.monthsTaken(trailName)
  if monthsTakenAt[trailName] == nil then
    local site = siteAddress(MONTHS_TAKEN_SITES[trailName], trailName .. " months taken")
    monthsTakenAt[trailName] = site and core.readInteger(site + 9) or false
  end
  return monthsTakenAt[trailName] or nil
end

---For a count below 0, which a scenario map dated before its mission's trail date gives, or of
---DATE_MONTHS or more, a mission's win keeps the months its row holds, or counts 0 months when the
---row was not played or a chicken skipped it.
function patches.guardMonthsTaken()
  local sites = {}
  for trailName, site in pairs(MONTHS_TAKEN_SITES) do
    local address = siteAddress(site, trailName .. " months taken")
    if address == nil or patches.monthsTaken(trailName) == nil then return false end
    table.insert(sites, { address = address, size = 6 })
  end
  patches.guarded(sites, function()
    for _, site in ipairs(sites) do
      local address = site.address
      -- the SIB byte and array of the game's "mov reg, [row*4 + monthsTaken]" after the site
      local row, taken = core.readByte(address + 8) & 0xFF, core.readInteger(address + 9)
      core.insertCode(address, 6, {
        0x2B, 0x05, core.itob(core.readInteger(address + 2)), -- sub eax, [missionStart]
        0x3D, core.itob(patches.DATE_MONTHS),                 -- cmp eax, DATE_MONTHS
        0x72, 0x0D,                                           -- jb +13 (unsigned: 0 to DATE_MONTHS - 1)
        0x8B, 0x04, row, core.itob(taken),                    -- mov eax, [row*4 + monthsTaken]
        0x85, 0xC0,                                           -- test eax, eax
        0x7D, 0x02,                                           -- jge +2
        0x33, 0xC0,                                           -- xor eax, eax
      })
    end
  end)
end

---Sets the date each trail starts in. `dates` maps trail names to a date in months (year * 12 +
---month - 1), or nil to keep the game's own date.
function patches.setStartDates(dates)
  if next(dates) == nil then return end
  local months = {}
  for trailName, vanilla in pairs(VANILLA_START_MONTHS) do
    months[trailName] = dates[trailName] or vanilla
  end

  local first = siteAddress(DATES_FIRST_SITE, "the first trail's start date")
  local warchest = siteAddress(DATES_WARCHEST_SITE, "the Warchest trail's start date")
  local extreme = siteAddress(DATES_EXTREME_SITE, "the Extreme trail's start date")
  local defaults = locate("configdefaults")
  if first == nil or warchest == nil or extreme == nil or defaults == nil then return false end
  local extremeStore = core.AssemblyLambda("mov dword [ecx + YEAR_FIELD], MONTHS", {
    YEAR_FIELD = 0x22D8, MONTHS = months.extremeTrail,
  })
  local sites = {
    { address = first + DATES_FIRST_SITE.immOffset, size = 4 },
    { address = warchest + DATES_WARCHEST_SITE.immOffset, size = 4 },
    { address = extreme, size = 6 },
    { address = defaults, size = 30 },
  }
  patches.guarded(sites, function()
    core.insertCode(extreme, 6, { extremeStore })
    core.writeCodeInteger(first + DATES_FIRST_SITE.immOffset, months.firstEditionTrail)
    core.writeCodeInteger(warchest + DATES_WARCHEST_SITE.immOffset, months.warchestTrail)
    core.writeCodeInteger(defaults + 6, months.firstEditionTrail)
    core.writeCodeInteger(defaults + 16, months.warchestTrail)
    core.writeCodeInteger(defaults + 26, months.extremeTrail)
  end)
  local function date(value)
    return string.format("%d/%d", value % 12 + 1, value // 12)
  end
  log(INFO, string.format("trails start in %s, %s and %s",
    date(months.firstEditionTrail), date(months.warchestTrail), date(months.extremeTrail)))
end

---Binds the dates a scenario mission of each trail in `trails` (trailName -> its start date) starts on;
---`routes` (trailName -> route.lua route) gives the dates of side missions.
function patches.bindScenarioDates(trails, routes)
  local sites = {}
  for name, site in pairs(MAP_DATE_SITES) do
    sites[name] = siteAddress(site, "the dates of scenario missions")
    if sites[name] == nil then return false end
  end
  local game = siteAddress(GAME_DATE_SITE, "the dates of scenario missions")
  if game == nil then return false end
  local missions, starts, taken = {}, {}, {}
  for trailName in pairs(trails) do
    local site = siteAddress(MISSION_DATE_SITES[trailName], "the dates of scenario missions")
    if site == nil then return false end
    missions[trailName] = core.readInteger(site + 3)
    starts[trailName] = core.readInteger(site + 9)
    taken[trailName] = patches.monthsTaken(trailName)
  end
  scenarioDates = {
    missions = missions, starts = starts, taken = taken, routes = routes,
    state = core.readInteger(sites.start + 2) - MAP_STATE.start,
    year = core.readInteger(sites.year + 2), month = core.readInteger(sites.month + 2),
    startYear = core.readInteger(game + 12), startMonth = core.readInteger(game + 18),
  }
end

---Moves the game's date, the start date, the map's start date and its events by the same months,
---so that `trailName` mission `mission`, whose map has just loaded, starts on its trail date and its
---events keep their distance from the start; a win counts its months from that date, as after the
---trail's Start. Nothing for a trail without its own start date.
function patches.moveScenarioDate(trailName, mission)
  local d = scenarioDates
  local dates = d and d.missions[trailName]
  if dates == nil then return end
  local date = core.readInteger(dates + (mission - 1) * 4)
  -- a side mission's row has no trail date: it starts on the latest end date of the missions its
  -- unlock reads, else of its requires: their trail date plus the months their win took
  local r = d.routes[trailName]
  local node = date <= 0 and r and r.rows[mission - 1]
  if node and node.side then
    local taken = d.taken[trailName]
    local followed = node.unlock and #node.unlock.needs > 0 and node.unlock.needs or node.requires
    for _, id in ipairs(followed) do
      local row = r.nodes[id].row
      local months = taken and core.readInteger(taken + row * 4) or -1
      months = (months >= 0 and months < patches.DATE_MONTHS) and months or 0
      date = math.max(date, core.readInteger(dates + row * 4) + months)
    end
  end
  -- a side mission that follows none starts on the latest date of the rows before it
  for row = 1, date <= 0 and mission - 1 or 0 do
    date = math.max(date, core.readInteger(dates + (row - 1) * 4))
  end
  if date <= 0 then return end
  core.writeInteger(d.starts[trailName], date)
  local delta = date - (core.readInteger(d.year) * 12 + core.readInteger(d.month))
  if delta == 0 then return end
  -- moves the month and year at `month`, `year`; the number of years moved
  local function move(month, year)
    local old = core.readInteger(year)
    local months = old * 12 + core.readInteger(month) + delta
    core.writeInteger(month, months % 12)
    core.writeInteger(year, months // 12)
    return months // 12 - old
  end
  move(d.month, d.year)
  move(d.startMonth, d.startYear)
  move(d.state + MAP_STATE.start + 4, d.state + MAP_STATE.start)
  core.writeInteger(d.state + MAP_STATE.copy, core.readInteger(d.state + MAP_STATE.start))
  for index = 0, core.readInteger(d.state + MAP_STATE.count) - 1 do
    local event = d.state + MAP_STATE.events + index * MAP_STATE.stride
    local years = move(event, event + 4)
    local copy = event + MAP_STATE.invasionYear
    if core.readInteger(event + 8) == INVASION and core.readInteger(copy) ~= 0 then
      core.writeInteger(copy, core.readInteger(copy) + years)
    end
  end
end

---The map's building availability (a short per building, map section 1073) and a function that
---applies it to the build menu as the game does when a map loads; nil when its code is not found.
function patches.bindBuildingAvailability()
  local call = siteAddress(COMMIT_BUILDINGS_SITE, "building availability")
  local start = siteAddress(MAP_DATE_SITES.start, "building availability")
  if call == nil or start == nil then return nil end
  local state = core.readInteger(start + 2) - MAP_STATE.start
  local commit = core.exposeCode((call + 7 + core.readInteger(call + 3)) & 0xFFFFFFFF, 1, 1)
  return state + MAP_STATE.buildings, function() commit(state) end
end

---Sets the months a chicken adds to the date of each trail in `months` (trailName -> months).
function patches.setChickenMonths(months)
  local sites = {}
  for trailName in pairs(months) do
    sites[trailName] = siteAddress(CHICKEN_MONTHS_SITES[trailName], trailName .. " chicken months")
    if sites[trailName] == nil then return false end
  end
  local patched = {}
  for _, address in pairs(sites) do
    table.insert(patched, { address = address, size = 6 })
  end
  patches.guarded(patched, function()
    for trailName, address in pairs(sites) do
      core.insertCode(address, 6, { core.AssemblyLambda("mov ebx, MONTHS", { MONTHS = months[trailName] }) },
        nil, "after")
    end
  end)
end

-- Player names ---------------------------------------------------------------------------

-- The native trail setup copies the profile name into the first long name slot.
local PROFILE_NAME_SITE = { fn = "setup", offset = 0x96,
  bytes = "6A 00 B9 ? ? ? ? E8 ? ? ? ? BA ? ? ? ? 8A 08 88 0A 03 C7 03 D7 84 C9 75 F4" }

local function nameArrays()
  if state.names == nil then
    local sync = locate("syncnames")
    if sync == nil then return false end
    -- syncAIPlayerNames: "mov ebx, shortNames[1]" and "mov ebp, names[1]"
    state.names = {
      short = core.readInteger(sync + 0x19) - SHORT_NAME_STRIDE,
      long = core.readInteger(sync + 0x1E) - NAME_STRIDE,
    }
  end
  return state.names
end

function patches.bindScenarioPlayerName()
  local site = siteAddress(PROFILE_NAME_SITE, "the player profile name")
  local arrays = nameArrays()
  if site == nil or not arrays or core.readInteger(site + 13) ~= arrays.long + NAME_STRIDE then return false end
  local getter = callTarget(site + 7)
  -- UserTextHandler::getTextArrayPointer(0) returns the first text field of the handler.
  if not matches(getter, "8B 44 24 04 69 C0 FA 00 00 00 8D 84 08 50 01 00 00 C2 04 00") then return false end
  state.profileName = core.readInteger(site + 3) + core.readInteger(getter + 13)
end

local function writeName(address, text, size)
  local bytes = text
  if #bytes > size - 1 then
    bytes = bytes:sub(1, size - 1)
  end
  core.writeString(address, bytes)
  core.writeByte(address + #bytes, 0)
end

---Writes a mission's names into both name tables, using the profile for an unnamed `humanSlot`.
function patches.applyPlayerNames(entry, humanSlot)
  local arrays = state.names
  if entry == nil or not arrays then return end
  local modifier = modules.textResourceModifier
  for player = 1, 8 do
    local name = entry[string.format("player%d_name", player)]
    local text
    if type(name) == "string" and name ~= "" then
      if modifier.TransformText ~= nil then text = modifier:TransformText(name) end
    elseif player == humanSlot and state.profileName ~= nil then
      text = core.readString(state.profileName)
    end
    if text ~= nil then
      writeName(arrays.long + player * NAME_STRIDE, text, NAME_STRIDE)
      writeName(arrays.short + player * SHORT_NAME_STRIDE, text, SHORT_NAME_STRIDE)
    end
  end
end

-- Lord type ------------------------------------------------------------------------------

local LORD_TYPES = { arab = 1, europ = 0 }

function patches.bindLord()
  local getLordType = locate("lordtype")
  if getLordType == nil or not matches(getLordType + 0x3D, "8B 04 85 ? ? ? ?") then
    return false
  end
  state.lordAddress = core.readInteger(getLordType + 0x40) + 4
end

---The lord type a csv value names: 1 Arabian, 0 European, nil when the value is empty or unknown.
function patches.lordType(value)
  if type(value) ~= "string" then
    return nil
  end
  local key = value:lower():gsub("^%s+", ""):gsub("%s+$", "")
  for prefix, lord in pairs(LORD_TYPES) do
    if key:sub(1, #prefix) == prefix then
      return lord
    end
  end
  if key ~= "" then
    log(WARNING, string.format("unknown player1_lord '%s', use Arab or Europ", value))
  end
  return nil
end

---Gives the human player the lord a mission entry asks for, and puts the player's own lord
---back for missions (and games) that ask for none.
function patches.applyLord(entry)
  local address = state.lordAddress
  if address == nil then
    return
  end
  local lord = entry ~= nil and patches.lordType(entry.player1_lord) or nil
  if lord ~= nil then
    if state.originalLord == nil then
      state.originalLord = core.readInteger(address)
    end
    core.writeInteger(address, lord)
  elseif state.originalLord ~= nil then
    core.writeInteger(address, state.originalLord)
    state.originalLord = nil
  end
end

---The briefing shows the start mode button of the mission's start mode, where it showed the
---crusader shield for the crusader start mode only.
function patches.showStartModeIcons()
  local check = siteAddress(START_MODE_CHECK_SITE, "the start mode picture in the briefing")
  local frame = siteAddress(START_MODE_FRAME_SITE, "the start mode picture in the briefing")
  if check == nil or frame == nil then
    return false
  end
  local startMode = core.readInteger(check + 2)
  local frames = core.allocate(4 * #START_MODE_FRAMES, true)
  for index, value in ipairs(START_MODE_FRAMES) do
    core.writeInteger(frames + 4 * (index - 1), value)
  end
  patches.guarded({ { address = check, size = 8 }, { address = frame, size = 5 } }, function()
    core.insertCode(check, 8, { core.AssemblyLambda([[
      mov ecx, dword [START_MODE]
      dec ecx
      cmp ecx, LAST_FRAME
      ja near SKIP_DRAW
      mov ecx, dword [ecx*4 + FRAMES]
    ]], { START_MODE = startMode, LAST_FRAME = #START_MODE_FRAMES - 1,
      SKIP_DRAW = check + START_MODE_SKIP, FRAMES = frames }) })
    core.writeCode(frame, core.assemble("push ecx\nnop\nnop\nnop\nnop"))
  end)
end

---Outside multiplayer, the briefing's team separator reads each lord's team by player slot.
function patches.separateBriefingTeams()
  local mode = siteAddress(BRIEFING_MODE_SITE, "the team separator in the briefing")
  local teams = siteAddress(BRIEFING_TEAMS_SITE, "the team separator in the briefing")
  local separator = siteAddress(BRIEFING_SEPARATOR_SITE, "the team separator in the briefing")
  if mode == nil or teams == nil or separator == nil then
    return false
  end
  local code = core.AssemblyLambda([[
    mov eax, dword [esp + esi*4 + 0x28]
    cmp dword [GAME_MODE], 1
    je compare
    mov eax, dword [esi*4 + TEAMS]
  compare:
    cmp eax, dword [esp + 0x28]
  ]], { GAME_MODE = core.readInteger(mode + 1), TEAMS = core.readInteger(teams + 3) })
  patches.guarded({ { address = separator, size = 8 } }, function()
    core.insertCode(separator, 8, { code })
  end)
end

---A routine for game code to call that runs `onCall(registers)` in Lua (5 nops the detour sits
---on, ret). At the call, registers.ESP points at the return address into the calling code.
function patches.luaStub(onCall)
  local stub = core.allocateCode({ 0x90, 0x90, 0x90, 0x90, 0x90, 0xC3 })
  core.detourCode(onCall, stub, 5)
  return stub
end

---Calls `onNamed(isTrailBriefing, callerReturn)` every time the game has named its AI players
---(for a mission briefing and when a map starts).
function patches.hookPlayerNaming(onNamed, customNames)
  if state.namesHookInstalled then
    return
  end
  local exit = siteAddress(AINAMES_EXIT_SITE, "player names")
  local briefingCall = siteAddress(BRIEFING_NAMES_CALL, "player names in the briefing")
  if exit == nil or briefingCall == nil then return false end
  if customNames and not nameArrays() then return false end
  local loop = locate("ainames") + AINAMES_LOOP_OFFSET
  local briefingReturn = briefingCall + 5

  local stub = patches.luaStub(function(registers)
    -- stack: [stub return into the cave], saved edi, saved esi, return to the naming loop's caller
    local callerReturn = core.readInteger(registers.ESP + 12)
    local ok, err = pcall(onNamed, callerReturn == briefingReturn, callerReturn)
    if not ok then
      log(WARNING, "player names: " .. tostring(err))
    end
    return registers
  end)

  -- The cmp before the replaced branch supplies the loop condition.
  local jump = exit + 6
  core.insertCode(jump, 6, { core.AssemblyLambda([[
    jl near NAMING_LOOP
    call near ON_NAMED
    pop edi
    pop esi
    ret
  ]], { NAMING_LOOP = loop, ON_NAMED = stub }) })
  state.namesHookInstalled = true
end

-- RenderCurrentMenuView calls the prepare function of the menu view that opens:
-- "mov eax, [esi + 0xC] / call eax", the view in ESI. A view keeps its menu id at +4.
local VIEW_PREPARE_SITE = { fn = "menuview", offset = 0x36, bytes = "8B 46 0C FF D0" }
patches.VIEW_ID_OFFSET = 0x4
local viewListeners = nil

---Calls `listener(view)` as each menu view opens, before the game prepares it (`view`: the view's
---address); false when the game code is not found.
function patches.onViewOpen(listener, purpose)
  if viewListeners == nil then
    local site = siteAddress(VIEW_PREPARE_SITE, purpose)
    if site == nil then return false end
    viewListeners = {}
    core.detourCode(function(registers)
      for _, each in ipairs(viewListeners) do
        each(registers.ESI)
      end
      return registers
    end, site, 5)
  end
  table.insert(viewListeners, listener)
  return true
end

patches.TRAIL_INDEX = TRAIL_INDEX

return patches
