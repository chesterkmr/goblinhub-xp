-- This file is the same in all GoblinHub addons that have it.
--
-- What the sessions of a gold and of an XP tracker have alike: the time that one counts and how much of it was spent in
-- which zone, whether another dungeon ends it, an amount per hour, the history of the finished ones with the best of
-- them, and the reading of a message by the texts of the client.
-- Pure Lua: no WoW globals here. Time, zones and the client's texts are passed in, so all of it can be tested outside
-- the game.
--
-- A session is { activeSeconds, runningSince, startedAt, zone, zones, inZone, dungeon }, and what it counts besides,
-- which the file that starts one says. The game saves it, so it holds only plain values.
-- "now" is in seconds, may have fractions, and comes from a clock that only runs forward during one login.
-- It is unrelated to the clock of the last login, so a saved runningSince is never compared with it.
--   activeSeconds: counted up to runningSince, the moment the clock last started, which is nil while paused
--   startedAt, zone: when and where the session began, with Start or in another dungeon, in seconds since 1970 and in
--     the language of the game
--   zones: list of { name, kind, seconds }, the one entered first comes first: where the counted time was spent. A
--     zone is an open zone, a dungeon, a raid or a battleground. kind is "party", "raid" or "pvp", as the game calls
--     the last three, and missing for an open zone. Name and kind tell two zones apart. Time for which the game told no
--     name is in none of them. If a damaged file has lost the list, it and inZone stay missing until the next session,
--     because half a list would name the wrong zone.
--   inZone: the number of the present one in zones, missing for none
--   dungeon: { name, kind }, the dungeon or raid in which the session was last, missing for none. Another one ends the
--     session, see isSplitAt.
--
-- A history is a list of { startedAt, zone, character, seconds, zones }, and what was counted besides, the last started
-- first.
--   zones: one to three of { name, kind, seconds }, as above, but the longest comes first
--   zone: the name of the first of them. Both are missing if the game never told a name.
--     The entry of a session without zones has none either, and its zone is the one where the session began.

local _, ns = ...

local SECONDS_PER_HOUR = 3600
local MIN_SECONDS = 60 -- with less, one lucky drop would give an absurd amount per hour
local MAX_LISTED_ZONES, MIN_LISTED_SECONDS = 3, 60 -- which zones an entry keeps. The longest needs no minute.
local IS_DUNGEON = { party = true, raid = true } -- the kinds of a zone that can end a session. Not a battleground.
local MAX_TIME = 1e10 -- in seconds since 1970, the year 2286. From the year 3000 on there may be no date.

-- Returns the counted seconds with their fractions. Whoever shows them rounds down. While the clock stands still, or if
-- it went back, they stay exactly as they are: the sum below could be a hair less by its rounding, moveClock would take
-- that from the present zone, and one with less than 0 seconds counts as damaged.
function ns.getSeconds(session, now)
  local since = session.runningSince
  if not since or now <= since then return session.activeSeconds end
  return session.activeSeconds + now - since
end

-- Counts the time up to now, and gives it to the present zone too. Only this function may move the clock of a session,
-- or its zones would no longer add up to its length.
local function moveClock(session, now)
  if not session.runningSince then return end
  local seconds = ns.getSeconds(session, now)
  local zone = session.zones and session.zones[session.inZone]
  if zone then
    zone.seconds = zone.seconds + (seconds - session.activeSeconds)
  end
  session.activeSeconds, session.runningSince = seconds, now
end

function ns.pauseSession(session, now)
  moveClock(session, now)
  session.runningSince = nil
end

function ns.resumeSession(session, now)
  session.runningSince = session.runningSince or now
end

-- For logout and reload. runningSince stays set if the session was running, so that reopenSession can tell.
function ns.closeSession(session, now)
  moveClock(session, now)
end

-- What a damaged file has left. Only the damaged part counts as missing: it is taken out here, once after a login or a
-- reload, so that nothing below has to ask.

-- Returns whether it is a number that an amount or a length can be.
local function isAmount(value)
  return type(value) == "number" and value >= 0 and value < math.huge
end

local function isTime(value)
  return isAmount(value) and value < MAX_TIME
end

-- Returns whether every zone in the list is whole and none is missing in between.
local function areZones(zones)
  if type(zones) ~= "table" then return false end
  local count = 0
  for _ in pairs(zones) do
    count = count + 1
  end
  for place = 1, count do
    local zone = zones[place]
    if type(zone) ~= "table" or type(zone.name) ~= "string" or not isAmount(zone.seconds) then return false end
  end
  return true
end

-- saved: a session or an entry
local function dropDamagedZones(saved)
  if type(saved.zone) ~= "string" then
    saved.zone = nil
  end
  if not areZones(saved.zones) then
    saved.zones = nil
  end
end

-- For the saved session after a login, which pauses it, or a reload, after which a running one goes on.
function ns.reopenSession(session, now, isReload)
  if session.runningSince then
    session.runningSince = isReload and now or nil
  end
  if not isTime(session.startedAt) then
    session.startedAt = nil
  end
  dropDamagedZones(session)
  if not session.zones then
    session.inZone = nil
  end
  if type(session.dungeon) ~= "table" then
    session.dungeon = nil
  end
end

-- Returns the place of a zone in the list, nil if it is not in there.
local function findZone(zones, name, kind)
  for index, zone in ipairs(zones) do
    if zone.name == name and zone.kind == kind then return index end
  end
end

-- From now on the time belongs to this zone. name: nil for none, during a loading screen or if the game does not tell.
-- kind: nil for an open zone
function ns.enterZone(session, now, name, kind)
  if name and IS_DUNGEON[kind] then -- before the next line, because a session without zones has a last dungeon too
    session.dungeon = { name = name, kind = kind }
  end
  if not session.zones then return end
  moveClock(session, now)
  session.inZone = nil
  if not name then return end
  session.inZone = findZone(session.zones, name, kind)
  if not session.inZone then
    table.insert(session.zones, { name = name, kind = kind, seconds = 0 })
    session.inZone = #session.zones
  end
end

-- Returns whether the session ends in this zone, so that a new one can begin: in another dungeon or raid than its last
-- one, or in the first one. Changes nothing. name, kind: as for enterZone
function ns.isSplitAt(session, now, name, kind)
  if not name or not IS_DUNGEON[kind] then return false end
  if ns.getSeconds(session, now) < MIN_SECONDS then return false end -- it could not be saved
  local last = session.dungeon
  if last then return last.name ~= name or last.kind ~= kind end
  -- In no dungeon until now, or a damaged file has lost the last one. Then each dungeon among its zones counts as the
  -- last one. If the zones are lost too, nobody can tell whether it began in this one, and one run must not become two.
  return session.zones ~= nil and not findZone(session.zones, name, kind)
end

-- Returns the amount per hour with its fractions, or nil in the first minute.
function ns.getExactRate(amount, seconds)
  if seconds < MIN_SECONDS then return end
  return amount * SECONDS_PER_HOUR / seconds
end

-- For an entry. Counts the time up to now, then returns what the entry gets as zone and zones.
function ns.listZones(session, now)
  moveClock(session, now)
  if not session.zones then return session.zone end
  local sorted = {} -- the longest first. Of two with the same time, the one entered first.
  for _, zone in ipairs(session.zones) do
    local place = 1
    while sorted[place] and sorted[place].seconds >= zone.seconds do
      place = place + 1
    end
    table.insert(sorted, place, zone)
  end
  if not sorted[1] then return end

  local listed = {}
  for place, zone in ipairs(sorted) do
    if place == 1 or place <= MAX_LISTED_ZONES and zone.seconds >= MIN_LISTED_SECONDS then
      listed[place] = { name = zone.name, kind = zone.kind, seconds = zone.seconds }
    end
  end
  return sorted[1].name, listed
end

-- Returns whether an entry has all that a history cannot do without. amounts: as for reopenHistory
local function isUsableEntry(entry, amounts)
  if type(entry) ~= "table" or not isTime(entry.startedAt) or type(entry.character) ~= "string" then return false end
  if not isAmount(entry.seconds) or entry.seconds < MIN_SECONDS then return false end -- no amount per hour
  for _, name in ipairs(amounts) do
    if not isAmount(entry[name]) then return false end
  end
  return true
end

-- For the saved history after a login or a reload. Leaves only the usable entries in it, in their order, and returns
-- it, or an empty one in place of what is no table. amounts: the names of the fields with what was counted
function ns.reopenHistory(saved, amounts)
  if type(saved) ~= "table" then return {} end
  local places = {} -- not ipairs, because a damaged list may have holes
  for place in pairs(saved) do
    if type(place) == "number" then
      table.insert(places, place)
    end
  end
  table.sort(places)

  local usable = {}
  for _, place in ipairs(places) do
    local entry = saved[place]
    saved[place] = nil
    if isUsableEntry(entry, amounts) then
      dropDamagedZones(entry)
      if entry.zones and not entry.zones[1] then -- only a session may have an empty list
        entry.zones = nil
      end
      table.insert(usable, entry)
    end
  end
  for place, entry in ipairs(usable) do
    saved[place] = entry
  end
  return saved
end

-- Of two that were started at the same time, the one added last comes first.
function ns.addEntry(history, entry)
  local place = 1
  while history[place] and history[place].startedAt > entry.startedAt do
    place = place + 1
  end
  table.insert(history, place, entry)
end

-- Removes this very table, never another one with the same values.
function ns.removeEntry(history, entry)
  for place, saved in ipairs(history) do
    if saved == entry then
      table.remove(history, place)
      return
    end
  end
end

-- Removes these very tables and no others, and leaves the rest in its order. The history stays the same table.
-- entries: a list, which is not changed and must not be the history itself
-- Returns a list of those that were still in the history.
-- It goes over the history once. With table.remove for each entry the game would halt at some thousand of them.
function ns.removeEntries(history, entries)
  local isLeaving, removed, kept = {}, {}, 0
  for _, entry in ipairs(entries) do
    isLeaving[entry] = true
  end
  local count = #history
  for place = 1, count do
    local entry = history[place]
    if isLeaving[entry] then
      table.insert(removed, entry)
    else
      kept = kept + 1
      history[kept] = entry
    end
  end
  for place = kept + 1, count do
    history[place] = nil
  end
  return removed
end

-- Returns the entry with the highest rate, among equals the first, and that rate. Nil without one.
-- getRate(entry) returns nil for an entry that is left out.
function ns.findBest(history, getRate)
  local best, bestRate
  for _, entry in ipairs(history) do
    local rate = getRate(entry)
    if rate and (not best or rate > bestRate) then
      best, bestRate = entry, rate
    end
  end
  return best, bestRate
end

-- Grammar codes in the client's texts, by the character after the "|", and how to split what follows it into
-- the words and the rest: "|4one:few:many;" and "|1a;b;". The game puts one of the words in place of the code.
local GRAMMAR_CODES = { ["1"] = "^(.-;.-;)(.*)$", ["4"] = "^(.-;)(.*)$" }

-- Returns every form a text can have in a message: each grammar code as it is, and each of its words instead.
local function getForms(text)
  local before, code, after = text:match("^(.-)|([14])(.*)$")
  if not before then return { text } end
  local words, rest = after:match(GRAMMAR_CODES[code])
  local forms = {}
  for _, ending in ipairs(getForms(rest)) do
    table.insert(forms, before .. "|" .. code .. words .. ending)
    for word in words:gmatch("([^:;]*)[:;]") do
      table.insert(forms, before .. word .. ending)
    end
  end
  return forms
end

-- Returns the Lua patterns for all forms of the named texts, in the order of the names. %s and %d become captures.
-- Some languages number them, as in %1$s. The number is dropped, so use only texts whose codes stand in the order in
-- which the caller wants the captures.
function ns.toPatterns(texts, ...)
  local patterns = {}
  for _, name in ipairs({ ... }) do
    for _, form in ipairs(getForms(texts[name])) do
      -- The second step escapes all punctuation, which turns "%s" into "%%s".
      local pattern = form:gsub("%%%d%$", "%%"):gsub("%p", "%%%0"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
      table.insert(patterns, pattern)
    end
  end
  return patterns
end

-- Returns the captures of the first pattern that covers the whole message.
function ns.matchWhole(message, patterns)
  for _, pattern in ipairs(patterns) do
    local first, second = message:match("^" .. pattern .. "$")
    if first then return first, second end
  end
end
