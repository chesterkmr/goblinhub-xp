-- Run from the repo root: luajit tests/xp_session_test.lua
-- Loads XPSession.lua with Sessions.lua, the way the game does, and checks the counting and splitting of XP, XP per
-- hour and the time to the next level, what the XP history keeps of a session and which ones it compares, and the
-- reading of kill messages.

local standIns = dofile("tests/own_frames.lua")
standIns.add("session_frames", "xp_frames")

local ns = {}
for _, file in ipairs({ "Shared/Sessions.lua", "XPSession.lua" }) do assert(loadfile(file))("GoblinHubXP", ns) end

local MINUTE, HOUR = 60, 3600
local START = 1000000 -- any time
local STARTED_AT, FINISHED_AT = 1700000000, 1700090000 -- any two times, in seconds since 1970

local function expectEqual(name, actual, expected)
  assert(actual == expected, ("%s: expected %s, got %s"):format(name, tostring(expected), tostring(actual)))
end

-- Starts an XP session. Every step takes the seconds since Start first, except settle without a time, and is followed
-- by the checks that hold at any moment.
local function startXP(name, ...)
  local session = ns.startXPSession(START, ...)
  local case, before = { session = session }, { 0, 0, 0, 0 }

  local function check()
    -- With an hour on the clock, the exact XP per hour is what XPSession.lua takes for Total.
    local _, total = ns.getXPPerHour({
      activeSeconds = HOUR, kills = session.kills, quests = session.quests, other = session.other,
    })
    local amounts = { session.kills, session.quests, session.other, total }
    expectEqual(name .. ", Kills + Quests + Other", amounts[1] + amounts[2] + amounts[3], total)
    for place, amount in ipairs(amounts) do
      assert(amount >= before[place], name .. ": an amount is lower than before")
    end
    before = amounts
  end

  function case.read(seconds, ...)
    ns.readXP(session, START + seconds, ...)
    check()
  end
  function case.name(seconds, row, amount)
    ns.nameXP(session, START + seconds, row, amount)
    check()
  end
  function case.settle(seconds)
    ns.settleXP(session, seconds and START + seconds)
    check()
  end
  function case.pause(seconds)
    ns.settleXP(session)
    ns.pauseSession(session, START + seconds)
    check()
  end
  function case.expect(step, kills, quests, other)
    expectEqual(("%s, %s, kills"):format(name, step), session.kills, kills)
    expectEqual(("%s, %s, quests"):format(name, step), session.quests, quests)
    expectEqual(("%s, %s, other"):format(name, step), session.other, other)
  end
  return case
end

-- Counting

do
  local case = startXP("compared with the game's own bar", 5, 201, 400)
  case.expect("at Start", 0, 0, 0)
  case.read(10, 5, 251, 400)
  case.read(20, 5, 251, 400)
  case.read(30, 5, 353, 400)
  case.settle(31)
  case.expect("two gains and two equal readings", 0, 0, 152)
end

do -- as recorded in the client
  local case = startXP("new level as recorded", 5, 353, 400)
  case.name(0, "kills", 50)
  case.read(0, 5, 353, 400)
  case.expect("all values still old", 0, 0, 0)
  case.read(0.33, 6, 3, 900)
  case.expect("all values new", 50, 0, 0)
  expectEqual("new level as recorded, counted in this level", case.session.inLevel, 3)
  expectEqual("new level as recorded, level", case.session.level, 6)
  case.read(0.33, 6, 3, 900)
  case.read(0.33, 6, 3, 900)
  case.expect("read again", 50, 0, 0)
end

for _, order in ipairs({
  { "level", "xp", "xpMax" }, { "level", "xpMax", "xp" }, { "xp", "level", "xpMax" },
  { "xp", "xpMax", "level" }, { "xpMax", "level", "xp" }, { "xpMax", "xp", "level" },
}) do
  local name = "new level, " .. table.concat(order, " before ")
  local case = startXP(name, 5, 353, 400)
  local old, new = { level = 5, xp = 353, xpMax = 400 }, { level = 6, xp = 3, xpMax = 900 }
  case.name(0, "kills", 50)
  for place, value in ipairs(order) do
    old[value] = new[value]
    case.read(place / 10, old.level, old.xp, old.xpMax)
    assert(case.session.kills == 0 or case.session.kills == 50, name .. ": only a part is counted")
    expectEqual(name .. ", XP without a name", case.session.unnamed, 0)
  end
  case.expect("all have arrived", 50, 0, 0)
  expectEqual(name .. ", counted in this level", case.session.inLevel, 3)
  case.read(10, 6, 13, 900)
  case.settle()
  case.expect("the next gain", 50, 0, 10)
end

do
  local case = startXP("several levels in one session", 5, 353, 400)
  case.read(10, 6, 3, 900) -- 50
  case.read(20, 6, 880, 900) -- 877
  case.read(30, 7, 30, 1400) -- 50
  case.read(40, 8, 10, 2000) -- 1380
  case.read(50, 8, 110, 2000) -- 100
  case.settle()
  case.expect("the end", 0, 0, 2457)
end

do
  local case = startXP("new XP that equals the old", 5, 353, 400)
  case.read(1, 6, 353, 900)
  case.settle()
  case.expect("cannot be told from XP that is on its way", 0, 0, 0)
  case.read(10, 6, 360, 900)
  case.settle()
  case.expect("counts with the next gain", 0, 0, 407)
end

do
  local case = startXP("XP 0", 5, 353, 400)
  case.read(1, 5, 0, 400)
  case.read(2, 5, 0, 0)
  case.read(3, 5, 360, 400)
  case.settle()
  case.expect("afterwards", 0, 0, 7)
  case.pause(4)
  case.read(5, 5, 0, 0)
  expectEqual("maximum 0 while paused", case.session.xpMax, 400)
end

do
  local case = startXP("XP during a pause", 5, 100, 1000)
  case.read(9, 5, 600, 1000)
  case.pause(10 * MINUTE)
  case.expect("at the pause", 0, 0, 500)
  case.read(11 * MINUTE, 6, 50, 2000)
  case.read(12 * MINUTE, 6, 90, 2000)
  ns.resumeSession(case.session, START + 20 * MINUTE)
  case.settle()
  case.expect("after Resume", 0, 0, 500)
  expectEqual("XP during a pause, seconds", ns.getSeconds(case.session, START + 20 * MINUTE), 10 * MINUTE)
  case.read(21 * MINUTE, 6, 100, 2000)
  case.settle()
  case.expect("the next gain", 0, 0, 510)
end

-- Kills, quests and other

do
  local case = startXP("a kill", 5, 201, 400)
  case.name(0, "kills", 50)
  case.read(0.42, 5, 251, 400)
  case.expect("at once", 50, 0, 0)
end

do
  local case = startXP("a kill with a rested bonus in two steps", 5, 201, 400)
  case.name(0, "kills", 98)
  case.read(0.25, 5, 250, 400)
  case.expect("the first step", 49, 0, 0)
  case.read(0.5, 5, 299, 400)
  case.settle()
  case.expect("the second step", 98, 0, 0)
end

do
  local case = startXP("the bar moves before the message", 5, 201, 400)
  case.read(0, 5, 251, 400)
  case.settle(0.25)
  case.expect("before the message", 0, 0, 0)
  case.name(0.5, "kills", 50)
  case.settle()
  case.expect("with the message", 50, 0, 0)
end

do
  local case = startXP("the message comes between the steps of a bonus", 5, 201, 400)
  case.read(0, 5, 250, 400)
  case.name(0.25, "kills", 98)
  case.expect("with the message", 49, 0, 0)
  case.read(0.5, 5, 299, 400)
  case.settle()
  case.expect("the second step", 98, 0, 0)
end

do
  local case = startXP("a kill and a quest at once", 5, 100, 400)
  case.name(0, "kills", 50)
  case.name(0.25, "quests", 170)
  case.read(0.5, 5, 320, 400)
  case.settle()
  case.expect("one step", 50, 170, 0)
end

do
  local case = startXP("a discovery", 5, 201, 400)
  case.read(0, 5, 261, 400)
  case.settle(0.75)
  case.expect("may still be named", 0, 0, 0)
  case.settle(1)
  case.expect("after a second", 0, 0, 60)
end

do
  local case = startXP("a quest reported too late", 5, 100, 400)
  case.read(0, 5, 270, 400)
  case.settle(1)
  case.name(MINUTE, "quests", 170)
  case.expect("reported", 0, 0, 170)
  case.read(MINUTE + 5, 5, 330, 400)
  case.settle()
  case.expect("a discovery five seconds later", 0, 0, 230)
end

do
  local case = startXP("a message without XP", 5, 201, 400)
  case.name(0, "kills", 50)
  case.read(10, 5, 261, 400)
  case.settle(11)
  case.expect("a discovery ten seconds later", 0, 0, 60)
end

do
  local case = startXP("XP just before its message is dropped", 5, 201, 400)
  case.name(0, "kills", 50)
  case.read(4.9, 5, 251, 400)
  case.expect("still in its row", 50, 0, 0)
end

do
  local case = startXP("a message without XP, then a quest", 5, 100, 400)
  case.name(0, "kills", 50)
  case.name(2, "quests", 170)
  case.read(2.25, 5, 270, 400)
  case.expect("the last named first", 0, 170, 0)
end

do
  local case = startXP("a message long after XP that is still waiting", 5, 201, 400)
  case.read(0, 5, 261, 400)
  case.name(MINUTE, "kills", 50)
  case.expect("takes nothing from it", 0, 0, 60)
end

do
  local case = startXP("unnamed gains every 0.4 seconds", 5, 100, 400)
  case.read(0, 5, 110, 400)
  case.read(0.4, 5, 120, 400)
  case.read(0.8, 5, 130, 400)
  case.expect("before a second is over", 0, 0, 0)
  case.read(1.2, 5, 140, 400)
  case.expect("the first ones after a second", 0, 0, 30)
  case.settle(2)
  case.expect("the next one waits for its own second", 0, 0, 30)
  case.settle(2.25)
  case.expect("the next one after its second", 0, 0, 40)
end

do
  local case = startXP("settling without a time", 5, 201, 400)
  case.read(0, 5, 261, 400)
  case.settle()
  case.expect("XP that waits", 0, 0, 60)
  case.name(0, "kills", 50)
  case.settle()
  case.read(0.25, 5, 311, 400)
  case.settle()
  case.expect("the message is forgotten", 0, 0, 110)
end

-- What was counted in the present level

do
  local case = startXP("counted in this level", 5, 200, 1000)
  expectEqual("counted in this level, at Start", case.session.inLevel, 0)
  case.read(10, 5, 500, 1000)
  expectEqual("counted in this level, part of this session", case.session.inLevel, 300)
  case.pause(20)
  case.read(30, 5, 600, 1000)
  expectEqual("counted in this level, earned while paused", case.session.inLevel, 300)
  expectEqual("counted in this level, the reading while paused", case.session.xp, 600)
  ns.resumeSession(case.session, START + 40)
  case.read(50, 6, 80, 2000)
  expectEqual("counted in this level, new level", case.session.inLevel, 80)
  case.pause(60)
  case.read(70, 7, 90, 3000)
  expectEqual("counted in this level, new level while paused", case.session.inLevel, 0)
end

-- The highest level

for _, reading in ipairs({ { 0, 0 }, { 200, 5000 } }) do
  local xp, xpMax = unpack(reading)
  local case = startXP("highest level reached, maximum " .. xpMax, 59, 700, 1000)
  case.name(MINUTE, "quests", 500)
  case.read(MINUTE, 60, xp, xpMax, true)
  case.expect("the quest", 0, 300, 0)
  expectEqual("highest level reached, the clock", case.session.runningSince, nil)
  expectEqual("highest level reached, level", case.session.level, 60)
  case.read(2 * MINUTE, 60, xp, xpMax, true)
  case.expect("read again", 0, 300, 0)
  expectEqual("highest level reached, seconds", ns.getSeconds(case.session, START + 2 * MINUTE), MINUTE)
end

do
  local case = startXP("highest level reached without a message", 59, 700, 1000)
  case.read(MINUTE, 60, 0, 0, true)
  case.expect("does not wait", 0, 0, 300)
end

do
  local case = startXP("running at the highest level", 60, 700, 1000)
  case.read(MINUTE, 60, 800, 1000, true)
  case.expect("counts nothing", 0, 0, 0)
  expectEqual("running at the highest level, the clock", case.session.runningSince, nil)
end

do
  local case = startXP("highest level reached while paused", 59, 700, 1000)
  case.pause(10)
  case.read(20, 60, 0, 0, true)
  case.expect("counts nothing", 0, 0, 0)
  expectEqual("highest level reached while paused, level", case.session.level, 59)
end

-- XP per hour and the time to the next level

local function expectXPPerHour(name, seconds, xp, rounded, exact)
  local session = ns.startXPSession(START, 5, 0, 1000)
  session.kills = xp
  local actualRounded, actualExact = ns.getXPPerHour(session, START + seconds)
  expectEqual(name .. ", rounded", actualRounded, rounded)
  expectEqual(name .. ", exact", actualExact, exact)
end

expectXPPerHour("half an hour", 30 * MINUTE, 4920, 9840, 9840)
expectXPPerHour("rounded down", 30 * MINUTE, 6981, 13900, 13962)
expectXPPerHour("small number", 30 * MINUTE, 493.5, 987, 987)
expectXPPerHour("no XP per hour at 59.9 seconds", 59.9, 100, nil, nil)
expectXPPerHour("XP per hour at 60 seconds", 60, 100, 6000, 6000)
expectXPPerHour("nothing earned", 5 * MINUTE, 0, 0, 0)
expectXPPerHour("a million per hour", 30 * MINUTE, 500000, 1000000, 1000000)

local function expectMinutes(name, seconds, earned, missing, minutes)
  local session = ns.startXPSession(START, 5, 1000, 1000 + missing)
  session.kills = earned
  local _, perHour = ns.getXPPerHour(session, START + seconds)
  expectEqual(name, ns.getMinutesToLevel(session, perHour), minutes)
end

expectMinutes("less than an hour to the next level", HOUR, 6000, 4000, 40)
expectMinutes("more than an hour to the next level", HOUR, 6000, 6500, 65)
expectMinutes("almost there", HOUR, 6000, 99, 0)
expectMinutes("very slow", HOUR, 4, 4000, 1000 * 60)
expectMinutes("the first minute", 59.9, 100, 4000, nil)
expectMinutes("no XP yet", HOUR, 0, 4000, nil)
expectMinutes("XP per hour shown as 0", 2 * HOUR, 1, 4000, nil)

-- The history of XP sessions

-- amounts: Kills, Quests and Other, 0 if left out.
local function startInDuskwood(level, amounts)
  local session = ns.startXPSession(START, level, 100, 1000, STARTED_AT, "Duskwood")
  session.kills, session.quests, session.other = amounts[1] or 0, amounts[2] or 0, amounts[3] or 0
  return session
end

-- Asks why the session cannot be saved. It has to give the same reason as Reset, and change nothing.
local function expectReason(session, seconds, reason)
  local before = standIns.describe(session)
  expectEqual("the reason without Reset", ns.whyXPNotSaved(session, START + seconds), reason)
  expectEqual("the session after the question", standIns.describe(session), before)
end

-- The reason is asked for afterwards, because XP that waits for its name counts only once Reset has settled it.
local function toXPEntry(session, seconds)
  local function check(...)
    expectReason(session, seconds, select(2, ...))
    return ...
  end
  return check(ns.toXPEntry(session, START + seconds, FINISHED_AT, "Anna"))
end

do -- "Saving a running session"
  local entry = toXPEntry(startInDuskwood(22, { 4000, 2000 }), 30 * MINUTE)
  expectEqual("saving a running XP session", (standIns.listFields(entry):gsub("table: .*", "{}")),
    "character Anna, kills 4000, level 22, other 0, quests 2000, seconds 1800, startLevel 22, startedAt 1700000000,"
      .. " zone Duskwood, zones {}")
  expectEqual("saving a running XP session, zones", standIns.listZones(entry.zones), "Duskwood 1800")
  local _, perHour = ns.getBestXP({ entry }, 22)
  expectEqual("saving a running XP session, XP per hour", perHour, 12000)
  expectEqual("a saved XP session has no reason", select("#", toXPEntry(startInDuskwood(22, { 300 }), 60)), 1)
end

do -- "Paused time is left out"
  local session = startInDuskwood(22, { 4000 })
  ns.pauseSession(session, START + 30 * MINUTE + 0.5)
  expectEqual("paused time is left out of the XP entry, fractions are kept",
    toXPEntry(session, 30 * MINUTE + 2 * HOUR).seconds, 30 * MINUTE + 0.5)
end

do -- "XP without a name yet", with and without other XP
  for _, kills in ipairs({ 4000, 0 }) do
    local session = startInDuskwood(22, { kills, 0, 5 })
    ns.readXP(session, START + 30 * MINUTE, 22, 160, 1000)
    expectEqual("XP without a name yet waits", session.other, 5)
    local entry = toXPEntry(session, 30 * MINUTE)
    expectEqual("XP without a name yet, kills " .. kills, entry.kills .. " " .. entry.other, kills .. " 65")
    local _, perHour = ns.getBestXP({ entry }, 22)
    expectEqual("XP without a name yet, XP per hour, kills " .. kills, perHour, kills == 0 and 130 or 8130)
  end
end

do -- the only XP of the session
  local session = startInDuskwood(22, {})
  ns.readXP(session, START + 20 * MINUTE, 22, 160, 1000)
  expectEqual("only XP without a name yet", toXPEntry(session, 20 * MINUTE).other, 60)
end

do -- a damaged file has left only what the counting needs
  local session = startInDuskwood(22, { 4000 })
  session.startedAt, session.zone, session.startLevel = nil, nil, nil
  session.zones, session.inZone = nil, nil
  expectEqual("an XP session with nothing but its amounts", standIns.listFields(toXPEntry(session, 30 * MINUTE)),
    "character Anna, kills 4000, level 22, other 0, quests 0, seconds 1800, startedAt 1700090000")
end

do -- The zones of an entry, and its fields
  local function startAt(zone, kind)
    local session = ns.startXPSession(START, 22, 100, 1000, STARTED_AT, zone, kind)
    session.kills = 50000
    return session
  end
  local session = startAt("The Barrens")
  ns.enterZone(session, START + 10 * MINUTE, "Wailing Caverns", "party")
  local entry = toXPEntry(session, 30 * MINUTE)
  expectEqual("the zone of an entry", entry.zone, "Wailing Caverns")
  expectEqual("the zones of an entry", standIns.listZones(entry.zones), "Wailing Caverns party 1200, The Barrens 600")

  local FIELDS = "character Anna, kills 50000, level 22, other 0, quests 0, seconds 600, startLevel 22,"
    .. " startedAt 1700000000"
  for zone, fields in pairs({ ["The Barrens"] = FIELDS .. ", zone The Barrens, zones {}", [false] = FIELDS }) do
    local entryFields = standIns.listFields(toXPEntry(startAt(zone or nil), 600)):gsub("table: .*", "{}")
    expectEqual("fields of an entry", entryFields, fields)
  end
  expectEqual("the last dungeon of a session", standIns.listFields(startAt("Stratholme", "party").dungeon),
    "kind party, name Stratholme")
end

do -- "Highest level in a dungeon": the reading stops the session, and nothing after it counts.
  local session = ns.startXPSession(START, 59, 100, 1000, STARTED_AT, "The Barrens")
  ns.enterZone(session, START + 5 * MINUTE, "Wailing Caverns", "party")
  ns.readXP(session, START + 25 * MINUTE, 60, 0, 0, true)
  ns.enterZone(session, START + 45 * MINUTE, "The Barrens")
  expectEqual("highest level in a dungeon", standIns.listZones(toXPEntry(session, HOUR).zones),
    "Wailing Caverns party 1200, The Barrens 300")
end

-- "XP sessions that are not saved"
for name, case in pairs({
  ["too short"] = { 59, { 300 }, "tooShort" },
  ["almost a minute"] = { 59.9, { 300 }, "tooShort" },
  ["just long enough"] = { 60, { 300 } },
  ["no XP"] = { 20 * MINUTE, {}, "nothing" },
  ["less than 1 XP per hour"] = { 2.5 * HOUR, { 0, 2 }, "tooLittle" },
  ["1 XP per hour"] = { 2 * HOUR, { 0, 0, 2 } },
  ["too short and nothing counted"] = { 10, {}, "tooShort" },
}) do
  local entry, reason = toXPEntry(startInDuskwood(22, case[2]), case[1])
  expectEqual("XP session, " .. name .. ", saved", entry ~= nil, case[3] == nil)
  expectEqual("XP session, " .. name .. ", reason", reason, case[3])
end

-- Which ones are compared

for level, lowest in pairs({ [1] = 1, [2] = 1, [3] = 1, [4] = 2, [23] = 21, [60] = 58 }) do
  expectEqual("the lowest level compared at " .. level, ns.getLowestNear(level), lowest)
end

-- { present level, last level, seconds, near, long enough }
for name, case in pairs({
  ["near enough, the same level"] = { 23, 23, HOUR, true, true },
  ["near enough, 2 below"] = { 23, 21, HOUR, true, true },
  ["3 below"] = { 23, 20, HOUR, false, true },
  ["above the present level"] = { 23, 25, HOUR, false, true },
  ["1 above the present level"] = { 23, 24, HOUR, false, true },
  ["almost ten minutes"] = { 23, 23, 599.9, true, false },
  ["ten minutes"] = { 23, 23, 600, true, true },
  ["short and far away"] = { 23, 52, 5 * MINUTE, false, false },
  ["level 1"] = { 1, 1, HOUR, true, true },
  ["level 1 at level 3"] = { 3, 1, HOUR, true, true },
  ["level 1 at level 4"] = { 4, 1, HOUR, false, true },
}) do
  local isNear, isLong = ns.compareXP({ level = case[2], seconds = case[3] }, case[1])
  expectEqual(name .. ", near", isNear, case[4])
  expectEqual(name .. ", long enough", isLong, case[5])
end

do -- "Several levels in one session"
  local session = startInDuskwood(18, {})
  for level = 19, 22 do
    ns.readXP(session, START + level * MINUTE, level, 10 * level, 1000 * level)
  end
  local entry = toXPEntry(session, HOUR)
  expectEqual("several levels in one session", entry.startLevel .. " " .. entry.level, "18 22")
  expectEqual("several levels in one session, best at level 23", ns.getBestXP({ entry }, 23), entry)
end

do -- "Levels gained in a pause"
  local session = startInDuskwood(20, { 4000 })
  ns.pauseSession(session, START + HOUR)
  ns.readXP(session, START + 2 * HOUR, 21, 300, 2000)
  ns.readXP(session, START + 3 * HOUR, 23, 400, 4000)
  expectEqual("levels gained in a pause, the reading", session.xp .. " " .. session.xpMax, "400 4000")
  local entry = toXPEntry(session, 4 * HOUR)
  expectEqual("levels gained in a pause", entry.startLevel .. " " .. entry.level, "20 20")
  expectEqual("levels gained in a pause, best at level 23", ns.getBestXP({ entry }, 23), nil)
  expectEqual("levels gained in a pause, best at level 22", ns.getBestXP({ entry }, 22), entry)
end

-- The best one

local function expectBestXP(name, history, level, entry, perHour)
  local best, bestRate = ns.getBestXP(history, level)
  expectEqual(name .. ", entry", best, entry)
  expectEqual(name .. ", XP per hour", bestRate, perHour)
end

do
  local function createEntry(level, seconds, kills, quests, other)
    return { level = level, seconds = seconds, kills = kills, quests = quests or 0, other = other or 0 }
  end
  local steady, slow = createEntry(22, HOUR, 9000, 3000, 2000), createEntry(23, HOUR, 7000)
  local lucky = createEntry(23, 2 * MINUTE + 10, 0, 3900)
  local high = createEntry(52, HOUR, 33600)
  expectBestXP("short and lucky", { lucky, slow, high, steady }, 23, steady, 14000)
  expectBestXP("the same list at level 52", { lucky, slow, high, steady }, 52, high, 33600)
  expectBestXP("none is compared", { lucky, slow, high, steady }, 40, nil, nil)
  expectBestXP("the best XP session of an empty list", {}, 23, nil, nil)
  -- Equal as shown, although the second one made a little more.
  local newer, older = createEntry(23, HOUR, 14010), createEntry(22, HOUR, 14020)
  expectBestXP("equal XP sessions", { slow, newer, older }, 23, newer, 14000)
end

-- Kill messages

-- Fills in one of the client's texts. The first code is the creature, the second the XP, with or without a number.
local function fillKill(text, creature)
  local place = 0
  return (text:gsub("%%(%d?)%$?([sd])", function(number, code)
    place = place + 1
    local values = { creature, 1234 }
    return values[tonumber(number) or place] or code == "d" and 20 or "+617"
  end))
end

-- Puts the first word in place of each grammar code.
local function putWords(text)
  return (text:gsub("|4(.-):.-;", "%1"):gsub("|1(.-);.-;", "%1"))
end

local function expectKill(reader, message, xp)
  expectEqual(message, reader(message), xp)
end

local killReaders = {}
for language, texts in pairs(standIns.texts) do
  local reader = ns.createKillReader(texts)
  killReaders[language] = reader
  local count = 0
  for name, text in pairs(texts) do
    if name:find("^COMBATLOG_XPGAIN_") then
      count = count + 1
      for _, creature in ipairs({ "Kobold", "Unit 7-B, 2nd Guard" }) do
        expectKill(reader, fillKill(text, creature), 1234)
        expectKill(reader, fillKill(putWords(text), creature), 1234)
      end
    end
  end
  expectEqual("kill texts in " .. language, count, 15)
end

-- The same written out.
expectKill(killReaders.English, "Kobold dies, you gain 1234 experience. (+617 exp Rested bonus, +20 group bonus)", 1234)
expectKill(killReaders.German, "Kobold stirbt, Ihr bekommt 1234 Erfahrung. (+617 Erf. Ausgeruht Bonus)", 1234)
expectKill(killReaders.Russian, "Кобольд погибает, вы получаете 1234 очка опыта (Отдых: +617).", 1234)
expectKill(killReaders.Korean, "코볼트가 죽었습니다. 1234의 경험치를 획득했습니다. (휴식 경험치 보너스 +617)", 1234)

-- With separators, as a precaution: nobody has seen one in these messages.
for _, creature in ipairs({ "Kobold", "Unit 10,000", "Mark 1.5 of 2,500" }) do
  expectKill(killReaders.English, creature .. " dies, you gain 1,234 experience. (+1,617 exp Rested bonus)", 1234)
  expectKill(killReaders.English, creature .. " dies, you gain 1,234,567 experience.", 1234567)
  expectKill(killReaders.German, creature .. " stirbt, Ihr bekommt 1.234 Erfahrung.", 1234)
end

-- Not a kill, or not known to be one.
for _, message in ipairs({
  "You gain 170 experience.",
  "You gain 170 experience. (+20 group bonus)",
  "You gain 170 experience. (-20 raid penalty)",
  "You gain 170 experience. (+85 exp Rested bonus)",
  "Discovered Westfall: 60 experience gained",
  "You receive loot: |cnIQ0:|Hitem:7073::::::::1:1491:::::::::|h[Broken Fang]|h|r",
}) do
  expectKill(killReaders.English, message, nil)
end

print("xp_session_test: ok")
