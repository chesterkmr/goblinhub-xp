-- Run from the repo root: luajit tests/xp_history_test.lua
-- Loads the files of GoblinHubXP.toc with stand-ins for the bags and the game's functions and a few saved XP
-- sessions, presses the buttons, gains levels, moves the windows, scrolls, points at rows, answers the questions, and
-- looks at what the XP history shows and compares and where it stands. The stand-ins stop the test at any global name
-- they do not have.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "xp_frames")
local strict = standIns.strict
local toc = standIns.readToc()

local SCREEN_WIDTH, SCREEN_HEIGHT = 1365, 768
local SIZE = "304 398" -- of the window. Like all sizes and texts here it is written out and never read from the addon.
local EDGES = 48 -- of its width, what is not a row
-- How far the list stands from the left and from the right edge of the window. With more sessions than rows it leaves
-- the room on the right to the scroll bar, and without one it stands in the middle, as number and title do.
local BESIDE_BAR, IN_MIDDLE = "12 24", "21 15"
local TITLE_EDGES = 30 + 24 -- of its width, what its template leaves beside the title. SessionWindow.lua: TITLE_LEFT
local LETTER_WIDTH = 0.5 -- of the height of the font

-- Of the game's fonts at the normal Text Size
local FONT_HEIGHTS = {
  NumberFontNormalLarge = 16, GameFontNormal = 12, GameFontHighlight = 12, GameFontHighlightOutline = 12,
  GameFontHighlightSmall = 10, GameFontDisable = 12, NumberFontNormalRight = 14,
}

local NOTHING_SAVED = "No sessions yet / Reset in the tracker ends a session and saves it here."
local LEFT_OUT = "Sessions under a minute or with nothing counted aren't saved."
-- As game.top() says it: nothing saved, none compared, and behind the number of the only session
local EMPTY_TOP = NOTHING_SAVED .. " | no light"
local function nothingToCompare(levels)
  return "No best session yet / It needs 10 minutes or more at " .. levels .. ". | no light"
end
local ONLY_ONE = " |  | no facts | One session so far | This is the one to beat. | light"

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

-- day: of December 2026. kills: also a list of the XP from kills, quests and other sources
local function newEntry(day, zone, seconds, character, kills, startLevel, level)
  local xp = type(kills) == "table" and kills or { kills, 0, 0 }
  return {
    startedAt = 1797854400 + (day - 21) * 24 * 3600, zone = zone, character = character, seconds = seconds,
    kills = xp[1], quests = xp[2], other = xp[3], startLevel = startLevel, level = level,
  }
end

-- How each of them looks in the list of a character of level 23
local function savedEntries()
  return {
    newEntry(23, "Felwood", 3600, "Thornwick", { 20000, 11000, 600 }, 52, 52),
    newEntry(22, "Duskwood", 3600, "Mossbeard", { 10000, 3000, 1000 }, 22, 23),
    newEntry(22, "Westfall", 7384.9, "Mossbeard", 14361, 21, 21),
    newEntry(21, nil, 3600, "Mossbeard", 3500, nil, 22), -- without its zone and its first level
    newEntry(20, "Redridge Mountains", 599.9, "Mossbeard", 1900, 23, 23),
    newEntry(19, "Loch Modan", 3600, "Mossbeard", 5000, 19, 20),
    newEntry(5, "Tanaris", 360000, "Grimhollow", 5000, 23, 23),
  }
end
local LINES = {
  "Felwood | 31,600 | 12/23/26 1 Hr Level 52 Thornwick | no bar",
  "Duskwood | 14,000 | 12/22/26 1 Hr Level 22-23 Mossbeard | gold 100%",
  "Westfall | 7,000 | 12/22/26 2 Hr 3 Min Level 21 Mossbeard | gray 50%",
  "Unknown | 3,500 | 12/21/26 1 Hr Level 22 Mossbeard | gray 25%",
  "Redridge Mountains | 11,400 | 12/20/26 9 Min Level 23 Mossbeard | no bar",
  "Loch Modan | 5,000 | 12/19/26 1 Hr Level 19-20 Mossbeard | no bar",
  "Tanaris | 50 | 12/05/26 100 Hr Level 23 Grimhollow | gray 3%",
}
local BEST = "14,000 | Duskwood | 12/22/26 1 Hr Level 22-23 Mossbeard |  |  | light"

-- Logs in with a character of level 23 and a paused XP session of half an hour with 6,000 XP per hour, so that the XP
-- tracker is open. entries: the saved XP sessions. options, each may be missing:
--   level: of the character. session: fields of the XP session that differ, false for none
--   state: what is saved about the window of the XP tracker. places: [window] = left and upper edge, for each that was
--     dragged before the last logout
--   texts: texts of the client that differ. scale: the game's Text Size, 1 if left out
local function newGame(entries, options)
  options = options or {}
  local game = { sounds = {}, scale = options.scale or 1, texts = 0 }
  local callbacks, now = {}, 1000

  -- Our own frames, with sizes, places and texts that can be measured

  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(SCREEN_WIDTH, SCREEN_HEIGHT)
  local edgesOf = standIns.addPlaces(game, Own, uiParent)
  local getFontInfo, getLineHeight = standIns.addFonts(Own, FONT_HEIGHTS)
  standIns.addLetters(Own, getLineHeight, LETTER_WIDTH)

  local setText = Own.SetText
  function Own:SetText(text)
    game.texts = game.texts + 1
    setText(self, text)
  end
  function Own:SetAtlas(atlas, usesArtSize) self.atlas, self.usesArtSize = atlas, usesArtSize end
  function Own:SetValue(value, interpolation)
    if not self.edge then expectEqual("the bars of the history glide", interpolation, nil) end
    self.value = value
  end
  function Own:SetStatusBarColor(...) self.barColor = table.concat({ ... }, " ") end
  function Own:Restart() self.isRunning = true end
  function Own:Stop() self.isRunning = false end
  function Own:SetEnabled(enabled) self.isDisabled = not enabled end
  function Own:SetAlpha(alpha) self.alpha = alpha end

  local list -- of the XP history. index: of a row from the top
  standIns.addRowMouse(game, created, Own, edgesOf, uiParent, function(index) return list.getRows()[index] end)

  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local triggerEvent = standIns.newTrigger(callbacks)

  -- The game's bag window. Edges from the lower left corner of the screen.
  local bag = { isVisible = false }
  local function getBagEdge(edge) return function() return bag[edge] end end

  local function doNothing() end
  local gold = { r = 1, g = 0.8, b = 0 }
  local tooltipGlobals, tooltip = standIns.newTooltip(gold)
  local slashCommands, specialFrames = {}, {}
  local globals = {
    ipairs = ipairs, pairs = pairs, next = next, type = type, tonumber = tonumber, table = table, math = math,
    CreateFrame = createFrame, UIParent = uiParent, UISpecialFrames = specialFrames, SlashCmdList = slashCommands,
    GetTime = function() return now end, GetServerTime = function() return newEntry(25).startedAt end,
    UnitName = function() return "Anna" end, GetRealZoneText = function() return game.zone end,
    issecretvalue = function() return false end,
    C_Timer = { NewTicker = doNothing, After = doNothing }, -- the clock moves only with game.pass
    ChatFrameUtil = strict("ChatFrameUtil", {
      DisplaySystemMessageInPrimary = function(text) game.lastLine = text end,
    }),
    PlaySound = function(sound) table.insert(game.sounds, sound) end,
    SOUNDKIT = strict("SOUNDKIT", {
      IG_MAINMENU_OPTION_CHECKBOX_ON = "on", IG_MAINMENU_OPTION_CHECKBOX_OFF = "off", IG_MAINMENU_QUIT = "quit",
    }),
    HOURS_MINUTES_SECONDS = "%.2d:%.2d:%.2d",
    TextSizeManager = strict("TextSizeManager", { GetScale = function() return game.scale end }),
    GetFontInfo = getFontInfo,
    EventRegistry = { RegisterCallback = registerCallback, TriggerEvent = triggerEvent },
    CVarCallbackRegistry = { RegisterCallback = registerCallback },
    NORMAL_FONT_COLOR = gold,
    START = "Start", RESET = "Reset", TOTAL = "Total", QUEUED_STATUS_SUSPENDED = "Paused",

    GetMoneyString = function(copper) return copper .. "c" end, COPPER_PER_SILVER = 100, -- for measuring any row
    ContainerFrameCombinedBags = strict("bag window", {
      IsVisible = function() return bag.isVisible end, GetEffectiveScale = function() return 1 end,
      GetLeft = getBagEdge("left"), GetRight = getBagEdge("right"),
      GetTop = getBagEdge("top"), GetBottom = getBagEdge("bottom"),
    }),
    NUM_CONTAINER_FRAMES = 0,
    Enum = strict("Enum", { StatusBarInterpolation = { ExponentialEaseOut = 1 } }),
    NineSliceUtil = { UpdateCornerCropping = doNothing },
  }
  local historyGlobals, _, boxes = standIns.newHistoryGlobals(createFrame, game)
  local xpGlobals, character = standIns.newXPGlobals()
  character.level, character.xp, character.xpMax = options.level or 23, 500, 1000
  for _, values in ipairs({
    historyGlobals, xpGlobals, tooltipGlobals, standIns.newOptionsGlobals(game, createFrame, uiParent),
    standIns.texts.English,
    { HOURS_ABBR = "%d Hr", MINUTES_ABBR = "%d Min" }, -- as wide as in the game, without the letters of a grammar code
    options.texts or {},
  }) do
    for name, value in pairs(values) do globals[name] = value end
  end

  local writable = standIns.newWritable(toc)
  standIns.addMinimap(game, globals, writable, created, uiParent)
  local environment = strict("_G", globals, writable)
  globals._G = environment
  local ns = {}
  standIns.loadFiles(game, toc, environment, ns)

  function game.fire(event, ...)
    for index = 1, #created do
      local frame = created[index]
      if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
    end
  end

  -- The login. The client puts a window that was dragged back before the first loading screen ends.
  writable.GoblinHubXPDB, writable.GoblinHubXPCharacterDB = true, true
  globals.GoblinHubXPDB = { history = entries }
  globals.GoblinHubXPCharacterDB = { window = options.state }
  if options.session ~= false then
    local session = {
      activeSeconds = 1800, kills = 2000, quests = 900, other = 100, inLevel = 100, level = character.level, xp = 500,
      xpMax = 1000, unnamed = 0, named = {}, startedAt = newEntry(24).startedAt, zone = "Wetlands",
      startLevel = character.level - 1,
    }
    for name, value in pairs(options.session or {}) do session[name] = value end
    globals.GoblinHubXPCharacterDB.session = session
  end
  game.fire("ADDON_LOADED", "GoblinHubXP")
  for name, place in pairs(options.places or {}) do
    game[name].isPlaced = true
    game[name].points = { TOPLEFT = {
      relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = place[1], y = place[2],
    } }
  end
  game.fire("PLAYER_ENTERING_WORLD", true, false)

  local window, tracker = game.GoblinHubXPHistory, game.GoblinHubXPTracker

  local function findAll(accepts)
    local found = {}
    for _, object in ipairs(created) do
      if accepts(object) then table.insert(found, object) end
    end
    return found
  end
  list = findAll(function(object)
    return object.template == "WowScrollBoxList" and object.parent == window.content
  end)[1]
  local function textsIn(font)
    return findAll(function(object) return object.parent == window.content and object.font == font end)
  end
  local bestZone, upperNote = unpack(textsIn("GoblinHubXPFontNormal"))
  local bestFacts = findAll(function(object) return object.day and object.parent == window.content end)[1]
  local leftOut, lowerNote = unpack(textsIn("GoblinHubXPFontHighlightSmall"))

  -- The player

  function game.press(word) -- a button of the tracker
    local button = assert(findAll(function(object)
      return object.template == "UIPanelButtonTemplate" and object.text == word and object.parent == tracker.body
    end)[1], "there is no button " .. word)
    assert(button:IsVisible() and not button.isDisabled, word .. " cannot be pressed")
    button.scripts.OnMouseDown(button, "LeftButton")
    button.scripts.OnMouseUp(button, "LeftButton")
    button.scripts.OnClick(button, "LeftButton", false)
  end
  function game.close()
    local button = findAll(function(object)
      return object.template == "UIPanelCloseButtonDefaultAnchors" and object.parent == window
    end)[1]
    button.scripts.OnClick(button, "LeftButton", false)
  end
  -- Closes every question or, without one, every window of the list: Blizzard_StaticPopup/StaticPopup.lua:846-861
  function game.escape()
    local wasAsked = false
    for _, box in pairs(boxes) do wasAsked = box.escape() or wasAsked end
    if wasAsked then return end
    for _, name in ipairs(specialFrames) do
      if game[name]:IsShown() then game[name]:Hide() end
    end
  end
  game.box = boxes.GOBLINHUBXP_DELETE_SESSION
  standIns.addClearing(game, created, window, boxes)
  -- From now on this function raises an error, and the list game.reported gets what the addon hands on of that.
  -- look: runs before that
  function game.breakFunction(name, look)
    game.reported = {}
    ns[name] = function()
      look()
      error("broken by the test")
    end
  end
  -- Everything that is saved but the history itself
  function game.saved() return standIns.describeOthers(globals.GoblinHubXPDB, globals.GoblinHubXPCharacterDB) end
  function game.type(text) slashCommands.GOBLINHUBXP(text) end
  -- What the options page does for Reset Position
  game.resetPlaces, game.hasMovedWindow = ns.resetPlaces, ns.hasMovedWindow
  function game.showInterface(shown)
    uiParent:SetShown(shown)
    if shown then game.escape() end -- Blizzard_Game/Shared/Game.lua:91
  end

  -- left, top: from the upper left corner of the screen. When the mouse is released, the game picks the anchor. Here it
  -- is the lower right corner.
  function game.carryOn(dragged, left, top)
    dragged.points = { BOTTOMRIGHT = {
      relativeTo = uiParent, relativePoint = "BOTTOMRIGHT", x = left + dragged.width - SCREEN_WIDTH,
      y = SCREEN_HEIGHT - top - dragged.height,
    } }
  end
  function game.startDrag(dragged, left, top)
    dragged.scripts.OnDragStart(dragged, "LeftButton")
    game.carryOn(dragged, left, top)
  end
  function game.drop(dragged) dragged.scripts.OnDragStop(dragged) end
  function game.drag(dragged, left, top)
    game.startDrag(dragged, left, top)
    game.drop(dragged)
  end
  -- The edges count from the upper left corner of the screen.
  function game.openBag(left, right, top, bottom)
    bag = { isVisible = true, left = left, right = right, top = SCREEN_HEIGHT - top, bottom = SCREEN_HEIGHT - bottom }
  end

  function game.setScale(scale)
    game.scale = scale
    triggerEvent(nil, "TextSizeManager.OnTextScaleUpdated")
  end
  function game.changeColorblindMode() triggerEvent(nil, "colorblindMode") end
  game.scroll = list.scroll

  -- The character

  function game.pass(seconds) now = now + seconds end
  function game.gain(xp)
    character.xp = character.xp + xp
    game.fire("PLAYER_XP_UPDATE", "player")
  end
  -- In the order recorded in the client. The third value of the first event is not looked at.
  function game.reachLevel(level)
    local before = character.level
    character.level, character.xp, character.xpMax = level, 0, 1000 + level * 100
    game.fire("PLAYER_LEVEL_CHANGED", before, level, true)
    game.fire("PLAYER_XP_UPDATE", "player")
  end

  -- What the window shows

  local function factsIn(facts)
    expectEqual("a sign or a word for incomplete", facts.sign or facts.word, nil)
    return table.concat({ facts.day.text, facts.length.text, facts.levels.text, facts.character.text }, " ")
  end

  function game.title() return window.title.text end
  -- Number, zone, facts, both lines in the place of the last two, or the words in place of all that. Then the light.
  -- The thin lines are there only around rows.
  function game.top()
    local words, light = standIns.readWords(window), window.light:IsVisible() and "light" or "no light"
    local parts = { bestZone.text, bestFacts:IsVisible() and factsIn(bestFacts) or "no facts", upperNote.text,
      lowerNote.text }
    for _, line in ipairs(findAll(function(object)
      return object.atlas == "UI-Character-Info-ScrollLine-Long" and object.parent == window.content
    end)) do
      expectEqual("a thin line", line:IsVisible(), #list.getRows() > 0)
    end
    if words then
      expectEqual("what stands beside the words", table.concat(parts, "|"), "|no facts||")
      return words .. " | " .. light
    end
    return window.number.text .. " | " .. table.concat(parts, " | ") .. " | " .. light
  end
  function game.leftOut() return leftOut:IsVisible() and leftOut.text or "" end

  -- Each visible row from the top down: zone, amount, facts, color and length of the bar
  function game.rows()
    local rows = {}
    for index, row in ipairs(list.getRows()) do
      assert(row:IsVisible(), "a row is hidden")
      expectEqual("a second amount in a row", row.largerCoin or row.smallerCoin, nil)
      -- The groove and the edge of the bar go with it.
      local art = findAll(function(object) return object.parent == row.bar and object.atlas end)
      expectEqual("art of the bar", #art, 2)
      for _, texture in ipairs(art) do
        expectEqual("art of the bar in sight", texture:IsVisible(), row.bar:IsVisible())
      end
      local bar = "no bar"
      if row.bar:IsVisible() then
        local color = ({ ["1 0.8 0"] = "gold", ["0.7 0.7 0.7"] = "gray" })[row.bar.barColor]
        bar = ("%s %.0f%%"):format(assert(color, "color of the bar"), row.bar.value * 100)
      end
      rows[index] = table.concat({ row.zone.text, row.amount.text, factsIn(row.facts), bar }, " | ")
    end
    return table.concat(rows, "\n")
  end
  -- The zones alone
  function game.zones()
    local zones = {}
    for index, row in ipairs(list.getRows()) do zones[index] = row.zone.text end
    return table.concat(zones, ", ")
  end
  standIns.addNames(game, window, list, bestZone, created) -- the names with their signs
  -- How far the list stands from its top, in rows. first: the number of the entry in the uppermost row.
  function game.distance(first)
    local row = list.getRows()[1]
    return first - 1 + (row:GetTop() - list:GetTop()) / row.height
  end

  -- The zones of the rows that light up
  function game.flashes()
    local zones = {}
    for _, row in ipairs(list.getRows()) do
      if row.flash.isRunning then table.insert(zones, row.zone.text) end
    end
    return table.concat(zones, ", ")
  end
  -- The rows with strip and X: their zones, and how bright the X is
  function game.lit()
    local lit = {}
    for _, row in ipairs(list.getRows()) do
      expectEqual("strip without X, or X without strip", row.strip:IsVisible(), row.delete:IsVisible())
      if row.strip:IsVisible() then table.insert(lit, row.zone.text .. " " .. row.delete.alpha) end
    end
    return table.concat(lit, ", ")
  end
  function game.tooltip() return tooltip.read() end

  -- How the History button of the tracker looks: "Up" or "Down"
  function game.button()
    local button = findAll(function(object)
      return object.template == "UIPanelButtonTemplate" and object.text == "History" and object.parent == tracker.body
    end)[1]
    return button.Middle.file:match("^Interface\\Buttons\\UI%-Panel%-Button%-(%a+)$")
  end
  function game.note() return tracker.note.text end
  -- What the large tracker shows without a session: the words in the place of the number, then time to the next level,
  -- rested XP, Kills, Quests, Other and Total, and "soft" if the words come softly
  function game.told()
    local parts = { standIns.readWords(tracker) }
    for _, row in ipairs(findAll(function(object) return object.value and object.parent == tracker.body end)) do
      table.insert(parts, row.value:IsVisible() and row.value.text or "?")
    end
    if tracker.words.fadeIn.isRunning then table.insert(parts, "soft") end
    return table.concat(parts, " | ")
  end
  function game.pointAtTracker() tracker.scripts.OnEnter(tracker) end
  function game.isOpen() return window:IsVisible() end
  function game.listens() return window.events.PLAYER_LEVEL_CHANGED or false end
  function game.size() return window.width .. " " .. window.height end
  function game.listRoom()
    return ("%g %g"):format(list:GetLeft() - window:GetLeft(), window:GetRight() - list:GetRight())
  end

  -- The edges, counted from the upper left corner of the screen. frame: the XP history if left out.
  function game.place(frame)
    local left, right, top, bottom = edgesOf(frame or window)
    return ("%g to %g, %g to %g"):format(left, right, SCREEN_HEIGHT - top, SCREEN_HEIGHT - bottom)
  end

  -- In a visible row, from its upper edge down: the middle of zone and amount, the top of the facts, the top of the X.
  -- Then from its left edge: zone, right end of the amount, facts, X.
  function game.rowPlaces(index)
    local row = list.getRows()[index]
    local function middleOf(object) return row:GetTop() - (object:GetTop() + object:GetBottom()) / 2 end
    expectEqual("size of the X", row.delete.width .. " " .. row.delete.height, "12 12")
    expectEqual("what of it takes a click", table.concat(row.delete.insets, " "), "-6 -6 -6 -6") -- 24 by 24
    return ("%g %g %g %g"):format(middleOf(row.zone), middleOf(row.amount), row:GetTop() - row.facts:GetTop(),
      row:GetTop() - row.delete:GetTop()),
      ("%g %g %g %g"):format(row.zone:GetLeft() - row:GetLeft(), row.amount:GetRight() - row:GetLeft(),
        row.facts:GetLeft() - row:GetLeft(), row.delete:GetLeft() - row:GetLeft())
  end
  function game.getRow(index) return list.getRows()[index] end -- the frame itself

  -- No text is cut off, runs into another one or leaves its place.
  function game.expectFit(name)
    local function expectOrder(what, ...)
      local places = { ... }
      for index = 2, #places do
        assert(places[index - 1] <= places[index] + 1e-6, ("%s, %s: %s"):format(name, what, table.concat(places, " ")))
      end
    end
    local function expectFacts(what, facts, left, right)
      local gap = 8 * game.scale
      expectOrder(what, left, facts.day:GetLeft(), facts.day:GetRight(), facts.length:GetLeft() - gap)
      expectOrder(what, facts.length:GetRight(), facts.levels:GetLeft() - gap)
      expectOrder(what, facts.levels:GetRight(), facts.character:GetLeft() - gap)
      expectOrder(what, facts.character:GetRight(), right)
    end

    expectOrder("title", window.title:GetUnboundedStringWidthForText(window.title.text), window.width - TITLE_EDGES)
    game.expectClearButton(name, #list.getRows() > 0, game.scale)
    local _, _, entryCount = list.takeCost()
    expectEqual(name .. ", the room beside the list", game.listRoom(), entryCount > 5 and BESIDE_BAR or IN_MIDDLE)
    local innerLeft, innerRight = window:GetLeft() + 18, window:GetRight() - 12
    for what, text in pairs({ number = window.number, ["first line"] = upperNote, ["second line"] = lowerNote,
      words = window.words.first, ["the sentence below them"] = window.words.sentence }) do
      if text:IsVisible() and text.text ~= "" then
        expectOrder(what, innerLeft, text:GetLeft(), text:GetRight(), innerRight)
        expectEqual(("%s, middle of %s"):format(name, what), text:GetLeft() + text:GetRight(), innerLeft + innerRight)
      end
    end
    local zoneOnTop = standIns.readZone(bestZone, created)
    expectOrder("best zone", innerLeft, zoneOnTop.left, zoneOnTop.right, innerRight)
    if bestFacts:IsVisible() then expectFacts("best facts", bestFacts, innerLeft, innerRight) end
    local rows = list.getRows()
    if leftOut:IsVisible() then
      expectOrder("what is left out", innerLeft, leftOut:GetLeft(), leftOut:GetRight(), innerRight)
      expectEqual(name .. ", middle of what is left out", leftOut:GetLeft() + leftOut:GetRight(),
        innerLeft + innerRight)
      expectOrder("what is left out", leftOut:GetTop(), (rows[#rows] or window.words.sentence):GetBottom())
    end
    for index, row in ipairs(rows) do
      local left, right = row:GetLeft() + 6, row:GetRight() - 6
      local zone = standIns.readZone(row.zone, created)
      expectOrder("zone and amount of row " .. index, left, zone.left)
      expectOrder("zone and amount of row " .. index, zone.right + 16, row.amount:GetLeft())
      expectOrder("zone and amount of row " .. index, row.amount:GetRight(), right)
      expectFacts("facts of row " .. index, row.facts, left, right - 24)
    end
  end
  function game.wordsPlace() return standIns.readWordsPlace(window, leftOut, game.scale) end
  -- How far the middles of two lines are from the upper edge of the window: of the words in the place of the number, or
  -- of what stands in the places of zone and facts
  function game.notePlaces()
    local words = window.words
    local upper, lower = upperNote, lowerNote
    if words:IsVisible() then upper, lower = words.first, words.sentence end
    local function middleOf(object) return window:GetTop() - (object:GetTop() + object:GetBottom()) / 2 end
    return ("%g %g"):format(middleOf(upper), middleOf(lower))
  end

  return game
end

local function open(...)
  local game = newGame(...)
  if not game.GoblinHubXPTracker:IsVisible() then game.type("") end
  game.press("History")
  return game
end

-- first: the entry of savedEntries in the uppermost row
local function expectRows(name, game, first)
  expectEqual(name, "\n" .. game.rows(), "\n" .. table.concat(LINES, "\n", first, first + 4))
end

local function repeated(count, ...)
  local entries = {}
  for index = 1, count do entries[index] = newEntry(...) end
  return entries
end

-- The title: at the present level, whether anything is saved or not

for level, levels in pairs({
  [1] = "Level 1", [2] = "Levels 1-2", [3] = "Levels 1-3", [23] = "Levels 21-23", [60] = "Levels 58-60",
}) do
  for name, entries in pairs({ ["nothing saved"] = {}, ["with entries"] = savedEntries() }) do
    expectEqual(("the title at level %d, %s"):format(level, name), open(entries, { level = level }).title(),
      "Best XP per Hour, " .. levels)
  end
end

-- The states

do
  local game = open(savedEntries())
  expectEqual("best session", game.top(), BEST)
  expectRows("rows", game, 1)
  expectEqual("what is left out", game.leftOut(), "")
  expectEqual("size", game.size(), SIZE)
  game.expectFit("normal Text Size")

  game.setScale(2)
  -- The facts are the widest part: day, length, levels, character, room for the X.
  expectEqual("size at 200%", game.size(), EDGES + 80 + 16 + #"2 Hr 3 Min" * 10 + 16 + 110 + 16 + 100 + 24 .. " 574")
  expectEqual("best session at 200%", game.top(), BEST)
  expectRows("rows at 200%", game, 1)
  game.expectFit("200%")
  game.setScale(1)
  expectEqual("size back at 100%", game.size(), SIZE)
end

do -- nothing saved
  local game = open({})
  local title = "Best XP per Hour, Levels 21-23"
  for scale, size in ipairs({ SIZE, EDGES + #title * 9 + 6 .. " 574" }) do -- at 200% the title is the widest part
    game.setScale(scale)
    local at = ", Text Size " .. scale
    expectEqual("nothing saved, title" .. at, game.title(), title)
    expectEqual("nothing saved, best session" .. at, game.top(), EMPTY_TOP)
    expectEqual("nothing saved, rows" .. at, game.rows(), "")
    expectEqual("nothing saved, what is left out" .. at, game.leftOut(), LEFT_OUT)
    expectEqual("nothing saved, place of the words" .. at, game.wordsPlace(), scale == 1 and "114 114" or "141 141")
    expectEqual("nothing saved, size" .. at, game.size(), size)
    game.expectFit("nothing saved" .. at)
  end
end

-- Nothing is compared. levels: how the second line names them.
for name, case in pairs({
  ["only sessions of another character"] = { 5, "levels 3-5", {
    newEntry(22, "Felwood", 3600, "Thornwick", 30000, 52, 52),
    newEntry(21, "Tanaris", 3600, "Thornwick", 25000, 49, 50),
  }, "Felwood | 30,000 | 12/22/26 1 Hr Level 52 Thornwick | no bar\n"
    .. "Tanaris | 25,000 | 12/21/26 1 Hr Level 49-50 Thornwick | no bar" },
  ["the first session is short"] = { 23, "levels 21-23", { newEntry(21, "Duskwood", 300, "Anna", 500, 23, 23) },
    "Duskwood | 6,000 | 12/21/26 5 Min Level 23 Anna | no bar" },
  ["a new character"] = { 1, "level 1", savedEntries(), LINES[1] },
}) do
  local game = open(case[3], { level = case[1] })
  for _, scale in ipairs({ 1, 2 }) do
    game.setScale(scale)
    local at = (": %s, Text Size %d"):format(name, scale)
    expectEqual("nothing to compare" .. at, game.top(), nothingToCompare(case[2]))
    expectEqual("nothing to compare, first rows" .. at, game.rows():sub(1, #case[4]), case[4])
    assert(not game.rows():find("%%"), "a row has a bar" .. at)
    expectEqual("nothing to compare, what is left out" .. at, game.leftOut(), #case[3] < 5 and LEFT_OUT or "")
    expectEqual("nothing to compare, height" .. at, game.GoblinHubXPHistory.height, scale == 1 and 398 or 574)
    -- In the middle between 28 and the end of the facts, which is at 84, or at 130 with 200%
    expectEqual("nothing to compare, places of the lines" .. at, game.notePlaces(), scale == 1 and "48 69" or "64 104")
    game.expectFit("nothing to compare" .. at)
  end
end

-- What stands on top follows each Reset and each deletion at once, and the height of the window never changes.
do
  local game = open({})
  local function expectTop(name, top, rows)
    expectEqual(name .. ", top", game.top(), top)
    expectEqual(name .. ", rows", select(2, game.rows():gsub("[^\n]+", "")), rows)
    expectEqual(name .. ", height", game.GoblinHubXPHistory.height, 398)
    expectEqual(name .. ", what is left out", game.leftOut(), rows < 5 and LEFT_OUT or "")
    game.expectFit(name)
  end
  local function delete(row)
    game.askToDelete(row)
    game.box.press("Delete")
  end
  expectTop("nothing saved", EMPTY_TOP, 0)
  game.press("Reset")
  expectTop("one saved", "6,000" .. ONLY_ONE, 1)
  expectEqual("places of the lines beside the number", game.notePlaces(), "62 77") -- those of zone and facts
  delete(1)
  expectTop("none again", EMPTY_TOP, 0)

  local function newShort() return newEntry(21, "Tanaris", 300, "Anna", 500, 23, 23) end
  game = open({ newEntry(23, "Felwood", 3600, "Anna", 9000, 23, 23),
    newEntry(22, "Duskwood", 3600, "Anna", 7000, 23, 23), newShort() })
  local FELWOOD = "9,000 | Felwood | 12/23/26 1 Hr Level 23 Anna |  |  | light"
  expectTop("two of three are compared", FELWOOD, 3)
  delete(2)
  expectTop("one of two is compared", FELWOOD, 2) -- so it is not the only session
  delete(1)
  expectTop("only a short one is left", nothingToCompare("levels 21-23"), 1)
  delete(1)
  expectTop("nothing is left", EMPTY_TOP, 0)

  game = open({ newEntry(23, "Felwood", 3600, "Anna", 9000, 23, 23), newShort() })
  delete(2)
  expectTop("the short one goes first", "9,000" .. ONLY_ONE, 1)
  game.reachLevel(26) -- now the only one is too far away to be compared
  expectTop("the only one is not compared any more", nothingToCompare("levels 24-26"), 1)
end

-- With so high letters that the sentence about what is not saved has no room below the words, it goes, and the words
-- stand in the middle of the whole room.
do
  FONT_HEIGHTS.GameFontHighlightSmall = 40
  local game = open({})
  for scale, leftOut in ipairs({ LEFT_OUT, "" }) do
    game.setScale(scale)
    expectEqual("what is left out with high letters at " .. scale, game.leftOut(), leftOut)
    expectEqual("the words with high letters at " .. scale, game.top(), EMPTY_TOP)
    local above, below = game.wordsPlace():match("^(%S+) (%S+)$")
    assert(above == below and tonumber(above) >= 0, "the words are not in the middle: " .. game.wordsPlace())
    game.expectFit("high letters at " .. scale)
  end
  FONT_HEIGHTS.GameFontHighlightSmall = 10
end

do -- the second line is the widest part, and only while it is shown
  local entries = { newEntry(21, "A", 300, "Anna", 500, 23, 23) }
  local game = open(entries)
  game.setScale(2)
  expectEqual("width with the two lines", game.size(),
    EDGES + #"It needs 10 minutes or more at levels 21-23." * 10 .. " 574")
  game.press("Reset") -- 6,000 XP per hour, and long enough
  expectEqual("the first one that is compared", game.top(),
    "6,000 | Wetlands | 12/24/26 30 Min Level 22-23 Anna |  |  | light")
  -- day, length, levels, character, room for the X
  expectEqual("width without the two lines", game.size(),
    EDGES + 80 + 16 + #"30 Min" * 10 + 16 + 110 + 16 + 40 + 24 .. " 574")
end

-- The length stands in full minutes, rounded down, in words, in a row, and on top if the session is long enough to be
-- compared. The last one only a damaged file has.
for seconds, words in pairs({
  [2579] = "42 Min", [60] = "1 Min", [3600] = "1 Hr", [4470] = "1 Hr 14 Min", [359999] = "99 Hr 59 Min",
  [361200] = "100 Hr", [1e300] = "> 999 Hr",
}) do
  local game = open({ newEntry(21, "Westfall", seconds, "Anna", seconds * 10, 23, 23),
    newEntry(20, "Duskwood", 3600, "Anna", 1, 23, 23) })
  local expected = seconds >= 600 and words or "1 Hr"
  expectEqual("the length on top", game.top():match("12/2%d/26 (.+) Level 23 Anna"), expected)
  expectEqual("the length in a row", game.rows():match("12/21/26 (.-) Level"), words)
  game.expectFit("a length of " .. words)
end

-- Every text counts for the width, also of an entry that is out of sight.
for name, case in pairs({
  zone = { 60 * 6 + 16 + 5 * 7, newEntry(1, ("x"):rep(60), 3600, "Anna", 7000, 22, 23) },
  character = {
    40 + 8 + #"1 Hr" * 5 + 8 + 55 + 8 + 60 * 5 + 24, newEntry(1, "Duskwood", 3600, ("x"):rep(60), 7000, 22, 23),
  },
  ["zone and an amount of 1,234,567"] = {
    50 * 6 + 16 + 9 * 7, newEntry(1, ("x"):rep(50), 100 * 3600, "Anna", 123456700, 22, 23),
  },
}) do
  local entries = repeated(6, 2, "Westfall", 3600, "Anna", 7000, 23, 23)
  table.insert(entries, case[2])
  local game = open(entries)
  expectEqual("width with a long " .. name, game.GoblinHubXPHistory.width, EDGES + case[1])
  game.scroll(2)
  game.expectFit("a long " .. name)
  game.setScale(2)
  game.scroll(2)
  game.expectFit("a long " .. name .. ", 200%")
end
-- The number itself: rounded as in the tracker, 1,234,567 is 1,230,000. The tooltip has it in full.
do
  local game = open({ newEntry(1, "Duskwood", 3600, "Anna", 1234567, 22, 23) })
  expectEqual("a very large amount", game.top(), "1,230,000" .. ONLY_ONE)
  game.point(1)
  assert(game.tooltip():find("Total: 1,234,567", 1, true), "the tooltip rounds")
end

-- The places in a row, with a bar and without one: 7 lower, at every Text Size. The X is 12 high, and its middle is .5
-- below that of the facts.
-- [Text Size] = as game.rowPlaces says it, with a bar
for scale, vertical in pairs({
  [1] = { 12, 12, 21, 20.5 }, [1.1] = { 12.7, 12.7, 22.4, 22.4 }, [2] = { 19, 19, 35, 39.5 },
}) do
  local at = ", Text Size " .. scale
  local entries = {}
  for index = 1, 8 do -- every second one is compared
    entries[index] = newEntry(21, "Zone " .. index, 3600, "Anna", 7000, 22, index % 2 == 0 and 23 or 30)
  end
  local game = open(entries)
  game.setScale(scale)
  local places = { [true] = ("%g %g %g %g"):format(unpack(vertical)) }
  for index, place in ipairs(vertical) do vertical[index] = place + 7 end
  places[false] = ("%g %g %g %g"):format(unpack(vertical))

  -- Scrolled down and back. Each step gives the frame of the row that goes to one of the other kind.
  local shown, changes, before = {}, { [true] = 0, [false] = 0 }, 1
  for _, first in ipairs({ 1, 2, 3, 4, 3, 2, 1 }) do
    game.scroll(first - before)
    before = first
    game.expectFit("rows" .. at .. ", from entry " .. first)
    local bars = {}
    for line in game.rows():gmatch("[^\n]+") do table.insert(bars, line:match("%d+") .. line:match("|[^|]+$")) end
    for index = 1, 5 do
      local hasBar = (first + index) % 2 == 1
      local name = (" of row %d from entry %d%s"):format(index, first, at)
      expectEqual("bar" .. name, bars[index], first + index - 1 .. (hasBar and "| gold 100%" or "| no bar"))
      local vertically, horizontally = game.rowPlaces(index)
      expectEqual("places from the top" .. name, vertically, places[hasBar])
      local right = game.GoblinHubXPHistory.width - EDGES + 6
      expectEqual("places from the left" .. name, horizontally, ("6 %g 6 %g"):format(right, right - 12))
      local row = game.getRow(index)
      if shown[row] == not hasBar then changes[hasBar] = changes[hasBar] + 1 end
      shown[row] = hasBar
    end
  end
  assert(changes[true] > 0 and changes[false] > 0, "no frame has shown a row of each kind" .. at)
end

-- Which sessions are compared

-- Each case: level, entries, and what stands behind each row
for name, case in pairs({
  ["near enough"] = { 23, "gray 50%, gold 100%, no bar", {
    newEntry(23, "A", 3600, "Anna", 5000, 23, 23), newEntry(22, "B", 3600, "Anna", 10000, 21, 21),
    newEntry(21, "C", 3600, "Anna", 20000, 20, 20),
  } },
  ["above the present level"] = { 23, "no bar, gold 100%", {
    newEntry(23, "A", 3600, "Thornwick", 50000, 25, 25), newEntry(22, "B", 3600, "Anna", 5000, 23, 23),
  } },
  ["ten minutes"] = { 23, "no bar, gold 100%", {
    newEntry(23, "A", 599, "Anna", 5000, 23, 23), newEntry(22, "B", 600, "Anna", 1000, 23, 23),
  } },
  ["short and lucky"] = { 23, "gold 100%, no bar", {
    newEntry(23, "A", 3600, "Anna", 5000, 23, 23), newEntry(22, "B", 130, "Anna", 1900, 23, 23),
  } },
  ["several levels in one session"] = { 23, "gold 100%, no bar", {
    newEntry(23, "A", 3600, "Anna", 5000, 18, 22), newEntry(22, "B", 3600, "Anna", 9000, 18, 20),
  } },
  ["the lowest levels"] = { 2, "gold 100%, gray 50%, no bar", {
    newEntry(23, "A", 3600, "Anna", 5000, 1, 2), newEntry(22, "B", 3600, "Anna", 2500, 1, 1),
    newEntry(21, "C", 3600, "Anna", 9000, 2, 3),
  } },
  ["equal sessions"] = { 23, "gray 50%, gold 100%, gold 100%", {
    newEntry(23, "A", 3600, "Anna", 5000, 23, 23), newEntry(22, "B", 3600, "Anna", 10000, 23, 23),
    newEntry(21, "C", 1800, "Anna", 5000, 23, 23),
  } },
}) do
  local game = open(case[3], { level = case[1] })
  local bars = {}
  for bar in game.rows():gmatch("| ([^|\n]+)%f[\n%z]") do table.insert(bars, bar) end
  expectEqual("bars, " .. name, table.concat(bars, ", "), case[2])
  local best = ({ ["near enough"] = "B", ["above the present level"] = "B", ["ten minutes"] = "B",
    ["equal sessions"] = "B" })[name] or "A"
  expectEqual("best session, " .. name, game.top():match("| (%a+) |"), best)
end

do -- "Levels gained in a pause", and "Zone changed during the session" and its day
  local game = open({}, { level = 20 })
  game.zone = "Duskwood"
  game.reachLevel(21)
  game.reachLevel(22)
  game.reachLevel(23)
  game.press("Reset")
  expectEqual("levels gained in a pause", game.rows(),
    "Wetlands | 6,000 | 12/24/26 30 Min Level 19-20 Anna | no bar")
  expectEqual("levels gained in a pause, best session", game.top(), nothingToCompare("levels 21-23"))
end

do -- "Another character is played"
  local game = open(savedEntries(), { level = 52 })
  expectEqual("another character, title", game.title(), "Best XP per Hour, Levels 50-52")
  expectEqual("another character, best session", game.top(),
    "31,600 | Felwood | 12/23/26 1 Hr Level 52 Thornwick |  |  | light")
  expectEqual("another character, rows", (game.rows():gsub("| [^|\n]+%f[\n%z]", "|")),
    (table.concat(LINES, "\n", 1, 5):gsub("| [^|\n]+%f[\n%z]", "|")))
  expectEqual("another character, bars", select(2, game.rows():gsub("no bar", "")), 4)
  assert(game.rows():find("gold 100%", 1, true), "the best session of the other character has no full bar")
end

for _, startLevel in ipairs({ "text", "22", true, false, {} }) do -- a damaged file, or a session that came out of one
  local game = open({ newEntry(22, "Duskwood", 3600, "Mossbeard", 5000, startLevel, 23) })
  expectEqual("a damaged first level", game.rows(),
    "Duskwood | 5,000 | 12/22/26 1 Hr Level 23 Mossbeard | gold 100%")
end

do -- the oldest of many
  local entries = repeated(199, 21, "Westfall", 3600, "Anna", 10000, 23, 23)
  table.insert(entries, newEntry(1, "Tanaris", 3600, "Anna", 5000, 23, 23))
  local game = open(entries)
  game.scroll(200)
  expectEqual("the oldest of 200", game.rows():match("[^\n]+$"),
    "Tanaris | 5,000 | 12/01/26 1 Hr Level 23 Anna | gray 50%")
end

-- What the history leaves out

do
  local game = open(repeated(4, 21, "Westfall", 3600, "Thornwick", 7000, 52, 52))
  expectEqual("four sessions, none compared", game.top(), nothingToCompare("levels 21-23"))
  expectEqual("four sessions, what is left out", game.leftOut(), LEFT_OUT)
  game.expectFit("four sessions, none compared")
  game.press("Reset")
  expectEqual("the fifth session, what is left out", game.leftOut(), "")
  expectEqual("the fifth session, size", game.size(), SIZE)
end

-- Whatever brings the number of sessions past the rows or back, a new level and another Text Size, also while the
-- window is open

do
  local game = open(repeated(5, 21, "Westfall", 3600, "Anna", 7000, 23, 23))
  local function expectRoom(name, room)
    expectEqual("the room beside the list, " .. name, game.listRoom(), room)
    game.expectFit(name)
  end
  expectRoom("five sessions", IN_MIDDLE)
  game.press("Reset")
  expectRoom("a sixth is saved", BESIDE_BAR)
  game.reachLevel(24)
  expectRoom("six sessions and a new level", BESIDE_BAR)
  game.scroll(1)
  game.askToDelete(2)
  game.box.press("Delete")
  expectRoom("one of six is deleted", IN_MIDDLE)
  game.reachLevel(25)
  expectRoom("five sessions and a new level", IN_MIDDLE)
  game.setScale(2)
  expectRoom("five sessions, 200%", IN_MIDDLE)
  game.clear()
  expectRoom("cleared", IN_MIDDLE)
end

-- Pointing at a row

local FELWOOD = "ANCHOR_RIGHT Total: 31,600\nKills: 20,000 (gold)\nQuests: 11,000 (gold)\nOther: 600 (gold)\n\n"
  .. "Ended at level 52 and you're level 23, so it isn't compared. (white)"
local DUSKWOOD = "ANCHOR_RIGHT Total: 14,000\nKills: 10,000 (gold)\nQuests: 3,000 (gold)\nOther: 1,000 (gold)"
local LOCH_MODAN = "ANCHOR_RIGHT Total: 5,000\nKills: 5,000 (gold)\nQuests: 0 (gold)\nOther: 0 (gold)\n\n"
  .. "Ended at level 20 and you're level 23, so it isn't compared. (white)"
local REDRIDGE = "ANCHOR_RIGHT Total: 1,900\nKills: 1,900 (gold)\nQuests: 0 (gold)\nOther: 0 (gold)\n\n"
  .. "Too short to compare: under 10 minutes. (white)"

for _, leavesAtOnce in ipairs({ true, false }) do
  local at = leavesAtOnce and ", what is hidden loses the mouse at once" or ", what is hidden loses the mouse later"
  local entries = savedEntries()
  table.insert(entries, 1, newEntry(24, "Silithus", 300, "Thornwick", { 4000, 1500, 500 }, 52, 52))
  local game = open(entries)
  game.leavesAtOnce = leavesAtOnce
  local function expectPointed(name, lit, text)
    expectEqual(name .. at, game.lit(), lit)
    expectEqual(name .. ", tooltip" .. at, game.tooltip(), text)
  end
  game.point(3)
  expectPointed("a compared one", "Duskwood 0.5", DUSKWOOD)
  game.pointAtX(3)
  expectPointed("from the row to its X", "Duskwood 1", "ANCHOR_RIGHT Delete (gold)")
  game.point(3)
  expectPointed("from the X to its row", "Duskwood 0.5", DUSKWOOD)
  game.point(2)
  expectPointed("another level", "Felwood 0.5", FELWOOD)
  game.point(1)
  expectPointed("both reasons", "Silithus 0.5", "ANCHOR_RIGHT Total: 6,000\nKills: 4,000 (gold)\n"
    .. "Quests: 1,500 (gold)\nOther: 500 (gold)\n\n"
    .. "Ended at level 52 and you're level 23, so it isn't compared. (white)\n"
    .. "Too short to compare: under 10 minutes. (white)")
  game.scroll(2)
  game.point(5)
  expectPointed("over two levels, the last one counts", "Loch Modan 0.5", LOCH_MODAN)
  game.scroll(-1)
  game.point(5)
  expectPointed("a short one", "Redridge Mountains 0.5", REDRIDGE)
  game.pointAway()
  expectPointed("away from all", "", "")

  -- A new level: what is pointed at goes, and comes back when the game finds the mouse on a row again.
  game.point(2)
  game.reachLevel(24)
  expectPointed("a new level under the mouse", "", "")
  game.nextFrame()
  expectPointed("a new level under the mouse, next frame", "Duskwood 0.5", DUSKWOOD)
  game.point(1)
  expectPointed("the reason after a new level", "Felwood 0.5", (FELWOOD:gsub("level 23", "level 24")))
end

-- Dungeon, raid, battleground or open zone. The zones of an entry: name, seconds, kind.

local spendIn = standIns.spendIn
local CAVERNS = "<questlog-questtypeicon-dungeon 16x16> Wailing Caverns (Dungeon)"

do -- the names in the rows and at the top, where the best session goes from one kind to the next with each level
  local entries = {
    spendIn(newEntry(23, nil, 3600, "Anna", 9000, 20, 20), { "Wailing Caverns", 3120, "party" },
      { "The Barrens", 480 }),
    spendIn(newEntry(22, nil, 3600, "Anna", 8000, 21, 21), { "The Barrens", 1900 }, { "Molten Core", 1700, "raid" }),
    spendIn(newEntry(21, nil, 3600, "Anna", 7000, 22, 22), { "Duskwood", 1900 }, { "Westfall", 1700 }),
    newEntry(20, "Deadmines", 3600, "Anna", 6000, 23, 23), -- without a list of zones
    spendIn(newEntry(19, nil, 3600, "Anna", 5000, 24, 24), { "Alterac Valley", 3600, "pvp" }),
  }
  local game = open(entries, { level = 22, session = false })
  local rows = "[dungeon] Wailing Caverns\nThe Barrens + [raid]\nDuskwood\nDeadmines\n[pvp] Alterac Valley"
  for level, name in ipairs({ "[dungeon] Wailing Caverns", "The Barrens + [raid]", "Duskwood", "Deadmines",
    "[pvp] Alterac Valley", "" }) do
    if level > 1 then game.reachLevel(21 + level) end
    local at = " at level " .. 21 + level
    expectEqual("the names in the rows" .. at, game.names(), rows)
    expectEqual("the name at the top" .. at, game.bestName(), name)
    game.expectFit("signs" .. at)
  end
  expectEqual("nothing is left to compare, no sign", game.top(), nothingToCompare("levels 25-27"))

  game.askToDelete(2)
  expectEqual("the question names the zone alone", game.box.text,
    "Delete this session?\nThe Barrens, 12/22/26, 8,000 XP per hour")
end

-- One open zone, and an entry without a list of zones: rows, sizes and places are the same, compared or not.
for _, level in ipairs({ 23, 40 }) do
  local function look(entry)
    local game = open({ entry }, { level = level })
    game.point(1)
    local vertically, horizontally = game.rowPlaces(1)
    return table.concat({ game.rows(), game.top(), game.size(), vertically, horizontally, game.names(), game.bestName(),
      game.namePlaces(1), game.bestNamePlaces(), game.tooltip() }, "\n")
  end
  expectEqual("one open zone, level " .. level,
    look(spendIn(newEntry(21, nil, 3600, "Anna", 7000, 23, 23), { "Wailing Caverns", 3600 })),
    look(newEntry(21, "Wailing Caverns", 3600, "Anna", 7000, 23, 23)))
end

-- "Not compared in a dungeon": the whole is 7 lower, at every Text Size, also in a frame that has shown a row with a
-- bar before. A letter is 6 wide.
for scale, middle in pairs({ 12, [1.1] = 12.7, [2] = 19 }) do
  local at = ", Text Size " .. scale
  local entries = {}
  for index = 1, 12 do -- every second one is compared, and three kinds of names take turns
    entries[index] = newEntry(21, "Zone", 3600, "Anna", 7000, 22, index % 2 == 0 and 23 or 30)
    if index % 3 == 1 then spendIn(entries[index], { "Cave", 3600, "party" }) end
    if index % 3 == 2 then spendIn(entries[index], { "Zone", 1900 }, { "Core", 1700, "raid" }) end
  end
  local names = { [0] = "Zone", "[dungeon] Cave", "Zone + [raid]" }
  local places = {
    [0] = ("0 %g"):format(24 * scale), ("0 %g, %g %g"):format(18 * scale, 21 * scale, 24 * scale),
    ("0 %g, %g %g"):format(36 * scale, 39 * scale, 18 * scale),
  }
  local game = open(entries)
  game.setScale(scale)
  local first = 1
  for _, step in ipairs({ 0, 1, 1, 1, 3, 1, -2, -1, -4 }) do
    game.scroll(step)
    first = first + step
    game.expectFit("signs" .. at .. ", from entry " .. first)
    local expected = {}
    for index = 1, 5 do
      local entry = first + index - 1
      expected[index] = names[entry % 3]
      expectEqual(("places of the name of entry %d%s"):format(entry, at), game.namePlaces(index),
        ("6 %g: %s"):format(entry % 2 == 0 and middle or middle + 7, places[entry % 3]))
    end
    expectEqual("names from entry " .. first .. at, game.names(), table.concat(expected, "\n"))
  end
  expectEqual("the name at the top" .. at, game.bestName(), names[2]) -- entry 2, the first one that is compared
  expectEqual("its places" .. at, (game.bestNamePlaces():gsub("^(%S+) %S+:", "%1")), "0.000 " .. places[2])
end

do -- "Largest text": the plus and its sign count for the width
  local name = "Contraforte de Eira dos Montes"
  local game = open({ spendIn(newEntry(21, nil, 3600, "Anna", 7000, 23, 23), { name, 1900 },
    { "Ravina Brado Guerreiro", 1700, "pvp" }) })
  for _, scale in ipairs({ 1, 2 }) do
    game.setScale(scale)
    local width = ((#name + #" +") * 6 + 21 + #"7,000" * 7) * scale + 16
    expectEqual("size with a plus, Text Size " .. scale, game.size(),
      EDGES + math.max(256, width) .. (scale == 1 and " 398" or " 574"))
    game.expectFit("a plus, Text Size " .. scale)
  end
end

-- Pointing at an entry with zones, for a character of level 23. Each case: its length, its last level, the lines about
-- zones with the blank one below them, the reasons with the blank one above them, its zones
local AMOUNTS = "Total: 6,000%s\nKills: 4,000 (gold)\nQuests: 1,500 (gold)\nOther: 500 (gold)"
local OTHER_LEVEL = "Ended at level 52 and you're level 23, so it isn't compared. (white)"
local SHORT = "Too short to compare: under 10 minutes. (white)"
for name, case in pairs({
  ["compared, one open zone"] = { 3600, 23, "", "", { "Westfall", 3600 } },
  ["both reasons, one open zone"] = { 300, 52, "", "\n\n" .. OTHER_LEVEL .. "\n" .. SHORT, { "Silithus", 300 } },
  ["compared, a dungeon run"] = { 3600, 23, CAVERNS .. ": 52 Min (gold)\nThe Barrens: 8 Min (gold)\n\n", "",
    { "Wailing Caverns", 3120, "party" }, { "The Barrens", 480 } },
  ["dungeon at another level"] = { 3600, 52,
    "<questlog-questtypeicon-dungeon 16x16> Stratholme (Dungeon): 50 Min (gold)\n"
      .. "Eastern Plaguelands: 8 Min (gold)\nOther places: 2 Min (gold)\n\n", "\n\n" .. OTHER_LEVEL,
    { "Stratholme", 3000, "party" }, { "Eastern Plaguelands", 480 } },
  ["both reasons, a battleground"] = { 300, 52,
    "<questlog-questtypeicon-pvp 16x16> Warsong Gulch (Battleground): 5 Min (gold)\n\n",
    "\n\n" .. OTHER_LEVEL .. "\n" .. SHORT, { "Warsong Gulch", 300, "pvp" } },
}) do
  local entry = spendIn(newEntry(21, nil, case[1], "Anna", { 4000, 1500, 500 }, case[2], case[2]), unpack(case, 5))
  local game = open({ entry, newEntry(20, "Duskwood", 3600, "Mossbeard", { 10000, 3000, 1000 }, 22, 23) })
  -- The first line is white in any case. What the stand-in marks is a white one further down.
  local expected = "ANCHOR_RIGHT " .. case[3] .. AMOUNTS:format(case[3] == "" and "" or " (white)") .. case[4]
  for _ = 1, 2 do -- "From the row to its X and back"
    game.point(1)
    expectEqual("tooltip, " .. name, game.tooltip(), expected)
    game.pointAtX(1)
    expectEqual("tooltip of the X, " .. name, game.tooltip(), "ANCHOR_RIGHT Delete (gold)")
  end
  game.point(2)
  expectEqual("tooltip of the row below, " .. name, game.tooltip(), DUSKWOOD)
end

do -- from Reset to the row, with zones as the tracker notes them
  local zones = spendIn({}, { "Wetlands", 480 }, { "Uldaman", 1320, "party" }).zones
  local game = open(savedEntries(), { session = { zones = zones } })
  game.press("Reset")
  expectEqual("the names after Reset", game.names(),
    "[dungeon] Uldaman\nFelwood\nDuskwood\nWestfall\nUnknown")
  expectEqual("the row lights up after Reset", game.flashes(), "Uldaman")
  expectEqual("the best session after Reset", game.bestName(), "Duskwood")
  game.point(1)
  expectEqual("the tooltip after Reset", game.tooltip():match("^(.-)\n\n"),
    "ANCHOR_RIGHT <questlog-questtypeicon-dungeon 16x16> Uldaman (Dungeon): 22 Min (gold)\nWetlands: 8 Min (gold)")
end

do -- The rows take no clicks: they are plain frames, by which the mouse drags the window itself.
  local row = open(savedEntries()).GoblinHubXPHistory.list.getRows()[1]
  expectEqual("the type of a row", row.frameType, "Frame")
  assert(row.takesMouse and not row.takesClicks and not row.dragButton and not row.clicks, "an XP row takes clicks")
  for script in pairs(row.scripts) do
    assert(script == "OnEnter" or script == "OnLeave", "an XP row listens to " .. script)
  end
end

-- Deleting

local function threeEntries()
  return {
    newEntry(23, "Felwood", 3600, "Anna", 5000, 23, 23), newEntry(22, "Westfall", 3600, "Anna", 10000, 22, 23),
    newEntry(21, "Tanaris", 3600, "Anna", 2500, 22, 22),
  }
end
local function zonesIn(entries)
  local zones = {}
  for index, entry in ipairs(entries) do zones[index] = entry.zone end
  return table.concat(zones, ", ")
end

do
  local entries = threeEntries()
  local game = open(entries)
  game.askToDelete(2)
  expectEqual("the question", game.box.text, "Delete this session?\nWestfall, 12/22/26, 10,000 XP per hour")
  expectEqual("with a gamepad it waits", game.box.question.skipGamepadAutoFocus, true)
  expectEqual("not deleted before the answer", zonesIn(entries), "Felwood, Westfall, Tanaris")
  game.box.press("Delete")
  expectEqual("delete one", zonesIn(entries), "Felwood, Tanaris")
  expectEqual("best session deleted, the next best one", game.top(),
    "5,000 | Felwood | 12/23/26 1 Hr Level 23 Anna |  |  | light")
  expectEqual("best session deleted, rows", game.rows(),
    "Felwood | 5,000 | 12/23/26 1 Hr Level 23 Anna | gold 100%\n"
      .. "Tanaris | 2,500 | 12/21/26 1 Hr Level 22 Anna | gray 50%")
  for _ = 1, 2 do
    game.askToDelete(1)
    game.box.press("Delete")
  end
  expectEqual("last entry deleted", #entries, 0)
  expectEqual("last entry deleted, best session", game.top(), EMPTY_TOP)
end

do -- the last compared one is deleted
  local entries = savedEntries()
  for index = 7, 3, -1 do table.remove(entries, index) end
  local game = open(entries)
  game.askToDelete(2)
  game.box.press("Delete")
  expectEqual("the last compared one is deleted", game.top(), nothingToCompare("levels 21-23"))
  expectEqual("the last compared one is deleted, rows", game.rows(), LINES[1])
end

for _, answer in ipairs({ "Cancel", "Escape" }) do
  local entries = threeEntries()
  local game = open(entries)
  game.askToDelete(2)
  if answer == "Escape" then game.escape() else game.box.press(answer) end
  expectEqual("the question after " .. answer, game.box.isOpen, false)
  expectEqual("the history after " .. answer, game.isOpen(), true)
  expectEqual("saved after " .. answer, zonesIn(entries), "Felwood, Westfall, Tanaris")
end

do -- "Reset while the game asks"
  local entries = threeEntries()
  local game = open(entries)
  game.askToDelete(1)
  game.press("Reset")
  expectEqual("Reset while the game asks, rows", game.zones(), "Wetlands, Felwood, Westfall, Tanaris")
  game.box.press("Delete")
  expectEqual("Reset while the game asks, saved", zonesIn(entries), "Wetlands, Westfall, Tanaris")
end

-- Deleting all of them at once

local ALL_CHARACTERS = "They are from all your characters. You can't undo this."
local function expectQuestion(name, game, first, second)
  expectEqual(name, game.clearBox.isOpen and game.clearBox.text, first .. "\n\n" .. second)
end
-- Whether the history holds exactly these tables, in this order
local function expectSaved(name, entries, expected)
  expectEqual(name .. ", how many are saved", #entries, #expected)
  for place, entry in ipairs(expected) do
    assert(entries[place] == entry, ("%s: another one at place %d"):format(name, place))
  end
end

-- What the question says: how many are saved, and the text. Whether they are compared does not matter.
for count, case in pairs({
  [1] = { "Delete the only session in your XP history?", "You can't undo this." },
  [2] = { "Delete all 2 sessions in your XP history?", ALL_CHARACTERS },
  [12] = { "Delete all 12 sessions in your XP history?", ALL_CHARACTERS },
  [1000] = { "Delete all 1,000 sessions in your XP history?", ALL_CHARACTERS },
}) do
  for _, level in ipairs({ 23, 52 }) do
    local at = (", %d saved, level %d"):format(count, level)
    local entries = {}
    for index = 1, count do entries[index] = newEntry(21, "Westfall", 3600, "Anna", 7000, 23, 23) end
    local game = open(entries, { level = level })
    expectEqual("whether they are compared" .. at, game.top():find("No best session yet", 1, true) == nil, level == 23)
    game.expectFit("with the button" .. at)
    game.askToClear()
    expectQuestion("the question" .. at, game, case[1], case[2])
    expectEqual("how many are saved while it asks" .. at, #entries, count)
    game.clearBox.press("Delete")
    expectEqual("what is left" .. at, next(entries), nil)
    expectEqual("the window" .. at, game.top(), EMPTY_TOP)
    expectEqual("the title" .. at, game.title(), "Best XP per Hour, Levels " .. (level == 23 and "21-23" or "50-52"))
    expectEqual("the height" .. at, game.GoblinHubXPHistory.height, 398)
    game.expectFit("cleared" .. at)
  end
end

do
  local entries = threeEntries()
  local game = open(entries)
  local before, sounds = game.saved(), #game.sounds
  game.clearButton.scripts.OnEnter(game.clearButton, true)
  expectEqual("the tooltip of the button", game.tooltip(), "ANCHOR_BOTTOMRIGHT Deletes every saved XP session of all "
    .. "your characters.\nAsks first. Your current session and your settings are kept. (gold)")
  game.askToClear()
  expectEqual("the tooltip after the click", game.tooltip(), "")
  expectEqual("no session went with the click", zonesIn(entries), "Felwood, Westfall, Tanaris")
  local question = game.clearBox.question
  expectEqual("how the question behaves", standIns.listFields({
    button1 = question.button1, button2 = question.button2, timeout = question.timeout, whileDead = question.whileDead,
    hideOnEscape = question.hideOnEscape, showAlert = question.showAlert,
    enter = tostring(question.enterClicksFirstButton), cover = tostring(question.fullScreenCover),
    waitsForGamepad = question.skipGamepadAutoFocus,
  }), "button1 Delete, button2 Cancel, cover nil, enter nil, hideOnEscape true, showAlert true, timeout 0, "
    .. "waitsForGamepad true, whileDead true")
  game.clearBox.press("Delete")
  expectEqual("the question after Delete", game.clearBox.isOpen, false)
  expectEqual("the button after Delete", game.clearButton:IsVisible(), false)
  expectEqual("sounds of ours", #game.sounds, sounds)
  expectEqual("what else is saved", game.saved(), before)
  expectEqual("cleared, and after the next login", open(entries).top(), EMPTY_TOP)
end

-- Nothing goes without "Delete".
for way, leave in pairs({
  Cancel = function(game) game.clearBox.press("Cancel") end,
  Escape = function(game) game.escape() end,
  X = function(game) game.close() end,
  History = function(game) game.press("History") end,
  ["losing control"] = function(game) game.GoblinHubXPHistory:Hide() end,
  ["hiding the interface"] = function(game) game.showInterface(false) end,
}) do
  local entries = threeEntries()
  local expected = { unpack(entries) }
  local fields = standIns.describe(entries)
  local game = open(entries)
  local before = game.saved()
  game.askToClear()
  leave(game)
  expectEqual("the question after " .. way, game.clearBox.isOpen, false)
  expectEqual("the history after " .. way, game.isOpen(), way == "Cancel" or way == "Escape")
  expectSaved("after " .. way, entries, expected)
  expectEqual("the sessions after " .. way, standIns.describe(entries), fields)
  expectEqual("what else is saved after " .. way, game.saved(), before)
end

-- What is saved while it asks stays. isAnew: whether the player asks once more
for _, isAnew in ipairs({ false, true }) do
  local at = isAnew and ", after another click" or ""
  local entries = threeEntries()
  local game = open(entries)
  game.askToClear()
  game.press("Reset")
  local new = entries[1]
  expectEqual("saved while it asks" .. at, game.zones(), "Wetlands, Felwood, Westfall, Tanaris")
  expectQuestion("the question does not change" .. at, game, "Delete all 3 sessions in your XP history?",
    ALL_CHARACTERS)
  if isAnew then
    game.askToClear()
    expectQuestion("the question counts anew", game, "Delete all 4 sessions in your XP history?", ALL_CHARACTERS)
  end
  game.clearBox.press("Delete")
  expectSaved("what is left" .. at, entries, isAnew and {} or { new })
  expectEqual("the window after it" .. at, game.top(), isAnew and EMPTY_TOP or "6,000" .. ONLY_ONE)
  game.expectFit("after it" .. at)
end

do -- A new level changes the title, and neither the question nor what it has counted.
  local entries = threeEntries()
  local game = open(entries)
  game.askToClear()
  game.reachLevel(25)
  expectEqual("the title with a new level", game.title(), "Best XP per Hour, Levels 23-25")
  expectQuestion("the question with a new level", game, "Delete all 3 sessions in your XP history?", ALL_CHARACTERS)
  game.clearBox.press("Delete")
  expectEqual("all of them go", #entries, 0)
  expectEqual("the title after that", game.title(), "Best XP per Hour, Levels 23-25")
end

do -- Never two questions at once. Each closes the other and deletes nothing by that.
  local entries = threeEntries()
  local game = open(entries)
  game.askToClear()
  game.askToDelete(2)
  expectEqual("the question about one closes the other", game.clearBox.isOpen, false)
  game.box.press("Delete")
  expectEqual("only that one goes", zonesIn(entries), "Felwood, Tanaris")
  game.askToDelete(1)
  game.askToClear()
  expectEqual("the question about all closes the other", game.box.isOpen, false)
  game.clearBox.press("Cancel")
  expectEqual("no question is left", game.box.isOpen or game.clearBox.isOpen, false)
  expectEqual("nothing goes", zonesIn(entries), "Felwood, Tanaris")
end

do -- The list is scrolled to its end, and begins at its top with what came meanwhile.
  local entries = {}
  for index = 1, 200 do entries[index] = newEntry(21, "Zone " .. index, 3600, "Anna", 7000, 23, 23) end
  local game = open(entries)
  game.scroll(195)
  game.askToClear()
  game.press("Reset")
  game.scroll(195)
  game.expectFit("the button while the player scrolls")
  game.clearBox.press("Delete")
  expectEqual("the only row", game.zones(), "Wetlands")
  expectEqual("the list is at its top", game.distance(1), 0)
end

do -- An error in the tracker, here at every session: the history has drawn itself before it comes, after a deletion of
  -- one and of all, and it is handed on once.
  local entries = threeEntries()
  for _ = 1, 40 do table.insert(entries, newEntry(1, "Ashenvale", 3600, "Anna", 1, 23, 23)) end
  local game = open(entries)
  game.press("Reset")
  local calls, zones = 0, nil
  game.breakFunction("forgetEnd", function()
    calls = calls + 1
    zones = zones or game.zones()
  end)
  game.askToDelete(2)
  game.box.press("Delete")
  expectEqual("what the rows said when it came", zones, "Wetlands, Westfall, Tanaris, Ashenvale, Ashenvale")
  expectEqual("what is saved after an error", zonesIn(entries):sub(1, 27), "Wetlands, Westfall, Tanaris")
  expectEqual("one error handed on", #game.reported .. " " .. calls, "1 1")
  game.clear()
  expectEqual("nothing is saved after an error", #entries, 0)
  expectEqual("the window after an error", game.top(), EMPTY_TOP)
  expectEqual("one more of 43", #game.reported .. " " .. calls, "2 44")
end

do -- the place in the list
  local entries = {}
  for index = 1, 30 do entries[index] = newEntry(21, "Zone " .. index, 3600, "Anna", 7000, 23, 23) end
  local game = open(entries)
  game.scroll(10.5)
  game.askToDelete(3)
  game.box.press("Delete")
  expectEqual("the rows after a deletion", game.zones(), "Zone 11, Zone 12, Zone 14, Zone 15, Zone 16, Zone 17")
  expectEqual("the place in the list after a deletion", game.distance(11), 10.5)
end

-- Opening and closing

-- At the highest level too, and with and without a session
for _, level in ipairs({ 23, 60 }) do
  for _, session in ipairs({ { level = level }, false }) do
    local at = (", level %d, %s"):format(level, session and "with a session" or "no session")
    local game = newGame(savedEntries(), { level = level, session = session })
    if not session then game.type("") end
    local sounds = #game.sounds
    expectEqual("button at first" .. at, game.button(), "Up")
    expectEqual("listens at first" .. at, game.listens(), false)
    game.press("History")
    expectEqual("the button opens the window" .. at, game.isOpen(), true)
    expectEqual("button while open" .. at, game.button(), "Down")
    expectEqual("listens while open" .. at, game.listens(), true)
    game.press("History")
    expectEqual("the button closes the window" .. at, game.isOpen(), false)
    expectEqual("button after closing" .. at, game.button(), "Up")
    expectEqual("listens after closing" .. at, game.listens(), false)
    expectEqual("sounds of the button" .. at, table.concat(game.sounds, " ", sounds + 1), "on quit")
  end
end

do
  local game = open(savedEntries())
  game.close()
  expectEqual("open after the X", game.isOpen(), false)
  expectEqual("button after the X", game.button(), "Up")
  expectEqual("sounds of the X", table.concat(game.sounds, " "), "on quit")

  game.press("History")
  game.type("")
  expectEqual("open after the tracker was closed", game.isOpen(), true)
  game.type("")
  expectEqual("button after the tracker was closed and opened", game.button(), "Down")

  game.showInterface(false)
  expectEqual("listens while the interface is hidden", game.listens(), false)
  game.showInterface(true)
  expectEqual("open after the interface was hidden", game.isOpen(), false)
  expectEqual("button after the interface was hidden", game.button(), "Up")
end

-- Reset while it is open: the new entry stands on top and lights up, compared or not.
for name, case in pairs({
  compared = { {}, "Wetlands | 6,000 | 12/24/26 30 Min Level 22-23 Anna | gray 43%", BEST },
  ["the new best one"] = { { kills = 6000 }, "Wetlands | 14,000 | 12/24/26 30 Min Level 22-23 Anna | gold 100%",
    "14,000 | Wetlands | 12/24/26 30 Min Level 22-23 Anna |  |  | light" },
  ["too short to be compared"] = { { activeSeconds = 120 },
    "Wetlands | 90,000 | 12/24/26 2 Min Level 22-23 Anna | no bar", BEST },
  ["another level"] = { { startLevel = 19, level = 20 },
    "Wetlands | 6,000 | 12/24/26 30 Min Level 19-20 Anna | no bar", BEST },
}) do
  local game = open(savedEntries(), { session = case[1] })
  game.scroll(2)
  game.press("Reset")
  expectEqual("saved while open, " .. name, game.rows():match("^[^\n]+"), case[2])
  expectEqual("saved while open, best session, " .. name, game.top(), case[3])
  expectEqual("the new entry lights up, " .. name, game.flashes(), "Wetlands")
end

do -- "History open": the session is saved because the player enters another dungeon, and the tracker goes on.
  local game = open(savedEntries(), { session = { zones = { { name = "Wetlands", seconds = 1800 } } } })
  game.press("Resume")
  game.scroll(2)
  game.instance = { "Scholomance", "party" }
  game.fire("ZONE_CHANGED_NEW_AREA")
  expectEqual("another dungeon while open", game.rows():match("^[^\n]+"),
    "Wetlands | 6,000 | 12/24/26 30 Min Level 22-23 Anna | gray 43%")
  expectEqual("the entry of the last dungeon lights up", game.flashes(), "Wetlands")
  expectEqual("the last dungeon, best session", game.top(), BEST)
end

-- What Reset told stays until the next Start, or until that session is deleted: then the tracker lets go of it at once,
-- large, small and closed, and at the highest level too. Deleting another one changes nothing, also one with the same
-- place, day and amounts.
for _, level in ipairs({ 23, 60 }) do
  local isHighest = level == 60
  local AFTER_RESET = "Session saved / 6,000 per hour |  | " .. (isHighest and "" or "0")
    .. " | 2,000 | 900 | 100 | 3,000"
  local AT_REST = isHighest and "Max Level |  |  |  |  |  | "
    or "No session / Start one to count your XP. |  | 0 |  |  |  | "
  for _, form in ipairs({ "large", "small", "closed" }) do
    local at = (", level %d, the tracker %s"):format(level, form)
    local entries = threeEntries()
    table.insert(entries, 1, newEntry(24, "Wetlands", 1800, "Anna", { 2000, 900, 100 }, level - 1, level))
    local twin = entries[1]
    local game = open(entries, { level = level })
    local tracker = game.GoblinHubXPTracker
    game.press("Reset")
    expectEqual("the saved session stands before its twin" .. at, entries[2], twin)
    expectEqual("right after Reset" .. at, game.told() .. game.note(), AFTER_RESET .. " | soft")
    for _, change in ipairs({ function() game.type("") end, function() game.press("History") end,
      function() game.setScale(2) end }) do
      change()
      if not tracker:IsVisible() then game.type("") end
      if not game.isOpen() then game.press("History") end
      expectEqual("what Reset told stays" .. at, game.told(), AFTER_RESET)
    end
    game.setScale(1)

    if form == "small" then standIns.clickArrow(tracker, "Minimize") elseif form == "closed" then game.type("") end
    local function expectTold(name, expected)
      if form == "small" then
        expectEqual(name .. ", small" .. at, standIns.readWords(tracker), (expected:match("^(.-) |")))
        game.pointAtTracker()
        local says = isHighest and "Max Level" or "No session\nRested: 0 (gold)"
        if expected == AFTER_RESET then
          says = "Session saved\n" .. (isHighest and "Max Level (white)" or "Rested: 0 (gold)")
            .. "\n\nTotal: 3,000 (gold)\nKills: 2,000 (gold)\nQuests: 900 (gold)\nOther: 100 (gold)"
        end
        expectEqual(name .. ", the tooltip" .. at, game.tooltip():match(" %-?%d+ %-?%d+ (.*)$"), says)
        standIns.clickArrow(tracker, "Maximize")
      elseif form == "closed" then
        game.type("")
      end
      expectEqual(name .. at, game.told(), expected)
      if form == "small" then standIns.clickArrow(tracker, "Minimize") elseif form == "closed" then game.type("") end
    end
    for _, row in ipairs({ 2, 3 }) do -- the twin, and then Westfall
      game.askToDelete(row)
      game.box.press("Delete")
    end
    expectEqual("others were deleted" .. at, zonesIn(entries), "Wetlands, Felwood, Tanaris")
    expectTold("after others were deleted", AFTER_RESET)
    local sounds = #game.sounds
    game.askToDelete(1)
    game.box.press("Delete")
    expectEqual("the session is gone" .. at, zonesIn(entries), "Felwood, Tanaris")
    expectEqual("no sound of that" .. at, #game.sounds, sounds)
    expectTold("after it was deleted", AT_REST)
  end
end

do -- the next Start
  local game = open({})
  game.press("Reset")
  game.press("Start")
  expectEqual("what Reset told, after Start", game.told() .. " | " .. game.note(),
    "First minute | -- | 0 | 0 | 0 | 0 | 0 | Your rate shows after one minute.")
end

do -- not worth saving, and saved while the history is closed
  local game = open(savedEntries(), { session = { activeSeconds = 41 } })
  game.press("Reset")
  expectRows("not worth saving", game, 1)
  expectEqual("not worth saving, nothing lights up", game.flashes(), "")
  game = newGame(savedEntries())
  game.press("Reset")
  expectEqual("open after Reset", game.isOpen(), false)
  game.press("History")
  expectEqual("shown at the next opening", game.zones():match("^%a+"), "Wetlands")
  expectEqual("it does not light up later", game.flashes(), "")
end

-- The XP tracker gets small while the history is open.
for name, close in pairs({
  X = function(game) game.close() end, Escape = function(game) game.escape() end,
}) do
  local game = open(savedEntries())
  local place, rows = game.place(), game.rows()
  standIns.clickArrow(game.GoblinHubXPTracker, "Minimize")
  expectEqual("open after the tracker got small", game.isOpen(), true)
  expectEqual("place after the tracker got small", game.place(), place)
  expectEqual("rows after the tracker got small", game.rows(), rows)
  expectEqual("History in the small tracker works", pcall(game.press, "History"), false)
  close(game)
  expectEqual("open after " .. name .. " beside the small tracker", game.isOpen(), false)
  standIns.clickArrow(game.GoblinHubXPTracker, "Maximize")
  expectEqual("button in the large tracker after " .. name, game.button(), "Up")
  game.press("History")
  expectEqual("opened again after " .. name, game.isOpen(), true)
end

do -- Escape ends the question first, and then the history, but never the tracker.
  local entries = threeEntries()
  local game = open(entries)
  game.askToDelete(1)
  game.escape()
  game.escape()
  expectEqual("the history after another Escape", game.isOpen(), false)
  expectEqual("the tracker after another Escape", game.GoblinHubXPTracker:IsVisible(), true)
  expectEqual("saved after another Escape", zonesIn(entries), "Felwood, Westfall, Tanaris")
end

for name, close in pairs({ -- The history is closed while it asks.
  X = function(game) game.close() end, History = function(game) game.press("History") end,
}) do
  local entries = threeEntries()
  local game = open(entries)
  game.askToDelete(2)
  close(game)
  expectEqual("the XP history after " .. name, game.isOpen(), false)
  expectEqual("its question after " .. name, game.box.isOpen, false)
  expectEqual("saved after " .. name, zonesIn(entries), "Felwood, Westfall, Tanaris")
end

-- A new level while it is open

do -- "The best session falls out"
  local entries = {}
  for index = 1, 12 do entries[index] = newEntry(21, "Zone " .. index, 3600, "Anna", 5000, 22, 22) end
  entries[3] = newEntry(21, "Zone 3", 3600, "Anna", 20000, 20, 20)
  entries[4] = newEntry(21, "Zone 4", 3600, "Anna", 10000, 21, 21)
  local game = open(entries, { level = 22, session = false })
  game.scroll(1.5)
  local function expectList(name, third, fourth, fifth)
    expectEqual(name .. ", distance", game.distance(2), 1.5)
    expectEqual(name .. ", rows", game.rows():match("Zone 3.-Zone 5[^\n]+"),
      "Zone 3 | 20,000 | 12/21/26 1 Hr Level 20 Anna | " .. third .. "\n"
        .. "Zone 4 | 10,000 | 12/21/26 1 Hr Level 21 Anna | " .. fourth .. "\n"
        .. "Zone 5 | 5,000 | 12/21/26 1 Hr Level 22 Anna | " .. fifth)
    expectEqual(name .. ", zones", game.zones(), "Zone 2, Zone 3, Zone 4, Zone 5, Zone 6, Zone 7")
  end
  expectEqual("before the level, title", game.title(), "Best XP per Hour, Levels 20-22")
  expectEqual("before the level, best session", game.top():match("| (Zone %d+) |"), "Zone 3")
  expectList("before the level", "gold 100%", "gray 50%", "gray 25%")
  local corner = game.place():match("^%d+")
  game.reachLevel(23)
  expectEqual("the best session falls out, title", game.title(), "Best XP per Hour, Levels 21-23")
  expectEqual("the best session falls out", game.top(),
    "10,000 | Zone 4 | 12/21/26 1 Hr Level 21 Anna |  |  | light")
  expectList("the best session falls out", "no bar", "gold 100%", "gray 50%")
  expectEqual("the best session falls out, left edge", game.place():match("^%d+"), corner)
  game.expectFit("the best session falls out")

  game.reachLevel(24)
  expectList("another level", "no bar", "no bar", "gold 100%")
  game.reachLevel(25)
  expectEqual("nothing is left to compare", game.top(), nothingToCompare("levels 23-25"))
  expectList("nothing is left to compare", "no bar", "no bar", "no bar")
end

do -- "While the game asks"
  local entries = threeEntries()
  local game = open(entries)
  game.askToDelete(3)
  local text = game.box.text
  game.reachLevel(26)
  expectEqual("the question after a new level", game.box.isOpen and game.box.text, text)
  game.box.press("Delete")
  expectEqual("deleted after a new level", zonesIn(entries), "Felwood, Westfall")
end

do -- a new entry lights up, and Reset right after the level
  local game = open(savedEntries(), { session = { level = 23 } })
  game.press("Resume")
  game.reachLevel(24)
  game.gain(100)
  game.pass(60)
  game.press("Reset")
  expectEqual("Reset after a new level", game.rows():match("^[^\n]+"),
    "Wetlands | 6,960 | 12/24/26 31 Min Level 22-24 Anna | gray 50%")
  expectEqual("Reset after a new level, lights up", game.flashes(), "Wetlands")
  game.reachLevel(25)
  expectEqual("a new level ends the light", game.flashes(), "")
  expectEqual("a new level under the new entry", game.title(), "Best XP per Hour, Levels 23-25")
end

do -- the highest level, and a level that comes while it is closed
  local game = open({ newEntry(21, "Silithus", 3600, "Anna", 30000, 57, 58) }, { level = 59, session = false })
  game.reachLevel(60)
  expectEqual("the highest level, title", game.title(), "Best XP per Hour, Levels 58-60")
  expectEqual("the highest level, best session", game.top(), "30,000" .. ONLY_ONE)

  game = open(savedEntries())
  game.close()
  game.type("") -- which would draw, too
  local texts = game.texts
  game.reachLevel(24)
  expectEqual("texts written for a new level while closed", game.texts, texts)
  game.type("")
  game.press("History")
  expectEqual("the title at the next opening", game.title(), "Best XP per Hour, Levels 22-24")

  texts = game.texts
  game.changeColorblindMode()
  expectEqual("texts written for colorblind mode", game.texts, texts)
end

do -- while the player drags it
  local game = open(savedEntries())
  local history = game.GoblinHubXPHistory
  local anchors = 0 -- set by the addon. The client moves the window without them.
  for _, method in ipairs({ "ClearAllPoints", "SetPoint" }) do
    local original = history[method]
    history[method] = function(...)
      anchors = anchors + 1
      return original(...)
    end
  end

  game.startDrag(history, 500, 60)
  game.reachLevel(24)
  expectEqual("a new level during a drag, anchors", anchors, 0)
  expectEqual("a new level during a drag, title", game.title(), "Best XP per Hour, Levels 22-24")
  expectEqual("a new level during a drag, rows", game.rows(),
    (table.concat(LINES, "\n", 1, 5):gsub("gray 50%%", "no bar"))) -- Westfall falls out
  game.carryOn(history, 700, 100)
  game.drop(history)
  assert(anchors > 0, "the end of the drag does not hold the corner")
  expectEqual("dropped after a new level", game.place(), "700 to 1004, 100 to 498")
  anchors = 0
  game.setScale(1)
  assert(anchors > 0, "nothing holds the corner after the drag")
  game.close()
  game.press("History")
  expectEqual("dropped after a new level and opened again", game.place(), "700 to 1004, 100 to 498")

  anchors = 0
  game.startDrag(history, 300, 50)
  game.reachLevel(25)
  expectEqual("closed in the middle of a drag, anchors before", anchors, 0)
  game.escape()
  expectEqual("closed in the middle of a drag, open", game.isOpen(), false)
  expectEqual("closed in the middle of a drag, moving", history.isMoving, false)
  game.press("History")
  expectEqual("closed in the middle of a drag and opened again", game.place(), "300 to 604, 50 to 448")
end

-- The place on the screen

local XP_TRACKER, BESIDE_IT = "308 to 560, 217.5 to 550.5", "568 to 872, 217.5 to 615.5"

do
  local game = open(savedEntries())
  local history, tracker = game.GoblinHubXPHistory, game.GoblinHubXPTracker
  expectEqual("the XP tracker alone", game.place(tracker), XP_TRACKER)
  expectEqual("beside it", game.place(), BESIDE_IT)
  expectEqual("raised", game.raised, history)
  expectEqual("moved before a drag", game.hasMovedWindow(), false)
  game.close()
  game.drag(tracker, 1000, 100)
  game.press("History")
  expectEqual("left of a tracker on the right", game.place(), "688 to 992, 100 to 498")
  game.drag(tracker, 100, 300)
  expectEqual("the history does not follow the tracker", game.place(), "688 to 992, 100 to 498")
end

do -- a bag that leaves no room beside the tracker: the history lies over that and ends 8 before the bag
  local game = newGame(savedEntries())
  game.openBag(800, 1315, 382, 440)
  game.press("History")
  expectEqual("no room, XP history", game.place(), "488 to 792, 217.5 to 615.5")
  expectEqual("no room, on top", game.raised, game.GoblinHubXPHistory)
end

do -- "Dragged", also after a reload
  local game = open(savedEntries())
  game.drag(game.GoblinHubXPHistory, 700, 100)
  expectEqual("moved after a drag", game.hasMovedWindow(), true)
  game.close()
  game.press("History")
  expectEqual("dragged and opened again", game.place(), "700 to 1004, 100 to 498")
  game = open(savedEntries(), { places = { GoblinHubXPHistory = { 700, SCREEN_HEIGHT - 100 } } })
  expectEqual("dragged and opened after a reload", game.place(), "700 to 1004, 100 to 498")
  game.setScale(2)
  expectEqual("the corner stays at 200%", game.place():match("^700 to %d+, 100 to 674$"), game.place())
  game.resetPlaces()
  expectEqual("moved after Reset Position", game.hasMovedWindow(), false)
end

-- Reset Position. Each case says where both windows then stand, first the tracker, which the second case has closed.
for name, places in pairs({
  ["both open"] = { XP_TRACKER, BESIDE_IT }, ["the tracker closed"] = { nil, "16 to 320, 185 to 583" },
}) do
  local game = open(savedEntries())
  local frames = { "GoblinHubXPTracker", "GoblinHubXPHistory" }
  for index, frame in ipairs(frames) do game.drag(game[frame], 900 - 300 * index, 20 + 40 * index) end
  if name == "the tracker closed" then game.type("") end
  game.resetPlaces()
  for index, frame in ipairs(frames) do
    local at = (", %s, %s"):format(name, frame)
    expectEqual("Reset Position" .. at, game[frame]:IsShown() and game.place(game[frame]) or nil, places[index])
    expectEqual("Reset Position, counted as dragged" .. at, game[frame]:IsUserPlaced(), false)
  end
end

-- With a wide bag in the way the place depends on the tracker that a history opens beside: there is no room at its
-- side, and it still opens there.
do
  local function newWithBag()
    local game = newGame(savedEntries())
    game.type("")
    game.openBag(100, 800, 400, 658)
    game.type("")
    game.press("History")
    return game
  end
  local fresh, game = newWithBag(), newWithBag()
  game.drag(game.GoblinHubXPTracker, 16, 20)
  game.drag(game.GoblinHubXPHistory, 300, 20)
  game.resetPlaces()
  for name, place in pairs({
    GoblinHubXPTracker = "808 to 1060, 217.5 to 550.5", GoblinHubXPHistory = "1061 to 1365, 217.5 to 615.5",
  }) do
    expectEqual("never dragged beside a wide bag, " .. name, fresh.place(fresh[name]), place)
    expectEqual("reset beside a wide bag, " .. name, game.place(game[name]), place)
  end
end

do -- the XP history, dragged and closed
  local game = open(savedEntries())
  game.drag(game.GoblinHubXPHistory, 700, 100)
  game.close()
  game.resetPlaces()
  expectEqual("closed after the reset", game.isOpen(), false)
  expectEqual("closed, moved after the reset", game.hasMovedWindow(), false)
  game.press("History")
  expectEqual("opened after the reset", game.place(), BESIDE_IT)
end

print("xp_history_test: ok")
