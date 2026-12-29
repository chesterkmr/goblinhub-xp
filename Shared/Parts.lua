-- This file is the same in all GoblinHub addons that have it.
--
-- What all that we show has in common, in a window or without one: its tooltips and where they hang, whether something
-- of ours is being dragged, where a frame stands on the screen, and a round picture.

local _, ns = ...

-- Sizes in UI units
local HINT_RIGHT, HINT_BELOW, HINT_ABOVE = 4, 4, 6 -- from a left corner of the window to a tooltip that hangs on it
local HINT_BESIDE = 4 -- the same from its left or its right edge
local KEPT_ABOVE_HINT = 25 -- by the client, between any tooltip and the upper edge of the screen

-- The game's mask for round portraits. Shown as a picture, it is a white circle that reaches the edges.
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Whether the player drags something of ours. Whoever lets them do that sets it at both ends. The mouse can go on
-- without the window then, for example at the edge of the screen, and come to something with a tooltip.
ns.isDragging = false

-- Hides the tooltip only while it belongs to this part of a window, because the whole interface shares it.
function ns.hideTooltip(owner)
  if GameTooltip:IsOwned(owner) then
    GameTooltip:Hide()
  end
end

local hinted -- the last frame that got a tooltip from ns.addTooltip

-- Lets a tooltip appear while the player points at the frame. The game calls its field UpdateTooltip every 0.2 seconds
-- while the tooltip belongs to it, so the tooltip follows whatever changes meanwhile.
-- frame: never one of the game, because it gets a field and scripts.
-- anchor: one of the game's, or a function that takes the tooltip for the frame and gives it a place, such as
-- ns.hangTooltip. It may return another function, which is called once the tooltip has its lines and its size.
-- write: writes the lines.
-- isNeeded: returns whether there is anything to say, left out if there always is. Asked before the tooltip is taken,
-- because someone else may have it.
-- delay: how many seconds the mouse has to stay on the frame before the tooltip comes, left out for at once.
-- None comes while the player drags something of ours, see ns.isDragging.
-- Call this after the frame has set its own OnHide, which would otherwise replace the one here.
function ns.addTooltip(frame, anchor, write, isNeeded, delay)
  local function show()
    if ns.isDragging or isNeeded and not isNeeded() then
      ns.hideTooltip(frame)
      return
    end
    local settle
    if type(anchor) == "function" then
      settle = anchor(frame)
    else
      GameTooltip:SetOwner(frame, anchor)
    end
    write()
    GameTooltip:Show()
    hinted = frame -- before the next step, so that a drag ends the tooltip even if that one fails
    if settle then
      settle()
    end
  end
  local visit = 0 -- goes up whenever the mouse comes or goes, because C_Timer.After cannot be taken back
  local function enter()
    visit = visit + 1
    if not delay then
      show()
      return
    end
    local thisVisit = visit
    C_Timer.After(delay, function()
      if visit == thisVisit then
        show()
      end
    end)
  end
  local function leave()
    visit = visit + 1
    ns.hideTooltip(frame)
  end
  frame.UpdateTooltip = show
  frame:HookScript("OnEnter", enter)
  frame:HookScript("OnLeave", leave)
  frame:HookScript("OnHide", leave)
end

-- For the start of a drag. Not only for the window that is dragged: the mouse may have slipped onto one of its buttons.
function ns.hideLastTooltip()
  if hinted then
    ns.hideTooltip(hinted)
  end
end

-- Writes a line with an amount at its right end into the tooltip. isWhite: whether the name is white too, as in the
-- first line.
function ns.addAmount(name, amount, isWhite)
  GameTooltip_AddColoredDoubleLine(GameTooltip, name, amount,
    isWhite and HIGHLIGHT_FONT_COLOR or NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR)
end

-- Writes the notes below a gap into the tooltip, nothing without any.
function ns.addNotes(notes)
  if #notes > 0 then
    GameTooltip_AddBlankLineToTooltip(GameTooltip)
  end
  for _, text in ipairs(notes) do
    GameTooltip_AddHighlightLine(GameTooltip, text)
  end
end

-- Returns the frame, in the field window, with its scale and its edges in units of UIParent. Nil while it is hidden or
-- has no place yet. Frames answer in units of their own scale: the game shrinks its bags, for example.
function ns.measureFrame(frame)
  if not frame:IsVisible() or not frame:GetLeft() then return end
  local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
  return {
    window = frame, scale = scale,
    left = frame:GetLeft() * scale, right = frame:GetRight() * scale,
    top = frame:GetTop() * scale, bottom = frame:GetBottom() * scale,
  }
end

do -- so that the names in here are not in the way of the rest of the file
  -- Where a tooltip can hang on a tracker, each as { point, relativePoint, x, y } for SetPoint. Below or above it no
  -- button is covered, and beside it the upper edges are in line.
  local BELOW = { "TOPLEFT", "BOTTOMLEFT", HINT_RIGHT, -HINT_BELOW }
  local ABOVE = { "BOTTOMLEFT", "TOPLEFT", HINT_RIGHT, HINT_ABOVE }
  local RIGHT = { "TOPLEFT", "TOPRIGHT", HINT_BESIDE, 0 }
  local LEFT = { "TOPRIGHT", "TOPLEFT", -HINT_BESIDE, 0 }
  local PLACES, PLACES_IN_LOWER_HALF = { BELOW, ABOVE, RIGHT, LEFT }, { ABOVE, BELOW, RIGHT, LEFT }
  ns.BESIDE_WINDOW = { RIGHT, LEFT } -- for a window that should only have it at its side

  -- Whether all of the tooltip has room at this place. What sticks out at another side the client pushes onto the
  -- screen, and nothing is covered by that.
  -- width, height: of the tooltip. edges: of the frame that it hangs on, from ns.measureFrame
  local function hasRoom(width, height, edges, place)
    local point, relativePoint, x, y = place[1], place[2], place[3], place[4]
    if point:find("BOTTOM") then -- above
      return edges.top + y + height + KEPT_ABOVE_HINT <= UIParent:GetHeight()
    elseif relativePoint:find("BOTTOM") then -- below
      return edges.bottom + y - height >= 0
    elseif point:find("RIGHT") then -- on the left
      return edges.left + x - width >= 0
    end
    return edges.right + x + width <= UIParent:GetWidth()
  end

  -- Takes the tooltip for the frame and hangs it on another one, at the first of the places. Its size is known only
  -- once it is shown, so this returns the function that then moves it to the first place with room for all of it, as
  -- ns.addTooltip takes it. If there is none, it stays, and the client pushes it over the other frame. It also stays
  -- while the game hides its size from addons, which it may do once the tooltip has shown something hidden, such as an
  -- enemy in a fight. A sum or comparison with such a size raises an error, so issecretvalue has to come first.
  -- places: as above, those of a tracker if left out
  function ns.hangTooltip(frame, other, places)
    if not places then
      places = other:GetTop() + other:GetBottom() < UIParent:GetHeight() and PLACES_IN_LOWER_HALF or PLACES
    end
    local function hang(place)
      GameTooltip:ClearAllPoints()
      GameTooltip:SetPoint(place[1], other, place[2], place[3], place[4])
    end
    GameTooltip:SetOwner(frame, "ANCHOR_NONE")
    hang(places[1])
    return function()
      local width, height = GameTooltip:GetWidth(), GameTooltip:GetHeight()
      if issecretvalue(width) or issecretvalue(height) then return end
      local edges = ns.measureFrame(other)
      if not edges then return end -- the interface is being hidden, and the tooltip with it
      for index, place in ipairs(places) do
        if hasRoom(width, height, edges, place) then
          if index > 1 then
            hang(place)
          end
          return
        end
      end
    end
  end
end

-- middle: the part of the frame on whose middle the circle lies, nil if it gets its place later
-- subLevel: orders the circles of one layer, the highest on top. 0 if left out
function ns.createCircle(frame, layer, size, middle, subLevel)
  local circle = frame:CreateTexture(nil, layer, nil, subLevel)
  circle:SetTexture(CIRCLE)
  circle:SetSize(size, size)
  if middle then
    circle:SetPoint("CENTER", middle, "CENTER", 0, 0)
  end
  return circle
end
