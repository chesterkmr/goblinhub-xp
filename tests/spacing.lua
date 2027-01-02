-- This file is the same in all our addons that have it.
--
-- For the tests that see to it that nothing collides in a tracker or a history: what these windows are made of, how
-- wide the player sees each text, and the least distance between each two parts. All numbers are written out here, and
-- how wide digits, coins and letters are was measured in screenshots. Never take one of them from the addon: a wrong
-- number there has to be found here.
-- Not a test of its own. A test gives its texts their width with addTexts, sets spacing.case for each case, has the
-- parts of a window compared with measure, and calls expectNoFaults at its end. The table that it hands over as game
-- needs created and getLineHeight, both from own_frames.lua, and getLines, which addTexts returns.

local spacing = {
  caseCount = 0,
  case = nil, -- what is played at the moment: { language, size, isColorblind, what }
}

local TOLERANCE = 0.05
local MIDDLE_TOLERANCE = 0.5 -- of the time, because its box is rounded up

-- The least distances. By the kinds of two parts, wherever they stand:
local NEAR = {
  ["number play"] = 8, ["play time"] = 12, ["paused time"] = 8,
  ["play secondWord"] = 8, ["play secondSum"] = 8, -- the line "Auction" is beside the button too
  ["play words"] = 8, ["play wordsSum"] = 8, -- and what stands in the place of the number
  -- Reset in the small form, at the other end, and the X and the arrow above it
  ["number smallReset"] = 11, ["smallReset words"] = 11, ["smallReset wordsSum"] = 11, ["perHour smallReset"] = 11,
  ["paused smallReset"] = 8, ["corner smallReset"] = 9,
  ["main reset"] = 8, ["history reset"] = 16, ["history main"] = 16,
  ["icon icon"] = 4, ["listIcon listIcon"] = 4,
  ["X amount"] = 1.9, ["X bar"] = 2, ["X fact"] = 10,
  -- The button that deletes all sessions of a history: to the frame of the line above it, whose art ends 4 higher, and
  -- to what is left out
  ["clear thinLine"] = 4, ["clear note"] = 21,
  ["bar inBar"] = -math.huge, -- this word lies on the bar
  ["bar piece"] = -math.huge, ["inBar piece"] = -math.huge, -- and on its pieces
  ["head headSum"] = 6, -- from a sum on top of the list at a piece to the head of its column, which stands below it
  -- In a tracker that shows a saved session: from its number to "per hour", from its place to the lines above and below
  -- it, from the bar to its facts, and between what the present session does and the button beside that
  ["number perHour"] = 5,
  ["number place"] = 6, ["perHour place"] = 6, ["place secondSum"] = 6, ["place secondWord"] = 6, ["bar place"] = 6,
  ["note place"] = 6, ["bar savedFact"] = 6,
  ["placeSign secondSum"] = 1.7, ["placeSign secondWord"] = 1.7, -- its sign to the line "Auction" above it
  ["current state"] = 3, ["history state"] = 16, ["current history"] = 16,
}
-- by their kinds, if both stand in one line:
local BESIDE = {
  ["amount name"] = 16, ["amount zoneSign"] = 16, ["amount amount"] = 8, ["icon name"] = 8,
  -- In the list of loot: from the time to the icon, to the name, from name and count to the value, and between the
  -- columns "Vendor" and "Auction" with their heads
  ["listIcon lootTime"] = 10, ["listIcon listName"] = 6, ["listName value"] = 12, ["count value"] = 12,
  ["value value"] = 16, ["head head"] = 16,
  -- "3 new" above the list: from its arrow to its text, and to the first head as from a name to its value
  ["arrow newWord"] = 5, ["head newWord"] = 12,
  -- On top of the list at a piece of a bar: from its plate to the name, from the share to the first sum, and to the
  -- second one
  ["plate rarity"] = 6, ["headSum share"] = 16, ["headSum headSum"] = 16,
}
-- the same, but times the Text Size: from the word "Auction" to its sum in the line below the number, from a sum to
-- "per hour", in the list of loot from a name to its count, and on top of the list at a piece from its name to the
-- share
local BESIDE_TIMES_SIZE = {
  ["secondSum secondWord"] = 6, ["perHour wordsSum"] = 6, ["count listName"] = 4, ["rarity share"] = 8,
}
local SCALES = { small = 0.8571, medium = 1, large = 1.1429, extraLarge = 1.4286, huge = 1.7143, gigantic = 2 }
spacing.SCALES = SCALES -- by the word for each Text Size
-- and in two lines, one above the other:
local LINE_TO_LINE = 3
-- from a text or a sum to a picture that does not stand in its line: the sign of a dungeon with its dark rim, the
-- yellow one with its clear corners, and an arrow of the scroll bar
local TEXT_TO = { zoneSign = 1.8, placeSign = 1.8, yellowSign = 0.9, arrow = 5 }
-- Any other two parts must not touch, and nothing stands out over the end of the content.

-- What the player sees. A sum with letters of 15: how wide digits, blanks and coins are, a coin with the gap before and
-- behind it. The client tells 1.4 less for each coin and draws the middle of the sum 2 further right. The last coin
-- ends .85 before the end of the sum: 17.75 - 4.1 - 12.8.
local SUM_TEXT, DIGIT, BLANK, COIN, COIN_MARGIN = 15, 7.5, 4.1, 17.75, 0.85
local NOT_TOLD, SHIFT = 1.4, 2
local UNITS = { g = 7.5, s = 6.8, c = 6.8 }
local OTHER_IN_SUM = 0.9 -- of the letters below, because these three are that much narrower
-- Gold and white texts: how wide each letter is, in thousandths of the height, and 580 for all others. They are a tenth
-- wider than that, words in capitals 3 in a hundred.
local LETTERS = {
  [" "] = 278, ['"'] = 355, ["'"] = 191, ["("] = 333, [")"] = 333, [","] = 278, ["-"] = 333, ["."] = 278, [":"] = 278,
  ["/"] = 278,
  A = 667, B = 667, C = 722, D = 722, E = 667, F = 611, G = 778, H = 722, I = 278, J = 500, K = 667, L = 556, M = 833,
  N = 722, O = 778, P = 667, Q = 778, R = 722, S = 667, T = 611, U = 722, V = 667, W = 944, X = 667, Y = 667, Z = 611,
  c = 500, f = 278, i = 222, j = 222, k = 500, l = 222, m = 833, r = 333, s = 500, t = 278, v = 500, w = 722, x = 500,
  y = 500, z = 500,
}
local OTHER_LETTER = 580
-- How far they reach from the middle of their line, in parts of their height. Letters of a sum count as digits.
local TEXT_ABOVE, TEXT_BELOW, TAIL_BELOW, DIGIT_REACH, COIN_REACH = 0.29, 0.43, 0.63, 0.36, 0.4
local TAILS = {}
for letter in ("g j p q y д р у ф ц щ"):gmatch("%S+") do TAILS[letter] = true end

-- Pictures. The arrows of a scroll bar are 17 by 11 and stand on the middle of its bar, which is 8 wide. X and arrow of
-- a window are as large as their frame less 4 on each side, because the client itself lets a title reach that far in.
local ARROW_WIDTH, ARROW_HEIGHT, SCROLL_BAR_WIDTH, CORNER_MARGIN = 17, 11, 8, 4
local BAR_BOX_MARGIN = 7 -- above and below the bar of a tracker, which is 15 high in a box of 29
local LEAST_PIECE = 12 -- how wide a piece of it is that answers to the mouse
local BAR_ART = 2 -- how far the art of a bar in a history reaches beyond it

local LETTER = "[%z\1-\127\194-\244][\128-\191]*"
local BLANKS = { [" "] = true, [","] = true, ["."] = true, [":"] = true, ["-"] = true }

local words, sums = {}, {} -- what is known of a text by now
-- Both return { width, hasTail, coins }, the width with letters of 1.
local function measureWord(text)
  if not words[text] then
    local width, hasTail = 0, false
    for letter in text:gsub("|4(.-):.-;", "%1"):gmatch(LETTER) do
      width = width + (LETTERS[letter] or OTHER_LETTER)
      hasTail = hasTail or TAILS[letter] ~= nil
    end
    words[text] = { width = width / 1000 * (text:find("^%u+$") and 1.03 or 1.1), hasTail = hasTail, coins = 0 }
  end
  return words[text]
end
local function measureSum(text)
  if not sums[text] then
    local width = 0
    local rest, coins = text:gsub("|4(.-):.-;", "%1"):gsub("|T.-|t", "*")
    for letter in rest:gmatch(LETTER) do
      width = width + (letter == "*" and COIN or BLANKS[letter] and BLANK or letter:find("%d") and DIGIT
        or UNITS[letter] or (LETTERS[letter] or OTHER_LETTER) / 1000 * OTHER_IN_SUM * SUM_TEXT)
    end
    sums[text] = { width = width / SUM_TEXT, coins = coins }
  end
  return sums[text]
end

-- Of the game's fonts at the normal Text Size
spacing.FONT_HEIGHTS = {
  NumberFontNormalLarge = 16, GameFontNormal = 12, GameFontHighlight = 12, GameFontHighlightOutline = 12,
  GameFontHighlightSmall = 10, GameFontDisable = 12, NumberFontNormalRight = 14,
}
local IS_SUM = { NumberFontNormalLarge = true, GoblinHubXPFontNumber = true }

-- The words of the client from its dump, GlobalStrings/<language>.lua. zones: names that are as long as the longest of
-- the game: an open zone, a dungeon, and one behind which the sign of a dungeon stands. items: made up, a short name
-- and one that is too long for its place
spacing.LANGUAGES = {
  { name = "English", separator = ",", units = { "g", "s", "c" },
    zones = { "Eastern Plaguelands", "The Temple of Atal'Hakkar", "Stranglethorn Vale" },
    items = { "Egg", "Pattern: Flowing Gloves of the Gray Eagle" },
    texts = {} }, -- those of the stand-ins
  { name = "German", separator = ".", units = { "G", "S", "K" },
    zones = { "Östliche Pestländer", "Der Tempel von Atal'Hakkar", "Schlingendorntal" },
    items = { "Ei", "Muster: Fließende Handschuhe des Königsadlers" },
    texts = {
      ITEM_UNSELLABLE = "Kein Verkaufspreis", SEARCH_LOADING_TEXT = "Lade...", BATTLE_PET_SOURCE_3 = "Händler",
      RESET = "Zurücksetzen", HISTORY = "Geschichte", BACK = "Zurück", ITEMS = "Gegenstände", TOTAL = "Gesamt",
      SELL_PRICE = "Verkaufspreis", RETRIEVING_ITEM_INFO = "Frage Gegenstandsinformationen ab",
      QUEUED_STATUS_SUSPENDED = "Pausiert", INCOMPLETE = "Unvollständig", UNKNOWN = "Unbekannt",
      COVENANT_MISSIONS_XP_TO_LEVEL = "Bis zur nächsten Stufe", TUTORIAL_TITLE26 = "Erholt",
      QUICKBUTTON_NAME_KILLS = "Todesstöße", OTHER = "Anderes", GUILD_RECRUITMENT_MAXLEVEL = "Maximale Stufe",
      HOURS_ABBR = "%d |4Std.:Std.;", MINUTES_ABBR = "%d |4Min.:Min.;", LESS_THAN_ONE_MINUTE = "< 1 Minute",
      UNIT_LEVEL_TEMPLATE = "Stufe %d", MEETINGSTONE_LEVEL = "Stufe %d-%d", -- "%1$d-%2$d", which only the client reads
    } },
  { name = "Russian", separator = "", units = { "з", "с", "м" },
    zones = { "Восточные Чумные земли", "Храм Атал'Хаккара", "Тернистая долина" },
    items = { "Яйцо", "Выкройка: струящиеся перчатки серого орла" },
    texts = {
      ITEM_UNSELLABLE = "Не для продажи", SEARCH_LOADING_TEXT = "Идет загрузка...", BATTLE_PET_SOURCE_3 = "Торговец",
      START = "Начало", RESET = "Сброс", HISTORY = "История", BACK = "Назад", ITEMS = "Предметы", TOTAL = "Всего",
      SELL_PRICE = "Цена продажи", RETRIEVING_ITEM_INFO = "Получение сведений о предмете",
      QUEUED_STATUS_SUSPENDED = "Пауза", INCOMPLETE = "Не завершено", UNKNOWN = "Неизвестно",
      COVENANT_MISSIONS_XP_TO_LEVEL = "Следующий уровень", TUTORIAL_TITLE26 = "Отдохнувший",
      QUICKBUTTON_NAME_KILLS = "Убийства", QUESTS_LABEL = "Задания", OTHER = "Другое",
      GUILD_RECRUITMENT_MAXLEVEL = "Максимальный уровень", HOURS_ABBR = "%d ч.", MINUTES_ABBR = "%d мин.",
      LESS_THAN_ONE_MINUTE = "< 1 минуты", UNIT_LEVEL_TEMPLATE = "%d-й уровень", MEETINGSTONE_LEVEL = "Уровень: %d-%d",
    } },
}

-- Gives texts and sums the width that the client tells of them. A text with a width of its own wraps between its words,
-- or is cut there.
-- Own: the methods from newFrames of own_frames.lua. getLineHeight: from addFonts, which needs FONT_HEIGHTS.
-- Returns what tells how many lines a text has, and how wide the widest of them is, nil for one without a width.
function spacing.addTexts(Own, getLineHeight)
  function Own:SetWordWrap(wraps) self.staysInLine = not wraps end
  -- With 0 a text is as wide as its words again: Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.lua:481
  function Own:SetWidth(width) self.width = not (self.font and width == 0) and width or nil end
  local function getLines(text)
    local height, lines, right, widest = getLineHeight(text), 1, 0, 0
    if not text.width then return 1 end
    if text.staysInLine then return 1, math.min(measureWord(text.text).width * height, text.width) end
    for word in (text.text or ""):gmatch("%S+") do
      local width = measureWord(word).width * height
      local blank = right > 0 and LETTERS[" "] / 1000 * 1.1 * height or 0
      if right > 0 and right + blank + width > text.width then lines, right, blank = lines + 1, 0, 0 end
      right = right + blank + width
      widest = math.max(widest, right)
    end
    return lines, widest
  end
  function Own:GetStringHeight() return getLines(self) * getLineHeight(self) end
  -- As the client tells it. It rounds up what it tells of a sum, but does not hang it by the rounded width.
  function Own:GetUnboundedStringWidthForText(text)
    local height = getLineHeight(self)
    if not IS_SUM[self.font] then return measureWord(text or "").width * height end
    local sum = measureSum(text or "")
    return math.ceil((sum.width - NOT_TOLD / SUM_TEXT * sum.coins) * height - 1e-9)
  end
  return getLines
end

-- The parts of a window: { object, kind, what, line }, and in some fields more.
--   kind: for the least distances. what: for the message. line: two parts with the same one stand in one line
--   isCentered, isAtEnd: whether it belongs in the middle of the window, and at the end of the content
--   startsAt: the part with which it stands in the middle together, and which begins further left
--   margin, sideMargin: how much smaller the picture is than its frame, above and below, and at the sides
--   behind: the object that lies over its left end, so that the player sees it only from where that one ends
-- parts.known: [object] = true, also for what is measured nowhere, such as backgrounds.

function spacing.newParts()
  local parts = { known = {} }
  function parts.add(object, kind, what, line, more)
    local part = more or {}
    part.object, part.kind, part.what, part.line = object, kind, what, line or object
    parts.known[object] = true
    table.insert(parts, part)
  end
  return parts
end

function spacing.findAll(game, accepts)
  local found = {}
  for _, object in ipairs(game.created) do
    if accepts(object) then table.insert(found, object) end
  end
  return found
end
local function isIn(object, frame)
  while object do
    if object == frame then return true end
    object = rawget(object, "parent")
  end
  return false
end

-- By the field of the row, in the trackers and in the histories
local AMOUNT_NAMES = {
  gold = "the gold of a row", silver = "the silver of a row", copper = "the copper of a row",
  value = "the amount of a row",
  largerCoin = "the larger coins of a row", smallerCoin = "the smaller coins of a row", amount = "the amount of a row",
}

-- The words in the place of the number, which every window has: a line, and below it a sentence or an amount with "per
-- hour", each in the middle of the content
function spacing.addWords(parts, window)
  local pair = window.words
  local amount = pair.amount
  parts.add(pair.first, "words", "the words in the place of the number", nil, { isCentered = true })
  parts.add(pair.sentence, "words", "the sentence below these words", nil, { isCentered = true })
  parts.add(amount.sum, "wordsSum", "the amount below these words", amount)
  parts.add(amount.perHour, "perHour", '"per hour"', amount, { isCentered = true, startsAt = parts[#parts] })
end

-- Returns the same language with another word for "Paused".
function spacing.withPausedWord(language, word)
  local texts = { QUEUED_STATUS_SUSPENDED = word }
  for name, text in pairs(language.texts) do texts[name] = texts[name] or text end
  return setmetatable({ texts = texts }, { __index = language })
end

-- Stops the test if a tracker is wider than it would be without the button for Reset at the right end of its small
-- form. Then time and "Paused" need the width of the time, and on each side of it 38 for the other button or 8 and the
-- word.
-- other: the same tracker with the same session, with a word for "Paused" that takes no room. So it has the width that
-- everything else needs.
-- most: how much wider it may be. Returns how much it is.
function spacing.expectNotWider(window, other, most)
  local clock = window.clock:GetUnboundedStringWidthForText((window.clock.text:gsub("%d", "0")))
  local word = window.pausedWord:GetUnboundedStringWidthForText(window.pausedWord.text)
  local before = math.max(other.width, 32 + math.ceil(clock) + 2 * math.max(38, 8 + math.ceil(word)))
  assert(window.width - before <= most + TOLERANCE, ("%s: %g wide, and %g without Reset in the small form"):format(
    spacing.getCaseName(), window.width, before))
  return window.width - before
end

-- Returns how far the middles of the words and of what stands below them are from the upper edge of their window, nil
-- for each that is not there.
function spacing.findWords(window)
  local function findMiddle(object)
    return object:IsVisible() and window:GetTop() - (object:GetTop() + object:GetBottom()) / 2 or nil
  end
  local pair = window.words
  return findMiddle(pair.first), findMiddle(pair.sentence) or findMiddle(pair.amount)
end

-- The pieces of a bar, if it has some that answer to the mouse. Each is a bar of its own that begins at the left end,
-- and lies above all those that end further right.
local function addPieces(game, parts, barBox)
  local function childrenWith(field)
    return spacing.findAll(game, function(object) return object.parent == barBox and rawget(object, field) end)
  end
  if #childrenWith("takesMouse") == 0 then return end
  local bars = childrenWith("edge")
  table.sort(bars, function(one, other) return one:GetFrameLevel() > other:GetFrameLevel() end)
  for index, bar in ipairs(bars) do
    parts.add(bar:GetStatusBarTexture(), "piece", ("piece %d of the bar"):format(index), "pieces",
      { behind = bars[index - 1] and bars[index - 1]:GetStatusBarTexture() })
  end
end

function spacing.describeTracker(game, window)
  local parts = spacing.newParts()
  parts.add(window.title, "title", "the title")
  parts.add(window.closeButton, "corner", "the X of the window", nil, { margin = CORNER_MARGIN,
    sideMargin = CORNER_MARGIN })
  parts.add(window.sizeButton, "corner", "the red arrow", nil, { margin = CORNER_MARGIN, sideMargin = CORNER_MARGIN })
  parts.add(window.number, "number", "the number", nil, { isCentered = true })
  spacing.addWords(parts, window)
  local second = rawget(window, "secondLine")
  if second then
    parts.add(second.name, "secondWord", '"Auction" below the number', second)
    parts.add(second.sum, "secondSum", "the sum below the number", second,
      { isCentered = true, startsAt = parts[#parts] })
  end
  parts.add(window.clock, "time", "the time", nil, { isCentered = true, tolerance = MIDDLE_TOLERANCE })
  parts.add(window.playButton, "play", "the button of the small form")
  parts.add(window.smallResetButton, "smallReset", "Reset in the small form")
  parts.add(window.pausedWord, "paused", '"Paused" beside the time')
  parts.add(window.barBox, "bar", "the bar", nil, { margin = BAR_BOX_MARGIN })
  addPieces(game, parts, window.barBox)
  parts.add(window.note, "note", "the note line", nil, { isCentered = true })
  parts.add(window.divider, "divider", "the divider")
  parts.add(window.mainButton, "main", "the first button", "buttons")
  parts.add(window.resetButton, "reset", "Reset", "buttons")
  for _, button in ipairs(spacing.findAll(game, function(object)
    return object.template == "UIPanelButtonTemplate" and object.parent == window.body and not parts.known[object]
  end)) do
    parts.add(button, "history", "History", "buttons")
  end
  for _, row in ipairs(spacing.findAll(game, function(object)
    return rawget(object, "columns") and object.parent == window.body
  end)) do
    parts.add(row.icon, "icon", "an icon", row)
    parts.add(row.name, "name", "a name", row)
    for index, column in ipairs(row.columns) do
      parts.add(row[column], "amount", AMOUNT_NAMES[column], row, { isAtEnd = index == #row.columns })
    end
    for _, text in ipairs(spacing.findAll(game, function(object)
      return object.font and object.parent == row and not parts.known[object]
    end)) do
      parts.add(text, "note", "the line under Items", nil)
    end
    for _, button in ipairs(spacing.findAll(game, function(object)
      return object.frameType == "Button" and object.parent == row
    end)) do
      parts.add(button, "icon", "the list button", row)
      for _, object in ipairs(spacing.findAll(game, function(object) return isIn(object, button) end)) do
        parts.known[object] = true
      end
    end
  end
  for _, text in ipairs(spacing.findAll(game, function(object)
    return object.font and isIn(object, window) and not parts.known[object]
  end)) do
    if isIn(text, window.barBox) then
      parts.add(text, "inBar", "the word in the bar", nil, { isCentered = true })
    elseif text.parent == window.smallBody then
      parts.add(text, "time", "the word in place of the time", nil, { isCentered = true })
    end
  end
  parts.known[window.light] = true
  for _, button in ipairs({ window.playButton, window.smallResetButton }) do -- their pictures lie in the same place
    parts.known[button.pushed], parts.known[button.disabledPicture] = true, true
  end
  parts.rightMargin = 14 -- from the end of the content to the edge of the window
  return parts
end

function spacing.addFacts(parts, facts, of)
  for _, name in ipairs({ "day", "length", "levels", "character", "word" }) do
    if rawget(facts, name) then parts.add(facts[name], "fact", "the facts of " .. of, facts) end
  end
  if rawget(facts, "sign") then parts.add(facts.sign, "yellowSign", "the yellow sign of " .. of, facts) end
end
function spacing.addZone(parts, zone, of, line)
  parts.add(zone, "name", "the name of " .. of, line)
  parts.add(zone.front, "zoneSign", "the sign before the name of " .. of, line)
  parts.add(zone.behind, "zoneSign", "the sign behind the name of " .. of, line)
end

function spacing.describeHistory(game, window)
  local parts = spacing.newParts()
  local content = window.content
  parts.add(window.title, "title", "the title")
  parts.add(window.number, "number", "the number", nil, { isCentered = true })
  spacing.addWords(parts, window)
  parts.known[window.light] = true
  for _, object in ipairs(spacing.findAll(game, function(object) return isIn(object, window) end)) do
    if object.template == "UIPanelCloseButtonDefaultAnchors" then
      parts.add(object, "corner", "the X of the window", nil, { margin = CORNER_MARGIN, sideMargin = CORNER_MARGIN })
    elseif object.template == "WowScrollBoxList" then
      parts.list = object
    elseif object.parent == content and object.template == "UIPanelButtonTemplate" then
      parts.add(object, "clear", "the button that deletes all sessions")
      parts.clearButton = object
    elseif object.parent == content and rawget(object, "front") then
      spacing.addZone(parts, object, "the best session")
    elseif object.parent == content and rawget(object, "day") then
      spacing.addFacts(parts, object, "the best session")
    elseif object.atlas == "UI-Character-Info-ScrollLine-Long" then
      parts.add(object, "thinLine", "a thin line")
    elseif rawget(object, "facts") then
      spacing.addZone(parts, object.zone, "a row", object)
      for _, name in ipairs({ "largerCoin", "smallerCoin", "amount" }) do
        if rawget(object, name) then
          parts.add(object[name], "amount", AMOUNT_NAMES[name], object, { isAtEnd = name ~= "largerCoin" })
        end
      end
      spacing.addFacts(parts, object.facts, "a row")
      parts.add(object.bar, "bar", "the bar of a row", nil, { margin = -BAR_ART, sideMargin = -BAR_ART })
      parts.add(object.delete, "X", "the red X")
      parts.known[object.delete.pushed] = true
      for _, art in ipairs(spacing.findAll(game, function(art) return art.parent == object.bar end)) do
        parts.known[art] = true
      end
    end
  end
  parts.add(spacing.findAll(game, function(object)
    return object.font == "GoblinHubXPFontNormal" and object.parent == content and not rawget(object, "front")
  end)[1], "note", "the first line beside the only session", nil, { isCentered = true })
  -- The one in the place of the rows comes first, then the one on top.
  for index, name in ipairs({ "what is left out", "the second line beside the only session" }) do
    local text = spacing.findAll(game, function(object)
      return object.font == "GoblinHubXPFontHighlightSmall" and object.parent == content
    end)[index]
    parts.add(text, "note", name, nil, { isCentered = true })
  end
  parts.rightMargin, parts.amountMargin = 12, 30 -- the scroll bar stands behind the amounts
  -- Without one the list stands in the middle, as the number does, and the amounts end further right.
  parts.plainAmountMargin = 21
  -- How far the list stands from the left and from the right edge of the window, beside its scroll bar and without one
  parts.roomBesideBar, parts.roomWithoutBar = { 12, 24 }, { 21, 15 }
  return parts
end

-- Sizes of a history and of its button in English: how high the window is, and how wide and high the button
local HISTORY_SIZES = { medium = { 398, 106, 22 }, gigantic = { 574, 183, 32 } }
local historyHeights = {} -- [Text Size and letters] = the height with the first list of sessions

-- However many sessions there are, the window has the same height, and its button the same size and place: at the left
-- end of the content, 14 above the lower edge. It is there only with a session.
-- parts: from describeHistory. count: how many sessions are saved
function spacing.expectFoot(window, parts, count)
  local case, button = spacing.case, parts.clearButton
  local function expectNear(what, actual, expected)
    assert(math.abs(actual - expected) <= 0.5, ("%s of %s, %s: %g instead of %g"):format(what, window.title.text,
      spacing.getCaseName(), actual, expected))
  end
  local key = case.language .. case.size
  historyHeights[key] = historyHeights[key] or window.height
  expectNear("the height", window.height, historyHeights[key])
  if case.language == "English" and HISTORY_SIZES[case.size] then
    local height, buttonWidth, buttonHeight = unpack(HISTORY_SIZES[case.size])
    expectNear("the height", window.height, height)
    expectNear("the width of the button", button.width, buttonWidth)
    expectNear("the height of the button", button.height, buttonHeight)
  end
  expectNear("the left edge of the button", button:GetLeft() - window:GetLeft(), 18)
  expectNear("the lower edge of the button", button:GetBottom() - window:GetBottom(), 14)
  assert(button:IsVisible() == (count > 0), "the button, and how many sessions there are: " .. count)
end

-- Whether the object belongs to something that only hangs at the window, such as the list at a piece of the bar. That
-- is measured for itself.
local function hangsAt(object, window)
  while object ~= window do
    if object.template == "TooltipBackdropTemplate" then return true end
    object = object.parent
  end
  return false
end

-- Stops at everything in the window that can be seen and is not among its parts.
function spacing.expectAllKnown(game, window, parts)
  for _, object in ipairs(spacing.findAll(game, function(object)
    return isIn(object, window) and not hangsAt(object, window)
  end)) do
    local hasPicture = object.file or object.atlas or object.color or object.font or object.frameType == "Button"
    -- What covers another part is its background or its border. But the line of a list is no background.
    local isInLine = object.parent.covers and rawget(object.parent.covers, "parts") == object.parent
    local isPartOfOther = object.covers or object.parent.covers and not isInLine or rawget(object.parent, "template")
      or isIn(object, window.barBox) and not object.font
    assert(not hasPicture or isPartOfOther or parts.known[object] or object.font and not object.text,
      ("a part of %s is not measured here: %s"):format(window.title and window.title.text or "the list at a piece",
        tostring(object.text or object.file or object.atlas or object.color or object.frameType)))
  end
end

-- Measuring

local faults = {} -- [the two parts] = { distance, least, gap, case, count }, all but the last of the worst case
local faultNames = {}

function spacing.getCaseName()
  local case = spacing.case
  return ("%s, Text Size %s, %s, %s"):format(case.language, case.size, case.isColorblind and "letters" or "coins",
    case.what)
end
local function expectFree(name, distance, least)
  if distance >= least - TOLERANCE then return end
  local fault = faults[name]
  if not fault then
    fault = { gap = math.huge, count = 0 }
    faults[name] = fault
    table.insert(faultNames, name)
  end
  fault.count = fault.count + 1
  if distance - least < fault.gap - 1e-6 then
    fault.gap, fault.distance, fault.least, fault.case = distance - least, distance, least,
      spacing.getCaseName()
  end
end

local POINTS = {
  TOPLEFT = { 0, 0 }, TOP = { 0.5, 0 }, TOPRIGHT = { 1, 0 }, LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 },
  RIGHT = { 1, 0.5 }, BOTTOMLEFT = { 0, 1 }, BOTTOM = { 0.5, 1 }, BOTTOMRIGHT = { 1, 1 },
}
local places = {} -- [object] = { left, right, top, bottom } in the present case

-- How much smaller the player sees it than it says by itself, because a frame around it has a scale
local function getScale(window, object)
  local scale = 1
  while object and object ~= window do
    scale = scale * (rawget(object, "scale") or 1)
    object = rawget(object, "parent")
  end
  return scale
end

-- Where the client puts it, from the upper left corner of the window and downwards. A text is as wide as the client
-- tells, but without rounding.
local function locate(game, window, object)
  local place = places[object]
  if place then return place end
  if object == window then
    place = { left = 0, right = window.width, top = 0, bottom = window.height }
  elseif object.covers then
    place = locate(game, window, object.covers)
  else
    local width, height = object.width or 0, object.height or 0
    if object.font then
      local lineHeight = game.getLineHeight(object)
      height = game.getLines(object) * lineHeight
      if not object.width then
        local text = (IS_SUM[object.font] and measureSum or measureWord)(object.text or "")
        width = (text.width - NOT_TOLD / SUM_TEXT * text.coins) * lineHeight
      end
    end
    local scale = getScale(window, object) -- its offsets count in it too
    width, height = width * scale, height * scale
    local left, middle, right, top, center, bottom
    for point, anchor in pairs(assert(object.points, "a part has no place")) do
      local other = locate(game, window, anchor.relativeTo)
      local own, its = POINTS[point], POINTS[anchor.relativePoint]
      local x = other.left + its[1] * (other.right - other.left) + anchor.x * scale
      local y = other.top + its[2] * (other.bottom - other.top) - anchor.y * scale
      if own[1] == 0 then left = x elseif own[1] == 1 then right = x else middle = x end
      if own[2] == 0 then top = y elseif own[2] == 1 then bottom = y else center = y end
    end
    left = left or right and right - width or middle - width / 2
    top = top or bottom and bottom - height or center - height / 2
    place = { left = left, right = right or left + width, top = top, bottom = bottom or top + height }
  end
  places[object] = place
  return place
end

-- Sets the edges that the player sees. Returns whether there is anything to see.
local function look(game, window, part)
  local object = part.object
  if object.font then
    local text = object.text
    if not text or text == "" or not object:IsVisible() then return false end
    local scale = getScale(window, object)
    local place, height = locate(game, window, object), game.getLineHeight(object) * scale
    local middle = (place.left + place.right) / 2
    if IS_SUM[object.font] then
      local sum = measureSum(text)
      local reach = (sum.coins > 0 and COIN_REACH or DIGIT_REACH) * height
      local center = (place.top + place.bottom) / 2
      middle = middle + SHIFT / SUM_TEXT * sum.coins * height
      part.middle, part.finish = middle, middle + sum.width * height / 2
      part.left = middle - sum.width * height / 2
      if part.startsAt then part.middle = (part.startsAt.left + part.finish) / 2 end
      part.right = part.finish - (sum.coins > 0 and COIN_MARGIN / SUM_TEXT * height or 0)
      part.top, part.bottom = center - reach, center + reach
    else
      local lines, widest = game.getLines(object)
      local word = measureWord(text)
      local width = widest and widest * scale or word.width * height
      part.middle, part.left, part.right = middle, middle - width / 2, middle + width / 2
      if part.startsAt then part.middle = (part.startsAt.left + part.right) / 2 end
      part.finish = nil -- a word in the place of a sum
      part.top = (place.top + place.bottom) / 2 - (lines - 1) * height / 2 - TEXT_ABOVE * height
      part.bottom = (place.top + place.bottom) / 2 + (lines - 1) * height / 2
        + (word.hasTail and TAIL_BELOW or TEXT_BELOW) * height
      if part.kind == "title" then
        expectFree(window.name .. ": the title and its room", place.right - place.left - width, 0)
      end
    end
    part.isText = true
    return true
  end
  if not object:IsVisible() then return false end
  if part.kind == "icon" and not (object.file or object.atlas or object.frameType) then return false end -- without one
  local place, margin, sideMargin = locate(game, window, object), part.margin or 0, part.sideMargin or 0
  part.left, part.right = place.left + sideMargin, place.right - sideMargin
  part.top, part.bottom = place.top + margin, place.bottom - margin
  if part.kind == "piece" then
    part.left = part.behind and math.max(part.left, locate(game, window, part.behind).right) or part.left
    if part.right - part.left < 1e-6 then return false end
    expectFree(window.name .. ": the width of " .. part.what, part.right - part.left, LEAST_PIECE)
  end
  return true
end

local pairNames = {} -- [one kind][another] = their names in the order of the alphabet, as in NEAR
local function getPairName(one, other)
  local names = pairNames[one]
  if not names then
    names = {}
    pairNames[one] = names
  end
  if not names[other] then
    names[other] = one < other and one .. " " .. other or other .. " " .. one
  end
  return names[other]
end
local function getLeast(one, other)
  local pair = getPairName(one.kind, other.kind)
  if NEAR[pair] then return NEAR[pair] end
  if BESIDE_TIMES_SIZE[pair] then return BESIDE_TIMES_SIZE[pair] * SCALES[spacing.case.size] end
  if one.line == other.line then return BESIDE[pair] or 0 end
  if one.isText and other.isText then return LINE_TO_LINE end
  return (one.isText and TEXT_TO[other.kind] or other.isText and TEXT_TO[one.kind]) or 0
end
-- Between two boxes, below 0 if they overlap
local function getDistance(one, other)
  local x = math.max(one.left - other.right, other.left - one.right)
  local y = math.max(one.top - other.bottom, other.top - one.bottom)
  if x > 0 and y > 0 then return math.sqrt(x * x + y * y) end
  return math.max(x, y)
end

local arrows = {
  { kind = "arrow", what = "the upper arrow of the scroll bar" },
  { kind = "arrow", what = "the lower arrow of the scroll bar" },
}
local seen = {}

-- Compares each two parts of the window as it is now.
-- parts: what describeTracker, describeHistory or describeLoot has returned. Its field leftMargin is how far from the
-- left edge the content begins, 18 if left out. Its fields roomBesideBar and roomWithoutBar, both or none, are how much
-- room the list has to have left and right of it.
-- hasScrollBar: whether the list has more rows than room
function spacing.measure(game, window, parts, name, hasScrollBar)
  spacing.caseCount = spacing.caseCount + 1
  window.name = name
  for object in pairs(places) do places[object] = nil end
  local count = 0
  for _, part in ipairs(parts) do
    if look(game, window, part) then
      count = count + 1
      seen[count] = part
    end
  end
  if hasScrollBar then
    local bar = locate(game, window, parts.list.scrollBar)
    for index, arrow in ipairs(arrows) do
      arrow.left = bar.left + (SCROLL_BAR_WIDTH - ARROW_WIDTH) / 2
      arrow.right = arrow.left + ARROW_WIDTH
      arrow.top = index == 1 and bar.top or bar.bottom - ARROW_HEIGHT
      arrow.bottom, arrow.line = arrow.top + ARROW_HEIGHT, arrow
      count = count + 1
      seen[count] = arrow
    end
  end

  local left, right = parts.leftMargin or 18, window.width - parts.rightMargin
  local amountMargin = not hasScrollBar and parts.plainAmountMargin or parts.amountMargin or parts.rightMargin
  local middle, amountEnd = (left + right) / 2, window.width - amountMargin
  local room = hasScrollBar and parts.roomBesideBar or parts.roomWithoutBar
  if room then
    local list = locate(game, window, parts.list)
    expectFree(name .. ": the room left of the list", -math.abs(list.left - room[1]), 0)
    expectFree(name .. ": the room right of the list", -math.abs(window.width - list.right - room[2]), 0)
  end
  for index = 1, count do
    local part = seen[index]
    if part.isText and part.kind ~= "title" then
      local finish = (part.kind == "amount" or part.kind == "value") and amountEnd or right
      if part.left < left or part.right > finish then -- asked here, so that names are put together only for a fault
        expectFree(name .. ": " .. part.what .. " and the end of the content",
          math.min(part.left - left, finish - part.right), 0)
      end
      if part.isAtEnd and amountEnd - (part.finish or part.right) > TOLERANCE then
        expectFree(name .. ": " .. part.what .. " ends before the end of the content",
          (part.finish or part.right) - amountEnd, 0)
      end
      if part.isCentered and (part.kind ~= "time" or part.line.text:find("^%D")) then
        local distance = math.abs(part.middle - middle)
        if distance > (part.tolerance or TOLERANCE) then
          expectFree(name .. ": " .. part.what .. " and the middle of the window", -distance, 0)
        end
      end
    end
    for before = 1, index - 1 do
      local other = seen[before]
      local distance, least = getDistance(part, other), getLeast(part, other)
      if distance < least - TOLERANCE then
        expectFree(name .. ": " .. other.what .. " and " .. part.what, distance, least)
      end
    end
  end
  for index = count + 1, #seen do seen[index] = nil end
end

-- Stops the test if any two parts were too near, and names each pair once, with its worst case.
-- others: lines for the same message, about what the test itself has found
function spacing.expectNoFaults(others)
  if #faultNames == 0 then return end
  table.sort(faultNames)
  local lines = {}
  for index, name in ipairs(faultNames) do
    local fault = faults[name]
    lines[index] = ("%s: %.2f free, at least %.2f are needed, in %d cases. The worst: %s"):format(name, fault.distance,
      fault.least, fault.count, fault.case)
  end
  for _, line in ipairs(others) do table.insert(lines, line) end
  error(("%d pairs are too near in %d cases:\n%s"):format(#faultNames, spacing.caseCount, table.concat(lines, "\n")), 0)
end

return spacing
