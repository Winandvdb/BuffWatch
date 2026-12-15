-- The three bugs from the code review (fixed in 1.5.3), and the paths around
-- their fixes. Each test says how the game is modelled; if Forever doesn't
-- behave that way, the bug couldn't happen there.
local T = {}
local function test(name, fn) T[#T + 1] = { name = name, fn = fn } end

-- Model: in combat C_Spell.GetSpellInfo returns nothing (the addon's own
-- comment in KnowsSpellCached, Scan.lua, says spell info can be hidden in combat).
test("review 1: a self buff stays tracked after SPELLS_CHANGED in combat", function(W)
    local C = W.new{ class = "MAGE", level = 60 }
    C:learn("Frost Armor", 168)
    C.spellInfoHiddenInCombat = true
    C:login()
    W.ok(C:bar("Frost Armor"), "missing before the fight: " .. C:barLabels())
    C:enterCombat()
    C:fire("SPELLS_CHANGED")
    C:advance(5)
    C:leaveCombat()
    C:advance(2)
    W.ok(C:bar("Frost Armor"), "still missing after the fight, bars: " .. C:barLabels())
end)

test("review 1: a spell learned during combat counts once the fight is over", function(W)
    local C = W.new{ class = "MAGE", level = 60 }
    C:login()
    W.no(C:bar("Frost Armor"), "not known yet: " .. C:barLabels())
    C:enterCombat()
    C:learn("Frost Armor", 168)
    C:fire("SPELLS_CHANGED")
    C:advance(1)
    C:leaveCombat()
    C:advance(2)
    W.ok(C:bar("Frost Armor"), "tracked after the fight: " .. C:barLabels())
end)

-- Model: an item cooldown that started before the client did reports its
-- start 2^32 ms ahead (the same as the spell cooldowns ProfCooldowns.lua handles).
test("review 2: sleeping bag cooldown from before login reads right", function(W)
    local C = W.new{ class = "MAGE", level = 20 } -- (leveling: the sleeping bag is tracked)
    C:item(211527, "Cozy Sleeping Bag", { spell = { name = "Cozy Sleeping Bag", id = 429955 },
        cd = { start = 5000 - 600 + W.WRAP, dur = 3600 } }) -- (used 10 minutes before this session)
    C:login()
    local b = W.ok(C:bar("Sleeping Bag"), "bars: " .. C:barLabels())
    W.eq(b.time, "ready in 49:54", "time left")
end)

test("review 2: sleeping bag cooldown from this session reads right", function(W)
    local C = W.new{ class = "MAGE", level = 20 }
    C:item(211527, "Cozy Sleeping Bag", { spell = { name = "Cozy Sleeping Bag", id = 429955 } })
    C:login()
    W.eq(C:bar("Sleeping Bag").time, "ready", "ready before use")
    C.items[211527].cd = { start = C.now, dur = 3600 }
    C:advance(600, 1)
    W.eq(C:bar("Sleeping Bag").time, "ready in 50:00", "time left")
end)

-- Model: GetRecipeInfo answers for any recipe you know while any profession
-- window is open, and OpenRecipe doesn't switch the window at once.
local function bothProfessions(W)
    local C = W.new()
    C.professions = { { name = "Alchemy", rank = 300, line = 171 }, { name = "Tailoring", rank = 300, line = 197 } }
    C:learn("Transmute: Arcanite", 17187)
    C:learn("Mooncloth", 18560)
    C.recipes[17187], C.recipes[18560] = "Alchemy", "Tailoring"
    C:login()
    C.openProfession = "Alchemy"
    C.env.ProfessionsFrame:Show()
    C:advance(0.5)
    return C
end

test("review 3: Mooncloth bar with Alchemy open doesn't craft blindly", function(W)
    local C = bothProfessions(W)
    C:click("Mooncloth")
    W.eq(#C.crafted, 0, "crafted with the wrong window open")
    W.eq(C.opened[1], 18560, "opens Mooncloth instead")
end)

test("review 3: the transmute bar with Alchemy open still makes it", function(W)
    local C = bothProfessions(W)
    C:click("Transmute: Arcanite")
    W.eq(C.crafted[1], 17187, "made")
end)

test("review 3: open window unknown: the click works as before", function(W)
    local C = bothProfessions(W)
    C.baseProfessionInfo = false -- (GetBaseProfessionInfo answers nothing, no old window)
    C:click("Transmute: Arcanite")
    W.eq(C.crafted[1], 17187, "made")
end)

return T
