-- Sleeping bag, tracking, item groups, instance limits, ready checks.
local T = {}
local function test(name, fn) T[#T + 1] = { name = name, fn = fn } end

local BAG, BAG_SPELL, WELL_RESTED = 211527, 429955, 429959

-- a level 20 mage (leveling: the sleeping bag is tracked) with the bag
local function sleeper(W)
    local C = W.new{ class = "MAGE", level = 20 }
    C:item(BAG, "Cozy Sleeping Bag", { spell = { name = "Cozy Sleeping Bag", id = BAG_SPELL } })
    return C
end

-- the sleep timer's bar ("Sleeping 1:23 ..."), not the sleeping bag's own
local function sleepBar(C)
    for _, b in ipairs(C:bars()) do
        if b.label:find("^Sleeping %d") then return b end
    end
    return nil
end

local function useBag(C)
    C.items[BAG].cd = { start = C.now, dur = 3600 }
    C:cast(BAG_SPELL)
    C.resting = true
    C:fire("PLAYER_UPDATE_RESTING")
end

-- the "Resting" buff: on you while you lie in the bag
local function lieDown(C) C:buff("Resting", { id = 1331671, duration = 0 }) end

test("sleep timer: a minute per stack, stops when you get up", function(W)
    local C = sleeper(W)
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, remaining = 3000, stacks = 1 })
    C:login()
    useBag(C)
    C:advance(1)
    local b = W.ok(C:bar("Sleeping 0:01"), "sleeping bar: " .. C:barLabels())
    W.eq(b.time, "next 0:59", "a minute from lying down")
    C:advance(59)
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, stacks = 2 })
    C:advance(10)
    b = W.ok(C:bar("Sleeping 1:10"), "bars: " .. C:barLabels())
    W.ok(b.label:find("2/3 stacks", 1, true), "stacks: " .. b.label)
    W.eq(b.time, "next 0:50", "a minute from the last stack")
    C:advance(50)
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, stacks = 3 })
    C:advance(1)
    W.eq(sleepBar(C).time, "done", "full")
    C.resting = false
    C:fire("PLAYER_UPDATE_RESTING")
    C:advance(0.5)
    W.no(sleepBar(C), "up again: " .. C:barLabels())
end)

test("sleep timer: at 3/3 stacks it counts down to the refresh, then it's done", function(W)
    local C = sleeper(W)
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, remaining = 3000, stacks = 3 })
    C:login()
    useBag(C)
    lieDown(C)
    C:advance(20)
    W.eq(sleepBar(C).time, "refresh 0:40", "at most a minute")
    C:advance(40)
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, stacks = 3 })
    C:advance(1)
    W.eq(sleepBar(C).time, "done", "refreshed")
end)

test("sleep timer: the minute runs from the Resting buff, not from putting the bag down", function(W)
    local C = sleeper(W)
    C:login()
    useBag(C) -- (at an inn: resting all along)
    C:advance(30)
    lieDown(C)
    C:advance(10)
    W.eq(W.ok(sleepBar(C), "no stack yet: " .. C:barLabels()).time, "next 0:50", "countdown")
    W.no(C:said("learned the sleeping bag buff"), "Resting isn't the bag's buff")
    C:unbuff("Resting")
    C:advance(1)
    W.no(sleepBar(C), "got up, still at the inn: " .. C:barLabels())
end)

test("sleep timer: wrong timings and Resting learned by older versions are dropped", function(W)
    local C = W.new{ class = "MAGE", level = 20, saved = { global = { sleepFirst = 161, sleepInterval = 135, eatDelay = 3,
        extra = { sleep = { Resting = true, Snoozing = true } }, learned = { [1331671] = "sleep", [429959] = "sleep" } } } }
    C:item(BAG, "Cozy Sleeping Bag", { spell = { name = "Cozy Sleeping Bag", id = BAG_SPELL } })
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, remaining = 3000, stacks = 2 })
    C:login()
    useBag(C)
    lieDown(C)
    C:advance(10)
    local b = W.ok(sleepBar(C), "bars: " .. C:barLabels())
    W.eq(b.time, "next 0:50", "a minute")
    W.ok(b.label:find("2/3 stacks", 1, true), "Well-Rested's stacks: " .. b.label)
    local g = C.env.BuffSentinelGlobal
    W.no(g.sleepFirst or g.sleepInterval or g.eatDelay or g.extra.sleep.Resting or g.learned[1331671], "forgotten")
    W.ok(g.extra.sleep.Snoozing and g.learned[429959], "the rest is kept")
end)

-- (Model: the bag put down without its cast being seen, Well-Rested still up
-- from an earlier sleep. A scan that finds no bag buff ends the timer, so
-- without a buff only the buff turning up starts it.)
test("sleep timer: resting right after the bag's cooldown started is lying down in it", function(W)
    local C = sleeper(W)
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, remaining = 3000, stacks = 1 })
    C:login()
    C.items[BAG].cd = { start = C.now, dur = 3600 } -- (put down, the cast not seen: a placed bag clicked)
    C:advance(30)
    W.no(sleepBar(C), "not resting yet: " .. C:barLabels())
    C.resting = true
    C:fire("PLAYER_UPDATE_RESTING")
    C:advance(1)
    W.ok(C:bar("Sleeping 0:01"), "asleep: " .. C:barLabels())
end)

test("sleep timer: resting long after the bag was put down isn't sleeping", function(W)
    local C = sleeper(W)
    C:buff("Well-Rested", { id = WELL_RESTED, duration = 4800, remaining = 3000, stacks = 1 })
    C:login()
    C.items[BAG].cd = { start = C.now, dur = 3600 }
    C:advance(700, 10)
    C.resting = true
    C:fire("PLAYER_UPDATE_RESTING")
    C:advance(1)
    W.no(sleepBar(C), "an inn, not the bag: " .. C:barLabels())
end)

test("the bag's buff is learned when its name isn't known", function(W)
    local C = sleeper(W)
    C:login()
    useBag(C)
    C:advance(5)
    C:buff("Snoozing", { id = 1234, duration = 0 })
    C:advance(1)
    W.ok(C:said("learned the sleeping bag buff: Snoozing"), "learned")
    W.ok(C.env.BuffSentinelGlobal.extra.sleep.Snoozing, "saved")
end)

test("tracking: off is a missing bar that turns it on; on is fine", function(W)
    local C = W.new{ class = "WARRIOR", level = 60 }
    C:learn("Find Minerals", 2580)
    C.tracking = { { name = "Find Minerals", active = false, texture = 136025 } }
    C:login()
    W.ok(C:bar("Find Minerals"), "bars: " .. C:barLabels())
    W.eq(C:click("Find Minerals"), "spell", "click")
    W.eq(C.casts[1], "Find Minerals", "cast")
    C.tracking[1].active = true
    C:fire("MINIMAP_UPDATE_TRACKING")
    C:advance(1)
    W.no(C:bar("Find Minerals"), "on: " .. C:barLabels())
end)

test("the buff you had last is the one a click casts, also after a relog", function(W)
    local function armors(C)
        C:learn("Frost Armor", 168)
        C:learn("Ice Armor", 7302)
        return C
    end
    local C = armors(W.new{ class = "MAGE", level = 60 })
    C:login()
    W.ok(C:bar("Frost Armor / Ice Armor"), "both named: " .. C:barLabels())
    W.eq(C:click("Frost Armor / Ice Armor"), nil, "not clear which: no click")
    C:buff("Ice Armor", { id = 7302, duration = 1800 })
    C:advance(1)
    C:unbuff("Ice Armor")
    C:advance(1)
    W.ok(C:bar("Ice Armor"), "named after it: " .. C:barLabels())
    W.eq(C:click("Ice Armor"), "spell", "click")
    W.eq(C.casts[1], "Ice Armor", "cast")
    local C2 = armors(W.relog(C, 60))
    C2:login()
    W.eq(C2:click("Frost Armor / Ice Armor"), "spell", "click after relog")
    W.eq(C2.casts[1], "Ice Armor", "remembered")
end)

test("Argent Dawn Commission: only in its places, a click equips it", function(W)
    local C = W.new{ class = "WARRIOR", level = 60 }
    C:item(12846, "Argent Dawn Commission")
    C:login()
    W.no(C:bar("Argent Dawn"), "not out here: " .. C:barLabels())
    C:enterInstance("party", 329, "Stratholme")
    C:advance(6)
    local b = W.ok(C:bar("Argent Dawn Commission"), "in Stratholme: " .. C:barLabels())
    W.eq(b.time, "equip it", "time text")
    W.eq(C:click("Argent Dawn Commission"), "item", "click")
    W.eq(C.used[1], "item:12846", "equips it")
end)

test("Magical Awareness: dungeons only, not raids (old saves move over)", function(W)
    local C = W.new{ class = "WARRIOR", level = 60 }
    C:item(281371, "Elemental Attractor")
    C:login()
    C:enterInstance("raid", 409, "Molten Core")
    C:advance(6)
    W.no(C:bar("Magical Awareness"), "not in a raid: " .. C:barLabels())
    C:enterInstance("party", 329, "Stratholme")
    C:advance(6)
    W.ok(C:bar("Magical Awareness"), "in a dungeon: " .. C:barLabels())
    -- settings saved before: still on the old default "instances" -> moved
    local saved = C:saved()
    saved.db.mode_attractor, saved.db.defaultsVersion = "instances", 2
    saved.db.mode_fort = "instances"
    local C2 = W.new{ class = "WARRIOR", level = 60, saved = saved, time = C:time() }
    C2:login()
    W.eq(C2.env.BuffSentinelDB.mode_attractor, "dungeons", "moved to the new default")
    W.eq(C2.env.BuffSentinelDB.mode_fort, "instances", "other groups untouched")
end)

test("/bsent here limits a group to the dungeon you're in", function(W)
    local C = W.new{ class = "WARRIOR", level = 60 }
    C:item(281371, "Elemental Attractor")
    C:login()
    C:enterInstance("party", 329, "Stratholme")
    C:advance(6)
    W.ok(C:bar("Magical Awareness"), "every dungeon at first: " .. C:barLabels())
    C:slash("here attractor")
    W.ok(C:said("will be tracked in Stratholme"), "said")
    C:enterInstance("party", 289, "Scholomance")
    C:advance(6)
    W.no(C:bar("Magical Awareness"), "not in Scholomance: " .. C:barLabels())
    C:enterInstance("party", 329, "Stratholme")
    C:advance(6)
    W.ok(C:bar("Magical Awareness"), "back in Stratholme: " .. C:barLabels())
end)

test("ready check: whispers the giver when set to", function(W)
    local C = W.new{ class = "WARRIOR", level = 60 }
    C.group = { { class = "PRIEST", name = "Priesty" } }
    C:login()
    C:enterInstance("party", 329, "Stratholme")
    C:advance(9)
    C:fire("READY_CHECK")
    W.eq(#C.whispers, 0, "only on click by default")
    C:slash("whisper readycheck")
    C:fire("READY_CHECK")
    W.eq(#C.whispers, 1, "whispered")
    W.eq(C.whispers[1].target, "Priesty", "the priest")
    W.ok(C:said("whispered Priesty for buffs."), "said")
end)

test("status lists what is tracked", function(W)
    local C = W.new{ class = "MAGE", level = 60 }
    C:learn("Frost Armor", 168)
    C:login()
    C:slash("status")
    W.ok(C:said("class MAGE"), "class")
    W.ok(C:said("Mage armor [magearmor] mode always: on, not up"), "a group")
end)

return T
