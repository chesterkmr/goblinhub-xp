-- This file is the same in all GoblinHub addons that have it.
--
-- What our pages in the game's options have alike: a page with its button Defaults, the rows that settings are made of,
-- the previews, the questions before something that cannot be taken back, the two rows that several addons have, "Text
-- Size" and "Window positions", and the ways to the pages.
-- Shows what is saved and writes what the player chooses. Which rows a page has is in Options.lua.

local _, ns = ...

-- Sizes in UI units. They are those of the game's own pages, so that ours look like them.
local NAME_LEFT, NAME_TOP = 7, 22
local LINE_WIDTH, LINE_HEIGHT, LINE_TOP = 630, 1, 50
local DEFAULTS_WIDTH, DEFAULTS_RIGHT, DEFAULTS_TOP = 96, 36, 16
local BUTTON_HEIGHT = 22

local FIRST_TOP = 62 -- of what stands first below the line
local HEADING_LEFT, HEADING_HEIGHT, GAP_ABOVE_HEADING = 17, 45, 16
local ROW_LEFT, ROW_WIDTH, ROW_HEIGHT, GAP_BETWEEN_ROWS = 10, 635, 26, 9
ns.SETTING_HEIGHT = ROW_HEIGHT -- for who puts something of its own into a row from ns.addSetting
local STRIP_LEFT, STRIP_RIGHT, STRIP_ALPHA = -10, -5, 0.1

-- In a row, the first three from its left edge, the others from its middle
local LABEL_LEFT, INDENT, NOTE_LEFT = 37, 15, 276
local LABEL_RIGHT, HALF_RIGHT = -85, -80
local BOX_LEFT, LIST_LEFT, LIST_HIGHER, BUTTON_LEFT = -80, -48, 3, -40
local LIST_WIDTH, BUTTON_WIDTH = 220, 200
local TOOLTIP_X = -10 -- from the right end of the half with the label

local PREVIEW_LEFT, PREVIEW_WIDTH, PREVIEW_HEIGHT = 240, 281, 53

local WIDE_BOX_LEFT, WIDE_BOX_WIDTH = 17, 630 -- of a preview that stands first on its page

-- What the list for the Text Size offers. value: what the setting is then, nil for the default, which saves nothing
local TEXT_SIZES = {
  { text = "Same as the game" },
  { value = "small", text = ACCESSIBILITY_FONT_SIZE_SMALL_LABEL },
  { value = "medium", text = ACCESSIBILITY_FONT_SIZE_MEDIUM_LABEL },
  { value = "large", text = ACCESSIBILITY_FONT_SIZE_LARGE_LABEL },
  { value = "extraLarge", text = ACCESSIBILITY_FONT_SIZE_EXTRA_LARGE_LABEL },
  { value = "huge", text = ACCESSIBILITY_FONT_SIZE_HUGE_LABEL },
  { value = "gigantic", text = ACCESSIBILITY_FONT_SIZE_GIGANTIC_LABEL },
}

local RESET_QUESTION = "GOBLINHUBXP_RESET_POSITION"

local pages = {} -- all, from ns.createPage

-- Call this after everything that changes what the pages show. Does nothing while none of them is visible.
function ns.drawOptions()
  for _, page in ipairs(pages) do
    if page:IsVisible() then
      for _, draw in ipairs(page.drawers) do
        draw()
      end
    end
  end
end

-- The questions. The game's own box, as for deleting a session.

local questions = {} -- the names of all in StaticPopupDialogs

-- accept: what the button Reset does. Returns nothing, because a returned value would keep the box open.
local function addQuestion(name, text, accept)
  table.insert(questions, name)
  -- Without fullScreenCover: that takes the mouse and the keys of the whole screen, so in a fight the player would
  -- stand still.
  StaticPopupDialogs[name] = {
    text = text,
    button1 = RESET,
    button2 = CANCEL,
    OnAccept = accept,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
  }
end

-- question: the only one that may stay open, nil for none
local function hideQuestions(question)
  for _, name in ipairs(questions) do
    if name ~= question then
      StaticPopup_Hide(name)
    end
  end
end

-- Never leaves more than one question open.
local function ask(question)
  hideQuestions(question)
  StaticPopup_Show(question)
end

-- The parts of a page

-- Returns an empty page with its name, the button Defaults and the line below them. Its fields: drawers, functions
-- that each set one part of the page to what is saved, nextTop, where the next part begins, and name.
-- question: a name for the one that Defaults asks. text: what it says about what goes back and what stays
-- reset: puts back everything that the page sets, and nothing else
function ns.createPage(name, question, text, reset)
  -- The game gives the page its place and size when it shows it, and hides it for another one.
  local page = CreateFrame("Frame")
  page:Hide()
  page.drawers, page.nextTop, page.name = {}, FIRST_TOP, name
  table.insert(pages, page)

  -- The game calls this for "All Settings" on any of its pages, so this one may not be visible. It has asked by then.
  function page.OnDefault()
    reset()
    ns.drawOptions()
  end
  addQuestion(question, "Reset the settings on this page?\n\n" .. text, page.OnDefault)

  local title = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
  title:SetPoint("TOPLEFT", page, "TOPLEFT", NAME_LEFT, -NAME_TOP)
  title:SetText(name)

  -- Ours, because the game hides its own on such a page.
  local defaultsButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
  defaultsButton:SetSize(DEFAULTS_WIDTH, BUTTON_HEIGHT)
  defaultsButton:SetPoint("TOPRIGHT", page, "TOPRIGHT", -DEFAULTS_RIGHT, -DEFAULTS_TOP)
  defaultsButton:SetText(SETTINGS_DEFAULTS)
  defaultsButton:SetScript("OnClick", function() ask(question) end)
  defaultsButton:HookScript("OnEnter", function()
    SettingsTooltip:SetOwner(defaultsButton, "ANCHOR_BOTTOM")
    Settings.InitTooltip(SETTINGS_DEFAULTS, "Resets the settings on this page to their defaults.")
    SettingsTooltip:Show()
  end)
  defaultsButton:HookScript("OnLeave", function() SettingsTooltip:Hide() end) -- when the page hides, its rows do this

  local line = page:CreateTexture(nil, "ARTWORK")
  line:SetAtlas("Options_HorizontalDivider")
  line:SetSize(LINE_WIDTH, LINE_HEIGHT)
  line:SetPoint("TOP", page, "TOP", 0, -LINE_TOP)

  page:HookScript("OnShow", function()
    EventRegistry:RegisterCallback("ColorManager.OnColorDataUpdated", ns.drawOptions, page)
    CVarCallbackRegistry:RegisterCallback("colorblindMode", ns.drawOptions, page)
    EventRegistry:RegisterCallback("GoblinHubXP.TextSize", ns.drawOptions, page)
  end)
  page:HookScript("OnHide", function()
    EventRegistry:UnregisterCallback("ColorManager.OnColorDataUpdated", page)
    CVarCallbackRegistry:UnregisterCallback("colorblindMode", page)
    EventRegistry:UnregisterCallback("GoblinHubXP.TextSize", page)
    hideQuestions()
  end)
  return page
end

-- Takes room for the next part of the page. Returns where that begins, from the upper edge of the page.
function ns.takeRoom(page, height)
  local top = page.nextTop
  page.nextTop = top + height + GAP_BETWEEN_ROWS
  return top
end

function ns.addHeading(page, text)
  local heading = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  heading:SetPoint("TOPLEFT", page, "TOPLEFT", HEADING_LEFT, -ns.takeRoom(page, HEADING_HEIGHT) - GAP_ABOVE_HEADING)
  heading:SetText(text)
end

-- Returns a row that has only its label, in the field label.
-- isChild: true if it belongs to the row above. Then its label is smaller and stands further to the right, as on the
-- pages of the game.
local function addRow(page, name, height, isChild)
  local row = CreateFrame("Frame", nil, page)
  row:SetSize(ROW_WIDTH, height)
  row:SetPoint("TOPLEFT", page, "TOPLEFT", ROW_LEFT, -ns.takeRoom(page, height))
  local label = row:CreateFontString(nil, "OVERLAY", isChild and "GameFontNormalSmall" or "GameFontNormal")
  label:SetPoint("LEFT", row, "LEFT", isChild and LABEL_LEFT + INDENT or LABEL_LEFT, 0)
  label:SetPoint("RIGHT", row, "CENTER", LABEL_RIGHT, 0)
  label:SetJustifyH("LEFT")
  label:SetWordWrap(false)
  label:SetText(name)
  row.label = label
  return row
end

-- Lights the row up and shows its tooltip while the player points at this part of it. Not ns.addTooltip: the pages of
-- the options have a tooltip of their own.
local function addTooltip(row, part)
  local function leave()
    row.strip:Hide()
    SettingsTooltip:Hide()
  end
  part:HookScript("OnEnter", function()
    row.strip:Show()
    SettingsTooltip:SetOwner(row.half, "ANCHOR_RIGHT", TOOLTIP_X, 0)
    row.explain()
    SettingsTooltip:Show()
  end)
  part:HookScript("OnLeave", leave)
  part:HookScript("OnHide", leave)
end

-- Returns the row of a setting, with its left half, which takes the mouse, in the field half.
-- explanation: for the tooltip, a text or a function that returns it. isChild: as for addRow
function ns.addSetting(page, name, explanation, isChild)
  local row = addRow(page, name, ROW_HEIGHT, isChild)
  row.strip = row:CreateTexture(nil, "BACKGROUND")
  row.strip:SetColorTexture(1, 1, 1, STRIP_ALPHA)
  row.strip:SetPoint("TOPLEFT", row, "TOPLEFT", STRIP_LEFT, 0)
  row.strip:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", STRIP_RIGHT, 0)
  row.strip:Hide()

  row.half = CreateFrame("Frame", nil, row)
  row.half:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
  row.half:SetPoint("BOTTOMRIGHT", row, "BOTTOM", HALF_RIGHT, 0)
  row.half:EnableMouse(true)
  function row.explain()
    Settings.InitTooltip(name, explanation)
  end
  addTooltip(row, row.half)
  return row
end

-- Returns a box to tick. The template makes no sound.
-- write: gets whether it is ticked from now on.
function ns.createBox(parent, write)
  local box = CreateFrame("CheckButton", nil, parent, "SettingsCheckboxTemplate")
  box:SetScript("OnClick", function()
    local isOn = box:GetChecked()
    PlaySound(isOn and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    write(isOn)
    ns.drawOptions()
  end)
  return box
end

-- A setting with a box.
-- read: returns whether it is on, the note beside the box, nil for none, and true if the player cannot switch it now.
-- Then the row is gray, but the tick still shows whether it is on. write: as for ns.createBox. isChild: as for addRow
function ns.addSwitch(page, name, explanation, read, write, isChild)
  local row = ns.addSetting(page, name, explanation, isChild)
  local box = ns.createBox(row, write)
  box:SetPoint("LEFT", row, "CENTER", BOX_LEFT, 0)
  -- The template lights the row up and shows the tooltip by itself, also while the box is disabled.
  box:SetCustomTooltipAnchoring(row.half, "ANCHOR_RIGHT", TOOLTIP_X, 0)
  box:SetTooltipFunc(row.explain)
  box:HookScript("OnHide", box.OnLeave)
  row.half:SetScript("OnMouseUp", function()
    if box:IsEnabled() then
      box:Click()
    end
  end)

  local note = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  note:SetPoint("LEFT", row, "LEFT", NOTE_LEFT, 0)
  note:SetPoint("RIGHT", row, "RIGHT", 0, 0)
  note:SetJustifyH("LEFT")

  table.insert(page.drawers, function()
    local isOn, text, isBlocked = read()
    local color = isBlocked and GRAY_FONT_COLOR or NORMAL_FONT_COLOR
    row.label:SetTextColor(color.r, color.g, color.b)
    box:SetEnabled(not isBlocked)
    box:DesaturateHierarchy(isBlocked and 1 or 0) -- the template brings a gray tick, but no gray box
    box:SetChecked(isOn)
    note:SetText(text or "")
  end)
end

-- A setting with a list and an arrow on each side of it.
-- choices: a list as TEXT_SIZES. read: returns the value that counts. write: gets that of the new choice.
function ns.addList(page, name, explanation, choices, read, write)
  local row = ns.addSetting(page, name, explanation)
  local list = CreateFrame("Frame", nil, row, "SettingsDropdownWithButtonsTemplate")
  list:SetPoint("LEFT", row, "CENTER", LIST_LEFT, LIST_HIGHER)
  list.Dropdown:SetWidth(LIST_WIDTH)
  addTooltip(row, list.Dropdown)

  local function isChosen(choice)
    return choice.value == read()
  end
  -- Returns nothing, so that the list closes.
  local function choose(choice)
    write(choice.value)
    ns.drawOptions()
  end
  -- Only here, because the list asks at once what is chosen, and nothing is saved yet while the files load.
  page:HookScript("OnShow", function()
    list.Dropdown:SetupMenu(function(_, menu)
      for _, choice in ipairs(choices) do
        menu:CreateHighlightRadio(choice.text, isChosen, choose, choice)
      end
    end)
  end)
  -- Without this the arrows would stay as they were after a click on one of them: the template then changes only the
  -- text of the list.
  table.insert(page.drawers, function() list.Dropdown:SignalUpdate() end)
end

-- A row with a red button. word: what stands on it. click: what it does. Returns the row and the button.
function ns.addButton(page, name, explanation, word, click)
  local row = ns.addSetting(page, name, explanation)
  local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  button:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
  button:SetPoint("LEFT", row, "CENTER", BUTTON_LEFT, 0)
  button:SetText(word)
  button:SetScript("OnClick", click)
  addTooltip(row, button)
  return row, button
end

-- Returns the box for a preview that stands first on its page.
function ns.addWideBox(page, height)
  local box = CreateFrame("Frame", nil, page, "TooltipBackdropTemplate")
  box:SetSize(WIDE_BOX_WIDTH, height)
  box:SetPoint("TOPLEFT", page, "TOPLEFT", WIDE_BOX_LEFT, -ns.takeRoom(page, height))
  return box
end

-- Returns the box for the preview of the setting above.
function ns.addPreview(page)
  local row = addRow(page, PREVIEW, PREVIEW_HEIGHT, true)
  local box = CreateFrame("Frame", nil, row, "TooltipBackdropTemplate")
  box:SetSize(PREVIEW_WIDTH, PREVIEW_HEIGHT)
  box:SetPoint("TOPLEFT", row, "TOPLEFT", PREVIEW_LEFT, 0)
  return box
end

-- The two rows that several addons have

-- The list for the Text Size. where: in which windows it counts, for its explanation. addSample(page): adds the preview
-- below it, left out for none
function ns.addTextSize(page, where, addSample)
  ns.addList(page, HUD_EDIT_MODE_SETTING_DAMAGE_METER_TEXT_SIZE,
    ('Sets the text size in %s. "Same as the game" uses the game\'s %s setting under %s.')
      :format(where, ACCESSIBILITY_FONT_SIZE_LABEL, ACCESSIBILITY_LABEL),
    TEXT_SIZES, ns.getTextSize,
    function(word)
      GoblinHubXPDB.textSize = word
      ns.applyTextSize()
    end)
  if addSample then
    addSample(page)
  end
end

-- The button that puts the windows back to where they open at first.
-- hasMoved: returns whether the player has moved any. reset: puts them back. explanation: what the button does then.
-- question: which windows go back, for the question that comes first
function ns.addPlaces(page, hasMoved, reset, explanation, question)
  addQuestion(RESET_QUESTION, "Reset the window positions?\n\n" .. question, function()
    reset()
    ns.drawOptions()
  end)
  local places, resetButton = ns.addButton(page, "Window positions",
    function() return hasMoved() and explanation or "You haven't moved any windows." end,
    RESET_POSITION, function() ask(RESET_QUESTION) end)
  resetButton:SetMotionScriptsWhileDisabled(true) -- so that its tooltip can say why it is gray

  local function drawResetButton()
    resetButton:SetEnabled(hasMoved())
  end
  table.insert(page.drawers, drawResetButton)
  -- The player can drag a window while the page is open, and nothing tells the page.
  places.half:HookScript("OnEnter", drawResetButton)
  resetButton:HookScript("OnEnter", drawResetButton)
end

-- The ways to the pages

local categories = {} -- [page] = what the game calls it

-- Puts all pages into the list of the game's options. The one that was created first is the page of the addon, and the
-- others stand below it in their order. Call this once, after the last of them.
-- Never the page with a list that the game offers: lists of addons break the search of the options on Forever.
function ns.registerPages()
  local mainPage = pages[1]
  local mainCategory = Settings.RegisterCanvasLayoutCategory(mainPage, mainPage.name)
  categories[mainPage] = mainCategory
  for index = 2, #pages do
    local page = pages[index]
    categories[page] = Settings.RegisterCanvasLayoutSubcategory(mainCategory, page, page.name)
  end
  Settings.RegisterAddOnCategory(mainCategory)
end

-- In a fight the game blocks this for addons, so the chat says it instead.
function ns.openPage(page)
  if InCombatLockdown() then
    ns.say(ERR_NOT_IN_COMBAT)
  else
    Settings.OpenToCategory(categories[page]:GetID())
  end
end

function ns.openOptions() ns.openPage(pages[1]) end

