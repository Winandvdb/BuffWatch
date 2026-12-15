-- Weapon poisons / enchants.
local T = {}
local function test(name, fn) T[#T + 1] = { name = name, fn = fn } end

local POISON = 8928

-- a rogue with a sword in the main hand, Instant Poison on it, more in the bags
local function rogue(W, o)
    o = o or {}
    local C = W.new{ class = "ROGUE", level = 60 }
    C:item(12345, "Arcanite Reaper")
    C.equip[16] = 12345
    C:item(POISON, "Instant Poison VI", { count = 5 })
    C.enchants[16] = { name = "Instant Poison VI", expires = C.now + 1800, charges = o.charges or 115 }
    return C
end

test("a full poison has no bar; few charges warn and show it", function(W)
    local C = rogue(W)
    C:login()
    W.no(C:bar("Instant Poison"), "bars: " .. C:barLabels())
    C.enchants[16].charges = 15
    C:fire("UNIT_INVENTORY_CHANGED", "player")
    C:advance(1)
    W.ok(C:warned("Main Hand poison: only 15 charges left!"), "got: " .. table.concat(C.warnings, " | "))
    W.ok(C:bar("Instant Poison VI (MH) 15"), "bar with charges: " .. C:barLabels())
end)

test("poison gone: missing bar, a click puts it back on", function(W)
    local C = rogue(W)
    C:login()
    C.enchants[16] = nil
    C:fire("UNIT_INVENTORY_CHANGED", "player")
    C:advance(1)
    W.ok(C:bar("Main Hand poison"), "bars: " .. C:barLabels())
    W.no(C:warned("worn off"), "not about to run out: no worn-off warning")
    W.eq(C:click("Main Hand poison"), "macro", "click")
    W.eq(C.macros[1], "/use Instant Poison VI\n/use 16", "macro")
end)

test("a poison that runs out warns it has worn off", function(W)
    local C = rogue(W)
    C.enchants[16].expires = C.now + 200
    C:login()
    C:advance(30)
    W.ok(C:warned("Main Hand poison: 3:00 left!"), "low, got: " .. table.concat(C.warnings, " | "))
    C:advance(180)
    C.enchants[16] = nil
    C:fire("UNIT_INVENTORY_CHANGED", "player")
    C:advance(1)
    W.ok(C:warned("Main Hand poison has worn off!"), "got: " .. table.concat(C.warnings, " | "))
end)

test("PoisonWatch enabled: weapons are left to it", function(W)
    local C = rogue(W)
    C.addons.PoisonWatch = true
    C.enchants[16] = nil
    C:login()
    W.ok(C:said("leaves your poisons to it"), "said so")
    W.no(C:bar("Main Hand poison"), "bars: " .. C:barLabels())
end)

return T
