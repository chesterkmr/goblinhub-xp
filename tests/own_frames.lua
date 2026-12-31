-- This file is the same in all GoblinHub addons that have it.
--
-- Stand-ins for the frames, textures and texts that the addon creates itself, for the tests that load its windows.
-- They accept every call and remember what the tests look at. Also the game's shared tooltip and its timers, its boxes
-- for questions, the parts of the game that only the options pages need, the mouse, and where the player sees a sum
-- with coins and how the client cuts a name.
-- Also looks at every text that the addon draws, see checkText, finds what lies under the mouse, see newPointer, and
-- measures time and memory.
-- What only some tests need is in files of its own, which add it to these stand-ins, see standIns.add.
-- Not a test of its own.

local jit = require("jit")
local standIns = {}

-- Adds the stand-ins of other files in tests/ to these, such as standIns.add("session_frames"). Each says in its head
-- what it needs before it.
function standIns.add(...)
  for _, name in ipairs({ ... }) do assert(loadfile("tests/" .. name .. ".lua"))(standIns) end
end

-- For what belongs to the game. Stays empty itself, so that writing over a member is noticed too.
-- writable: [name] = true for names that may be written, and read while they are nil.
function standIns.strict(label, members, writable)
  writable = writable or {}
  return setmetatable({}, {
    __index = function(_, name)
      if members[name] == nil and not writable[name] then
        error(("the addon reads %s.%s, which this test does not know"):format(label, tostring(name)), 2)
      end
      return members[name]
    end,
    __newindex = function(_, name, value)
      if not writable[name] then
        error(("the addon sets %s.%s"):format(label, tostring(name)), 2)
      end
      members[name] = value
    end,
  })
end

-- Measuring. Both give the same answer however busy the computer is.

local function growStack(calls)
  return calls > 0 and 1 + growStack(calls - 1) or 0
end

-- Returns how many KB act leaves behind. Compiled code would count as memory too. And a collection makes the stack of
-- Lua smaller, which then grows again by about 1 KB, but not in every run. So it is large enough before the count.
function standIns.measureMemory(act)
  local isCompiling = jit.status()
  jit.off()
  jit.flush()
  collectgarbage("collect")
  collectgarbage("stop")
  growStack(200)
  local before = collectgarbage("count")
  act()
  local made = collectgarbage("count") - before
  collectgarbage("restart")
  if isCompiling then jit.on() end
  return made
end

-- Returns how many milliseconds act takes: the best of ten rounds, because whatever else runs can only make it slower.
-- runs: how often in a round. The clock may count only whole milliseconds, so a round should take several.
function standIns.measureTime(act, runs)
  local best = math.huge
  for _ = 1, 10 do
    local from = os.clock()
    for _ = 1, runs do act() end
    best = math.min(best, os.clock() - from)
  end
  return best * 1000 / runs
end

-- The only lines of the addon that may name TradeSkillMaster: where its prices come from, and why there are none.
-- Written out here and never read from the addon.
local NAMES_TRADESKILLMASTER = {}
for _, line in ipairs({
  "Pricing data from TradeSkillMaster",
  "Pricing data from TradeSkillMaster (tradeskillmaster.com)", -- beside a switch
  "Needs the addon TradeSkillMaster, which is not installed.",
  "TradeSkillMaster is turned off in the game's addon list.",
  "TradeSkillMaster didn't load. The game's addon list says why.",
  "TradeSkillMaster has no prices. They come from its desktop app.",
  "TradeSkillMaster keeps failing. Type /reload to try again.",
}) do
  NAMES_TRADESKILLMASTER[line] = true
end

-- Every text that the addon draws comes through here: those of frames and buttons by SetText, and those of a list in
-- the options, of both tooltips and of the boxes for questions from their stand-ins. Stops the test at one that says
-- "TSM", or that names TradeSkillMaster in a line that is not in the list above.
function standIns.checkText(text)
  if type(text) ~= "string" then return end -- a frame can also get a number, or nil for no text
  if text:find("TSM", 1, true) then error('the player reads "TSM": ' .. text, 2) end
  if not text:find("TradeSkillMaster", 1, true) then return end
  for line in text:gmatch("[^\n]+") do
    if line:find("TradeSkillMaster", 1, true) and not NAMES_TRADESKILLMASTER[line] then
      error("the player reads the name TradeSkillMaster: " .. line, 2)
    end
  end
end

-- What GoblinHubXP.toc tells the game. Returns { files, account, character, entry }: the Lua files in their
-- order, such as "Shared/Core.lua", [name] = true for each table saved for the whole account and for each character,
-- and in the fields click, enter and leave the names of the functions for the entry at the minimap.
function standIns.readToc()
  local toc = { files = {}, account = {}, character = {}, entry = {} }
  local entryFields = {
    AddonCompartmentFunc = "click", AddonCompartmentFuncOnEnter = "enter", AddonCompartmentFuncOnLeave = "leave",
  }
  local saved = { SavedVariables = toc.account, SavedVariablesPerCharacter = toc.character }
  for line in io.lines("GoblinHubXP.toc") do
    local field, names = line:match("^## (%a+): (.*)")
    if saved[field] then
      for name in names:gmatch("[%w_]+") do saved[field][name] = true end
    end
    if entryFields[field] then toc.entry[entryFields[field]] = names end
    local file = line:match("^%s*([^#%s].-)%s*$")
    -- The TOC has backslashes, which only Windows takes for a folder.
    if file and file:find("%.lua$") then table.insert(toc.files, (file:gsub("\\", "/"))) end
  end
  return toc
end

-- What Bindings.xml tells the game, a list of { name, category, code }: the keys that the player can choose, the global
-- text that is the heading above each, and what it runs. Empty for an addon without this file.
function standIns.readBindings()
  local file = io.open("Bindings.xml")
  if not file then return {} end
  local text = file:read("*a"):gsub("<!%-%-.-%-%->", "")
  file:close()
  local bindings = {}
  for name, category, code in text:gmatch('<Binding name="([%w_]+)" category="([%w_]+)">%s*(.-)%s*</Binding>') do
    table.insert(bindings, { name = name, category = category, code = code })
  end
  return bindings
end

-- The global names that the addon may set while its files load, for strict. toc: from readToc.
function standIns.newWritable(toc)
  local writable = { SLASH_GOBLINHUBXP1 = true }
  for _, name in pairs(toc.entry) do writable[name] = true end
  for _, binding in ipairs(standIns.readBindings()) do
    writable[binding.category], writable["BINDING_NAME_" .. binding.name] = true, true
    for name in binding.code:gmatch("([%w_]+)%(") do writable[name] = true end
  end
  return writable
end

-- Loads the files of the addon in their order, as the game does.
-- game: what newFrames got. toc: from readToc. replaced: a file of which the test has some functions of its own. They
-- are in ns already and stay there instead of those in the file. nil for none.
function standIns.loadFiles(game, toc, environment, ns, replaced)
  game.isLoading = true
  for _, file in ipairs(toc.files) do
    local own = {}
    if file == replaced then
      for name, func in pairs(ns) do own[name] = func end
    end
    setfenv(assert(loadfile(file)), environment)("GoblinHubXP", ns)
    for name, func in pairs(own) do ns[name] = func end
  end
  game.isLoading = false
end

-- Returns the window of the game that a frame of ours lies in, nil for none. The minimap is none: the controller
-- navigation, see createFrame, looks only for a panel that is open, and neither the map nor what it lies in is one.
-- Blizzard_GamepadSmartNavigation/SmartNavigation.lua:1032-1045
local function findGameWindow(frame, minimap)
  while frame and rawget(frame, "scripts") do frame = frame.parent end
  return frame ~= minimap and frame or nil
end

-- named: gets every frame that has a name, under that name. named.cursor is the picture of the cursor, nil for the
-- normal one. named.minimap is the minimap of the game, if the test has one.
-- Returns a list of everything created, the methods, to which a test can add its own, and CreateFrame.
function standIns.newFrames(named)
  local created, Own = {}, {}

  local function newOwn(parent)
    local object = setmetatable({ parent = parent, shown = true, scripts = {}, events = {} }, {
      __index = function(_, name)
        return Own[name] or name:find("^%u") and function() end or nil
      end,
    })
    table.insert(created, object)
    return object
  end

  for _, name in ipairs({ "CreateTexture", "CreateFontString", "CreateMaskTexture", "CreateAnimationGroup",
    "CreateAnimation", "GetStatusBarTexture" }) do
    Own[name] = newOwn
  end
  for _, name in ipairs({ "GetUnboundedStringWidth", "GetUnboundedStringWidthForText", "GetStringHeight" }) do
    Own[name] = function() return 1 end
  end
  -- A frame begins one level above its parent.
  function Own:GetFrameLevel()
    return self.level or (self.parent and self.parent:GetFrameLevel() or 0) + 1
  end
  function Own:SetScale(scale) self.scale = scale end
  function Own:GetScale() return self.scale or 1 end
  function Own:GetEffectiveScale()
    return (self.scale or 1) * (self.parent and self.parent:GetEffectiveScale() or 1)
  end
  function Own:SetSize(width, height) self.width, self.height = width, height end
  function Own:SetScript(script, handler) self.scripts[script] = handler end
  function Own:GetScript(script) return self.scripts[script] end
  function Own:HookScript(script, handler)
    local original = self.scripts[script]
    self.scripts[script] = function(...)
      if original then original(...) end
      handler(...)
    end
  end
  function Own:RegisterEvent(event) self.events[event] = true end
  function Own:UnregisterEvent(event) self.events[event] = nil end
  function Own:EnableMouse() self.takesMouse, self.takesClicks = true, true end
  function Own:EnableMouseMotion() self.takesMouse = true end
  function Own:SetMouseClickEnabled(isEnabled) self.takesClicks = isEnabled end
  function Own:SetMouseMotionEnabled(isEnabled) self.takesMouse = isEnabled end
  function Own:IsMouseClickEnabled() return self.takesClicks or false end
  function Own:IsMouseMotionEnabled() return self.takesMouse or false end
  function Own:SetText(text)
    standIns.checkText(text)
    self.text = text
  end
  function Own:GetText() return self.text end
  function Own:SetEnabled(enabled) self.isDisabled = not enabled end
  function Own:IsEnabled() return not self.isDisabled end
  -- Takes the color off the art of the frame and of all in it, from 0 for none of it to 1 for all
  function Own:DesaturateHierarchy(desaturation)
    assert(type(desaturation) == "number", "DesaturateHierarchy needs a number")
    self.desaturation = desaturation
  end
  function Own:SetMotionScriptsWhileDisabled(hears) self.hearsWhileDisabled = hears end
  function Own:GetFontString() return self.Text end
  function Own:SetTexture(file) self.file = file end
  function Own:SetColorTexture(...) self.color = table.concat({ ... }, " ") end
  function Own:SetVertexColor(...) self.isTinted, self.tint = true, table.concat({ ... }, " ") end
  function Own:SetAllPoints(region) self.covers = region end
  -- The pictures of a button
  function Own:SetNormalTexture(file) self.art = file end
  function Own:SetPushedTexture(file)
    self.pushed = self.pushed or self:CreateTexture()
    self.pushed:SetTexture(file)
  end
  function Own:GetPushedTexture() return self.pushed end
  function Own:SetDisabledTexture(file) self.disabledArt = file end
  function Own:SetHighlightTexture(file, blendMode) self.highlight = file .. " " .. blendMode end
  function Own:SetFrameLevel(level) self.level = level end
  function Own:SetFrameStrata(strata) self.strata = strata end
  function Own:RegisterForDrag(button) self.dragButton = button end
  function Own:RegisterForClicks(...) self.clicks = table.concat({ ... }, " ") end
  function Own:SetDontSavePosition(isNotSaved) self.isNotSaved = isNotSaved end
  function Own:SetParent(parent) self.parent = parent end
  function Own:GetParent() return self.parent end
  function Own:IsShown() return self.shown end
  function Own:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
  -- As in the game, the handlers run for everything that appears or disappears: also for what lies in a window that
  -- opens, and not for a window that is closed while the whole interface is hidden.
  function Own:SetShown(shown)
    assert(type(shown) == "boolean", "SetShown needs true or false")
    if self.shown == shown then return end
    local script, wasVisible = shown and "OnShow" or "OnHide", {}
    for _, object in ipairs(created) do
      if object.scripts[script] then wasVisible[object] = object:IsVisible() end
    end
    self.shown = shown
    for index = 1, #created do
      local object = created[index]
      if wasVisible[object] == not shown and object:IsVisible() == shown then object.scripts[script](object) end
    end
  end
  function Own:Show() self:SetShown(true) end
  function Own:Hide() self:SetShown(false) end

  local function createFrame(frameType, name, parent, template)
    -- The game's controller navigation looks for the buttons of an open window anew when a frame is created in it, and
    -- is refused that in a fight: Blizzard_GamepadSmartNavigation/SmartNavigation.lua:260, 1032, 1799. While the files
    -- load, no window is open.
    local window = findGameWindow(parent, named.minimap)
    assert(not window or named.isLoading and not window:IsVisible(), "a frame is created inside a window of the game")
    local frame = newOwn(parent)
    frame.frameType, frame.template = frameType, template
    if (frameType or ""):find("Button$") then frame:EnableMouse() end -- as every button has it from the start
    if name then
      assert(name:find("^GoblinHubXP"), "a frame without the name of the addon in front: " .. name)
      named[name] = frame
    end
    if template then
      frame.Text, frame.TitleContainer = newOwn(frame), newOwn(frame)
    end
    -- The art of the red button and when the template sets it: Blizzard_SharedXML/SecureUIPanelTemplates.lua:42-69
    if template == "UIPanelButtonTemplate" then
      frame.Left, frame.Middle, frame.Right = newOwn(frame), newOwn(frame), newOwn(frame)
      local function setArt(file)
        return function()
          for _, part in ipairs({ "Left", "Middle", "Right" }) do frame[part]:SetTexture(file) end
        end
      end
      frame.scripts.OnMouseDown = setArt("Interface\\Buttons\\UI-Panel-Button-Down")
      frame.scripts.OnMouseUp = setArt("Interface\\Buttons\\UI-Panel-Button-Up")
      frame.scripts.OnShow = frame.scripts.OnMouseUp
      frame.scripts.OnShow()
    end
    -- The game's bar for dragging: Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.lua:1538-1634. It moves the
    -- window itself unless the callback returns nothing.
    if template == "PanelDragBarTemplate" then
      frame:RegisterForDrag("LeftButton")
      frame.showCursorOnHover, frame.isMovingTarget = false, false
      function frame:SetOnDragStartCallback(callback) self.onDragStart = callback end
      function frame:SetOnDragStopCallback(callback) self.onDragStop = callback end
      function frame:UpdateCursor()
        local showsMove = self.isMovingTarget or self.showCursorOnHover and self:IsMouseMotionFocus()
        named.cursor = showsMove and "UI_MOVE_CURSOR" or nil
      end
      local function updateOnHover()
        if frame.showCursorOnHover then frame:UpdateCursor() end
      end
      frame.scripts.OnEnter, frame.scripts.OnLeave = updateOnHover, updateOnHover
      function frame.scripts.OnDragStart()
        if not frame.onDragStart or frame.onDragStart(frame) then
          frame.isMovingTarget = true
          parent:StartMoving()
        end
        frame:UpdateCursor()
      end
      function frame.scripts.OnDragStop()
        if not frame.onDragStop or frame.onDragStop(frame) then
          frame.isMovingTarget = false
          parent:StopMovingOrSizing()
        end
        frame:UpdateCursor()
      end
    end
    -- Size and place of the X: Blizzard_SharedXML/Camelot/SharedUIPanelTemplates.lua:1-5
    if template == "UIPanelCloseButtonDefaultAnchors" then
      frame:SetSize(28, 28)
      frame:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 3)
    end
    -- The red arrow: Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.lua:672-745 and .xml:1070-1105, as big as the
    -- X. Each of its two buttons is named after what a click on it does. The callback runs before the picture changes.
    if template == "MaximizeMinimizeButtonFrameTemplate" then
      frame:SetSize(28, 28)
      frame.MaximizeButton, frame.MinimizeButton = newOwn(frame), newOwn(frame)
      frame.MaximizeButton:SetAllPoints(frame)
      frame.MinimizeButton:SetAllPoints(frame)
      frame.MaximizeButton:Hide()
      function frame:SetOnMaximizedCallback(callback) self.maximizedCallback = callback end
      function frame:SetOnMinimizedCallback(callback) self.minimizedCallback = callback end
      function frame:Maximize(_, skipsCallback)
        if self.maximizedCallback and not skipsCallback then self.maximizedCallback(self) end
        self.MaximizeButton:Hide()
        self.MinimizeButton:Show()
      end
      function frame:Minimize(_, skipsCallback)
        if self.minimizedCallback and not skipsCallback then self.minimizedCallback(self) end
        self.MaximizeButton:Show()
        self.MinimizeButton:Hide()
      end
      for _, word in ipairs({ "Maximize", "Minimize" }) do
        frame[word .. "Button"].scripts.OnClick = function(button)
          assert(button:IsVisible(), word .. " cannot be clicked while it is hidden")
          frame[word](frame)
          table.insert(named.sounds, "on") -- IG_MAINMENU_OPTION_CHECKBOX_ON
        end
      end
    end
    -- The box of the game's options pages: Blizzard_Settings_Shared/Blizzard_SettingControls.xml:4-10, 80-97 and
    -- .lua:28-68, 573-606. It lights up its row and shows its tooltip by itself, also while it is disabled, but it
    -- makes no sound. What Click does to a disabled one in the client is not known, so the addon has to ask before it.
    if template == "SettingsCheckboxTemplate" then
      frame:SetSize(30, 29)
      frame.hearsWhileDisabled = true
      frame.HoverBackground = newOwn(frame)
      frame.HoverBackground.shown = false
      frame.HoverBackground:SetPoint("TOPLEFT", parent, "TOPLEFT", -10, 0)
      frame.HoverBackground:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -5, 0)
      frame.tooltipPlace = { frame, "ANCHOR_RIGHT", 0, 0 }
      function frame:SetTooltipFunc(write) self.writeTooltip = write end
      function frame:SetCustomTooltipAnchoring(...) self.tooltipPlace = { ... } end
      function frame:OnEnter()
        named.settingsTooltip:SetOwner(unpack(self.tooltipPlace))
        self.writeTooltip()
        named.settingsTooltip:Show()
        self.HoverBackground:Show()
      end
      function frame:OnLeave()
        named.settingsTooltip:Hide()
        self.HoverBackground:Hide()
      end
      frame.scripts.OnEnter, frame.scripts.OnLeave = frame.OnEnter, frame.OnLeave
      function frame:SetChecked(isChecked)
        assert(type(isChecked) == "boolean", "SetChecked needs true or false")
        self.isChecked = isChecked
      end
      function frame:GetChecked() return self.isChecked end
      function frame:Click()
        assert(not self.isDisabled, "a click on a box that is disabled")
        self.isChecked = not self.isChecked
        self.scripts.OnClick(self, "LeftButton", false)
      end
    end
    -- The list of the game's options pages with an arrow on each side: Blizzard_SharedXML/Mainline/
    -- SharedUIPanelTemplates.lua:1364-1449, Blizzard_Menu/DropdownButton.lua and MenuTemplates.lua:813-873. An arrow
    -- changes only the text of the list. Which arrow is gray is worked out with a new menu, after a choice in the open
    -- list, and whenever SignalUpdate is called.
    if template == "SettingsDropdownWithButtonsTemplate" then
      frame:SetSize(223, 38)
      local list, back, forward = newOwn(frame), newOwn(frame), newOwn(frame)
      frame.Dropdown, frame.DecrementButton, frame.IncrementButton = list, back, forward
      list:SetSize(122, 25)
      list:SetPoint("CENTER", frame, "CENTER", 0, 0)
      back:SetSize(26, 25)
      back:SetPoint("RIGHT", list, "LEFT", -5, 0)
      forward:SetSize(26, 25)
      forward:SetPoint("LEFT", list, "RIGHT", 4, 0)

      local entries, fill = {}, nil
      local function findChosen()
        local chosen
        for index, entry in ipairs(entries) do
          if entry.isChosen(entry.data) then
            assert(not chosen, "two entries of a list are chosen")
            chosen = index
          end
        end
        return assert(chosen, "no entry of a list is chosen")
      end
      local function pick(index)
        local entry = entries[index]
        assert(entry.choose(entry.data) == nil, "an answer to the list, which should close")
        list.text = entries[findChosen()].text
      end
      function list.SignalUpdate()
        if #entries == 0 then return end
        local chosen = findChosen()
        list.text = entries[chosen].text
        back.isDisabled, forward.isDisabled = chosen == 1, chosen == #entries
      end
      function list.GenerateMenu()
        if not fill then return end
        entries = {}
        fill(list, { CreateHighlightRadio = function(_, text, isChosen, choose, data)
          standIns.checkText(text)
          table.insert(entries, { text = text, isChosen = isChosen, choose = choose, data = data })
        end })
        list.SignalUpdate()
      end
      function list.SetupMenu(_, newFill)
        fill = newFill
        if list:IsShown() then list.GenerateMenu() end -- also while the page around it is hidden
      end
      list.scripts.OnShow = list.GenerateMenu
      for _, part in ipairs({ list, back, forward }) do
        part.scripts.OnEnter, part.scripts.OnLeave = function() end, function() end
      end

      -- For the tests. step: 1 or -1, a click on an arrow. choose: a click on an entry of the open list.
      function frame.step(step)
        local arrow = step < 0 and back or forward
        assert(arrow:IsVisible() and not arrow.isDisabled, "this arrow cannot be pressed")
        pick(findChosen() + step)
        table.insert(named.sounds, "on") -- IG_MAINMENU_OPTION_CHECKBOX_ON
      end
      function frame.choose(text)
        assert(list:IsVisible(), "the list is not in sight")
        list.GenerateMenu()
        for index, entry in ipairs(entries) do
          if entry.text == text then
            pick(index)
            return list.SignalUpdate()
          end
        end
        error("the list has no " .. text)
      end
      -- What the list shows, with a sign for each arrow that can be pressed
      function frame.read()
        return (back.isDisabled and "" or "< ") .. list.text .. (forward.isDisabled and "" or " >")
      end
      function frame.readEntries()
        local texts = {}
        for index, entry in ipairs(entries) do texts[index] = entry.text end
        return table.concat(texts, ", ")
      end
    end
    return frame
  end

  return created, Own, createFrame
end

-- Where a point of a frame lies, as parts of its width and height from its lower left corner.
local POINTS = {
  TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 },
  LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 },
  BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 },
}

-- Gives our own frames anchors and edges, and lets the player drag them. game.raised is the last one that was raised.
-- Without an anchor a frame has no edges to tell.
-- Own: the methods from newFrames. uiParent: its size is that of the screen, and a test may change it. A test can also
-- give it a scale, that of the game's interface. Then its size counts in units of its own, as in the client.
-- Returns the function that all edges come from: left, right, top and bottom on the screen.
function standIns.addPlaces(game, Own, uiParent)
  function Own:SetWidth(width) self.width = width end
  function Own:SetHeight(height) self.height = height end
  -- Whether new anchors take the mark "placed by the player" away is not known. Here they do, unless a test sets
  -- game.keepsPlacedMark.
  function Own:ClearAllPoints()
    self.points, self.covers, self.isPlaced = nil, nil, game.keepsPlacedMark and self.isPlaced or false
  end
  function Own:SetPoint(point, relativeTo, relativePoint, x, y)
    self.points, self.isPlaced = self.points or {}, game.keepsPlacedMark and self.isPlaced or false
    self.points[point] = { relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y }
  end

  local function getScreenSize()
    local scale = uiParent:GetEffectiveScale()
    return uiParent.width * scale, uiParent.height * scale
  end
  -- Left, right, top and bottom on the screen, from its lower left corner.
  local function edgesOf(object)
    if object == uiParent then
      local width, height = getScreenSize()
      return 0, width, height, 0
    end
    if not rawget(object, "scripts") then -- a window of the game, which answers in units of its own scale
      local scale = object:GetEffectiveScale()
      return object:GetLeft() * scale, object:GetRight() * scale, object:GetTop() * scale, object:GetBottom() * scale
    end
    if object.covers then return edgesOf(object.covers) end
    if not object.points then return end
    -- Size and offsets count in units of the frame's own scale, as the game itself reckons with them:
    -- Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua:1384-1393
    local scale = object:GetEffectiveScale()
    local x, y = {}, {} -- [part of the width or height] = where it lies
    for point, anchor in pairs(object.points) do
      local left, right, top, bottom = edgesOf(anchor.relativeTo)
      local own, other = POINTS[point], POINTS[anchor.relativePoint]
      x[own[1]] = left + other[1] * (right - left) + anchor.x * scale
      y[own[2]] = bottom + other[2] * (top - bottom) + anchor.y * scale
    end
    local function resolve(places, size)
      if places[0] and places[1] then return places[0], places[1] end
      local start = places[0] or places[1] and places[1] - size or places[0.5] - size / 2
      return start, start + size
    end
    local isText = object.font ~= nil
    local width = object.width or isText and object:GetUnboundedStringWidthForText(object.text) or 0
    local height = object.height or isText and object:GetStringHeight() or 0
    local left, right = resolve(x, width * scale)
    local bottom, top = resolve(y, height * scale)
    -- The client holds our windows on the screen. Whether they then tell the edges that the player sees or those where
    -- they were put is not known, so a test can choose with game.tellsHeldEdges.
    if game.tellsHeldEdges and object.isClamped then
      width, height = right - left, top - bottom
      local screenWidth, screenHeight = getScreenSize()
      local insets = object.clampInsets or { 0, 0, 0, 0 }
      left = math.max(-insets[1] * scale, math.min(left, screenWidth - insets[2] * scale - width))
      top = math.max(height - insets[4] * scale, math.min(top, screenHeight - insets[3] * scale))
      return left, left + width, top, top - height
    end
    return left, right, top, bottom
  end
  -- Like every frame, ours answer in units of their own scale.
  for number, name in ipairs({ "GetLeft", "GetRight", "GetTop", "GetBottom" }) do
    Own[name] = function(self)
      local edge = select(number, edgesOf(self))
      return edge and edge / self:GetEffectiveScale()
    end
  end
  -- A frame has a size also while it has no anchor.
  function Own:GetWidth()
    return self.width or (self.points or self.covers) and self:GetRight() - self:GetLeft() or 0
  end
  function Own:GetHeight()
    return self.height or (self.points or self.covers) and self:GetTop() - self:GetBottom() or 0
  end
  function Own:Raise() game.raised = self end
  function Own:SetClampedToScreen(isClamped) self.isClamped = isClamped end
  -- What of the frame is held on the screen, counted from its edges: left, right, top and bottom, to the right and up.
  -- As in Blizzard_PTRFeedback/Blizzard_PTRFeedback.lua:694. Taken to count in units of the frame, like its offsets.
  function Own:SetClampRectInsets(...) self.clampInsets = { ... } end
  -- Blizzard_SharedXML/PortraitFrame.lua:25-28
  function Own:SetTitleOffsets(left, right)
    self.TitleContainer:SetPoint("TOPLEFT", self, "TOPLEFT", left, -1)
    self.TitleContainer:SetPoint("TOPRIGHT", self, "TOPRIGHT", right, -1)
  end

  function Own:SetMovable(movable) self.isMovable = movable end
  function Own:StartMoving(fromMouse)
    assert(self.isMovable and fromMouse == nil, "this window cannot be moved")
    self.isMoving, self.isPlaced = true, true
  end
  -- Whether this alone marks a window as placed by the player is not known. Here it does.
  function Own:StopMovingOrSizing() self.isMoving, self.isPlaced = false, true end
  function Own:SetUserPlaced(isPlaced) self.isPlaced = isPlaced end
  function Own:IsUserPlaced() return self.isPlaced or false end
  return edgesOf
end

-- Gives texts a font. A font of Fonts.xml is as high as the game's font that it inherits, until the addon sets another
-- height, which every text in it follows. Any font that neither Fonts.xml nor heights has stops the test.
-- Own: the methods from newFrames. heights: [name] = height of each font of the game at the normal Text Size. A test
-- may change it before a login. The fonts that only the options page or the signs on the items have are known without
-- it.
-- Also gives the title of a window its font and lets the addon set its text.
-- Returns GetFontInfo, which knows only the fonts of Fonts.xml, and the function that tells how high a line of a text
-- is at the moment and how high its font is at the normal Text Size.
function standIns.addFonts(Own, heights)
  local fonts = {}
  heights.GameFontHighlightHuge, heights.GameFontHighlightLarge, heights.GameFontNormalSmall = 20, 16, 10
  heights.NumberFontNormal = 14
  for line in io.lines("Shared/Fonts.xml") do
    local name, inherited = line:match('<Font name="(.-)" inherits="(.-)"')
    if name then
      local height = assert(heights[inherited], "the test does not know how high this font is: " .. inherited)
      local font = { normalHeight = height, height = height }
      function font.SetFontHeight(_, newHeight) font.height = newHeight end
      fonts[name] = font
    end
  end

  local function check(font)
    assert(fonts[font] or heights[font], "there is no font with this name: " .. tostring(font))
    return font
  end
  local createText = Own.CreateFontString
  function Own:CreateFontString(_, _, font)
    local text = createText(self)
    text.font = check(font)
    return text
  end
  -- DefaultPanelFlatTemplate: Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml:549, PortraitFrame.lua:4, 12
  function Own:GetTitleText()
    self.titleText = self.titleText or self:CreateFontString(nil, nil, "GameFontNormal")
    return self.titleText
  end
  function Own:SetTitle(title) self:GetTitleText():SetText(title) end
  function Own:SetFontObject(font) self.font = check(font) end
  function Own:SetNormalFontObject(font) self.Text.font = check(font) end
  -- The text of a button has these two while the player points at it and while it is gray.
  function Own:SetHighlightFontObject(font) self.highlightFont = check(font) end
  function Own:SetDisabledFontObject(font) self.disabledFont = check(font) end
  function Own:SetFontHeight(height) self.fontHeight = height end

  local function getFontInfo(name)
    local font = assert(fonts[name], "Fonts.xml does not have this font: " .. name)
    return { height = font.height, fontObject = font }
  end
  local function getLineHeight(text)
    local font = fonts[text.font] or { height = heights[text.font], normalHeight = heights[text.font] }
    return text.fontHeight or font.height, font.normalHeight
  end
  return getFontInfo, getLineHeight
end

-- Gives every letter the same width, letterWidth of the height of its font. A text with a width of its own wraps
-- between its words, as in the client, unless the addon has forbidden that.
-- Own: the methods from newFrames. getLineHeight: from addFonts.
function standIns.addLetters(Own, getLineHeight, letterWidth)
  function Own:SetWordWrap(wraps) self.staysInLine = not wraps end
  function Own:GetStringHeight()
    if self.staysInLine then return (getLineHeight(self)) end
    local width, lines, right = getLineHeight(self) * letterWidth, 1, 0
    for word in (self.width and self.text or ""):gmatch("%S+") do
      if right > 0 and right + (1 + #word) * width > self.width then lines, right = lines + 1, 0 end
      right = right + (right > 0 and width or 0) + #word * width
    end
    return lines * getLineHeight(self)
  end
  function Own:GetUnboundedStringWidthForText(text) return #text * getLineHeight(self) * letterWidth end
end

-- The coins of a sum, for a test that wants them. They stand behind its letters and have no width of their own, so the
-- client only has to be told how it draws them.
standIns.COINS = { "g|TGold|t", "s|TSilver|t", "c|TCopper|t" }
function standIns.dropCoins(text) return (text:gsub("|T.-|t", "")) end

-- Where the player sees a sum: the left and the right edge on the screen, and how high its letters are. For each coin
-- the client draws it 1.4 wider and its middle 2 further right than it tells, with letters of 15. Measured in a
-- screenshot.
-- edgesOf: from addPlaces. getLineHeight: from addFonts
function standIns.seeSum(text, edgesOf, getLineHeight)
  local left, right = edgesOf(text)
  local height = getLineHeight(text)
  local _, coins = text.text:gsub("|T", "")
  local factor = coins * height / 15
  return left + 2 * factor - 0.7 * factor, right + 2 * factor + 0.7 * factor, height
end

-- What the player reads of a text that stays in one line: the client cuts one that is wider than its frame and ends it
-- with "...". Without its last letters, not bytes, so that it also holds for other languages.
function standIns.readCut(text)
  local shown = text.text
  if not text.staysInLine or not text.width or text:GetUnboundedStringWidthForText(shown) <= text.width then
    return shown
  end
  repeat
    shown = shown:gsub("[%z\1-\127\194-\244][\128-\191]*$", "")
  until text:GetUnboundedStringWidthForText(shown .. "...") <= text.width
  return shown .. "..."
end

-- For EventRegistry.TriggerEvent. callbacks: [event][owner] = function, as the test has kept them.
function standIns.newTrigger(callbacks)
  return function(_, event, ...)
    for owner, func in pairs(callbacks[event] or {}) do func(owner, ...) end
  end
end

-- For issecretvalue. The client's documentation does not allow nil there: FrameScriptDocumentation.lua:287, 295
function standIns.refuseNil(value)
  if type(value) == "nil" then error("the game is asked whether nil is a hidden value", 3) end
end

-- A number that the game hides from addons. As in the client, an addon can only hand it on: every sum, comparison and
-- text with it raises an error.
local function refuse() error("attempt to perform arithmetic on a secret number value", 2) end
local HIDDEN_NUMBER = require("ffi").metatype("struct { int unused; }", {
  __add = refuse, __sub = refuse, __mul = refuse, __div = refuse, __mod = refuse, __pow = refuse, __unm = refuse,
  __eq = refuse, __lt = refuse, __le = refuse, __concat = refuse, __tostring = refuse, __index = refuse,
  __len = refuse, __call = refuse,
})()
standIns.HIDDEN_NUMBER = HIDDEN_NUMBER
function standIns.getType(value) -- for type, which tells of a hidden number that it is one
  return rawequal(value, HIDDEN_NUMBER) and "number" or type(value)
end
function standIns.isHidden(value) -- for issecretvalue
  standIns.refuseNil(value)
  return rawequal(value, HIDDEN_NUMBER)
end

-- The game's shared tooltip, for the globals of a test. Also returns the tooltip itself, for take, read, update, see
-- and showItem, with takenCount, how often a part of the addon has taken it. It stops the test when the addon writes a
-- field of it, or hides it while it belongs to someone else, or when the client may break one of the two lines that say
-- where the prices come from. Its width is 200 and its height that of its lines, 14 each and 20 more, unless the test
-- sets the fields width and height. The field hides says what the game keeps from addons of that, as it may do once the
-- tooltip has shown something hidden, such as an enemy in a fight: "width", "height" or "both". The test then needs
-- standIns.isHidden as its issecretvalue.
-- gold: what the test has as NORMAL_FONT_COLOR.
function standIns.newTooltip(gold)
  -- WrapTextInColorCode: Blizzard_SharedXMLBase/Color.lua:68
  local tooltip, white = { takenCount = 0 }, {
    r = 1, g = 1, b = 1, WrapTextInColorCode = function(_, text) return "|cffffffff" .. text .. "|r" end,
  }
  local methods = {}
  function methods.SetOwner(_, owner, anchor)
    tooltip.takenCount = tooltip.takenCount + 1
    tooltip.owner, tooltip.anchor, tooltip.place, tooltip.text, tooltip.isShown = owner, anchor, nil, nil, false
  end
  function methods.IsOwned(_, owner) return tooltip.owner == owner end
  function methods.ClearAllPoints()
    assert(tooltip.owner ~= "someone else", "the tooltip of someone else is moved")
    tooltip.place = nil
  end
  function methods.SetPoint(_, point, relativeTo, relativePoint, x, y)
    assert(tooltip.anchor == "ANCHOR_NONE" and not tooltip.place, "the tooltip already has a place")
    assert(relativeTo == tooltip.owner or relativeTo == tooltip.owner.parent
      or relativeTo.template == "DefaultPanelFlatTemplate", "the tooltip hangs on something else")
    tooltip.relativeTo = relativeTo
    tooltip.place = ("%s at %s %g %g"):format(point, relativePoint, x, y)
  end
  -- The client works out its size only when it is shown.
  local function getSize()
    assert(tooltip.isShown, "the size of the tooltip is asked for before it is shown")
    local _, breaks = tooltip.text:gsub("\n", "")
    return tooltip.width or 200, tooltip.height or 14 * (breaks + 1) + 20
  end
  local function hides(what) return tooltip.hides == what or tooltip.hides == "both" end
  function methods.GetWidth()
    local width = getSize()
    return hides("width") and HIDDEN_NUMBER or width
  end
  function methods.GetHeight()
    local _, height = getSize()
    return hides("height") and HIDDEN_NUMBER or height
  end
  -- Where the player sees one that hangs on a point: its left, right, upper and lower edge on the screen. The client
  -- pushes it onto the screen and holds it 25 below the upper edge: Blizzard_SharedXML/SharedTooltipTemplates.lua:14
  -- edgesOf: from addPlaces. The interface has the scale 1 here.
  function tooltip.see(edgesOf, uiParent)
    local width, height = getSize()
    local point, relativePoint, x, y = assert(tooltip.place, "a tooltip without a place"):match(
      "^(%u+) at (%u+) (%S+) (%S+)$")
    local own, other = POINTS[point], POINTS[relativePoint]
    local left, right, top, bottom = edgesOf(tooltip.relativeTo)
    local ownLeft = left + other[1] * (right - left) + x - own[1] * width
    local ownBottom = bottom + other[2] * (top - bottom) + y - own[2] * height
    ownLeft = math.max(0, math.min(ownLeft, uiParent.width - width))
    ownBottom = math.max(0, math.min(ownBottom, uiParent.height - 25 - height))
    return ownLeft, ownLeft + width, ownBottom + height, ownBottom
  end
  function methods.Show() tooltip.isShown = true end
  function methods.Hide()
    assert(tooltip.owner ~= "someone else", "the tooltip of someone else is hidden")
    tooltip.owner, tooltip.text, tooltip.isShown = nil, nil, false
  end

  function tooltip.take() tooltip.owner, tooltip.text = "someone else", "Hearthstone" end
  -- One of the addon with its anchor, or the point it hangs on, and with a mark on every line that is not white and
  -- large as the first one. Without a tooltip an empty text.
  function tooltip.read()
    if not tooltip.text then return "" end
    if tooltip.owner == "someone else" then return tooltip.text end
    assert(tooltip.isShown and tooltip.owner:IsVisible(), "a tooltip without its owner")
    local place = tooltip.anchor
    if place == "ANCHOR_NONE" then place = assert(tooltip.place, "a tooltip without a place") end
    return place .. " " .. tooltip.text
  end
  -- What the game does every 0.2 seconds: Blizzard_GameTooltip/Mainline/GameTooltip.lua:444-462
  function tooltip.update()
    local owner = tooltip.isShown and tooltip.owner
    if owner and owner.UpdateTooltip then owner:UpdateTooltip() end
  end

  local function addLine(text, mark)
    assert(tooltip.owner ~= "someone else", "a line in the tooltip of someone else")
    standIns.checkText(text)
    tooltip.text = (tooltip.text and tooltip.text .. "\n" or "") .. text .. mark
  end

  -- The tooltip of an item, to which addons may add lines after those of the game, each time that it is built anew:
  -- Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua:199, 244-303, 397, 499-502. The addon asks for that once.
  local addToItem, processingInfo
  function methods.GetProcessingTooltipInfo() return processingInfo end
  local gameTooltip = standIns.strict("GameTooltip", methods)
  -- getterName, ...: what the game shows, such as "GetBagItem" with bag and slot. Returns the lines of the addon.
  function tooltip.showItem(getterName, ...)
    tooltip.owner, tooltip.text, tooltip.isShown = "a slot of the game", nil, false
    processingInfo = standIns.strict("tooltip info", {
      getterName = getterName, getterArgs = { n = select("#", ...), ... },
    })
    addToItem(gameTooltip, {})
    local text = tooltip.text or ""
    tooltip.owner, tooltip.text, processingInfo = nil, nil, nil
    return text
  end
  -- Another tooltip of the game, such as the one for comparing. Anything that the addon does with it stops the test.
  function tooltip.showItemElsewhere() addToItem(standIns.strict("another tooltip", {}), {}) end
  -- The part of a link between "|H" and "|h". The game clears the tooltip, writes the item and then lets the addons add
  -- their lines, if any wants to: Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua:590, 244-303
  function methods.SetHyperlink(_, item)
    assert(tooltip.owner and tooltip.owner ~= "someone else", "an item in the tooltip of someone else")
    assert(type(item) == "string" and item:find("^item:%d+"), "the game does not know this link: " .. tostring(item))
    tooltip.text = nil
    addLine("<" .. item .. ">", "")
    processingInfo = standIns.strict("tooltip info", { getterName = "GetHyperlink", getterArgs = { n = 1, item } })
    if addToItem then addToItem(gameTooltip, {}) end
    processingInfo = nil
  end

  return {
    GameTooltip = gameTooltip,
    TooltipDataProcessor = standIns.strict("TooltipDataProcessor", {
      AddTooltipPostCall = function(tooltipType, func)
        assert(tooltipType == 0 and not addToItem, "the addon adds to something else, or twice")
        addToItem = func
      end,
    }),
    GameTooltip_SetTitle = function(_, text, color)
      assert(color == nil or color == gold, "the first line is neither white nor gold")
      tooltip.text = nil
      addLine(text, color and " (gold)" or "")
    end,
    GameTooltip_AddNormalLine = function(_, text) addLine(text, " (gold)") end,
    -- The third value: false for a line that the client never breaks. Left out, it may.
    GameTooltip_AddHighlightLine = function(_, text, wraps)
      local isCredit = text == "Pricing data from TradeSkillMaster" or text == "tradeskillmaster.com"
      assert(wraps == nil and not isCredit or wraps == false and isCredit, "whether the client breaks it: " .. text)
      addLine(text, " (white)")
    end,
    GameTooltip_AddInstructionLine = function(_, text) addLine(text, " (green)") end,
    GameTooltip_AddBlankLineToTooltip = function() addLine("", "") end,
    -- The right column is always white.
    GameTooltip_AddColoredDoubleLine = function(_, left, right, leftColor, rightColor)
      assert(rightColor == white and (leftColor == white or leftColor == gold), "colors of the two columns")
      assert(right ~= "", "an empty column")
      addLine(left .. ": " .. right, leftColor == gold and " (gold)" or tooltip.text and " (white)" or "")
    end,
    HIGHLIGHT_FONT_COLOR = white,
    HERO_TALENTS_COLLAPSE = "Minimize", HERO_TALENTS_EXPAND = "Maximize",
  }, tooltip
end

-- The mouse of a test. Returns what moves it to a frame, or away from all without one. As in the game, the frame before
-- hears that it leaves, and a disabled button does not hear that it comes, unless it was told to. A frame without a
-- handler hears nothing, such as the window with the loot.
function standIns.newMouse()
  local pointed
  local function tell(script)
    if pointed.scripts[script] then pointed.scripts[script](pointed, true) end
  end
  return function(frame)
    if pointed and pointed:IsVisible() then tell("OnLeave") end
    pointed = frame
    if not frame then return end
    assert(frame:IsVisible(), "the mouse cannot be on a hidden frame")
    if not frame.isDisabled or frame.hearsWhileDisabled then tell("OnEnter") end
  end
end

-- The same mouse by its place on the screen, as the player moves it: what hears of it is the uppermost frame of ours
-- there that takes the mouse. moveMouse: from newMouse. created, edgesOf: from newFrames and addPlaces.
-- Returns the pointer:
--   move(object, right, down): the mouse goes to the middle of this frame or text, or so far from it
--   nextFrame(): what lies under it by now hears of it, as in the game. Nothing if that is still the same.
--   leave(): away from all
--   find(takesClicks): the frame under it, or with true the one that a click or a drag there goes to. Nil for none
function standIns.newPointer(created, edgesOf, moveMouse)
  local pointer, mouse = {}, {}
  function pointer.find(takesClicks)
    local found
    for _, object in ipairs(created) do
      if rawget(object, takesClicks and "takesClicks" or "takesMouse") and object:IsVisible() then
        local left, right, top, bottom = edgesOf(object)
        if left and mouse.x >= left and mouse.x <= right and mouse.y >= bottom and mouse.y <= top
          and (not found or object:GetFrameLevel() >= found:GetFrameLevel()) then
          found = object
        end
      end
    end
    return found
  end
  function pointer.nextFrame()
    local frame = mouse.x and pointer.find()
    if frame == mouse.focus then return end
    mouse.focus = frame
    moveMouse(frame)
  end
  function pointer.move(object, right, down)
    assert(object:IsVisible(), "the mouse goes to something that nobody can see")
    local leftEdge, rightEdge, topEdge, bottomEdge = edgesOf(object)
    mouse.x, mouse.y = (leftEdge + rightEdge) / 2 + (right or 0), (topEdge + bottomEdge) / 2 - (down or 0)
    pointer.nextFrame()
  end
  function pointer.leave()
    mouse.x, mouse.focus = nil, nil
    moveMouse()
  end
  return pointer
end

-- The fields of a saved table in words, such as "isOpen true"
function standIns.listFields(saved)
  local fields = {}
  for name, value in pairs(saved) do table.insert(fields, name .. " " .. tostring(value)) end
  table.sort(fields)
  return table.concat(fields, ", ")
end

-- A value in words, with everything that is in a table
function standIns.describe(value)
  if type(value) ~= "table" then return tostring(value) end
  local fields = {}
  for key, member in pairs(value) do
    table.insert(fields, tostring(key) .. " = " .. standIns.describe(member))
  end
  table.sort(fields)
  return "{ " .. table.concat(fields, ", ") .. " }"
end

-- C_Timer.After for a test. getTime: what the test has as GetTime.
-- Also returns what stands for the next frame of the game: it calls back all whose time has come, but not those that
-- are added meanwhile, and returns how many there were.
function standIns.newAfter(getTime)
  local waiting = {}
  local function after(seconds, callback)
    table.insert(waiting, { time = getTime() + seconds, callback = callback })
  end
  local function callBack()
    local due, later = {}, {}
    for _, timer in ipairs(waiting) do table.insert(timer.time <= getTime() and due or later, timer) end
    waiting = later
    for _, timer in ipairs(due) do timer.callback() end
    return #due
  end
  return after, callBack
end

-- The game's boxes for questions, for the globals of a test. Also returns [name] = box, one for each question of the
-- addon, for the player's answers. The name of each begins with that of the addon.
-- As in the game, a second question of the same kind takes the place of the first, one of another kind gets a box of
-- its own, and a box still has the data of the last call after it was closed.
-- Blizzard_StaticPopup/StaticPopup.lua:309, 450, 695, 846
function standIns.newQuestions()
  -- Only names that begin with that of the addon are its own.
  local known = setmetatable({}, { __index = function(_, name) return name:find("^GOBLINHUBXP_") ~= nil end })
  local questions = standIns.strict("StaticPopupDialogs", {}, known)

  local function newBox()
    local box = { isOpen = false, count = 0 }
    function box.cancel()
      if box.question.OnCancel then box.question.OnCancel(box, box.data) end
      box.isOpen = false
    end
    function box.press(word)
      assert(box.isOpen, "nothing was asked")
      if word == box.question.button2 then return box.cancel() end
      assert(word == box.question.button1, "there is no button " .. word)
      box.isOpen = box.question.OnAccept(box, box.data) or false -- a returned value keeps it open
    end
    -- Returns whether there was a question to close. If so, Escape does nothing else.
    function box.escape()
      if not box.isOpen or not box.question.hideOnEscape then return false end
      box.cancel()
      return true
    end
    return box
  end
  local boxes = setmetatable({}, { __index = function(boxes, name)
    assert(known[name], "no question of the addon can have this name: " .. name)
    boxes[name] = newBox()
    return boxes[name]
  end })

  local function ask(which, firstText, secondText, data)
    local box = boxes[which]
    if box.isOpen then box.cancel() end
    box.question, box.data, box.isOpen, box.count = questions[which], data, true, box.count + 1
    box.text = box.question.text:format(firstText, secondText)
    standIns.checkText(box.text)
  end
  local function closeBox(which)
    assert(known[which], "the addon closes a question of the game")
    boxes[which].isOpen = false
  end
  return { StaticPopupDialogs = questions, StaticPopup_Show = ask, StaticPopup_Hide = closeBox }, boxes
end

-- Everything of the game that only the options pages need, for the globals of a test. The words are those of the
-- English client. game.options is the game's window of options: page, rowPage and gatheringPage, our three frames in
-- it, isInFight, which a test can change, show for one of the three, the first if left out, showAnother and close,
-- which the player can do in any fight, resetAll and readTooltip.
-- game: what the test looks at. createFrame, uiParent: as for newFrames and addPlaces.
function standIns.newOptionsGlobals(game, createFrame, uiParent)
  local options = { isInFight = false }
  game.options = options

  -- The tooltip of all options pages. It belongs to them alone, so nobody asks whose it is.
  local tooltip = {}
  local methods = {}
  function methods.SetOwner(_, owner, anchor, x, y)
    tooltip.owner, tooltip.place, tooltip.text = owner, ("%s %d %d"):format(anchor, x or 0, y or 0), nil
    tooltip.isShown = false
  end
  function methods.Show() tooltip.isShown = tooltip.text ~= nil end
  function methods.Hide() tooltip.owner, tooltip.text, tooltip.isShown = nil, nil, false end
  game.settingsTooltip = standIns.strict("SettingsTooltip", methods)
  -- Returns the text, or an empty one without a tooltip, then its anchor and what it hangs on.
  function options.readTooltip()
    if not tooltip.isShown then return "" end
    assert(tooltip.owner:IsVisible(), "a tooltip without its owner")
    return tooltip.text, tooltip.place, tooltip.owner
  end

  -- The window and the part of it that shows a page: Blizzard_Settings_Shared/Blizzard_SettingsPanel.xml:4-110
  local window, canvas
  local shownPage -- of the addon, nil while it is one of the game
  local function open()
    if not window then
      window = createFrame("Frame", nil, uiParent)
      window.shown = false
      window:SetSize(920, 724)
      window:SetPoint("CENTER", uiParent, "CENTER", 0, 0)
      canvas = createFrame("Frame", nil, window)
      canvas:SetSize(665, 601)
      canvas:SetPoint("TOPLEFT", window, "TOPLEFT", 233, -76)
    end
    window:Show()
  end
  -- What the game does with the frames of two pages: Blizzard_SettingsPanel.lua:840-852, 918-968
  local function change(page)
    open()
    if shownPage == page then return end
    if shownPage then
      shownPage:SetParent(nil)
      shownPage:ClearAllPoints()
      shownPage:Hide()
    end
    shownPage = page
    if page then
      page:SetParent(canvas)
      page:ClearAllPoints()
      page:SetAllPoints(canvas)
      page:Show()
    end
  end
  function options.show(page) change(page or options.page) end
  function options.showAnother() change(nil) end -- one of the game
  function options.close() window:Hide() end
  function options.isOpen() return window ~= nil and window:IsVisible() end

  -- The pages of the addon by the ID of their category: options.page, and below it in the list options.rowPage and
  -- options.gatheringPage
  local pages, isRegistered = {}, false
  local function addPage(frame)
    assert(not frame.shown and not frame.parent and not frame.width, "the game places and shows the page")
    table.insert(pages, frame)
    local id = #pages
    return { GetID = function() return id end }
  end
  local category
  -- "All Settings" on any page of the game, which has asked by then: Blizzard_SettingsPanel.lua:1-5, 567-600
  function options.resetAll()
    for _, frame in ipairs(pages) do frame:OnDefault() end
  end
  local function initTooltip(name, text)
    assert(tooltip.owner, "a tooltip that belongs to nothing")
    if type(text) == "function" then text = text() end
    standIns.checkText(name)
    tooltip.text = name .. " (white)"
    if text then -- Blizzard_Settings_Shared/Blizzard_Settings.lua:289-298
      standIns.checkText(text)
      tooltip.text = tooltip.text .. "\n" .. text .. " (gold)"
    end
  end

  -- The game's palette for a color. It acts as its own code does, Blizzard_ColorPickerFrame/Mainline/
  -- ColorPickerFrame.lua: it tells of the first color while it opens (:158-173, 25-40), a click outside of it is
  -- Cancel (:76-85), and Okay tells of the color once more (:4-20). Not seen in the game.
  -- options.palette: point(red, green, blue), press("Okay" or "Cancel"), clickOutside(), which the game does before
  --   anything else hears of a click, isOpen, and answer, one of "nothing", "hidden", "odd" and "error"
  local palette = { isOpen = false }
  options.palette = palette
  local info, red, green, blue
  local function failPalette(name)
    if palette.answer == "error" then error("the palette raises an error in " .. name, 0) end
  end
  function palette.point(...)
    red, green, blue = ...
    info.swatchFunc()
  end
  local function endPalette(isKept)
    palette.isOpen = false
    if isKept then info.swatchFunc() elseif info.cancelFunc then info.cancelFunc(palette.first) end
  end
  function palette.press(word)
    assert(palette.isOpen, "the palette is closed")
    endPalette(word == "Okay")
  end
  function palette.clickOutside() if palette.isOpen then endPalette(false) end end
  local colorPicker = standIns.strict("ColorPickerFrame", {
    SetupColorPickerAndShow = function(_, wanted)
      failPalette("SetupColorPickerAndShow")
      if palette.answer == "nothing" then return end
      assert(wanted.r and wanted.g and wanted.b and wanted.hasOpacity == false, "the palette gets no color")
      info, palette.first = wanted, { r = wanted.r, g = wanted.g, b = wanted.b }
      palette.point(wanted.r, wanted.g, wanted.b)
      palette.isOpen = true
    end,
    GetColorRGB = function()
      failPalette("GetColorRGB")
      if palette.answer == "nothing" then return end
      if palette.answer == "hidden" then return HIDDEN_NUMBER, HIDDEN_NUMBER, HIDDEN_NUMBER end
      if palette.answer == "odd" then return "1", 0.5, 2 end
      return red, green, blue
    end,
  })
  return {
    Settings = standIns.strict("Settings", {
      RegisterCanvasLayoutCategory = function(frame, name)
        category = addPage(frame)
        options.page, options.name = frame, name
        return category
      end,
      RegisterCanvasLayoutSubcategory = function(parentCategory, frame, name)
        assert(parentCategory == category, "the page belongs below ours")
        if name == "Price Row" then
          options.rowPage, options.rowName = frame, name
        elseif name == "Gathering" then
          options.gatheringPage = frame
        else
          error("a page that the tests do not know: " .. tostring(name))
        end
        return addPage(frame)
      end,
      RegisterAddOnCategory = function(registered)
        assert(registered == category, "another page is registered")
        isRegistered = true
      end,
      OpenToCategory = function(categoryID)
        assert(not options.isInFight, "an action of the addon is blocked in a fight")
        change(assert(isRegistered and pages[categoryID], "there is no such page"))
      end,
      InitTooltip = initTooltip,
    }),
    SettingsTooltip = game.settingsTooltip, ColorPickerFrame = colorPicker,
    InCombatLockdown = function()
      assert(not game.isLoading, "whether this already tells of a fight while the files load is not known")
      return options.isInFight
    end,
    ERR_NOT_IN_COMBAT = "You can't do that while in combat",
    GRAY_FONT_COLOR = { r = 0.5, g = 0.5, b = 0.5 },
    OPTIONS = "Options", PREVIEW = "Preview", OFF = "Off",
    SETTINGS_DEFAULTS = "Defaults", RESET_POSITION = "Reset Position",
    HUD_EDIT_MODE_SETTING_DAMAGE_METER_TEXT_SIZE = "Text Size", HUD_EDIT_MODE_SETTING_MINIMAP_SIZE = "Size",
    PERCENTAGE_STRING = "%d%%",
    ACCESSIBILITY_LABEL = "Accessibility", ACCESSIBILITY_FONT_SIZE_LABEL = "Text Scale",
    ACCESSIBILITY_FONT_SIZE_SMALL_LABEL = "Small", ACCESSIBILITY_FONT_SIZE_MEDIUM_LABEL = "Medium",
    ACCESSIBILITY_FONT_SIZE_LARGE_LABEL = "Large", ACCESSIBILITY_FONT_SIZE_EXTRA_LARGE_LABEL = "Extra Large",
    ACCESSIBILITY_FONT_SIZE_HUGE_LABEL = "Huge", ACCESSIBILITY_FONT_SIZE_GIGANTIC_LABEL = "Gigantic",
  }
end

return standIns
