-- This file is the same in all GoblinHub addons that have it.
--
-- The round button on the rim of the game's minimap: how it looks, where it stands, how the player drags it along the
-- rim, what its clicks do, where its tooltip hangs, the sign of a paused session on it, and the switch for it.
-- What it opens comes from ns.main, see Core.lua, and ns.writeMain there writes its tooltip.
--
-- It is a plain child of the map and hangs on it. So it grows and disappears with the map, also while another addon has
-- taken that for itself, and addons that collect such buttons find it. Such an addon may give it another parent or hide
-- it. So only the switch shows and hides the button, and nothing here places it while it is not on the map.
-- The map is only asked for its size and its place. Nothing of it is changed, hooked or written.

local _, ns = ...

-- Sizes in units of the map
local BUTTON_SIZE, BUTTON_LEVEL = 31, 8
local GROUND_SIZE, RING_SIZE = 24, 50 -- the art of the ring has a wide clear margin on the right and below
local ICON_SIZE, PRESSED_ICON_SIZE = 18, 16
local ICON_CUT = 0.03 -- of the icon on each side, so that its gray edge lies under the ring
local PRESSED = 0.7 -- brightness of the icon
local SIGN_SIZE, SIGN_X, SIGN_Y = 12, 9.5, -9.5 -- the black disc, from the middle of the button to its own
local BAR_WIDTH, BAR_HEIGHT, BAR_X = 2, 6, 2 -- the two white bars on it, the last from the middle of the disc
local USUAL_MAP_WIDTH = 198
local GAP_TO_MIDDLE = 5 -- from the edge of the map to the middle of the button

local GAP_BEFORE_TOOLTIP = 4 -- from the outermost button, in units of the screen

local GROUND = "Interface\\Minimap\\UI-Minimap-Background"
local RING = "Interface\\Minimap\\MiniMap-TrackingBorder"
local LIGHT = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- round, as in ns.createCircle

local button, icon -- nil until ns.createMinimapButton
local sign = {} -- the three parts of the pause sign
local dragFrame -- shown while the player drags the button. Its OnUpdate is the only thing here that runs in every frame
local firstAngle -- where the button stands until the player has dragged it. All angles in degrees: 0 is right, 90 is up
local mapWidth = USUAL_MAP_WIDTH -- as the map has told it last
local wasDragged = false -- since the last press outside a drag. The client may count letting go after one as a click

-- The game hides size and place of the map from addons while that hangs on something hidden. The type has to be asked
-- for first, because issecretvalue takes no nil.
local function isTold(value)
  return type(value) == "number" and not issecretvalue(value)
end

-- The place

-- GetMinimapShape belongs to whichever addon has changed the shape of the map, so without one it is missing.
local function isSquare()
  if not GetMinimapShape then return false end
  local isDone, shape = pcall(GetMinimapShape)
  return isDone and shape == "SQUARE"
end

local function getAngle()
  local angle = GoblinHubXPDB.minimapAngle
  if type(angle) == "number" and angle >= 0 and angle <= 360 then return angle end
  return firstAngle
end

-- Returns how far the middle of the button belongs to the right of that of the map and above it.
local function findSpot()
  local width = Minimap:GetWidth()
  if isTold(width) then
    mapWidth = width
  end
  local radius, angle = mapWidth / 2 + GAP_TO_MIDDLE, math.rad(getAngle())
  local x, y = math.cos(angle) * radius, math.sin(angle) * radius
  if isSquare() then -- on a circle through its corners, and from there back to its edges
    local toCorner = math.sqrt(2)
    x = math.max(-radius, math.min(radius, x * toCorner))
    y = math.max(-radius, math.min(radius, y * toCorner))
  end
  return x, y
end

-- The only function that gives the button a place.
local function place()
  if button:GetParent() ~= Minimap then return end
  local x, y = findSpot()
  button:SetPoint("CENTER", Minimap, "CENTER", x, y) -- takes the place of its only point
end

-- Pressing and dragging

local function setPressed(isPressed)
  local size, brightness = isPressed and PRESSED_ICON_SIZE or ICON_SIZE, isPressed and PRESSED or 1
  icon:SetSize(size, size)
  icon:SetVertexColor(brightness, brightness, brightness)
end

local function startDrag()
  wasDragged, ns.isDragging = true, true
  ns.hideLastTooltip()
  setPressed(false)
  button:LockHighlight()
  dragFrame:Show()
end

-- Whatever ends a drag comes here, and more than one thing may.
local function endDrag()
  if not dragFrame:IsShown() then return end
  dragFrame:Hide()
  ns.isDragging = false
  button:UnlockHighlight()
end

-- Runs in every frame of a drag. The button goes to that point of the rim which lies toward the mouse.
local function followMouse()
  -- Another addon may take the map in the middle of a drag, make it large and let the mouse through everything on it.
  -- Whether OnDragStop still comes then is not known. The button must not be placed on that map: whether the client
  -- tells us when it is small again is not known either.
  if not IsMouseButtonDown("LeftButton") or not button:IsMouseClickEnabled() then
    endDrag()
    return
  end
  local x, y = Minimap:GetCenter() -- may return nothing
  if not isTold(x) or not isTold(y) then return end
  local scale = Minimap:GetEffectiveScale()
  local mouseX, mouseY = GetCursorPosition()
  GoblinHubXPDB.minimapAngle = math.deg(math.atan2(mouseY / scale - y, mouseX / scale - x)) % 360
  place()
end

-- The tooltip

-- Hangs it beside the map and never on it, on the half where the button is, with the upper edges of both in line. For
-- ns.addTooltip.
local function hangBesideMap()
  local scale = Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local _, y = findSpot()
  local beside = (GAP_TO_MIDDLE + BUTTON_SIZE / 2) * scale + GAP_BEFORE_TOOLTIP -- from the edge of the map
  local below = (mapWidth / 2 - y - BUTTON_SIZE / 2) * scale -- the upper edge of the map
  local left, right = { "TOPRIGHT", "TOPLEFT", -beside, -below }, { "TOPLEFT", "TOPRIGHT", beside, -below }
  local angle = getAngle()
  local isOnLeft = angle >= 90 and angle <= 270
  local settle = ns.hangTooltip(button, Minimap, isOnLeft and { left, right } or { right, left })
  -- To look for room, the edges of the map have to be known. Without them the tooltip stays at the first place.
  if isTold((Minimap:GetCenter())) then return settle end
end

-- The session and the switch

-- Shows the pause sign while the session is paused. Call this after every change of the session, also while the window
-- is closed. At the highest level a session has stopped by itself, and nothing could go on.
function ns.drawMinimapButton()
  local status = ns.main.getStatus()
  local isPaused = status.isPaused and not status.isHighest or false
  for _, part in ipairs(sign) do
    part:SetShown(isPaused)
  end
end

function ns.isMinimapButtonOn()
  return GoblinHubXPDB.minimapButton ~= false
end

function ns.switchMinimapButton(isOn)
  if isOn then
    GoblinHubXPDB.minimapButton = nil -- on is the default, which saves nothing
  else
    GoblinHubXPDB.minimapButton = false
  end
  button:SetShown(isOn)
end

-- The button

-- Makes the button. Call this once while the files load, before any window is open.
-- iconFile: the picture on it. angle: where it stands until the player drags it
function ns.createMinimapButton(iconFile, angle)
  firstAngle = angle
  -- The addons that collect buttons go by the end of this name.
  button = CreateFrame("Button", "GoblinHubXPMinimapButton", Minimap)
  button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(BUTTON_LEVEL)

  local ground = button:CreateTexture(nil, "BACKGROUND")
  ground:SetTexture(GROUND)
  ground:SetSize(GROUND_SIZE, GROUND_SIZE)
  ground:SetPoint("CENTER", button, "CENTER", 0, 0)
  icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(iconFile)
  icon:SetTexCoord(ICON_CUT, 1 - ICON_CUT, ICON_CUT, 1 - ICON_CUT)
  icon:SetPoint("CENTER", button, "CENTER", 0, 0)
  local mask = button:CreateMaskTexture()
  mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(icon) -- so it gets smaller with the icon
  icon:AddMaskTexture(mask)
  setPressed(false)
  local ring = button:CreateTexture(nil, "OVERLAY")
  ring:SetTexture(RING)
  ring:SetSize(RING_SIZE, RING_SIZE)
  ring:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
  button:SetHighlightTexture(LIGHT, "ADD")

  local disc = ns.createCircle(button, "OVERLAY", SIGN_SIZE, nil, 1) -- above the ring
  disc:SetPoint("CENTER", button, "CENTER", SIGN_X, SIGN_Y)
  disc:SetVertexColor(0, 0, 0)
  table.insert(sign, disc)
  for _, x in ipairs({ -BAR_X, BAR_X }) do
    local bar = button:CreateTexture(nil, "OVERLAY", nil, 2)
    bar:SetColorTexture(1, 1, 1)
    bar:SetSize(BAR_WIDTH, BAR_HEIGHT)
    bar:SetPoint("CENTER", disc, "CENTER", x, 0)
    table.insert(sign, bar)
  end
  for _, part in ipairs(sign) do
    part:Hide()
  end

  dragFrame = CreateFrame("Frame")
  dragFrame:Hide()
  dragFrame:SetScript("OnUpdate", followMouse)
  button:RegisterForDrag("LeftButton")
  button:SetScript("OnDragStart", startDrag)
  button:SetScript("OnDragStop", endDrag)

  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnMouseDown", function(_, mouseButton)
    if not dragFrame:IsShown() then
      wasDragged = false
    end
    setPressed(mouseButton == "LeftButton" or mouseButton == "RightButton") -- the others do nothing
  end)
  button:SetScript("OnMouseUp", function() setPressed(false) end)
  button:SetScript("OnHide", function()
    endDrag()
    setPressed(false)
  end)
  button:SetScript("OnClick", function(_, mouseButton)
    if wasDragged then return end
    if mouseButton == "RightButton" then
      ns.hideTooltip(button)
      ns.openOptions() -- from OptionsPage.lua, which loads later
    else
      ns.main.toggle()
    end
  end)
  -- Once the mouse goes through the button, the tooltip goes too, whether or not the client says that the mouse left.
  ns.addTooltip(button, hangBesideMap, function() ns.writeMain(true) end,
    function() return button:IsMouseMotionEnabled() end)

  -- Lies over the whole map and takes no mouse. Its size is that of the map, so it hears when that changes, and the map
  -- itself needs no script of ours.
  local mapFrame = CreateFrame("Frame", nil, Minimap)
  mapFrame:SetAllPoints(Minimap)
  mapFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
  mapFrame:SetScript("OnEvent", function() -- the saved tables are there by then
    mapFrame:UnregisterEvent("PLAYER_ENTERING_WORLD")
    place()
    mapFrame:SetScript("OnSizeChanged", place)
  end)
  ns.whenSaved(function() button:SetShown(ns.isMinimapButtonOn()) end)
end
