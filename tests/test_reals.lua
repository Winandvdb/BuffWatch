-- Tarnished Undermine Real reminders.
local T = {}
local function test(name, fn) T[#T + 1] = { name = name, fn = fn } end

local REAL = 226404
local LINK = "|cff1eff00|Hitem:226404::|h[Tarnished Undermine Real]|h|r"
local BARON = "Creature-0-1-329-1-10440-000001"

local function inStrat(W)
    local C = W.new{ class = "WARRIOR", level = 60 }
    C:login()
    C:enterInstance("party", 329, "Stratholme")
    C:advance(9) -- (past the dungeon-entry check at 8 s)
    C:clearLog()
    return C
end

local function killBaron(C)
    C:fire("ENCOUNTER_END", 484, "Baron Rivendare", 1, 5, 1)
end

test("a boss that can drop one, not looted: reminder after 15 s", function(W)
    local C = inStrat(W)
    killBaron(C)
    C:advance(10)
    W.no(C:warned("Loot Baron Rivendare"), "not yet")
    C:advance(6)
    W.ok(C:warned("Loot Baron Rivendare: it can drop a Tarnished Undermine Real!"),
        "got: " .. table.concat(C.warnings, " | "))
end)

test("a boss that can't drop one: no reminder", function(W)
    local C = inStrat(W)
    C:fire("ENCOUNTER_END", 1, "Hearthsinger Forresten", 1, 5, 1)
    C:advance(20)
    W.eq(#C.warnings, 0, "got: " .. table.concat(C.warnings, " | "))
end)

test("looting the Real: no reminder, and none for that boss today", function(W)
    local C = inStrat(W)
    killBaron(C)
    C:advance(2)
    C.loot = { { link = LINK, name = "Tarnished Undermine Real", source = BARON } }
    C:fire("LOOT_OPENED")
    C:item(REAL, "Tarnished Undermine Real", { count = 1 })
    C.loot = {}
    C:fire("LOOT_SLOT_CLEARED", 1)
    C:fire("LOOT_CLOSED")
    C:advance(20)
    W.eq(#C.warnings, 0, "got: " .. table.concat(C.warnings, " | "))
    W.ok(C.env.BuffSentinelDB.realsToday["baron rivendare"], "marked for today")
    -- out and back in, kill it again: no reminder
    C:enterInstance(nil)
    C:advance(1)
    C:enterInstance("party", 329, "Stratholme")
    C:advance(6)
    killBaron(C)
    C:advance(20)
    W.no(C:warned("Loot Baron"), "no reminder: " .. table.concat(C.warnings, " | "))
end)

test("a loot window closed with the Real still in it warns", function(W)
    local C = inStrat(W)
    killBaron(C)
    C:advance(2)
    C.loot = { { link = LINK, name = "Tarnished Undermine Real", source = BARON } }
    C:fire("LOOT_OPENED")
    C:fire("LOOT_CLOSED")
    C:advance(1.5)
    W.ok(C:warned("Tarnished Undermine Real left in the loot!"), "got: " .. table.concat(C.warnings, " | "))
end)

test("the reminder waits until combat is over", function(W)
    local C = inStrat(W)
    killBaron(C)
    C:enterCombat()
    C:advance(20)
    W.no(C:warned("Loot Baron"), "held in combat")
    C:leaveCombat()
    C:advance(6)
    W.ok(C:warned("Loot Baron Rivendare"), "got: " .. table.concat(C.warnings, " | "))
end)

return T
