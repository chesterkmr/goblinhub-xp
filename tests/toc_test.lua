-- This file is the same in all GoblinHub addons that have it.
--
-- Run from the repo root: luajit tests/toc_test.lua
-- Looks at the TOC of the addon and at everything that the game, or another addon, finds by a name. Fails if
-- * a file in the TOC is missing, or is a .lua file that does not compile, or a .lua or .xml file of the addon is not
--   in the TOC (the game would silently never load it). Bindings.xml alone must not be in it, because the game loads
--   it by its name.
-- * "## Group" in the TOC is not the name of the addon: it would stand below another addon in the game's list.
-- * a global of ours does not begin with the name of the addon: another addon could have the same one. They are in
--   .luacheckrc, or luacheck complains, in the TOC and in the XML files. The names of frames and of questions are
--   looked at by tests/own_frames.lua whenever a test makes one.
-- * a key has no function that it calls, or no texts.
-- * a picture is missing in images/, or nobody names it.
-- * more runs in every frame than we know of.
-- * the zip would have tools/, or lack images/ or a file that the game loads.

local standIns = dofile("tests/own_frames.lua")

local failures = {}
local function fail(...) table.insert(failures, table.concat({ ... })) end

-- Returns the names of the files that fit, none if there are none. Windows would take another shell by itself.
local function list(patterns)
  local names, pipe = {}, assert(io.popen('sh -c "ls ' .. patterns .. ' 2>/dev/null"'))
  for name in pipe:lines() do table.insert(names, name) end
  pipe:close()
  return names
end
local function read(fileName)
  local file = assert(io.open(fileName))
  local text = file:read("*a"):gsub("\r", "")
  file:close()
  return text
end

local TOC = list("*.toc")
assert(#TOC == 1, "there should be one TOC, not " .. #TOC)
TOC = TOC[1]
local NAME = TOC:match("^(.*)%.toc$")

-- The files. A folder has a backslash behind it in the TOC, as in those of the game.
local listedFiles, code = {}, {} -- the second: [file name] = its text, of all Lua files
local group
for line in io.lines(TOC) do
  group = group or line:match("^## Group: (.-)%s*$")
  local fileName = line:match("^%s*([^#%s].-)%s*$")
  if fileName then
    fileName = fileName:gsub("\\", "/")
    listedFiles[fileName] = true
    local isLua = fileName:find("%.lua$")
    local file, loadError = (isLua and loadfile or io.open)(fileName)
    if not file then
      fail(loadError)
    elseif isLua then
      code[fileName] = read(fileName)
    else
      file:close()
    end
  end
end
if group ~= NAME then fail(TOC, ': "## Group" is ', tostring(group), " and not ", NAME) end

local BINDINGS = "Bindings.xml"
local hasBindings = false
local xmlFiles = {}
for _, fileName in ipairs(list("*.lua *.xml Shared/*.lua Shared/*.xml")) do
  if fileName:find("%.xml$") then table.insert(xmlFiles, fileName) end
  if fileName == BINDINGS then
    hasBindings = true
  elseif not listedFiles[fileName] then
    fail(fileName, ": not listed in ", TOC)
  end
end
if listedFiles[BINDINGS] then fail(BINDINGS, ": listed in ", TOC, ", but the game loads it by itself") end

-- The globals

local OUR_NAMES = { NAME, NAME:upper(), "SLASH_" .. NAME:upper(), "BINDING_HEADER_" .. NAME:upper(),
  "BINDING_NAME_" .. NAME:upper() }
local function expectOurs(name, place)
  for _, start in ipairs(OUR_NAMES) do
    if name:sub(1, #start) == start then return end
  end
  fail(place, ": ", name, " does not begin with the name of the addon")
end

local IS_OF_GAME = { SlashCmdList = true, StaticPopupDialogs = true } -- every addon adds its own to these two
local config = {}
setfenv(assert(loadfile(".luacheckrc")), config)()
for _, name in ipairs(config.globals) do
  if not IS_OF_GAME[name] then expectOurs(name, ".luacheckrc") end
end
local toc = standIns.readToc()
for _, saved in ipairs({ toc.account, toc.character }) do
  for name in pairs(saved) do expectOurs(name, TOC) end
end
for _, name in pairs(toc.entry) do expectOurs(name, TOC) end
for _, fileName in ipairs(xmlFiles) do
  for name in read(fileName):gsub("<!%-%-.-%-%->", ""):gmatch('%sname="(.-)"') do expectOurs(name, fileName) end
end

-- What a key runs, such as "ToggleRadar()" with the name of the addon in front: a Lua file has to make that global
-- function, and the two texts beside the key.
local allCode = {}
for _, text in pairs(code) do table.insert(allCode, "\n" .. text) end
allCode = table.concat(allCode)
local function expectGlobal(name)
  if not allCode:find("\n" .. name .. " = ", 1, true) and not allCode:find("\nfunction " .. name .. "(", 1, true) then
    fail(BINDINGS, ": no Lua file makes ", name)
  end
end
local bindings = standIns.readBindings()
if not bindings[1] and (hasBindings or allCode:find("\nBINDING_", 1, true)) then
  fail(BINDINGS, ": missing, or without a key")
end
for _, binding in ipairs(bindings) do
  local called = binding.code:match("^([%w_]+)%(%)$")
  if called then
    expectGlobal(called)
  else
    fail(BINDINGS, ": runs something else than one function: ", binding.code)
  end
  expectGlobal(binding.category)
  expectGlobal("BINDING_NAME_" .. binding.name)
end

-- The file names of the pictures that are needed, each with the file that names it: a Lua file, with a path such as
-- "...\\images\\Beam", or the script that draws them, which counts for those that no Lua file names yet.
local neededImages = {}
local drawing = list("tools/draw_beams.lua")[1]
for name in pairs(drawing and dofile(drawing) or {}) do neededImages[name .. ".tga"] = drawing end
for fileName, text in pairs(code) do
  for name in text:gmatch("images\\+([%w_]+)") do neededImages[name .. ".tga"] = fileName end
end
local images = {}
for _, imageName in ipairs(list("images")) do
  images[imageName] = true
  if not neededImages[imageName] then fail("images/", imageName, ": no file names it") end
end
for imageName, fileName in pairs(neededImages) do
  if not images[imageName] then fail("images/", imageName, ": missing, but named in ", fileName) end
end

-- What runs in every frame. There are three in all our addons: for the radar, for the arrow to the beam, and for
-- dragging the button at the minimap. Each runs only while its own thing is there. A fourth one has to be worth it,
-- because it costs time in every frame of the game.
local MAY_UPDATE = { ["Radar.lua"] = 1, ["Arrow.lua"] = 1, ["Shared/MinimapButton.lua"] = 1 }
for fileName, text in pairs(code) do
  local _, count = text:gsub('Script%("OnUpdate"', "")
  local expected = MAY_UPDATE[fileName] or 0
  if count ~= expected then fail(fileName, ": has ", count, " scripts for every frame, not ", expected) end
end

-- The zip
local isToolsLeftOut = false
for line in io.lines(".pkgmeta") do
  local entry = line:match("^%s*%-%s*(%S+)")
  if entry == "tools" then
    isToolsLeftOut = true
  elseif entry and entry:find("^images") then
    fail(".pkgmeta: leaves out images, so the zip would have no pictures")
  elseif entry and (listedFiles[entry] or entry == BINDINGS or entry:find("^Shared") or entry:find("%*")) then
    fail(".pkgmeta: leaves out ", entry, ", which the game loads")
  end
end
if not isToolsLeftOut then fail(".pkgmeta: does not leave out tools") end

if #failures > 0 then
  table.sort(failures)
  io.stderr:write(table.concat(failures, "\n"), "\n")
  os.exit(1)
end

print("toc_test: ok")
