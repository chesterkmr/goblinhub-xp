-- Counts what an XP session brought in: its XP by source, its XP per hour and the time to the next level. Also decides
-- what the history keeps of it, which of its sessions are compared at the present level and which one is the best, and
-- reads the messages in which the game reports kills. Time and zones are counted in Sessions.lua.
-- Pure Lua: no WoW globals here. Time, zones, the readings of the XP bar and the client's texts are passed in, so all
-- of it can be tested outside the game.
--
-- A session is one of Sessions.lua with { kills, quests, other, inLevel, level, xp, xpMax, unnamed, unnamedSince,
-- named, startLevel }.
--   kills, quests, other: the XP of the session by source. Together they are its Total.
--   inLevel: how much of xp was counted by this session, also what still waits in unnamed
--   level: the one at which the session last counted. It stands still during a pause.
--   xp, xpMax: the last reading of the game's XP bar, also during a pause. At the highest level they stay those of the
--     level before, and inLevel no longer fits them.
--   unnamed: XP that was gained but is in no row yet, because a message may still name its source.
--     unnamedSince is when the oldest of it came, and means nothing while unnamed is 0.
--   named: list of { row, amount, since }, the last named last: XP that messages have named and the bar has not
--     brought yet. row is "kills" or "quests".
--   startLevel: the level at which the session began
--
-- An entry of the XP history is one of Sessions.lua with { kills, quests, other, startLevel, level }. startLevel is
-- missing if it is not known.

local _, ns = ...

local MINUTES_PER_HOUR = 60
local MAX_UNNAMED_SECONDS = 1 -- how long XP waits for a message that names its source
local MAX_NAMED_SECONDS = 5 -- how long a message waits for its XP. The longest wait recorded is 0.42 seconds.
local NEAR_LEVELS = 2 -- how far below the present level XP per hour is still compared, because it grows with the level
local MIN_COMPARED_SECONDS = 600 -- with less, one large quest would often be the best session

-- zone, kind: where the session begins, as enterZone takes them.
function ns.startXPSession(now, level, xp, xpMax, startedAt, zone, kind)
  local session = {
    activeSeconds = 0, runningSince = now, kills = 0, quests = 0, other = 0, inLevel = 0,
    level = level, xp = xp, xpMax = xpMax, unnamed = 0, named = {},
    startedAt = startedAt, zone = zone, startLevel = level, zones = {},
  }
  ns.enterZone(session, now, zone, kind)
  return session
end

-- Moves unnamed XP to the rows of the named amounts, the last named first: an older one that is still there is more
-- likely one whose XP never comes. One amount can be paid in several steps, and one step can pay several.
local function payNamed(session)
  local named = session.named
  while session.unnamed > 0 and #named > 0 do
    local last = named[#named]
    local paid = math.min(session.unnamed, last.amount)
    session[last.row] = session[last.row] + paid
    session.unnamed = session.unnamed - paid
    last.amount = last.amount - paid
    if last.amount == 0 then table.remove(named) end
  end
end

local function countXP(session, now, amount)
  session.inLevel = session.inLevel + amount
  if session.unnamed == 0 then session.unnamedSince = now end
  session.unnamed = session.unnamed + amount
  payNamed(session)
end

-- Gives XP that has waited long enough for its name to other, and drops named amounts whose XP did not come.
-- Without now it does so with all of them, for a pause or a logout.
function ns.settleXP(session, now)
  if session.unnamed > 0 and (not now or now - session.unnamedSince >= MAX_UNNAMED_SECONDS) then
    session.other = session.other + session.unnamed
    session.unnamed = 0
  end
  local named = session.named
  while named[1] and (not now or now - named[1].since >= MAX_NAMED_SECONDS) do
    table.remove(named, 1)
  end
end

-- For a message that names the source of XP. row: "kills" or "quests"
function ns.nameXP(session, now, row, amount)
  ns.settleXP(session, now)
  table.insert(session.named, { row = row, amount = amount, since = now })
  payNamed(session)
end

-- Takes a new reading of the game's XP bar. A running session counts what it has more than the last one.
-- The maximum shows a new level, not the number of the level, because the three can arrive one after the other. What
-- can only be half of a new level counts nothing, and the last reading stays: another maximum with the same XP, or
-- less XP with the same maximum. A paused session takes over the XP and the maximum, but not the level.
-- isHighest: whether the character is at the highest level. xp and xpMax are not looked at then.
function ns.readXP(session, now, level, xp, xpMax, isHighest)
  ns.settleXP(session, now)
  local isRunning = session.runningSince ~= nil

  if isHighest then
    if isRunning then
      -- More than the rest of the last level does not fit in.
      if level > session.level then countXP(session, now, session.xpMax - session.xp) end
      ns.settleXP(session)
      ns.pauseSession(session, now)
      session.level = level
    end
    return
  end

  if xpMax == 0 then return end
  local isNewLevel = xpMax ~= session.xpMax
  if isRunning and isNewLevel then
    if xp == session.xp then return end
    countXP(session, now, session.xpMax - session.xp + xp)
    session.inLevel = xp
  elseif isRunning then
    if xp < session.xp then return end
    countXP(session, now, xp - session.xp)
  elseif isNewLevel then
    session.inLevel = 0
  end
  session.xp, session.xpMax = xp, xpMax
  if isRunning then
    session.level = level
  end
end

-- Returns XP per hour rounded down to three digits followed by zeros, and the exact number. Nil in the first minute.
function ns.getXPRate(xp, seconds)
  local exact = ns.getExactRate(xp, seconds)
  if not exact then return end
  local perHour, unit = math.floor(exact), 1
  while perHour >= 1000 * unit do unit = unit * 10 end
  return perHour - perHour % unit, exact
end

-- amounts: an XP session, or an entry of the XP history.
local function getTotalXP(amounts)
  return amounts.kills + amounts.quests + amounts.other
end

-- Returns the same two as getXPRate.
function ns.getXPPerHour(session, now)
  return ns.getXPRate(getTotalXP(session), ns.getSeconds(session, now))
end

-- Returns the full minutes to the next level, or nil while XP per hour is unknown or shown as 0.
-- perHour: the exact number from getXPPerHour
function ns.getMinutesToLevel(session, perHour)
  if not perHour or perHour < 1 then return end
  return math.floor((session.xpMax - session.xp) * MINUTES_PER_HOUR / perHour)
end

-- Returns why the session cannot be saved, nil if it can: "tooShort" with less than a minute, else "nothing" without
-- XP and "tooLittle" with less than 1 XP per hour. XP that still waits for its name does not count here. Changes
-- nothing.
function ns.whyXPNotSaved(session, now)
  local perHour = ns.getXPPerHour(session, now)
  if not perHour then return "tooShort" end
  if perHour == 0 then return getTotalXP(session) == 0 and "nothing" or "tooLittle" end
end

-- Returns the session as an entry of the history, or nil and the reason from whyXPNotSaved. XP that still waits for its
-- name goes to other first, in the session too.
-- finishedAt, also in seconds since 1970, stands in for a startedAt that a damaged file has lost.
function ns.toXPEntry(session, now, finishedAt, character)
  ns.settleXP(session)
  local reason = ns.whyXPNotSaved(session, now)
  if reason then return nil, reason end
  local zone, zones = ns.listZones(session, now)
  return {
    startedAt = session.startedAt or finishedAt,
    zone = zone, zones = zones,
    character = character,
    seconds = session.activeSeconds, -- up to now, because of listZones
    kills = session.kills, quests = session.quests, other = session.other,
    startLevel = session.startLevel, level = session.level,
  }
end

-- Returns the lowest level that is compared at this one.
function ns.getLowestNear(level)
  return math.max(level - NEAR_LEVELS, 1)
end

-- Returns whether the last level of an entry of the XP history is near the present one, and whether the entry is long
-- enough. It is compared if it is both.
function ns.compareXP(entry, level)
  return entry.level <= level and entry.level >= ns.getLowestNear(level), entry.seconds >= MIN_COMPARED_SECONDS
end

-- Returns the compared entry with the most XP per hour, among equals the first, and that number, rounded. Nil if none
-- is compared. level: the present one
function ns.getBestXP(history, level)
  return ns.findBest(history, function(entry)
    local isNear, isLong = ns.compareXP(entry, level)
    if isNear and isLong then
      return ns.getXPRate(getTotalXP(entry), entry.seconds)
    end
  end)
end

-- texts holds the client's own texts under their names. Returns a function that returns the XP of a message about a
-- dead creature, or nil for any other message. The game's lines without a name are left out: it uses them for quests
-- and other gains alike.
function ns.createKillReader(texts)
  local names = {}
  for _, bonus in ipairs({ "FIRSTPERSON", "EXHAUSTION1", "EXHAUSTION2", "EXHAUSTION4", "EXHAUSTION5" }) do
    for _, group in ipairs({ "", "_GROUP", "_RAID" }) do
      table.insert(names, "COMBATLOG_XPGAIN_" .. bonus .. group)
    end
  end
  local kills = ns.toPatterns(texts, unpack(names))

  return function(message)
    -- Whether the client separates thousands here is not known, so "1,234" and "1.234" are read as well.
    local _, xp = ns.matchWhole(message:gsub("(%d)[.,](%d)", "%1%2"), kills)
    return tonumber(xp)
  end
end
