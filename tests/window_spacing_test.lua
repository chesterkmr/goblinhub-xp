-- Run from the repo root: luajit tests/window_spacing_test.lua
-- Sees to it that nothing collides in our windows. Loads the files of GoblinHubXP.toc, brings the tracker and its
-- history into many states with the functions of the addon, takes the edges of everything that the player sees there,
-- and compares each two parts with the least distance between them. Also looks at the first place of the tracker, which
-- has to leave room for another one.
-- The distances and how wide texts are stand in tests/spacing.lua. Never take a number from the addon: a wrong one
-- there has to be found here. Each pair that is too near is named once, with its worst case, and the test stops at the
-- end.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "xp_frames")
local strict = standIns.strict
local toc = standIns.readToc()
local spacing = dofile("tests/spacing.lua")
local measure = spacing.measure

-- The game with the addon in one language. Returns {
--   created: every object of the addon
--   getLineHeight(text), getLines(text): how high its letters are, and how many lines it has and how wide they are
--   character: level, xp, xpMax and rested, for a test to change
--   setSize(word)
--   playSession(session): the tracker takes over this saved session and draws it, nil for the one before
--   playHistory(entries): the history opens with these entries
--   enter(name): the character goes into this dungeon, or out of it for nil
--   openAtFirstPlace(): the tracker opens as if it was never dragged. The history is closed before
--   dropSaved(): as if the player deletes the session whose amounts are still in the tracker
-- } and in the fields xp and xpHistory both windows.
-- isPlain: true for a game in which the tracker does not know its two notes about another dungeon
local function newGame(language, isPlain)
  local game = { sounds = {} }
  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(6000, 3000) -- so that no window is held at an edge
  standIns.addPlaces(game, Own, uiParent)
  local getFontInfo, getLineHeight = standIns.addFonts(Own, spacing.FONT_HEIGHTS)
  local getLines = spacing.addTexts(Own, getLineHeight)
  function Own:SetAtlas(atlas) self.atlas = atlas end
  function Own:GetStatusBarTexture()
    self.filling = self.filling or self:CreateTexture()
    return self.filling
  end

  -- As in own_frames.lua, but it goes only over what has such a handler, because this runs many thousand times.
  local listeners, isListening = {}, {}
  local function addListener(object)
    if not isListening[object] and (object.scripts.OnShow or object.scripts.OnHide) then
      isListening[object] = true
      table.insert(listeners, object)
    end
  end
  for _, name in ipairs({ "SetScript", "HookScript" }) do
    local set = Own[name]
    Own[name] = function(self, ...)
      set(self, ...)
      addListener(self)
    end
  end
  function Own:SetShown(shown)
    if self.shown == shown then return end
    local script, changing = shown and "OnShow" or "OnHide", {}
    for _, object in ipairs(listeners) do
      if object.scripts[script] and object:IsVisible() ~= shown then table.insert(changing, object) end
    end
    self.shown = shown
    for _, object in ipairs(changing) do
      if object:IsVisible() == shown then object.scripts[script](object) end
    end
  end

  local callbacks = {}
  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local function unregisterCallback(_, event, owner) callbacks[event][owner] = nil end
  local function doNothing() end
  local gold = { r = 1, g = 0.8, b = 0 }
  local xpGlobals, character = standIns.newXPGlobals()
  local globals = {
    ipairs = ipairs, pairs = pairs, next = next, type = type, tonumber = tonumber, table = table, math = math,
    UIParent = uiParent, UISpecialFrames = {}, SlashCmdList = {},
    GetTime = function() return 1000 end, GetServerTime = function() return 1797854400 end, -- 21 December 2026
    UnitName = function() return "Thornwick" end, GetRealZoneText = function() return "Duskwood" end,
    issecretvalue = function() return false end,
    C_Timer = { NewTicker = function() return { Cancel = doNothing } end, After = doNothing }, -- no time passes here
    ChatFrameUtil = { DisplaySystemMessageInPrimary = doNothing },
    PlaySound = doNothing, SOUNDKIT = {},
    GetMoneyString = tostring, COPPER_PER_SILVER = 100, -- for measuring any row
    HOURS_MINUTES_SECONDS = "%.2d:%.2d:%.2d",
    TextSizeManager = { GetScale = function() return 1 end }, GetFontInfo = getFontInfo,
    EventRegistry = {
      RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback,
      TriggerEvent = standIns.newTrigger(callbacks),
    },
    CVarCallbackRegistry = { RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback },
    NORMAL_FONT_COLOR = gold,
    START = "Start", RESET = "Reset", TOTAL = "Total", QUEUED_STATUS_SUSPENDED = "Paused",
    ContainerFrameCombinedBags = strict("bag window", { IsVisible = function() return false end }),
    NUM_CONTAINER_FRAMES = 0,
    Enum = strict("Enum", { StatusBarInterpolation = { ExponentialEaseOut = 1 } }),
    NineSliceUtil = { UpdateCornerCropping = doNothing },
  }
  for _, more in ipairs({
    (standIns.newHistoryGlobals(createFrame, game)), standIns.newOptionsGlobals(game, createFrame, uiParent),
    xpGlobals, (standIns.newTooltip(gold)), standIns.texts.English, language.texts,
  }) do
    for name, value in pairs(more) do globals[name] = value end
  end
  function globals.CreateFrame(frameType, name, parent, template)
    local frame = createFrame(frameType, name, parent, template)
    if template == "DefaultPanelFlatTemplate" then
      frame.TitleContainer.height = 20 -- Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:486-491
      frame:SetTitleOffsets(30, -24)
    end
    return frame
  end
  function globals.FormatShortDate(day, month, year)
    if language.name == "English" then return ("%d/%02d/%02d"):format(month, day, year) end
    return ("%d.%02d.%02d"):format(day, month, year)
  end

  local writable = standIns.newWritable(toc)
  standIns.addMinimap(game, globals, writable, created, uiParent)
  local environment = strict("_G", globals, writable)
  globals._G = environment
  local ns = {}
  standIns.loadFiles(game, toc, environment, ns)
  for _, object in ipairs(created) do addListener(object) end -- those that a template has given a handler
  if isPlain then ns.LAST_SAVED, ns.START_SAVES = "", "" end

  local function fire(event, ...)
    for index = 1, #created do
      local frame = created[index]
      if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
    end
  end
  -- As after another Text Size, which measures and draws an open window anew
  local function drawAnew(window) callbacks["GoblinHubXP.TextSize"][window](window) end

  writable.GoblinHubXPDB, writable.GoblinHubXPCharacterDB = true, true
  globals.GoblinHubXPDB = {}
  local saved = { window = { isOpen = true } }
  globals.GoblinHubXPCharacterDB = saved
  fire("ADDON_LOADED", "GoblinHubXP")
  fire("PLAYER_ENTERING_WORLD", true, false)

  game.created, game.getLineHeight, game.getLines, game.character = created, getLineHeight, getLines, character
  game.xp, game.xpHistory = game.GoblinHubXPTracker, game.GoblinHubXPHistory
  game.xp.isPlaced, game.xpHistory.isPlaced = true, true -- dragged by the player, so that none looks for its place
  function game.openAtFirstPlace()
    game.xpHistory:Hide()
    game.xp:Hide()
    game.xp.isPlaced = false
    game.xp:Show()
    ns.placeWindow(game.xp)
    game.xp.isPlaced = true
  end

  function game.setSize(word)
    globals.GoblinHubXPDB.textSize = word
    ns.applyTextSize()
  end
  function game.playSession(session)
    saved.session = session
    fire("PLAYER_ENTERING_WORLD", false, true) -- a reload, after which a running session goes on
    drawAnew(game.xp)
  end
  function game.playHistory(entries)
    globals.GoblinHubXPDB.history = entries
    if not game.xpHistory:IsShown() then ns.toggleXPHistory(game.xp) end
    drawAnew(game.xpHistory)
  end
  function game.enter(name)
    game.instance = name and { name, "party" }
    fire("ZONE_CHANGED_NEW_AREA")
  end
  function game.press(button) button.scripts.OnClick(button, "LeftButton", false) end
  function game.dropSaved() ns.dropSavedXP(game.xp.ended.entry) end
  return game
end

-- The cases

local case -- what is played at the moment: { language, size, what }

local XP_AMOUNTS = { 1, 2500, 12345, 888888, 8888888 } -- so that the next level is minutes, hours and days away
local TIMES = { 59 * 60, 100 * 3600 - 1, 100 * 3600 }
local SIZES = { "small", "medium", "large", "extraLarge", "huge", "gigantic" }
local FORMS = { "large", "small" }
-- Of the tracker in English, large and small, in every state with words in the place of the number
local WINDOW_SIZES = { medium = { "269 333", "269 84" }, gigantic = { "395 451", "395 122" } }
-- Where the words in the place of the number stand at 100%, in both forms: how far the middle of the first line and of
-- the line below it are from the upper edge of the window. Alone they stand in the middle of the number while the time
-- is there, and without a session in the middle of both.
local TWO_LINES, BESIDE_TIME, ALONE = "41 62", "41", "49"

local function newSession(seconds, isRunning, fields)
  local session = { activeSeconds = seconds, runningSince = isRunning and 1000 or nil, kills = 0, quests = 0, other = 0,
    inLevel = 300, level = 59, xp = 700, xpMax = 217400, unnamed = 0, named = {} }
  for key, value in pairs(fields or {}) do session[key] = value end
  return session
end

-- plain: the same game without the two notes about another dungeon
local function playTracker(game, plain, language)
  local window = game.xp
  local parts = spacing.describeTracker(game, window)
  local function measureForms(what)
    case.what = what
    for index, form in ipairs(FORMS) do
      measure(game, window, parts, ("the %s XP tracker"):format(form))
      standIns.clickArrow(window, index == 1 and "Minimize" or "Maximize")
    end
  end
  local function play(what, session)
    game.playSession(session)
    measureForms(what)
  end
  -- The same for a state with words in the place of the number. All of them have the same size, which is that of
  -- WINDOW_SIZES, and at 100% the words stand where they belong. hasBar: whether the bar with its box is there
  local wordSizes = language.name == "English" and { unpack(WINDOW_SIZES[case.size] or {}) } or {}
  local function measureWords(what, place, hasBar)
    measureForms(what)
    for index, form in ipairs(FORMS) do
      local at = ("the %s XP tracker, %s, %s, %s"):format(form, case.language, case.size, what)
      local size = window.width .. " " .. window.height
      wordSizes[index] = wordSizes[index] or size
      assert(size == wordSizes[index], ("%s: %s instead of %s"):format(at, size, wordSizes[index]))
      assert(window.barBox:IsShown() == hasBar, at .. ": whether the bar is there")
      if case.size == "medium" then
        local first, second = spacing.findWords(window)
        local found = first and ("%g%s"):format(first, second and (" %g"):format(second) or "") or "nowhere"
        assert(found == place, ("%s: the words at %s instead of %s"):format(at, found, place))
      end
      standIns.clickArrow(window, index == 1 and "Minimize" or "Maximize")
    end
  end
  local function playReset(what, session)
    game.playSession(session)
    game.press(window.resetButton)
    measureWords("after Reset, " .. what, TWO_LINES, true)
  end

  if not game.hasPlayed then -- only once, because the addon keeps its session until Reset
    game.playSession()
    measureWords("no session after a login", TWO_LINES, true)
  end
  for _, amount in ipairs(XP_AMOUNTS) do
    for _, seconds in ipairs(TIMES) do
      local what = ("%d XP in %d seconds"):format(amount, seconds)
      game.character.rested = amount
      play(what .. ", running", newSession(seconds, true, { kills = amount }))
      play(what .. ", paused", newSession(seconds, false, { quests = amount, other = 1 }))
    end
    for what, isRunning in pairs({ running = true, paused = false }) do
      game.playSession(newSession(59, isRunning, { kills = amount }))
      measureWords(("%d XP in the first minute, %s"):format(amount, what), BESIDE_TIME, true)
    end
    -- The amounts of the saved session stay, each of them once in every row.
    for _, row in ipairs({ "kills", "quests", "other" }) do
      playReset(("%d XP saved, in %s"):format(amount, row), newSession(TIMES[1], false, { [row] = amount }))
    end
  end
  play("1,000 hours, paused", newSession(1000 * 3600, false, { kills = XP_AMOUNTS[5] }))
  for what, session in pairs({
    ["too short"] = newSession(59), ["nothing"] = newSession(3600),
    ["under 1 XP per hour"] = newSession(3600 * 24, false, { kills = 1 }),
  }) do
    playReset(what, session)
  end

  -- The highest level: a session with a number and one without, after Reset, and without any session
  game.character.level, game.character.rested = 60, nil
  for _, amount in ipairs(XP_AMOUNTS) do
    play(amount .. " XP in an hour, at the highest level", newSession(3600, false, { kills = amount }))
    assert(window.barBox:IsShown() and window.number:IsVisible(), "a number at the highest level without its bar")
    game.playSession(newSession(59, false, { kills = amount }))
    measureWords(amount .. " XP in the first minute, at the highest level", BESIDE_TIME, false)
    playReset(amount .. " XP saved, at the highest level", newSession(TIMES[1], false, { other = amount }))
    game.dropSaved()
    measureWords("no session at the highest level", ALONE, false)
  end
  playReset("too short, at the highest level", newSession(59))
  game.character.level = 59

  -- The two notes about another dungeon: right behind the door, and while a session is paused there, where the button
  -- says "Start". Neither makes the window larger than it would be without them, large and small.
  for text, isRunning in pairs({
    ["Your last session was saved."] = true, ["Start saves this session first."] = false,
  }) do
    local sizes = {}
    for index, of in ipairs({ game, plain }) do
      if not isRunning then of.enter(language.zones[2]) end
      of.playSession(newSession(3600, isRunning, { kills = XP_AMOUNTS[2], zones = {} }))
      if isRunning then of.enter(language.zones[2]) end
      if of == game then
        assert(window.note.text == text, "the note behind a door: " .. window.note.text)
        local word = window.mainButton.text
        assert(word == (isRunning and "Pause" or language.texts and language.texts.START or "Start"), word)
      end
      sizes[index] = ""
      for _, action in ipairs({ "Minimize", "Maximize" }) do
        sizes[index] = sizes[index] .. ("%g by %g, "):format(of.xp.width, of.xp.height)
        standIns.clickArrow(of.xp, action)
      end
    end
    assert(sizes[1] == sizes[2], ("%s at %s: with the note %s, without it %s"):format(language.name, case.size,
      sizes[1], sizes[2]))
    measureForms('with "' .. text .. '"')
    for _, of in ipairs({ game, plain }) do
      of.press(of.xp.resetButton)
      of.enter(nil)
    end
  end
  spacing.expectAllKnown(game, window, parts)
  game.playSession()
  game.hasPlayed = true
end

-- "Paused" has Reset beside it in the small form, whatever the time is, and the window is as wide as without it. At the
-- highest level "Max Level" is there instead.
-- times: in seconds. other: as spacing.expectNotWider takes it. most: how much wider it may be from 100 hours on
-- Returns by how much it is wider at most.
local LONG_TIMES = { 3600, 100 * 3600 - 1, 100 * 3600, 123 * 3600 + 45 * 60 + 7, 1000 * 3600 - 1 }
local LONGEST_TIMES = { 1000 * 3600, unpack(LONG_TIMES) }
local function playLongHours(game, times, other, most)
  local parts, widest = spacing.describeTracker(game, game.xp), 0
  for _, seconds in ipairs(times) do
    for state, isRunning in pairs({ running = true, paused = false, ["at the highest level"] = false }) do
      case.what = ("%d seconds, %s"):format(seconds, state)
      for _, of in ipairs({ game, other }) do
        of.character.level = state == "at the highest level" and 60 or 59
        of.playSession(newSession(seconds, isRunning, { kills = XP_AMOUNTS[3] }))
      end
      for index, form in ipairs(FORMS) do
        measure(game, game.xp, parts, ("the %s XP tracker"):format(form))
        widest = math.max(widest, spacing.expectNotWider(game.xp, other.xp, seconds < 100 * 3600 and 0 or most))
        for _, of in ipairs({ game, other }) do
          standIns.clickArrow(of.xp, index == 1 and "Minimize" or "Maximize")
        end
      end
    end
  end
  for _, of in ipairs({ game, other }) do of.character.level = 59 end
  return widest
end

-- The first place leaves as much room as the window is wide itself, and 40, in each form and with the widest amount.
local function playFirstPlace(game)
  local window = game.xp
  game.playSession(newSession(TIMES[2], false, { kills = XP_AMOUNTS[5] }))
  for _, action in ipairs({ "Minimize", "Maximize" }) do
    game.openAtFirstPlace()
    assert(window:GetLeft() == 16 + window.width + 40, ("%s at %s, the first place: %g wide, from %g on"):format(
      case.language, case.size, window.width, window:GetLeft()))
    spacing.caseCount = spacing.caseCount + 1
    standIns.clickArrow(window, action)
  end
end

-- seconds: 1 hour if left out. zones: of the entry, as standIns.spendIn takes them
local function newEntry(xp, character, levels, seconds, ...)
  return standIns.spendIn({
    startedAt = 1797854400, character = character, seconds = seconds or 3600, kills = xp, quests = 0, other = 0,
    startLevel = levels[1], level = levels[2],
  }, ...)
end

local function playHistory(game, language)
  local open, dungeon, mixed = language.zones[1], language.zones[2], language.zones[3]
  local OPEN, DUNGEON, RAID = { open, 3600 }, { dungeon, 3600, "party" }, { "Molten Core", 3600, "raid" }
  local PLUS, VISIT, RAID_VISIT = { mixed, 2400 }, { dungeon, 1200, "party" }, { "Molten Core", 1200, "raid" }
  local FAR, NEAR_60 = { 20, 21 }, { 58, 59 } -- the first is not compared
  local lists = {
    { "nothing saved", {} },
    { "one session of 1 XP", { newEntry(1, "Al", NEAR_60, nil, OPEN) } },
    { "one session of 100 hours, in a dungeon", { newEntry(12345, "Thornwick", NEAR_60, 100 * 3600, DUNGEON) } },
    { "one session of 8,888,888 XP, with a dungeon", { newEntry(8888888, "Grimhollow", NEAR_60, nil, PLUS, VISIT) } },
    { "two sessions, long in words, and one is compared", {
      newEntry(12345, "Al", NEAR_60, 74 * 60, OPEN), newEntry(888888, "Grimhollow", FAR, 100 * 3600 - 1, DUNGEON),
    } },
    { "one session, not compared", { newEntry(888888, "Grimhollow", FAR, nil, DUNGEON) } },
    { "four sessions", {
      newEntry(888888, "Al", FAR, nil, PLUS, RAID_VISIT), newEntry(12345, "Grimhollow", NEAR_60, nil, DUNGEON),
      newEntry(1, "Thornwick", { 59, 59 }, 60, OPEN), newEntry(8888888, "Al", { 60, 60 }, nil, DUNGEON),
    } },
    { "six sessions", {
      newEntry(12345, "Thornwick", NEAR_60, nil, OPEN), newEntry(888888, "Al", FAR, nil, PLUS, VISIT),
      newEntry(2500, "Grimhollow", NEAR_60, nil, DUNGEON), newEntry(1, "Al", FAR, 60, RAID),
      newEntry(8888888, "Thornwick", { 59, 59 }, 59 * 60, OPEN), newEntry(99, "Al", { 59, 59 }, nil, OPEN),
    } },
    { "one session, with a dungeon", { newEntry(12345, "Grimhollow", NEAR_60, nil, PLUS, VISIT) } },
    { "none is compared", {
      newEntry(12345, "Al", FAR, nil, OPEN), newEntry(888888, "Grimhollow", FAR, nil, DUNGEON),
    } },
  }
  local five, twelve = {}, {}
  for index = 1, 12 do
    twelve[index] = newEntry(12345, "Thornwick", index % 2 == 0 and FAR or NEAR_60, nil,
      index % 3 == 0 and DUNGEON or OPEN)
    five[index] = index <= 5 and twelve[index] or nil
  end
  table.insert(lists, { "five sessions", five })
  table.insert(lists, { "twelve sessions", twelve })
  local window, name = game.xpHistory, "the XP history"
  local parts, objects
  for _, list in ipairs(lists) do
    game.playHistory(list[2])
    if objects ~= #game.created then -- there are new rows
      parts, objects = spacing.describeHistory(game, window), #game.created
      spacing.expectAllKnown(game, window, parts)
    end
    local hasScrollBar = #list[2] > 5
    case.what = list[1]
    measure(game, window, parts, name, hasScrollBar)
    spacing.expectFoot(window, parts, #list[2])
    for index, row in ipairs(parts.list.getRows()) do
      row.scripts.OnEnter(row)
      case.what = ("%s, pointing at row %d"):format(list[1], index)
      assert(row.delete:IsVisible(), "a row without its X")
      assert(row.amount.text ~= "", "a row without its amount")
      measure(game, window, parts, name, hasScrollBar)
      row.scripts.OnLeave(row)
    end
  end
end

for _, language in ipairs(spacing.LANGUAGES) do
  local game, plain = newGame(language), newGame(language, true)
  local other = newGame(spacing.withPausedWord(language, "i"))
  for _, size in ipairs(SIZES) do
    for _, of in ipairs({ game, plain, other }) do of.setSize(size) end
    case = { language = language.name, size = size }
    spacing.case = case
    playTracker(game, plain, language)
    playLongHours(game, LONGEST_TIMES, other, 0)
    playFirstPlace(game)
    playHistory(game, language)
  end
end

-- A word for "Paused" as long as in Korean: four letters as wide as high, and a blank. Only with such a word and only
-- from 100 hours on the window gets wider, by 6 at most up to 1,000 hours.
do
  local game = newGame(spacing.withPausedWord(spacing.LANGUAGES[1], "WWW M"))
  local other = newGame(spacing.withPausedWord(spacing.LANGUAGES[1], "i"))
  local widest = 0
  for _, size in ipairs(SIZES) do
    for _, of in ipairs({ game, other }) do of.setSize(size) end
    case = { language = "a long word for Paused", size = size }
    spacing.case = case
    widest = math.max(widest, playLongHours(game, LONG_TIMES, other, 6))
  end
  assert(widest > 0, "the long word is not long enough to matter")
end

spacing.expectNoFaults({})
print(("window_spacing_test: ok, %d cases"):format(spacing.caseCount))
