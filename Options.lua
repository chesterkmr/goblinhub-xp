-- The page of the addon in the game's options: the Text Size with its preview, Window positions, the switch for the
-- button at the minimap, and what the questions of Reset Position and of Defaults say. How a page is made, and what
-- every row looks like, is in OptionsPage.lua. What the settings do is in Core.lua, Windows.lua and MinimapButton.lua.

local _, ns = ...

local SAMPLE_PADDING = 14 -- in UI units
local SAMPLE_AMOUNT = 6150

-- The row "Kills" of the tracker, made as in XP.lua. It has our fonts, so its letters follow the Text Size by
-- themselves.
local function addSample(page)
  local box = ns.addPreview(page)
  local row = ns.createRow({ content = box }, QUICKBUTTON_NAME_KILLS, { "amount" })
  local inset = SAMPLE_PADDING - ns.sizes.ROW_OVERHANG
  row:SetPoint("TOPLEFT", box, "TOPLEFT", inset, 0)
  row:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -inset, 0)
  row.icon:SetTexture("Interface\\Icons\\INV_Misc_Bone_Skull_02")
  row.border:SetVertexColor(ns.GRAY.r, ns.GRAY.g, ns.GRAY.b)
  row.amount:SetPoint("RIGHT", row, "RIGHT", -ns.sizes.ROW_OVERHANG, 0)
  table.insert(page.drawers, function() row.amount:SetText(BreakUpLargeNumbers(SAMPLE_AMOUNT)) end)
end

local page = ns.createPage(ns.addon.title, "GOBLINHUBXP_DEFAULTS",
  "Window positions, the place of the minimap button, the session and the history are kept.",
  function()
    GoblinHubXPDB.textSize = nil
    ns.applyTextSize()
    ns.switchMinimapButton(true) -- its place stays
  end)

ns.addTextSize(page, "the XP tracker and its history", addSample)
ns.addPlaces(page, ns.hasMovedWindow, ns.resetPlaces,
  "Moves this character's windows back to their default positions.",
  "The XP tracker and its history go back to their default positions.")
ns.addSwitch(page, "Minimap button",
  "Puts a button for the XP tracker on the edge of your minimap. You can drag it along the edge.\n\n"
    .. "If this is off, you still find the tracker in the game's addon list at the minimap.",
  ns.isMinimapButtonOn, ns.switchMinimapButton)

page:HookScript("OnShow", ns.drawOptions)

ns.registerPages()
