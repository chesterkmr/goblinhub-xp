-- This file is the same in all GoblinHub addons that have it.
--
-- A tracker: a window with a session, in a large and in a small form. Its bar, its buttons, the counted time and what
-- it says about a session, the words in the place of the number and the gray rows while there is none, how both forms
-- are laid out, how the window opens, closes and comes back after a login, and the two lines in the chat about a
-- session that is paused or that was saved at a dungeon.
-- What is counted, and the rows, are in the file of the tracker.

local _, ns = ...
local sizes = ns.sizes

-- Sizes in UI units. Those named TEXT grow with the player's Text Size.
local BUTTON_TEXT, BUTTON_PADDING = 12, 8 -- the second is added to the height of the text
local MIN_BUTTON_HEIGHT = 22
local BUTTON_TEXT_PADDING, BUTTON_CLICK_OVERHANG = 28, 1

local BAR_BOX_HEIGHT, BAR_BOX_OVERHANG = 29, 4
local BAR_EDGE_WIDTH = 2

local GAP_ABOVE_ROWS, GAP_ABOVE_BUTTONS = 4, 12
local GAP_ABOVE_DIVIDER, DIVIDER_HEIGHT, GAP_ABOVE_TOTAL = 6, 1, 1
local USUAL_CLOCK = "00:00:00" -- there is always room for this. A longer time gets more, see ns.drawClock.
local TITLE_LEFT, TITLE_RIGHT = 58, -52 -- room for two buttons, with the same middle as the template's 30 and -24
local MIN_SMALL_HEIGHT = 80 -- of the window. The corners of the frame need that much.
local PLAY_SIZE, PLAY_OVERHANG, GAP_AFTER_PLAY = 32, 6, 12 -- its art leaves the overhang empty on the left
local GAP_BESIDE_NUMBER = 8 -- to that button, and as much on the other side
-- Reset in the small form, as large as the stopwatch of the game has it, and how far it reaches beyond the content
local SMALL_RESET_SIZE, SMALL_RESET_OVERHANG = 24, 1
local GAP_BESIDE_PAUSED = 8 -- to the time and to Reset
local NUMBER_SECONDS = 10 -- how long the number stays as it is while no amount changes
-- Of a row without a session: how bright its icon and the border of that are, and the alpha of its amounts
local RESTING_ICON, RESTING_BORDER, RESTING_AMOUNT = 0.5, 0.35, 0.7

ns.FIRST_MINUTE = "Your rate shows after one minute."
-- Before every other note of a tracker: that another dungeon has ended and saved the last session, for as many counted
-- seconds, and that a click on "Start" does the same with a paused one. If there was nothing to save, the reason stands
-- in place of the first for as long.
ns.LAST_SAVED, ns.LAST_SAVED_SECONDS = "Your last session was saved.", 300
ns.NOTHING_TO_SAVE = "Not saved: nothing was counted."
ns.START_SAVES = "Start saves this session first."
-- In the place of the number while there is none. Without a session they say what became of the last one, and if Reset
-- has saved nothing, why not, by what the function says that makes the entry.
ns.FIRST_MINUTE_WORDS = "First minute"
ns.NO_SESSION, ns.SESSION_SAVED, ns.NOT_SAVED = "No session", "Session saved", "Not saved"
ns.WHY_NOT_SAVED = { tooShort = "It was under one minute.", nothing = "Nothing was counted." }
ns.LEFT_OUT = "Sessions under a minute or with nothing counted aren't saved."

local BLACK = { r = 0, g = 0, b = 0 }

local PAUSE, RESUME = "Pause", "Resume"
local GOES_ON, KEPT = "Your session keeps running.", "Your session is kept." -- while the player points at the X
local REOPEN_WITH_BUTTON = "Reopen this window with its button at the minimap."
local REOPEN_FROM_LIST = "Reopen this window from the game's addon list at the minimap." -- while that button is off
local PLAY_ART, PAUSE_ART = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-", "Interface\\TimeManager\\PauseButton"
local RESET_ART = "Interface\\TimeManager\\ResetButton"
local PRESSED, DISABLED = 0.6, 0.5 -- brightness of pause and Reset, because the game has only one picture of each
local ENDS_SESSION = "Ends the session and saves it to the history."
local SECONDS_BEFORE_CHAT = 3 -- after a login or a saved session, as the game waits before a line of its own
local MIN_HOURS_ALONE, MAX_HOURS = 100, 999 -- from the first on minutes are left out, above the second it says "more"

-- Returns the box of the bar with its background. The window gives it its size and place.
function ns.createBarBox(window)
  local barBox = CreateFrame("Frame", nil, window.body or window.content)
  local background = barBox:CreateTexture(nil, "BACKGROUND")
  background:SetAtlas("common-stat-bar-BG")
  background:SetAllPoints(barBox)
  barBox.mask = barBox:CreateMaskTexture()
  barBox.mask:SetAtlas("common-stat-bar-Mask", false, nil, nil, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  barBox.mask:SetAllPoints(barBox)
  return barBox
end

-- Every bar starts at the left end, and the one with the higher level covers the others.
-- The window sets the right end. The field edge is the dark line at the end of the filling.
-- atlas: of the filling, the plain white one if left out.
function ns.createBar(barBox, level, atlas)
  local bar = CreateFrame("StatusBar", nil, barBox)
  bar:SetFrameLevel(barBox:GetFrameLevel() + level)
  bar:SetHeight(sizes.BAR_HEIGHT)
  bar:SetPoint("LEFT", barBox, "LEFT", sizes.BAR_INSET, 0)
  bar:SetMinMaxValues(0, 1)
  bar:SetStatusBarTexture(atlas or "common-stat-bar-white")
  local filling = bar:GetStatusBarTexture()
  filling:AddMaskTexture(barBox.mask)
  bar.edge = bar:CreateTexture(nil, "OVERLAY")
  bar.edge:SetColorTexture(BLACK.r, BLACK.g, BLACK.b)
  bar.edge:SetWidth(BAR_EDGE_WIDTH)
  bar.edge:SetPoint("TOPRIGHT", filling, "TOPRIGHT", 0, 0)
  bar.edge:SetPoint("BOTTOMRIGHT", filling, "BOTTOMRIGHT", 0, 0)
  return bar
end

-- Not SecondsToClock: it leaves out whole days, so the clock would start again after 24 hours.
function ns.formatClock(seconds)
  seconds = math.floor(seconds)
  return HOURS_MINUTES_SECONDS:format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

function ns.formatHoursAndMinutes(hours, minutes)
  return HOURS_ABBR:format(hours) .. TIME_UNIT_DELIMITER .. MINUTES_ABBR:format(minutes)
end

-- Not SecondsToTime: it changes to days. minutes: full ones, nil or false for "--".
function ns.formatMinutes(minutes)
  if not minutes then return ns.NO_VALUE end
  if minutes == 0 then return LESS_THAN_ONE_MINUTE end
  local hours, rest = math.floor(minutes / 60), minutes % 60
  if hours == 0 then return MINUTES_ABBR:format(rest) end
  if hours > MAX_HOURS then return "> " .. HOURS_ABBR:format(MAX_HOURS) end
  if hours >= MIN_HOURS_ALONE or rest == 0 then return HOURS_ABBR:format(hours) end
  return ns.formatHoursAndMinutes(hours, rest)
end

function ns.getButtonHeight()
  return math.max(MIN_BUTTON_HEIGHT, ns.scale(BUTTON_TEXT) + BUTTON_PADDING)
end

-- The game's red button. words: every text it can show. It starts with the first.
function ns.createButton(window, words)
  local button = CreateFrame("Button", nil, window.body or window.content, "UIPanelButtonTemplate")
  button:SetNormalFontObject("GoblinHubXPFontNormal")
  button:SetHighlightFontObject("GoblinHubXPFontHighlight")
  button:SetDisabledFontObject("GoblinHubXPFontDisable")
  button:SetHitRectInsets(0, 0, -BUTTON_CLICK_OVERHANG, -BUTTON_CLICK_OVERHANG)
  button:SetText(words[1])
  button.words = words
  return button
end

-- Wide enough for each of its words, so that the button keeps its width when the word changes.
function ns.fitButton(button)
  local width = ns.measureWidest(button:GetFontString(), button.words) + BUTTON_TEXT_PADDING
  button:SetSize(width, ns.getButtonHeight())
end

local function drawSwitch(button)
  local file = button.isOpen and "Interface\\Buttons\\UI-Panel-Button-Down" or "Interface\\Buttons\\UI-Panel-Button-Up"
  button.Left:SetTexture(file)
  button.Middle:SetTexture(file)
  button.Right:SetTexture(file)
end

-- A button that opens and closes another window, and looks pressed in while that window is open.
function ns.createSwitch(window, word)
  local button = ns.createButton(window, { word })
  -- The template puts its normal art back in both, so ours has to follow.
  button:HookScript("OnMouseUp", drawSwitch)
  button:HookScript("OnShow", drawSwitch)
  return button
end

function ns.setSwitch(button, isOpen)
  button.isOpen = isOpen
  drawSwitch(button)
end

-- Returns a window from ns.createWindow with more parts, in the fields closeButton, sizeButton, clockBox, clock, body,
-- barBox, note, divider, mainButton, resetButton, smallBody, playButton, smallResetButton and pausedWord. The large
-- form shows body, the small one smallBody. The window sets what the four buttons do.
function ns.createSessionWindow(name, title)
  local window = ns.createWindow(name, title)
  local content = window.content
  window.closeButton = CreateFrame("Button", nil, window, "UIPanelCloseButtonDefaultAnchors")
  window.sizeButton = CreateFrame("Frame", nil, window, "MaximizeMinimizeButtonFrameTemplate")
  window.sizeButton:SetPoint("RIGHT", window.closeButton, "LEFT", 0, 0)
  window:SetTitleOffsets(TITLE_LEFT, TITLE_RIGHT)

  window.clockBox = CreateFrame("Frame", nil, content)
  window.clock = window.clockBox:CreateFontString(nil, "ARTWORK", "GoblinHubXPFontNumber")
  window.clock:SetPoint("LEFT", window.clockBox, "LEFT", 0, 0) -- so that only the digits that change move

  -- Everything below the clock. The parts of it still hang on the content, which it covers.
  window.body = CreateFrame("Frame", nil, content)
  window.body:SetAllPoints(content)
  window.barBox = ns.createBarBox(window)
  window.note = window.body:CreateFontString(nil, "ARTWORK", "GoblinHubXPFontHighlightSmall")
  window.note:SetPoint("TOP", window.barBox, "BOTTOM", 0, 0)

  window.divider = window.body:CreateTexture(nil, "ARTWORK")
  window.divider:SetAtlas("Options_HorizontalDivider")

  window.mainButton = ns.createButton(window, { START, PAUSE, RESUME })
  window.mainButton:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 0, 0)
  window.resetButton = ns.createButton(window, { RESET })
  window.resetButton:SetPoint("LEFT", window.mainButton, "RIGHT", sizes.GAP_BETWEEN_BUTTONS, 0)
  -- Hooked, because the template has handlers of its own. Without a session the button is disabled and gets no OnEnter.
  window.resetButton:HookScript("OnEnter", function(button)
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOMRIGHT") -- below the window, where it covers no amount
    GameTooltip_SetTitle(GameTooltip, ENDS_SESSION)
    GameTooltip_AddNormalLine(GameTooltip, ns.LEFT_OUT)
    GameTooltip:Show()
  end)
  window.resetButton:HookScript("OnLeave", ns.hideTooltip)
  window.resetButton:HookScript("OnHide", ns.hideTooltip)

  window.smallBody = CreateFrame("Frame", nil, content)
  window.smallBody:SetAllPoints(content)
  window.playButton = CreateFrame("Button", nil, window.smallBody)
  window.playButton:SetSize(PLAY_SIZE, PLAY_SIZE)
  window.playButton:SetDisabledTexture(PLAY_ART .. "Disabled")
  window.playButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")

  local smallReset = CreateFrame("Button", nil, window.smallBody)
  window.smallResetButton = smallReset
  smallReset:SetSize(SMALL_RESET_SIZE, SMALL_RESET_SIZE)
  smallReset:SetNormalTexture(RESET_ART)
  smallReset:SetPushedTexture(RESET_ART)
  smallReset:GetPushedTexture():SetVertexColor(PRESSED, PRESSED, PRESSED)
  smallReset:SetDisabledTexture(RESET_ART)
  smallReset:GetDisabledTexture():SetDesaturated(true)
  smallReset:GetDisabledTexture():SetVertexColor(DISABLED, DISABLED, DISABLED)
  smallReset:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")

  window.pausedWord = window.smallBody:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  window.pausedWord:SetPoint("LEFT", window.clockBox, "RIGHT", GAP_BESIDE_PAUSED, 0)
  window.pausedWord:SetText(QUEUED_STATUS_SUSPENDED)
  return window
end

-- Returns the height of the room for the line in the field secondLine, which is that of the time, or 0 for no room.
-- Goes by the field hasSecondLine, which the window sets, and not by whether the line is shown: it is hidden while
-- there is no number above it, and that must not change the size of the window.
function ns.getSecondLineHeight(window)
  return window.hasSecondLine and ns.getTimeHeight() or 0
end

-- Returns the text that gives the time its room: from 100 hours on it has a digit more, from 1,000 on another one.
local function getClockModel(session, now)
  local text = session and ns.formatClock(ns.getSeconds(session, now)):gsub("%d", "0") or USUAL_CLOCK
  return #text > #USUAL_CLOCK and text or USUAL_CLOCK
end

-- Shows the parts of the present form and places everything from the title bar down to the note line, for both forms,
-- between number and time also the second line if there is room for one.
-- Widens the content if the small form needs more, so that both are equally wide.
-- Sets the field numberRoom, how wide the number may be, and clockModel, a text as wide as the room for the time. For
-- ns.drawNumber also numberEnd, where number and second line end, timeEnd, where the time ends, and rowsTop, which this
-- returns too.
-- session: nil without one. now: as Sessions.lua takes it
-- Returns where the rows begin, from the upper edge of the content.
function ns.layOutTop(window, widths, session, now)
  local content = window.content
  local isLarge = not window.state.isSmall
  window.body:SetShown(isLarge)
  window.smallBody:SetShown(not isLarge)

  window.clockModel = getClockModel(session, now)
  local clockWidth = ns.measureWidest(window.clock, { window.clockModel })
  window.pausedWord:SetFontHeight(ns.getTitleHeight())
  -- The time stays in the middle, so each side of it needs room for the wider of what stands there: the play button on
  -- the left, "Paused" and Reset on the right.
  local sideWidth = math.max(
    PLAY_SIZE - PLAY_OVERHANG + GAP_AFTER_PLAY,
    GAP_BESIDE_PAUSED + ns.measureWidest(window.pausedWord, { QUEUED_STATUS_SUSPENDED }) + GAP_BESIDE_PAUSED
      + SMALL_RESET_SIZE - SMALL_RESET_OVERHANG
  )
  widths.content = math.max(widths.content, clockWidth + 2 * sideWidth)
  -- Both buttons are only in the small form, but like this the number keeps its height when the form changes. The play
  -- button is the wider one, and the number stands in the middle.
  window.numberRoom = widths.content - 2 * (PLAY_SIZE - PLAY_OVERHANG + GAP_BESIDE_NUMBER)

  local numberHeight, secondHeight = ns.getNumberHeight(), ns.getSecondLineHeight(window)
  local clockHeight = ns.getTimeHeight()
  local height = numberHeight + secondHeight + clockHeight
  local top = sizes.GAP_ABOVE_NUMBER
  window.playButton:SetPoint("LEFT", content, "TOPLEFT", -PLAY_OVERHANG, -top - height / 2)
  window.smallResetButton:SetPoint("RIGHT", content, "TOPRIGHT", SMALL_RESET_OVERHANG, -top - height / 2)
  window.light:SetSize(widths.content, height + 2 * sizes.LIGHT_OVERHANG)
  window.light:SetPoint("TOP", content, "TOP", 0, sizes.LIGHT_OVERHANG - top)
  ns.fitNumber(window, window.number:GetText() or "", window.numberRoom)
  top = top + numberHeight
  if secondHeight > 0 then
    window.secondLine:SetHeight(secondHeight)
    window.secondLine:SetPoint("TOP", content, "TOP", 0, -top)
    top = top + secondHeight
  end
  window.numberEnd = top
  window.clockBox:SetSize(clockWidth, clockHeight)
  window.clockBox:SetPoint("TOP", content, "TOP", 0, -top)
  top = top + clockHeight
  window.timeEnd = top

  window.barBox:SetSize(widths.content + 2 * BAR_BOX_OVERHANG, BAR_BOX_HEIGHT)
  window.barBox:SetPoint("TOP", content, "TOP", 0, -top)
  window.rowsTop = top + BAR_BOX_HEIGHT + ns.getNoteHeight() + GAP_ABOVE_ROWS
  return window.rowsTop
end

-- Places everything from the divider down to the buttons and gives the window the size of its present form. Its top
-- left corner stays. The field fullHeight keeps the height of the large form.
-- rows: those below the divider, all without an icon.
-- top: where the rows above end, from the upper edge of the content.
function ns.layOutBottom(window, rows, widths, top)
  local content = window.content
  top = top + GAP_ABOVE_DIVIDER
  window.divider:SetSize(widths.content, DIVIDER_HEIGHT)
  window.divider:SetPoint("TOP", content, "TOP", 0, -top)
  top = top + DIVIDER_HEIGHT + GAP_ABOVE_TOTAL
  local rowHeight = ns.getRowHeight(sizes.MIN_PLAIN_ROW_HEIGHT)
  for _, row in ipairs(rows) do
    ns.placeRow(row, widths, top, rowHeight)
    top = top + rowHeight
  end
  top = top + GAP_ABOVE_BUTTONS + ns.getButtonHeight()

  window.fullHeight = sizes.TITLE_BAR_HEIGHT + top + sizes.PADDING_BOTTOM
  if window.state.isSmall then
    top = math.max(
      sizes.GAP_ABOVE_NUMBER + ns.getNumberHeight() + ns.getSecondLineHeight(window) + ns.getTimeHeight(),
      MIN_SMALL_HEIGHT - sizes.TITLE_BAR_HEIGHT - sizes.PADDING_BOTTOM
    )
  end
  ns.fitWindow(window, widths, top)
  ns.holdCorner(window)
end

-- Calls onTick every second from now on, in place of the one before. onTick: nil or false for none.
local function setTicker(window, onTick)
  if window.ticker then
    window.ticker:Cancel()
  end
  window.ticker = onTick and C_Timer.NewTicker(1, onTick)
end

-- Sets light, buttons and the word "Paused" of the small form, and calls onTick every second while the session runs.
-- Only while the window is visible. session: nil without one.
-- startsNew: whether the button of a paused session begins a new one, because the character is in another dungeon.
-- playHint: what the tooltip of the small form's button says in place of the word, nil for the word
-- Call this after every change of the session.
-- Returns whether the session is paused.
function ns.drawSession(window, session, onTick, startsNew, playHint)
  local isRunning = session ~= nil and session.runningSince ~= nil
  local isPaused = session ~= nil and not isRunning
  window.session, window.playHint = session, playHint -- for the tooltips of the X and of the small form's button

  window.light:SetShown(isRunning)
  window.mainButton:SetText(isRunning and PAUSE or isPaused and not startsNew and RESUME or START)
  window.playButton:SetNormalTexture(isRunning and PAUSE_ART or PLAY_ART .. "Up")
  window.playButton:SetPushedTexture(isRunning and PAUSE_ART or PLAY_ART .. "Down")
  local brightness = isRunning and PRESSED or 1
  window.playButton:GetPushedTexture():SetVertexColor(brightness, brightness, brightness)
  window.pausedWord:SetShown(isPaused)
  for _, button in ipairs({ window.resetButton, window.smallResetButton }) do
    button:SetEnabled(session ~= nil)
    if not session then
      ns.hideTooltip(button) -- a disabled button may get no OnLeave
    end
  end

  setTicker(window, isRunning and onTick)
  ns.drawOptions() -- from OptionsPage.lua. A note on a page may go by what this drawing has found out.
  return isPaused
end

-- Writes the number, or in its place the words that say why there is none. Also shows what is there only with a
-- session: the time and, in a window with the field barRests, the bar. Their room stays, so the window keeps its size.
-- Call this after ns.drawSession, and in both forms after ns.layOutTop.
-- text: of the number, nil without one. pair: what stands there then, as ns.drawWords takes it. Its field hidesBar is
-- true if the bar has nothing to show beside these words.
function ns.drawNumber(window, text, pair)
  local hasSession = window.session ~= nil
  pair = not text and pair or nil
  window.number:SetShown(text ~= nil)
  -- An empty text, so that no old amount comes back when the window is measured anew
  ns.fitNumber(window, text or "", window.numberRoom)
  window.clockBox:SetShown(hasSession)
  window.barBox:SetShown((hasSession or not window.barRests) and not (pair and pair.hidesBar))

  local bottom = window.timeEnd
  if hasSession then
    bottom = window.numberEnd
  elseif window.barRests and not window.state.isSmall then
    bottom = window.rowsTop
  end
  ns.drawWords(window, pair, sizes.GAP_ABOVE_NUMBER, bottom, window.numberRoom)
end

-- The rows without a session

-- Gives the icon of a row a border of this color. Nobody else may color it, because the row keeps the color for the
-- time after it was gray.
function ns.colorBorder(row, color)
  row.borderColor = color
  row.border:SetVertexColor(color.r, color.g, color.b)
end

-- Makes name and icon of a row gray and its amounts a little pale, or gives them their colors back. What the row says
-- stays. isResting: true without a session
function ns.restRow(row, isResting)
  row.name:SetFontObject(isResting and "GoblinHubXPFontDisable" or "GoblinHubXPFontNormal")
  local brightness = isResting and RESTING_ICON or 1
  row.icon:SetDesaturated(isResting)
  row.icon:SetVertexColor(brightness, brightness, brightness)
  local color = row.borderColor -- nil for a row without an icon
  if isResting then
    row.border:SetVertexColor(RESTING_BORDER, RESTING_BORDER, RESTING_BORDER)
  elseif color then
    row.border:SetVertexColor(color.r, color.g, color.b)
  end
  for _, column in ipairs(row.columns) do
    row[column]:SetAlpha(isResting and RESTING_AMOUNT or 1)
  end
end

-- Empties the columns of a row that has no amount to show, not even one that is missing.
function ns.clearRow(row)
  for _, column in ipairs(row.columns) do
    row[column]:SetText("")
  end
end

-- What Reset leaves behind in the window, until the next Start: in its field ended, nil for nothing. Either the field
-- entry, that of the history, and beside it the amounts of the session that an entry does not know apart, or the field
-- why, the reason why nothing was saved. In no saved table, so that it is gone after a reload and no other character
-- ever sees it. Only the next two functions write it.

function ns.keepEnd(window, ended)
  window.ended = ended
end

-- entry: one that was just deleted. Then this only does something if Reset has left that very entry, and not one with
-- the same values. Left out at Start, which lets go of everything.
-- Returns whether there was something to let go of.
function ns.forgetEnd(window, entry)
  local ended = window.ended
  if not ended or entry and ended.entry ~= entry then return false end
  window.ended = nil
  return true
end

-- Returns what Reset has left behind in words, as ns.drawWords takes them, nil for nothing.
-- formatRate: returns the amount per hour of an entry as a text, worked out as in the history
function ns.getEndWords(window, formatRate)
  local ended = window.ended
  if not ended then return end
  if not ended.entry then return { words = ns.NOT_SAVED, line = ended.why } end
  return { words = ns.SESSION_SAVED, sum = formatRate(ended.entry) }
end

-- Writes the counted time of a session. Returns its tens: the number is worked out anew when they change.
-- Whoever compares them does not miss one, as a late tick would miss a multiple of 10.
-- layOut: measures the window and places everything in it. Called first if the time has a digit more than there is room
-- for. Not while the player drags the window: what the client does with new anchors then is not known, and the next
-- second asks again.
function ns.drawClock(window, session, now, layOut)
  if #getClockModel(session, now) > #window.clockModel and not window.isBeingDragged then
    layOut()
  end
  local seconds = ns.getSeconds(session, now)
  window.clock:SetText(ns.formatClock(seconds))
  return math.floor(seconds / NUMBER_SECONDS)
end

-- Lets the X of the window close it and its arrow make it small and large, lets the player drag it, and adds the
-- tooltips of X, arrow, small form and its two buttons.
-- measureAndDraw: runs when the window appears or changes its form, and for another Text Size, for that also while the
-- window is closed.
-- writeDetails: writes the tooltip of the small form. Must not change the session.
-- hasDetails: returns whether that tooltip has anything to say, left out if it always has
-- Returns the function that opens and closes the window, for the command and the minimap, and the one for when lines or
-- rows have come or gone, which measures and draws the open window anew in its place.
-- window.state: what ns.openAsLeft brings back after a login or a reload.
function ns.connectWindow(window, measureAndDraw, writeDetails, hasDetails)
  window.state = {} -- until the saved one is there
  local function toggle()
    -- Only here, where the player acts. OnShow and OnHide also run when the whole interface is hidden.
    window.state.isOpen = not window:IsShown()
    window:SetShown(window.state.isOpen)
    if window:IsShown() then
      ns.placeWindow(window)
    end
    PlaySound(window:IsShown() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_QUIT)
  end
  -- For whatever changes the height. The upper left corner stays, but at the lower edge of the screen the window moves
  -- up as far as it must, and state.top keeps where it belongs.
  local function measureInPlace(isNewForm)
    if not window.fullHeight then
      measureAndDraw() -- the first time there is no size yet, and the client may have put the window at any corner
      return
    end
    -- Read before the size changes, because the client may push the window up as it grows. A window let go below the
    -- lower edge is seen with its upper edge at its own height, but GetTop may still tell the lower one.
    local left, top = window:GetLeft(), window.state.top or math.max(window:GetTop(), window:GetHeight())
    measureAndDraw() -- also holds the corner, which is enough for a Text Size while nothing is kept
    if isNewForm or window.state.top then
      -- Not ns.moveTo: a larger text would then move a window at the right edge to the left for good.
      ns.setCorner(window, left, math.max(top, window:GetHeight()))
    end
    window.state.top = window:GetHeight() > top and top or nil
  end
  local function setForm(isSmall)
    window.state.isSmall = isSmall
    measureInPlace(true)
    window:Raise()
  end

  -- Instead of the template's own handler, which calls HideUIPanel. An addon may not do that in combat.
  window.closeButton:SetScript("OnClick", toggle)
  -- Both run before the template changes its picture, so only state.isSmall tells the form. It also makes the sound.
  window.sizeButton:SetOnMinimizedCallback(function() setForm(true) end)
  window.sizeButton:SetOnMaximizedCallback(function() setForm(false) end)
  window:SetScript("OnShow", function() measureInPlace() end) -- the Text Size may have changed while it was closed
  window:SetScript("OnHide", function() setTicker(window, nil) end)
  ns.makeMovable(window, function()
    window.state.top = nil
    ns.holdCorner(window)
  end)

  local function hangOnWindow(frame) return ns.hangTooltip(frame, window) end
  ns.addTooltip(window, hangOnWindow, writeDetails, function()
    return window.state.isSmall and (not hasDetails or hasDetails())
  end)
  ns.addTooltip(window.playButton, hangOnWindow, function()
    GameTooltip_SetTitle(GameTooltip, window.playHint or window.mainButton:GetText()) -- both buttons do the same
  end, function()
    return window.playButton:IsEnabled() -- at the highest level it gets disabled under the mouse
  end)
  -- It takes the mouse from the window, so the tooltip of that goes meanwhile.
  ns.addTooltip(window.smallResetButton, hangOnWindow, function()
    GameTooltip_SetTitle(GameTooltip, RESET)
    GameTooltip_AddNormalLine(GameTooltip, ENDS_SESSION)
    GameTooltip_AddNormalLine(GameTooltip, ns.LEFT_OUT)
  end, function()
    return window.smallResetButton:IsEnabled() -- the click disables it under the mouse
  end)
  ns.addTooltip(window.sizeButton.MinimizeButton, "ANCHOR_LEFT", function()
    GameTooltip_SetTitle(GameTooltip, HERO_TALENTS_COLLAPSE)
  end)
  ns.addTooltip(window.sizeButton.MaximizeButton, "ANCHOR_LEFT", function()
    GameTooltip_SetTitle(GameTooltip, HERO_TALENTS_EXPAND)
  end)
  ns.addTooltip(window.closeButton, "ANCHOR_RIGHT", function()
    local reopen = ns.isMinimapButtonOn() and REOPEN_WITH_BUTTON or REOPEN_FROM_LIST -- the button loads later
    if not window.session then
      GameTooltip_SetTitle(GameTooltip, reopen)
      return
    end
    GameTooltip_SetTitle(GameTooltip, window.session.runningSince and GOES_ON or KEPT)
    GameTooltip_AddNormalLine(GameTooltip, reopen)
  end)

  -- The owner is the window, not ns: an owner has one callback per event, and every window needs this one.
  EventRegistry:RegisterCallback("GoblinHubXP.TextSize", function() measureInPlace() end, window)
  return toggle, function() measureInPlace(true) end
end

-- For a login or a reload, after the session was taken over: opens the window if the player had left it open, with or
-- without a session. While nothing is saved about the window yet, it opens if there is a session.
-- saved: what this character has saved of the tracker. Its field window is { isOpen = whether it is open, isSmall =
-- whether it has its small form, top = where its upper edge belongs, only while the window had to move up from there }.
function ns.openAsLeft(window, saved, hasSession)
  if type(saved.window) ~= "table" then
    saved.window = { isOpen = hasSession }
  end
  window.state = saved.window
  if type(window.state.top) ~= "number" then
    window.state.top = nil
  end
  if window.state.isSmall then
    window.sizeButton:Minimize(nil, true) -- only the picture: no callback, no sound
  end
  if window.state.isOpen then
    window:Show()
    ns.placeWindow(window)
  end
end

-- The lines in the chat

-- Call this at a login, not after a reload: some seconds later one line says that the session is paused, if its window
-- is closed by then. Not at the highest level, where an XP session has stopped by itself.
-- getStatus: as in ns.main. command: what opens the window
function ns.tellPaused(getStatus, command)
  C_Timer.After(SECONDS_BEFORE_CHAT, function()
    local status = getStatus()
    if status.isPaused and not status.isOpen and not status.isHighest then
      ns.say(("Your session is paused. Type %s to open it."):format(command))
    end
  end)
end

-- Says that a session was saved because a new one has begun in another dungeon.
-- name: of the dungeon that the player has entered. isAtOnce: true after a click
function ns.tellSplit(name, isAtOnce)
  local function tell()
    ns.say(("Your session was saved to the history. A new one started in %s."):format(name))
  end
  if isAtOnce then
    tell()
  else
    C_Timer.After(SECONDS_BEFORE_CHAT, tell)
  end
end
