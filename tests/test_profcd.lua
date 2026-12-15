-- Profession cooldowns: transmutes, Mooncloth, Salt Shaker, Dedicated Study.
local T = {}
local function test(name, fn) T[#T + 1] = { name = name, fn = fn } end

local ARCANITE, IRON_TO_GOLD, MOONCLOTH, SALT_SHAKER, SHAKER_ITEM = 17187, 11479, 18560, 19566, 15846
local STUDY = 1300001 -- (a made-up ID: the real one is found in game by name)
local DAY = 86400

local function alchemist(C)
    C.professions = { { name = "Alchemy", rank = 300, line = 171 } }
    C:learn("Transmute: Arcanite", ARCANITE)
    C:learn("Transmute: Iron to Gold", IRON_TO_GOLD)
    C.recipes[ARCANITE], C.recipes[IRON_TO_GOLD] = "Alchemy", "Alchemy"
    return C
end

local function tailor(C)
    C.professions = { { name = "Tailoring", rank = 300, line = 197 } }
    C:learn("Mooncloth", MOONCLOTH)
    C.recipes[MOONCLOTH] = "Tailoring"
    return C
end

local function leatherworker(C, rank)
    C.professions = { { name = "Leatherworking", rank = rank or 300, line = 165 } }
    C:learn("Salt Shaker", SALT_SHAKER, { known = false }) -- (the item's spell, not one you learn)
    C:item(SHAKER_ITEM, "Salt Shaker")
    return C
end

local function report(C)
    C:clearLog()
    C:slash("transmutes")
    return table.concat(C.chat, "\n")
end

test("a ready transmute gets a bar and a warning", function(W)
    local C = alchemist(W.new())
    C:login()
    W.ok(C:bar("Transmute: Arcanite"), "bars: " .. C:barLabels())
    C:advance(5)
    W.ok(C:warned("Transmute: Arcanite"), "got: " .. table.concat(C.warnings, " | "))
    W.ok(C:warned("off cooldown"), "off cooldown")
end)

test("a transmute's cooldown runs across relogs (wrapped start time too)", function(W)
    local C = alchemist(W.new())
    C:login()
    C.spells[ARCANITE].cd = { start = C.now, dur = 2 * DAY }
    C:cast(ARCANITE)
    C:advance(2)
    W.no(C:bar("Arcanite"), "on cooldown: " .. C:barLabels())
    -- a day later: the game reports the start from before the client started
    local C2 = alchemist(W.relog(C, DAY))
    C2.spells[ARCANITE].cd = { start = C2.now - DAY - 2 + W.WRAP, dur = 2 * DAY }
    C2:login()
    C2:advance(5)
    W.no(C2:bar("Arcanite"), "still on cooldown: " .. C2:barLabels())
    local r = report(C2)
    W.ok(r:find("Transmute: Arcanite[^\n]*: 1 day 0:00", 1) or r:find("Transmute: Arcanite[^\n]*: 23:59", 1),
        "about a day left: " .. r)
    -- two days after the cast: ready
    local C3 = alchemist(W.relog(C2, DAY + 60))
    C3:login()
    C3:advance(5)
    W.ok(C3:bar("Transmute: Arcanite"), "ready: " .. C3:barLabels())
    W.ok(C3:warned("Transmute: Arcanite"), "warned: " .. table.concat(C3.warnings, " | "))
end)

test("one-hour transmutes have their own bar and timer", function(W)
    local C = alchemist(W.new())
    C:login()
    C.spells[ARCANITE].cd = { start = C.now, dur = 2 * DAY }
    C:cast(ARCANITE)
    C:advance(2)
    W.ok(C:bar("Transmute: Iron to Gold"), "Iron to Gold ready: " .. C:barLabels())
    W.no(C:bar("Arcanite"), "Arcanite not: " .. C:barLabels())
    C.spells[IRON_TO_GOLD].cd = { start = C.now, dur = 3600 }
    C:cast(IRON_TO_GOLD)
    C:advance(2)
    W.no(C:bar("Iron to Gold"), "on cooldown: " .. C:barLabels())
    C:clearLog()
    C:advance(3610, 10)
    W.ok(C:bar("Transmute: Iron to Gold"), "ready again: " .. C:barLabels())
    W.ok(C:warned("Transmute: Iron to Gold off cooldown"), "got: " .. table.concat(C.warnings, " | "))
end)

test("Mooncloth: ready bar opens the recipe, then makes it", function(W)
    local C = tailor(W.new())
    C:login()
    W.ok(C:bar("Mooncloth"), "bars: " .. C:barLabels())
    W.eq(C:click("Mooncloth"), "none", "click")
    W.eq(C.opened[1], MOONCLOTH, "opened the recipe")
    W.eq(#C.crafted, 0, "not made yet")
    C.openProfession = "Tailoring"
    C.env.ProfessionsFrame:Show()
    C:advance(0.5)
    C:click("Mooncloth")
    W.eq(C.crafted[1], MOONCLOTH, "made")
end)

test("Salt Shaker with Leatherworking 300: bar, click uses it", function(W)
    local C = leatherworker(W.new())
    C:login()
    W.ok(C:bar("Salt Shaker"), "bars: " .. C:barLabels())
    W.eq(C:click("Salt Shaker"), "item", "click")
    W.eq(C.used[1], "item:" .. SHAKER_ITEM, "used")
end)

test("Salt Shaker below Leatherworking 250: no bar", function(W)
    local C = leatherworker(W.new(), 200)
    C:login()
    C:advance(5)
    W.no(C:bar("Salt Shaker"), "bars: " .. C:barLabels())
end)

test("Salt Shaker: timer dropped once the character has no Leatherworking", function(W)
    local C = leatherworker(W.new())
    C:login()
    C.items[SHAKER_ITEM].cd = { start = C.now, dur = 3 * DAY }
    C:cast(SALT_SHAKER)
    C:advance(2)
    W.ok(report(C):find("  Salt Shaker: ", 1, true), "listed")
    local C2 = W.relog(C, 60)
    C2:item(SHAKER_ITEM, "Salt Shaker")
    C2.professions = { { name = "Tailoring", rank = 300, line = 197 } }
    C2:login()
    W.no(report(C2):find("  Salt Shaker: ", 1, true), "dropped")
end)

test("Salt Shaker: skill unreadable, not counted yet", function(W)
    local C = W.new()
    C:item(SHAKER_ITEM, "Salt Shaker")
    C:learn("Salt Shaker", SALT_SHAKER, { known = false })
    C:login()
    C:advance(5)
    W.no(C:bar("Salt Shaker"), "bars: " .. C:barLabels())
end)

test("Dedicated Study found by name: ready bar casts it, 23 h timer", function(W)
    local C = W.new()
    C:learn("Dedicated Study", STUDY)
    C:login()
    W.ok(C:bar("Dedicated Study"), "bars: " .. C:barLabels())
    W.eq(C:click("Dedicated Study"), "spell", "click")
    W.eq(C.casts[1], "Dedicated Study", "cast")
    C.spells[STUDY].cd = { start = C.now, dur = 82800 }
    C:cast(STUDY)
    C:advance(2)
    W.no(C:bar("Dedicated Study"), "on cooldown: " .. C:barLabels())
    W.eq(C.env.BuffSentinelGlobal.studyID, STUDY, "ID remembered")
    W.ok(report(C):find("Dedicated Study: 22:59", 1, true), "23 h timer")
end)

test("Dedicated Study not found by name: learned from the cast", function(W)
    local C = W.new()
    C:learn("Dedicated Study", STUDY, { known = false })
    C:login()
    W.no(C:bar("Dedicated Study"), "not known yet: " .. C:barLabels())
    C.spells[STUDY].cd = { start = C.now, dur = 82800 }
    C:cast(STUDY)
    C:advance(2)
    W.eq(C.env.BuffSentinelGlobal.studyID, STUDY, "ID learned")
    W.ok(report(C):find("Dedicated Study: 22:59", 1, true), "23 h timer")
end)

test("the other-cooldowns option hides only those", function(W)
    local C = W.new()
    alchemist(C)
    C:learn("Mooncloth", MOONCLOTH)
    C:login()
    W.ok(C:bar("Mooncloth") and C:bar("Arcanite"), "both: " .. C:barLabels())
    C:slash("transmutes other")
    C:advance(0.5)
    W.no(C:bar("Mooncloth"), "Mooncloth hidden: " .. C:barLabels())
    W.ok(C:bar("Arcanite"), "Arcanite stays")
    W.ok(C:said("other profession cooldown warning (Mooncloth, Salt Shaker, Dedicated Study): off"), "said")
end)

local AIR_TO_FIRE = 17559

-- an alchemist who also knows a second transmute on the shared long cooldown
local function twoLong(W)
    local C = alchemist(W.new())
    C:learn("Transmute: Air to Fire", AIR_TO_FIRE)
    C.recipes[AIR_TO_FIRE] = "Alchemy"
    return C
end

test("transmutes on the shared cooldown make one bar and one warning", function(W)
    local C = twoLong(W)
    C:login()
    C:advance(5)
    W.ok(C:bar("Transmute: Arcanite, Air to Fire"), "one bar: " .. C:barLabels())
    W.ok(C:bar("Transmute: Iron to Gold"), "the one-hour one apart: " .. C:barLabels())
    W.ok(C:warned("Transmute: Arcanite, Air to Fire; Transmute: Iron to Gold off cooldown")
        or C:warned("Transmute: Iron to Gold; Transmute: Arcanite, Air to Fire off cooldown"),
        "got: " .. table.concat(C.warnings, " | "))
    -- one cast starts the shared cooldown for both
    C.spells[ARCANITE].cd = { start = C.now, dur = 2 * DAY }
    C.spells[AIR_TO_FIRE].cd = { start = C.now, dur = 2 * DAY }
    C:cast(ARCANITE)
    C:advance(2)
    W.no(C:bar("Arcanite") or C:bar("Air to Fire"), "both on cooldown: " .. C:barLabels())
    local r = report(C)
    W.ok(r:find("  Transmute: Arcanite, Air to Fire: 1 day 23:59", 1, true), "one line: " .. r)
    W.ok(r:find("  Transmute: Iron to Gold (1-hour cooldown): ready", 1, true), "hour: " .. r)
    W.ok(r:find("transmute warning: all, one-hour ones: on, other cooldowns: on", 1, true), "header: " .. r)
end)

test("transmute warning: arcanite only, or off", function(W)
    local C = twoLong(W)
    C:login()
    C:slash("transmutes arcanite")
    C:advance(0.5)
    W.ok(C:bar("Transmute: Arcanite"), "Arcanite: " .. C:barLabels())
    W.no(C:bar("Air to Fire"), "not Air to Fire: " .. C:barLabels())
    W.ok(C:bar("Iron to Gold"), "the one-hour one stays: " .. C:barLabels())
    C:slash("transmutes off")
    C:advance(0.5)
    W.no(C:bar("Arcanite"), "off: " .. C:barLabels())
    W.ok(C:bar("Iron to Gold"), "the one-hour one still stays: " .. C:barLabels())
    C:slash("transmutes hour")
    C:advance(0.5)
    W.no(C:bar("Iron to Gold"), "hour off: " .. C:barLabels())
end)

test("a transmute you don't know isn't listed, even on the shared cooldown", function(W)
    local C = alchemist(W.new())
    C:learn("Transmute: Air to Fire", AIR_TO_FIRE, { known = false })
    C:login()
    C:advance(5)
    W.no(C:bar("Air to Fire"), "bars: " .. C:barLabels())
    W.no(report(C):find("Air to Fire", 1, true), "not in the report")
end)

test("a hidden transmute says so in the report", function(W)
    local C = alchemist(W.new())
    C:login()
    C:altRightClick("Transmute: Arcanite")
    W.ok(report(C):find("  Transmute: Arcanite: ready (hidden)", 1, true), "hidden: " .. report(C))
    C:slash("transmutes show")
    W.no(report(C):find("(hidden)", 1, true), "shown again")
end)

test("Alt+Right-click hides one transmute bar; undo brings it back", function(W)
    local C = alchemist(W.new())
    C:login()
    C:altRightClick("Transmute: Arcanite")
    C:advance(0.5)
    W.no(C:bar("Arcanite"), "hidden: " .. C:barLabels())
    W.ok(C:bar("Iron to Gold"), "the other stays: " .. C:barLabels())
    C:slash("undo")
    C:advance(0.5)
    W.ok(C:bar("Arcanite"), "back: " .. C:barLabels())
end)

return T
