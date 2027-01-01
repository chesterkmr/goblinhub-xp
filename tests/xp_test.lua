-- Run from the repo root: luajit tests/xp_test.lua
-- Loads the files of GoblinHubXP.toc with stand-ins for the bags and the game's functions, gives the character XP,
-- plays logging in and out, the clock, the way through several zones, the mouse and the Text Size, and looks at what
-- the XP window shows, what it saves and where it stands. Also at the lines in the chat, at the button at the minimap
-- with its pause sign, at the entry in the game's addon list there, and at Reset Position. What the TOC lets the game
-- save is copied from one login to the next. The stand-ins stop the test at any global name they do not have.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "xp_frames")
local strict = standIns.strict
local toc = standIns.readToc()

local SCREEN_WIDTH, SCREEN_HEIGHT = 1365, 768
local SIZE = "252 333" -- of the window. Like all sizes and texts here it is written out and never read from the addon.
-- The widest part at 200% is the row with "To next level" and "88 Hr 88 Min".
local SIZE_AT_200 = 32 + 13 * 12 + 16 + 12 * 14 .. " 451"
-- From the left 16, room for a gold tracker as wide as this window, and 40. In the middle: 768 / 2 + 333 / 2
local FIRST_CORNER = 16 + 252 + 40 .. " 550.5"
local LETTER_WIDTH = 0.5 -- of the height of the font

-- Of the game's fonts at the normal Text Size
local FONT_HEIGHTS = {
  NumberFontNormalLarge = 16, GameFontNormal = 12, GameFontHighlight = 12, GameFontHighlightOutline = 12,
  GameFontHighlightSmall = 10, GameFontDisable = 12, NumberFontNormalRight = 14,
}

local FIRST_MINUTE = "Your rate shows after one minute."
-- After another dungeon, if nothing was saved
local NOTHING_TO_SAVE, LITTLE_TO_SAVE = "Not saved: nothing was counted.", "Not saved: under 1 XP per hour."
-- Without a session: what stands in the place of the number, as standIns.readWords tells it
local NO_SESSION, MAX_LEVEL = "No session / Start one to count your XP.", "Max Level"
local TOO_SHORT, NOTHING_COUNTED = "Not saved / It was under one minute.", "Not saved / Nothing was counted."
local TOO_LITTLE = "Not saved / It was under 1 XP per hour."
local function savedWith(perHour) return "Session saved / " .. perHour .. " per hour" end
local AN_HOUR = "4,000 | 1,500 | 500 | 6,000" -- Kills, Quests, Other and Total of the session that resume brings back
-- Then everything else, as game.words tells it: below the highest level, at it, and there after Reset
local RESTING = " |  | Start | no Reset | gray"
local RESTING_AT_HIGHEST = " |  | Start disabled | no Reset | gray, Rested too | no bar"
local RESET_AT_HIGHEST = " | Max Level | Start disabled | no Reset | gray, Rested too"

-- As game.listens() says it. The first: a session runs and the window is closed. The second: the window is open and no
-- session runs. With both, UPDATE_EXHAUSTION joins the first. The third: a session is paused and the window is closed.
-- At the highest level the button at the minimap has no pause sign.
local RUNNING_EVENTS = "CHAT_MSG_COMBAT_XP_GAIN PLAYER_LEVEL_CHANGED PLAYER_XP_UPDATE QUEST_TURNED_IN"
local VISIBLE_EVENTS = "PLAYER_LEVEL_CHANGED PLAYER_XP_UPDATE UPDATE_EXHAUSTION"
local PAUSED_EVENTS = "PLAYER_LEVEL_CHANGED"

local KILL = "Young Wolf dies, you gain 50 experience."

-- Stands for a text that the game hides from addons.
local HIDDEN = setmetatable({}, { __index = function() error("the addon looks into a hidden message", 2) end })

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

local function expectSameTable(name, before, after)
  if type(before) ~= "table" then return expectEqual(name, after, before) end
  for key, value in pairs(before) do expectSameTable(name .. "." .. key, value, after[key]) end
  for key in pairs(after) do assert(before[key] ~= nil, name .. "." .. key .. " is new") end
end

-- What the game writes to the disk and reads again: other tables with the same values.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = copy(member) end
  return result
end

-- A paused session of an hour with 6,000 XP, of which 300 are from this level. fields: those that differ.
local function newSession(fields)
  local session = {
    activeSeconds = 3600, kills = 4000, quests = 1500, other = 500, inLevel = 300, level = 20, xp = 500, xpMax = 1000,
    unnamed = 0, named = {},
  }
  for name, value in pairs(fields or {}) do session[name] = value end
  return session
end

-- One text of ours that counts as 600 wide in every font, nil for none.
local wideText

-- As the client shows it: of the words in a grammar code only one is left.
local function resolve(text) return (text:gsub("|4(.-):.-;", "%1")) end

-- saved: { character, account }, the two saved tables, what game.places returned, if windows were dragged, scale, the
-- game's Text Size, 1 if left out, and zone and instance, where the character is, Duskwood if left out.
-- arrival: "login", also if left out, or "reload".
-- fields: what differs from a character of level 20 with 200 of 1,000 XP. texts: texts of the client that differ.
local function newGame(saved, arrival, fields, texts)
  local game = { sounds = {}, chat = {}, scale = saved and saved.scale or 1, texts = 0 }
  game.player, game.serverTime = "Anna", 5000 -- a test can change them at any time, and where the character is
  game.zone, game.instance = saved and saved.zone or "Duskwood", saved and saved.instance
  if saved then game.groundLacks, game.failingPiece = saved.groundLacks, saved.failingPiece end
  local now = 1000
  local function getTime() return now end
  local after, callBack = standIns.newAfter(getTime)
  local tickers, callbacks = {}, {}
  local bag -- the edges of the game's bag window, nil while it is closed

  local xpGlobals, character = standIns.newXPGlobals()
  for name, value in pairs(fields or {}) do character[name] = value end

  -- Our own frames, with sizes, places and texts that can be measured

  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(SCREEN_WIDTH, SCREEN_HEIGHT)
  local edgesOf = standIns.addPlaces(game, Own, uiParent)

  local getFontInfo, getLineHeight = standIns.addFonts(Own, FONT_HEIGHTS)
  function Own:GetStringHeight() return (getLineHeight(self)) end
  function Own:GetUnboundedStringWidthForText(text)
    return text == wideText and 600 or #resolve(text) * self:GetStringHeight() * LETTER_WIDTH
  end
  local setText = Own.SetText
  function Own:SetText(text)
    game.texts = game.texts + 1
    setText(self, text)
  end
  function Own:SetAtlas(atlas) self.atlas = atlas end
  function Own:SetEnabled(enabled) self.isDisabled = not enabled end
  function Own:SetAlpha(alpha) self.alpha = alpha end

  -- A bar keeps its texture, and with it the mask, when it gets another atlas.
  function Own:GetStatusBarTexture()
    self.filling = self.filling or self:CreateTexture()
    return self.filling
  end
  function Own:SetStatusBarTexture(atlas) self:GetStatusBarTexture().atlas = atlas end
  function Own:AddMaskTexture(mask) self.mask = mask end
  function Own:SetStatusBarColor(...) self.barColor = { ... } end

  -- Motion: a glide remembers where it began.
  function Own:SetValue(value, interpolation)
    if not interpolation then
      self.glidesFrom = nil
    elseif value ~= self.value then
      self.glidesFrom = self.value
    end
    self.value = value
  end
  function Own:SetToTargetValue() self.glidesFrom = nil end
  function Own:Restart() self.isRunning = true end
  function Own:Stop() self.isRunning = false end

  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local function unregisterCallback(_, event, owner) callbacks[event][owner] = nil end
  local triggerEvent = standIns.newTrigger(callbacks)

  local function newTicker(seconds, callback)
    expectEqual("seconds between two ticks", seconds, 1)
    local ticker = {}
    tickers[ticker] = callback
    function ticker.Cancel() tickers[ticker] = nil end
    return ticker
  end

  local gold = { r = 1, g = 0.8, b = 0 }
  local tooltipGlobals, tooltip = standIns.newTooltip(gold)
  local slashCommands, specialFrames = {}, {}
  local globals = {
    ipairs = ipairs, pairs = pairs, next = next, type = type, tonumber = tonumber, table = table, math = math,
    CreateFrame = createFrame, UIParent = uiParent, UISpecialFrames = specialFrames, SlashCmdList = slashCommands,
    GetTime = getTime,
    issecretvalue = function(value) return value == HIDDEN end,
    C_Timer = { NewTicker = newTicker, After = after },
    ChatFrameUtil = strict("ChatFrameUtil", {
      DisplaySystemMessageInPrimary = function(text) table.insert(game.chat, text) end,
    }),
    PlaySound = function(sound) table.insert(game.sounds, sound) end,
    SOUNDKIT = strict("SOUNDKIT", {
      IG_MAINMENU_OPTION_CHECKBOX_ON = "on", IG_MAINMENU_OPTION_CHECKBOX_OFF = "off", IG_MAINMENU_QUIT = "quit",
    }),
    HOURS_MINUTES_SECONDS = "%.2d:%.2d:%.2d",
    TextSizeManager = strict("TextSizeManager", { GetScale = function() return game.scale end }),
    GetFontInfo = getFontInfo,
    EventRegistry = {
      RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback, TriggerEvent = triggerEvent,
    },
    CVarCallbackRegistry = { RegisterCallback = registerCallback, UnregisterCallback = unregisterCallback },
    Enum = strict("Enum", { StatusBarInterpolation = { ExponentialEaseOut = 1 } }),
    START = "Start", RESET = "Reset", TOTAL = "Total", QUEUED_STATUS_SUSPENDED = "Paused",

    GetServerTime = function() return game.serverTime end, GetRealZoneText = function() return game.zone end,
    UnitName = function(unit)
      expectEqual("whose name", unit, "player")
      return game.player
    end,

    ContainerFrameCombinedBags = strict("bag window", {
      IsVisible = function() return bag ~= nil end,
      GetLeft = function() return bag and bag.left end, GetRight = function() return bag.right end,
      GetTop = function() return bag and bag.top end, GetBottom = function() return bag.bottom end,
      GetEffectiveScale = function() return 1 end,
    }),
    NUM_CONTAINER_FRAMES = 0,
    GetMoneyString = function(copper) return copper .. "c" end, COPPER_PER_SILVER = 100, -- for measuring any row
    NORMAL_FONT_COLOR = gold, NineSliceUtil = { UpdateCornerCropping = function() end },
  }
  local historyGlobals, _, boxes = standIns.newHistoryGlobals(createFrame, game)
  for name, value in pairs(historyGlobals) do globals[name] = value end
  for name, value in pairs(standIns.newOptionsGlobals(game, createFrame, uiParent)) do globals[name] = value end
  for name, value in pairs(xpGlobals) do globals[name] = value end
  for name, value in pairs(tooltipGlobals) do globals[name] = value end
  for name, text in pairs(standIns.texts.English) do globals[name] = text end
  for name, text in pairs(texts or {}) do globals[name] = text end

  -- Loading. The saved tables are there only when the files have run, and nothing may ask for them before.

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

  writable.GoblinHubXPDB, writable.GoblinHubXPCharacterDB = true, true
  globals.GoblinHubXPDB = copy(saved and saved.account)
  globals.GoblinHubXPCharacterDB = copy(saved and saved.character)
  game.fire("ADDON_LOADED", "GoblinHubXP")
  local window = game.GoblinHubXPTracker
  for name, place in pairs(saved and saved.places or {}) do -- the client does this before the first loading screen ends
    game[name].isPlaced = true
    game[name].points = { TOPLEFT = {
      relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = place[1], y = place[2],
    } }
  end
  game.fire("PLAYER_ENTERING_WORLD", arrival ~= "reload", arrival == "reload")

  -- Logout or reload. Returns what the game has saved. The client already says 0 XP then.
  function game.leave()
    character.xp = 0
    game.fire("PLAYER_LEAVING_WORLD")
    game.fire("PLAYER_LOGOUT")
    return {
      account = toc.account.GoblinHubXPDB and copy(globals.GoblinHubXPDB),
      character = toc.character.GoblinHubXPCharacterDB and copy(globals.GoblinHubXPCharacterDB),
    }
  end
  -- Left and upper edge of each window that was dragged. The client keeps them from one login to the next.
  function game.places()
    local places = {}
    for _, frame in ipairs({ "GoblinHubXPTracker", "GoblinHubXPHistory" }) do
      if game[frame]:IsUserPlaced() then places[frame] = { game[frame]:GetLeft(), game[frame]:GetTop() } end
    end
    return places
  end
  standIns.addClearing(game, created, game.GoblinHubXPHistory, boxes)
  -- Everything that is saved but the history itself
  function game.saved() return standIns.describeOthers(globals.GoblinHubXPDB, globals.GoblinHubXPCharacterDB) end
  function game.checkGround()
    standIns.checkGround(game, created, { "GoblinHubXPTracker", "GoblinHubXPHistory" })
  end
  function game.session() return globals.GoblinHubXPCharacterDB.session end
  function game.savedWindow() return standIns.listFields(globals.GoblinHubXPCharacterDB.window) end
  function game.xpEntries() return globals.GoblinHubXPDB.history end
  -- The zones of the saved XP session that was started last
  function game.savedZones() return standIns.listZones(game.xpEntries()[1].zones) end
  -- All sessions in words, the first one first: zone, seconds, amount. Behind "|" the one that has not ended, with the
  -- zone where it has begun.
  function game.sessions()
    local session, status = game.session(), ns.getXPStatus()
    local function getAmount(from) return from.kills + from.quests + from.other end
    local lines = {}
    for _, entry in ipairs(game.xpEntries()) do
      table.insert(lines, 1, ("%s %g %d"):format(tostring(entry.zone), entry.seconds, getAmount(entry)))
    end
    local text = table.concat(lines, ", ")
    if not session then return text end
    return ("%s | %s %g %d%s"):format(text, tostring(session.zone), status.seconds, getAmount(session),
      status.isPaused and " paused" or "")
  end
  game.tellSplit = ns.tellSplit
  -- The saved XP sessions in words: start, zone, character, seconds, Kills/Quests/Other, first and last level
  function game.xpHistory()
    local entries = {}
    for _, entry in ipairs(game.xpEntries()) do
      table.insert(entries, ("%d %s %s %g %d/%d/%d %s-%d"):format(
        entry.startedAt, tostring(entry.zone), entry.character, entry.seconds, entry.kills, entry.quests, entry.other,
        tostring(entry.startLevel), entry.level))
    end
    return table.concat(entries, ", ")
  end

  -- Time

  function game.pass(seconds)
    now = now + seconds
    callBack()
    if seconds < 1 then return end -- longer than any motion
    for _, object in ipairs(created) do object.isRunning, object.glidesFrom = false, nil end
  end
  standIns.addTravel(game, created)
  function game.tick()
    for _, callback in pairs(copy(tickers)) do callback() end
  end
  function game.wait(seconds)
    for _ = 1, seconds do
      game.pass(1)
      game.tick()
    end
  end
  function game.countTickers()
    local count = 0
    for _ in pairs(tickers) do count = count + 1 end
    return count
  end

  -- The character

  -- Changes what the game knows about the character, and tells the addon.
  function game.change(event, changed)
    for name, value in pairs(changed) do character[name] = value end
    game.fire(event, "player")
  end
  function game.gain(xp) game.change("PLAYER_XP_UPDATE", { xp = character.xp + xp }) end
  -- In the order recorded in the client: level, XP and maximum change together, and the XP event comes twice.
  function game.reachLevel(xp, xpMax)
    game.change("PLAYER_LEVEL_CHANGED", { level = character.level + 1, xp = xp, xpMax = xpMax })
    game.fire("PLAYER_XP_UPDATE", "player")
    game.fire("PLAYER_XP_UPDATE", "player")
  end
  -- What the client says about XP. The bar moves on its own.
  function game.say(text) game.fire("CHAT_MSG_COMBAT_XP_GAIN", text) end
  function game.turnIn(xp) game.fire("QUEST_TURNED_IN", 33, xp, 0) end
  function game.rest(rested)
    character.rested = rested
    game.fire("UPDATE_EXHAUSTION")
  end

  -- What the XP window listens to beyond logging in and out
  function game.listens()
    local events = {}
    for _, frame in ipairs(created) do
      for event in pairs(frame.events) do
        if (RUNNING_EVENTS .. VISIBLE_EVENTS):find(event, 1, true) then table.insert(events, event) end
      end
    end
    table.sort(events)
    return table.concat(events, " ")
  end

  -- The player

  local function find(what, accepts)
    for _, object in ipairs(created) do
      if accepts(object) then return object end
    end
    error("there is no " .. what)
  end
  local function buttonWith(word)
    return find("button " .. word, function(object)
      return object.template == "UIPanelButtonTemplate" and object.text == word and object.parent == window.body
    end)
  end

  function game.press(word)
    local button = buttonWith(word)
    assert(button:IsVisible() and not button.isDisabled, word .. " cannot be pressed")
    button.scripts.OnMouseDown(button, "LeftButton")
    button.scripts.OnMouseUp(button, "LeftButton")
    button.scripts.OnClick(button, "LeftButton", false)
  end
  function game.clickArrow(action) standIns.clickArrow(window, action) end
  function game.clickPlay() standIns.clickPlay(window) end
  function game.clickSmallReset() standIns.clickSmallReset(window) end
  function game.close()
    window.closeButton.scripts.OnClick(window.closeButton, "LeftButton", false)
  end
  -- The mouse on Reset. A disabled button does not notice that it comes.
  function game.pointAtReset()
    local button = window.resetButton
    if not button.isDisabled then button.scripts.OnEnter(button, true) end
  end
  function game.pointAway() window.resetButton.scripts.OnLeave(window.resetButton, true) end
  local moveMouse = standIns.newMouse()
  local minimapButton = game.GoblinHubXPMinimapButton
  -- part: "window", "X", "play", "minimap" for the button there or, as standIns.clickArrow has it, the word of the
  -- arrow. Nothing: away from all.
  function game.pointAt(part)
    local parts = { window = window, X = window.closeButton, play = window.playButton, reset = window.smallResetButton,
      minimap = minimapButton }
    moveMouse(part and (parts[part] or window.sizeButton[part .. "Button"]))
  end
  game.takeTooltip, game.updateTooltip = tooltip.take, tooltip.update
  function game.tooltip() return resolve(tooltip.read()) end
  -- How large the client tells the tooltip, whatever is in it
  function game.sizeTooltip(width, height) tooltip.width, tooltip.height = width, height end
  -- Where the player sees it: its left, right, upper and lower edge on the screen
  function game.seeTooltip() return tooltip.see(edgesOf, uiParent) end
  function game.type(text) slashCommands.GOBLINHUBXP(text) end

  function game.clickMinimapButton(mouseButton)
    assert(minimapButton:IsVisible(), "there is no button at the minimap")
    minimapButton.scripts.OnMouseDown(minimapButton, mouseButton)
    minimapButton.scripts.OnMouseUp(minimapButton, mouseButton)
    minimapButton.scripts.OnClick(minimapButton, mouseButton, false)
  end
  game.switchMinimapButton = ns.switchMinimapButton -- as the box on the options page does it
  function game.hasPauseSign() return standIns.hasPauseSign(game, created) end

  -- The entry in the game's list at the minimap. Its functions get what the game gives them:
  -- Blizzard_Minimap/Mainline/AddonCompartment.lua:110-146. The line of the list stops the test when the addon sets a
  -- field of it or calls anything of it.
  -- game.lineRight: its right edge, in units of its own scale, which is game.lineScale.
  game.lineRight, game.lineScale = 1300, 1
  local entryLine = strict("line of the list", {
    IsVisible = function() return true end, UpdateTooltip = false,
    GetLeft = function() return game.lineRight - 150 end, GetRight = function() return game.lineRight end,
    GetTop = function() return 600 end, GetBottom = function() return 580 end,
    GetEffectiveScale = function() return game.lineScale end,
  })
  function game.pointAtEntry() environment[toc.entry.enter]("GoblinHubXP", entryLine) end
  function game.leaveEntry() environment[toc.entry.leave]("GoblinHubXP", entryLine) end
  -- Without closing the list, after which the game says that the mouse has left the line.
  function game.clickEntry(mouseButton) environment[toc.entry.click]("GoblinHubXP", mouseButton) end
  function game.useLineAnew() -- in a menu of someone else, which gives it a tooltip
    globals.GameTooltip:SetOwner(entryLine, "ANCHOR_LEFT")
    globals.GameTooltip_SetTitle(globals.GameTooltip, "Another menu")
    globals.GameTooltip:Show()
  end
  function game.escape()
    for _, name in ipairs(specialFrames) do
      if game[name]:IsShown() then game[name]:Hide() end
    end
  end
  -- What the options page does for Reset Position. No sound either, and nothing opens or closes.
  function game.resetPlaces()
    local function describe()
      local states = { #game.sounds }
      for _, frame in ipairs({ "GoblinHubXPTracker", "GoblinHubXPHistory" }) do
        table.insert(states, frame .. " " .. tostring(game[frame]:IsShown()))
      end
      return table.concat(states, ", ")
    end
    local before = describe()
    ns.resetPlaces()
    expectEqual("sounds and open windows after the reset", describe(), before)
  end
  game.hasMovedWindow = ns.hasMovedWindow
  function game.showInterface(shown) uiParent:SetShown(shown) end
  -- left, right, top, bottom: of the game's bag window
  function game.openBag(left, right, top, bottom)
    bag = { left = left, right = right, top = top, bottom = bottom }
  end
  function game.closeBag() bag = nil end

  -- When the mouse is released, the game picks the anchor. Here it is the lower right corner. frame: the XP window if
  -- left out
  function game.drag(left, top, frame)
    frame = frame or window
    frame.scripts.OnDragStart(frame, frame.dragButton)
    assert(frame.isMoving and frame.dragButton == "LeftButton", "the window does not follow the mouse")
    frame.points = { BOTTOMRIGHT = {
      relativeTo = uiParent, relativePoint = "BOTTOMRIGHT",
      x = left + frame.width - SCREEN_WIDTH, y = top - frame.height,
    } }
    frame.scripts.OnDragStop(frame)
  end
  function game.setScale(scale)
    game.scale = scale
    triggerEvent(nil, "TextSizeManager.OnTextScaleUpdated", scale)
  end
  -- What the options page does with the Text Size of our windows. nil for the game's.
  function game.choose(textSize)
    globals.GoblinHubXPDB.textSize = textSize
    ns.applyTextSize()
  end

  -- What the window shows

  local rows = {}
  for _, object in ipairs(created) do
    if object.value and object.parent == window.body then rows[object.name.text] = object end
  end
  local strip, bright, dark = unpack((function()
    local bars = {}
    for _, object in ipairs(created) do
      if object.edge and object.parent == window.barBox then table.insert(bars, object) end
    end
    return bars
  end)())
  local lines = {}
  for _, object in ipairs(created) do
    if object.atlas == "ui-hud-experiencebar-divider" then table.insert(lines, object) end
  end
  local mark = find("mark", function(object) return object.atlas == "UI-HUD-ExperienceBar-Frame-Pip" end)
  local word = find("word in the bar", function(object) return object.font == "GameFontHighlightOutline" end)
  game.rows = rows

  function game.isOpen() return window:IsVisible() end

  -- What Reset has left behind in the window, whether it is seen or not: "nothing", why nothing was saved, or the
  -- seconds and the XP of the entry, which has to be in the history
  function game.leftBehind()
    local ended = window.ended
    if not ended then return "nothing" end
    if not ended.entry then return ended.why end
    local isSaved = false
    for _, entry in ipairs(game.xpEntries()) do isSaved = isSaved or entry == ended.entry end
    assert(isSaved, "the amounts of a session that is not in the history")
    return ("%g seconds, %d"):format(ended.entry.seconds, ended.entry.kills + ended.entry.quests + ended.entry.other)
  end

  -- What stands in the place of the number, in both forms, nil while the number is there
  function game.told() return standIns.readWords(window) end

  -- XP per hour or the words in its place, time, time to the next level, rested XP, Kills, Quests, Other, Total
  function game.values()
    assert(game.isOpen(), "the window is closed")
    assert(not window.smallBody:IsVisible(), "parts of the small form in the large one")
    local values = { game.told() or window.number.text, window.clock:IsVisible() and window.clock.text or "" }
    for _, name in ipairs({ "To next level", "Rested", "Kills", "Quests", "Other", "Total" }) do
      table.insert(values, resolve(rows[name].value.text))
    end
    return table.concat(values, " | ")
  end
  function game.timeToLevel() return resolve(rows["To next level"].value.text) end
  function game.amounts() return (game.values():match("[^|]+| [^|]+| [^|]+| [^|]+$")) end

  -- Whether name, icon and amount of a row are gray. All three or none of them
  local function isGray(name)
    local row = rows[name]
    local gray = row.name.font == "GoblinHubXPFontDisable"
    expectEqual("the font of " .. name, row.name.font, gray and "GoblinHubXPFontDisable" or "GoblinHubXPFontNormal")
    expectEqual("the icon of " .. name, tostring(row.icon.isDesaturated) .. " " .. row.icon.tint,
      gray and "true 0.5 0.5 0.5" or "false 1 1 1")
    expectEqual("the amount of " .. name, row.value.alpha, gray and 0.7 or 1)
    if row.border:IsShown() then
      expectEqual("the border of " .. name, row.border.tint, gray and "0.35 0.35 0.35" or "0.7 0.7 0.7")
    end
    return gray
  end

  -- The note line, the word in the bar, the first button, and what else is on or off
  function game.words()
    local main = window.mainButton
    local hasBar = window.barBox:IsShown() -- also in the small form, where all of this is out of sight
    local words = { window.note.text, hasBar and word.text or "",
      main.text .. (main.isDisabled and " disabled" or "") }
    if window.resetButton.isDisabled then table.insert(words, "no Reset") end
    if window.light:IsVisible() then table.insert(words, "light") end
    local gray = isGray("Total")
    for _, name in ipairs({ "To next level", "Kills", "Quests", "Other" }) do
      expectEqual(name .. " is gray", isGray(name), gray)
    end
    if gray then table.insert(words, isGray("Rested") and "gray, Rested too" or "gray") end
    assert(gray or not isGray("Rested"), "only the rested XP is gray")
    if not hasBar then table.insert(words, "no bar") end
    return table.concat(words, " | ")
  end

  function game.mainWord() return window.mainButton.text end

  -- The visible parts of the bar from back to front, each with its right end and its brightness
  function game.bar()
    local colors = {
      ["UI-HUD-ExperienceBar-Fill-Rested"] = "blue", ["UI-HUD-ExperienceBar-Fill-Experience"] = "purple",
    }
    local parts = {}
    for index, bar in ipairs({ strip, bright, dark }) do
      expectEqual("mask of a bar", bar.filling.mask, window.barBox.mask)
      expectEqual("edge of bar " .. index, bar.edge:IsShown(), bar == dark)
      if bar:IsVisible() then
        assert(bar.barColor[1] == bar.barColor[2] and bar.barColor[1] == bar.barColor[3], "a part of the bar is tinted")
        table.insert(parts, ("%s %s to %.2f at %g"):format(
          ({ "strip", "bright", "dark" })[index], colors[bar.filling.atlas], bar.value, bar.barColor[1]))
      end
    end
    if mark:IsVisible() then
      assert(strip:IsVisible(), "the mark without its strip")
      expectEqual("color of the mark", mark.tint, table.concat(strip.barColor, " "))
      table.insert(parts, "mark")
    end
    for _, line in ipairs(lines) do expectEqual("a line", line:IsVisible(), lines[1]:IsVisible()) end
    if not lines[1]:IsVisible() then table.insert(parts, "no lines") end
    return table.concat(parts, ", ")
  end

  -- The visible parts of the bar that glide, with where they come from, and the rows that light up
  function game.motion()
    local motions = {}
    for index, bar in ipairs({ strip, bright, dark }) do
      if bar.glidesFrom and bar:IsVisible() then
        table.insert(motions, ("%s from %.2f"):format(({ "strip", "bright", "dark" })[index], bar.glidesFrom))
      end
    end
    for _, object in ipairs(created) do
      if object.isRunning then
        local isOfWords = object.parent == window.words
        table.insert(motions, isOfWords and "the words come" or object.parent.parent.name.text)
      end
    end
    return table.concat(motions, ", ")
  end

  -- See standIns.readSmall and standIns.measureSmall.
  function game.small() return standIns.readSmall(window, created) end
  function game.smallLayout() return standIns.measureSmall(window, edgesOf) end
  function game.showsClock() return window.clock:IsVisible() end
  function game.highestWord()
    return find("Max Level", function(object)
      return object.text == "Max Level" and object.parent == window.smallBody
    end)
  end

  -- Of the number, the time or "Paused": the left and the right end, from the left edge of the window, and how high its
  -- letters are
  function game.see(name)
    local left, right, height = standIns.seeSum(
      ({ number = window.number, clock = window.clock, paused = window.pausedWord })[name], edgesOf, getLineHeight)
    return left - window:GetLeft(), right - window:GetLeft(), height
  end

  function game.size() return window.width .. " " .. window.height end
  -- The left and the upper edge. frame: the XP window if left out.
  function game.corner(frame)
    frame = frame or window
    return ("%g %g"):format(frame:GetLeft(), frame:GetTop())
  end

  -- Of each part: left, top, width and height, from the upper left corner of the window
  function game.layout()
    local function measure(object)
      local left, right, top, bottom = edgesOf(object)
      return ("%g %g %g %g"):format(left - window:GetLeft(), window:GetTop() - top, right - left, top - bottom)
    end
    local parts = {}
    for _, object in ipairs({
      window.light, window.barBox, strip, bright, dark, lines[1], lines[9], rows["To next level"], rows.Rested,
      rows.Kills, rows.Quests, rows.Other, window.divider, rows.Total, window.mainButton, window.resetButton,
    }) do
      table.insert(parts, measure(object))
    end
    return table.concat(parts, ", ")
  end

  -- The parts that never change
  function game.look()
    local anchor = mark.points.CENTER
    return {
      icons = table.concat({ rows.Kills.icon.file, rows.Quests.icon.atlas, rows.Other.icon.file }, " "),
      borders = table.concat({ rows.Kills.border.tint, rows.Quests.border.tint, rows.Other.border.tint }, ", "),
      fonts = table.concat({ word.font, rows.Rested.name.font, rows.Rested.value.font, window.number.font }, " "),
      lines = #lines .. " lines",
      mark = ("%d by %d, %s %+d"):format(mark.width, mark.height, anchor.relativePoint, anchor.y),
      markHangsOnStrip = anchor.relativeTo == strip.filling,
      nameLeft = rows.Rested.name:GetLeft() - window:GetLeft() .. " " .. rows.Kills.name:GetLeft() - window:GetLeft()
        .. " " .. rows.Total.name:GetLeft() - window:GetLeft(),
      valueRight = window:GetRight() - rows.Rested.value:GetRight() .. " "
        .. window:GetRight() - rows.Kills.value:GetRight() .. " " .. window:GetRight() - rows.Total.value:GetRight(),
      borderShown = table.concat({
        tostring(rows["To next level"].border:IsShown()), tostring(rows.Rested.border:IsShown()),
        tostring(rows.Kills.border:IsShown()), tostring(rows.Total.border:IsShown()),
      }, " "),
    }
  end

  game.escapeCloses = table.concat(specialFrames, " ")
  game.historyButton = buttonWith(globals.HISTORY)
  return game
end

local function expect(name, game, values, words, bar)
  expectEqual(name .. ", values", game.values(), values)
  if words then expectEqual(name .. ", words", game.words(), words) end
  if bar then expectEqual(name .. ", bar", game.bar(), bar) end
end

-- Without a session. told: what stands in the place of the number. rested: in its row, 0 if left out. amounts: Kills,
-- Quests, Other and Total of the session that was saved, left out if none was. words: RESTING if left out
local function expectResting(name, game, told, rested, amounts, words, bar)
  expect(name, game, ("%s |  |  | %s | %s"):format(told, rested or "0", amounts or " |  |  | "), words or RESTING, bar)
end
-- The same at the highest level
local function expectRestingAtHighest(name, game, told, amounts)
  expectResting(name, game, told, "", amounts, told == MAX_LEVEL and RESTING_AT_HIGHEST or RESET_AT_HIGHEST, "no lines")
end

local function open(...)
  local game = newGame(...)
  if not game.isOpen() then game.type("") end
  return game
end
local function start(...)
  local game = open(...)
  game.press("Start")
  return game
end
-- Logs in with a session, so that the window opens by itself. fields: as for newSession. The character has the XP that
-- the session has seen last.
local function resume(fields, arrival, characterFields)
  local session = newSession(fields)
  local character = { level = session.level, xp = session.xp, xpMax = session.xpMax }
  for name, value in pairs(characterFields or {}) do character[name] = value end
  return newGame({ character = { session = session } }, arrival or "login", character)
end

-- The states, one after the other

do
  local game = newGame(nil, "login", { rested = 600 })
  expectEqual("no session after login: open", game.isOpen(), false)
  game.type("")
  local rested = "strip blue to 0.80 at 1, bright blue to %s at 1, dark blue to %s at 0.5, mark"
  expectResting("no session", game, NO_SESSION, 600, nil, nil, rested:format("0.20", "0.20"))
  game.gain(50)
  expectResting("XP without a session", game, NO_SESSION, 600, nil, nil,
    "strip blue to 0.85 at 1, bright blue to 0.25 at 1, dark blue to 0.25 at 0.5, mark")
  expectEqual("the bar glides without a session too", game.motion(),
    "strip from 0.80, bright from 0.20, dark from 0.20")

  game.press("Start")
  expect("start", game, "First minute | 00:00:00 | -- | 600 | 0 | 0 | 0 | 0", FIRST_MINUTE .. " |  | Pause | light")
  game.gain(100)
  game.wait(40)
  expect("first minute", game, "First minute | 00:00:40 | -- | 600 | 0 | 0 | 100 | 100",
    FIRST_MINUTE .. " |  | Pause | light",
    "strip blue to 0.95 at 1, bright blue to 0.35 at 1, dark blue to 0.25 at 0.5, mark")
  game.press("Pause")
  expect("paused", game, "First minute | 00:00:40 | -- | 600 | 0 | 0 | 100 | 100",
    FIRST_MINUTE .. " | Paused | Resume",
    "strip blue to 0.95 at 0.32, bright blue to 0.35 at 0.32, dark blue to 0.25 at 0.16, mark")
  game.pass(300)
  game.tick()
  expectEqual("time while paused", game.values(), "First minute | 00:00:40 | -- | 600 | 0 | 0 | 100 | 100")
  game.press("Resume")
  game.wait(20)
  expect("the minute is full", game, "6,000 | 00:01:00 | 6 Min | 600 | 0 | 0 | 100 | 100", " |  | Pause | light")
  game.press("Reset")
  expectResting("reset while running", game, savedWith("6,000"), 600, "0 | 0 | 100 | 100", nil,
    "strip blue to 0.95 at 1, bright blue to 0.35 at 1, dark blue to 0.35 at 0.5, mark")
  expectEqual("sounds", table.concat(game.sounds, " "), "on on off on off")
  expectEqual("nothing is saved after reset", game.leave().character.session, nil)
end

do
  local game = resume()
  expect("paused with XP", game, "6,000 | 01:00:00 | 5 Min | 0 | 4,000 | 1,500 | 500 | 6,000", " | Paused | Resume",
    "bright purple to 0.50 at 0.32, dark purple to 0.20 at 0.16")
  expectEqual("opening by itself has no sound", #game.sounds, 0)
  game.press("Reset")
  expectResting("reset while paused", game, savedWith("6,000"), 0, AN_HOUR, nil,
    "bright purple to 0.50 at 1, dark purple to 0.50 at 0.5")
  game.press("Start")
  expect("a new session starts at zero", game, "First minute | 00:00:00 | -- | 0 | 0 | 0 | 0 | 0",
    FIRST_MINUTE .. " |  | Pause | light", "bright purple to 0.50 at 1, dark purple to 0.50 at 0.5")
end

-- Until the client knows the level, Start and Resume do nothing. Pause always works.
do
  local game = open(nil, "login", { xp = 0, xpMax = 0 })
  game.press("Start")
  expectResting("no maximum yet", game, NO_SESSION, 0, nil, nil, "no lines")
  expectEqual("no maximum yet, session", game.session(), nil)
  game.change("PLAYER_XP_UPDATE", { xp = 200, xpMax = 1000 })
  game.press("Start")
  game.gain(50)
  game.wait(1)
  expectEqual("started when the maximum was there", game.amounts(), " 0 | 0 | 50 | 50")

  game.change("PLAYER_XP_UPDATE", { xp = 0, xpMax = 0 })
  game.press("Pause")
  expectEqual("Pause without a maximum", game.words(), FIRST_MINUTE .. " | Paused | Resume")
end

do
  local game = resume(nil, "login", { xp = 0, xpMax = 0 })
  game.press("Resume")
  expectEqual("Resume without a maximum", game.words(), " | Paused | Resume")
  expectEqual("Resume without a maximum, sounds", #game.sounds, 0)
  game.change("PLAYER_XP_UPDATE", { xp = 800, xpMax = 1000 }) -- 300 of them from the pause
  game.press("Resume")
  game.gain(50)
  game.wait(1)
  expectEqual("resumed when the maximum was there", game.amounts(), " 4,000 | 1,500 | 550 | 6,050")
end

-- The words for the time to the next level, at 6,000 XP per hour

for missing, expected in pairs({
  [99] = "< 1 minute", [100] = "1 Min", [4000] = "40 Min", [5999] = "59 Min", [6000] = "1 Hr", [6500] = "1 Hr 5 Min",
  [12000] = "2 Hr", [599900] = "99 Hr 59 Min", [600000] = "100 Hr", [693000] = "115 Hr", [5999900] = "999 Hr",
  [6000000] = "> 999 Hr",
}) do
  expectEqual(missing .. " XP are missing", resume({ xpMax = 500 + missing }).timeToLevel(), expected)
end
-- 1,234 XP in 3,630 seconds are 1,223.8 per hour, shown as 1,220. With the shown number it would be 81 Hr 58 Min.
expectEqual("the time goes by the exact number", resume({
  activeSeconds = 3630, kills = 0, quests = 0, other = 1234, xpMax = 500 + 100000,
}).timeToLevel(), "81 Hr 42 Min")
expectEqual("time to the next level without XP", resume({ kills = 0, quests = 0, other = 0 }).values(),
  "0 | 01:00:00 | -- | 0 | 0 | 0 | 0 | 0")

-- Parts, sizes and places

do
  local game = start()
  expectEqual("size", game.size(), SIZE)
  -- Light, bar box, strip, all XP, XP from before, first and last line, both rows without an icon, three with one,
  -- divider, Total, buttons
  expectEqual("layout", game.layout(), "18 25 220 48, 14 70 228 29, 20 87 216 5, 20 77 216 15, 20 77 216 15,"
    .. " 40.1 77 3 15, 212.9 77 3 15, 12 113 232 24, 12 137 232 24, 12 169 232 28, 12 197 232 28, 12 225 232 28,"
    .. " 18 259 220 1, 12 261 232 24, 18 297 64 22, 90 297 58 22")
  local look = game.look()
  expectEqual("icons", look.icons,
    "Interface\\Icons\\INV_Misc_Bone_Skull_02 QuestNormal Interface\\Icons\\XP_Icon")
  expectEqual("borders", look.borders, "0.7 0.7 0.7, 0.7 0.7 0.7, 0.7 0.7 0.7")
  expectEqual("rows with a border", look.borderShown, "false false true false")
  expectEqual("fonts", look.fonts,
    "GameFontHighlightOutline GoblinHubXPFontNormal GoblinHubXPFontNumber NumberFontNormalLarge")
  expectEqual("lines", look.lines, "9 lines")
  expectEqual("mark", look.mark, "10 by 14, RIGHT +5")
  expectEqual("the mark hangs on the end of the strip", look.markHangsOnStrip, true)
  expectEqual("left ends of the names", look.nameLeft, "18 50 50")
  expectEqual("right ends of the values", look.valueRight, "14 14 14")

  game.setScale(2)
  expectEqual("size at 200%", game.size(), SIZE_AT_200)
  expectEqual("layout at 200%", game.layout(), "18 25 340 86, 14 108 348 29, 20 125 336 5, 20 115 336 15,"
    .. " 20 115 336 15, 52.1 115 3 15, 320.9 115 3 15, 12 161 352 36, 12 197 352 36, 12 241 352 36, 12 277 352 36,"
    .. " 12 313 352 36, 18 355 340 1, 12 357 352 36, 18 405 100 32, 126 405 88 32")
end

do
  local game = open()
  local size, places = game.size(), game.layout()
  local function expectSame(name)
    expectEqual("size " .. name, game.size(), size)
    expectEqual("places " .. name, game.layout(), places)
  end
  for _, button in ipairs({ "Start", "Pause", "Resume" }) do
    game.press(button)
    expectSame("after " .. button)
  end
  game.gain(100)
  game.wait(70)
  expectSame("after the first minute")
  game.session().other = 1234567
  game.wait(10)
  expectEqual("large amounts", game.amounts(), " 0 | 0 | 1,234,567 | 1,234,567")
  game.rest(1234567)
  expectSame("with large amounts")
  game.press("Reset")
  expectSame("after Reset")
  game.change("PLAYER_LEVEL_CHANGED", { level = 60 })
  expectSame("at the highest level")
end

-- In Chinese the small font is 15 high instead of 10.
do
  FONT_HEIGHTS.GameFontHighlightSmall = 15
  local game = open()
  expectEqual("height with a higher small font", game.GoblinHubXPTracker.height, 333 + 5)
  game.setScale(2)
  expectEqual("height with a higher small font at 200%", game.GoblinHubXPTracker.height, 451 + 10)
  FONT_HEIGHTS.GameFontHighlightSmall = 40
  expectEqual("width with a wide note", open().GoblinHubXPTracker.width, 32 + #FIRST_MINUTE * 20) -- the longest one
  FONT_HEIGHTS.GameFontHighlightSmall = 10
end
for _, text in ipairs({ FIRST_MINUTE, NOTHING_TO_SAVE, LITTLE_TO_SAVE }) do
  wideText = text
  local game = open()
  expectEqual("width with a wide: " .. text, game.GoblinHubXPTracker.width, 32 + 600)
  game.clickArrow("Minimize")
  expectEqual("width of the small form with a wide: " .. text, game.GoblinHubXPTracker.width, 32 + 600)
end
wideText = nil

-- Each text of the client counts for the width, shown or not. 32: the edges of the window. A text has 100 letters.
for name, expected in pairs({
  START = 32 + (600 + 28) + 8 + (30 + 28) + 16 + (42 + 28), RESET = 32 + (36 + 28) + 8 + (600 + 28) + 16 + (42 + 28),
  HISTORY = 32 + (36 + 28) + 8 + (30 + 28) + 16 + (600 + 28),
  COVENANT_MISSIONS_XP_TO_LEVEL = 32 + 600 + 16 + 84, TUTORIAL_TITLE26 = 32 + 600 + 16 + 84,
  QUICKBUTTON_NAME_KILLS = 32 + 32 + 600 + 16 + 84, QUESTS_LABEL = 32 + 32 + 600 + 16 + 84,
  OTHER = 32 + 32 + 600 + 16 + 84, TOTAL = 32 + 32 + 600 + 16 + 84,
  QUEUED_STATUS_SUSPENDED = 32 + 56 + 2 * (8 + 600 + 8 + 23), -- in the small form, between the time and Reset
  GUILD_RECRUITMENT_MAXLEVEL = 32 + 600 + 12,
}) do
  local game = newGame(nil, "login", nil, { [name] = ("x"):rep(100) })
  game.type("")
  expectEqual("width with a long " .. name, game.GoblinHubXPTracker.width, expected)
end
do
  local long = ("x"):rep(100)
  local game = open(nil, "login", nil, { COVENANT_MISSIONS_XP_TO_LEVEL = long, HOURS_ABBR = "%d", MINUTES_ABBR = "%d" })
  expectEqual("width with short times", game.GoblinHubXPTracker.width, 32 + 600 + 16 + #"8,888,888" * 7)
  game = open(nil, "login", nil, { QUEUED_STATUS_SUSPENDED = long })
  game.setScale(2)
  expectEqual("the word beside the time grows as the title does", game.GoblinHubXPTracker.width,
    32 + 112 + 2 * (8 + 900 + 8 + 23))
  game = open(nil, "login", nil, { GUILD_RECRUITMENT_MAXLEVEL = long })
  game.setScale(2)
  expectEqual("the word in the bar grows as the title does", game.GoblinHubXPTracker.width, 32 + 900 + 12)
end

-- The three buttons. With long words they are the widest part: in every state, and in the small form too.
for words, width in pairs({
  [{ 5, 5, 7 }] = 252, [{ 20, 25, 30 }] = 32 + (120 + 28) + 8 + (150 + 28) + 16 + (180 + 28), -- letters of each
}) do
  local game = open(nil, "login", { level = 59 }, {
    START = ("s"):rep(words[1]), RESET = ("r"):rep(words[2]), HISTORY = ("h"):rep(words[3]),
  })
  local function readPlaces()
    local places, window = {}, game.GoblinHubXPTracker
    for _, button in ipairs({ window.mainButton, window.resetButton, game.historyButton }) do
      local left = window:GetLeft()
      table.insert(places, ("%g to %g"):format(button:GetLeft() - left, button:GetRight() - left))
    end
    return table.concat(places, ", ")
  end
  local places = readPlaces()
  local gap = game.historyButton:GetLeft() - game.GoblinHubXPTracker.resetButton:GetRight()
  expectEqual("between Reset and History", gap, width == 252 and 20 or 16)
  expectEqual("the right end of History", places:match("%d+$"), tostring(width - 14))
  local function expectSame(name)
    expectEqual("width of the window, " .. name, game.GoblinHubXPTracker.width, width)
    expectEqual("places of the buttons, " .. name, readPlaces(), places)
    game.clickArrow("Minimize")
    expectEqual("width of the small form, " .. name, game.GoblinHubXPTracker.width, width)
    expectEqual("History in the small form, " .. name, game.historyButton:IsVisible(), false)
    game.clickArrow("Maximize")
  end
  expectSame("no session")
  for _, name in ipairs({ "start", "pause", "resume", "reset" }) do
    if name == "reset" then
      game.GoblinHubXPTracker.resetButton.scripts.OnClick()
    else
      game.GoblinHubXPTracker.mainButton.scripts.OnClick()
    end
    expectSame(name)
  end
  game.historyButton.scripts.OnClick()
  expectSame("history open")
  game.historyButton.scripts.OnClick()
  expectSame("history closed")
  game.reachLevel(0, 2000)
  expectSame("the highest level")
end

-- The bar

do
  local game = start()
  game.gain(300)
  expectEqual("part of this session", game.bar(), "bright purple to 0.50 at 1, dark purple to 0.20 at 0.5")
  expectEqual("the bar follows at once and glides", game.motion(), "bright from 0.20")
end

do
  local game = start(nil, "login", { xp = 900, rested = 90 })
  game.gain(50)
  game.wait(1)
  local before = "strip blue to 1.00 at 1, bright blue to 0.95 at 1, dark blue to 0.90 at 0.5"
  expectEqual("mark beyond 99%", game.bar(), before)
  game.pass(1)
  game.change("PLAYER_XP_UPDATE", { xp = 60 })
  expectEqual("new XP before its maximum, bar", game.bar(), before)
  expectEqual("new XP before its maximum, motion", game.motion(), "")
  game.reachLevel(60, 1250) -- not 1200: the strip would end at 0.125, which not every luajit rounds the same way
  expectEqual("new level", game.bar(), "strip blue to 0.12 at 1, bright blue to 0.05 at 1, mark")
  expectEqual("the bar starts anew", game.motion(), "strip from 0.00, bright from 0.00")
  game.wait(1)
  expectEqual("new level, amounts", game.amounts(), " 0 | 0 | 160 | 160")
end

do
  local game = resume(nil, "login", { rested = 100 })
  expect("before XP while paused", game, "6,000 | 01:00:00 | 5 Min | 100 | 4,000 | 1,500 | 500 | 6,000", nil,
    "strip blue to 0.60 at 0.32, bright blue to 0.50 at 0.32, dark blue to 0.20 at 0.16, mark")
  game.gain(100)
  expect("earned while paused", game, "6,000 | 01:00:00 | 4 Min | 100 | 4,000 | 1,500 | 500 | 6,000", nil,
    "strip blue to 0.70 at 0.32, bright blue to 0.60 at 0.32, dark blue to 0.30 at 0.16, mark")
  expectEqual("earned while paused, motion", game.motion(), "strip from 0.60, bright from 0.50, dark from 0.20")
end

do
  local game = start(nil, "login", { rested = 300 })
  game.gain(100)
  game.rest(200)
  expect("rested XP gets less", game, "First minute | 00:00:00 | -- | 200 | 0 | 0 | 0 | 0", nil,
    "strip blue to 0.50 at 1, bright blue to 0.30 at 1, dark blue to 0.20 at 0.5, mark")
  game.rest(nil)
  expect("rested XP used up", game, "First minute | 00:00:00 | -- | 0 | 0 | 0 | 0 | 0", nil,
    "bright purple to 0.30 at 1, dark purple to 0.20 at 0.5")
  game.rest(5000)
  expect("more rested XP than the level needs", game, "First minute | 00:00:00 | -- | 5,000 | 0 | 0 | 0 | 0", nil,
    "strip blue to 1.00 at 1, bright blue to 0.30 at 1, dark blue to 0.20 at 0.5")
end

do
  local game = open(nil, "login", { xp = 0 })
  expectEqual("no XP in this level", game.bar(), "")
  game.rest(10)
  expectResting("resting", game, NO_SESSION, 10, nil, nil, "strip blue to 0.01 at 1")
  game.rest(20)
  expectResting("resting goes on", game, NO_SESSION, 20, nil, nil, "strip blue to 0.02 at 1, mark")
  game.rest(980)
  expectEqual("mark at 98%", game.bar(), "strip blue to 0.98 at 1, mark")
  game.rest(990)
  expectEqual("no mark at 99%", game.bar(), "strip blue to 0.99 at 1")
end

-- Earned while the window was closed

do
  local game = resume()
  game.close()
  expectEqual("listens to while closed and paused", game.listens(), PAUSED_EVENTS)
  game.gain(200)
  game.type("")
  expect("earned while closed and paused", game, "6,000 | 01:00:00 | 3 Min | 0 | 4,000 | 1,500 | 500 | 6,000", nil,
    "bright purple to 0.70 at 0.32, dark purple to 0.40 at 0.16")
  expectEqual("earned while closed and paused, motion", game.motion(), "")
  game.close()
  game.reachLevel(100, 2100)
  game.type("")
  expect("a new level while closed and paused", game, "6,000 | 01:00:00 | 20 Min | 0 | 4,000 | 1,500 | 500 | 6,000",
    nil, "bright purple to 0.05 at 0.32, dark purple to 0.05 at 0.16")
  game.press("Resume")
  game.gain(105)
  game.wait(1)
  expectEqual("after Resume only new XP counts", game.amounts(), " 4,000 | 1,500 | 605 | 6,105")
  expectEqual("after Resume only new XP is bright", game.bar(),
    "bright purple to 0.10 at 1, dark purple to 0.05 at 0.5")
end

do
  local game = open()
  game.close()
  game.gain(300)
  game.type("")
  expectResting("earned while closed without a session", game, NO_SESSION, 0, nil, nil,
    "bright purple to 0.50 at 1, dark purple to 0.50 at 0.5")
  game.close()
  game.reachLevel(100, 2000)
  game.type("")
  expectEqual("a new level while closed without a session", game.bar(),
    "bright purple to 0.05 at 1, dark purple to 0.05 at 0.5")
end

-- XP without a name goes to Other

do
  local game = start()
  game.gain(60)
  expectEqual("XP waits for its name", game.amounts(), " 0 | 0 | 0 | 0")
  game.pass(0.4)
  game.tick()
  expectEqual("XP still waits", game.amounts(), " 0 | 0 | 0 | 0")
  game.pass(1)
  game.tick()
  expectEqual("XP in Other", game.amounts(), " 0 | 0 | 60 | 60")
  expectEqual("only the row that grew lights up", game.motion(), "Other")

  game.wait(8)
  expectEqual("XP switched off", game.values(), "First minute | 00:00:09 | -- | 0 | 0 | 0 | 60 | 60")

  game.gain(10)
  game.pass(1.2)
  game.gain(10)
  expectEqual("the next XP brings what has waited", game.amounts(), " 0 | 0 | 70 | 70")
  expectEqual("the row that grew lights up", game.motion(), "bright from 0.27, Other")
  game.wait(1)

  game.close()
  local texts = game.texts
  game.gain(40)
  game.wait(2)
  game.gain(30)
  expectEqual("XP in Other while closed", game.session().other, 120)
  expectEqual("texts written while closed", game.texts, texts)
  game.wait(2)
  game.type("")
  expectEqual("XP in Other after opening", game.amounts(), " 0 | 0 | 150 | 150")
  expectEqual("nothing moves on opening", game.motion(), "")
end

do
  local game = start()
  game.gain(60)
  game.press("Pause")
  expectEqual("Pause while XP waits", game.amounts(), " 0 | 0 | 60 | 60")
  game.gain(40)
  game.change("nothing", { xp = 340 }) -- XP that no event has told of
  game.press("Resume")
  game.wait(10)
  expectEqual("nothing is added after Resume", game.amounts(), " 0 | 0 | 60 | 60")
  game.reachLevel(500, 3000)
  game.wait(1)
  expectEqual("the rest of the level and the new one", game.amounts(), " 0 | 0 | 1,220 | 1,220")
  game.press("Pause")
  game.reachLevel(700, 4000)
  game.press("Resume")
  game.wait(1)
  expectEqual("a new level while paused", game.amounts(), " 0 | 0 | 1,220 | 1,220")
end

-- Kills and quests. The first two as recorded in the client

do
  local game = start()
  local texts = game.texts
  game.say(KILL)
  expectEqual("texts written by a message whose XP is on its way", game.texts, texts)
  game.pass(0.42)
  game.gain(50)
  expectEqual("a kill", game.amounts(), " 50 | 0 | 0 | 50")
  expectEqual("a kill lights up its row", game.motion(), "bright from 0.20, Kills")

  game.pass(10)
  game.say(KILL)
  game.gain(50)
  game.fire("PLAYER_XP_UPDATE", "targettarget")
  expectEqual("a kill in the same frame", game.amounts(), " 100 | 0 | 0 | 100")

  game.pass(10)
  game.say("You gain 170 experience.")
  game.pass(0.05)
  game.fire("CHAT_MSG_SYSTEM", "Experience gained: 170.")
  game.turnIn(170)
  game.pass(0.14)
  game.gain(170)
  expectEqual("a quest", game.amounts(), " 100 | 170 | 0 | 270")
  expectEqual("a quest lights up its row", game.motion(), "bright from 0.30, Quests")

  game.pass(1)
  game.say("You gain 60 experience.")
  game.gain(60)
  expectEqual("a discovery waits for its name", game.amounts(), " 100 | 170 | 0 | 270")
  game.wait(1)
  expectEqual("a discovery right after a quest", game.amounts(), " 100 | 170 | 60 | 330")
  expectEqual("a discovery lights up its row", game.motion(), "Other")
end

do
  local game = start(nil, "login", { xp = 353, xpMax = 400 })
  game.say(KILL)
  game.fire("PLAYER_LEVEL_UP", 21)
  expectEqual("a kill for a new level, all values still old", game.amounts(), " 0 | 0 | 0 | 0")
  game.pass(0.33)
  game.reachLevel(3, 900)
  expectEqual("a kill for a new level", game.amounts(), " 50 | 0 | 0 | 50")
  expectEqual("a kill for a new level, motion", game.motion(), "bright from 0.00, Kills")
end

do
  local game = start()
  game.say("Young Wolf dies, you gain 98 experience. (+49 exp Rested bonus)")
  game.pass(0.25)
  game.gain(49)
  expectEqual("the first step of a rested bonus", game.amounts(), " 49 | 0 | 0 | 49")
  game.pass(0.25)
  game.gain(49)
  game.wait(2)
  expectEqual("the second step of a rested bonus", game.amounts(), " 98 | 0 | 0 | 98")

  game.say(KILL)
  game.turnIn(170)
  game.gain(220)
  expectEqual("a kill and a quest at once", game.amounts(), " 148 | 170 | 0 | 318")
  expectEqual("a kill and a quest light up both rows", game.motion(), "bright from 0.30, Kills, Quests")
end

do
  local game = start()
  for step, isQuest in ipairs({ false, true }) do
    game.gain(50)
    game.pass(0.25)
    game.tick()
    expectEqual("the bar moves before the message, step " .. step, game.amounts(),
      isQuest and " 50 | 0 | 0 | 50" or " 0 | 0 | 0 | 0")
    game.pass(0.25)
    if isQuest then game.turnIn(50) else game.say(KILL) end
    expectEqual("the message after the bar, step " .. step, game.amounts(),
      isQuest and " 50 | 50 | 0 | 100" or " 50 | 0 | 0 | 50")
    expectEqual("the message lights up its row, step " .. step, game.motion(),
      isQuest and "bright from 0.25, Quests" or "bright from 0.20, Kills")
    game.pass(1)
  end

  game.close()
  game.gain(50)
  local texts = game.texts
  game.say(KILL)
  expectEqual("the message after the bar while closed", game.session().kills, 100)
  expectEqual("texts written by a message while closed", game.texts, texts)
  game.type("")
  expectEqual("the message after the bar, opened again", game.amounts(), " 100 | 50 | 0 | 150")
  expectEqual("nothing lights up on opening after a kill", game.motion(), "")
end

do
  local game = start()
  game.gain(170)
  game.wait(60)
  game.turnIn(170)
  expectEqual("a quest reported too late", game.amounts(), " 0 | 0 | 170 | 170")
  expectEqual("a quest reported too late, motion", game.motion(), "")
end

for name, text in pairs({
  ["a hidden message"] = HIDDEN, ["an empty message"] = "", ["a message cut off"] = "Young Wolf dies, you gain 50",
  ["a message without its number"] = "Young Wolf dies, you gain experience.",
  ["a message in another language"] = "Kobold stirbt, Ihr bekommt 50 Erfahrung.",
}) do
  local game = start()
  game.say(text)
  game.gain(50)
  game.wait(2)
  expectEqual(name, game.amounts(), " 0 | 0 | 50 | 50")
end

for language, text in pairs({
  German = "Kobold stirbt, Ihr bekommt 1234 Erfahrung. (+617 Erf. Ausgeruht Bonus)",
  Russian = "Кобольд погибает, вы получаете 1234 очка опыта (Отдых: +617).",
  Korean = "코볼트가 죽었습니다. 1234의 경험치를 획득했습니다. (휴식 경험치 보너스 +617)",
}) do
  local game = start(nil, "login", { xpMax = 5000 }, standIns.texts[language])
  game.say(text)
  game.gain(1234)
  expectEqual("a kill in " .. language, game.amounts(), " 1,234 | 0 | 0 | 1,234")
end

do
  local game = open()
  local function earn()
    game.say(KILL)
    game.turnIn(50)
    game.gain(100)
  end
  earn()
  expectResting("a kill and a quest without a session", game, NO_SESSION)
  game.press("Start")
  game.press("Pause")
  earn()
  expectEqual("a kill and a quest while paused", game.amounts(), " 0 | 0 | 0 | 0")
  game.press("Resume")
  game.gain(10)
  game.wait(1)
  expectEqual("messages from the pause name nothing after Resume", game.amounts(), " 0 | 0 | 10 | 10")
end

-- The clock and the tens of XP per hour

do
  local game = resume({
    activeSeconds = 100, runningSince = 7, kills = 0, quests = 0, other = 1000, xpMax = 25000,
  }, "reload")
  local function expectTime(name, time, perHour, level)
    expectEqual(name, game.values(), ("%s | %s | %s | 0 | 0 | 0 | 1,000 | 1,000"):format(perHour, time, level))
  end
  expectTime("100 seconds", "00:01:40", "36,000", "40 Min")
  game.wait(9)
  local texts = game.texts
  game.fire("PLAYER_XP_UPDATE", "party1")
  game.rest(nil)
  expectTime("109 seconds", "00:01:49", "36,000", "40 Min")
  expectEqual("texts written when nothing has changed", game.texts, texts + 2) -- the rested XP
  game.wait(1)
  expectTime("110 seconds", "00:01:50", "32,700", "44 Min")
  game.wait(9)
  expectTime("119 seconds", "00:01:59", "32,700", "44 Min")
  game.pass(2.5)
  game.tick()
  expectTime("a late tick, 121.5 seconds", "00:02:01", "29,600", "49 Min")
  game.pass(3)
  game.press("Pause")
  expectTime("a button between two tens, 124.5 seconds", "00:02:04", "28,900", "50 Min")
end

do
  local game = resume({
    activeSeconds = 100, runningSince = 7, kills = 0, quests = 0, other = 1000, xpMax = 25000,
  }, "reload")
  game.wait(4)
  game.gain(100)
  expectEqual("while XP waits", game.values(), "36,000 | 00:01:44 | 40 Min | 0 | 0 | 0 | 1,000 | 1,000")
  game.wait(1)
  expectEqual("when an amount grows between two tens", game.values(),
    "37,700 | 00:01:45 | 38 Min | 0 | 0 | 0 | 1,100 | 1,100")
end

-- The ticker

do
  local game = open()
  expectEqual("tickers without a session", game.countTickers(), 0)
  game.press("Start")
  expectEqual("tickers while running", game.countTickers(), 1)
  game.press("Pause")
  expectEqual("tickers while paused", game.countTickers(), 0)
  game.type("")
  game.type("")
  expectEqual("tickers while paused, opened again", game.countTickers(), 0)
  game.press("Resume")
  game.setScale(2)
  expectEqual("tickers after another text size", game.countTickers(), 1)
  game.gain(10)
  expectEqual("tickers after XP", game.countTickers(), 1)
  game.type("")
  expectEqual("tickers while closed", game.countTickers(), 0)
  game.pass(75)
  game.type("")
  expectEqual("tickers after opening again", game.countTickers(), 1)
  expectEqual("time went on while closed", game.values(), "480 | 00:01:15 | 1 Hr 38 Min | 0 | 0 | 0 | 10 | 10")
  game.press("Reset")
  expectEqual("tickers after reset", game.countTickers(), 0)
end

-- What the window listens to

do
  local BOTH = RUNNING_EVENTS .. " UPDATE_EXHAUSTION"
  local game = newGame(nil, "login")
  expectEqual("listens to while closed", game.listens(), "")
  game.type("")
  expectEqual("listens to while open", game.listens(), VISIBLE_EVENTS)
  game.press("Start")
  game.close()
  expectEqual("listens to while closed and running", game.listens(), RUNNING_EVENTS)
  game.type("")
  expectEqual("listens to while open and running", game.listens(), BOTH)
  game.showInterface(false)
  expectEqual("listens to while the interface is hidden", game.listens(), RUNNING_EVENTS)
  game.gain(40)
  game.pass(2)
  game.showInterface(true)
  expectEqual("the interface comes back", game.amounts(), " 0 | 0 | 40 | 40")
  game.press("Pause")
  expectEqual("listens to while open and paused", game.listens(), VISIBLE_EVENTS)
  game.press("Resume")
  expectEqual("listens to after Resume", game.listens(), BOTH)
  local saved = game.leave()
  expectEqual("listens to after a reload", newGame(saved, "reload").listens(), BOTH)
  expectEqual("listens to after a login", newGame(saved, "login").listens(), VISIBLE_EVENTS)
  game.press("Reset")
  expectEqual("listens to after Reset", game.listens(), VISIBLE_EVENTS)
  game.close()
  expectEqual("listens to after Reset, closed", game.listens(), "")
end

-- Logout, reload and loading screens

do
  local game = resume({ kills = 0, quests = 0, other = 1174 })
  game.press("Resume")
  game.gain(60)
  game.pass(30)
  local saved = game.leave()
  expectEqual("XP that waited at logout", saved.character.session.unnamed, 0)

  game = newGame(saved, "login", { xp = 560 })
  expect("login after a kill", game, "1,220 | 01:00:30 | 21 Min | 0 | 0 | 0 | 1,234 | 1,234", " | Paused | Resume",
    "bright purple to 0.56 at 0.32, dark purple to 0.20 at 0.16")
  game.wait(10)
  expectEqual("the time after login does not count", game.values(),
    "1,220 | 01:00:30 | 21 Min | 0 | 0 | 0 | 1,234 | 1,234")

  game = newGame(saved, "reload", { xp = 560 })
  expect("reload while running", game, "1,220 | 01:00:30 | 21 Min | 0 | 0 | 0 | 1,234 | 1,234", " |  | Pause | light")
  game.wait(10)
  expectEqual("the clock goes on after a reload", game.values():match("| (%S+)"), "01:00:40")

  game = newGame(saved, "reload", { xp = 600 })
  expectEqual("gained while the interface reloads", game.amounts(), " 0 | 0 | 1,274 | 1,274")
  expectEqual("gained while the interface reloads, motion", game.motion(), "")
  game.wait(5)
  expectEqual("gained while the interface reloads, later", game.amounts(), " 0 | 0 | 1,274 | 1,274")

  game.press("Pause")
  game = newGame(game.leave(), "reload", { xp = 700 })
  expect("reload while paused", game, "1,260 | 01:00:35 | 14 Min | 0 | 0 | 0 | 1,274 | 1,274", " | Paused | Resume",
    "bright purple to 0.70 at 0.32, dark purple to 0.30 at 0.16")
end

do
  local game = start()
  game.wait(30)
  game.gain(100)
  game.fire("PLAYER_ENTERING_WORLD", false, false)
  game.fire("PLAYER_XP_UPDATE", "player")
  game.wait(40)
  expectEqual("a loading screen on the way", game.values(), "5,140 | 00:01:10 | 8 Min | 0 | 0 | 0 | 100 | 100")
  game.close()
  game.fire("PLAYER_ENTERING_WORLD", false, false)
  expectEqual("a loading screen opens the window", game.isOpen(), false)

  local saved = game.leave()
  local second = newGame({ account = saved.account }, "login")
  expectEqual("another character: open", second.isOpen(), false)
  second.type("")
  expectResting("another character", second, NO_SESSION)
  game = newGame(saved, "login", { xp = 300 })
  expectEqual("the first character again: open", game.isOpen(), false)
  game.type("")
  expectEqual("the first character again", game.values(), "5,140 | 00:01:10 | 8 Min | 0 | 0 | 0 | 100 | 100")
end

do
  local damaged = { "text", 5, {} }
  for _, field in ipairs({ "activeSeconds", "kills", "quests", "other", "inLevel", "level", "xp", "xpMax" }) do
    local session = newSession({ runningSince = 7 })
    session[field] = nil
    table.insert(damaged, session)
    table.insert(damaged, newSession({ [field] = "text" }))
  end
  for index, session in ipairs(damaged) do
    for _, arrival in ipairs({ "login", "reload" }) do
      local game = newGame({ character = { session = session } }, arrival)
      expectEqual("damaged session " .. index .. ": open", game.isOpen(), false)
      game.type("")
      expectResting("damaged session " .. index, game, NO_SESSION)
    end
  end

  for _, value in ipairs({ "text", 5, true }) do -- everything that is saved of the XP tracker
    local name = "nothing but " .. tostring(value) .. " is saved"
    local game = newGame({ character = value, account = value }, "login")
    expectEqual(name .. ", open", game.isOpen(), false)
    game.type("")
    game.press("Start")
    game.gain(100)
    game.pass(60)
    game.press("Reset")
    expectEqual(name .. ", the next session", game.xpHistory(), "5000 Duskwood Anna 60 0/0/100 20-20")
    -- Without any table of the account the session is still there.
    game = newGame({ character = { session = newSession() }, account = value }, "login", { xp = 500 })
    game.press("Reset")
    expectEqual(name .. " for the account, saved", #game.xpEntries(), 1)
  end

  local session = newSession({ unnamed = "text" })
  session.named = nil
  local game = newGame({ character = { session = session } }, "login", { xp = 500 })
  game.press("Resume")
  game.gain(50)
  game.wait(2)
  expectEqual("waiting XP is not looked at when it is damaged", game.amounts(), " 4,000 | 1,500 | 550 | 6,050")
end

-- Open or closed, as the player left it

do
  local game = start()
  game.gain(100)
  game.wait(40)
  game.close()
  game = newGame(game.leave(), "reload", { xp = 300 })
  expectEqual("closed while running, open after a reload", game.isOpen(), false)
  expectEqual("closed while running, raised after a reload", game.raised, nil)
  expectEqual("closed while running, listens to after a reload", game.listens(), RUNNING_EVENTS)
  game.say(KILL)
  game.gain(50)
  game.wait(50)
  game.type("")
  expect("the session went on behind the closed window", game, "6,000 | 00:01:30 | 6 Min | 0 | 50 | 0 | 100 | 150",
    " |  | Pause | light")
end

for _, arrival in ipairs({ "login", "reload" }) do
  local at = ", after a " .. arrival
  local game = newGame(open().leave(), arrival)
  expectResting("left open without a session" .. at, game, NO_SESSION)
  expectEqual("left open without a session, corner" .. at, game.corner(), FIRST_CORNER)
  expectEqual("left open without a session, sounds" .. at, #game.sounds, 0)
  expectEqual("left open without a session, listens to" .. at, game.listens(), VISIBLE_EVENTS)
  game.press("Start")
  game.press("Pause")
  game = newGame(game.leave(), arrival)
  expectEqual("left open with a session" .. at, game.values(), "First minute | 00:00:00 | -- | 0 | 0 | 0 | 0 | 0")
  game.close()
  game = newGame(game.leave(), arrival)
  expectEqual("left closed with a session" .. at, game.isOpen(), false)
  game.type("")
  game.press("Reset")
  game.close()
  game = newGame(game.leave(), arrival)
  expectEqual("left closed without a session" .. at, game.isOpen(), false)
end

-- Nothing usable is saved about the window, at a first login or in a damaged file. It opens if there is a usable
-- session.
for _, window in ipairs({ "missing", "text", 5, true }) do
  for name, session in pairs({ usable = newSession(), missing = false, damaged = { kills = 5 } }) do
    for _, arrival in ipairs({ "login", "reload" }) do
      local at = (", window %s, session %s, %s"):format(tostring(window), name, arrival)
      local isOpen = name == "usable"
      local game = newGame({ character = {
        session = session or nil, window = window ~= "missing" and window or nil,
      } }, arrival)
      expectEqual("open without a usable window" .. at, game.isOpen(), isOpen)
      expectEqual("saved without a usable window" .. at, game.savedWindow(), "isOpen " .. tostring(isOpen))
      game = newGame(game.leave(), arrival)
      expectEqual("open the next time" .. at, game.isOpen(), isOpen)
      game.type("")
      game = newGame(game.leave(), arrival)
      expectEqual("open after the player has changed it" .. at, game.isOpen(), not isOpen)
    end
  end
end
for _, case in ipairs({ { {}, false }, { { isOpen = "text" }, true }, { { isOpen = {} }, true } }) do
  local game = newGame({ character = { session = newSession(), window = case[1] } })
  expectEqual("open with a damaged field", game.isOpen(), case[2])
  game.type("")
  expectEqual("saved over a damaged field", game.savedWindow(), "isOpen " .. tostring(not case[2]))
end

do
  local game = resume()
  game.close()
  local first = game.leave()
  local second = open({ account = first.account }).leave()
  for name, case in pairs({ first = { first, false }, second = { second, true } }) do
    game = newGame({ account = second.account, character = case[1].character })
    expectEqual("two characters, open for the " .. name, game.isOpen(), case[2])
  end
end

-- What the player did not do is not saved, and a loading screen opens and closes nothing.
for _, isOpen in ipairs({ true, false }) do
  local at = isOpen and ", window open" or ", window closed"
  local game = resume()
  if not isOpen then game.close() end
  game.raised = nil
  local function expectSame(name)
    expectEqual("open after " .. name .. at, game.GoblinHubXPTracker:IsShown(), isOpen)
    expectEqual("saved after " .. name .. at, game.savedWindow(), "isOpen " .. tostring(isOpen))
  end
  game.fire("PLAYER_ENTERING_WORLD", false, false)
  expectSame("a loading screen")
  game.showInterface(false)
  expectSame("hiding the interface")
  game.fire("PLAYER_ENTERING_WORLD", false, false)
  expectSame("a loading screen without the interface")
  game.showInterface(true)
  expectSame("showing the interface")
  expectEqual("raised by any of them" .. at, game.raised, nil)
  game.showInterface(false)
  expectEqual("logged out while the interface was hidden" .. at, newGame(game.leave()).isOpen(), isOpen)
end

-- Every way to close and to open it
for name, act in pairs({
  ["the command"] = function(game) game.type("") end,
  ["the X"] = function(game)
    if game.isOpen() then game.close() else game.type("") end
  end,
  ["the command while the interface is hidden"] = function(game)
    game.showInterface(false)
    game.type("")
    game.showInterface(true)
  end,
}) do
  local game = resume()
  for _, isOpen in ipairs({ false, true }) do
    act(game)
    expectEqual("open after " .. name, game.isOpen(), isOpen)
    expectEqual("saved after " .. name, game.savedWindow(), "isOpen " .. tostring(isOpen))
  end
  act(game)
  expectEqual("open after a login after " .. name, newGame(game.leave()).isOpen(), false)
end

for _, isOpen in ipairs({ true, false }) do
  for name, session in pairs({ ["a session"] = newSession({ level = 60 }), ["no session"] = false }) do
    local game = newGame({ character = { session = session or nil, window = { isOpen = isOpen } } }, "login",
      { level = 60, xp = 0, xpMax = 0 })
    expectEqual("at level 60 with " .. name .. ", open as it was left", game.isOpen(), isOpen)
  end
end

-- The chat line about a paused session whose window stays closed

local PAUSED_LINE = "GoblinHub XP: Your session is paused. Type /goblinxp to open it."

-- A character with a paused session. isOpen: how the window was left
local function pausedCharacter(isOpen)
  return { character = { session = newSession(), window = { isOpen = isOpen } } }
end
local function expectChat(name, game, expected)
  expectEqual("chat, " .. name, table.concat(game.chat, "\n"), expected)
end

for name, case in pairs({ closed = { false, PAUSED_LINE }, open = { true, "" } }) do
  local saved, expected = pausedCharacter(case[1]), case[2]
  for _, at in ipairs({ "first login", "second login" }) do
    local game = newGame(saved, "login", { xp = 500 })
    game.pass(2.5)
    expectChat(name .. ", before three seconds, " .. at, game, "")
    game.fire("PLAYER_ENTERING_WORLD", false, false)
    game.pass(0.5)
    expectChat(name .. ", " .. at, game, expected)
    game.fire("PLAYER_ENTERING_WORLD", false, false)
    game.wait(60)
    expectChat(name .. ", a minute later, " .. at, game, expected)
    saved = game.leave()
  end

  local game = newGame(saved, "login", { xp = 500 })
  game.showInterface(false)
  game.pass(3)
  expectChat(name .. ", interface hidden", game, expected)

  game = newGame(saved, "reload", { xp = 500 })
  game.fire("PLAYER_ENTERING_WORLD", false, false)
  game.wait(60)
  expectChat(name .. ", after a reload", game, "")
end

do
  local game = start()
  game.close()
  local saved = game.leave()
  game = newGame(saved, "reload")
  game.wait(5)
  expectChat("closed while running, after a reload", game, "")
  game = newGame(saved, "login")
  game.wait(5)
  expectChat("closed while running, after a login", game, PAUSED_LINE)
end

-- What the player does in the first three seconds
for name, case in pairs({
  ["opened"] = { "", function(game) game.type("") end },
  ["opened while the interface is hidden"] = { "", function(game)
    game.showInterface(false)
    game.type("")
  end },
  ["opened and closed"] = { PAUSED_LINE, function(game)
    game.type("")
    game.type("")
  end },
  ["reset"] = { "", function(game)
    game.type("")
    game.press("Reset")
    game.type("")
  end },
  ["resumed"] = { "", function(game)
    game.type("")
    game.press("Resume")
    game.type("")
  end },
  ["the highest level reached"] = { "", function(game)
    game.change("PLAYER_LEVEL_CHANGED", { level = 60, xp = 0, xpMax = 0 })
  end },
}) do
  local game = newGame(pausedCharacter(false), "login", { xp = 500 })
  game.pass(1)
  case[2](game)
  game.wait(5)
  expectChat(name .. " before the line", game, case[1])
end

do
  local game = newGame(pausedCharacter(false), "login", { level = 60, xp = 0, xpMax = 0 })
  game.wait(5)
  expectChat("at the highest level", game, "")
end

for name, character in pairs({
  ["no session"] = { window = { isOpen = false } },
  ["nothing saved"] = {},
  ["a damaged session"] = { session = { kills = 5 } },
  ["nothing saved about the window"] = { session = newSession() },
}) do
  local game = newGame({ character = character }, "login", { xp = 500 })
  game.wait(5)
  expectChat(name, game, "")
end

do
  local game = resume({ runningSince = 7 }, "reload")
  game.wait(10)
  game.press("Reset")
  expectResting("reset of an hour", game, savedWith("5,980"), 0, AN_HOUR) -- and ten seconds
  expectEqual("saved after Reset", game.leave().character.session, nil)
end

do -- everything that a session holds after a minute
  local game = start()
  game.say(KILL)
  game.gain(50)
  game.pass(70.5)
  game.press("Pause")
  expectEqual("the session", (standIns.listFields(game.session()):gsub("table: [^,]+", "{}")),
    "activeSeconds 70.5, inLevel 50, inZone 1, kills 50, level 20, named {}, other 0, quests 0, startLevel 20,"
      .. " startedAt 5000, unnamed 0, unnamedSince 1000, xp 250, xpMax 1000, zone Duskwood, zones {}")
end

-- The entry at the minimap

-- text: the lines about the session, of which the first one begins behind the name. isOpen: whether the window is open
local function entryOf(text, isOpen)
  return ("ANCHOR_LEFT GoblinHub XP\n\nXP per Hour: %s\n\n<Click to %s the XP tracker> (green)\n"
    .. "<Right-click for the options> (green)"):format(text, isOpen and "hide" or "show")
end
-- The button on the rim of the map says the same and one line more. The map is in the upper right corner of the screen,
-- so the tooltip hangs on its left. At 138 degrees the upper edge of the button is 104 * sin(138) + 15.5 above the
-- middle of the map, which makes it 13.9104 below the upper edge of that.
local BESIDE_MAP = "TOPRIGHT at TOPLEFT -24.5 -13.9104 "
local function expectEntry(name, game, text)
  local entry = entryOf(text, game.isOpen())
  game.pointAtEntry()
  expectEqual("the entry, " .. name, game.tooltip(), entry)
  game.leaveEntry()
  expectEqual("the entry after leaving, " .. name, game.tooltip(), "")
  game.pointAt("minimap")
  expectEqual("the button at the minimap, " .. name, game.tooltip(),
    entry:gsub("^ANCHOR_LEFT ", BESIDE_MAP) .. "\n<Drag to move this button> (green)")
  game.pointAt()
  expectEqual("the button after leaving, " .. name, game.tooltip(), "")
end

-- Every state, right after a login or a reload, with each way in which the window can have been left. Nothing depends
-- on that. xp: fields of the session, no session if left out.
for name, case in pairs({
  ["no session"] = { "No session (gold)" }, -- instead of the number
  ["paused"] = { "6,000 (gold)\nPaused: 1 Hr (white)", xp = {} },
  ["running"] = { "6,000 (gold)\nRunning: 1 Hr (white)", xp = { runningSince = 7 }, arrival = "reload" },
  ["first minute"] = { "First minute (gold)\nRunning: < 1 minute (white)",
    xp = { runningSince = 7, activeSeconds = 59.9 }, arrival = "reload" },
  ["a full minute"] = { "360,000 (gold)\nPaused: 1 Min (white)", xp = { activeSeconds = 60 } },
  ["nothing counted"] = { "0 (gold)\nPaused: 1 Hr (white)", xp = { kills = 0, quests = 0, other = 0 } },
  ["highest level"] = { "6,000 (gold)\nMax Level: 1 Hr (white)", xp = {}, level = 60 },
  ["highest level, running before the reload"] = { "6,000 (gold)\nMax Level: 1 Hr (white)",
    xp = { runningSince = 7, level = 60 }, arrival = "reload", level = 60 },
  ["highest level, first minute"] = { "-- (gold)\nMax Level: < 1 minute (white)", xp = { activeSeconds = 10 },
    level = 60 },
  ["highest level without a session"] = { "Max Level (gold)", level = 60 },
}) do
  local character = { level = case.level or 20, xp = 500 }
  for left, state in pairs({ closed = { isOpen = false }, large = { isOpen = true },
    small = { isOpen = true, isSmall = true } }) do
    local saved = { character = { session = case.xp and newSession(case.xp), window = state } }
    local game = newGame(saved, case.arrival, character)
    expectEntry(name .. ", " .. left, game, case[1])
    expectEntry(name .. ", again, " .. left, game, case[1])
    expectSameTable("saved after pointing, " .. name .. ", " .. left, newGame(saved, case.arrival, character).leave(),
      game.leave())
  end
end

do -- after Reset there is no session, whatever the window says about the last one
  for level, text in pairs({ [20] = "No session (gold)", [60] = "Max Level (gold)" }) do
    local game = resume({ level = level })
    game.press("Reset")
    expectEqual("what the window says, level " .. level, game.told(), savedWith("6,000"))
    expectEntry("after Reset, level " .. level, game, text)
  end
end

do -- the highest level is reached behind the closed window
  local game = resume({ runningSince = 7, level = 59 }, "reload")
  game.close()
  game.reachLevel(0, 2000)
  expectEntry("highest level behind a closed window", game, "6,500 (gold)\nMax Level: 1 Hr (white)")
end

-- XP behind a closed window waits for its name for a second. Then the entry counts it without any help.
do
  local game = resume({ runningSince = 7 }, "reload")
  game.close()
  game.gain(50)
  game.pass(0.5)
  expectEntry("XP without a name", game, "5,990 (gold)\nRunning: 1 Hr (white)")
  game.pass(4.5)
  expectEntry("XP that nobody has named", game, "6,040 (gold)\nRunning: 1 Hr (white)")
  expectEqual("saved Other after pointing", game.session().other, 550)

  game.type("")
  game.gain(50)
  game.pass(1.5)
  game.pointAtEntry()
  game.tick()
  expectEqual("the open window follows after pointing", game.amounts(), " 4,000 | 1,500 | 600 | 6,100")
end

-- Pointing in between changes nothing of what is counted, named, saved or kept in the history.
for _, isOpen in ipairs({ false, true }) do
  local function play(points)
    local game = start()
    if not isOpen then game.close() end
    local function pass(seconds)
      if points then game.pointAtEntry() end
      game.pass(seconds)
      if points then
        game.pointAtEntry()
        game.leaveEntry()
      end
    end
    game.gain(50)
    pass(0.9)
    game.say(KILL) -- after its XP
    pass(0.1)
    game.say(KILL) -- before its XP
    pass(4.9)
    game.gain(50)
    pass(0.1)
    game.gain(30)
    pass(1.5)
    game.turnIn(30) -- too late for the 30 before, but in time for these
    pass(2)
    game.gain(30)
    pass(0.5)
    game.say(KILL) -- its XP comes too late
    pass(5)
    game.gain(50)
    pass(61)
    local saved = game.leave()
    return saved, game
  end

  local expected, plain = play(false)
  local saved, game = play(true)
  local at = isOpen and ", open" or ", closed"
  expectSameTable("pointing in between" .. at, expected, saved)
  local session = saved.character.session
  expectEqual("Kills, Quests, Other" .. at, session.kills .. " " .. session.quests .. " " .. session.other, "100 30 80")

  -- And the next opening and Reset find the same.
  for _, one in ipairs({ plain, game }) do
    if not isOpen then one.type("") end
    one.press("Reset")
  end
  expectEqual("sessions in the history" .. at, #game.xpEntries(), 1)
  expectSameTable("the history" .. at, plain.xpEntries(), game.xpEntries())
end

-- A click does what the command does. So with every mouse button but the right one, or if the game names none. That one
-- opens the options page and nothing else.
do
  local TEXT = "6,000 (gold)\nPaused: 1 Hr (white)"
  local function describe(game)
    local states = { table.concat(game.sounds, " ") }
    for _, frameName in ipairs({ "GoblinHubXPTracker", "GoblinHubXPHistory" }) do
      local frame = game[frameName]
      table.insert(states, ("%s %s %s %s"):format(
        frameName, tostring(frame:IsVisible()), game.corner(frame), frame:GetHeight()))
    end
    table.insert(states, game.savedWindow())
    return table.concat(states, ", ")
  end

  for _, mouseButton in ipairs({ "LeftButton", "RightButton", "MiddleButton", "Other", false }) do
    local isRight = mouseButton == "RightButton"
    local name = "click with " .. tostring(mouseButton)
    for _, isSmall in ipairs({ false, true }) do
      local saved = pausedCharacter(false)
      saved.character.window.isSmall = isSmall
      local game, other = newGame(saved, "login", { xp = 500 }), newGame(saved, "login", { xp = 500 })
      for _, isOpen in ipairs({ true, false, true }) do
        game.pointAtEntry()
        expectEqual("tooltip before a " .. name, game.tooltip(), entryOf(TEXT, game.isOpen()))
        game.clickEntry(mouseButton or nil)
        expectEqual("tooltip after a " .. name, game.tooltip(), "")
        game.leaveEntry()
        expectEqual(name .. ", the options", game.options.isOpen(), isRight)
        if isRight then
          expectEqual(name .. ", the page", game.options.page:IsVisible(), true)
          game.options.close()
        else
          other.type("")
        end
        expectEqual(name .. ", as with the command", describe(game), describe(other))
        if not isRight then expectEqual(name .. ", open", game.isOpen(), isOpen) end
      end
      expectEqual(name .. ", sounds", table.concat(game.sounds, " "), isRight and "" or "on quit on")
      expectEqual(name .. ", chat", #game.chat, 0)
      expectSameTable(name .. ", saved", other.leave(), game.leave())
    end
  end
end

-- "Clicks on the button" at the minimap, "Show and hide": a click does what the command does, so a small window opens
-- small and in its place. A right-click opens the options page and nothing else. "In a fight": then only a line comes
-- into the chat for it, and the left click works.
for _, isInFight in ipairs({ false, true }) do
  for _, isSmall in ipairs({ true, false }) do
    local at = (isSmall and ", small" or ", large") .. (isInFight and ", in a fight" or "")
    local saved = pausedCharacter(false)
    saved.character.window.isSmall = isSmall
    local game, other = newGame(saved, "login", { xp = 500 }), newGame(saved, "login", { xp = 500 })
    game.options.isInFight = isInFight
    for _, isOpen in ipairs({ true, false, true }) do
      game.clickMinimapButton("LeftButton")
      other.type("")
      expectEqual("open after a click at the minimap" .. at, game.isOpen(), isOpen)
      expectEqual("the window after a click at the minimap" .. at, game.savedWindow(), other.savedWindow())
      expectEqual("its size after a click at the minimap" .. at, game.size(), other.size())
      expectEqual("its place after a click at the minimap" .. at, game.corner(), other.corner())
    end
    expectEqual("sounds of the clicks at the minimap" .. at, table.concat(game.sounds, " "), "on quit on")
    expectEqual("chat after the clicks at the minimap" .. at, #game.chat, 0)
    game.clickMinimapButton("RightButton")
    expectEqual("the options after a right-click at the minimap" .. at, game.options.isOpen(), not isInFight)
    expectEqual("chat after a right-click at the minimap" .. at, table.concat(game.chat, "\n"),
      isInFight and "GoblinHub XP: You can't do that while in combat" or "")
    expectEqual("open after a right-click at the minimap" .. at, game.isOpen(), true)
  end
end

-- "A paused session shows on the button"

-- Each step with the window open and closed. A step that needs the buttons of the window opens it for that. "Closed"
-- means that it is closed again before anybody looks.
for _, isOpen in ipairs({ true, false }) do
  local at = isOpen and ", open" or ", closed"
  local game
  local function expectSign(name, isThere)
    expectEqual("the sign, " .. name .. at .. ", at once", game.hasPauseSign(), isThere)
    if game.isOpen() ~= isOpen then game.type("") end
    expectEqual("the sign, " .. name .. at, game.hasPauseSign(), isThere)
  end
  local function press(word)
    if not game.isOpen() then game.type("") end
    game.press(word)
  end
  local function relog(arrival, fields)
    local character = { xp = 700 }
    for name, value in pairs(fields or {}) do character[name] = value end
    game = newGame(game.leave(), arrival, character)
    expectEqual("the window after a " .. arrival .. at, game.isOpen(), isOpen)
  end

  game = newGame()
  expectSign("no session", false)
  press("Start")
  expectSign("Start", false)
  game.gain(100)
  game.pass(70)
  relog("reload")
  expectSign("running, after a reload", false)
  press("Pause")
  expectSign("Pause", true)
  relog("reload")
  expectSign("paused, after a reload", true)
  press("Resume")
  expectSign("Resume", false)
  relog("login") -- "After a login": it ran at the logout
  expectSign("after a login", true)
  press("Reset")
  expectSign("Reset", false)
  relog("login")
  expectSign("no session, after a login", false)

  -- The door of a dungeon: a running session ends there and a new one runs, a paused one stays as it is, until a click
  -- on "Start" begins a new one.
  press("Start")
  if game.isOpen() ~= isOpen then game.type("") end
  game.goTo(standIns.places.STRATHOLME)
  game.gain(100)
  game.pass(100)
  game.goTo(standIns.places.SCHOLOMANCE)
  expectSign("at the door of another dungeon", false)
  game.pass(100)
  press("Pause")
  if game.isOpen() ~= isOpen then game.type("") end
  game.goTo(standIns.places.STRATHOLME)
  expectSign("paused, at the door of another dungeon", true)
  press("Start")
  expectSign("a new session in another dungeon", false)

  -- "Highest level": reached while running and while paused, and at a login. With a session, and after its Reset
  for _, isPaused in ipairs({ false, true }) do
    local name = isPaused and "paused" or "running"
    game = newGame({ character = { session = newSession({ level = 59 }), window = { isOpen = isOpen } } }, "login",
      { level = 59, xp = 500 })
    expectSign("level 59", true)
    if not isPaused then press("Resume") end
    expectSign("level 59, " .. name, isPaused)
    game.reachLevel(0, 2000)
    expectSign("the highest level is reached, " .. name, false)
    relog("login", { level = 60, xp = 0, xpMax = 2000 })
    expectSign("login at the highest level, " .. name, false)
    press("Reset")
    expectSign("Reset at the highest level, " .. name, false)
  end
  -- Any other level leaves the sign, and the session gets nothing of what came in the pause.
  game = newGame({ character = { session = newSession(), window = { isOpen = isOpen } } }, "login", { xp = 500 })
  game.reachLevel(300, 2000)
  expectSign("a new level in a pause", true)
  if not game.isOpen() then game.type("") end
  expectEqual("the amounts after a new level in a pause" .. at, game.amounts(), " 4,000 | 1,500 | 500 | 6,000")
  expectEqual("listens to after a new level in a pause" .. at, game.listens(), VISIBLE_EVENTS)
end
for _, damaged in ipairs({ true, 5, {}, { activeSeconds = 60 } }) do -- counts as no session
  expectEqual("the sign with a damaged session",
    newGame({ character = { session = damaged } }, "login", { xp = 500 }).hasPauseSign(), false)
end

-- The tooltip of someone else stays, also when the game uses the line for another menu.
for name, act in pairs({
  leaving = function(game) game.leaveEntry() end, ["a click"] = function(game) game.clickEntry("LeftButton") end,
}) do
  local game = newGame()
  game.pointAtEntry()
  game.takeTooltip()
  act(game)
  expectEqual("the tooltip of someone else after " .. name, game.tooltip(), "Hearthstone")
  game.pointAtEntry()
  act(game)
  game.useLineAnew()
  game.clickEntry() -- by a macro
  expectEqual("the tooltip of another menu after " .. name, game.tooltip(), "ANCHOR_LEFT Another menu")
end

-- Beside the list, on the side with more room. The middle of the screen is at 682.5.
for _, case in ipairs({
  { 1300, 1, "ANCHOR_LEFT" }, { 683, 1, "ANCHOR_LEFT" }, { 682, 1, "ANCHOR_RIGHT" }, { 150, 1, "ANCHOR_RIGHT" },
  { 900, 0.7, "ANCHOR_RIGHT" }, { 600, 1.2, "ANCHOR_LEFT" }, -- the game has scaled the list with the minimap
}) do
  local game = newGame()
  game.lineRight, game.lineScale = case[1], case[2]
  game.pointAtEntry()
  expectEqual(("side of the tooltip with the line at %g, scale %g"):format(case[1], case[2]),
    game.tooltip():match("^%S+"), case[3])
end

do -- it is drawn once
  local game = resume({ runningSince = 7 }, "reload")
  game.pointAtEntry()
  local text = game.tooltip()
  game.wait(120)
  game.updateTooltip()
  expectEqual("the entry two minutes later", game.tooltip(), text)
end

-- Reset saves the session

for _, isPaused in ipairs({ false, true }) do
  local at = isPaused and " while paused" or " while running"
  local game = start()
  game.say(KILL)
  game.gain(50)
  game.turnIn(30)
  game.gain(30)
  game.gain(20) -- waits for its name
  game.pass(0.5)
  if isPaused then
    game.pass(89.5)
    game.press("Pause")
    game.pass(2 * 3600)
  else
    game.wait(89)
    game.gain(10) -- also waits, and Reset comes first
    game.pass(0.5)
  end
  game.press("Reset")
  local expected = "5000 Duskwood Anna 90 50/30/" .. (isPaused and 20 or 30) .. " 20-20"
  expectEqual("XP history after Reset" .. at, game.xpHistory(), expected)
  expectResting("XP tracker after Reset" .. at, game, savedWith(isPaused and "4,000" or "4,400"), 0,
    isPaused and "50 | 30 | 20 | 100" or "50 | 30 | 30 | 110")
  local saved = game.leave()
  expectEqual("saved XP session after Reset" .. at, saved.character.session, nil)
  for _, arrival in ipairs({ "login", "reload" }) do
    expectEqual("XP history after Reset" .. at .. " and a " .. arrival, newGame(saved, arrival).xpHistory(), expected)
  end
end

-- Started in Westfall at level 20. Everything after that happens in Duskwood.
do
  local game = open()
  game.pass(3) -- until nothing asks for the place any more, because the character moves without an event here
  game.zone, game.serverTime = "Westfall", 4000
  game.press("Start")
  game.gain(100)
  game.zone, game.serverTime = "Duskwood", 5000
  game.wait(60)
  game.press("Pause")
  game.press("Resume")
  for _, arrival in ipairs({ "reload", "login" }) do
    game = newGame(game.leave(), arrival, { xp = 300 })
    expectEqual("XP history after a " .. arrival .. " without Reset", game.xpHistory(), "")
    expectEqual("XP tracker after a " .. arrival .. " without Reset", game.amounts(), " 0 | 0 | 100 | 100")
  end
  game.press("Resume")
  game.reachLevel(50, 2000)
  game.wait(1)
  game.press("Reset")
  expectEqual("time and first level of Start, and its zone, which is also the longest one", game.xpHistory(),
    "4000 Westfall Anna 61 0/0/850 20-21")
end

do
  local game = open()
  game.zone = ""
  game.press("Start")
  game.gain(100)
  game.pass(60)
  game.press("Reset")
  expectEqual("the game does not know the zone", game.xpHistory(), "5000 nil Anna 60 0/0/100 20-20")
end

-- Through several zones. Start is at 4000, everything after it at 5000.
for name, journey in pairs(standIns.newJourneys(HIDDEN)) do
  for _, form in ipairs(journey.needsButtons and { "large" } or { "large", "small", "closed" }) do
    local at = ("%s, window %s"):format(name, form)
    local xp = 0
    local function earn(game)
      game.gain(100)
      xp = xp + 100
    end
    local function relog(game, arrival, place, change)
      local fields = { xp = game.session().xp }
      local saved = game.leave()
      saved.zone, saved.instance = place[1], place[2] and { place[2], place[3] }
      if change then change(saved.character.session) end
      return newGame(saved, arrival, fields)
    end

    local zone, instanceName, kind = unpack(journey.start or { "The Barrens" })
    local game = open({ zone = zone, instance = instanceName and { instanceName, kind } })
    game.serverTime = 4000
    game.press("Start")
    game.serverTime = 5000
    if form == "small" then game.clickArrow("Minimize") end
    if form == "closed" then game.close() end
    game = journey.play(game, earn, relog)
    if form == "small" then game.clickArrow("Maximize") end
    if form == "closed" then game.type("") end
    game.press("Reset")
    expectEqual(at .. ", XP history", game.xpHistory(),
      ("4000 %s Anna %d 0/0/%d 20-20"):format(journey.zone, journey.seconds, xp))
    expectEqual(at .. ", zones", game.savedZones(), journey.zones)
  end
end

do -- "Highest level in a dungeon"
  local game = start(nil, "login", { level = 59 })
  game.pass(40)
  game.travel(15, "The Barrens", "Wailing Caverns", "party")
  game.pass(200)
  game.travel(0, "Duskwood")
  game.pass(20)
  game.travel(0, "The Barrens", "Wailing Caverns", "party")
  game.pass(100)
  game.reachLevel(0, 2000)
  expectEqual("highest level in a dungeon, zone events", game.zoneEvents(), "")
  game.pass(1200)
  game.travel(15, "The Barrens")
  game.pass(1200)
  game.press("Reset")
  expectEqual("highest level in a dungeon", game.xpHistory(), "5000 Wailing Caverns Anna 375 0/0/800 59-60")
  expectEqual("highest level in a dungeon, zones", game.savedZones(), "Wailing Caverns party 300, Duskwood 60")
end

-- Another dungeon begins a new session.

local STRATHOLME, SCHOLOMANCE = standIns.places.STRATHOLME, standIns.places.SCHOLOMANCE
local LAST_SAVED = "Your last session was saved."
local SAVED_LINE = "GoblinHub XP: Your session was saved to the history. A new one started in %s."
local IN_SCHOLOMANCE = SAVED_LINE:format("Scholomance")

-- Presses Start at a place. saved, ...: more for newGame
local function startAt(place, saved, ...)
  saved = saved or {}
  saved.zone, saved.instance = place[1], place[2] and { place[2], place[3] }
  return start(saved, ...)
end
-- The two events of a door
local function arriveAt(place, game)
  game.zone, game.instance = place[1], place[2] and { place[2], place[3] }
  game.fire("PLAYER_ENTERING_WORLD", false, false)
  game.fire("ZONE_CHANGED_NEW_AREA")
end

do -- as a player reported it on 2026-12-28: "Two dungeons without Reset"
  local game = startAt(STRATHOLME)
  game.gain(100)
  game.wait(2400)
  local sounds = #game.sounds
  game.travel(10, unpack(SCHOLOMANCE))
  expectEqual("two dungeons without Reset, XP", game.sessions(), "Stratholme 2410 100 | Scholomance 0 0")
  expect("two dungeons without Reset", game, "First minute | 00:00:00 | -- | 0 | 0 | 0 | 0 | 0",
    LAST_SAVED .. " |  | Pause | light", "bright purple to 0.30 at 1, dark purple to 0.30 at 0.5")
  expectEqual("two dungeons without Reset, motion", game.motion(), "")
  expectEqual("two dungeons without Reset, sounds", #game.sounds, sounds)
  game.gain(40)
  game.wait(1200)
  game.press("Reset")
  expectEqual("two dungeons, XP after Reset", game.sessions(), "Stratholme 2410 100, Scholomance 1200 40")
end

-- Every door, in every form, and with the place told at once or late
for name, door in pairs(standIns.newDoors(HIDDEN)) do
  for _, form in ipairs({ "large", "small", "closed" }) do
    for _, late in ipairs({ false, "second event", 1, 3 }) do
      local at = ("XP, %s, window %s, place told late: %s"):format(name, form, tostring(late))
      local game = startAt(door.stays[1][1])
      if form == "small" then game.clickArrow("Minimize") end
      if form == "closed" then game.close() end
      local sounds = #game.sounds
      standIns.playDoors(game, door.stays, late, function(amount) game.gain(amount) end)
      game.pass(0) -- so that a line of the chat that is due now is there

      local expected, chat = "", {}
      for index, session in ipairs(door.sessions) do
        expected = expected .. (index == #door.sessions and " | " or index > 1 and ", " or "") .. session
        if index > 1 then table.insert(chat, SAVED_LINE:format(session:match("^(.-) %d"))) end
      end
      local actual = game.sessions()
      if late == 1 or late == 3 then -- only the length of the sessions may be another one
        actual, expected = actual:gsub("%d+ (%d+)", "%1"), expected:gsub("%d+ (%d+)", "%1")
      end
      expectEqual(at, actual, expected)
      expectEqual(at .. ", chat", table.concat(game.chat, "\n"), table.concat(chat, "\n"))
      expectEqual(at .. ", sounds", #game.sounds, sounds)
      expectEqual(at .. ", whether it is open", game.isOpen(), form ~= "closed")
      expectEqual(at .. ", what it listens to", game.zoneEvents(), "PLAYER_LEAVING_WORLD ZONE_CHANGED_NEW_AREA")
    end
  end
end

-- Between the events of a door and the second and third look at the place, which the game tells late here
for name, case in pairs({
  ["Reset"] = { function(game) game.press("Reset") end, "Stratholme 600 100" },
  ["Pause"] = { function(game) game.press("Pause") end, " | Stratholme 600 100 paused" },
  ["a reload"] = { function(game)
    local saved = game.leave()
    saved.zone, saved.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
    return newGame(saved, "reload", { xp = 300 })
  end, "Stratholme 600 100 | Scholomance 3 0" },
  ["nothing"] = { function() end, "Stratholme 601 100 | Scholomance 2 0" },
}) do
  local game = startAt(STRATHOLME)
  game.gain(100)
  game.pass(600)
  arriveAt(STRATHOLME, game) -- as the game still says
  game = case[1](game) or game
  game.zone, game.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
  for _ = 1, 3 do game.pass(1) end
  expectEqual("XP between event and timer, " .. name, game.sessions(), case[2])
end

-- XP around the loading screen. Before it the session has 100 XP at 300 of 1,000, after it 30 more come. Each case:
-- what the client says during the loading screen, the event about XP that comes only after the door, if there is one,
-- and both sessions with kills/quests/other and their levels. "nothing" is an event that nobody hears.
for name, case in pairs({
  ["60 XP, told at once"] = { { "PLAYER_XP_UPDATE", { xp = 360 } }, nil, "0/0/160 20-20", "0/0/30 20" },
  ["60 XP, not told until the door"] = { { "nothing", { xp = 360 } }, nil, "0/0/100 20-20", "0/0/90 20" },
  ["60 XP, told after the door"] = { nil, { xp = 360 }, "0/0/100 20-20", "0/0/90 20" },
  ["0 of 0 at the door"] = { { "nothing", { xp = 0, xpMax = 0 } }, { xp = 360, xpMax = 1000 },
    "0/0/100 20-20", "0/0/90 20" },
  ["0 of 0 at the door, and a new level"] = { { "nothing", { xp = 0, xpMax = 0 } },
    { level = 21, xp = 50, xpMax = 2000 }, "0/0/100 20-20", "0/0/780 20" },
  ["a new level, told at once"] = { { "PLAYER_XP_UPDATE", { level = 21, xp = 50, xpMax = 2000 } }, nil,
    "0/0/850 20-21", "0/0/30 21" },
  ["a new level, not told until the door"] = { { "nothing", { level = 21, xp = 50, xpMax = 2000 } }, nil,
    "0/0/100 20-20", "0/0/780 20" },
  ["half of a new level, the maximum first"] = { { "nothing", { xpMax = 2000 } }, { level = 21, xp = 50 },
    "0/0/100 20-20", "0/0/780 20" },
  ["half of a new level, the XP first"] = { { "nothing", { xp = 50 } }, { level = 21, xpMax = 2000 },
    "0/0/100 20-20", "0/0/780 20" },
}) do
  for _, isClosed in ipairs({ false, true }) do
    local game = startAt(STRATHOLME)
    if isClosed then game.close() end
    game.gain(100)
    game.pass(600)
    game.fire("PLAYER_LEAVING_WORLD")
    if case[1] then game.change(case[1][1], case[1][2]) end
    arriveAt(SCHOLOMANCE, game)
    if case[2] then game.change("PLAYER_XP_UPDATE", case[2]) end
    game.pass(5)
    game.gain(30)
    game.pass(5)
    if isClosed then game.type("") end
    game.press("Pause")
    local session = game.session()
    expectEqual("XP at a door, " .. name, game.xpHistory(), "5000 Stratholme Anna 600 " .. case[3])
    expectEqual("XP at a door, the new session, " .. name, ("%d/%d/%d %d"):format(session.kills, session.quests,
      session.other, session.startLevel), case[4])
  end
end

-- XP that the game has told nobody about, together with a new level. At the door nothing reads the bar: with other XP
-- beside it, half of a new level looks like a whole one, and a level that ends at just the XP of the door like half of
-- one. Each case: what is gained before, the bar at the door, the event after it, and the XP of both sessions
for name, case in pairs({
  ["the new maximum is there first"] = { 100, { xp = 400, xpMax = 1100 }, { level = 21, xp = 5 }, 100, 705 },
  ["the new level ends at the XP of the door"] = { 10, { xp = 250 }, { level = 21, xp = 250, xpMax = 1100 }, 10, 1040 },
}) do
  local game = startAt(STRATHOLME) -- at 200 of 1,000 XP
  game.gain(case[1])
  game.pass(600)
  game.fire("PLAYER_LEAVING_WORLD")
  game.change("nothing", case[2])
  arriveAt(SCHOLOMANCE, game)
  game.change("PLAYER_XP_UPDATE", case[3])
  game.wait(5)
  expectEqual("XP told by nobody at a door, " .. name, game.sessions(),
    ("Stratholme 600 %d | Scholomance 5 %d"):format(case[4], case[5]))
end

do -- "XP without a name yet", and a name whose XP comes only after the door
  local game = startAt(STRATHOLME)
  game.pass(600)
  game.gain(60)
  game.say("Young Wolf dies, you gain 90 experience.")
  arriveAt(SCHOLOMANCE, game)
  expectEqual("XP without a name yet", game.xpHistory(), "5000 Stratholme Anna 600 60/0/0 20-20")
  game.gain(30)
  game.pass(2)
  game.press("Pause")
  expectEqual("XP whose name came before the door", game.amounts(), " 0 | 0 | 30 | 30")

  game = startAt(STRATHOLME)
  game.pass(600)
  game.gain(60)
  arriveAt(SCHOLOMANCE, game)
  expectEqual("XP without a name", game.xpHistory(), "5000 Stratholme Anna 600 0/0/60 20-20")
  expectEqual("XP without a name, the new session", game.amounts(), " 0 | 0 | 0 | 0")
end

for _, isClosed in ipairs({ false, true }) do -- the highest level reached in the loading screen: nothing is saved
  local game = startAt(STRATHOLME, nil, "login", { level = 59 })
  if isClosed then game.close() end
  game.gain(100)
  game.pass(600)
  game.fire("PLAYER_LEAVING_WORLD")
  game.change("nothing", { level = 60, xp = 0, xpMax = 0 })
  arriveAt(SCHOLOMANCE, game)
  for _ = 1, 3 do game.pass(1) end
  if isClosed then game.type("") end
  expectEqual("the highest level at a door", game.sessions(), " | Stratholme 600 800 paused")
  expectEqual("the highest level at a door, words", game.words(), " | Max Level | Resume disabled")
  expectEqual("the highest level at a door, chat", table.concat(game.chat), "")
end

-- A long random way with XP in fights and in loading screens, new levels, and a bar that is unknown or tells only half
-- at the door. Some doors come in a pause, with a click behind them. The XP of all sessions is what the bar has gained,
-- without that of the pauses.
do
  local seed = 1
  local function random(limit) -- from 1 to limit, and the same on every computer
    seed = seed * 16807 % 2147483647
    return seed % limit + 1
  end
  local places, lates, sessions = {}, { false, "second event", 1, 3 }, 0
  for _, name in ipairs({ "PLAGUELANDS", "STRATHOLME", "SCHOLOMANCE", "MONASTERY", "CORE", "VALLEY" }) do
    table.insert(places, standIns.places[name])
  end
  for round = 1, 20 do
    local game = startAt(STRATHOLME)
    local bar, gained = { level = 20, xp = 200, xpMax = 1000 }, 0
    -- event: "PLAYER_XP_UPDATE", or "nothing" if the client tells nobody
    local function gain(event)
      local amount = random(300)
      gained, bar.xp = gained + amount, bar.xp + amount
      if bar.xp >= bar.xpMax then
        bar.level, bar.xp, bar.xpMax = bar.level + 1, bar.xp - bar.xpMax, bar.xpMax + 100
      end
      game.change(event, bar)
    end
    for _ = 1, 60 do
      local act = random(5)
      if act == 5 then
        game.change("PLAYER_XP_UPDATE", bar)
        game.press("Pause")
        local before, paused = gained, game.sessions()
        gain("PLAYER_XP_UPDATE")
        game.goTo(places[random(#places)], lates[random(#lates)])
        gain("nothing")
        gained = before
        expectEqual("XP added up, the pause", game.sessions(), paused)
        game.press(game.mainWord()) -- "Start" or "Resume"
        assert(#game.xpEntries() - select(2, paused:gsub("[,|]", "")) <= 1, "two XP sessions at one click")
      elseif act == 1 then
        gain("PLAYER_XP_UPDATE")
        if random(2) == 1 then game.say(KILL) end
      elseif act == 2 then
        game.wait(random(50))
      elseif act == 3 then
        gain("nothing")
        game.pass(random(3) - 1)
      else
        local before, known = #game.xpEntries(), random(4)
        if known == 1 then game.change("nothing", { xp = 0, xpMax = 0 }) end
        if known == 2 then
          -- Never the second new level that nobody was told about: between two readings only one counts.
          if bar.xpMax ~= game.session().xpMax then game.change("PLAYER_XP_UPDATE", bar) end
          game.change("nothing", { xpMax = bar.xpMax + 100 })
        end
        game.goTo(places[random(#places)], lates[random(#lates)])
        if known == 2 then -- the level that the maximum has told, never with the XP of the last reading
          local xp = game.session().xp == 7 and 8 or 7
          gained, bar.level, bar.xp, bar.xpMax = gained + bar.xpMax - bar.xp + xp, bar.level + 1, xp, bar.xpMax + 100
        end
        game.change("PLAYER_XP_UPDATE", bar)
        assert(#game.xpEntries() - before <= 1, "two XP sessions at one door")
      end
    end
    game.change("PLAYER_XP_UPDATE", bar)
    game.press("Pause")
    local session, sum = game.session(), 0
    for _, entry in ipairs(game.xpEntries()) do sum = sum + entry.kills + entry.quests + entry.other end
    expectEqual("XP added up, round " .. round, sum + session.kills + session.quests + session.other, gained)
    sessions = sessions + #game.xpEntries()
  end
  assert(sessions > 60, "too little happens: " .. sessions)
end

-- "What the tracker says about it"

local function enterScholomance(xp)
  local game = startAt(STRATHOLME)
  game.gain(xp or 50)
  game.pass(600)
  arriveAt(SCHOLOMANCE, game)
  return game
end

do -- "The first five minutes", a pause, Reset and the next Start
  local game = enterScholomance()
  local size = game.size()
  game.wait(70)
  expectEqual("the last XP session was saved", game.words(), LAST_SAVED .. " |  | Pause | light")
  game.press("Pause")
  game.wait(900)
  expectEqual("the last XP session was saved, paused", game.words(), LAST_SAVED .. " | Paused | Resume")
  game.press("Resume")
  game.wait(229)
  expectEqual("the last XP session was saved, 299 seconds", game.words(), LAST_SAVED .. " |  | Pause | light")
  game.wait(1)
  expectEqual("the last XP session was saved, five minutes", game.words(), " |  | Pause | light")
  expectEqual("the size with the sentence and without", game.size(), size)

  game = enterScholomance()
  game.gain(50)
  game.wait(180)
  game.press("Reset")
  expectResting("Reset of XP within the five minutes", game, savedWith("1,000"), 0, "0 | 0 | 50 | 50")
  game.press("Start")
  expectEqual("the Start after it", game.words(), FIRST_MINUTE .. " |  | Pause | light")

  game = enterScholomance()
  local saved = game.leave()
  saved.zone, saved.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
  game = newGame(saved, "reload", { xp = 250 })
  expectEqual("a reload within the five minutes", game.words(), FIRST_MINUTE .. " |  | Pause | light")
end

do -- the small form, and at the highest level nothing
  local game = enterScholomance()
  game.clickArrow("Minimize")
  game.pointAt("window")
  local function expectNotes(name, notes)
    game.updateTooltip()
    expectEqual(name, game.tooltip():match("Other: 0 %(gold%)(.*)$"), notes)
  end
  expectNotes("small XP tracker at the door", "\n\n" .. LAST_SAVED .. " (white)\n" .. FIRST_MINUTE .. " (white)")
  game.wait(70)
  expectNotes("small XP tracker after a minute", "\n\n" .. LAST_SAVED .. " (white)")
  game.wait(230)
  expectNotes("small XP tracker after five minutes", "")

  game = startAt(STRATHOLME, nil, "login", { level = 59 })
  game.gain(50)
  game.pass(600)
  arriveAt(SCHOLOMANCE, game)
  game.wait(10)
  game.reachLevel(0, 0)
  expectEqual("the highest level after a door", game.told() .. game.words(), "Max Level |  | Resume disabled | no bar")
end

do -- "Under 1 XP per hour", and nothing at all
  for xp, case in pairs({ [0] = { 1, NOTHING_TO_SAVE }, [2] = { 2.5, LITTLE_TO_SAVE } }) do
    for _, scale in ipairs({ 1, 2 }) do
      local game = startAt(STRATHOLME)
      game.setScale(scale)
      game.gain(xp)
      game.pass(case[1] * 3600)
      local size, note = game.size(), case[2]
      game.goTo(SCHOLOMANCE)
      expectEqual(xp .. " XP, sessions", game.sessions(), " | Scholomance 3 0")
      expectEqual(xp .. " XP, words", game.words(), note .. " |  | Pause | light")
      expectEqual(xp .. " XP, chat", #game.chat, 0)
      expectEqual(xp .. " XP, size", game.size(), size)
      game.clickArrow("Minimize")
      game.pointAt("window")
      expectEqual(xp .. " XP, small", game.tooltip():match("Other: 0 %(gold%)(.*)$"),
        "\n\n" .. note .. " (white)\n" .. FIRST_MINUTE .. " (white)")
      game.pointAt()
      game.clickArrow("Maximize")
      game.wait(296)
      expectEqual(xp .. " XP, 299 seconds", game.words(), note .. " |  | Pause | light")
      game.wait(1)
      expectEqual(xp .. " XP, five minutes", game.words(), " |  | Pause | light")
      game.press("Reset")
      game.press("Start")
      expectEqual(xp .. " XP, Start after Reset", game.words(), FIRST_MINUTE .. " |  | Pause | light")
    end
  end
end

-- "Paused in another dungeon", in both forms. The click is that on the button of the form.

local START_SAVES = "Start saves this session first."

local function clickButton(game, form, word)
  expectEqual("the word on the button", game.mainWord(), word)
  if form == "small" then game.clickPlay() else game.press(word) end
end
-- A session from Stratholme that is paused. ...: as for startAt
local function pauseInStratholme(form, xp, seconds, ...)
  local game = startAt(STRATHOLME, ...)
  if form == "small" then game.clickArrow("Minimize") end
  if xp > 0 then game.gain(xp) end
  game.pass(seconds)
  clickButton(game, form, "Pause")
  return game
end
-- What the window says of a paused session. word: on the large button. note: "" for none
local function expectPaused(name, game, form, word, note)
  name = name .. ", window " .. form
  expectEqual(name .. ", words", game.words(), note .. " | Paused | " .. word)
  if form == "large" then return end
  game.pointAt("play")
  expectEqual(name .. ", play button", game.tooltip():match("4 %-4 (.*)$"), note == START_SAVES and note or word)
  game.pointAt("window")
  expectEqual(name .. ", tooltip", game.tooltip():match("Other: %d+ %(gold%)(.*)$"),
    note == "" and "" or "\n\n" .. note .. " (white)")
  game.pointAt()
end

for _, form in ipairs({ "large", "small" }) do
  for _, late in ipairs({ false, "second event", 1, 3 }) do -- "Paused on the way to another dungeon"
    for _, isClosed in ipairs({ false, true }) do
      local at = (", window %s, place told late: %s, closed: %s"):format(form, tostring(late), tostring(isClosed))
      local game = pauseInStratholme(form, 100, 1800)
      expectPaused("XP paused in Stratholme" .. at, game, form, "Resume", "")
      if isClosed then game.close() end
      local size, sounds = game.size(), #game.sounds
      game.goTo(SCHOLOMANCE, late)
      game.gain(70)
      game.wait(600)
      if isClosed then game.type("") end
      expectPaused("XP paused in Scholomance" .. at, game, form, "Start", START_SAVES)
      expectEqual("XP of a pause in another dungeon" .. at, game.sessions(), " | Stratholme 1800 100 paused")
      expectEqual("XP of a pause, size" .. at, game.size(), size)
      expectEqual("XP of a pause, sounds" .. at, #game.sounds, sounds + (isClosed and 1 or 0))
      expectEqual("XP of a pause, chat" .. at, #game.chat, 0)

      sounds = #game.sounds
      clickButton(game, form, "Start")
      expectEqual("XP, a click there" .. at, game.sessions(), "Stratholme 1800 100 | Scholomance 0 0")
      expectEqual("XP, a click there, sounds" .. at, table.concat(game.sounds, " ", sounds + 1), "on")
      expectChat("XP, a click there" .. at, game, IN_SCHOLOMANCE)
      expectEqual("XP, a click there, words" .. at, game.words(), LAST_SAVED .. " |  | Pause | light")
      expectEqual("XP, a click there, size" .. at, game.size(), size)
      expectEqual("XP, a click there, motion" .. at, game.motion(), "")
      game.gain(40)
      game.wait(10)
      expectEqual("XP after the click" .. at, game.sessions(), "Stratholme 1800 100 | Scholomance 10 40")
      expectEqual("XP after the click, lines in the chat" .. at, #game.chat, 1)
    end
  end

  -- "XP during the pause"
  local game = pauseInStratholme(form, 100, 1800, nil, "login", { level = 57 })
  game.gain(50)
  game.goTo(SCHOLOMANCE)
  game.reachLevel(30, 2000)
  expectPaused("a new level in the pause", game, form, "Start", START_SAVES)
  clickButton(game, form, "Start")
  expectEqual("a new level in the pause, the old session", game.xpHistory(), "5000 Stratholme Anna 1800 0/0/100 57-57")
  expectEqual("a new level in the pause, the new one", ("%d %d %d of %d"):format(game.session().startLevel,
    game.session().level, game.session().xp, game.session().xpMax), "58 58 30 of 2000")
  game.gain(20)
  game.wait(5) -- until it has no name for good
  expectEqual("a new level in the pause, sessions", game.sessions(), "Stratholme 1800 100 | Scholomance 5 20")

  -- The click does nothing while the game does not know the XP.
  game = pauseInStratholme(form, 100, 1800)
  game.goTo(SCHOLOMANCE)
  game.change("nothing", { xp = 0, xpMax = 0 })
  local sounds = #game.sounds
  clickButton(game, form, "Start")
  expectPaused("XP that is not known at the click", game, form, "Start", START_SAVES)
  expectEqual("XP that is not known at the click, sessions", game.sessions(), " | Stratholme 1800 100 paused")
  expectEqual("XP that is not known at the click, sounds", #game.sounds, sounds)
  game.change("PLAYER_XP_UPDATE", { xp = 350, xpMax = 1000 })
  clickButton(game, form, "Start")
  game.gain(10)
  game.wait(5)
  expectEqual("XP that is known at the next click", game.sessions(), "Stratholme 1800 100 | Scholomance 5 10")

  -- The click goes by the place at that moment and not by the word, which the last loading screen has left.
  game = pauseInStratholme(form, 100, 1800)
  game.zone, game.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
  clickButton(game, form, "Resume")
  expectEqual("XP, Resume where a new session begins", game.sessions(), "Stratholme 1800 100 | Scholomance 0 0")
  game = pauseInStratholme(form, 100, 1800)
  game.goTo(SCHOLOMANCE)
  game.zone, game.instance = STRATHOLME[1], { STRATHOLME[2], STRATHOLME[3] }
  game.gain(70)
  clickButton(game, form, "Start")
  game.gain(5)
  game.wait(5)
  expectEqual("XP, Start where the session goes on", game.sessions(), " | Stratholme 1805 105")
  expectEqual("XP, Start where the session goes on, chat", #game.chat, 0)

  -- "Out again without a click"
  game = pauseInStratholme(form, 100, 1800)
  for _, place in ipairs({ standIns.places.PLAGUELANDS, STRATHOLME }) do
    game.goTo(SCHOLOMANCE)
    expectPaused("XP in Scholomance", game, form, "Start", START_SAVES)
    game.goTo(place)
    expectPaused("XP out again", game, form, "Resume", "")
  end
  clickButton(game, form, "Resume")
  expectEqual("XP out again, sessions", game.sessions(), " | Stratholme 1800 100")

  -- "Login in another dungeon", also if a damaged file has lost its last dungeon, but not its places
  game = pauseInStratholme(form, 100, 1800)
  clickButton(game, form, "Resume")
  local saved = game.leave()
  saved.zone, saved.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
  for _, isLost in ipairs({ false, true }) do
    if isLost then saved.character.session.dungeon = nil end
    game = newGame(saved, "login", { xp = 300 })
    expectPaused("XP after a login in another dungeon", game, form, "Start", START_SAVES)
    clickButton(game, form, "Start")
    expectEqual("XP after a login in another dungeon, sessions", game.sessions(),
      "Stratholme 1800 100 | Scholomance 0 0")
  end

  -- "Paused with less than a minute", and with nothing or too little to save
  game = pauseInStratholme(form, 100, 40)
  game.goTo(SCHOLOMANCE)
  expectPaused("XP under a minute", game, form, "Resume", FIRST_MINUTE)
  clickButton(game, form, "Resume")
  expectEqual("XP under a minute, sessions", game.sessions(), " | Stratholme 40 100")
  expectEqual("XP under a minute, the last dungeon", game.session().dungeon.name, "Scholomance")
  for xp, seconds in pairs({ [0] = 600, [2] = 2.5 * 3600 }) do
    game = pauseInStratholme(form, xp, seconds)
    game.goTo(SCHOLOMANCE)
    expectPaused(xp .. " XP", game, form, "Start", "")
    clickButton(game, form, "Start")
    expectEqual(xp .. " XP, sessions", game.sessions(), " | Scholomance 0 0")
    expectEqual(xp .. " XP, words", game.words(),
      (xp == 0 and NOTHING_TO_SAVE or LITTLE_TO_SAVE) .. " |  | Pause | light")
    game.wait(5)
    expectEqual(xp .. " XP, lines in the chat", #game.chat, 0)
  end

  -- "Paused in a third dungeon"
  game = pauseInStratholme(form, 100, 1800)
  game.goTo(SCHOLOMANCE)
  expectPaused("XP in the second dungeon", game, form, "Start", START_SAVES)
  clickButton(game, form, "Start")
  game.wait(120)
  clickButton(game, form, "Pause")
  game.goTo(standIns.places.CORE)
  expectPaused("XP in a third dungeon, nothing to save", game, form, "Start", LAST_SAVED)
  game.goTo(SCHOLOMANCE)
  clickButton(game, form, "Resume")
  game.gain(10)
  clickButton(game, form, "Pause")
  expectPaused("XP before a third dungeon", game, form, "Resume", LAST_SAVED)
  game.goTo(standIns.places.CORE)
  expectPaused("XP in a third dungeon", game, form, "Start", START_SAVES)

  -- "Highest level": the session has stopped by itself, or the level is reached in a pause while the player points at
  -- the button that said "Start".
  for _, isPaused in ipairs({ false, true }) do
    game = startAt(STRATHOLME, nil, "login", { level = 59 })
    if form == "small" then game.clickArrow("Minimize") end
    game.gain(100)
    game.pass(1800)
    if isPaused then
      clickButton(game, form, "Pause")
      game.goTo(SCHOLOMANCE)
      expectPaused("before the highest level", game, form, "Start", START_SAVES)
      if form == "small" then game.pointAt("play") end
    end
    game.reachLevel(0, 0)
    for _ = 1, 2 do
      expectEqual("the highest level in another dungeon", game.words(), " | Max Level | Resume disabled")
      if form == "small" then
        game.updateTooltip()
        expectEqual("the highest level, play button", game.tooltip(), "")
        game.pointAt("window")
        expectEqual("the highest level, tooltip", game.tooltip():match("Other: %d+ %(gold%)(.*)$"), "")
        game.pointAt("play")
      end
      game.goTo(SCHOLOMANCE)
    end
    expectEqual("the highest level in another dungeon, sessions", game.sessions(),
      isPaused and " | Stratholme 1800 100 paused" or " | Stratholme 1800 800 paused")
    expectEqual("the highest level in another dungeon, chat", #game.chat, 0)
  end
end

do -- The line in the chat after a click right behind the door
  local game = pauseInStratholme("large", 100, 600)
  game.fire("PLAYER_LEAVING_WORLD")
  arriveAt(SCHOLOMANCE, game)
  game.pass(1)
  game.press("Start")
  expectChat("a click a second after the door", game, IN_SCHOLOMANCE)
  game.wait(5)
  expectEqual("a click a second after the door, lines in the chat", #game.chat, 1)
end

-- A history that cannot take another entry: that in it has lost its start since the login, which mends a damaged file
local function newBrokenHistory()
  return { account = { history = { {
    startedAt = 5, zone = "Duskwood", character = "Anna", seconds = 60, kills = 100, quests = 0, other = 0, level = 20,
  } } } }
end
local function breakHistory(game) game.xpEntries()[1].startedAt = nil end

do -- If saving fails at the click, the session stays paused, and the next click tries again.
  local game = pauseInStratholme("large", 100, 600, newBrokenHistory())
  breakHistory(game)
  game.goTo(SCHOLOMANCE)
  expectEqual("a click with a damaged history works", pcall(game.press, "Start"), false)
  game.gain(50)
  expectPaused("XP after a failed click", game, "large", "Start", START_SAVES)
  game.xpEntries()[1].startedAt = 5
  game.press("Start")
  expectEqual("the second click saves the XP session", game.sessions(),
    "Duskwood 60 100, Stratholme 600 100 | Scholomance 0 0")
end

-- If saving fails at a door, the session goes on and counts, and the next look at the place tries again.
do
  local game = startAt(STRATHOLME, newBrokenHistory())
  breakHistory(game)
  game.gain(100)
  game.pass(600)
  game.zone, game.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
  expectEqual("a door with a damaged history works", pcall(game.fire, "ZONE_CHANGED_NEW_AREA"), false)
  game.gain(50)
  game.xpEntries()[1].startedAt = 5
  game.pass(1)
  expectEqual("the next look saves the XP session", game.sessions(),
    "Duskwood 60 100, Stratholme 601 150 | Scholomance 0 0")
end

-- "The line in the chat". Each case: the XP that is earned, for how many seconds, the sessions after the door, and how
-- many lines come
for name, case in pairs({
  ["Saved at a door"] = { 100, 1200, "Stratholme 1205 100 | Scholomance 3 0", 1 },
  ["Nothing was saved"] = { 0, 1200, " | Scholomance 3 0", 0 },
  ["Less than a minute"] = { 100, 30, " | Stratholme 38 100", 0 },
}) do
  for _, isOpen in ipairs({ true, false }) do
    local game = startAt(STRATHOLME)
    if case[1] > 0 then game.gain(case[1]) end
    game.pass(case[2])
    if not isOpen then game.close() end
    game.fire("PLAYER_LEAVING_WORLD")
    game.pass(5)
    arriveAt(SCHOLOMANCE, game)
    game.pass(1)
    game.pass(1.9)
    expectChat(name .. ", before three seconds", game, "")
    game.pass(0.1)
    expectChat(name, game, case[4] == 1 and IN_SCHOLOMANCE or "")
    expectEqual(name .. ", XP", game.sessions(), case[3])
    game.wait(20)
    expectEqual(name .. ", lines in the chat", #game.chat, case[4])
  end
end

do -- "Reload right after the door"
  local game = enterScholomance()
  game.pass(2)
  local saved = game.leave()
  saved.zone, saved.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
  game = newGame(saved, "reload", { xp = 250 })
  game.wait(10)
  expectChat("a reload right after the door", game, "")
  expectEqual("a reload right after the door, sessions", game.sessions(), "Stratholme 600 50 | Scholomance 12 0")
end

do -- Each line waits three seconds, whatever else is to come, and after a click it is there at once.
  local game = newGame()
  game.pass(10)
  game.tellSplit("Scholomance")
  game.pass(2)
  game.tellSplit("Molten Core")
  expectChat("two seconds apart, before three seconds", game, "")
  game.pass(1)
  expectChat("two seconds apart", game, IN_SCHOLOMANCE)
  game.pass(2)
  expectChat("two seconds apart, the second one", game, IN_SCHOLOMANCE .. "\n" .. SAVED_LINE:format("Molten Core"))
  game.wait(10)
  expectEqual("two seconds apart, lines", #game.chat, 2)

  game.tellSplit("100% Stratholme", true)
  expectEqual("at once", game.chat[3], SAVED_LINE:format("100% Stratholme"))
  game.wait(10)
  expectEqual("at once, lines", #game.chat, 3)
end

-- "Two doors within three seconds": the new session has less than a minute at the second one, so that saves nothing.
do
  local game = startAt(STRATHOLME)
  game.gain(100)
  game.pass(600)
  arriveAt(SCHOLOMANCE, game)
  game.pass(2)
  arriveAt(standIns.places.CORE, game)
  game.pass(1)
  expectChat("two doors within three seconds", game, IN_SCHOLOMANCE)
  game.wait(10)
  expectEqual("two doors within three seconds, lines", #game.chat, 1)
end

do -- One door, and the session is saved two seconds after it, because the history could not take the entry before
  local game = startAt(STRATHOLME, newBrokenHistory())
  breakHistory(game)
  game.gain(100)
  game.pass(600)
  game.zone, game.instance = SCHOLOMANCE[1], { SCHOLOMANCE[2], SCHOLOMANCE[3] }
  expectEqual("the first event", pcall(game.fire, "PLAYER_ENTERING_WORLD", false, false), false)
  expectEqual("a second later", pcall(game.pass, 1), false)
  expectEqual("the second event", pcall(game.fire, "ZONE_CHANGED_NEW_AREA"), false)
  game.xpEntries()[1].startedAt = 5
  game.pass(1)
  expectEqual("one door, XP two seconds later", game.sessions(),
    "Duskwood 60 100, Stratholme 602 100 | Scholomance 0 0")
  game.pass(2.9)
  expectChat("one door, two seconds apart, before three seconds", game, "")
  game.pass(0.1)
  expectChat("one door, two seconds apart", game, IN_SCHOLOMANCE)
  game.wait(10)
  expectEqual("one door, two seconds apart, lines", #game.chat, 1)
end

-- A damaged file has lost the places of a session: everything that says where it was, or only the list, also because
-- one place in it is of no use. It goes on without them, and the next one notes its own.
local function withZones(...)
  return { { startedAt = 4000, zone = "The Barrens", startLevel = 19, zones = { ... }, inZone = 1 },
    "4000 The Barrens Anna 7200 4000/1500/600 19-20" }
end
for name, case in pairs({
  ["all lost"] = { {}, "5000 nil Anna 7200 4000/1500/600 nil-20" },
  ["only the list lost"] = { { startedAt = 4000, zone = "The Barrens", startLevel = 19 },
    "4000 The Barrens Anna 7200 4000/1500/600 19-20" },
  ["a place without its name"] = withZones({ seconds = 3600 }),
  ["a place without its time"] = withZones({ name = "The Barrens" }),
  ["a time that is a text"] = withZones({ name = "The Barrens", seconds = "3600" }),
  ["another place without its time"] = withZones({ name = "The Barrens", seconds = 1800 }, { name = "Durotar" }),
  ["a place that is a text"] = withZones("The Barrens"),
  ["the list is a text"] = { { startedAt = 4000, zone = "The Barrens", startLevel = 19, zones = "text", inZone = 1 },
    "4000 The Barrens Anna 7200 4000/1500/600 19-20" },
  ["start and first place are of no use"] = { { startedAt = "4000", zone = {}, startLevel = 19 },
    "5000 nil Anna 7200 4000/1500/600 19-20" },
}) do
  for _, arrival in ipairs({ "login", "reload" }) do
    local at = (", %s, after a %s"):format(name, arrival)
    local session = newSession(case[1])
    session.runningSince = arrival == "reload" and 7 or nil
    local game = newGame({
      character = { session = session }, zone = "The Barrens", instance = { "Wailing Caverns", "party" },
    }, arrival, { xp = 500 })
    expectEqual("without its places" .. at, game.values(),
      "6,000 | 01:00:00 | 5 Min | 0 | 4,000 | 1,500 | 500 | 6,000")
    if arrival == "login" then game.press("Resume") end
    game.gain(100)
    game.pass(1800)
    game.travel(10, "The Barrens")
    game.travel(10, "The Barrens", "Wailing Caverns", "party")
    game.pass(1780)
    game.press("Reset")
    expectEqual("without its places, XP history" .. at, game.xpHistory(), case[2])
    expectEqual("without its places, zones" .. at, game.savedZones(), "none")

    game.serverTime = 6000
    game.press("Start")
    game.gain(50)
    game.pass(100)
    game.press("Reset")
    expectEqual("the session after it, XP history" .. at, game.xpHistory(),
      "6000 Wailing Caverns Anna 100 0/0/50 20-20, " .. case[2])
    expectEqual("the session after it, zones" .. at, game.savedZones(), "Wailing Caverns party 100")
  end
end

do -- when it listens to changes of the zone
  local BOTH = "PLAYER_LEAVING_WORLD ZONE_CHANGED_NEW_AREA"
  local game = open()
  expectEqual("zone events without a session", game.zoneEvents(), "")
  game.press("Start")
  expectEqual("zone events while running", game.zoneEvents(), BOTH)
  game.close()
  expectEqual("zone events while running, window closed", game.zoneEvents(), BOTH)
  game.type("")
  game.press("Pause")
  expectEqual("zone events while paused", game.zoneEvents(), "")
  game.travel(5, "Orgrimmar")
  expectEqual("zones after a loading screen while paused", standIns.listZones(game.session().zones), "Duskwood 0")
  game.press("Resume")
  expectEqual("zone events after Resume", game.zoneEvents(), BOTH)

  -- They never lead to a reading of the XP bar: it has moved here, and no event about it has come yet.
  game.change("nothing", { xp = 300 })
  game.walk("Ashenvale")
  game.travel(5, "The Barrens")
  expectEqual("the last reading after zone events", game.session().xp, 200)
  game.gain(0)
  expectEqual("the last reading after an event about XP", game.session().xp, 300)

  local saved = game.leave()
  expectEqual("zone events after a reload", newGame(saved, "reload").zoneEvents(), BOTH)
  expectEqual("zone events after a login", newGame(saved, "login").zoneEvents(), "")
  game.press("Reset")
  expectEqual("zone events after Reset", game.zoneEvents(), "")
end

-- A session of which a damaged file has left only what the counting needs
for _, arrival in ipairs({ "login", "reload" }) do
  local at = ", after a " .. arrival
  local game = newGame({ character = { session = newSession({ runningSince = 7 }) } }, arrival, { xp = 500 })
  expect("with nothing but its amounts" .. at, game, "6,000 | 01:00:00 | 5 Min | 0 | 4,000 | 1,500 | 500 | 6,000",
    arrival == "login" and " | Paused | Resume" or " |  | Pause | light")
  if arrival == "login" then game.press("Resume") end
  game.gain(60)
  game.wait(30)
  game.press("Reset")
  expectResting("with nothing but its amounts, reset" .. at, game, savedWith("6,000"), 0,
    "4,000 | 1,500 | 560 | 6,060")
  expectEqual("with nothing but its amounts, XP history" .. at, game.xpHistory(),
    "5000 nil Anna 3630 4000/1500/560 nil-20")
end

-- A pause in which the character gains levels
for name, case in pairs({
  ["never resumed"] = { function() end, 60, "20-20" },
  ["resumed, no XP after it"] = { function(game)
    game.press("Resume")
    game.pass(10)
  end, 70, "20-23" },
  ["resumed and paused again"] = { function(game)
    game.press("Resume")
    game.press("Pause")
    game.reachLevel(10, 5000)
  end, 60, "20-23" },
}) do
  local game = start()
  game.gain(100)
  game.pass(60)
  game.press("Pause")
  for level = 1, 3 do game.reachLevel(level, 1000 + level * 1000) end
  case[1](game)
  game.press("Reset")
  expectEqual("levels gained in a pause, " .. name, game.xpHistory(),
    ("5000 Duskwood Anna %d 0/0/100 %s"):format(case[2], case[3]))
end

do -- "At the highest level"
  local game = start(nil, "login", { level = 59 })
  game.wait(60)
  game.reachLevel(0, 2000)
  game.press("Reset")
  expectRestingAtHighest("reset at the highest level", game, savedWith("48,000"), "0 | 0 | 800 | 800")
  expectEqual("reset at the highest level, XP history", game.xpHistory(), "5000 Duskwood Anna 60 0/0/800 59-60")
  game.close()
  game.type("")
  expectRestingAtHighest("reset at the highest level, opened again", game, savedWith("48,000"), "0 | 0 | 800 | 800")
  game = newGame(game.leave(), "reload", { level = 60, xp = 0, xpMax = 0 })
  expectRestingAtHighest("reset at the highest level, after a reload", game, MAX_LEVEL)
end

do -- "Two characters". The one who started first resets last.
  local game = open()
  game.serverTime = 3000
  game.press("Start")
  game.gain(100)
  game.pass(60)
  local first = game.leave()
  game = open({ account = first.account }, "login", { level = 52 })
  game.player = "Berta"
  game.press("Start")
  game.gain(200)
  game.pass(120)
  game.press("Reset")
  local second = game.leave()
  expectEqual("two characters, the second one", game.xpHistory(), "5000 Duskwood Berta 120 0/0/200 52-52")
  game = newGame({ account = second.account, character = first.character }, "login", { xp = 300 })
  game.press("Reset")
  local expected = "5000 Duskwood Berta 120 0/0/200 52-52, 3000 Duskwood Anna 60 0/0/100 20-20"
  expectEqual("two characters, the first one", game.xpHistory(), expected)
  expectEqual("two characters, the second one again",
    newGame({ account = game.leave().account, character = second.character }).xpHistory(), expected)
end

-- The history is the same after a login.
for _, arrival in ipairs({ "login", "reload" }) do
  local account = { history = {
    { startedAt = 4000, zone = "Westfall", character = "Anna", seconds = 90.5, kills = 5, quests = 6, other = 7,
      startLevel = 19, level = 20 },
    { startedAt = 3000, character = "Berta", seconds = 60, kills = 5, quests = 0, other = 0, level = 52 },
  } }
  local game = newGame({ account = account }, arrival)
  expectSameTable("saved XP sessions after a " .. arrival, account, game.leave().account)
end

-- What a damaged file makes of the history: only what is damaged is gone after a login, the window shows the rest, and
-- Reset saves as ever. Each case: what was saved, and what is left of it.
do
  local function newEntry(startedAt, fields)
    local entry = { startedAt = startedAt, zone = "Westfall", character = "Berta", seconds = 90.5, kills = 5,
      quests = 6, other = 7, startLevel = 19, level = 20 }
    for name, value in pairs(fields or {}) do entry[name] = value end
    return entry
  end
  local NEW, BOTH = "5000 nil Anna 3600 4000/1500/500 nil-20",
    "4000 Westfall Berta 90.5 5/6/7 19-20, 3000 Westfall Berta 90.5 5/6/7 19-20"
  for name, case in pairs({
    ["a text"] = { "text", "" }, ["a number"] = { 5, "" }, ["true"] = { true, "" }, ["empty"] = { {}, "" },
    ["whole"] = { { newEntry(4000), newEntry(3000) }, BOTH },
    ["entries that are none"] = { { 5, newEntry(4000), "text", true, {}, newEntry(3000) }, BOTH },
    ["a hole"] = { { [2] = newEntry(4000), [5] = newEntry(3000) }, BOTH },
    ["an entry without its start"] = { { newEntry(), newEntry(4000), newEntry(), newEntry(3000), newEntry() }, BOTH },
    ["a start that is a text"] = { { newEntry(4000), newEntry("3500"), newEntry(3000) }, BOTH },
    ["an entry without its time"] = { { newEntry(4000), newEntry(3500, { seconds = "90" }), newEntry(3000) }, BOTH },
    ["an entry without its kills"] = { { newEntry(4000), newEntry(3500, { kills = "5" }), newEntry(3000) }, BOTH },
    ["an entry without its level"] = { { newEntry(4000), newEntry(3500, { level = {} }), newEntry(3000) }, BOTH },
    ["places that are of no use"] = { { newEntry(4000, { zones = { { name = "Westfall" } } }),
      newEntry(3000, { zones = "text" }) }, BOTH },
    ["a first level that is a text"] = { { newEntry(4000, { startLevel = "text" }), newEntry(3000) },
      (BOTH:gsub("19", "text", 1)) },
  }) do
    for _, arrival in ipairs({ "login", "reload" }) do
      local at = (", %s, after a %s"):format(name, arrival)
      local game = newGame({ character = { session = newSession() }, account = { history = case[1] } },
        arrival, { xp = 500 })
      expectEqual("a damaged history" .. at, game.xpHistory(), case[2])
      for _, entry in ipairs(game.xpEntries()) do expectEqual("its places" .. at, entry.zones, nil) end
      game.press("History")
      expectEqual("the window with a damaged history is open" .. at, game.GoblinHubXPHistory:IsVisible(), true)
      game.press("Reset")
      expectResting("Reset with a damaged history" .. at, game, savedWith("6,000"), 0, AN_HOUR)
      local all = case[2] == "" and NEW or NEW .. ", " .. case[2]
      expectEqual("a damaged history after Reset" .. at, game.xpHistory(), all)
      expectEqual("a damaged history after the next login" .. at, newGame(game.leave()).xpHistory(), all)
    end
  end
end

-- The player deletes all sessions of the history at once. That changes nothing else: not the session, not its note, not
-- a setting and not a place. Only what Reset has just saved goes from the tracker too. Cases: what the player does
-- before, from a login with an hour in Duskwood.
do
  local OLD = { startedAt = 4000, zone = "Westfall", character = "Berta", seconds = 900, kills = 5, quests = 6,
    other = 7, startLevel = 19, level = 20 }
  local function lookAtLarge(game)
    return table.concat({ game.values(), game.words(), game.bar(), game.size(), game.corner() }, "\n")
  end
  -- What every form has, and how much was heard and written into the chat
  local function look(game, form)
    return table.concat({ form == "small" and game.small() or "", game.size(), game.corner(),
      tostring(game.hasPauseSign()), standIns.describe(game.places()) }, "\n"), #game.sounds .. " " .. #game.chat
  end
  for name, play in pairs({
    running = function(game) game.press("Resume") end,
    paused = function() end,
    saved = function(game) game.press("Reset") end,
    ["not saved"] = function(game)
      game.press("Reset")
      game.press("Start")
      game.pass(30)
      game.press("Reset")
    end,
    ["at the door of a dungeon"] = function(game)
      game.press("Resume")
      arriveAt(SCHOLOMANCE, game)
    end,
  }) do
    for _, form in ipairs({ "large", "small", "closed" }) do
      local at = (", XP, %s, window %s"):format(name, form)
      local saved = { character = { session = newSession({ zones = { { name = "Duskwood", seconds = 3600 } } }) },
        account = { history = { copy(OLD), copy(OLD) }, textSize = "large", minimapButton = false,
          minimapAngle = 100 } }
      local game = newGame(saved, "login", { xp = 500 })
      play(game)
      if name == "at the door of a dungeon" then
        expectEqual("the note before" .. at, game.words():match("^[^|]+"), LAST_SAVED .. " ")
      end
      game.press("History")
      game.drag(600, 500, game.GoblinHubXPHistory)
      local large = lookAtLarge(game)
      if form == "small" then game.clickArrow("Minimize") elseif form == "closed" then game.close() end

      local others, before, heard = game.saved(), look(game, form)
      game.askToClear()
      expectEqual("nothing goes before the answer" .. at, game.xpEntries()[#game.xpEntries()].startedAt, 4000)
      game.clearBox.press("Delete")
      expectEqual("the history" .. at, game.xpHistory(), "")
      expectEqual("what else is saved" .. at, game.saved(), others)
      local after, heardAfter = look(game, form)
      expectEqual("sounds and lines in the chat" .. at, heardAfter, heard)
      if name ~= "saved" then
        expectEqual("the tracker" .. at, after, before)
      elseif form == "small" then
        expectEqual("the small one" .. at, game.told(), NO_SESSION)
      end
      if form == "closed" then game.type("") elseif form == "small" then game.clickArrow("Maximize") end
      if name == "saved" then
        expectResting("the tracker lets go of it" .. at, game, NO_SESSION)
      else
        expectEqual("the large one" .. at, lookAtLarge(game), large)
      end

      -- What runs goes on, and is saved as always. With nothing running the next session is.
      if not game.session() then game.press("Start") end
      if name == "paused" then game.press("Resume") end
      game.pass(90)
      game.gain(30)
      game.press("Reset")
      local entry = game.xpEntries()[1]
      expectEqual("how many are saved after that" .. at, #game.xpEntries(), 1)
      expectEqual("its amount" .. at, entry.kills + entry.quests + entry.other,
        (name == "running" or name == "paused") and 6030 or 30)
      game.clear()

      -- Nothing comes back, neither for this character nor for another one.
      saved = game.leave()
      expectEqual("after the next login" .. at, newGame(copy(saved)).xpHistory(), "")
      expectEqual("another character" .. at, newGame({ account = copy(saved.account) }).xpHistory(), "")
    end
  end
end

do -- The same with a damaged file: the question counts what the window shows, and nothing of the rest keeps it.
  local function newEntry(startedAt, fields)
    local entry = { startedAt = startedAt, zone = "Westfall", character = "Berta", seconds = 900, kills = 5,
      quests = 6, other = 7, startLevel = 19, level = 20 }
    for name, value in pairs(fields or {}) do entry[name] = value end
    return entry
  end
  local saved = { account = { history = {
    newEntry(4000), newEntry(), [4] = newEntry(3500, { kills = math.huge }), [6] = newEntry(3000),
    [9] = newEntry(2000, { zones = 5 }), [2.5] = newEntry(1000), odd = newEntry(900),
  } }, character = { session = newSession() } }
  local game = newGame(saved, "login", { xp = 500 })
  game.press("History")
  game.askToClear()
  expectEqual("the question with a damaged file", game.clearBox.text:match("^[^\n]+"),
    ("Delete all %d sessions in your XP history?"):format(select(2, game.xpHistory():gsub("Westfall", ""))))
  game.clearBox.press("Delete")
  expectEqual("a damaged file, cleared", game.xpHistory(), "")
  saved = game.leave()
  for _ = 1, 2 do
    game = newGame(saved)
    expectEqual("a damaged file, cleared, after another login", game.xpHistory(), "")
    saved = game.leave()
  end
end

-- If saving fails, here because the history is damaged while the addon runs, the session is not lost.
do
  local game = newGame({ character = { session = newSession() } }, "login", { xp = 500 })
  table.insert(game.xpEntries(), {})
  expectEqual("Reset with a damaged history works", pcall(game.press, "Reset"), false)
  expectEqual("words after a failed Reset", game.words(), " | Paused | Resume")
  game.close()
  game.type("") -- draws it anew
  expect("after a failed Reset, drawn anew", game, "6,000 | 01:00:00 | 5 Min | 0 | 4,000 | 1,500 | 500 | 6,000",
    " | Paused | Resume")
  expectEqual("saved session after a failed Reset", game.leave().character.session.kills, 4000)
end

-- What Reset tells: seconds, the words, and the XP of the session. At 100% and 200%.

for name, case in pairs({
  ["saved"] = { 30 * 60, savedWith("200"), 100 }, ["just long enough"] = { 60, savedWith("18,000"), 300 },
  ["too short"] = { 59, TOO_SHORT, 300 }, ["too short and nothing counted"] = { 10, TOO_SHORT, 0 },
  ["no XP"] = { 20 * 60, NOTHING_COUNTED, 0 }, ["less than 1 XP per hour"] = { 2.5 * 3600, TOO_LITTLE, 2 },
}) do
  for scale, size in ipairs({ SIZE, SIZE_AT_200 }) do
    local at = (": %s, Text Size %d"):format(name, scale)
    local game = open()
    game.setScale(scale)
    local layout = game.layout()
    game.press("Start")
    game.gain(case[3])
    game.pass(case[1])
    game.press("Reset")
    local isSaved = case[2]:find("^Session saved") ~= nil
    expectEqual("Reset tells, motion" .. at, game.motion(), "the words come")
    expectResting("Reset tells" .. at, game, case[2], 0,
      isSaved and ("0 | 0 | %d | %d"):format(case[3], case[3]) or nil)
    expectEqual("Reset tells, whether it is in the history" .. at, game.xpHistory() ~= "", isSaved)
    expectEqual("Reset tells, size" .. at, game.size(), size)
    expectEqual("Reset tells, places" .. at, game.layout(), layout)
    -- The same in both forms, at once and without motion. Only the click on Reset lets the words come softly.
    for _, word in ipairs({ "Minimize", "Maximize" }) do
      game.clickArrow(word)
      expectEqual("Reset tells, " .. word .. at, game.told() .. game.motion(), case[2])
    end
    game.press("Start")
    expect("Start after Reset" .. at, game, "First minute | 00:00:00 | -- | 0 | 0 | 0 | 0 | 0",
      FIRST_MINUTE .. " |  | Pause | light")
    expectEqual("Start after Reset, motion" .. at, game.motion(), "")
    game.wait(60)
    expectEqual("a minute after Start" .. at, game.words(), " |  | Pause | light")
  end
end

do -- "Until the next Start". Deleting the entry is in tests/xp_history_test.lua.
  local game = resume()
  game.press("Reset")
  for _, step in ipairs({
    { "closing and opening", function() game.close() game.type("") end },
    { "a new Text Size", function() game.setScale(2) end },
    { "making it small and large", function() game.clickArrow("Minimize") game.clickArrow("Maximize") end },
    { "XP", function() game.gain(10) end },
    { "a new level", function() game.reachLevel(10, 2000) end },
    { "a loading screen", function() game.fire("PLAYER_ENTERING_WORLD", false, false) end },
  }) do
    step[2]()
    expectResting("what Reset told, after " .. step[1], game, savedWith("6,000"), 0, AN_HOUR)
  end

  local saved = game.leave()
  for _, arrival in ipairs({ "reload", "login" }) do
    expectResting("what Reset told, after a " .. arrival, newGame(saved, arrival), NO_SESSION)
  end
  game.press("Start")
  expectEqual("what Reset told, after Start", game.words(), FIRST_MINUTE .. " |  | Pause | light")
end

-- Pointing at Reset

do
  local EXPLANATION = "ANCHOR_BOTTOMRIGHT Ends the session and saves it to the history.\n"
    .. "Sessions under a minute or with nothing counted aren't saved. (gold)"
  local game = open()
  game.pointAtReset()
  expectEqual("pointing at Reset without a session", game.tooltip(), "")
  game.press("Start")
  game.pointAtReset()
  expectEqual("pointing at Reset while running", game.tooltip(), EXPLANATION)
  game.pointAway()
  expectEqual("pointing away from Reset", game.tooltip(), "")
  game.press("Pause")
  game.pointAtReset()
  expectEqual("pointing at Reset while paused", game.tooltip(), EXPLANATION)
  game.press("Reset")
  expectEqual("the tooltip after the click", game.tooltip(), "")
  expectResting("the click under the mouse", game, TOO_SHORT)

  game.press("Start")
  game.pointAtReset()
  game.type("")
  expectEqual("the tooltip after the window was closed", game.tooltip(), "")

  -- The tooltip has been taken by someone else. The stand-in stops the test if it is hidden.
  for name, act in pairs({
    Reset = function() game.press("Reset") end, leaving = game.pointAway, closing = game.close,
  }) do
    if not game.isOpen() then game.type("") end
    if not game.session() then game.press("Start") end
    game.pointAtReset()
    game.takeTooltip()
    act()
    expectEqual("the tooltip of someone else after " .. name, game.tooltip(), "Hearthstone")
  end
end

-- The small form

local SMALL_SIZE, SMALL_SIZE_AT_200 = "252 84", SIZE_AT_200:match("%d+") .. " 122"

-- Every state, one after the other. None changes the size or moves anything.
for _, scale in ipairs({ 1, 2 }) do
  local at = ", Text Size " .. scale
  local game = open(nil, "login", { level = 59 })
  game.setScale(scale)
  local largeSize, corner, places, layout = game.size(), game.corner(), game.smallLayout(), game.layout()
  game.clickArrow("Minimize")
  local function expectSmall(name, expected)
    expectEqual("small, " .. name .. at, game.small(), expected)
    expectEqual("small, " .. name .. ", size" .. at, game.size(), scale == 1 and SMALL_SIZE or SMALL_SIZE_AT_200)
    expectEqual("small, " .. name .. ", corner" .. at, game.corner(), corner)
    expectEqual("small, " .. name .. ", places" .. at, game.smallLayout(), places)
  end

  expectSmall("no session", "No session | Start one to count your XP. | play")
  game.clickPlay()
  expectSmall("start", "First minute | 00:00:00 | pause | light")
  game.gain(100)
  game.wait(40)
  expectSmall("first minute", "First minute | 00:00:40 | pause | light")
  game.clickPlay()
  expectSmall("paused", "First minute | 00:00:40 | Paused | play")
  expectEqual("small, paused, tickers" .. at, game.countTickers(), 0)
  expectEqual("small, paused, listens to" .. at, game.listens(), VISIBLE_EVENTS)
  game.pass(300)
  game.gain(50)
  game.clickPlay()
  expectSmall("resumed", "First minute | 00:00:40 | pause | light")
  expectEqual("small, resumed, tickers" .. at, game.countTickers(), 1)
  game.wait(20)
  expectSmall("the minute is full", "6,000 | 00:01:00 | pause | light")
  expectEqual("sounds of arrow and play button" .. at, table.concat(game.sounds, " "), "on on on off on")

  game.clickArrow("Maximize")
  expect("large again" .. at, game, "6,000 | 00:01:00 | 6 Min | 0 | 0 | 0 | 100 | 100", " |  | Pause | light",
    "bright purple to 0.35 at 1, dark purple to 0.25 at 0.5")
  expectEqual("large again, size" .. at, game.size(), largeSize)
  expectEqual("large again, corner" .. at, game.corner(), corner)
  expectEqual("large again, places" .. at, game.smallLayout() .. game.layout(), places .. layout)
  expectEqual("sounds after Maximize" .. at, table.concat(game.sounds, " "), "on on on off on on")

  game.clickArrow("Minimize")
  game.reachLevel(0, 2000)
  expectSmall("highest level reached", "45,000 | Max Level | play | disabled") -- with the rest of the level before
  expectEqual("small, highest level reached, tickers" .. at, game.countTickers(), 0)
  expectEqual("the time while small at the highest level" .. at, game.showsClock(), false)
  game.clickArrow("Maximize")
  expect("highest level reached, large again" .. at, game, "45,000 | 00:01:00 | -- | -- | 0 | 0 | 750 | 750",
    " | Max Level | Resume disabled", "no lines")
  expectEqual("the time while large at the highest level" .. at, game.showsClock(), true)
  game.press("Reset")
  game.clickArrow("Minimize")
  expectSmall("highest level after Reset", "Session saved | 45,000 | per hour | play | disabled")
  game = newGame(game.leave(), "login", { level = 60, xp = 0, xpMax = 0 })
  expectEqual("highest level, left open and small" .. at, game.small(), "Max Level | play | disabled")

  -- The box of the title, arrow, X, the box of the clock, "Paused", play button and Reset
  expectEqual("places in the small form" .. at, places, scale == 1
    and "58 1 142 0, 196 -3 28 28, 224 -3 28 28, 100 54 56 16, 164 56 36 12, 12 33 32 32, 215 37 24 24"
    or "58 1 262 0, 316 -3 28 28, 344 -3 28 28, 132 78 112 30, 252 84 54 18, 12 52 32 32, 335 56 24 24")
end

do -- the highest level is reached while a session is paused and small
  local game = resume({ level = 59 })
  game.clickArrow("Minimize")
  expectEqual("small, paused with XP", game.small(), "6,000 | 01:00:00 | Paused | play")
  game.reachLevel(0, 2000)
  expectEqual("small, highest level reached while paused", game.small(), "6,000 | Max Level | play | disabled")
end

do -- "Max Level" stands in the middle of the time
  local game = open(nil, "login", { level = 60 })
  local word, clockBox = game.highestWord(), game.GoblinHubXPTracker.clockBox
  expectEqual("font of Max Level", word.font, "GameFontHighlight")
  for _, scale in ipairs({ 1, 2 }) do
    game.setScale(scale)
    expectEqual("Max Level from left to right", word:GetLeft() + word:GetRight(),
      clockBox:GetLeft() + clockBox:GetRight())
    expectEqual("Max Level from top to bottom", word:GetTop() + word:GetBottom(),
      clockBox:GetTop() + clockBox:GetBottom())
    expectEqual("height of Max Level", word:GetStringHeight(), 6 + 6 * scale) -- grows half as fast
  end
end

-- Until the client knows the level, the button does nothing. Pause always works.
do
  local game = open(nil, "login", { xp = 0, xpMax = 0 })
  game.clickArrow("Minimize")
  game.clickPlay()
  expectEqual("small, no maximum yet", game.small(), "No session | Start one to count your XP. | play")
  expectEqual("small, no maximum yet, session", game.session(), nil)
  expectEqual("small, no maximum yet, sounds", table.concat(game.sounds, " "), "on on")
  game.change("PLAYER_XP_UPDATE", { xp = 200, xpMax = 1000 })
  game.clickPlay()
  expectEqual("small, started when the maximum was there", game.small(), "First minute | 00:00:00 | pause | light")
  game.change("PLAYER_XP_UPDATE", { xp = 0, xpMax = 0 })
  game.clickPlay()
  expectEqual("small, Pause without a maximum", game.small(), "First minute | 00:00:00 | Paused | play")
end

-- The sizes at every Text Size, and with long words for "Paused"
do
  local game = open()
  game.clickArrow("Minimize")
  game.setScale(0.8)
  expectEqual("never lower than the corners of the frame need", game.GoblinHubXPTracker.height, 80)
end
for letters, width in pairs({ [8] = SIZE_AT_200:match("%d+"), [20] = 32 + 112 + 2 * (8 + 180 + 8 + 23) }) do
  local game = open(nil, "login", nil, { QUEUED_STATUS_SUSPENDED = ("x"):rep(letters) })
  game.setScale(2)
  expectEqual(letters .. " letters for Paused, large", game.size(), width .. " 451")
  game.clickArrow("Minimize")
  expectEqual(letters .. " letters for Paused, small", game.size(), width .. " 122")
end

-- "Large number in the small form", at 200%. A digit of the number is 24 wide, so "1,230,000,000" would take 312, and
-- the content is 340 wide. The button ends 26 behind its beginning, and 8 stay free on both sides: 340 - 2 x 34 = 272.
do
  local game = resume({ kills = 1230000000, quests = 0, other = 0 }, "login")
  game.setScale(2)
  local size = game.size()
  expectEqual("size with a large number", size, SIZE_AT_200)
  for _, word in ipairs({ "Minimize", "Maximize" }) do
    game.clickArrow(word)
    local left, right, height = game.see("number")
    assert(math.abs(left - (18 + 26 + 8)) < 1e-6, "left end of a large number, after " .. word .. ": " .. left)
    assert(math.abs((left + right) / 2 - (18 + 340 / 2)) < 1e-6, "middle of a large number, after " .. word)
    assert(math.abs(height - 48 * 272 / 312) < 1e-6, "height of a large number, after " .. word .. ": " .. height)
  end
  expectEqual("size with a large number, large again", game.size(), size)
  game.press("Reset")
  expectEqual("height of the number after Reset", select(3, game.see("number")), 48)
end

-- "100 hours", in the moment when they are full, at 200%. A digit is 14 wide there, and "Paused" is so long here, 14
-- letters of 9, that time and word decide the width, with 8 on both sides of the word and the 23 of Reset:
-- 8 x 14 + 2 x (8 + 126 + 8 + 23) = 442 before and 14 more afterwards.
for _, isSmall in ipairs({ false, true }) do
  local at = isSmall and ", small" or ", large"
  local height = isSmall and " 122" or " 451"
  local texts = { QUEUED_STATUS_SUSPENDED = "Pausiert jetzt" }
  local game = newGame({ character = { session = newSession({ activeSeconds = 359998, runningSince = 7 }) } }, "reload",
    nil, texts)
  game.setScale(2)
  game.drag(300, 600)
  local corner = game.corner()
  if isSmall then game.clickArrow("Minimize") end
  game.wait(1)
  expectEqual("99:59:59, size" .. at, game.size(), 32 + 442 .. height)
  game.wait(1)
  expectEqual("100 hours, size" .. at, game.size(), 32 + 456 .. height)
  expectEqual("100 hours, corner" .. at, game.corner(), corner)
  if not isSmall then game.clickArrow("Minimize") end
  game.clickPlay()
  expectEqual("100 hours, paused" .. at, game.small(), "60 | 100:00:00 | Pausiert jetzt | play")
  local _, timeRight = game.see("clock")
  local pausedLeft, pausedRight = game.see("paused")
  assert(pausedLeft - timeRight >= 8, "the time reaches Paused" .. at)
  assert(pausedRight + 8 <= 18 + 456 - 23, "Paused reaches Reset" .. at)
end

-- Counting goes on as in the large form, but nothing lights up.
do
  local game = resume({ runningSince = 7 }, "reload")
  game.clickArrow("Minimize")
  game.say(KILL)
  game.gain(50)
  expectEqual("a kill while small", game.small(), "6,050 | 01:00:00 | pause | light")
  game.clickArrow("Maximize")
  expectEqual("a kill while small, large again", game.amounts(), " 4,050 | 1,500 | 500 | 6,050")
  expectEqual("a kill while small, bar", game.bar(), "bright purple to 0.55 at 1, dark purple to 0.20 at 0.5")
  expectEqual("a kill while small, motion", game.motion(), "")
  game.say(KILL)
  game.gain(50)
  game.clickArrow("Minimize")
  game.clickArrow("Maximize")
  expectEqual("motion that had begun before", game.motion(), "")
end

-- Another Text Size while small, open and closed. expected: large when it changes.
for _, isClosed in ipairs({ false, true }) do
  local at = isClosed and ", window closed" or ", window open"
  local game, expected = resume(), resume()
  game.clickArrow("Minimize")
  for _, each in ipairs({ game, expected }) do
    if isClosed then each.close() end
    each.setScale(2)
    if isClosed then each.type("") end
  end
  expectEqual("changed while small" .. at, game.small(), "6,000 | 01:00:00 | Paused | play")
  expectEqual("changed while small, size" .. at, game.size(), SMALL_SIZE_AT_200)
  expectEqual("changed while small, corner" .. at, game.corner(), expected.corner())
  game.clickArrow("Maximize")
  expectEqual("changed while small, large again" .. at, game.values(), expected.values())
  expectEqual("changed while small, size of the large form" .. at, game.size(), expected.size())
  expectEqual("changed while small, places of the large form" .. at, game.layout(), expected.layout())
end

-- A Text Size of our own takes the place of the game's. The sizes at 100% and 200% are those that the game's gives.

-- game, ours: both Text Sizes. The game's is there before the login, and so is ours, as it is saved.
local function openAt(game, ours)
  return newGame({ scale = game, account = { textSize = ours }, character = { window = { isOpen = true } } })
end
-- Size and place of the window and of what is in it, in the large form and in the small one
local function measureForms(game)
  local large = game.size() .. ", " .. game.corner() .. ", " .. game.layout() .. ", " .. game.smallLayout()
  game.clickArrow("Minimize")
  local small = game.size() .. ", " .. game.corner() .. ", " .. game.smallLayout()
  game.clickArrow("Maximize")
  return large .. "\n" .. small
end
local AT_100, AT_200 = measureForms(openAt(1)), measureForms(openAt(2))
assert(AT_100:find(SIZE, 1, true) and AT_100:find("\n" .. SMALL_SIZE, 1, true), "sizes at 100%")
assert(AT_200:find(SIZE_AT_200, 1, true) and AT_200:find("\n" .. SMALL_SIZE_AT_200, 1, true), "sizes at 200%")

for name, case in pairs({
  ["the game at 200%, ours medium"] = { 2, "medium", AT_100 },
  ["the game at 100%, ours gigantic"] = { 1, "gigantic", AT_200 },
  ["a word that nobody knows"] = { 2, "tiny", AT_200 },
  ["a number"] = { 2, 1, AT_200 },
}) do
  expectEqual(name, measureForms(openAt(case[1], case[2])), case[3])
end

-- The game's Text Size changes.
do
  local game = openAt(1, "medium")
  game.setScale(2)
  expectEqual("the game changes, ours is medium", measureForms(game), AT_100)
  expectEqual("the game has changed, medium after the next login",
    measureForms(openAt(2, game.leave().account.textSize)), AT_100)
  game.choose(nil)
  expectEqual("the game's Text Size again, size", game.size(), SIZE_AT_200)
  game.setScale(1)
  expectEqual("the game changes, without ours, size", game.size(), SIZE)
end

-- Ours changes, with the window in both forms, open and closed.
for _, isSmall in ipairs({ false, true }) do
  for _, isClosed in ipairs({ false, true }) do
    local at = (isSmall and ", small" or ", large") .. (isClosed and ", closed in between" or ", open")
    local game = openAt(1)
    game.drag(500, 600)
    if isSmall then game.clickArrow("Minimize") end
    for _, case in ipairs({
      { "gigantic", SIZE_AT_200, SMALL_SIZE_AT_200 }, { "medium", SIZE, SMALL_SIZE },
      { "gigantic", SIZE_AT_200, SMALL_SIZE_AT_200 }, { nil, SIZE, SMALL_SIZE },
    }) do
      if isClosed then game.close() end
      game.choose(case[1])
      if isClosed then game.type("") end
      local name = tostring(case[1]) .. at
      expectEqual("size, " .. name, game.size(), isSmall and case[3] or case[2])
      expectEqual("corner, " .. name, game.corner(), "500 600")
    end
  end
end

-- Small stays small, large stays large
for _, arrival in ipairs({ "login", "reload" }) do
  local at = ", after a " .. arrival
  local small = "6,000 | 01:00:00 | " .. (arrival == "login" and "Paused | play" or "pause | light")
  local game = resume({ runningSince = 7 }, "reload")
  game.clickArrow("Minimize")
  expectEqual("saved as small" .. at, game.savedWindow(), "isOpen true, isSmall true")
  game.close()
  game.type("")
  expectEqual("small, closed and opened" .. at, game.small(), "6,000 | 01:00:00 | pause | light")
  game = newGame(game.leave(), arrival, { xp = 500 })
  expectEqual("left open and small" .. at, game.small(), small)
  expectEqual("left open and small, size" .. at, game.size(), SMALL_SIZE)
  expectEqual("left open and small, sounds" .. at, #game.sounds, 0)
  game.close()
  game = newGame(game.leave(), arrival, { xp = 500 })
  expectEqual("left closed and small: open" .. at, game.isOpen(), false)
  expectEqual("left closed and small, sounds" .. at, #game.sounds, 0)
  expectEqual("left closed and small, raised" .. at, game.raised, nil)
  game.fire("PLAYER_ENTERING_WORLD", false, false)
  game.type("")
  expectEqual("left closed and small, opened" .. at, game.small(), small)
  game.clickArrow("Maximize")
  expectEqual("saved as large" .. at, game.savedWindow(), "isOpen true, isSmall false")
  game = newGame(game.leave(), arrival, { xp = 500 })
  expectEqual("left large, size" .. at, game.size(), SIZE)
  game.clickArrow("Minimize") -- the only one that can be clicked
end

-- The highest level

do
  local game = open(nil, "login", { level = 60, xp = 0, xpMax = 0, rested = 0 })
  expectRestingAtHighest("opened at level 60", game, MAX_LEVEL)
end

do
  local game = open(nil, "login", { level = 59, rested = 100 })
  game.change("PLAYER_LEVEL_CHANGED", { level = 60, xp = 0, xpMax = 2000 })
  expectRestingAtHighest("reached without a session", game, MAX_LEVEL)
end

do
  local game = start(nil, "login", { level = 59 })
  game.wait(30)
  game.reachLevel(0, 2000)
  expect("reached in the first minute", game, "Max Level | 00:00:30 | -- | -- | 0 | 0 | 800 | 800",
    " |  | Resume disabled | no bar", "no lines")
end

for _, isClosed in ipairs({ false, true }) do
  local at = isClosed and ", window closed" or ", window open"
  local game = resume({ level = 59, xp = 700, runningSince = 7 }, "reload", { rested = 100 })
  game.wait(5)
  if isClosed then game.close() end
  game.turnIn(500)
  game.pass(0.5)
  game.reachLevel(200, 2000)
  if not isClosed then
    expectEqual("the row that grew lights up at the last level", game.motion(), "Quests")
  end
  expectEqual("listens to at level 60" .. at, game.listens(),
    isClosed and "" or VISIBLE_EVENTS)
  expectEqual("tickers at level 60" .. at, game.countTickers(), 0)
  game.wait(30)
  if isClosed then game.type("") end
  local values, words = "6,290 | 01:00:05 | -- | -- | 4,000 | 1,800 | 500 | 6,300", " | Max Level | Resume disabled"
  expect("reached during a session" .. at, game, values, words, "no lines")

  game = newGame(game.leave(), "login", { level = 60, xp = 0, xpMax = 2000 })
  expect("login at level 60" .. at, game, values, words, "no lines")
  game.press("Reset")
  expectRestingAtHighest("reset at level 60" .. at, game, savedWith("6,290"), "4,000 | 1,800 | 500 | 6,300")
end

-- Each state at the highest level in both forms. The word "Max Level" stands in the window once: in the bar or in place
-- of the time beside a number, in place of the number without one, and after Reset in the bar or only in the tooltip of
-- the small form. Where it stands in the place of the number, the empty box of the bar is not there.
for name, case in pairs({
  ["a session with a number"] = { session = { level = 60 }, large = "6,000 | 01:00:00 | -- | -- | " .. AN_HOUR,
    words = " | Max Level | Resume disabled", small = "6,000 | Max Level | play | disabled",
    tooltip = "Total: 6,000\nKills: 4,000 (gold)\nQuests: 1,500 (gold)\nOther: 500 (gold)" },
  ["a session of the first minute"] = { session = { level = 60, activeSeconds = 10 },
    large = "Max Level | 00:00:10 | -- | -- | " .. AN_HOUR, words = " |  | Resume disabled | no bar",
    small = "Max Level | 00:00:10 | play | disabled",
    tooltip = "Total: 6,000\nKills: 4,000 (gold)\nQuests: 1,500 (gold)\nOther: 500 (gold)" },
  ["a Reset that saved"] = { session = { level = 60 }, isReset = true,
    large = savedWith("6,000") .. " |  |  |  | " .. AN_HOUR, words = RESET_AT_HIGHEST,
    small = "Session saved | 6,000 | per hour | play | disabled",
    tooltip = "Session saved\nMax Level (white)\n\nTotal: 6,000 (gold)\nKills: 4,000 (gold)\nQuests: 1,500 (gold)\n"
      .. "Other: 500 (gold)" },
  ["a Reset that saved nothing"] = { session = { level = 60, activeSeconds = 10 }, isReset = true,
    large = TOO_SHORT .. " |  |  |  |  |  |  | ", words = RESET_AT_HIGHEST,
    small = "Not saved | It was under one minute. | play | disabled", tooltip = "Not saved\nMax Level (white)" },
  ["no session"] = { large = MAX_LEVEL .. " |  |  |  |  |  |  | ", words = RESTING_AT_HIGHEST,
    small = "Max Level | play | disabled", tooltip = "Max Level" },
}) do
  for _, scale in ipairs({ 1, 2 }) do
    local at = (", %s, Text Size %d"):format(name, scale)
    local game = open({ character = { session = case.session and newSession(case.session) } }, "login",
      { level = 60, xp = 0, xpMax = 0, rested = 500 })
    game.setScale(scale)
    if case.isReset then game.press("Reset") end
    for round = 1, 2 do -- the second time after the window was closed
      expect("large" .. at, game, case.large, case.words, "no lines")
      expectEqual("size" .. at, game.size(), scale == 1 and SIZE or SIZE_AT_200)
      game.clickArrow("Minimize")
      expectEqual("small" .. at, game.small(), case.small)
      expectEqual("size of the small form" .. at, game.size(),
        scale == 1 and "252 84" or SIZE_AT_200:match("%d+") .. " 122")
      game.pointAt("window")
      expectEqual("tooltip of the small form" .. at, game.tooltip():match(" %-4 (.*)$"), case.tooltip)
      game.pointAt()
      if round == 1 then
        game.close()
        game.type("")
      end
      game.clickArrow("Maximize")
    end
  end
end

-- The highest level is reached without a session: at once in an open window, and with the next opening in a closed one.
-- What Reset has left behind stays.
for _, form in ipairs({ "large", "small", "closed" }) do
  for _, isReset in ipairs({ false, true }) do
    local at = (", window %s, %s"):format(form, isReset and "after Reset" or "without one before")
    local session = isReset and newSession({ level = 59 }) or nil
    local game = open({ character = { session = session } }, "login", { level = 59, rested = 100 })
    if isReset then game.press("Reset") end
    if form == "small" then game.clickArrow("Minimize") elseif form == "closed" then game.close() end
    game.change("PLAYER_LEVEL_CHANGED", { level = 60, xp = 0, xpMax = 2000 })
    if form == "small" then
      expectEqual("reached, small" .. at, game.small(),
        isReset and "Session saved | 6,000 | per hour | play | disabled" or "Max Level | play | disabled")
      game.clickArrow("Maximize")
    elseif form == "closed" then
      game.type("")
    end
    expectRestingAtHighest("reached" .. at, game, isReset and savedWith("6,000") or MAX_LEVEL,
      isReset and AN_HOUR or nil)
  end
end

-- What Reset leaves behind

do -- Nothing of one session is there after the next one, however that ends.
  local PLACE = standIns.places
  local game = startAt(PLACE.STRATHOLME)
  expectEqual("after Start", game.leftBehind(), "nothing")
  game.gain(50)
  game.wait(60)
  game.press("Reset")
  expectEqual("after one minute and Reset", game.leftBehind(), "60 seconds, 50")
  game.press("Start")
  expectEqual("after the next Start", game.leftBehind(), "nothing")
  game.gain(50)
  game.wait(20)
  game.press("Reset")
  expectResting("after 20 seconds and Reset", game, TOO_SHORT)
  expectEqual("what that leaves behind", game.leftBehind(), "It was under one minute.")

  -- The door of another dungeon, and a click on "Start" in a paused session there
  game.press("Start")
  game.gain(50)
  game.wait(60)
  game.press("Reset")
  game.press("Start")
  game.gain(50)
  game.wait(60)
  arriveAt(PLACE.SCHOLOMANCE, game)
  expectEqual("behind a door", game.leftBehind(), "nothing")
  expectEqual("the amounts behind a door", game.amounts(), " 0 | 0 | 0 | 0")
  game.gain(50)
  game.wait(60)
  game.press("Pause")
  arriveAt(PLACE.STRATHOLME, game)
  game.press("Start")
  expectEqual("Start in another dungeon", game.leftBehind() .. "," .. game.amounts(), "nothing, 0 | 0 | 0 | 0")

  -- Another character, and the first one again. The history belongs to both.
  game.gain(50)
  game.wait(60)
  game.press("Reset")
  expectEqual("before the logout", game.leftBehind(), "60 seconds, 50")
  local anna = game.leave()
  local berta = open({ account = anna.account, character = {} })
  expectResting("another character after the Reset", berta, NO_SESSION)
  expectEqual("what another character has", berta.leftBehind(), "nothing")
  for _, arrival in ipairs({ "login", "reload" }) do
    game = newGame({ account = berta.leave().account, character = anna.character }, arrival)
    expectResting("the same character after a " .. arrival, game, NO_SESSION)
    expectEqual("what the same character has after a " .. arrival, game.leftBehind(), "nothing")
  end
  for _, name in ipairs({ "character", "account" }) do
    assert(not standIns.describe(anna[name]):find("ended", 1, true), "what Reset leaves behind is saved")
  end
end

do -- The small form below the highest level
  local game = resume({ level = 20 }, "login", { rested = 600 })
  game.press("Reset")
  game.clickArrow("Minimize")
  game.pointAt("window")
  expectEqual("pointing at the small form after Reset", game.tooltip():match(" %-4 (.*)$"),
    "Session saved\nRested: 600 (gold)\n\nTotal: 6,000 (gold)\nKills: 4,000 (gold)\nQuests: 1,500 (gold)\n"
      .. "Other: 500 (gold)")
  game.rest(1500)
  game.updateTooltip()
  assert(game.tooltip():find("\nRested: 1,500 (gold)", 1, true), "the rested XP does not follow: " .. game.tooltip())
end

-- Pointing at the X, in both forms

for _, isSmall in ipairs({ false, true }) do
  local reopen = "Reopen this window with its button at the minimap."
  local game = open()
  local frame = game.GoblinHubXPTracker
  if isSmall then game.clickArrow("Minimize") end
  game.pointAt("X")
  local function expectHint(name, sentence)
    game.updateTooltip()
    expectEqual(("X of the %s window, %s"):format(isSmall and "small" or "large", name), game.tooltip(),
      "ANCHOR_RIGHT " .. (sentence and sentence .. "\n" .. reopen .. " (gold)" or reopen))
  end
  local function clickMain() frame.mainButton.scripts.OnClick(frame.mainButton, "LeftButton", false) end

  expectHint("no session")
  clickMain()
  expectHint("running", "Your session keeps running.")
  clickMain()
  expectHint("paused", "Your session is kept.")
  clickMain()
  expectHint("resumed", "Your session keeps running.")
  -- "Button switched off", also while the player points at the X
  game.switchMinimapButton(false)
  reopen = "Reopen this window from the game's addon list at the minimap."
  expectHint("running, without the button", "Your session keeps running.")
  frame.resetButton.scripts.OnClick(frame.resetButton, "LeftButton", false)
  expectHint("after Reset, without the button")
  game.switchMinimapButton(true)
  reopen = "Reopen this window with its button at the minimap."
  expectHint("after Reset")
end

-- Pointing at arrow, play button and the small window

local BELOW = "TOPLEFT at BOTTOMLEFT 4 -4 " -- where the tooltip hangs. The other places are further down.
local X_KEPT = "ANCHOR_RIGHT Your session is kept.\nReopen this window with its button at the minimap. (gold)"

do
  local game = open()
  for _, word in ipairs({ "Minimize", "Maximize", "Minimize" }) do
    game.pointAt(word)
    expectEqual("pointing at the arrow", game.tooltip(), "ANCHOR_LEFT " .. word)
    game.clickArrow(word)
    expectEqual("the hint of an arrow that is gone", game.tooltip(), "")
  end
  game.pointAt("play")
  expectEqual("pointing at the play button", game.tooltip(), BELOW .. "Start")
  for _, word in ipairs({ "Pause", "Resume", "Pause" }) do
    game.clickPlay()
    game.updateTooltip()
    expectEqual("clicked under the mouse", game.tooltip(), BELOW .. word)
  end
end

-- Time to the next level, rested XP, Total, Kills, Quests, Other. The last two parameters may be missing.
local function detailsOf(toLevel, rested, total, kills, quests, other, isFirstMinute)
  return ("%sTo next level: %s\nRested: %s (gold)\n\nTotal: %s (gold)\nKills: %s (gold)\nQuests: %s (gold)\n"
    .. "Other: %s (gold)%s"):format(BELOW, toLevel, rested, total, kills, quests, other,
    isFirstMinute and "\n\n" .. FIRST_MINUTE .. " (white)" or "")
end

do
  local game = open(nil, "login", { level = 59, rested = 600 })
  game.clickArrow("Minimize")
  game.pointAt("window")
  local function expectDetails(name, expected)
    game.updateTooltip()
    expectEqual("pointing at the small window, " .. name, game.tooltip(), expected)
  end
  expectDetails("no session", BELOW .. "No session\nRested: 600 (gold)")
  game.rest(1500)
  expectDetails("rested XP grows without a session", BELOW .. "No session\nRested: 1,500 (gold)")
  game.clickPlay()
  expectDetails("start", detailsOf("--", "1,500", "0", "0", "0", "0", true))
  game.clickArrow("Maximize")
  game.press("Reset")
  game.clickArrow("Minimize")
  game.pointAt("window")
  expectDetails("after Reset", BELOW .. "Not saved\nRested: 1,500 (gold)")
  game.clickPlay()
  expectDetails("Start after Reset", detailsOf("--", "1,500", "0", "0", "0", "0", true))
  game.say(KILL)
  game.gain(50)
  expectDetails("a kill", detailsOf("--", "1,500", "50", "50", "0", "0", true))
  game.turnIn(50)
  game.gain(50)
  game.wait(60)
  expectDetails("the minute is full", detailsOf("7 Min", "1,500", "100", "50", "50", "0"))
  game.clickPlay()
  expectDetails("paused", detailsOf("7 Min", "1,500", "100", "50", "50", "0"))
  game.clickPlay()

  -- The highest level is reached under the mouse, which is on the window, the X or the play button.
  local saved = game.leave()
  for _, isFirstMinute in ipairs({ false, true }) do
    if isFirstMinute then saved.character.session.activeSeconds = 10 end
    for part, expected in pairs({
      window = BELOW .. "Total: 800\nKills: 50 (gold)\nQuests: 50 (gold)\nOther: 700 (gold)", X = X_KEPT, play = "",
    }) do
      game = newGame(saved, "reload", { level = 59, xp = 300 })
      game.pointAt(part)
      game.reachLevel(0, 2000)
      expectDetails("highest level, " .. part, expected)
      if part == "X" then
        game.clickArrow("Maximize")
        game.pointAt("X")
        expectDetails("highest level, X of the large form", X_KEPT)
      elseif part == "window" then
        game.clickArrow("Maximize")
        game.press("Reset")
        game.clickArrow("Minimize")
        game.pointAt("window")
        expectDetails("highest level after Reset", BELOW .. (isFirstMinute and "Not saved\nMax Level (white)"
          or "Session saved\nMax Level (white)\n\nTotal: 800 (gold)\nKills: 50 (gold)\nQuests: 50 (gold)\n"
          .. "Other: 700 (gold)"))
        game.pointAt("play")
        expectDetails("the disabled play button", "")
        game.pointAt("X")
        expectDetails("X at the highest level", "ANCHOR_RIGHT Reopen this window with its button at the minimap.")
      end
    end
  end
end

-- Reset in the small form

local RESET_HINT = "Reset\nEnds the session and saves it to the history. (gold)\n"
  .. "Sessions under a minute or with nothing counted aren't saved. (gold)"

-- It does what Reset in the large form does: the same entry, the same saved tables, the same sounds, and the same words
-- and rows afterwards. Also in a fight, and at the highest level, where a session can be reset but not resumed.
for name, case in pairs({
  ["running, with XP that waits for its name"] = { { runningSince = 7 }, gain = 50 },
  ["paused"] = { {} },
  ["the first minute"] = { { runningSince = 7, activeSeconds = 40 } },
  ["nothing counted"] = { { kills = 0, quests = 0, other = 0 } },
  ["under 1 XP per hour"] = { { activeSeconds = 2.5 * 3600, kills = 2, quests = 0, other = 0 } },
  ["at the highest level"] = { { level = 60 }, level = 60 },
  ["at the highest level, of the first minute"] = { { level = 60, activeSeconds = 40 }, level = 60 },
}) do
  for _, isInFight in ipairs({ false, true }) do
    local at = (", %s%s"):format(name, isInFight and ", in a fight" or "")
    local results = {}
    for index, isSmall in ipairs({ false, true }) do
      local fields = { startedAt = 5000, zone = "Westfall" }
      for field, value in pairs(case[1]) do fields[field] = value end
      local game = resume(fields, "reload", { rested = 600 })
      if case.gain then game.gain(case.gain) end
      game.options.isInFight = isInFight
      if isSmall then game.clickArrow("Minimize") end
      local sounds = #game.sounds
      if isSmall then game.clickSmallReset() else game.press("Reset") end
      local result = { table.concat(game.sounds, " ", sounds + 1), game.motion(), game.told(), #game.chat,
        game.leftBehind(), tostring(game.GoblinHubXPTracker.smallResetButton.isDisabled) }
      if isSmall then
        expectEqual("the small form stays small" .. at, game.savedWindow(), "isOpen true, isSmall true")
        expectEqual("whether it can be clicked once more" .. at, pcall(game.clickSmallReset), false)
        expectEqual("whether the play button is disabled" .. at, game.GoblinHubXPTracker.playButton.isDisabled,
          case.level == 60)
        game.clickArrow("Maximize")
      else
        game.clickArrow("Minimize") -- so that both have saved the same about the window
        game.clickArrow("Maximize")
      end
      for _, text in ipairs({ game.values(), game.words(), game.bar(), game.listens() }) do
        table.insert(result, text)
      end
      table.insert(result, standIns.describe(game.leave()))
      results[index] = table.concat(result, "\n")
    end
    expectEqual("both buttons for Reset" .. at, results[2], results[1])
    expectEqual("its sound" .. at, results[1]:match("^[^\n]*"), "off")
  end
end

do -- One tooltip at a time, and the click takes it away.
  local game = resume({ runningSince = 7 }, "reload", { rested = 600 })
  game.clickArrow("Minimize")
  local function expectHint(name, part, expected)
    game.pointAt(part)
    game.updateTooltip()
    expectEqual(name, game.tooltip(), expected)
  end
  local WINDOW_HINT = detailsOf("5 Min", "600", "6,000", "4,000", "1,500", "500")
  expectHint("the mouse on the small window", "window", WINDOW_HINT)
  expectHint("then on Reset", "reset", BELOW .. RESET_HINT)
  expectHint("and back", "window", WINDOW_HINT)
  game.pointAt("reset")
  game.clickSmallReset()
  expectEqual("the tooltip after the click", game.tooltip(), "")
  game.updateTooltip()
  expectEqual("the tooltip a moment after the click", game.tooltip(), "")
  expectHint("on the gray button", "reset", "")
  expectEqual("the window after the click", game.small(), "Session saved | 6,000 | per hour | play")

  -- The highest level comes while the mouse is on it. The session stops, and Reset still works.
  game = resume({ runningSince = 7, level = 59 }, "reload")
  game.clickArrow("Minimize")
  game.pointAt("reset")
  game.reachLevel(0, 2000)
  expectHint("at the highest level", "reset", BELOW .. RESET_HINT)
  expectHint("on the play button at the highest level", "play", "")
  game.pointAt("reset")
  game.clickSmallReset()
  expectEqual("the window after Reset at the highest level", game.small(),
    "Session saved | 6,500 | per hour | play | disabled")
  expectHint("on both gray buttons", "reset", "")
end

-- "123:45:07" in every Text Size, paused: time, "Paused" and Reset beside each other. How near they may come is in
-- tests/window_spacing_test.lua.
for scale = 1, 2, 0.25 do
  local game = resume({ activeSeconds = 123 * 3600 + 45 * 60 + 7 })
  game.setScale(scale)
  game.clickArrow("Minimize")
  expectEqual("a time with nine signs at " .. scale, game.small(), "48 | 123:45:07 | Paused | play")
  local frame = game.GoblinHubXPTracker
  local _, timeRight = game.see("clock")
  local pausedLeft, pausedRight = game.see("paused")
  assert(pausedLeft - timeRight >= 8, "the time reaches Paused at " .. scale)
  assert(frame.smallResetButton:GetLeft() - frame:GetLeft() - pausedRight >= 8, "Paused reaches Reset at " .. scale)
  game.clickSmallReset()
  expectEqual("long hours after Reset at " .. scale, game.told(), savedWith("48"))
end

-- "Where a tooltip of a tracker hangs", on a screen of 1,365 by 768: below the window with 4 between, above it with 6
-- and the 25 that the client keeps free, beside it with 4. The small window is 252 by 84. Each case: its left and its
-- upper edge, width and height of the tooltip, and its place.
do
  local ABOVE, RIGHT, LEFT = "BOTTOMLEFT at TOPLEFT 4 6 ", "TOPLEFT at TOPRIGHT 4 0 ", "TOPRIGHT at TOPLEFT -4 0 "
  local game = resume({ level = 59 })
  game.clickArrow("Minimize")
  for _, case in ipairs({
    { 300, 768, 200, 160, BELOW }, -- "Normal text", at the upper edge of the screen
    { 300, 426, 200, 338, BELOW }, { 300, 426, 200, 339, RIGHT }, -- the upper half, with 426 - 84 - 4 below
    { 300, 425, 200, 312, ABOVE }, { 300, 425, 200, 313, BELOW }, -- the lower half, with 768 - 25 - 6 - 425 above
    { 300, 425, 200, 337, BELOW }, { 300, 425, 200, 338, RIGHT },
    { 900, 426, 209, 339, RIGHT }, { 900, 426, 210, 339, LEFT }, -- 1365 - 900 - 252 - 4 on the right
    { 900, 426, 896, 339, LEFT }, -- 900 - 4
    { 900, 426, 897, 339, BELOW, true }, { 900, 425, 897, 338, ABOVE, true }, -- no room anywhere
  }) do
    local left, top, width, height, place, hasNoRoom = unpack(case)
    game.pointAt()
    game.drag(left, top)
    game.sizeTooltip(width, height)
    for _, part in ipairs({ "window", "play" }) do
      local at = ("%s at %d %d, tooltip %d by %d"):format(part, left, top, width, height)
      game.pointAt(part)
      expectEqual("the place, " .. at, game.tooltip():match("^%u+ at %u+ %S+ %S+ "), place)
      game.updateTooltip()
      expectEqual("the place a moment later, " .. at, game.tooltip():match("^%u+ at %u+ %S+ %S+ "), place)
      local tipLeft, tipRight, tipTop, tipBottom = game.seeTooltip()
      assert(tipLeft >= 0 and tipRight <= 1365 and tipBottom >= 0 and tipTop <= 768 - 25, "off the screen, " .. at)
      if not hasNoRoom then
        assert(tipRight <= left or tipLeft >= left + 252 or tipTop <= top - 84 or tipBottom >= top,
          "the tooltip covers the window, " .. at)
      end
      expectEqual("the window stays, " .. at, game.corner(), left .. " " .. top)
    end
  end

  -- "Longer while pointing"
  game.drag(300, 426)
  game.sizeTooltip(200, 338)
  game.pointAt("window")
  expectEqual("before it gets longer", game.tooltip():match("^%u+ at %u+ %S+ %S+ "), BELOW)
  game.sizeTooltip(200, 339)
  game.updateTooltip()
  expectEqual("longer while pointing", game.tooltip():match("^%u+ at %u+ %S+ %S+ "), RIGHT)
  expectEqual("the window stays when it gets longer", game.corner(), "300 426")
end

do -- pointing settles nothing, although the XP has waited for its name for long enough
  local game = resume({ runningSince = 7 }, "reload")
  game.clickArrow("Minimize")
  game.gain(50)
  game.pass(5)
  for _, part in ipairs({ "window", "play", "X", "Maximize", "window" }) do
    game.pointAt(part)
    game.updateTooltip()
  end
  expectEqual("the amounts while pointing", game.tooltip(), detailsOf("5 Min", "0", "6,000", "4,000", "1,500", "500"))
  expectEqual("XP without a name while pointing", game.session().unnamed, 50)
  expectEqual("saved Other while pointing", game.session().other, 500)
  game.tick()
  game.updateTooltip()
  expectEqual("the amounts after the tick", game.tooltip(),
    detailsOf("4 Min", "0", "6,050", "4,000", "1,500", "550"))
end

-- What takes a hint away, at each part that has one
for ending, act in pairs({
  leaving = function(game) game.pointAt() end,
  ["closing with the X"] = function(game) game.close() end,
  dragging = function(game) game.drag(300, 500) end,
  ["hiding the interface"] = function(game) game.showInterface(false) end,
}) do
  for _, place in ipairs({
    "large X", "large Minimize", "small X", "small Maximize", "small play", "small reset", "small window",
  }) do
    local form, part = place:match("(%a+) (%a+)")
    for _, isTaken in ipairs({ false, true }) do
      local name = ("%s at the %s%s"):format(ending, place, isTaken and ", taken by someone else" or "")
      local game = resume()
      if form == "small" then game.clickArrow("Minimize") end
      game.pointAt(part)
      assert(game.tooltip() ~= "", "no hint: " .. name)
      if isTaken then game.takeTooltip() end
      act(game)
      game.updateTooltip()
      expectEqual("hint after " .. name, game.tooltip(), isTaken and "Hearthstone" or "")
    end
  end
end

do
  local game = resume()
  game.pointAt("window")
  expectEqual("pointing at the large window", game.tooltip(), "")
  game.takeTooltip()
  game.pointAt("window")
  expectEqual("the tooltip of someone else at the large window", game.tooltip(), "Hearthstone")
end

-- Opening and closing

do
  local game = newGame(nil, "login")
  game.type("")
  expectEqual("the command opens the window", game.isOpen(), true)
  expectEqual("raised", game.raised, game.GoblinHubXPTracker)
  game.type("")
  expectEqual("the command closes the window", game.isOpen(), false)
  game.type("history")
  expectEqual("the command with a word that it does not know", game.isOpen(), true)
  game.close()
  expectEqual("the X closes the window", game.isOpen(), false)
  expectEqual("sounds of the window", table.concat(game.sounds, ", "), "on, quit, on, quit")

  game.type("")
  game.openBag(1180, 1358, 350, 172)
  game.closeBag()
  game.escape()
  expectEqual("open after the bags and Escape", game.isOpen(), true)
  expectEqual("windows that Escape closes", game.escapeCloses, "GoblinHubXPHistory")
  game.showInterface(false)
  game.type("")
  game.showInterface(true)
  expectEqual("closed while the interface was hidden", game.isOpen(), false)
end

do
  local game = start()
  game.close()
  game.say(KILL)
  game.gain(50)
  game.pass(65)
  game.type("")
  expectEqual("closed while running", game.values(), "2,760 | 00:01:05 | 16 Min | 0 | 50 | 0 | 0 | 50")
end

-- The place

do
  local game = open()
  expectEqual("alone", game.corner(), FIRST_CORNER)

  game = resume()
  expectEqual("after a login", game.corner(), FIRST_CORNER)

  game.drag(700, 400)
  game.close()
  game.type("")
  expectEqual("dragged", game.corner(), "700 400")
  game.setScale(2)
  expectEqual("size at 200%, dragged", game.size(), SIZE_AT_200)
  expectEqual("the corner stays at 200%", game.corner(), "700 400")
  game.close()
  game.setScale(1)
  expectEqual("tickers after a change while closed", game.countTickers(), 0)
  game.type("")
  expectEqual("size after a change while closed", game.size(), SIZE)
  expectEqual("the corner after a change while closed", game.corner(), "700 400")
end

do
  local game = open()
  game.setScale(2)
  expectEqual("the corner stays at 200%, never dragged", game.corner(), FIRST_CORNER)
end

-- An open bag in the way: past it, and "Narrow screen with large text", where the window ends 8 before the bags, as
-- long as it has room there. It is 252 wide at 100%, and 372 wide and 451 high at 200%, so there it would begin at
-- 16 + 372 + 40.
for name, case in pairs({
  ["a bag on the way"] = { 1, { 400, 578, 683, 300 }, "586 550.5" },
  ["a bag above it"] = { 1, { 400, 578, 760, 551 }, FIRST_CORNER },
  ["large text, no bag"] = { 2, nil, 16 + 372 + 40 .. " 609.5" },
  ["large text, bags up to the right edge"] = { 2, { 700, 1355, 683, 30 }, 700 - 8 - 372 .. " 609.5" },
  ["large text, just enough room before the bags"] = { 2, { 380, 1355, 683, 30 }, "0 609.5" },
  ["large text, no place without a bag"] = { 2, { 300, 1355, 683, 30 }, "0 609.5" },
}) do
  local scale, bag, corner = case[1], case[2], case[3]
  local game = newGame({ scale = scale }, "login")
  if bag then game.openBag(unpack(bag)) end
  game.type("")
  expectEqual("the size with " .. name, game.size(), scale == 2 and SIZE_AT_200 or SIZE)
  expectEqual("the place with " .. name, game.corner(), corner)
end

-- The place when the form changes

local SMALL, SMALL_AT_200, FULL, FULL_AT_200 = 84, 122, 333, 451 -- heights
-- tellsHeldEdges: see addPlaces in tests/own_frames.lua
for _, tellsHeldEdges in ipairs({ false, true }) do
  local at = (", held edges %s"):format(tellsHeldEdges and "told" or "not told")
  local function logIn(saved, arrival)
    local game = newGame(saved, arrival)
    game.tellsHeldEdges = tellsHeldEdges
    return game
  end
  -- Opens the window in this form.
  local function openAs(word)
    local game = logIn()
    game.type("")
    if word == "small" then game.clickArrow("Minimize") end
    return game
  end
  local function comeBack(game, arrival)
    local places, saved = game.places(), game.leave()
    saved.places = places
    return logIn(saved, arrival)
  end
  local function reopen(game)
    game.type("")
    game.type("")
  end
  local function expectPlace(name, game, corner, saved)
    expectEqual(name .. at, game.corner(), corner)
    if saved then expectEqual(name .. ", saved" .. at, game.savedWindow(), "isOpen true, " .. saved) end
  end

  -- At the lower edge, below it, and in the lower right corner. seen: where the small window stands
  local rightmost = SCREEN_WIDTH - openAs("small").GoblinHubXPTracker.width
  for name, place in pairs({
    ["at the lower edge"] = { 500, SMALL }, ["below the lower edge"] = { 500, 50 },
    ["just above the lower edge"] = { 500, SMALL + 60 }, ["in the lower right corner"] = { rightmost, SMALL },
  }) do
    local seen = math.max(place[2], SMALL)
    local smallCorner, largeCorner = place[1] .. " " .. seen, place[1] .. " " .. FULL
    local pushed = "isSmall false, top " .. seen
    local function openThere()
      local game = openAs("small")
      game.drag(place[1], place[2])
      return game
    end

    local game = openThere()
    for round = 1, 3 do
      game.raised = nil
      game.clickArrow("Maximize")
      expectPlace("Maximize " .. name .. ", " .. round, game, largeCorner, pushed)
      expectEqual("raised by Maximize" .. at, game.raised, game.GoblinHubXPTracker)
      game.raised = nil
      game.clickArrow("Minimize")
      expectPlace("Minimize " .. name .. ", " .. round, game, smallCorner, "isSmall true")
      expectEqual("raised by Minimize" .. at, game.raised, game.GoblinHubXPTracker)
    end

    for change, act in pairs({
      ["a reload"] = function() return comeBack(game, "reload") end,
      ["a login"] = function() return comeBack(game, "login") end,
      ["closing and opening"] = reopen,
      ["a loading screen"] = function() game.fire("PLAYER_ENTERING_WORLD", false, false) end,
      ["hiding the interface"] = function()
        game.showInterface(false)
        game.showInterface(true)
      end,
      ["a login while closed"] = function()
        game.type("")
        game = comeBack(game, "login")
        game.type("")
      end,
      ["200% and back"] = function()
        game.setScale(2)
        game.setScale(1)
      end,
      ["200% and back while closed"] = function()
        game.type("")
        game.setScale(2)
        game.type("")
        game.setScale(1)
      end,
    }) do
      game = openThere()
      game.clickArrow("Maximize")
      game = act(game) or game
      expectEqual("still pushed up after " .. change .. ", " .. name .. at, game.savedWindow(),
        "isOpen true, " .. pushed)
      game.clickArrow("Minimize")
      expectEqual("upper edge after " .. change .. ", " .. name .. at, game.GoblinHubXPTracker:GetTop(), seen)
      if not change:find("200%", 1, true) then
        expectPlace("corner after " .. change .. ", " .. name, game, smallCorner, "isSmall true")
      end
    end

    -- 200% is still on at Minimize. The small window is 122 high then, and may have moved in from the right.
    game = openThere()
    game.clickArrow("Maximize")
    game.setScale(2)
    game.clickArrow("Minimize")
    local higher = math.max(seen, SMALL_AT_200)
    expectEqual("upper edge at 200%, " .. name .. at, game.GoblinHubXPTracker:GetTop(), higher)
    assert(game.GoblinHubXPTracker:GetLeft() <= place[1], "moved to the right" .. at)
    expectEqual("saved at 200%, " .. name .. at, game.savedWindow(),
      "isOpen true, isSmall true" .. (higher > seen and ", top " .. seen or ""))
    game.clickArrow("Maximize")
    expectEqual("upper edge of the large form at 200%, " .. name .. at, game.GoblinHubXPTracker:GetTop(), FULL_AT_200)
    game.setScale(1)
    game.clickArrow("Minimize")
    expectEqual("upper edge at 100% again, " .. name .. at, game.GoblinHubXPTracker:GetTop(), seen)

    game = openThere()
    game.clickArrow("Maximize")
    game.drag(600, 500)
    expectPlace("dragged in between, " .. name, game, "600 500", "isSmall false")
    game.clickArrow("Minimize")
    expectPlace("dragged in between, small, " .. name, game, "600 500", "isSmall true")
  end

  -- Another Text Size, with room for the large form at 100% only, and without any
  for name, steps in pairs({
    ["large at 200%, small at 100%"] = { "Maximize", 2, "Minimize", 1 },
    ["large, 200% and back"] = { "Maximize", 2, 1, "Minimize" },
    ["large, in several steps"] = { "Maximize", 1.5, 2, 1.5, 1, "Minimize" },
    ["small, 200% and back"] = { 2, 1 },
    ["small, in several steps"] = { 1.5, 2, 1.5, 1 },
    ["small, 200% while closed"] = { "close", 2, "open", 1 },
  }) do
    for _, top in ipairs({ SMALL, FULL + 40 }) do
      local game = openAs("small")
      game.drag(rightmost, top)
      for _, step in ipairs(steps) do
        if step == "close" or step == "open" then
          game.type("")
        elseif type(step) == "number" then
          game.setScale(step)
        else
          game.clickArrow(step)
        end
      end
      local what = name .. ", from " .. top .. at
      expectEqual("upper edge, " .. what, game.GoblinHubXPTracker:GetTop(), top)
      expectEqual("saved, " .. what, game.savedWindow(), "isOpen true, isSmall true")
      -- A client that tells the held edge has forgotten the old left one.
      if not tellsHeldEdges then
        expectEqual("left edge, " .. what, game.GoblinHubXPTracker:GetLeft(), rightmost)
      end
    end
  end

  -- The client brings a dragged window back at another corner, while it has no size yet.
  local game = logIn()
  local screen = game.GoblinHubXPTracker.points.CENTER.relativeTo
  game.GoblinHubXPTracker:ClearAllPoints()
  game.GoblinHubXPTracker:SetPoint("BOTTOMLEFT", screen, "BOTTOMLEFT", 500, 200)
  game.GoblinHubXPTracker:SetUserPlaced(true)
  game.type("")
  expectPlace("back at its lower left corner", game, "500 " .. 200 + FULL)
  game.clickArrow("Minimize")
  expectPlace("back at its lower left corner, small", game, "500 " .. 200 + FULL, "isSmall true")

  -- From 200% down to 100%
  game = openAs("small")
  game.setScale(2)
  game.drag(500, SMALL_AT_200)
  game.clickArrow("Maximize")
  expectPlace("Maximize at 200%", game, "500 " .. FULL_AT_200, "isSmall false, top " .. SMALL_AT_200)
  game.setScale(1)
  game.clickArrow("Minimize")
  expectPlace("Minimize after 200%", game, "500 " .. SMALL_AT_200, "isSmall true")

  -- The large window is let go below the lower edge, so it is seen with its upper edge at its own height.
  game = openAs("large")
  game.drag(500, 100)
  game.clickArrow("Minimize")
  expectPlace("large, let go below the edge", game, "500 " .. FULL, "isSmall true")
  game.clickArrow("Maximize")
  expectPlace("large, let go below the edge, large again", game, "500 " .. FULL, "isSmall false")

  -- Dragged, but a damaged file has lost what was saved about the window, or the place of the small one
  for name, state in pairs({ ["a lost table"] = false, ["a damaged field"] = { isOpen = true, top = "84" } }) do
    game = logIn({
      character = { session = newSession(), window = state or nil }, places = { GoblinHubXPTracker = { 500, 400 } },
    }, "login")
    expectPlace("placed by " .. name, game, "500 400")
    expectEqual("large after " .. name .. at, game.GoblinHubXPTracker.height, FULL)
    game.clickArrow("Minimize")
    expectPlace("placed by " .. name .. ", small", game, "500 400", "isSmall true")
    game.clickArrow("Maximize")
    expectPlace("placed by " .. name .. ", large again", game, "500 400", "isSmall false")
  end

  -- With the history right below it, the window covers that when it grows. The history is 304 by 398.
  game = openAs("large")
  game.press("History")
  game.clickArrow("Minimize")
  game.drag(100, 600)
  game.drag(100, 600 - SMALL, game.GoblinHubXPHistory)
  game.clickArrow("Maximize")
  expectPlace("the upper one grows", game, "100 600")
  expectEqual("the lower one stays" .. at, game.corner(game.GoblinHubXPHistory), "100 " .. 600 - SMALL)
  expectEqual("height of the lower one" .. at, game.GoblinHubXPHistory.height, 398)
  expectEqual("the upper one is raised" .. at, game.raised, game.GoblinHubXPTracker)

  -- Never dragged, in line with the history that stands at the lower edge where the window would open. The next opening
  -- finds another place and forgets the old one.
  game = openAs("large")
  game.press("History")
  game.close()
  game.drag(308, 398, game.GoblinHubXPHistory)
  game.type("")
  game.clickArrow("Minimize")
  expectEqual("in line with one at the lower edge" .. at, game.GoblinHubXPTracker:GetTop(), 398)
  game.setScale(2)
  game.clickArrow("Maximize")
  expectEqual("pushed up beside it" .. at, game.savedWindow(), "isOpen true, isSmall false, top 398")
  reopen(game)
  expectEqual("another place" .. at, game.savedWindow(), "isOpen true, isSmall false")
  local corner = game.corner()
  game.clickArrow("Minimize")
  expectEqual("small at the other place" .. at, game.corner(), corner)
end

-- Never dragged: the small form opens where the large one would, alone and beside the history.
for _, beside in ipairs({ "nothing", "the history" }) do
  local at = ", beside: " .. beside
  local game = open()
  local tracker, history = game.GoblinHubXPTracker, game.GoblinHubXPHistory
  if beside == "the history" then game.press("History") end
  local corner, historyCorner = game.corner(), game.corner(history)
  for _ = 1, 2 do
    game.clickArrow("Minimize")
    expectEqual("never dragged, made small" .. at, game.corner(), corner)
    game.type("")
    game.type("")
    expectEqual("never dragged, opened small" .. at, game.corner() .. ", " .. tracker.height, corner .. ", " .. SMALL)
    game.clickArrow("Maximize")
    expectEqual("never dragged, large again" .. at, game.corner() .. ", " .. tracker.height, corner .. ", " .. FULL)
    expectEqual("never dragged, the other one" .. at, game.corner(history), historyCorner)
    expectEqual("never dragged, counted as dragged" .. at, tracker:IsUserPlaced(), false)
  end
end

for _, isSmall in ipairs({ false, true }) do -- after a login, never dragged, in both forms
  local game = newGame({ character = { window = { isOpen = true, isSmall = isSmall } } }, "login")
  expectEqual("left open and never dragged, height", game.GoblinHubXPTracker.height, isSmall and SMALL or FULL)
  expectEqual("left open and never dragged, corner", game.corner(), FIRST_CORNER)
end

-- Reset Position. More about the history: tests/xp_history_test.lua

-- Opens these windows one after the other, each in its own way. names: "xp", "xp history" or "history", for which the
-- tracker is closed again
local function openInOrder(game, names)
  game.type("")
  if names:find("history", 1, true) then game.press("History") end
  if names == "history" then game.close() end
end
-- The upper left corner of each window that is open
local function describeOpen(game)
  local places = {}
  for _, case in ipairs({ { "xp", "GoblinHubXPTracker" }, { "history", "GoblinHubXPHistory" } }) do
    if game[case[2]]:IsShown() then table.insert(places, case[1] .. " " .. game.corner(game[case[2]])) end
  end
  return table.concat(places, ", ")
end
local function expectForgotten(name, game)
  expectEqual(name .. ", moved", game.hasMovedWindow(), false)
  expectEqual(name .. ", counted as dragged", next(game.places()), nil)
end
-- keepsPlacedMark: see addPlaces in tests/own_frames.lua
local function newDragged(saved, keepsPlacedMark)
  local game = newGame(saved)
  game.keepsPlacedMark = keepsPlacedMark
  return game
end

-- Open windows. The history stands where the tracker belongs. It is 304 wide and opens beside the tracker, with the
-- upper edges in line.
for names, expected in pairs({
  ["xp history"] = "xp 308 550.5, history 568 550.5", ["xp"] = "xp 308 550.5",
  ["history"] = "history 16 583", -- alone, because the tracker from which it was opened is closed
}) do
  if names ~= "history" then
    local fresh = newGame()
    openInOrder(fresh, names)
    expectEqual("never dragged, " .. names, describeOpen(fresh), expected)
    expectForgotten("never dragged, " .. names, fresh)
  end
  for _, keepsPlacedMark in ipairs({ false, true }) do
    local at = (", %s, mark %s"):format(names, keepsPlacedMark and "kept" or "not kept")
    local game = newDragged(nil, keepsPlacedMark)
    openInOrder(game, names)
    if names:find("history", 1, true) then game.drag(300, 560, game.GoblinHubXPHistory) end
    if names:find("xp", 1, true) then game.drag(40, 500) end
    expectEqual("moved" .. at, game.hasMovedWindow(), true)
    game.resetPlaces()
    expectEqual("after the reset" .. at, describeOpen(game), expected)
    expectForgotten("after the reset" .. at, game)
    if names ~= "xp" then expectEqual("the last one is raised" .. at, game.raised, game.GoblinHubXPHistory) end

    -- Afterwards nothing comes back. The history is closed after a login.
    for _, arrival in ipairs({ "reload", "login" }) do
      local places, saved = game.places(), game.leave()
      saved.places = places
      game = newGame(saved, arrival)
      expectForgotten("after a " .. arrival .. at, game)
      if not game.isOpen() then game.type("") end
      expectEqual("the tracker after a " .. arrival .. at, describeOpen(game), "xp 308 550.5")
    end
  end
end

-- The tracker that was dragged. form: how it is when the places are reset.
for _, keepsPlacedMark in ipairs({ false, true }) do
  for form, height in pairs({ large = FULL, small = SMALL, ["pushed up"] = FULL }) do
    for _, state in ipairs({ "open", "closed" }) do
      local at = (", %s, %s, mark %s"):format(form, state, keepsPlacedMark and "kept" or "not kept")
      local game = newDragged(nil, keepsPlacedMark)
      local frame = game.GoblinHubXPTracker
      game.type("")
      if form ~= "large" then game.clickArrow("Minimize") end
      game.drag(500, form == "pushed up" and SMALL or 400)
      local saved = "isOpen true"
      if form == "small" then saved = "isOpen true, isSmall true" end
      if form == "pushed up" then
        game.clickArrow("Maximize")
        expectEqual("pushed up" .. at, game.savedWindow(), "isOpen true, isSmall false, top " .. SMALL)
        saved = "isOpen true, isSmall false"
      end
      if state == "closed" then game.type("") end

      expectEqual("moved" .. at, game.hasMovedWindow(), true)
      game.resetPlaces()
      expectForgotten("reset" .. at, game)
      if state == "closed" then
        expectEqual("closed after the reset" .. at, frame:IsShown(), false)
        game.type("")
      end
      expectEqual("after the reset" .. at, game.corner() .. " " .. frame.height, FIRST_CORNER .. " " .. height)
      expectEqual("saved after the reset" .. at, game.savedWindow(), saved)
      expectForgotten("opened after the reset" .. at, game)
      if form == "small" then
        game.clickArrow("Maximize")
        expectEqual("large after the reset" .. at, game.corner(), FIRST_CORNER)
      end
    end
  end
end

do -- the history, dragged and closed
  local game = newGame()
  openInOrder(game, "xp history")
  game.drag(700, 700, game.GoblinHubXPHistory)
  game.press("History")
  game.resetPlaces()
  expectForgotten("the history was closed", game)
  game.press("History")
  expectEqual("the history opened after the reset", describeOpen(game), "xp 308 550.5, history 568 550.5")
end

do -- It stood at the lower edge of the screen when it was 26 lower, without its button. Now it opens above that edge.
  local game = newGame({ places = { GoblinHubXPHistory = { 300, 372 } } })
  openInOrder(game, "xp history")
  expectEqual("the history at the lower edge", game.corner(game.GoblinHubXPHistory), "300 398")
  expectEqual("nothing of it is below the screen", game.GoblinHubXPHistory:GetBottom(), 0)
  expectEqual("it still counts as dragged", game.GoblinHubXPHistory:IsUserPlaced(), true)
end

-- The ground of both windows, which no form, no Text Size, no amount and no closing touches again. If a later client
-- lacks a piece of it, or does not let it have a color, each window opens all the same, and no piece is dark.
for _, case in ipairs({
  {}, { groundLacks = "Bg" }, { groundLacks = "BottomLeft" }, { groundLacks = "BottomRight" },
  { groundLacks = "BottomEdge" }, { groundLacks = "TopSection" }, { failingPiece = "BottomLeft" },
  { failingPiece = "BottomRight" }, { failingPiece = "BottomEdge" }, { failingPiece = "TopSection" },
}) do
  local game = newGame(case)
  game.checkGround()
  openInOrder(game, "xp history")
  game.press("Start")
  game.clickArrow("Minimize")
  game.gain(100)
  game.setScale(2)
  game.clickArrow("Maximize")
  game.press("Pause")
  for _, name in ipairs({ "GoblinHubXPTracker", "GoblinHubXPHistory" }) do
    expectEqual(name .. " is open", game[name]:IsVisible(), true)
    game[name]:Hide()
  end
  game.type("")
  game.checkGround()
end

do -- whether anything was moved, one window after the other
  for _, frame in ipairs({ "GoblinHubXPTracker", "GoblinHubXPHistory" }) do
    local game = newGame()
    openInOrder(game, "xp history")
    expectEqual("moved before a drag", game.hasMovedWindow(), false)
    game.drag(700, 700, game[frame])
    expectEqual("moved after a drag of " .. frame, game.hasMovedWindow(), true)
    game.resetPlaces()
    expectEqual("moved after the reset of " .. frame, game.hasMovedWindow(), false)
    game.drag(700, 700, game[frame])
    expectEqual("moved after another drag of " .. frame, game.hasMovedWindow(), true)
  end
end

print("xp_test: ok")
