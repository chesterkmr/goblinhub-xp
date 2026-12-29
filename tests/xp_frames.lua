-- What more the tests of the XP tracker need, added to the stand-ins of own_frames.lua and session_frames.lua.
-- Not a test of its own.

local standIns = ...

-- Everything of the game that only the XP window needs, for the globals of a test. Also returns the character, which a
-- test can change: level, xp, xpMax and rested, which is nil for none.
function standIns.newXPGlobals()
  local character = { level = 20, xp = 200, xpMax = 1000 }
  local function get(field)
    return function(unit)
      assert(unit == "player", "the addon asks for someone else")
      return character[field]
    end
  end
  return {
    unpack = unpack, -- for the reader of kill messages
    UnitLevel = get("level"), UnitXP = get("xp"), UnitXPMax = get("xpMax"),
    GetXPExhaustion = function() return character.rested end,
    GameRulesUtil = standIns.strict("GameRulesUtil", {
      IsPlayerAtEffectiveMaxLevel = function() return character.level >= 60 end,
    }),
    BreakUpLargeNumbers = function(number)
      assert(number == math.floor(number), "XP with fractions")
      local text = ("%d"):format(number):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
      return text
    end,
    COVENANT_MISSIONS_XP_TO_LEVEL = "To next level", TUTORIAL_TITLE26 = "Rested", QUICKBUTTON_NAME_KILLS = "Kills",
    QUESTS_LABEL = "Quests", OTHER = "Other", GUILD_RECRUITMENT_MAXLEVEL = "Max Level",
    HOURS_ABBR = "%d |4Hr:Hr;", MINUTES_ABBR = "%d |4Min:Min;", TIME_UNIT_DELIMITER = " ",
    LESS_THAN_ONE_MINUTE = "< 1 minute",
  }, character
end

-- The client's texts about a kill, from the same files. Their names are COMBATLOG_XPGAIN_ and one of these. In every
-- language they are the lines 4388 to 4402, in this order.
local KILL_TEXTS = {
  "EXHAUSTION1", "EXHAUSTION1_GROUP", "EXHAUSTION1_RAID", -- 4388 to 4390
  "EXHAUSTION2", "EXHAUSTION2_GROUP", "EXHAUSTION2_RAID", -- 4391 to 4393
  "EXHAUSTION4", "EXHAUSTION4_GROUP", "EXHAUSTION4_RAID", -- 4394 to 4396
  "EXHAUSTION5", "EXHAUSTION5_GROUP", "EXHAUSTION5_RAID", -- 4397 to 4399
  "FIRSTPERSON", "FIRSTPERSON_GROUP", "FIRSTPERSON_RAID", -- 4400 to 4402
}
for language, texts in pairs({
  English = {
    "%s dies, you gain %d experience. (%s exp %s bonus)",
    "%s dies, you gain %d experience. (%s exp %s bonus, +%d group bonus)",
    "%s dies, you gain %d experience. (%s exp %s bonus, -%d raid penalty)",
    "%s dies, you gain %d experience. (%s exp %s bonus)",
    "%s dies, you gain %d experience. (%s exp %s bonus, +%d group bonus)",
    "%s dies, you gain %d experience. (%s exp %s bonus, -%d raid penalty)",
    "%s dies, you gain %d experience. (%s exp %s penalty)",
    "%s dies, you gain %d experience. (%s exp %s penalty, +%d group bonus)",
    "%s dies, you gain %d experience. (%s exp %s penalty, -%d raid penalty)",
    "%s dies, you gain %d experience. (%s exp %s penalty)",
    "%s dies, you gain %d experience. (%s exp %s penalty, +%d group bonus)",
    "%s dies, you gain %d experience. (%s exp %s penalty, -%d raid penalty)",
    "%s dies, you gain %d experience.",
    "%s dies, you gain %d experience. (+%d group bonus)",
    "%s dies, you gain %d experience. (-%d raid penalty)",
  },
  German = {
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Bonus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Bonus, +%5$d Gruppen-Bonus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Bonus, -%5$d Schlachtzugsmalus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Bonus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Bonus, +%5$d Gruppen-Bonus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Bonus, -%5$d Schlachtzugsmalus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s-Erf. %4$s-Abzug)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Abzug, +%5$d Gruppen-Bonus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Abzug, -%5$d Schlachtzugsmalus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s-Erf. %4$s-Abzug)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Abzug, +%5$d Gruppen-Bonus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (%3$s Erf. %4$s Abzug, -%5$d Schlachtzugsmalus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung.",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (+%3$d Gruppen-Bonus)",
    "%1$s stirbt, Ihr bekommt %2$d Erfahrung. (-%3$d Schlachtzugsmalus)",
  },
  Russian = {
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (%4$s: %3$s).",
    "%1$s погибает, вы получаете опыт: %2$d (%4$s: %3$s, группа: +%5$d).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (%4$s: %3$s, рейдовый штраф: %5$d).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (%4$s: %3$s).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (%4$s: %3$s, группа: +%5$d).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (%4$s: %3$s, рейдовый штраф: %5$d).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (штраф %4$s: %3$s).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (штраф %4$s: %3$s, группа: +%5$d).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (штраф %4$s: %3$s, рейдовый штраф: %5$d).",
    "%1$s погибает, вы получаете %2$d |4очко:очка:очков; опыта (штраф %4$s: %3$s).",
    "%1$s погибает, вы получаете опыт: %2$d (штраф %4$s: %3$s, группа: +%5$d).",
    "%1$s погибает, вы получаете опыт: %2$d (штраф %4$s: %3$s, рейдовый штраф: %5$d).",
    "%s погибает, вы получаете %d |4очко:очка:очков; опыта.",
    "%s погибает, вы получаете опыт: %d. (Группа: +%d)",
    "%1$s погибает, вы получаете опыт: %2$d (рейдовый штраф: %3$d).",
  },
  Korean = {
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 보너스 %3$s)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 보너스 %3$s, 파티 경험치 보너스 +%5$d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 보너스 %3$s, 공격대 경험치 패널티 -%5$d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 보너스 %3$s)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 보너스 %3$s, 파티 경험치 보너스 +%5$d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 보너스 %3$s, 공격대 경험치 패널티 -%5$d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 패널티 %3$s)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 패널티 %3$s, 파티 경험치 보너스 +%5$d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 패널티 %3$s, 공격대 경험치 패널티 -%5$d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 패널티 %3$s)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 패널티 %3$s, 파티 경험치 보너스 +%5$d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (%4$s 경험치 패널티 %3$s, 공격대 경험치 패널티 -%5$d)",
    "%s|1이;가; 죽었습니다. %d의 경험치를 획득했습니다.",
    "%s|1이;가; 죽었습니다. %d의 경험치를 획득했습니다. (파티 경험치 보너스 +%d)",
    "%1$s|1이;가; 죽었습니다. %2$d의 경험치를 획득했습니다. (공격대 경험치 패널티 -%3$d)",
  },
}) do
  for place, text in ipairs(texts) do
    standIns.addTexts(language, { ["COMBATLOG_XPGAIN_" .. KILL_TEXTS[place]] = text })
  end
end
