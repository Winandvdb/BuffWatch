-- Slash commands, the options panel, reset.
local T = {}
local function test(name, fn) T[#T + 1] = { name = name, fn = fn } end

local COMMANDS = {
    "", "options", "status", "auras", "test", "test", "unlock", "lock", "transmutes", "transmutes hour",
    "transmutes hour", "transmutes other", "transmutes other", "transmutes arcanite", "transmutes all",
    "transmutes show", "cds", "whisper", "whisper readycheck", "whisper Hey, %s please?", "whisper reset",
    "whisper click", "weapons", "here food", "add food Tasty Treat", "remove food Tasty Treat", "undo",
    "sleepreset", "castlog", "castlog", "transmutes forget", "reset", "nonsense",
}

test("every slash command runs without an error", function(W)
    local C = W.new{ class = "MAGE", level = 60 }
    C:learn("Frost Armor", 168)
    C:learn("Transmute: Arcanite", 17187)
    C:login()
    for _, cmd in ipairs(COMMANDS) do
        C:slash(cmd)
        C:advance(0.5)
    end
    W.ok(C:said("commands"), "help was shown")
end)

test("test mode shows the sample bars", function(W)
    local C = W.new()
    C:login()
    C:slash("test")
    C:advance(0.5)
    W.ok(C:bar("Instant Poison VI (MH)"), "bars: " .. C:barLabels())
    C:slash("test")
    C:advance(0.5)
    W.no(C:bar("Instant Poison VI (MH)"), "gone: " .. C:barLabels())
end)

test("unlocked: every tracked bar is shown, even buffs that are fine", function(W)
    local C = W.new{ class = "MAGE", level = 60 }
    C:learn("Frost Armor", 168)
    C:login()
    C:buff("Frost Armor", { id = 168, duration = 1800 })
    C:advance(1)
    W.no(C:bar("Frost Armor"), "locked: hidden")
    C:slash("unlock")
    C:advance(0.5)
    W.eq(C.env.BuffSentinelDB.locked, false, "setting")
    W.ok(C:bar("Frost Armor"), "unlocked: shown: " .. C:barLabels())
end)

test("an added buff name counts for its group", function(W)
    local C = W.new{ class = "WARRIOR", level = 40 } -- (leveling: food is tracked)
    C:login()
    W.ok(C:bar("Food"), "food missing: " .. C:barLabels())
    C:slash("add food Tasty Treat")
    C:buff("Tasty Treat", { id = 99999, duration = 900 })
    C:advance(1)
    W.no(C:bar("Food"), "counts: " .. C:barLabels())
end)

test("reset keeps transmute timers and today's Reals", function(W)
    local C = W.new()
    C:learn("Transmute: Arcanite", 17187)
    C:login()
    C.spells[17187].cd = { start = C.now, dur = 172800 }
    C:cast(17187)
    C:advance(2)
    local db = C.env.BuffSentinelDB
    db.realsToday["baron rivendare"] = C:time() + 3600
    C:slash("unlock")
    C:slash("reset")
    W.eq(db.locked, true, "settings back to default")
    W.ok(db.transmutes[17187], "transmute timer kept")
    W.ok(db.realsToday["baron rivendare"], "Real kept")
end)

return T
