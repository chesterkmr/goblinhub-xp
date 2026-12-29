-- This file is the same in all GoblinHub addons that have it.
--
-- What every window of the addon has alike: its frame, its title and the number on top, the parts of a window with a
-- list, dragging it, where it opens until the player has dragged it, and the way back there.
-- Never hand these functions a frame of the game.

local _, ns = ...
local sizes = ns.sizes

-- Sizes in UI units. Those named TEXT grow with the player's Text Size.
local PADDING_LEFT, PADDING_RIGHT = 18, 14
local TITLE_TEXT = 12
local THIN_LINE_HEIGHT = 8 -- above and below a list

-- Of the windows that the player can drag, until that happens
local FIRST_PLACE = 16 -- from the left edge of the screen
local GAP_BETWEEN_WINDOWS = 8

-- Returns the hidden frame with its parts in the fields title, content, light and number.
-- Each window places its light and its number itself.
function ns.createWindow(name, title)
  local window = CreateFrame("Frame", name, UIParent, "DefaultPanelFlatTemplate")
  window:Hide()
  window:SetFrameStrata("MEDIUM")
  window:SetToplevel(true)
  window:EnableMouse(true)
  window:SetClampedToScreen(true)
  window:SetTitle(title)
  window:SetPoint("CENTER", UIParent, "CENTER", 0, 0) -- until it opens. Without an anchor it has no edges to ask for.

  -- The template hangs the title from the top, which is too low for larger text.
  window.title = window:GetTitleText()
  window.title:ClearAllPoints()
  window.title:SetPoint("LEFT", window.TitleContainer, "LEFT", 0, 0)
  window.title:SetPoint("RIGHT", window.TitleContainer, "RIGHT", 0, 0)

  window.content = CreateFrame("Frame", nil, window)
  window.content:SetPoint("TOPLEFT", window, "TOPLEFT", PADDING_LEFT, -sizes.TITLE_BAR_HEIGHT)
  window.content:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -PADDING_RIGHT, sizes.PADDING_BOTTOM)
  window.light = window.content:CreateTexture(nil, "BACKGROUND")
  window.light:SetAtlas("UI-Character-Info-ItemLevel-Bounce")
  window.number = window.content:CreateFontString(nil, "ARTWORK", "NumberFontNormalLarge")
  return window
end

local movableWindows = {} -- those that ns.placeWindow keeps apart

-- Lets the player drag the window with the left button. onMoved(window) runs when the drag has ended, also when the
-- window was hidden in the middle of it. The field isBeingDragged is true until then.
-- Call this after the window has set its own OnHide, which would otherwise replace the one here.
function ns.makeMovable(window, onMoved)
  local function stop()
    -- Only in the middle of a drag: the call alone may already count as "the player has placed this window".
    if not window.isBeingDragged then return end
    window.isBeingDragged, ns.isDragging = false, false
    window:StopMovingOrSizing()
    onMoved(window)
  end

  table.insert(movableWindows, window)
  window:SetMovable(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", function()
    window.isBeingDragged, ns.isDragging = true, true
    ns.hideLastTooltip()
    window:StartMoving()
  end)
  window:SetScript("OnDragStop", stop)
  window:HookScript("OnHide", stop)
end

-- Anchored to the screen, so that the window does not follow another one that is dragged.
-- Nothing says whether the client still counts the window as placed by the player after this, so it is told again.
function ns.setCorner(window, left, top)
  local isUserPlaced = window:IsUserPlaced()
  window:ClearAllPoints()
  window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  if isUserPlaced then
    window:SetUserPlaced(true)
  end
end

-- left, top: of its upper left corner, which moves as far as needed to keep the window on the screen.
function ns.moveTo(window, left, top)
  left = math.max(0, math.min(left, UIParent:GetWidth() - window:GetWidth()))
  ns.setCorner(window, left, math.max(top, window:GetHeight()))
end

-- Anchors the window at its top left corner, so that this corner stays in place when the size changes.
-- Unlike ns.moveTo it does not push the window onto the screen.
function ns.holdCorner(window)
  ns.setCorner(window, window:GetLeft(), window:GetTop())
end

-- The same, but with the whole window on the screen.
function ns.holdOnScreen(window)
  ns.moveTo(window, window:GetLeft(), window:GetTop())
end

-- height: of the content.
function ns.fitWindow(window, widths, height)
  local windowHeight = sizes.TITLE_BAR_HEIGHT + height + sizes.PADDING_BOTTOM
  window:SetSize(PADDING_LEFT + widths.content + PADDING_RIGHT, windowHeight)
  -- The small form of a tracker is so low that the lower corners of its frame would lie over the upper ones.
  NineSliceUtil.UpdateCornerCropping(window, windowHeight)
end

-- Heights that follow the Text Size, that of the title half as fast.

function ns.getTitleHeight()
  return ns.scale(TITLE_TEXT, 0.5)
end

function ns.getNumberHeight()
  return ns.scale(sizes.NUMBER_TEXT) + sizes.NUMBER_PADDING
end

-- The fonts of title and number do not follow the Text Size by themselves.
function ns.fitTexts(window)
  window.title:SetFontHeight(ns.getTitleHeight())
  window.number:SetFontHeight(ns.scale(sizes.NUMBER_TEXT))
end

-- Writes the number of a tracker or of the list of loot into the middle of its line. Its letters get lower if it is
-- wider than the room as drawn, so that it never reaches what stands beside it.
-- right: how far right of the middle of the content it stands, 0 if left out
function ns.fitNumber(window, text, room, right)
  local number, height = window.number, ns.scale(sizes.NUMBER_TEXT)
  number:SetFontHeight(height)
  local width = ns.measureSums(number, height, { text })
  if width > room then
    height = height * room / width
    number:SetFontHeight(height)
  end
  number:SetText(text)
  ns.hangSum(number, height, "CENTER", window.content, "TOP", right or 0,
    -sizes.GAP_ABOVE_NUMBER - ns.getNumberHeight() / 2)
end

-- What every window with a list has as well

function ns.closeWithSound(window)
  window:Hide()
  PlaySound(SOUNDKIT.IG_MAINMENU_QUIT)
end

-- Returns a window from ns.createWindow with more parts, in the fields closeButton, upperLine, lowerLine, list, view
-- and scrollBar. Its X closes it with a sound, and Escape closes it too. Whoever creates one sets the title, tells the
-- view how to draw a row, and connects list, scroll bar and view.
function ns.createListWindow(name)
  local window = ns.createWindow(name, "")
  local content = window.content
  table.insert(UISpecialFrames, name) -- Escape closes it
  window.closeButton = CreateFrame("Button", nil, window, "UIPanelCloseButtonDefaultAnchors")
  -- Instead of the template's own handler, which calls HideUIPanel. An addon may not do that in combat.
  window.closeButton:SetScript("OnClick", function() ns.closeWithSound(window) end)

  window.upperLine = content:CreateTexture(nil, "ARTWORK")
  window.lowerLine = content:CreateTexture(nil, "ARTWORK")
  window.upperLine:SetAtlas("UI-Character-Info-ScrollLine-Long")
  window.lowerLine:SetAtlas("UI-Character-Info-ScrollLine-Long")

  local list = CreateFrame("Frame", nil, content, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, content, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", list, "TOPRIGHT", sizes.GAP_BEFORE_SCROLL_BAR, 0)
  scrollBar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", sizes.GAP_BEFORE_SCROLL_BAR, 0)
  scrollBar:SetHideIfUnscrollable(true)
  window.list, window.scrollBar, window.view = list, scrollBar, CreateScrollBoxListLinearView()
  return window
end

-- Places the list between its two lines.
-- rowWidth: of what stands in a row. rowHeight: without fractions, because the list rounds its own height. rowCount:
-- how many rows are in sight. top: of the upper line, from the upper edge of the content
-- Returns where the lower line ends.
function ns.layOutList(window, rowWidth, rowHeight, rowCount, top)
  local content, list = window.content, window.list
  local width, listHeight = rowWidth + sizes.ROOM_AFTER_ROW, rowCount * rowHeight
  window.upperLine:SetSize(width, THIN_LINE_HEIGHT)
  window.upperLine:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
  top = top + THIN_LINE_HEIGHT
  window.view:SetElementExtent(rowHeight)
  window.view:SetPanExtent(rowHeight) -- the view would keep the step of the first Text Size it has seen
  list:SetSize(rowWidth + 2 * sizes.ROW_OVERHANG, listHeight)
  list:SetPoint("TOPLEFT", content, "TOPLEFT", -sizes.ROW_OVERHANG, -top)
  top = top + listHeight
  window.lowerLine:SetSize(width, THIN_LINE_HEIGHT)
  window.lowerLine:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
  return top + THIN_LINE_HEIGHT
end

-- As ns.fitWindow, for a window with a list. rowWidth: as for ns.layOutList
function ns.fitListWindow(window, rowWidth, height)
  ns.fitWindow(window, { content = rowWidth + sizes.ROOM_AFTER_ROW - sizes.INTO_MARGIN }, height)
end

-- The places on the screen

-- Returns the left and the upper edge for ns.placeWindow. Goes from one frame in the way to the next. If that leads off
-- the left of the screen, it may start again to the right. If it leads off the right, it starts again and then comes
-- back to the left. Each of these ways keeps its direction, so it comes to an end.
-- A small window is placed as if it were large, so that it never has to move when it grows.
local function findPlace(window, opener)
  local width, height = window:GetWidth(), window.fullHeight or window:GetHeight()
  local screenWidth, highestBottom = UIParent:GetWidth(), UIParent:GetHeight() - height
  -- A window with the field gapOnLeft leaves room at the edge of the screen for one that is as wide as itself and this
  -- gap. That one belongs to another addon, so nothing here can see it.
  local firstLeft = FIRST_PLACE + (window.gapOnLeft and width + window.gapOnLeft or 0)
  local left, bottom

  -- Returns the first of these frames that the window would touch, as ns.measureFrame does. Nil for none.
  local function findTouched(frames)
    for _, frame in ipairs(frames) do
      local other = frame ~= window and ns.measureFrame(frame)
      if other and left < other.right and left + width > other.left
        and bottom < other.top and bottom + height > other.bottom then
        return other
      end
    end
  end
  local function findTouchedBag()
    return findTouched(ns.bagWindows)
  end

  local function goBeyond(other, toLeft)
    if toLeft then
      left = other.left - GAP_BETWEEN_WINDOWS - width
    else
      left = other.right + GAP_BETWEEN_WINDOWS
    end
  end

  local start = opener and ns.measureFrame(opener)
  local goesLeft = start and start.left + start.right > screenWidth -- to the side of the opener with more room
  local function walk(passesBags)
    left, bottom = firstLeft, highestBottom / 2
    local ours, touched = start, start
    repeat
      if touched then
        goBeyond(touched, goesLeft)
      end
      if ours then -- upper edges in line, but on the screen, because the height decides what is touched next
        bottom = math.max(0, math.min(ours.top - height, highestBottom))
      end
      ours = findTouched(movableWindows)
      touched = ours or passesBags and findTouchedBag()
    until not touched
  end

  walk(true)
  if left < 0 then
    left = 0
    if findTouchedBag() then -- the other side of the opener is better than a place over the bags
      goesLeft = false
      walk(true)
    end
  end
  if left + width > screenWidth then -- no free place: over our other windows, but not over the bags
    walk(false)
    left = math.min(left, screenWidth - width)
    local bag = findTouchedBag()
    while bag do
      goBeyond(bag, true)
      bag = findTouchedBag()
    end
  end
  return left, bottom + height
end

-- Call this at every opening, after the window was measured. Until the player has dragged it, the window goes to its
-- first place near the left edge of the screen or beside what stands there. Other windows never move.
-- opener: the window to open beside instead, only for a history and the list of loot.
function ns.placeWindow(window, opener)
  if not window:IsUserPlaced() then
    ns.moveTo(window, findPlace(window, opener)) -- also keeps it from going beyond the left edge
    if window.state then -- only a tracker has one
      window.state.top = nil
    end
  end
  window:Raise()
end

-- Whether a window has a place that the player has chosen.
function ns.hasMovedWindow()
  for _, window in ipairs(movableWindows) do
    if window:IsUserPlaced() then return true end
  end
  return false
end

-- Forgets every place that the player has chosen. What is open goes to its first place at once, as if it was opened in
-- the order in which the files load, but trackers first. What is closed goes there when it opens.
function ns.resetPlaces()
  for _, window in ipairs(movableWindows) do
    window:SetUserPlaced(false)
    if window:IsShown() then
      window:ClearAllPoints() -- so that none is in the way of another at its old place
    end
  end

  for _, window in ipairs(movableWindows) do
    if window.state and window:IsShown() then
      ns.placeWindow(window)
    end
  end
  for _, window in ipairs(movableWindows) do
    if not window.state and window:IsShown() then -- a history or the list, beside the window that it was opened from
      ns.placeWindow(window, window.opener:IsShown() and window.opener or nil)
    end
  end
end

