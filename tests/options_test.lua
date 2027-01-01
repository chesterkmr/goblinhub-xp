-- Run from the repo root: luajit tests/options_test.lua
-- Loads the files of GoblinHubXP.toc with stand-ins for the bags and the game's functions, opens the page of the addon
-- in the game's options, clicks and points at what is on it, answers its questions, and looks at what it shows and
-- saves and at what becomes of the windows. Also at the ways to the page, and at the tooltips of the small tracker
-- while the game hides their size and while something is dragged. What the TOC lets the game save is copied from one
-- login to the next. The stand-ins stop the test at any global name they do not have.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "xp_frames")
local strict = standIns.strict
local toc = standIns.readToc()

local SCREEN_WIDTH, SCREEN_HEIGHT = 1365, 768
local LETTER_WIDTH = 0.5 -- of the height of the font

-- Of the game's fonts at the normal Text Size
local FONT_HEIGHTS = {
  NumberFontNormalLarge = 16, GameFontNormal = 12, GameFontHighlight = 12, GameFontHighlightOutline = 12,
  GameFontHighlightSmall = 10, GameFontDisable = 12, NumberFontNormalRight = 14,
}

local WINDOWS = { "GoblinHubXPTracker", "GoblinHubXPHistory" }

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

local function expectSameTable(name, before, after)
  if type(before) ~= "table" then return expectEqual(name, after, before) end
  assert(type(after) == "table", name .. " is gone")
  for key, value in pairs(before) do expectSameTable(name .. "." .. tostring(key), value, after[key]) end
  for key in pairs(after) do assert(before[key] ~= nil, name .. "." .. tostring(key) .. " is new") end
end

-- What the game writes to the disk and reads again: other tables with the same values.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, member in pairs(value) do result[key] = copy(member) end
  return result
end

-- A paused session of an hour with 6,000 XP. fields: those that differ.
local function newSession(fields)
  local session = {
    activeSeconds = 3600, kills = 4000, quests = 1500, other = 500, inLevel = 300, level = 20, xp = 500, xpMax = 1000,
    unnamed = 0, named = {},
  }
  for name, value in pairs(fields or {}) do session[name] = value end
  return session
end

-- saved: { account, character }, the two saved tables. arrival: "login", also if left out, or "reload".
-- texts: texts of the client that differ. The character has level 20 with 500 of 1,000 XP.
local function newGame(saved, arrival, texts)
  local game = { sounds = {}, chat = {}, scale = 1 }
  local now = 1000
  local function getTime() return now end
  local after, callBack = standIns.newAfter(getTime)
  local tickers, callbacks = {}, {}
  local xpGlobals, character = standIns.newXPGlobals()
  character.xp = 500

  -- Our own frames, with sizes, places and texts that can be measured

  local created, Own, createFrame = standIns.newFrames(game)
  local uiParent = createFrame()
  uiParent:SetSize(SCREEN_WIDTH, SCREEN_HEIGHT)
  local edgesOf = standIns.addPlaces(game, Own, uiParent)
  local getFontInfo, getLineHeight = standIns.addFonts(Own, FONT_HEIGHTS)
  standIns.addLetters(Own, getLineHeight, LETTER_WIDTH)
  local getTextWidth = Own.GetUnboundedStringWidthForText
  function Own:GetUnboundedStringWidthForText(text)
    return getTextWidth(self, (text:gsub("|4(.-):.-;", "%1"))) -- Of the words in a grammar code only one is shown.
  end
  function Own:SetAtlas(atlas) self.atlas = atlas end
  function Own:SetTextColor(...) self.textColor = table.concat({ ... }, " ") end
  function Own:SetValue(value) self.value = value end
  function Own:SetWordWrap(wraps) self.wraps = wraps end

  local function registerCallback(_, event, func, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][owner] = func
  end
  local function unregisterCallback(_, event, owner)
    assert(callbacks[event][owner], "nothing is registered for " .. event)
    callbacks[event][owner] = nil
  end
  local triggerEvent = standIns.newTrigger(callbacks)

  local function newTicker(_, callback)
    local ticker = {}
    tickers[ticker] = callback
    function ticker.Cancel() tickers[ticker] = nil end
    return ticker
  end

  local gold = { r = 1, g = 0.8, b = 0 }
  local tooltipGlobals, tooltip = standIns.newTooltip(gold)
  local slashCommands, specialFrames = {}, {}
  local mouse = {} -- its place on the screen while the button at the minimap is dragged
  local globals = {
    GetCursorPosition = function() return mouse.x, mouse.y end, IsMouseButtonDown = function() return true end,
    ipairs = ipairs, pairs = pairs, next = next, type = standIns.getType, tonumber = tonumber, table = table,
    math = math, issecretvalue = standIns.isHidden,
    CreateFrame = createFrame, UIParent = uiParent, UISpecialFrames = specialFrames, SlashCmdList = slashCommands,
    GetTime = getTime, GetServerTime = function() return 1797854400 end,
    GetRealZoneText = function() return "Westfall" end, UnitName = function() return "Anna" end,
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
    NORMAL_FONT_COLOR = gold,
    START = "Start", RESET = "Reset", TOTAL = "Total", QUEUED_STATUS_SUSPENDED = "Paused",
    GetMoneyString = tostring, COPPER_PER_SILVER = 100, -- for measuring any row
    ContainerFrameCombinedBags = strict("bag window", { IsVisible = function() return false end }),
    NUM_CONTAINER_FRAMES = 0,
    Enum = strict("Enum", { StatusBarInterpolation = { ExponentialEaseOut = 1 } }),
    NineSliceUtil = { UpdateCornerCropping = function() end },
  }
  local historyGlobals, _, boxes = standIns.newHistoryGlobals(createFrame, game)
  for _, values in ipairs({
    historyGlobals, xpGlobals, tooltipGlobals, standIns.newOptionsGlobals(game, createFrame, uiParent),
    standIns.texts.English, texts or {},
  }) do
    for name, value in pairs(values) do globals[name] = value end
  end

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
  game.fire("PLAYER_ENTERING_WORLD", arrival ~= "reload", arrival == "reload")

  -- Logout or reload. Returns what the game has saved.
  function game.leave()
    game.fire("PLAYER_LOGOUT")
    return {
      account = toc.account.GoblinHubXPDB and copy(globals.GoblinHubXPDB),
      character = toc.character.GoblinHubXPCharacterDB and copy(globals.GoblinHubXPCharacterDB),
    }
  end
  -- The tables themselves
  function game.account() return globals.GoblinHubXPDB end
  function game.character() return globals.GoblinHubXPCharacterDB end

  -- The game around the page

  function game.pass(seconds)
    now = now + seconds
    callBack()
    for _, callback in pairs(copy(tickers)) do callback() end
  end
  function game.setScale(scale)
    game.scale = scale
    triggerEvent(nil, "TextSizeManager.OnTextScaleUpdated", scale)
  end
  -- Whether the page listens to the changes of the two settings of the game that a page can show, and to our Text Size
  function game.isPageListening()
    local page = game.options.page
    local function hears(event) return callbacks[event] ~= nil and callbacks[event][page] ~= nil end
    local isListening = hears("ColorManager.OnColorDataUpdated")
    expectEqual("the page listens to all or to none", hears("colorblindMode"), isListening)
    expectEqual("the page listens to our Text Size", hears("GoblinHubXP.TextSize"), isListening)
    return isListening
  end
  function game.changeColorblindMode() triggerEvent(nil, "colorblindMode") end

  -- The player

  local moveMouse, pointed = standIns.newMouse(), nil
  function game.pointAt(part) -- nil for away from all
    pointed = part
    moveMouse(part)
  end
  function Own:IsMouseOver() return self == pointed end
  game.pointer = standIns.newPointer(created, edgesOf, game.pointAt) -- by its place, where nothing overlaps
  function game.type(text) slashCommands.GOBLINHUBXP(text) end
  -- What the sounds since the last call were
  function game.takeSounds()
    local sounds = table.concat(game.sounds, " ")
    for index = #game.sounds, 1, -1 do game.sounds[index] = nil end
    return sounds
  end
  local function clickButton(button, name)
    assert(button:IsVisible() and not button.isDisabled, name .. " cannot be pressed")
    button.scripts.OnClick(button, "LeftButton", false)
  end
  function game.press(word) -- a button of the tracker
    for _, object in ipairs(created) do
      if object.template == "UIPanelButtonTemplate" and object.text == word
        and object.parent == game.GoblinHubXPTracker.body then
        return clickButton(object, word)
      end
    end
    error("there is no button " .. word)
  end
  -- In the middle of a drag of the button at the minimap: the mouse goes toward this angle.
  function game.dragMinimapButton(angle)
    mouse.x = game.map.x + math.cos(math.rad(angle)) * 300
    mouse.y = game.map.y + math.sin(math.rad(angle)) * 300
    for _, object in ipairs(created) do
      if object.scripts.OnUpdate and object:IsVisible() then object.scripts.OnUpdate(object, 0.016) end
    end
  end
  function game.drag(window, left, top)
    window.scripts.OnDragStart(window, "LeftButton")
    window.points = { TOPLEFT = { relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = left, y = top } }
    window.scripts.OnDragStop(window)
  end
  function game.clickEntry(mouseButton) environment[toc.entry.click]("GoblinHubXP", mouseButton) end -- at the minimap

  -- As the game does it: first its boxes, all at once, then every window in the list for Escape and the options.
  function game.escape()
    local hasAsked = false
    for _, box in pairs(boxes) do hasAsked = box.escape() or hasAsked end
    if hasAsked then return end
    for _, name in ipairs(specialFrames) do game[name]:Hide() end
    if game.options.isOpen() then game.options.close() end
  end

  -- What the windows show

  function game.openWindows()
    local names = {}
    for _, name in ipairs(WINDOWS) do
      if game[name]:IsVisible() then table.insert(names, (name:gsub("^GoblinHubXP", ""))) end
    end
    return table.concat(names, " ")
  end
  -- Left and upper edge of each open window
  function game.places()
    local places = {}
    for _, name in ipairs(WINDOWS) do
      local window = game[name]
      if window:IsVisible() then
        table.insert(places, ("%s %g %g"):format(name:gsub("^GoblinHubXP", ""), window:GetLeft(), window:GetTop()))
      end
    end
    return table.concat(places, ", ")
  end
  -- How high the title of the tracker and a text in one of our fonts are
  function game.textHeights()
    local text = uiParent:CreateFontString(nil, "ARTWORK", "GoblinHubXPFontNormal")
    return ("%g %g"):format((getLineHeight(game.GoblinHubXPTracker.title)), (getLineHeight(text)))
  end
  game.tooltip, game.updateTooltip = tooltip.read, tooltip.update
  -- How large the client makes it from now on, and what of that it hides from addons, see newTooltip
  function game.sizeTooltip(width, height, hides)
    tooltip.width, tooltip.height, tooltip.hides = width, height, hides
  end

  -- The page

  local page = game.options.page

  local function find(what, accepts)
    for _, object in ipairs(created) do
      if accepts(object) then return object end
    end
    error("there is no " .. what)
  end
  local function isIn(object, frame)
    while object ~= nil and object ~= frame do object = rawget(object, "parent") end
    return object ~= nil
  end
  -- label: of the row, "Preview" for that of the sample
  local function rowOf(label)
    return find("row " .. label, function(object)
      return object.font ~= nil and object.text == label and object.parent.parent == page
    end).parent
  end
  local function partOf(label, what, accepts)
    local row = rowOf(label)
    return find(what .. " of " .. label, function(object) return object.parent == row and accepts(object) end)
  end
  function game.label(label) return rowOf(label).label end
  function game.list(label)
    return partOf(label, "list", function(object) return object.template == "SettingsDropdownWithButtonsTemplate" end)
  end
  function game.half(label)
    return partOf(label, "half", function(object) return object.takesMouse and not object.template end)
  end
  function game.box(label)
    return partOf(label, "box", function(object) return object.template == "SettingsCheckboxTemplate" end)
  end
  function game.note(label)
    return partOf(label, "note", function(object) return object.font == "GameFontHighlightSmall" end).text
  end
  function game.button(word)
    return find("button " .. word, function(object)
      return object.template == "UIPanelButtonTemplate" and object.text == word and isIn(object, page)
    end)
  end
  function game.pressPage(word) clickButton(game.button(word), word) end

  -- The switch for the button at the minimap, and the button itself: "on" or "off". Stops if the two differ, if the
  -- switch is gray, or if there is a note beside it.
  function game.readMinimap()
    local box = game.box("Minimap button")
    assert(not box.isDisabled and game.note("Minimap button") == "", "the switch for the button is gray or has a note")
    expectEqual("the switch and the button", box.isChecked, game.GoblinHubXPMinimapButton:IsShown())
    return box.isChecked and "on" or "off"
  end
  -- Where the button stands on the rim, in degrees, 0 is right and 90 up
  function game.minimapAngle()
    local point = game.GoblinHubXPMinimapButton.points.CENTER
    return ("%.1f"):format(math.deg(math.atan2(point.y, point.x)) % 360)
  end

  -- What the page shows, also what it showed last when it is closed
  function game.read()
    return game.list("Text Size").read() .. ", "
      .. (game.button("Reset Position").isDisabled and "gray" or "can be reset")
  end
  -- Of a part of the page: left, top, width and height, from the upper left corner of the page
  function game.measure(object)
    local left, right, top, bottom = edgesOf(object)
    return ("%g %g %g %g"):format(left - page:GetLeft(), page:GetTop() - top, right - left, top - bottom)
  end
  -- Every part of the page that has a place, with its place, and how far down the lowest one reaches. Without the
  -- texts of the sample, which grow with our Text Size.
  function game.measureAll()
    local places, lowest = {}, 0
    for index, object in ipairs(created) do
      if isIn(object.parent, page) and (object.points or object.covers)
        and not (object.font or ""):find("^GoblinHubXPFont") then
        table.insert(places, index .. ": " .. game.measure(object))
        lowest = math.max(lowest, page:GetTop() - select(4, edgesOf(object)))
      end
    end
    return table.concat(places, "\n"), lowest
  end
  function game.textIn(text)
    return find("text " .. text, function(object) return object.text == text and isIn(object, page) end)
  end
  -- What lies in the row of the sample
  function game.childrenOfPreview(accepts)
    local children, row = {}, rowOf("Preview")
    for _, object in ipairs(created) do
      if isIn(object.parent, row) and accepts(object) then table.insert(children, object) end
    end
    return children
  end
  function game.sampleRow() return game.childrenOfPreview(function(object) return object.amount end)[1] end
  -- The name of the sample, its amount, the red part of the color of its gray border, and how high both texts are
  function game.sample()
    local row = game.sampleRow()
    return ("%s, %s, %s, %g %g"):format(row.name.text, row.amount.text, row.border.tint:match("^%S+"),
      (getLineHeight(row.name)), (getLineHeight(row.amount)))
  end

  game.created, game.boxes, game.edgesOf = created, boxes, edgesOf
  return game
end

-- Logs in and opens the page.
local function openPage(...)
  local game = newGame(...)
  game.options.show()
  return game
end

local AT_FIRST = "Same as the game >, gray" -- as game.read() says it
local IN_A_FIGHT = "GoblinHub XP: You can't do that while in combat"

-- The places, written out by hand and never read from the addon. A row looks as on the game's own pages.

do
  local game = openPage()
  local page = game.options.page
  expectEqual("name of the page", game.options.name, "GoblinHub XP")
  expectEqual("a page below it", game.options.rowPage or game.options.gatheringPage, nil)
  expectEqual("the page at first", game.read(), AT_FIRST)
  expectEqual("size of the page", page:GetWidth() .. " " .. page:GetHeight(), "665 601")
  local title = game.textIn("GoblinHub XP")
  expectEqual("font of the name", title.font, "GameFontHighlightHuge")
  expectEqual("place of the name", game.measure(title), ("7 22 %g 20"):format(#"GoblinHub XP" * 20 * LETTER_WIDTH))
  expectEqual("Defaults of the page", game.measure(game.button("Defaults")), "533 16 96 22")
  for _, object in ipairs(game.created) do
    if object.parent == page then
      if object.atlas == "Options_HorizontalDivider" then
        expectEqual("the line of the page", game.measure(object), "17.5 50 630 1")
      end
      assert(object.font ~= "GameFontHighlightLarge", "a heading on a page that has only one part")
    end
  end

  for label, top in pairs({ ["Text Size"] = 62, ["Window positions"] = 159, ["Minimap button"] = 194 }) do
    local text, half = game.label(label), game.half(label)
    expectEqual("font of " .. label, text.font, "GameFontNormal")
    expectEqual("place of " .. label, game.measure(text), ("47 %g 195.5 12"):format(top + 7))
    expectEqual(label .. " wraps", text.wraps, false)
    expectEqual("row " .. label, game.measure(half.parent), ("10 %g 635 26"):format(top))
    expectEqual("half of " .. label, game.measure(half), ("10 %g 237.5 26"):format(top))
    expectEqual("strip of " .. label, game.measure(half.parent.strip), ("0 %g 640 26"):format(top))
    expectEqual("color of the strip of " .. label, half.parent.strip.color, "1 1 1 0.1")
  end
  local list = game.list("Text Size")
  -- 3 above the middle of the row, as on the pages of the game: Blizzard_SettingControls.lua:826
  expectEqual("list of Text Size", game.measure(list.Dropdown), "281 59.5 220 25")
  expectEqual("arrow back of Text Size", game.measure(list.DecrementButton), "250 59.5 26 25")
  expectEqual("arrow forward of Text Size", game.measure(list.IncrementButton), "505 59.5 26 25")
  expectEqual("Reset Position", game.measure(game.button("Reset Position")), "287.5 161 200 22")
  expectEqual("box of the button at the minimap", game.measure(game.box("Minimap button")), "247.5 192.5 30 29")
  expectEqual("the switch at first", game.readMinimap(), "on")

  expectEqual("font of the preview", game.label("Preview").font, "GameFontNormalSmall")
  expectEqual("label of the preview", game.measure(game.label("Preview")), "62 118.5 180.5 10")
  local boxes = game.childrenOfPreview(function(object) return object.template == "TooltipBackdropTemplate" end)
  expectEqual("boxes of the preview", #boxes, 1)
  expectEqual("box of the preview", game.measure(boxes[1]), "250 97 281 53")

  -- "In sight": the page is 601 high.
  local _, lowest = game.measureAll()
  expectEqual("the lowest edge", lowest, 192.5 + 29) -- of the box, which is higher than its row
end

-- What is saved and what the page shows for it

local SIZES = { "Same as the game", "Small", "Medium", "Large", "Extra Large", "Huge", "Gigantic" }
local SIZE_WORDS = { false, "small", "medium", "large", "extraLarge", "huge", "gigantic" } -- false: nothing is saved

local function readSize(index) -- as the list shows it, with its arrows
  return (index > 1 and "< " or "") .. SIZES[index] .. (index < #SIZES and " >" or "")
end

do
  local function expectShown(value, shown)
    local game = openPage({ account = { textSize = value } })
    expectEqual("the page with textSize " .. tostring(value), game.read(), shown .. ", gray")
    game.options.close()
    expectSameTable("saved after looking at textSize " .. tostring(value), value, game.leave().account.textSize)
  end
  for index, word in ipairs(SIZE_WORDS) do expectShown(word or nil, readSize(index)) end
  for _, damaged in ipairs({ "sparkle", 1, true, false, { "large" } }) do expectShown(damaged, readSize(1)) end
end

do -- each choice, with the list and with its arrows. The default saves nothing.
  local game = openPage()
  local list, before = game.list("Text Size"), copy(game.account())
  expectEqual("the entries of Text Size", list.readEntries(), table.concat(SIZES, ", "))
  game.takeSounds()

  local function expectChoice(name, index)
    expectEqual(name .. ", saved", game.account().textSize, SIZE_WORDS[index] or nil)
    expectEqual(name .. ", shown", list.read(), readSize(index))
  end
  for from in ipairs(SIZES) do
    for to in ipairs(SIZES) do
      list.choose(SIZES[from])
      list.choose(SIZES[to])
      expectChoice(("Text Size from %s to %s"):format(SIZES[from], SIZES[to]), to)
    end
  end
  expectEqual("our sounds of Text Size", game.takeSounds(), "") -- the list has its own
  list.choose(SIZES[1])
  expectSameTable("the default of Text Size saves nothing", before, game.account())

  for index = 2, #SIZES do
    list.step(1)
    expectChoice("Text Size, arrow forward", index)
  end
  for index = #SIZES - 1, 1, -1 do
    list.step(-1)
    expectChoice("Text Size, arrow back", index)
  end
  expectSameTable("back at the default of Text Size with the arrow", before, game.account())
end

do -- "Another character"
  local game = openPage({ character = { session = newSession() } })
  game.list("Text Size").choose("Large")
  local saved = game.leave()
  local other = openPage({ account = saved.account })
  expectEqual("the page of another character", other.read(), "< Large >, gray")
  local back = openPage({ account = other.leave().account, character = saved.character })
  expectEqual("the first character again", back.read(), "< Large >, gray")
end

do -- What each choice does, while the page stays open. The title grows half as fast.
  local game = openPage({ character = { session = newSession() } })
  expectEqual("texts at first", game.textHeights(), "12 12")
  game.list("Text Size").choose("Gigantic")
  expectEqual("texts at Gigantic", game.textHeights(), "18 24")
  game.setScale(2)
  expectEqual("texts at Gigantic, the game at 200%", game.textHeights(), "18 24")
  game.list("Text Size").choose("Medium")
  expectEqual("texts at Medium, the game at 200%", game.textHeights(), "12 12")
  game.list("Text Size").choose("Same as the game")
  expectEqual("texts as in the game, which is at 200%", game.textHeights(), "18 24")
end

-- The tooltips and the light strip

local MOVES = "Moves this character's windows back to their default positions."
local NOTHING_MOVED = "You haven't moved any windows."
local EXPLANATIONS = {
  ["Text Size"] = "Sets the text size in the XP tracker and its history. "
    .. '"Same as the game" uses the game\'s Text Scale setting under Accessibility.',
  ["Window positions"] = NOTHING_MOVED,
  ["Minimap button"] = "Puts a button for the XP tracker on the edge of your minimap. You can drag it along the edge."
    .. "\n\nIf this is off, you still find the tracker in the game's addon list at the minimap.",
}
for label, explanation in pairs(EXPLANATIONS) do
  local isSwitch = label == "Minimap button"
  expectEqual("a click on the label " .. label, openPage().half(label).scripts.OnMouseUp ~= nil, isSwitch)
  for _, way in ipairs({ "leaving", "closing the options", "choosing another page" }) do
    local game = openPage()
    local half = game.half(label)
    local control = isSwitch and game.box(label) or label == "Text Size" and game.list(label).Dropdown
      or game.button("Reset Position")
    for name, part in pairs({ ["the label"] = half, ["the control"] = control }) do
      local at = ("%s, %s, %s"):format(label, name, way)
      local strip = rawget(part, "HoverBackground") or half.parent.strip -- the box has one of its own
      game.options.show()
      expectEqual("strip before, " .. at, strip:IsVisible(), false)
      game.pointAt(part)
      local text, place, owner = game.options.readTooltip()
      expectEqual("tooltip, " .. at, text, ("%s (white)\n%s (gold)"):format(label, explanation))
      expectEqual("place of the tooltip, " .. at, place, "ANCHOR_RIGHT -10 0")
      expectEqual("owner of the tooltip, " .. at, owner, half)
      expectEqual("strip, " .. at, strip:IsVisible(), true)
      if way == "leaving" then
        game.pointAt(nil)
      elseif way == "closing the options" then
        game.options.close()
      else
        game.options.showAnother()
      end
      expectEqual("tooltip afterwards, " .. at, game.options.readTooltip(), "")
      expectEqual("strip afterwards, " .. at, strip.shown, false)
      expectEqual("the tooltip of the game, " .. at, game.tooltip(), "")
    end
  end
end
-- None of these tooltips is cut off or pushed over its own row. It stands on the upper edge of its row, and the
-- page begins 98 below the upper edge of the screen. Heights of a tooltip of the game: 10 above and below, 14 for the
-- title, 2 below it, and 12 for a line. The game breaks the lines, here at 230 wide, less than it takes.
for label, top in pairs({ ["Text Size"] = 62, ["Window positions"] = 159, ["Minimap button"] = 194 }) do
  local explanation = label == "Window positions" and MOVES or EXPLANATIONS[label]
  local _, breaks = explanation:gsub("\n", "")
  local lines, width = 1 + breaks, 0
  for word in explanation:gmatch("%S+") do
    if width > 0 and width + (1 + #word) * 12 * LETTER_WIDTH > 230 then lines, width = lines + 1, 0 end
    width = width + (1 + #word) * 12 * LETTER_WIDTH
  end
  assert(36 + lines * 12 <= 98 + top, "no room for the tooltip of " .. label)
end
do
  local game = openPage()
  local button = game.button("Defaults")
  game.pointAt(button)
  local text, place, owner = game.options.readTooltip()
  expectEqual("tooltip of Defaults", text,
    "Defaults (white)\nResets the settings on this page to their defaults. (gold)")
  expectEqual("place of the tooltip of Defaults", place, "ANCHOR_BOTTOM 0 0")
  expectEqual("owner of the tooltip of Defaults", owner, button)
  game.pointAt(nil)
  expectEqual("tooltip of Defaults afterwards", game.options.readTooltip(), "")
  game.pointAt(button)
  game.options.close()
  expectEqual("tooltip of Defaults after closing", game.options.readTooltip(), "")
end

-- The gray button. A window can be dragged while the page is open, and nothing tells the page.
for _, name in ipairs({ "the label", "the button" }) do
  for _, dragged in ipairs(WINDOWS) do
    local at = ("%s, %s"):format(name, dragged)
    local game = openPage({ character = { session = newSession() } })
    game.press("History")
    local button = game.button("Reset Position")
    local part = name == "the label" and game.half("Window positions") or button
    expectEqual("the button at first", button.isDisabled, true)
    game.drag(game[dragged], 700, 600)
    game.pointAt(part)
    expectEqual("the button wakes up, by " .. at, button.isDisabled, false)
    expectEqual("tooltip after a drag, by " .. at, game.options.readTooltip(),
      "Window positions (white)\n" .. MOVES .. " (gold)")
    game.pointAt(nil)
    game.pressPage("Reset Position")
    game.boxes.GOBLINHUBXP_RESET_POSITION.press("Reset")
    expectEqual("the button after the reset", button.isDisabled, true)
    game.pointAt(part)
    expectEqual("tooltip after the reset, by " .. at, game.options.readTooltip(),
      "Window positions (white)\n" .. NOTHING_MOVED .. " (gold)")
  end
end

do -- the words come from the client, ours stay English
  local game = openPage(nil, "login", {
    SETTINGS_DEFAULTS = "Standard", RESET_POSITION = "Position", PREVIEW = "Vorschau",
    HUD_EDIT_MODE_SETTING_DAMAGE_METER_TEXT_SIZE = "Schrift", ACCESSIBILITY_LABEL = "Zugang",
    ACCESSIBILITY_FONT_SIZE_LABEL = "Skala", ACCESSIBILITY_FONT_SIZE_SMALL_LABEL = "Klein",
    ACCESSIBILITY_FONT_SIZE_MEDIUM_LABEL = "Mittel", ACCESSIBILITY_FONT_SIZE_LARGE_LABEL = "Gross",
    ACCESSIBILITY_FONT_SIZE_EXTRA_LARGE_LABEL = "Sehr gross", ACCESSIBILITY_FONT_SIZE_HUGE_LABEL = "Riesig",
    ACCESSIBILITY_FONT_SIZE_GIGANTIC_LABEL = "Gigantisch", QUICKBUTTON_NAME_KILLS = "Todesstöße",
  })
  expectEqual("sizes in another language", game.list("Schrift").readEntries(),
    "Same as the game, Klein, Mittel, Gross, Sehr gross, Riesig, Gigantisch")
  game.pointAt(game.half("Schrift"))
  expectEqual("the tooltip in another language", game.options.readTooltip(), "Schrift (white)\n"
    .. "Sets the text size in the XP tracker and its history. "
    .. '"Same as the game" uses the game\'s Skala setting under Zugang. (gold)')
  for _, text in ipairs({ "Standard", "Position", "Vorschau", "Todesstöße" }) do game.textIn(text) end
end

-- The preview: the row "Kills" of the tracker, "Another size"

do
  local game = openPage()
  local places, row = game.measureAll(), game.sampleRow()
  expectEqual("icon of the sample", row.icon.file, "Interface\\Icons\\INV_Misc_Bone_Skull_02")
  expectEqual("place of the icon", game.measure(row.icon), "264 111.5 24 24")
  expectEqual("fonts of the sample", row.name.font .. " " .. row.amount.font,
    "GoblinHubXPFontNormal GoblinHubXPFontNumber")
  for index, size in ipairs({ 1, 0.8571, 1, 1.1429, 1.4286, 1.7143, 2 }) do
    game.list("Text Size").choose(SIZES[index])
    expectEqual("the sample at " .. SIZES[index], game.sample(),
      ("Kills, 6,150, 0.7, %g %g"):format(12 * size, 14 * size))
    expectEqual("the page at " .. SIZES[index], game.measureAll(), places)
    local _, nameRight, top, bottom = game.edgesOf(row.name)
    local amountLeft, amountRight = game.edgesOf(row.amount)
    expectEqual("right end of the amount at " .. SIZES[index], amountRight - game.options.page:GetLeft(), 517)
    assert(nameRight < amountLeft and top - bottom < 53, "the sample does not fit at " .. SIZES[index])
  end
  game.list("Text Size").choose("Same as the game")
  game.setScale(2)
  expectEqual("the sample with the game at 200%", game.sample(), "Kills, 6,150, 0.7, 24 28")
  expectEqual("the page with the game at 200%", game.measureAll(), places)
  game.changeColorblindMode()
  expectEqual("the sample after colorblind mode", game.sample(), "Kills, 6,150, 0.7, 24 28")

  local parts = game.childrenOfPreview(function() return true end)
  assert(#parts > 3, "the preview is empty")
  for _, object in ipairs(parts) do
    assert(not object.takesMouse and not object.scripts.OnEnter and not object.scripts.OnMouseUp
      and not object.scripts.OnClick, "the preview takes the mouse")
  end
end

do -- a page that is not in sight costs nothing
  local game = newGame()
  expectEqual("the page listens before it was shown", game.isPageListening(), false)
  for _, leave in ipairs({ game.options.close, game.options.showAnother }) do
    game.options.show()
    expectEqual("the page listens while it is shown", game.isPageListening(), true)
    leave()
    expectEqual("the page listens after it was shown", game.isPageListening(), false)
  end
end

-- The tooltips that look for a place with room: while the game hides their size, and while something is dragged. Those
-- of the small tracker, on its number and on its two buttons.

local PARTS = { "number", "playButton", "smallResetButton" }

-- Opens the small tracker with a session, and the history. top: the upper edge of the tracker
local function openSmall(top)
  local game = newGame({ character = { session = newSession(), window = { isOpen = true } } })
  game.press("History")
  standIns.clickArrow(game.GoblinHubXPTracker, "Minimize")
  game.drag(game.GoblinHubXPTracker, 300, top)
  game.drag(game.GoblinHubXPHistory, 700, 760)
  return game
end
local function readAt(game, part)
  game.pointer.move(game.GoblinHubXPTracker[part])
  return game.tooltip()
end
-- Begins a drag of this window. Returns what ends it.
local function pickUp(game, name)
  local window = game[name]
  window.scripts.OnDragStart(window, "LeftButton")
  expectEqual(name .. " follows the mouse", window.isMoving, true)
  return function()
    window.scripts.OnDragStop(window)
    expectEqual(name .. " follows the mouse no more", window.isMoving, false)
  end
end

-- "Hidden size": then each hangs at its first place, whatever room that has, and nothing raises an error. It still goes
-- when the mouse leaves and at a drag, and comes back with the next pointing. hides: what is hidden
for _, hides in ipairs({ "width", "height", "both" }) do
  for top, first in pairs({ [760] = "TOPLEFT at BOTTOMLEFT 4 -4 ", [400] = "BOTTOMLEFT at TOPLEFT 4 6 " }) do
    local game = openSmall(top)
    game.sizeTooltip(1300, 700, hides) -- so large that no place would have room for it
    for _, part in ipairs(PARTS) do
      local name = ("%s, hidden %s, tracker up to %d"):format(part, hides, top)
      local text = readAt(game, part)
      expectEqual("the place at " .. name, text:sub(1, #first), first)
      for _ = 1, 2 do
        game.updateTooltip()
        expectEqual("a moment later at " .. name, game.tooltip(), text)
      end
      game.pointer.leave()
      expectEqual("the mouse has left " .. name, game.tooltip(), "")
      expectEqual("again at " .. name, readAt(game, part), text)
      local letGo = pickUp(game, "GoblinHubXPTracker")
      expectEqual("a drag of " .. name, game.tooltip(), "")
      letGo()
      game.pointer.leave()
      expectEqual("after a drag of " .. name, readAt(game, part):sub(1, #first), first)
      game.pointer.leave()
    end
  end
end

do -- When the client fails at the place, a drag still ends the tooltip.
  local game = openSmall(760)
  game.sizeTooltip({}, {}) -- nothing that a sum takes
  assert(not pcall(readAt, game, "number"), "there was no error")
  assert(game.tooltip() ~= "", "there is no tooltip")
  pickUp(game, "GoblinHubXPTracker")
  expectEqual("a drag after an error", game.tooltip(), "")
end

-- In the middle of a drag the mouse goes on without the window, as at the edge of the screen, and crosses what has a
-- tooltip. None comes before the next pointing after the drag.
for _, dragged in ipairs(WINDOWS) do
  local game = openSmall(760)
  for _, part in ipairs(PARTS) do
    local name = ("%s while %s is dragged"):format(part, dragged)
    local letGo = pickUp(game, dragged)
    expectEqual(name, readAt(game, part), "")
    game.updateTooltip()
    expectEqual(name .. ", a moment later", game.tooltip(), "")
    letGo()
    game.pass(1)
    expectEqual(name .. ", let go", game.tooltip(), "")
    game.pointer.leave()
    assert(readAt(game, part) ~= "", "no tooltip after the drag: " .. name)
    game.pointer.leave()
  end
  -- A window that is closed in the middle of its drag ends it.
  pickUp(game, dragged)
  game[dragged]:Hide()
  if dragged == "GoblinHubXPTracker" then game[dragged]:Show() end
  assert(readAt(game, "number") ~= "", "no tooltip after a window was closed in the middle of a drag")
end

-- "The switch for the button"

do -- "Off and on", with the box and with its label
  local game = openPage({ account = { minimapAngle = 33 } })
  expectEqual("the button at the minimap at first", game.readMinimap(), "on")
  for name, click in pairs({
    ["the box"] = function() game.box("Minimap button"):Click() end,
    ["the label"] = function()
      local half = game.half("Minimap button")
      half.scripts.OnMouseUp(half, "LeftButton")
    end,
  }) do
    game.takeSounds()
    click()
    expectEqual("switched off by " .. name, game.readMinimap(), "off")
    expectEqual("saved, switched off by " .. name, game.account().minimapButton, false)
    expectEqual("sound, switched off by " .. name, game.takeSounds(), "off")
    click()
    expectEqual("switched on by " .. name, game.readMinimap(), "on")
    expectEqual("saved, switched on by " .. name, game.account().minimapButton, nil)
    expectEqual("sound, switched on by " .. name, game.takeSounds(), "on")
    expectEqual("its place, switched off and on by " .. name, game.minimapAngle(), "33.0")
  end

  -- For all characters, and after a login and a reload
  game.box("Minimap button"):Click()
  local account = game.leave().account
  for _, arrival in ipairs({ "login", "reload" }) do
    local other = newGame({ account = account }, arrival)
    expectEqual("the button of another character after a " .. arrival, other.GoblinHubXPMinimapButton:IsVisible(),
      false)
    other.options.show()
    expectEqual("the switch of another character after a " .. arrival, other.readMinimap(), "off")
    other.box("Minimap button"):Click()
    expectEqual("the place for another character after a " .. arrival, other.minimapAngle(), "33.0")
  end
end
for _, damaged in ipairs({ true, 0, "off", {} }) do
  local game = openPage({ account = { minimapButton = damaged } })
  expectEqual("the switch with " .. tostring(damaged), game.readMinimap(), "on")
end

do -- in a fight, and without a window that was moved
  local game = openPage()
  game.options.isInFight = true
  game.box("Minimap button"):Click()
  expectEqual("switched off in a fight", game.readMinimap(), "off")
  game.box("Minimap button"):Click()
  local button = game.GoblinHubXPMinimapButton
  button.scripts.OnMouseDown(button, "LeftButton")
  button.scripts.OnDragStart(button, "LeftButton")
  game.dragMinimapButton(200)
  button.scripts.OnDragStop(button)
  expectEqual("dragged", game.minimapAngle(), "200.0")
  game.pointAt(game.half("Window positions"))
  expectEqual("Reset Position after the button was dragged", game.button("Reset Position").isDisabled, true)
end

-- The questions

local RESET_TEXT = "Reset the window positions?\n\nThe XP tracker and its history go back to their default positions."
local DEFAULTS_TEXT = "Reset the settings on this page?\n\nWindow positions, the place of the minimap button, "
  .. "the session and the history are kept."
-- By the word on the button that asks
local QUESTIONS = {
  ["Reset Position"] = { "GOBLINHUBXP_RESET_POSITION", RESET_TEXT },
  Defaults = { "GOBLINHUBXP_DEFAULTS", DEFAULTS_TEXT },
}

-- A player who has changed everything: the Text Size, the place of the tracker, and the button at the minimap, which
-- was dragged and is off, with a session and a history
-- isOpen: whether the tracker is open
local function openChanged(isOpen)
  local game = openPage({
    account = {
      textSize = "gigantic", minimapButton = false, minimapAngle = 33,
      history = { {
        startedAt = 1797854400, zone = "Westfall", character = "Berta", seconds = 3600, kills = 5000, quests = 1000,
        other = 0, startLevel = 14, level = 15,
      } },
    },
    character = { session = newSession(), window = { isOpen = true, isSmall = true } },
  })
  game.drag(game.GoblinHubXPTracker, 700, 600)
  if not isOpen then game.type("") end
  game.options.show()
  game.pointAt(game.half("Window positions"))
  game.pointAt(nil)
  game.takeSounds()
  return game
end
-- Every open question
local function readQuestions(game)
  local texts = {}
  for name, question in pairs(QUESTIONS) do
    if game.boxes[question[1] ].isOpen then
      expectEqual("the text of " .. name, game.boxes[question[1] ].text, question[2])
      table.insert(texts, name)
    end
  end
  assert(#texts <= 1, "two questions of the page at once")
  return texts[1] or ""
end

for name, case in pairs(QUESTIONS) do
  local game = openChanged(true)
  local before, places, windows = game.read(), game.places(), game.openWindows()
  local account, character = copy(game.account()), copy(game.character())
  local box = game.boxes[case[1] ]
  for count, answer in ipairs({ "Cancel", "Escape", "closing", "another page", "Cancel" }) do
    game.options.show()
    game.pressPage(name) -- it asks every time
    expectEqual("the question of " .. name, readQuestions(game), name)
    expectEqual("how often it asked, " .. name, box.count, count)
    expectEqual("nothing has happened yet, " .. name, game.read(), before)
    if answer == "Cancel" then
      box.press("Cancel")
      expectEqual("the options after Cancel, " .. name, game.options.isOpen(), true)
    elseif answer == "Escape" then
      game.escape()
      expectEqual("the options after the first Escape, " .. name, game.options.isOpen(), true)
    elseif answer == "closing" then
      game.options.close()
    else
      game.options.showAnother()
    end
    expectEqual(("the question of %s after %s"):format(name, answer), readQuestions(game), "")
    expectEqual(("the page of %s after %s"):format(name, answer), game.read(), before)
    expectEqual(("the places of %s after %s"):format(name, answer), game.places(), places)
    expectEqual(("the windows of %s after %s"):format(name, answer), game.openWindows(), windows)
    expectSameTable(("account, %s, %s"):format(name, answer), account, game.account())
    expectSameTable(("character, %s, %s"):format(name, answer), character, game.character())
  end

  local question = box.question
  expectEqual("buttons of " .. name, question.button1 .. " " .. question.button2, "Reset Cancel")
  expectEqual("a third button of " .. name, question.button3, nil)
  expectEqual("time limit of " .. name, question.timeout, 0)
  expectEqual("while dead, " .. name, question.whileDead, true)
  -- It takes the mouse and the keys of the whole screen, also in a fight.
  for _, flag in ipairs({ "fullScreenCover", "exclusive", "multiple" }) do
    expectEqual(flag .. " of " .. name, question[flag], nil)
  end
  expectEqual("with a gamepad it answers at once, " .. name, question.skipGamepadAutoFocus, nil) -- it deletes nothing

  -- "Both questions"
  local other = name == "Defaults" and "Reset Position" or "Defaults"
  for _, word in ipairs({ name, other, name }) do
    game.pressPage(word)
    expectEqual("the question after both buttons", readQuestions(game), word)
  end
  expectSameTable("account after both buttons", account, game.account())
end

-- "Defaults keep the sessions": confirmed on the page, and as the game does it for "All Settings", on the page, on
-- another one, with the options closed, and in a fight. It has asked by then.
for name, act in pairs({
  Confirmed = function(game)
    game.pressPage("Defaults")
    expectEqual("answer of the box", game.boxes.GOBLINHUBXP_DEFAULTS.press("Reset"), nil)
    expectEqual("the question after Reset", readQuestions(game), "")
  end,
  ["All Settings"] = function(game) game.options.resetAll() end,
  ["All Settings on another page"] = function(game)
    game.options.showAnother()
    game.options.resetAll()
  end,
  ["All Settings with the options closed"] = function(game)
    game.options.close()
    game.options.resetAll()
  end,
  ["All Settings in a fight"] = function(game)
    game.options.isInFight = true
    game.options.resetAll()
  end,
}) do
  for _, isOpen in ipairs({ true, false }) do
    local at = name .. (isOpen and ", open before" or ", closed before")
    local game = openChanged(isOpen)
    expectEqual("the page before, " .. at, game.read(), "< Gigantic, can be reset")
    local account, character = game.account(), game.character()
    -- What has to stay, also the tables themselves
    local function listKept()
      return { history = account.history, session = character.session, window = character.window }
    end
    local kept, places = listKept(), game.places()
    local contents = copy(kept)

    act(game)
    expectEqual("questions, " .. at, game.boxes.GOBLINHUBXP_DEFAULTS.count, name == "Confirmed" and 1 or 0)
    expectEqual("sounds, " .. at, game.takeSounds(), "")
    expectEqual("textSize after " .. at, account.textSize, nil)
    expectEqual("minimapButton after " .. at, account.minimapButton, nil)
    expectEqual("minimapAngle after " .. at, account.minimapAngle, 33)
    expectEqual("the button at the minimap after " .. at, game.GoblinHubXPMinimapButton:IsVisible(), true)
    expectEqual("its place after " .. at, game.minimapAngle(), "33.0")
    local left = listKept()
    for field, value in pairs(kept) do
      assert(left[field] == value, field .. " is another table after " .. at)
      expectSameTable(field .. " after " .. at, contents[field], value)
    end
    expectEqual("windows after " .. at, game.openWindows(), isOpen and "Tracker" or "")
    expectEqual("places after " .. at, game.places(), places)
    game.options.show()
    expectEqual("the page after " .. at, game.read(), "Same as the game >, can be reset")
    expectEqual("the switch after " .. at, game.readMinimap(), "on")
    if not isOpen then game.type("") end -- which measures it anew
    expectEqual("the texts after " .. at, game.textHeights(), "12 12")
  end
end

do -- "Open windows" with another text size: both are larger at once and stay where they are
  local game = openPage({ character = { session = newSession(), window = { isOpen = true } } })
  game.press("History")
  local function measureAll()
    local sizes = {}
    for index, name in ipairs(WINDOWS) do
      local window = game[name]
      assert(window:IsVisible(), name .. " is closed")
      sizes[index] = { height = window:GetHeight(), left = window:GetLeft(), top = window:GetTop() }
    end
    return sizes
  end
  local before = measureAll()
  game.list("Text Size").choose("Gigantic")
  for index, size in ipairs(measureAll()) do
    local name = WINDOWS[index]
    assert(size.height > before[index].height, name .. " is not larger with the largest text")
    expectEqual("left edge with the largest text, " .. name, size.left, before[index].left)
    expectEqual("upper edge with the largest text, " .. name, size.top, math.max(before[index].top, size.height))
  end
  game.list("Text Size").choose("Same as the game")
  for index, size in ipairs(measureAll()) do
    expectEqual("height with the game's text again, " .. WINDOWS[index], size.height, before[index].height)
  end
end

do -- "All Settings" when nothing was ever chosen, and the page was never shown
  local game = newGame({ character = { session = newSession() } })
  local account, character, places = copy(game.account()), copy(game.character()), game.places()
  game.options.resetAll()
  expectSameTable("account after nothing to reset", account, game.account())
  expectSameTable("character after nothing to reset", character, game.character())
  expectEqual("places after nothing to reset", game.places(), places)
end

do -- Reset Position, confirmed, with both windows dragged and open. The button at the minimap stays as it is.
  local game = openPage({ account = { minimapButton = false, minimapAngle = 33 },
    character = { session = newSession(), window = { isOpen = true } } })
  game.press("History")
  local first = game.places()
  for index, name in ipairs(WINDOWS) do game.drag(game[name], 100 * index, 760 - 50 * index) end
  assert(game.places() ~= first, "the windows have not moved")
  game.list("Text Size").choose("Medium")
  game.pressPage("Reset Position")
  game.boxes.GOBLINHUBXP_RESET_POSITION.press("Reset")
  expectEqual("the question after its Reset", readQuestions(game), "")
  expectEqual("the places after the reset", game.places(), first)
  expectEqual("the page after the reset", game.read(), "< Medium >, gray")
  expectEqual("the switch after the reset", game.readMinimap(), "off")
  expectEqual("saved place of the button after the reset", game.account().minimapAngle, 33)
end

-- The ways to the page

for name, go in pairs({
  ["By command"] = function(game) game.type("options") end,
  ["By command, in capitals"] = function(game) game.type("OPTIONS") end,
  ["Right-click"] = function(game) game.clickEntry("RightButton") end,
}) do
  local function newPlayer()
    return newGame({ character = { session = newSession(), window = { isOpen = true } } })
  end
  local game = newPlayer()
  local page, windows = game.options.page, game.openWindows()
  go(game)
  expectEqual(name .. ", the page", page:IsVisible(), true)
  expectEqual(name .. ", the chat", #game.chat, 0)
  expectEqual(name .. ", the other windows", game.openWindows(), windows)
  expectEqual(name .. ", our sounds", game.takeSounds(), "")
  go(game)
  expectEqual(name .. ", twice", page:IsVisible(), true)

  -- "In a fight": also with the options closed again, at another page, and never opened
  for state, prepare in pairs({
    ["closed"] = function() game.options.close() end,
    ["at another page"] = function() game.options.showAnother() end,
    ["never opened"] = function() end,
  }) do
    game = newPlayer()
    page = game.options.page
    if state ~= "never opened" then go(game) end
    prepare()
    local isOpen = game.options.isOpen()
    game.options.isInFight = true
    go(game)
    expectEqual(("%s in a fight, %s, the chat"):format(name, state), table.concat(game.chat, "\n"), IN_A_FIGHT)
    expectEqual(("%s in a fight, %s"):format(name, state), page:IsVisible(), false)
    game.options.isInFight = false
    game.fire("PLAYER_REGEN_ENABLED")
    game.pass(60)
    expectEqual(("%s after a fight, %s"):format(name, state), page:IsVisible(), false)
    expectEqual(("%s after a fight, %s, the options"):format(name, state), game.options.isOpen(), isOpen)
    expectEqual(("%s after a fight, %s, lines"):format(name, state), #game.chat, 1)
    go(game)
    expectEqual(("%s after a fight, asked again, %s"):format(name, state), page:IsVisible(), true)
  end
end

-- "A fight starts while the page is open", and "A fight starts" with a question
do
  local game = openPage({ character = { session = newSession({ runningSince = 7 }) } }, "reload")
  local first = game.places()
  game.options.isInFight = true
  game.fire("PLAYER_REGEN_DISABLED")
  game.pass(1)
  expectEqual("the page in a fight", game.options.page:IsVisible(), true)
  game.list("Text Size").step(1)
  expectEqual("choices in a fight", game.read(), "< Small >, gray")
  game.pressPage("Defaults")
  game.boxes.GOBLINHUBXP_DEFAULTS.press("Reset")
  expectEqual("Defaults in a fight", game.read(), AT_FIRST)
  game.drag(game.GoblinHubXPTracker, 700, 600)
  game.pointAt(game.half("Window positions"))
  game.pressPage("Reset Position")
  game.boxes.GOBLINHUBXP_RESET_POSITION.press("Reset")
  expectEqual("Reset Position in a fight", game.places(), first)

  game.options.isInFight = false
  for name, question in pairs(QUESTIONS) do
    for _, answer in ipairs({ "Cancel", "Reset" }) do
      game.drag(game.GoblinHubXPTracker, 700, 600)
      game.pointAt(game.half("Window positions"))
      game.pressPage(name)
      game.options.isInFight = true
      game.fire("PLAYER_REGEN_DISABLED")
      expectEqual("the question when a fight starts", readQuestions(game), name)
      game.boxes[question[1] ].press(answer)
      expectEqual("the question after an answer in a fight", readQuestions(game), "")
      game.options.isInFight = false
    end
  end
  expectEqual("the chat after all that", #game.chat, 0)
end

-- The choice is kept.
for _, arrival in ipairs({ "login", "reload" }) do
  local game = openPage()
  game.list("Text Size").step(1)
  expectEqual("choices before the login", game.read(), "< Small >, gray")
  game = openPage(game.leave(), arrival)
  expectEqual("choices after the login", game.read(), "< Small >, gray")
end

-- "A clean start": what a login without any saved data leaves behind
for _, arrival in ipairs({ "login", "reload" }) do
  local saved = newGame(nil, arrival).leave()
  expectSameTable("the account at first", { history = {} }, saved.account)
  expectSameTable("the character at first", { window = { isOpen = false } }, saved.character)
end

-- A player who touches nothing keeps everything.

for name, change in pairs({
  ["open"] = function() end,
  ["closed"] = function(character) character.window.isOpen = false end,
  ["running"] = function(character) character.session.runningSince = 7 end,
  ["no session"] = function(character) character.session = nil end,
  ["nothing about the window"] = function(character) character.window = nil end,
}) do
  for _, arrival in ipairs({ "login", "reload" }) do
    local account = {
      history = {
        { startedAt = 1797854400, zone = "Felwood", character = "Anna", seconds = 3600, kills = 5000, quests = 10,
          other = 0, startLevel = 50, level = 51 },
        { startedAt = 1797854000, character = "Berta", seconds = 60.5, kills = 7, quests = 0, other = 0, level = 20 },
      },
    }
    local character = { session = newSession(), window = { isOpen = true, isSmall = true } }
    change(character)
    local saved = { account = account, character = character }
    local at = ("%s, %s"):format(name, arrival)

    local game = newGame(saved, arrival)
    game.options.show()
    for label in pairs(EXPLANATIONS) do game.pointAt(game.half(label)) end
    game.pointAt(nil)
    game.pressPage("Defaults")
    game.boxes.GOBLINHUBXP_DEFAULTS.press("Cancel")
    game.options.close()
    local left = game.leave()
    -- What the login itself changes, such as pausing a session, is the same without the page.
    expectSameTable("saved without the page, " .. at, newGame(saved, arrival).leave(), left)
    expectSameTable("the account, " .. at, account, left.account)
    if name ~= "running" and name ~= "nothing about the window" then
      expectSameTable("the character, " .. at, character, left.character)
    end
  end
end

print("options_test: ok")
