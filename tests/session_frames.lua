-- This file is the same in all our addons that have it.
--
-- What more the tests of a session tracker and of its history need, added to the stand-ins of own_frames.lua: the small
-- form of a tracker, the minimap for the button on its rim, the windows with a list and the mouse on their rows, the
-- names of zones with their signs, and the way of the character from zone to zone and through the doors of dungeons.
-- Also the place for the client's texts that a tracker reads messages by.
-- Not a test of its own.

local standIns = ...

-- The four pieces of the ground of a window, and the call that gives each its color. With the other call the corners
-- would lose their rounding, and a flat color could only get darker. Not seen in the game, only read:
-- Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:404-437, PortraitFrame.lua:120-129
local GROUND_CALLS = {
  BottomLeft = "SetVertexColor", BottomRight = "SetVertexColor", BottomEdge = "SetColorTexture",
  TopSection = "SetColorTexture",
}
local GAME_GROUND = { 31 / 255, 30 / 255, 33 / 255, 0.8 } -- of the client's table GlobalColor

-- What more our frames can do here: a button has a picture for when it is disabled, a picture can lose its colors, and
-- a window has its ground.
-- named: as for the newFrames of own_frames.lua. named.groundLacks is what a later client does not have: "Bg", or the
-- name of one piece. named.failingPiece is the one that raises an error when it gets a color.
local newFrames = standIns.newFrames
function standIns.newFrames(named)
  local created, Own, createOwnFrame = newFrames(named)
  local function createFrame(frameType, name, parent, template)
    local frame = createOwnFrame(frameType, name, parent, template)
    if template ~= "DefaultPanelFlatTemplate" then return frame end
    frame.Bg = createOwnFrame("Frame", nil, frame, "FlatPanelBackgroundTemplate")
    for piece, call in pairs(GROUND_CALLS) do
      local texture = frame.Bg:CreateTexture()
      texture.colors = {} -- each that it has got
      for _, used in ipairs({ "SetVertexColor", "SetColorTexture" }) do
        texture[used] = function(_, ...)
          assert(used == call and piece ~= named.failingPiece, "the ground does not take this color")
          table.insert(texture.colors, table.concat({ ... }, " "))
        end
      end
      frame.Bg[piece] = named.groundLacks ~= piece and texture -- false where there is none
    end
    if named.groundLacks == "Bg" then frame.Bg = false end
    return frame
  end
  local setDisabledTexture = Own.SetDisabledTexture
  function Own:SetDisabledTexture(file)
    setDisabledTexture(self, file)
    self.disabledPicture = self.disabledPicture or self:CreateTexture()
    self.disabledPicture:SetTexture(file)
  end
  function Own:GetDisabledTexture() return self.disabledPicture end
  function Own:SetDesaturated(isDesaturated) self.isDesaturated = isDesaturated end
  return created, Own, createFrame
end

-- Every window of ours has the same dark ground in all four pieces, got it once, and nothing else has that color. If
-- the client lacks a piece or does not let it have a color, each of the others has the color of the game.
-- created: what newFrames returned. names: of all windows of the addon. game: what newFrames got
function standIns.checkGround(game, created, names)
  local DARK, isOurs = "0.086 0.082 0.09 0.94", {}
  local OF_GAME = DARK .. ", " .. table.concat(GAME_GROUND, " ") -- if it was dark already
  local isWhole = not (game.groundLacks or game.failingPiece)
  for _, name in ipairs(names) do isOurs[game[name]] = true end
  for _, object in ipairs(created) do
    local isWindow = object.template == "DefaultPanelFlatTemplate"
    assert(isWindow == (isOurs[object] or false), "a window that the test does not know, or one without the frame")
    assert(object.color ~= DARK and object.tint ~= DARK, "something else has the color of the ground")
    if isWindow and object.Bg then
      for piece in pairs(GROUND_CALLS) do
        local texture = object.Bg[piece]
        local colors = texture and table.concat(texture.colors, ", ") or ""
        if isWhole then
          assert(colors == DARK, ("the color of %s: %s"):format(piece, colors))
        else
          assert(colors == "" or colors == OF_GAME, ("the color of %s, a part of the ground: %s"):format(piece, colors))
        end
      end
    end
  end
end

-- The button of a history that deletes all of its sessions, and the box that asks before. Adds to game:
--   clearButton, clearBox
--   askToClear(): the player clicks on the button
--   clear(): and then on Delete
--   expectClearButton(name, hasSessions, scale): it stands at the lower left, its left edge at the left end of the
--     content, 4 below the lower line of the list and 14 above the edge of the window. It is there only with a session,
--     and its room always. scale: the Text Size
-- created: from newFrames. history: the window. boxes: from newHistoryGlobals
function standIns.addClearing(game, created, history, boxes)
  for _, object in ipairs(created) do
    if object.parent == history.content and object.template == "UIPanelButtonTemplate" then
      assert(not game.clearButton, "the history has a second button")
      game.clearButton = object
    end
  end
  local button, box = game.clearButton, boxes.GOBLINHUBXP_DELETE_ALL_SESSIONS
  game.clearBox = box
  function game.askToClear()
    assert(button:IsVisible() and not button.isDisabled, "the history cannot be cleared")
    button.scripts.OnMouseDown(button, "LeftButton")
    button.scripts.OnMouseUp(button, "LeftButton")
    button.scripts.OnClick(button, "LeftButton", false)
  end
  function game.clear()
    game.askToClear()
    box.press("Delete")
  end
  function game.expectClearButton(name, hasSessions, scale)
    for what, pair in pairs({
      left = { button:GetLeft(), history:GetLeft() + 18 },
      top = { button:GetTop(), history.lowerLine:GetBottom() - 4 },
      bottom = { button:GetBottom(), history:GetBottom() + 14 },
      height = { button:GetTop() - button:GetBottom(), math.max(22, 12 * scale + 8) },
    }) do
      assert(math.abs(pair[1] - pair[2]) < 1e-6, ("%s, %s of the button: %g, expected %g"):format(name, what, pair[1],
        pair[2]))
    end
    assert(button:GetRight() <= history:GetRight() - 14, name .. ": the button ends outside")
    assert(button.text == "Clear History" and not button.isDisabled, name .. ": another button")
    assert(button:IsVisible() == hasSessions, name .. ": the button is there, or it is missing")
  end
end

-- Everything that an addon has saved but its history, in words. account, character: its two saved tables
function standIns.describeOthers(account, character)
  local others = {}
  for key, value in pairs(account) do
    if key ~= "history" then others[key] = value end
  end
  return standIns.describe({ others, character })
end

-- The small form of a tracker

local PLAY, PAUSE = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-", "Interface\\TimeManager\\PauseButton"
local RESET, LIGHT = "Interface\\TimeManager\\ResetButton", "Interface\\Buttons\\UI-Common-MouseHilight ADD"

-- word: "Minimize" or "Maximize", what the arrow has to offer at this moment.
function standIns.clickArrow(window, word)
  local button = window.sizeButton[word .. "Button"]
  button.scripts.OnClick(button, "LeftButton", false)
end

function standIns.clickPlay(window)
  local button = window.playButton
  assert(button:IsVisible() and not button.isDisabled, "the play button cannot be pressed")
  button.scripts.OnClick(button, "LeftButton", false)
end

-- The round arrow at the right end
function standIns.clickSmallReset(window)
  local button = window.smallResetButton
  assert(button:IsVisible() and not button.isDisabled, "Reset in the small form cannot be pressed")
  button.scripts.OnClick(button, "LeftButton", false)
end

-- What stands in the place of the number: its words, and behind " / " the line below them. Nil while the number is
-- there, and never both.
function standIns.readWords(window)
  local words = window.words
  local amount, text = words.amount, words.first.text
  assert(words:IsVisible() ~= window.number:IsVisible(), "the number and its words, or neither of them")
  if not words:IsVisible() then return end
  assert(window.number.text == "", "an old number can come back behind the words")
  assert(not (words.sentence:IsVisible() and amount:IsVisible()), "two lines below the words")
  if words.sentence:IsVisible() then text = text .. " / " .. words.sentence.text end
  if amount:IsVisible() then text = text .. " / " .. amount.sum.text .. " " .. amount.perHour.text end
  return text
end

-- While nothing is saved in a history: how far the two lines of its words are from the upper end of their room, and
-- from its lower end, which is 12 above what is left out or, without that, the lower edge of the list. Both have to be
-- the same, whatever stands below the list. leftOut: the text about what is not saved. scale: the Text Size
function standIns.readWordsPlace(history, leftOut, scale)
  local words = history.words
  local lower = leftOut:IsVisible() and leftOut:GetTop() + 12 or history.list:GetBottom()
  local middle = (words.first:GetTop() + words.first:GetBottom()) / 2
  return ("%g %g"):format(history:GetTop() - 28 - middle - (24 * scale + 2) / 2, words.sentence:GetBottom() - lower)
end

-- Returns every text in sight below the title, so nothing of the large form may be among them, then the picture on the
-- button and whether there is light. created: what newFrames returned.
function standIns.readSmall(window, created)
  assert(window:IsVisible(), "the window is closed")
  assert(not window.barBox:IsVisible() and not window.divider:IsVisible(), "bar or divider in the small form")
  local function isInContent(object)
    return object ~= nil and (object == window.content or isInContent(object.parent))
  end
  local parts = {}
  for _, object in ipairs(created) do
    if object.text and object.text ~= "" and object:IsVisible() and isInContent(object) then
      table.insert(parts, object.text)
    end
  end

  local button = window.playButton
  assert(button:IsVisible(), "no play button in the small form")
  assert(button.disabledArt == PLAY .. "Disabled", "art of the play button while it is disabled")
  assert(button.highlight == LIGHT, "the play button under the mouse")
  local pressed = button.pushed.file .. " " .. button.pushed.tint
  if button.art == PAUSE then
    assert(pressed == PAUSE .. " 0.6 0.6 0.6", "the pause button while it is pressed")
    table.insert(parts, "pause")
  else
    assert(button.art == PLAY .. "Up" and pressed == PLAY .. "Down 1 1 1", "art of the play button")
    table.insert(parts, "play")
  end
  if button.isDisabled then table.insert(parts, "disabled") end
  if window.light:IsVisible() then table.insert(parts, "light") end

  -- Reset is always there, and gray whenever that of the large form is. So no state has to name it.
  local reset = window.smallResetButton
  assert(reset:IsVisible(), "no Reset in the small form")
  assert(reset.isDisabled == window.resetButton.isDisabled, "Reset is not the same in both forms")
  local disabled = reset.disabledPicture
  assert(reset.art == RESET and reset.highlight == LIGHT, "Reset at rest and under the mouse")
  assert(reset.pushed.file .. " " .. reset.pushed.tint == RESET .. " 0.6 0.6 0.6", "Reset while it is pressed")
  assert(disabled.file .. " " .. disabled.tint == RESET .. " 0.5 0.5 0.5" and disabled.isDesaturated,
    "Reset while it is disabled")
  return table.concat(parts, " | ")
end

-- Of the box of the title, arrow, X, box of the clock, "Paused", play button and Reset: left, top, width and height,
-- from the upper left corner of the window. The first four stand in both forms.
-- edgesOf: what addPlaces returned.
function standIns.measureSmall(window, edgesOf)
  local places = {}
  for _, object in ipairs({
    window.TitleContainer, window.sizeButton, window.closeButton, window.clockBox, window.pausedWord, window.playButton,
    window.smallResetButton,
  }) do
    local left, right, top, bottom = edgesOf(object)
    table.insert(places,
      ("%g %g %g %g"):format(left - window:GetLeft(), window:GetTop() - top, right - left, top - bottom))
  end
  return table.concat(places, ", ")
end

-- The minimap, for the globals of a test. Its size is that of the client: Blizzard_Minimap/Mainline/Minimap.xml:56-62,
-- build 71619. It stands in the upper right corner of the screen. It tells only its size, its place and that it is
-- there, so whatever else the addon asks it for, calls on it or writes into it stops the test.
-- Not seen in the game: that its size and its middle can be hidden, or its middle missing, as the client's docs allow
-- it, SimpleScriptRegionAPIDocumentation.lua:145-159, 323-338. And that OnSizeChanged comes with each new size.
-- game: gets minimap, the map itself, and map, which a test can change: x and y, its middle in units of the screen,
--   width, scale, hides, "width", "middle" or "both" for what it hides, and isMissing, true if it tells no place at
--   all. With its middle it also hides its edges. Also sizeMap(width, isSilent), which tells of the new size unless
--   isSilent is true.
-- writable: from newWritable. It gets GetMinimapShape, which is missing without an addon that changes the shape.
-- created: from newFrames
function standIns.addMinimap(game, globals, writable, created, uiParent)
  local map = { x = uiParent.width - 125, y = uiParent.height - 145, width = 198, scale = 1 }
  local function hides(what) return map.hides == what or map.hides == "both" end
  local function getEdge(middle, side) -- in units of its own scale
    return function()
      if map.isMissing then return end
      return hides("middle") and standIns.HIDDEN_NUMBER or map[middle] / map.scale + side * map.width / 2
    end
  end
  local getX, getY = getEdge("x", 0), getEdge("y", 0)
  local minimap = standIns.strict("Minimap", {
    GetWidth = function() return hides("width") and standIns.HIDDEN_NUMBER or map.width end,
    GetCenter = function()
      if not map.isMissing then return getX(), getY() end
    end,
    GetLeft = getEdge("x", -1), GetRight = getEdge("x", 1), GetTop = getEdge("y", 1), GetBottom = getEdge("y", -1),
    GetEffectiveScale = function() return map.scale end, GetFrameLevel = function() return 1 end,
    IsVisible = function() return uiParent:IsVisible() end,
  })
  game.minimap, game.map, globals.Minimap, writable.GetMinimapShape = minimap, map, minimap, true
  function game.sizeMap(width, isSilent)
    map.width = width
    for index = 1, isSilent and 0 or #created do
      local frame = created[index]
      if frame.covers == minimap and frame.scripts.OnSizeChanged then
        frame.scripts.OnSizeChanged(frame, width, width)
      end
    end
  end
end

-- Whether the button on the rim has its pause sign: a black disc of 12 and two white bars on it, all three or none.
-- created: from newFrames
function standIns.hasPauseSign(game, created)
  local shown = {}
  for _, object in ipairs(created) do
    if object.parent == game.GoblinHubXPMinimapButton and (object.width == 12 or object.color == "1 1 1") then
      table.insert(shown, object:IsVisible())
    end
  end
  assert(#shown == 3 and shown[1] == shown[2] and shown[2] == shown[3], "the parts of the pause sign")
  return shown[1]
end

-- Opens a window that stands where the XP window will, with nothing in it.
-- tracker: as for ns.placeWindow.
function standIns.openPlain(ns, width, height, tracker)
  local window = ns.createWindow("GoblinHubXPPlain", "Plain")
  ns.makeMovable(window, function() end)
  window:SetSize(width, height)
  window:Show()
  ns.placeWindow(window, tracker)
  return window
end

-- The mouse of a test on the rows of a list and on their X, by its place on the screen. It rests above the screen until
-- a test moves it. The list itself has it where no row is, if it hears that the mouse leaves. game gets nextFrame,
-- point, pointAtX, pointAway, cover, click, askToDelete and dragRow.
-- created, Own: from newFrames. edgesOf: from addPlaces, which comes first. uiParent: as for addPlaces.
-- getRow: returns the row that a test means with the first argument of these.
function standIns.addRowMouse(game, created, Own, edgesOf, uiParent, getRow)
  local function getRestingPlace() return 0, uiParent.height + 1 end -- from the lower left corner of the screen
  local mouse = {}
  mouse.x, mouse.y = getRestingPlace()

  local function isMouseIn(object, left, right, top, bottom) -- numbers: how much the area is smaller than the object
    local leftEdge, rightEdge, topEdge, bottomEdge = edgesOf(object)
    if not leftEdge then return false end -- without a place, as after an error of the addon
    return mouse.x >= leftEdge + left and mouse.x <= rightEdge - right
      and mouse.y <= topEdge - top and mouse.y >= bottomEdge + bottom
  end
  function Own:IsMouseOver() return isMouseIn(self, 0, 0, 0, 0) end
  function Own:SetHitRectInsets(...) self.insets = { ... } end

  -- The list that a row or its X lies in, nil for everything else
  local function listOf(object)
    while object and rawget(object, "scripts") do -- not a window of the game
      if rawget(object, "getRows") then return object end
      object = object.parent
    end
  end
  -- A row gets the mouse only within its list, which cuts it off.
  local function getsMouse(object)
    if not object.scripts.OnEnter and not object.scripts.OnLeave or not object:IsVisible() then return false end
    local list, insets = listOf(object), object.insets or { 0, 0, 0, 0 }
    return list ~= nil and list:IsMouseOver() and isMouseIn(object, unpack(insets))
  end
  -- Gives the mouse to what lies under it by now, as the game does in the next frame. An X lies above its row, and that
  -- above its list.
  function game.nextFrame()
    local before, focus = mouse.focus, nil
    for index = 1, mouse.isCovered and 0 or #created do
      if getsMouse(created[index]) then focus = created[index] end
    end
    if focus == before then return end
    mouse.focus = focus
    if before then before.scripts.OnLeave(before) end
    if focus and focus.scripts.OnEnter then
      focus.scripts.OnEnter(focus)
      game.nextFrame() -- the X that has just appeared may lie under the mouse
    end
  end
  -- Whether something loses the mouse as soon as it is hidden is not known, so a test can choose with leavesAtOnce.
  local setShown = Own.SetShown
  function Own:SetShown(shown)
    setShown(self, shown)
    local focus = mouse.focus
    if focus and not focus:IsVisible() then
      mouse.focus = nil
      if game.leavesAtOnce then focus.scripts.OnLeave(focus) end
    end
  end

  -- Moves the mouse to the middle of a visible row or of its X. right, down: how far from the middle.
  local function moveMouse(object, right, down)
    local leftEdge, rightEdge, topEdge, bottomEdge = edgesOf(object)
    mouse.x, mouse.y = (leftEdge + rightEdge) / 2 + (right or 0), (topEdge + bottomEdge) / 2 - (down or 0)
    game.nextFrame()
  end
  function game.point(row, right, down) moveMouse(getRow(row), right, down) end
  function game.pointAtX(row, right, down) moveMouse(getRow(row).delete, right, down) end
  function game.pointAway()
    mouse.x, mouse.y = getRestingPlace()
    game.nextFrame()
  end
  -- Another window appears between the mouse and the history, or goes away.
  function game.cover(isCovered)
    mouse.isCovered = isCovered
    game.nextFrame()
  end

  -- What the game tells a frame of a mouse button. Nothing without a handler, and no click that it has not asked for:
  -- without RegisterForClicks a button hears only of the left one.
  local function tell(frame, script, ...)
    if frame.scripts[script] then frame.scripts[script](frame, ...) end
  end
  local function tellClick(frame, mouseButton)
    if (frame.clicks or "LeftButtonUp"):find(mouseButton .. "Up", 1, true) then
      tell(frame, "OnClick", mouseButton, false)
    end
  end
  -- The player presses a mouse button where the mouse is and lets go. Only the uppermost frame there hears of it, so a
  -- row nothing of a click on its X. mouseButton: "LeftButton" if left out
  function game.click(mouseButton)
    local frame = assert(mouse.focus, "there is nothing below the mouse")
    assert(frame.scripts.OnClick, "this part of the list takes no clicks")
    mouseButton = mouseButton or "LeftButton"
    tell(frame, "OnMouseDown", mouseButton)
    tell(frame, "OnMouseUp", mouseButton)
    tellClick(frame, mouseButton)
  end
  function game.askToDelete(row)
    game.pointAtX(row)
    game.click()
  end

  -- The player presses the left button on a row, moves the mouse and lets go. The window goes with the mouse, so that
  -- stays on the same row. right, down: how far. meanwhile: what happens before the player lets go, nil for nothing.
  -- What the client says at the end is not known, so a test can choose:
  --   game.clickAfterDrag: "first" for a click before the end of the drag, "last" for one after it, nil for none
  --   game.forgetsHiddenRows: true if a row that was hidden meanwhile hears nothing more
  function game.dragRow(index, right, down, meanwhile)
    game.point(index)
    local row = mouse.focus
    local list = listOf(row)
    local window = list.parent.parent
    assert(row.dragButton == "LeftButton", "a drag that begins on this row does not reach the window")
    tell(row, "OnMouseDown", "LeftButton")
    tell(row, "OnDragStart", "LeftButton")
    assert(window.isMoving, "the window does not follow the mouse")
    local left, _, top = edgesOf(window)
    window.points = { TOPLEFT = {
      relativeTo = uiParent, relativePoint = "BOTTOMLEFT", x = left + right, y = top - down,
    } }
    mouse.x, mouse.y = mouse.x + right, mouse.y - down
    local wasHidden = false
    if meanwhile then
      local onHide = row.scripts.OnHide
      function row.scripts.OnHide(...)
        wasHidden = true
        onHide(...)
      end
      meanwhile()
      row.scripts.OnHide = onHide
      game.nextFrame()
    end
    if wasHidden and game.forgetsHiddenRows then return end
    if game.clickAfterDrag == "first" then tellClick(row, "LeftButton") end
    tell(row, "OnDragStop")
    tell(row, "OnMouseUp", "LeftButton")
    if game.clickAfterDrag == "last" then tellClick(row, "LeftButton") end
  end
end

-- Gives an entry of a history the zones it was spent in, and the name of the first. Returns the entry.
-- Each zone: { name, seconds, kind }, the longest first, no kind for an open zone.
function standIns.spendIn(entry, ...)
  entry.zones = {}
  for index, zone in ipairs({ ... }) do
    entry.zones[index] = { name = zone[1], seconds = zone[2], kind = zone[3] }
  end
  entry.zone = entry.zones[1].name
  return entry
end

-- The name of a zone in a row or at the top of a history, together with the signs in sight beside it.
-- zone: the text. created: from newFrames. Returns {
--   words: from left to right, such as "[dungeon] Deadmines" or "Westfall + [raid]"
--   places: how far each of these parts begins from the first one, and how wide it is
--   left, right, middle: of the whole, on the screen
-- }
function standIns.readZone(zone, created)
  local parts = { { left = zone:GetLeft(), right = zone:GetRight(), word = zone.text } }
  local middle = (zone:GetTop() + zone:GetBottom()) / 2
  for _, object in ipairs(created) do
    local word = object.parent == zone.parent and (object.atlas or ""):match("^questlog%-questtypeicon%-(%a+)$")
    if word and object:IsVisible() then
      assert(not object.usesArtSize and not object.isTinted, "the sign has the size of its art or a tint")
      assert(object.width == object.height, "the sign is not a square")
      assert(math.abs((object:GetTop() + object:GetBottom()) / 2 - middle) < 1e-6, "the sign is not in the middle")
      table.insert(parts, { left = object:GetLeft(), right = object:GetRight(), word = "[" .. word .. "]" })
    end
  end
  table.sort(parts, function(one, other) return one.left < other.left end)
  local words, places = {}, {}
  for index, part in ipairs(parts) do
    words[index] = part.word
    places[index] = ("%g %g"):format(part.left - parts[1].left, part.right - part.left)
  end
  return {
    words = table.concat(words, " "), places = table.concat(places, ", "),
    left = parts[1].left, right = parts[#parts].right, middle = middle,
  }
end

-- Lets a test look at the names in a history. game gets names, bestName, namePlaces and bestNamePlaces.
-- window: the history. list: what has getRows. bestZone: the name at the top. created: from newFrames.
function standIns.addNames(game, window, list, bestZone, created)
  -- Of each visible row from the top down, with the signs
  function game.names()
    local names = {}
    for index, row in ipairs(list.getRows()) do names[index] = standIns.readZone(row.zone, created).words end
    return table.concat(names, "\n")
  end
  function game.bestName() return standIns.readZone(bestZone, created).words end
  -- Of a visible row: where the whole begins, its middle from the top of the row, and the places of its parts
  function game.namePlaces(index)
    local row = list.getRows()[index]
    local zone = standIns.readZone(row.zone, created)
    return ("%g %g: %s"):format(zone.left - row:GetLeft(), row:GetTop() - zone.middle, zone.places)
  end
  -- At the top: how far the middle of the whole is from that of the number, its middle from the top of the window, and
  -- the places of its parts
  function game.bestNamePlaces()
    local zone = standIns.readZone(bestZone, created)
    local distance = (zone.left + zone.right - window.number:GetLeft() - window.number:GetRight()) / 2
    return ("%.3f %g: %s"):format(math.abs(distance), window:GetTop() - zone.middle, zone.places)
  end
end

-- Lets a test move the character. game gets walk, travel, goTo and zoneEvents. It has fire and pass, and its
-- GetRealZoneText goes by the field zone. created: from newFrames.
function standIns.addTravel(game, created)
  -- Into another open zone, without a loading screen
  function game.walk(zone)
    game.zone, game.instance = zone, nil
    game.fire("ZONE_CHANGED_NEW_AREA")
  end
  -- Through a loading screen of so many seconds, with the events in the order of the client. name and kind of a
  -- dungeon, a raid or a battleground, nothing for an open zone
  function game.travel(seconds, zone, name, kind)
    game.fire("PLAYER_LEAVING_WORLD")
    game.pass(seconds)
    game.zone, game.instance = zone, name and { name, kind }
    game.fire("PLAYER_ENTERING_WORLD", false, false)
    game.fire("ZONE_CHANGED_NEW_AREA")
  end
  -- The same with a place as { zone, name, kind }, a loading screen of 5 seconds, and the 3 seconds after it in which
  -- the trackers ask again. late: when the game tells the new place: nil at once, "second event", or 1 or 3 for just
  -- before as many seconds are over
  function game.goTo(place, late)
    local function arrive() game.zone, game.instance = place[1], place[2] and { place[2], place[3] } end
    game.fire("PLAYER_LEAVING_WORLD")
    game.pass(5)
    if not late then arrive() end
    game.fire("PLAYER_ENTERING_WORLD", false, false)
    if late == "second event" then arrive() end
    game.fire("ZONE_CHANGED_NEW_AREA")
    for second = 1, 3 do
      if late == second then arrive() end
      game.pass(1)
      if game.nextFrame then game.nextFrame() end -- where pass does not call back by itself
    end
  end
  -- What the trackers listen to, of the two events that come only with a change of zone
  function game.zoneEvents()
    local events = {}
    for _, frame in ipairs(created) do
      -- Who looks for items that quests have left hears of loading screens all the time.
      local isOfLeftovers = frame.events.QUEST_PROGRESS
      for _, event in ipairs({ "PLAYER_LEAVING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
        if frame.events[event] and not isOfLeftovers then table.insert(events, event) end
      end
    end
    return table.concat(events, " ")
  end
end

-- Sessions that lead through several zones. Both trackers have to note the same, so the tests of both play them.
-- hidden: a value that the game hides. Returns [name] = {
--   start: where the player presses Start, as for travel: { text of the zone, name, kind }. The Barrens if left out
--   play(game, earn, relog): what happens until Reset. Returns the game of the last login.
--     earn(game) earns something. relog(game, arrival, place, change) returns the game after a "login" or a "reload"
--     at a place, { text of the zone, name, kind }. change gets the saved session and may be left out.
--   needsButtons: true if play presses a button of the large window
--   seconds, zone, zones: what the entry has to say, zones as listZones does
-- }
function standIns.newJourneys(hidden)
  -- Inside, the text of the zone is not the name of the dungeon.
  local BARRENS, ORGRIMMAR = { "The Barrens" }, { "Orgrimmar" }
  local CAVERNS = { "The Barrens", "Wailing Caverns", "party" }
  return {
    -- With a minute or more, the first dungeon ends the session, so the longer time outside comes after it.
    ["on the way to a dungeon"] = {
      play = function(game, earn)
        earn(game)
        game.pass(40)
        game.travel(15, unpack(CAVERNS))
        earn(game)
        game.pass(3120)
        game.travel(20, unpack(BARRENS))
        game.pass(440)
        game.travel(20, unpack(ORGRIMMAR))
        game.pass(5)
        return game
      end,
      seconds = 3660, zone = "Wailing Caverns", zones = "Wailing Caverns party 3120, The Barrens 480",
    },
    ["a loading screen"] = {
      play = function(game, earn)
        earn(game)
        game.pass(100)
        game.travel(15, "Ashenvale")
        game.pass(200)
        return game
      end,
      seconds = 315, zone = "Ashenvale", zones = "Ashenvale 200, The Barrens 100",
    },
    ["into another zone without a loading screen"] = {
      play = function(game, earn)
        earn(game)
        game.pass(300)
        game.walk("Ashenvale")
        game.pass(1500)
        return game
      end,
      seconds = 1800, zone = "Ashenvale", zones = "Ashenvale 1500, The Barrens 300",
    },
    ["paused on the way"] = {
      start = CAVERNS, needsButtons = true,
      play = function(game, earn)
        earn(game)
        game.pass(600)
        game.press("Pause")
        game.travel(15, unpack(ORGRIMMAR))
        game.pass(345)
        game.press("Resume")
        game.pass(120)
        return game
      end,
      seconds = 720, zone = "Wailing Caverns", zones = "Wailing Caverns party 600, Orgrimmar 120",
    },
    ["reload inside"] = {
      play = function(game, earn, relog)
        earn(game)
        game.pass(40)
        game.travel(15, unpack(CAVERNS))
        game.pass(300)
        game = relog(game, "reload", CAVERNS)
        game.pass(400)
        game.travel(15, unpack(BARRENS))
        game.pass(20)
        return game
      end,
      seconds = 790, zone = "Wailing Caverns", zones = "Wailing Caverns party 700, The Barrens 60",
    },
    ["logout inside"] = {
      start = CAVERNS, needsButtons = true,
      play = function(game, earn, relog)
        earn(game)
        game.pass(600)
        game = relog(game, "login", ORGRIMMAR)
        game.pass(50)
        game.press("Resume")
        game.pass(900)
        return game
      end,
      seconds = 1500, zone = "Orgrimmar", zones = "Orgrimmar 900, Wailing Caverns party 600",
    },
    ["login inside"] = {
      needsButtons = true,
      play = function(game, earn, relog)
        earn(game)
        game.pass(50)
        game.travel(0, unpack(CAVERNS))
        game.pass(900)
        game = relog(game, "login", CAVERNS)
        game.press("Resume")
        game.pass(300)
        game.travel(0, unpack(BARRENS))
        game.pass(550)
        return game
      end,
      seconds = 1800, zone = "Wailing Caverns", zones = "Wailing Caverns party 1200, The Barrens 600",
    },
    ["hidden in a battleground"] = {
      play = function(game, earn)
        earn(game)
        game.pass(60)
        game.travel(15, "Warsong Gulch", "Warsong Gulch", hidden)
        earn(game)
        game.pass(600)
        return game
      end,
      seconds = 675, zone = "Warsong Gulch", zones = "Warsong Gulch 600, The Barrens 60",
    },
    ["everything is hidden"] = {
      start = { hidden, hidden, hidden },
      play = function(game, earn)
        earn(game)
        game.pass(600)
        game.travel(15, "Ashenvale")
        game.pass(1800)
        game.travel(15, hidden, hidden, hidden)
        earn(game)
        game.pass(300)
        return game
      end,
      seconds = 2730, zone = "Ashenvale", zones = "Ashenvale 1800",
    },
  }
end

standIns.places = { -- as for game.goTo. Inside, the text of the zone is that of the zone in front of the door.
  PLAGUELANDS = { "Eastern Plaguelands" }, TIRISFAL = { "Tirisfal Glades" },
  STRATHOLME = { "Eastern Plaguelands", "Stratholme", "party" },
  SCHOLOMANCE = { "Western Plaguelands", "Scholomance", "party" },
  MONASTERY = { "Tirisfal Glades", "Scarlet Monastery", "party" },
  DEPTHS = { "Blackrock Mountain", "Blackrock Depths", "party" },
  CORE = { "Blackrock Mountain", "Molten Core", "raid" },
  VALLEY = { "Alterac Valley", "Alterac Valley", "pvp" },
}

-- What happens at the doors of dungeons, for the tests of both trackers. hidden: a value that the game hides.
-- Returns [name] = {
--   stays: the way of the character, each { place, seconds, amount }. The player presses Start at the first place. The
--     amount is earned at the beginning, 3 seconds after the loading screen. Those 3 belong to the seconds, and the 5
--     of the loading screen come after them.
--   sessions: what has to come of it, each "name seconds amount". The last one still runs, and its name is the place
--     where it has begun.
-- }
function standIns.newDoors(hidden)
  local places = standIns.places
  local PLAGUELANDS, TIRISFAL, STRATHOLME = places.PLAGUELANDS, places.TIRISFAL, places.STRATHOLME
  local SCHOLOMANCE, MONASTERY, VALLEY = places.SCHOLOMANCE, places.MONASTERY, places.VALLEY
  local doors = {
    ["Two dungeons without Reset"] = {
      { { STRATHOLME, 2400, 50 }, { PLAGUELANDS, 300, 0 }, { SCHOLOMANCE, 600, 30 } },
      "Stratholme 2710 50", "Scholomance 600 30" },
    ["From the open world"] = { { { PLAGUELANDS, 1500, 20 }, { STRATHOLME, 600, 10 } },
      "Eastern Plaguelands 1505 20", "Stratholme 600 10" },
    ["Straight from one dungeon into the other"] = { { { STRATHOLME, 1000, 10 }, { SCHOLOMANCE, 600, 5 } },
      "Stratholme 1005 10", "Scholomance 600 5" },
    ["Into a raid"] = { { { places.DEPTHS, 1000, 10 }, { places.CORE, 600, 5 } },
      "Blackrock Depths 1005 10", "Molten Core 600 5" },
    ["There and back"] = { { { STRATHOLME, 1200, 10 }, { SCHOLOMANCE, 1200, 20 }, { STRATHOLME, 1200, 30 } },
      "Stratholme 1205 10", "Scholomance 1205 20", "Stratholme 1200 30" },

    ["Dying and walking back"] = { { { STRATHOLME, 600, 10 }, { PLAGUELANDS, 240, 0 }, { STRATHOLME, 600, 10 } },
      "Stratholme 1450 20" },
    ["A new copy"] = { { { STRATHOLME, 600, 10 }, { PLAGUELANDS, 30, 0 }, { STRATHOLME, 600, 10 } },
      "Stratholme 1240 20" },
    ["Another wing"] = {
      { { MONASTERY, 600, 10 }, { TIRISFAL, 30, 0 }, { MONASTERY, 600, 10 }, { MONASTERY, 600, 10 } },
      "Scarlet Monastery 1845 30" },
    ["Battleground in between"] = { { { STRATHOLME, 600, 10 }, { VALLEY, 900, 5 }, { STRATHOLME, 600, 10 } },
      "Stratholme 2110 25" },
    ["Battleground and then another dungeon"] = {
      { { STRATHOLME, 600, 10 }, { VALLEY, 300, 5 }, { SCHOLOMANCE, 600, 10 } },
      "Stratholme 910 15", "Scholomance 600 10" },
    ["Questing after the dungeon"] = { { { STRATHOLME, 1800, 10 }, { PLAGUELANDS, 3600, 40 } }, "Stratholme 5405 50" },

    ["Start at the entrance"] = { { { PLAGUELANDS, 40, 3 }, { STRATHOLME, 1200, 0 } }, "Eastern Plaguelands 1245 3" },
    ["And then the next dungeon"] = { { { PLAGUELANDS, 40, 3 }, { STRATHOLME, 1200, 0 }, { SCHOLOMANCE, 600, 5 } },
      "Stratholme 1250 3", "Scholomance 600 5" },
    ["One full minute"] = { { { PLAGUELANDS, 55, 3 }, { STRATHOLME, 600, 5 } },
      "Eastern Plaguelands 60 3", "Stratholme 600 5" },
    ["Short and empty"] = { { { STRATHOLME, 30, 0 }, { SCHOLOMANCE, 100, 0 } }, "Stratholme 135 0" },
    ["Two dungeons in the first minute, then the first one"] = {
      { { STRATHOLME, 20, 4 }, { SCHOLOMANCE, 20, 0 }, { PLAGUELANDS, 300, 0 }, { STRATHOLME, 600, 5 } },
      "Eastern Plaguelands 355 4", "Stratholme 600 5" },

    ["Hidden name"] = { { { STRATHOLME, 600, 10 }, { { hidden, hidden, "party" }, 100, 10 }, { SCHOLOMANCE, 600, 5 } },
      "Stratholme 710 20", "Scholomance 600 5" },
    ["Hidden name, the zone is told"] = { { { STRATHOLME, 600, 10 }, { { "Dire Maul", hidden, "party" }, 100, 10 } },
      "Stratholme 705 20" },
    ["Hidden kind"] = { { { STRATHOLME, 600, 10 }, { { "Dire Maul", "Dire Maul", hidden }, 100, 10 } },
      "Stratholme 705 20" },
  }
  for name, door in pairs(doors) do doors[name] = { stays = door[1], sessions = { unpack(door, 2) } } end
  return doors
end

-- Plays one of them after Start. late: as for game.goTo. earn(amount) earns it.
function standIns.playDoors(game, stays, late, earn)
  for index, stay in ipairs(stays) do
    if index > 1 then game.goTo(stay[1], late) end
    if stay[3] > 0 then earn(stay[3]) end
    game.pass(stay[2] - (index > 1 and 3 or 0))
  end
end

-- The zones of a session or of an entry in words, in their order: name, kind if there is one, seconds. "none" for nil.
function standIns.listZones(zones)
  if not zones then return "none" end
  local lines = {}
  for index, zone in ipairs(zones) do
    lines[index] = ("%s%s %.10g"):format(zone.name, zone.kind and " " .. zone.kind or "", zone.seconds)
  end
  return table.concat(lines, ", ")
end

-- Everything of the game that only the windows with a list need, for the globals of a test, with the boxes for
-- questions. Also the kind of place that the character is in, which Zones.lua asks for.
-- Also returns the box that asks before a gold session is deleted, and all of them, as newQuestions does.
-- createFrame: what newFrames returned. game: what the test looks at. In a dungeon, a raid or a battleground its field
-- instance is { name, kind }, as the client tells them, and outside it is nil. Its field has24Hours is true once the
-- player has set the clock of the game to 24 hours.
function standIns.newHistoryGlobals(createFrame, game)

  local rowTemplates = {} -- [name] = the type of the frame, for those of the addon. Only the list of loot has one.
  local lootWindow = io.open("LootWindow.xml")
  for line in lootWindow and lootWindow:lines() or function() end do
    local frameType, name = line:match('<(%a+) name="(.-)" virtual="true"/>')
    if name then rowTemplates[name] = frameType end
  end
  if lootWindow then lootWindow:close() end

  local function newView()
    local view = {}
    function view:SetElementExtent(extent) self.rowHeight = extent end
    function view:SetPanExtent(extent) self.step = extent end
    -- ScrollBoxListView.lua:478-507 and Blizzard_SharedXMLBase/FrameFactory.lua:12-41: the type or a template
    function view:SetElementInitializer(typeOrTemplate, initialize)
      self.template = rowTemplates[typeOrTemplate] and typeOrTemplate
      self.frameType, self.initialize = rowTemplates[typeOrTemplate] or typeOrTemplate, initialize
      assert(self.frameType == "Frame" or self.frameType == "Button", "a row should be a plain frame or a button")
    end
    return view
  end

  -- Turns a frame into the game's list: it hands rows only to the entries in view, takes them back from the others, and
  -- calls the initializer for each row that gets another entry. Like the real one it knows its place as a share of the
  -- way to the end, keeps the distance in units when it gets other entries, and draws at once when its size changes.
  -- Blizzard_SharedXML/Shared/Scroll/ScrollBox.lua:154-203, 389-397, 703, 855 and ScrollBoxStride.lua:77
  -- With another provider all rows are taken back first. If only some of its entries come or go, a row stays with its
  -- entry, wherever that stands now: ScrollBoxListView.lua:692-768 in the same folder.
  -- For the tests it has scroll, getRows and takeCost.
  local function initList(list, scrollBar, view)
    -- How many rows are in sight in the list of a window. One that hangs at a window has as many as it needs, and there
    -- one notch of the mouse wheel moves one row, which is twice the step: ScrollController.lua:73-93, 152.
    local isInWindow = list.parent.parent.template == "DefaultPanelFlatTemplate"
    local visibleRows = list.parent.parent == game.GoblinHubXPLoot and 10 or 5
    list.scrollBar = scrollBar
    local provider, share = { entries = {} }, 0
    local fullHeight = 0 -- of all rows, worked out only when the list gets other entries
    local rowByEntry, freeRows = {}, {}
    local inSight = {} -- the entries that have a row, from the top down
    local callbacks = {} -- [owner] = function for OnScroll
    local isUpdating = false

    -- What the client does by itself whenever a list gets other entries, however few: it wants to know the template of
    -- each entry, in sight or not. What it has learned of a template it remembers until the next time. Of a plain type
    -- it learns nothing, so it asks anew for each entry, and for each row that it hands out. One question is two
    -- SetAttribute and one C_XMLUtil.GetTemplateInfo. ScrollBox.lua:154-174, 724, ScrollBoxLinearView.lua:219-223,
    -- ScrollBoxListView.lua:573-600, Blizzard_SharedXMLBase/TemplateInfoCache.lua:18-35, 46-52, FrameFactory.lua:12-26
    local looked, asked = 0, 0
    local function lookAtAll(count)
      looked = looked + count
      asked = asked + (view.template and math.min(count, 1) or count)
    end
    -- Returns how many entries the client has looked at since the last time, how many questions it has asked, and how
    -- many entries the list has now.
    function list.takeCost()
      local lookedBefore, askedBefore = looked, asked
      looked, asked = 0, 0
      return lookedBefore, askedBefore, #provider.entries
    end

    -- The game hides such a row and takes its anchors: Blizzard_SharedXMLBase/Pools.lua:519-522, 661
    local function release(isKept)
      for index = #inSight, 1, -1 do -- from the end, so that the rows come back in the same order
        local entry = inSight[index]
        if not isKept[entry] then
          local row = rowByEntry[entry]
          rowByEntry[entry] = nil
          table.remove(inSight, index)
          row:Hide()
          row:ClearAllPoints()
          table.insert(freeRows, row)
        end
      end
    end

    local function getRange() return math.max(0, fullHeight - (list.height or 0)) end
    local function getDistance() return math.floor(getRange() * share + 0.5) end

    -- Returns the rows that are new, each with its entry.
    local function layOut()
      local entries, isVisible, new = provider.entries, {}, {}
      if #entries == 0 then
        release({})
        return new
      end
      assert(not isInWindow and list.height % view.rowHeight == 0 or list.height == visibleRows * view.rowHeight,
        "the list is not five rows high, or ten for the loot")
      assert(view.step == view.rowHeight / (isInWindow and 1 or 2), "the mouse wheel goes by another row height")
      local distance = getDistance()
      local first = 1 + math.floor(distance / view.rowHeight)
      local last = math.min(#entries, math.ceil((distance + list.height) / view.rowHeight))
      assert(first <= last, "the list stands beyond its last row")

      for index = first, last do isVisible[entries[index]] = true end
      release(isVisible)
      inSight = {}
      for index = first, last do
        local entry = entries[index]
        inSight[index - first + 1] = entry
        local row = rowByEntry[entry]
        if not row then
          if not view.template then asked = asked + 1 end
          row = table.remove(freeRows) or createFrame(view.frameType, nil, list)
          row.template = view.template -- not for createFrame, which would give it the parts of a template of the game
          rowByEntry[entry] = row
          table.insert(new, { row, entry })
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, distance - (index - 1) * view.rowHeight)
        row:SetSize(list.width, view.rowHeight)
        row:Show()
      end
      return new
    end
    -- ScrollBox.lua:762-798. Whatever changes the list meanwhile, such as a handler of a row that is taken back, or one
    -- of OnScroll, would not be drawn by the client before the next change. Here it stops the test. OnScroll comes with
    -- every update, also if the list has not moved, and before the new rows are drawn: 264-277, 786-790.
    local function update()
      assert(not isUpdating, "the list is changed while it draws itself")
      isUpdating = true
      local isWithoutError, message = pcall(function()
        local new = layOut()
        for owner, func in pairs(callbacks) do func(owner, share) end
        for _, row in ipairs(new) do view.initialize(unpack(row)) end
      end)
      isUpdating = false -- as in the client, which goes on after an error in a row
      if not isWithoutError then error(message, 0) end
    end

    local function standAt(distance)
      local range = getRange()
      share = range > 0 and math.max(0, math.min(distance / range, 1)) or 0
      update()
    end
    -- ScrollBox.lua:154-194: the entries may be others, but the distance from the top stays, so the top stays the top.
    local function updateEntries()
      local distance = getRange() * share
      lookAtAll(#provider.entries)
      fullHeight = #provider.entries * (view.rowHeight or 0)
      standAt(distance)
    end
    local function setProvider(newProvider)
      release({})
      provider.onChange = nil
      provider = newProvider
      provider.onChange = updateEntries
      updateEntries()
    end

    local setSize = list.SetSize
    function list.SetSize(...)
      setSize(...)
      update()
    end
    function list.RemoveDataProvider() setProvider({ entries = {} }) end
    function list.SetDataProvider(_, newProvider, keepsPlace)
      setProvider(newProvider)
      if not keepsPlace then standAt(0) end
    end
    -- ScrollController.lua:160 and Blizzard_SharedXMLBase/MathUtil.lua:4, 91. True also if there is nothing to scroll.
    function list.IsAtBegin() return math.abs(share) < 0.000001 end
    -- ScrollBox.lua:296-318. Without the second value it may glide, which the template forbids: ScrollBox.xml:24
    function list.ScrollToBegin(_, isAtOnce)
      assert(isAtOnce == true, "the list may glide")
      if not list.IsAtBegin() then standAt(0) end
    end
    -- Blizzard_SharedXMLBase/CallbackRegistry.lua:112-142. An owner has one callback for each event.
    function list.RegisterCallback(_, event, func, owner)
      assert(event == "OnScroll" and type(func) == "function" and type(owner) == "table", "a callback of the list")
      callbacks[owner] = func
    end
    function list.ScrollToElementData(_, wanted)
      for index, entry in ipairs(provider.entries) do
        if entry == wanted then -- in the middle, if possible
          standAt((index - 1) * view.rowHeight - (list.height - view.rowHeight) / 2)
        end
      end
    end
    function list.FindFrame(_, entry) return rowByEntry[entry] end
    -- As in ScrollBoxListView.lua:155, it ends when the function answers.
    function list.ForEachFrame(_, func)
      for _, entry in ipairs(inSight) do
        if func(rowByEntry[entry], entry) then return end
      end
    end

    function list.scroll(rows) standAt(getDistance() + rows * view.rowHeight) end
    function list.getRows() -- from the top down
      local rows = {}
      for index, entry in ipairs(inSight) do rows[index] = rowByEntry[entry] end
      return rows
    end
  end

  -- What a list shows. It copies the list it gets, but not the entries. Whoever puts one in with InsertAtIndex changes
  -- the list on the screen at once: Blizzard_SharedXML/DataProvider.lua:14-107, ScrollBoxListView.lua:333-351. Of what
  -- else changes in the table behind it, which GetCollection returns, the list hears nothing until then.
  local function newProvider(entries)
    local provider = { entries = {} }
    for index, entry in ipairs(entries) do provider.entries[index] = entry end -- a list can be too long for unpack
    function provider:GetSize() return #self.entries end
    function provider:GetCollection() return self.entries end
    function provider:InsertAtIndex(entry, index)
      assert(type(entry) == "table", "the list would draw all of its rows anew") -- ScrollBoxListView.lua:711-719
      assert(index >= 1 and index <= #self.entries + 1, "an entry beyond the end of the list")
      table.insert(self.entries, index, entry)
      if self.onChange then self.onChange() end
    end
    return provider
  end

  local questionGlobals, boxes = standIns.newQuestions()
  local globals = {
    pcall = pcall, error = error, unpack = unpack, -- for the ground of a window, and so that no error stops others
    PANEL_BACKGROUND_COLOR = { GetRGBA = function() return unpack(GAME_GROUND) end },
    -- The game's, which gets the errors that the addon has caught and hands on. A test that expects some has the list
    -- game.reported. Any other one stops.
    geterrorhandler = function()
      return function(message)
        if not game.reported then error(message, 0) end
        table.insert(game.reported, message)
      end
    end,
    BreakUpLargeNumbers = function(number)
      assert(number == math.floor(number), "a number with fractions")
      local text = ("%d"):format(number):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
      return text
    end,
    DELETE = "Delete", CANCEL = "Cancel",
    CreateScrollBoxListLinearView = newView,
    ScrollUtil = { InitScrollBoxListWithScrollBar = initList },
    ScrollBoxConstants = standIns.strict("ScrollBoxConstants", {
      RetainScrollPosition = true, DiscardScrollPosition = false, NoScrollInterpolation = true,
    }),
    BaseScrollBoxEvents = standIns.strict("BaseScrollBoxEvents", { OnScroll = "OnScroll" }),
    CreateDataProvider = newProvider,
    date = function(format, seconds)
      assert(format == "*t", "date is asked for something else")
      if seconds >= 32536850400 then return nil end -- on Windows there is no date after the year 3000
      return os.date("!*t", seconds) -- in UTC, so that a test sees the same day everywhere
    end,
    FormatShortDate = function(day, month, year) return ("%d/%02d/%02d"):format(month, day, year) end,
    -- Blizzard_SharedXML/TimeUtil.lua:46, which puts the words of the client in place of %p. The formats are those of
    -- the client dump, GlobalStrings/enUS.lua:22882, 22883, each with its blank at the end.
    TimeUtil = standIns.strict("TimeUtil", {
      BetterDate = function(format, seconds)
        local word = tonumber(os.date("!%H", seconds)) >= 12 and "PM" or "AM"
        return os.date("!" .. format:gsub("%%p", word), seconds)
      end,
    }),
    TIMESTAMP_FORMAT_HHMMSS_24HR = "%H:%M:%S ", TIMESTAMP_FORMAT_HHMMSS_AMPM = "%I:%M:%S %p ",
    GetCVarBool = function(name)
      assert(name == "timeMgrUseMilitaryTime", "the addon asks for another setting")
      return game.has24Hours or false
    end,
    HISTORY = "History", INCOMPLETE = "Incomplete", UNKNOWN = "Unknown",
    -- English, because German has "%1$d" in the second, which only the format of the client understands.
    UNIT_LEVEL_TEMPLATE = "Level %d", MEETINGSTONE_LEVEL = "Level %d-%d",
    MAP_LEGEND_DUNGEON = "Dungeon", MAP_LEGEND_RAID = "Raid", BATTLEGROUND = "Battleground", PARENS_TEMPLATE = "(%s)",
    CreateAtlasMarkup = function(atlas, width, height, x, y)
      return ("<%s %dx%d%s>"):format(atlas, width, height, x and (" at %d %d"):format(x, y) or "")
    end,
    GetInstanceInfo = function() -- outside it names the continent
      if game.instance then return unpack(game.instance) end
      return "Kalimdor", "none"
    end,
  }
  for name, value in pairs(questionGlobals) do globals[name] = value end
  return globals, boxes.GOBLINHUBXP_DELETE_SESSION, boxes
end

-- The client's texts that a tracker reads messages by: [language][name] = text. Each tracker adds its own.
standIns.texts = {}
function standIns.addTexts(language, texts)
  standIns.texts[language] = standIns.texts[language] or {}
  for name, text in pairs(texts) do standIns.texts[language][name] = text end
end
