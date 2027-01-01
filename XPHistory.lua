-- The history of the XP tracker: what is its own in the window of HistoryWindow.lua, which draws the entries and
-- deletes them. Here are its texts, XP per hour, the levels of an entry, its amounts in the tooltip and why it is not
-- compared, and the present level of the character. That one decides which entries are compared, as XPSession.lua says.
-- The list is GoblinHubXPDB.history, which XP.lua fills.

local _, ns = ...

local level -- the present one, read at every drawing

-- one, several: a text for one level and a text for two of them. first: nil if it is not known. A damaged file may have
-- left something else there.
local function formatLevels(one, several, first, last)
  if type(first) ~= "number" or first == last then return one:format(last) end
  return several:format(first, last)
end

local function getTotal(entry)
  return entry.kills + entry.quests + entry.other
end

-- HistoryWindow.lua says what each field is for.
local history = ns.createHistory({
  name = "GoblinHubXPHistory",
  question = "GOBLINHUBXP_DELETE_SESSION",
  questionText = "Delete this session?\n%s, %s XP per hour",
  clearQuestion = "GOBLINHUBXP_DELETE_ALL_SESSIONS",
  noun = "XP",
  columns = { { name = "levels", textOf = function(entry)
    return formatLevels(UNIT_LEVEL_TEMPLATE, MEETINGSTONE_LEVEL, entry.startLevel, entry.level)
  end } },
  setButton = ns.setXPHistoryButton,
  getEntries = function() return GoblinHubXPDB.history end,
  startDrawing = function(entries)
    level = UnitLevel("player")
    local title = formatLevels("Best XP per Hour, Level %d", "Best XP per Hour, Levels %d-%d",
      ns.getLowestNear(level), level)
    return title, ns.getBestXP(entries, level)
  end,
  sayNothingCompared = function()
    return { words = "No best session yet", line = formatLevels("It needs 10 minutes or more at level %d.",
      "It needs 10 minutes or more at levels %d-%d.", ns.getLowestNear(level), level) }
  end,
  isCompared = function(entry)
    local isNear, isLong = ns.compareXP(entry, level)
    return isNear and isLong
  end,
  getRate = function(entry) return (ns.getXPRate(getTotal(entry), entry.seconds)) end,
  formatRate = BreakUpLargeNumbers,
  createAmount = function(row)
    row.amount = row:CreateFontString(nil, "ARTWORK", "GoblinHubXPFontNumber")
  end,
  getAmountWidth = function(rate, ruler) return ns.measureWidest(ruler, { BreakUpLargeNumbers(rate) }) end,
  drawAmount = function(row, rate, middle)
    row.amount:SetText(BreakUpLargeNumbers(rate))
    row.amount:SetPoint("RIGHT", row, "TOPRIGHT", -ns.sizes.ROW_OVERHANG, -middle)
  end,
  needsTooltip = function() return true end,
  writeTooltip = function(entry, isBelowPlaces)
    if isBelowPlaces then
      GameTooltip_AddBlankLineToTooltip(GameTooltip)
    end
    ns.addAmount(TOTAL, BreakUpLargeNumbers(getTotal(entry)), true)
    ns.addAmount(QUICKBUTTON_NAME_KILLS, BreakUpLargeNumbers(entry.kills))
    ns.addAmount(QUESTS_LABEL, BreakUpLargeNumbers(entry.quests))
    ns.addAmount(OTHER, BreakUpLargeNumbers(entry.other))

    local isNear, isLong = ns.compareXP(entry, level)
    local reasons = {}
    if not isNear then
      table.insert(reasons, ("Ended at level %d and you're level %d, so it isn't compared."):format(entry.level, level))
    end
    if not isLong then
      table.insert(reasons, "Too short to compare: under 10 minutes.")
    end
    ns.addNotes(reasons)
  end,
  onDelete = ns.dropSavedXP,
})

ns.toggleXPHistory, ns.showSavedXP = history.toggle, history.showSaved

-- A new level changes the title and what is compared. The rows stay as high as they are, so the list keeps its place.
local window = history.window
local function listen()
  ns.listen(window, { PLAYER_LEVEL_CHANGED = window:IsVisible() })
end
window:HookScript("OnShow", listen)
window:HookScript("OnHide", listen)
window:SetScript("OnEvent", function() history.update(ScrollBoxConstants.RetainScrollPosition) end)
