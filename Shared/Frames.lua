-- This file is the same in all GoblinHub addons that have it.
--
-- The parts of a row and what is drawn with them: icon, name and columns, the light strip behind it, the light of an
-- amount that has grown, sums with coins as wide as the player sees them, and how much room a text needs. Also the
-- sizes that several files share, and the list of the game's bag windows.

local _, ns = ...

-- Sizes in UI units. Those named TEXT grow with the player's Text Size.
local MIN_CONTENT_WIDTH = 220

local ROW_TEXT = 14
local ROW_PADDING = 8 -- added to the height of the text
local FADE_SECONDS = 0.3

local ROW_OVERHANG = 6
local ICON_SIZE, GAP_BEFORE_NAME, GAP_BEFORE_GOLD, GAP_BETWEEN_COINS = 24, 8, 16, 8
local WIDEST_TWO_DIGITS = 88
local STRIP_END_WIDTH, STRIP_ALPHA = 6, 0.2

-- Of the windows with a list
local GAP_BEFORE_SCROLL_BAR, SCROLL_BAR_WIDTH = 4, 8
local ROOM_AFTER_ROW = ROW_OVERHANG + GAP_BEFORE_SCROLL_BAR + SCROLL_BAR_WIDTH
local INTO_MARGIN = 2 -- how far scroll bar and lines reach beyond the content that ns.fitWindow knows

-- What the other files need of these, and what several of them need, so that no number is written in two files.
ns.sizes = {
  TITLE_BAR_HEIGHT = 20, PADDING_BOTTOM = 14, -- of a window, above and below its content
  NUMBER_TEXT = 24, NUMBER_PADDING = 2, ROW_TEXT = ROW_TEXT,
  MIN_ROW_HEIGHT = 28, MIN_PLAIN_ROW_HEIGHT = 24, -- the second of a row without an icon
  LIGHT_OVERHANG = 3, LOADING_ALPHA = 0.65,
  BAR_HEIGHT = 15, BAR_INSET = 6,
  BAR_DARKENED = 0.32, -- of its color, while the session is paused
  ROW_OVERHANG = ROW_OVERHANG, STRIP_ALPHA = STRIP_ALPHA,
  ICON_SIZE = ICON_SIZE, GAP_BEFORE_NAME = GAP_BEFORE_NAME,
  GAP_BEFORE_GOLD = GAP_BEFORE_GOLD, GAP_BETWEEN_COINS = GAP_BETWEEN_COINS, WIDEST_TWO_DIGITS = WIDEST_TWO_DIGITS,
  GAP_BETWEEN_BUTTONS = 8, GAP_BEFORE_HISTORY = 16, -- the second before the button for the history
  -- Of the windows with a list. The two lines below the number are that of the zone and that with the facts.
  GAP_ABOVE_NUMBER = 8, GAP_ABOVE_LIST = 8,
  ZONE_TEXT = 12, LINE_PADDING = 4,
  MIN_LIST_WIDTH = 256, -- of what stands in a row, without its overhang
  ROOM_BESIDE_TITLE = 6, -- how much less room the frame leaves for the title than for what stands in a row
  GAP_BEFORE_SCROLL_BAR = GAP_BEFORE_SCROLL_BAR, ROOM_AFTER_ROW = ROOM_AFTER_ROW, INTO_MARGIN = INTO_MARGIN,
  LIST_TO_MIDDLE = ROOM_AFTER_ROW / 2, -- from the middle of the list to that of the window
  CONTENT_TO_MIDDLE = INTO_MARGIN / 2, -- the same from the middle of the content
}
ns.NO_VALUE = "--" -- what our windows show for an amount they do not have
ns.GRAY = { r = 0.7, g = 0.7, b = 0.7 } -- of borders and bars that say nothing about item quality

local COINS = { "gold", "silver", "copper" }

-- The light strip of the game's own lists behind the whole row: two ends and a middle that stretches. On an own frame,
-- so that it shows and fades as one.
function ns.createStripFrame(row)
  local strip = CreateFrame("Frame", nil, row)
  strip:SetAllPoints(row)
  strip:SetFrameLevel(row:GetFrameLevel() - 1)

  local left = strip:CreateTexture(nil, "BACKGROUND")
  left:SetAtlas("charactercreate-customize-dropdown-linemouseover-side")
  left:SetWidth(STRIP_END_WIDTH)
  left:SetPoint("TOPLEFT", strip, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, 0)
  local right = strip:CreateTexture(nil, "BACKGROUND")
  right:SetAtlas("charactercreate-customize-dropdown-linemouseover-side")
  right:SetTexCoord(1, 0, 0, 1) -- mirrored
  right:SetWidth(STRIP_END_WIDTH)
  right:SetPoint("TOPRIGHT", strip, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", 0, 0)
  local middle = strip:CreateTexture(nil, "BACKGROUND")
  middle:SetAtlas("charactercreate-customize-dropdown-linemouseover-middle")
  middle:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0)
  middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", 0, 0)
  return strip
end

-- Keeps the region invisible and returns the motion that lets it light up with this alpha and fade away.
function ns.createFade(region, alpha)
  region:SetAlpha(0)
  local motion = region:CreateAnimationGroup()
  local fade = motion:CreateAnimation("Alpha")
  fade:SetFromAlpha(alpha)
  fade:SetToAlpha(0)
  fade:SetDuration(FADE_SECONDS)
  fade:SetSmoothing("OUT")
  return motion
end

-- columns: the names of its columns from the left, the three coins if left out.
-- Returns the row with its parts in the fields icon, border, name and one for each column.
function ns.createRow(window, name, columns)
  local row = CreateFrame("Frame", nil, window.body or window.content)
  row.content, row.columns = window.content, columns or COINS -- for placeRow
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ICON_SIZE, ICON_SIZE)
  row.icon:SetPoint("LEFT", row, "LEFT", ROW_OVERHANG, 0)
  row.border = row:CreateTexture(nil, "OVERLAY")
  row.border:SetTexture("Interface\\Common\\WhiteIconFrame")
  row.border:SetAllPoints(row.icon)
  row.name = row:CreateFontString(nil, "ARTWORK", "GoblinHubXPFontNormal")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", GAP_BEFORE_NAME, 0)
  row.name:SetText(name)
  for _, column in ipairs(row.columns) do
    row[column] = row:CreateFontString(nil, "ARTWORK", "GoblinHubXPFontNumber")
  end
  return row
end

-- For each coin in a sum with letters of COIN_TEXT. Measured in a screenshot with three coins, and taken to grow with
-- the letters.
local COIN_SHIFT, COIN_GROWTH, COIN_TEXT = 2, 1.4, 15

-- The client draws a sum with coins further right than it tells, and wider.
-- text: as the client writes it, with "|T" for each coin, and none in colorblind mode. height: of its letters
-- Returns how much further right the middle of the sum is, and how much wider it is.
function ns.getCoinRoom(text, height)
  local _, count = text:gsub("|T", "")
  local factor = count * height / COIN_TEXT
  return COIN_SHIFT * factor, COIN_GROWTH * factor
end

-- So whatever shows such a sum is measured and hung with the next two functions. Without a coin, as in colorblind mode,
-- they do the same as measuring and SetPoint. height: of the letters of the sum

-- Returns how much room the widest of these sums needs as drawn, without writing any of them.
function ns.measureSums(fontString, height, texts)
  local width = 0
  for _, text in ipairs(texts) do -- each on its own, because the one with the widest text can have fewer coins
    local _, growth = ns.getCoinRoom(text, height)
    width = math.max(width, fontString:GetUnboundedStringWidthForText(text) + growth)
  end
  return math.ceil(width)
end

-- As SetPoint, but the player sees the sum there. point: "LEFT", "CENTER" or "RIGHT". Call this after every new text,
-- because the place depends on the number of coins.
function ns.hangSum(fontString, height, point, relativeTo, relativePoint, x, y)
  -- Whether the client answers nil for an empty text is not confirmed.
  local shift, growth = ns.getCoinRoom(fontString:GetText() or "", height)
  if point == "LEFT" then
    shift = shift - growth / 2
  elseif point == "RIGHT" then
    shift = shift + growth / 2
  end
  fontString:SetPoint(point, relativeTo, relativePoint, x - shift, y)
end

-- Hangs the text of a column at the right end of that column, as ns.placeRow has set it.
local function hangColumn(row, column)
  ns.hangSum(row[column], ns.scale(ROW_TEXT), "RIGHT", row, "RIGHT", -row.ends[column], 0)
end

-- copper: the amount of one kind of coin. GetMoneyString would write "0" for none.
function ns.coinText(copper)
  if copper == 0 then return "" end
  return GetMoneyString(copper, true)
end

-- Returns the text of the gold column, also for measuring it.
function ns.goldText(copper)
  return ns.coinText(copper - copper % COPPER_PER_GOLD)
end

-- Writes the amount into the coin columns, 0 as "0" with the copper coin. copper: nil for "--".
function ns.setAmount(row, copper)
  local gold, silver, rest = "", "", ns.NO_VALUE
  if copper then
    gold, silver = ns.goldText(copper), ns.coinText(copper % COPPER_PER_GOLD - copper % COPPER_PER_SILVER)
    rest = copper == 0 and GetMoneyString(0, true) or ns.coinText(copper % COPPER_PER_SILVER)
  end
  row.gold:SetText(gold)
  row.silver:SetText(silver)
  row.copper:SetText(rest)
  for _, column in ipairs(row.columns) do
    hangColumn(row, column)
  end
end

-- Returns the widths a window starts with when it is measured anew: name, content and each column of its rows.
-- All but content, silver and copper are 0 until the window adds its own texts. row: any of its rows.
function ns.measureColumns(row)
  local widest = {
    silver = GetMoneyString(WIDEST_TWO_DIGITS * COPPER_PER_SILVER), copper = GetMoneyString(WIDEST_TWO_DIGITS),
  }
  local widths = { name = 0, content = MIN_CONTENT_WIDTH }
  for _, column in ipairs(row.columns) do
    widths[column] = ns.measureSums(row[column], ns.scale(ROW_TEXT), { widest[column] })
  end
  return widths
end

-- row: any row with these columns.
function ns.getRowWidth(row, widths)
  local width = ICON_SIZE + GAP_BEFORE_NAME + widths.name + GAP_BEFORE_GOLD
  for index, column in ipairs(row.columns) do
    width = width + (index > 1 and GAP_BETWEEN_COINS or 0) + widths[column]
  end
  return width
end

-- top: from the upper edge of the content down to the row. The last column stays at the right end.
function ns.placeRow(row, widths, top, height)
  row:SetSize(widths.content + 2 * ROW_OVERHANG, height)
  row:SetPoint("TOP", row.content, "TOP", 0, -top)
  row.ends = {} -- how far each column ends from the right end of the row
  local right = ROW_OVERHANG
  for index = #row.columns, 1, -1 do
    local column = row.columns[index]
    row.ends[column] = right
    hangColumn(row, column)
    right = right + widths[column] + GAP_BETWEEN_COINS
  end
end

function ns.getRowHeight(minHeight)
  return math.max(minHeight, ns.scale(ROW_TEXT) + ROW_PADDING)
end

-- Returns how much room the widest of the texts needs in the font of fontString, without writing any of them.
function ns.measureWidest(fontString, texts)
  local width = 0
  for _, text in ipairs(texts) do
    width = math.max(width, math.ceil(fontString:GetUnboundedStringWidthForText(text)))
  end
  return width
end

-- The game's bag windows, in the order in which it lays them out. The keyring has one of them too.
-- Ask them IsVisible, not IsShown: replacement bag addons keep them below a hidden frame, where they still
-- count as shown.
ns.bagWindows = { ContainerFrameCombinedBags }
for index = 1, NUM_CONTAINER_FRAMES do
  table.insert(ns.bagWindows, _G["ContainerFrame" .. index])
end

