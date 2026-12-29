-- This file is the same in all GoblinHub addons that have it.
--
-- What every addon of ours needs, with a window or without: the saved tables, the Text Size of its texts, a line in the
-- chat, its command, its entry in the game's addon list at the minimap, and the events of a file.
-- What is different in each addon it gets from two tables. ns.addon comes from Addon.lua: title, its name for the
-- player, and command. ns.main comes from the file of the one thing that command and entry open:
--   word: what it is called, such as "gold tracker"
--   toggle(): opens or closes it
--   isShown(): whether it is open
--   title, getStatus(): only of a tracker, the title of its window and what the tooltip of ns.writeMain tells about its
--     session, see writeStatus

local addonName, ns = ...

-- The Text Size: the one saved for our windows or, without one, the game's.
do -- so that the names in here are not in the way of the rest of the file
  -- The sizes of the game's own setting, by the word in GoblinHubXPDB.textSize
  local SIZES = { small = 0.8571, medium = 1, large = 1.1429, extraLarge = 1.4286, huge = 1.7143, gigantic = 2 }

  -- The fonts of Fonts.xml. Read before anything changes them, so height is that at the normal Text Size.
  local fonts = {}
  for _, name in ipairs({
    "GoblinHubXPFontNormal", "GoblinHubXPFontHighlight", "GoblinHubXPFontHighlightSmall",
    "GoblinHubXPFontDisable", "GoblinHubXPFontNumber",
  }) do
    fonts[name] = GetFontInfo(name)
  end

  -- Returns the saved word, nil for the game's Text Size. An unknown one, for example from a later version, counts as
  -- none.
  function ns.getTextSize()
    local word = GoblinHubXPDB.textSize
    if SIZES[word] then return word end
  end

  -- Returns the value for the Text Size that counts. weight: 0.5 for what grows half as fast, 1 if left out.
  function ns.scale(value, weight)
    local size = SIZES[ns.getTextSize()] or TextSizeManager:GetScale()
    if weight then
      size = 1 + (size - 1) * weight
    end
    return value * size
  end

  -- Call this whenever the Text Size that counts may have changed. The windows listen to the event and measure
  -- themselves anew, so the fonts come first. Never trigger the game's own event: other addons listen to it.
  function ns.applyTextSize()
    for _, font in pairs(fonts) do
      font.fontObject:SetFontHeight(ns.scale(font.height))
    end
    EventRegistry:TriggerEvent("GoblinHubXP.TextSize")
  end

  -- Of a line in the small font. Asked for, because that font is higher in some languages.
  function ns.getNoteHeight()
    return ns.scale(fonts.GoblinHubXPFontHighlightSmall.height)
  end
end

-- isNeeded: [event] = whether the frame should listen to it
function ns.listen(eventFrame, isNeeded)
  for event, needed in pairs(isNeeded) do
    if needed then
      eventFrame:RegisterEvent(event)
    else
      eventFrame:UnregisterEvent(event)
    end
  end
end

-- Writes a line into the chat, with the name of the addon in front.
function ns.say(text)
  ChatFrameUtil.DisplaySystemMessageInPrimary(ns.addon.title .. ": " .. text)
end

-- The entry in the game's addon list at the minimap. A right-click opens the options, any other click does what the
-- command does without a word. The game calls the three functions that the TOC names.
-- Its line of the list serves other menus too, so it gets no field and no script of ours, which rules out
-- ns.addTooltip.
-- A button of ours at the minimap has the same tooltip.
do -- so that the names in here are not in the way of the rest of the file
  -- Writes what a tracker has to say into the tooltip.
  -- status: { isOpen, hasSession, isPaused, isHighest }, with a session also number, seconds and notes. isHighest:
  -- whether the character has the highest level, only for XP. number: the amount per hour as a text, nil for "--".
  -- notes: a list of what it leaves out, nil for none
  local function writeStatus(name, status)
    GameTooltip_AddBlankLineToTooltip(GameTooltip)
    if not status.hasSession then
      ns.addAmount(name, status.isHighest and GUILD_RECRUITMENT_MAXLEVEL or ns.NO_SESSION)
      return
    end
    ns.addAmount(name, status.number or ns.NO_VALUE)
    local word = "Running"
    if status.isHighest then -- the session has stopped by itself
      word = GUILD_RECRUITMENT_MAXLEVEL
    elseif status.isPaused then
      word = QUEUED_STATUS_SUSPENDED
    end
    ns.addAmount(word, ns.formatMinutes(math.floor(status.seconds / 60)), true)
    for _, text in ipairs(status.notes or {}) do
      GameTooltip_AddHighlightLine(GameTooltip, text)
    end
  end

  -- Writes what the addon has to say at the minimap into the tooltip: its name, the session if it has any, and what the
  -- mouse can do there. isButton: whether it is for a button, which can be dragged, and not for the entry in the list
  function ns.writeMain(isButton)
    local main, click = ns.main, "<Click for the %s>"
    GameTooltip_SetTitle(GameTooltip, ns.addon.title)
    if main.getStatus then
      writeStatus(main.title, main.getStatus())
      click = main.isShown() and "<Click to hide the %s>" or "<Click to show the %s>"
    end
    GameTooltip_AddBlankLineToTooltip(GameTooltip)
    GameTooltip_AddInstructionLine(GameTooltip, click:format(main.word))
    GameTooltip_AddInstructionLine(GameTooltip, "<Right-click for the options>")
    if isButton then
      GameTooltip_AddInstructionLine(GameTooltip, "<Drag to move this button>")
    end
  end

  local pointedLine -- the line of the list under the mouse

  local function leaveLine()
    if pointedLine then
      ns.hideTooltip(pointedLine)
      pointedLine = nil -- the game may use it for something else from now on
    end
  end

  function GoblinHubXPMinimapEnter(_, line)
    pointedLine = line
    -- To the side with more room. On the other one the client may push the tooltip back over the list.
    local isOnLeft = ns.measureFrame(line).right < UIParent:GetWidth() / 2
    GameTooltip:SetOwner(line, isOnLeft and "ANCHOR_RIGHT" or "ANCHOR_LEFT")
    ns.writeMain()
    GameTooltip:Show()
  end

  GoblinHubXPMinimapLeave = leaveLine

  function GoblinHubXPMinimapClick(_, mouseButton)
    leaveLine() -- the list closes with the click
    if mouseButton == "RightButton" then
      ns.openOptions()
    else
      ns.main.toggle()
    end
  end
end

-- What is saved

local whenSaved = {} -- the functions that wait for the saved tables

-- Calls back as soon as the saved tables are there, which they are not before ADDON_LOADED. Call this while the files
-- load.
function ns.whenSaved(callback)
  table.insert(whenSaved, callback)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:SetScript("OnEvent", function(_, _, loadedAddonName)
  if loadedAddonName ~= addonName then return end
  if type(GoblinHubXPCharacterDB) ~= "table" then
    GoblinHubXPCharacterDB = {}
  end
  if type(GoblinHubXPDB) ~= "table" then
    GoblinHubXPDB = {}
  end
  -- Only now, because the game may report its Text Size before the saved choice is there.
  ns.applyTextSize()
  EventRegistry:RegisterCallback("TextSizeManager.OnTextScaleUpdated", ns.applyTextSize, ns)
  for _, callback in ipairs(whenSaved) do
    callback()
  end
end)

-- The command

-- [word] = what the command does with this word behind it. Without one, and with any other, it calls ns.main.toggle.
ns.commands = { options = function() ns.openOptions() end } -- from OptionsPage.lua, which loads later

SLASH_GOBLINHUBXP1 = ns.addon.command
-- text: what the player typed after the command. The game has already trimmed it.
SlashCmdList.GOBLINHUBXP = function(text)
  local act = ns.commands[text:lower()] or ns.main.toggle
  act()
end

