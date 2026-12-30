-- Buff Sentinel: which buff groups apply to you, and reading your buffs into
-- `ns.state` (group key -> { has, expires, permanent, maxTime, icon, name,
-- stacks, ... }). Core.lua decides what to show and warn about from that.
local _, ns = ...
local Readable, Num, Print, FormatTime = ns.Readable, ns.Num, ns.Print, ns.FormatTime
local Sleep = ns.Sleep

local Scan = {}
ns.Scan = Scan

local state = {}        -- group key -> what the last scan found (weapons: Core.lua's wstate)
local nameToCat = {}    -- lower-case buff name -> group key (this class's groups)
local idToCat = {}      -- buff spell ID -> group key (ids fields and IDs you added)
local anyName = {}      -- lower-case names of every group for every class (never learned as the bag's buff)
local containsList = {} -- { part, key }: name parts (the `contains` field), checked after exact names
local knownNames = {}   -- self groups: the names of theirs you know as spells
local tracked = {}      -- groups that apply to you now (class + known spell)
local scanDirty, lastScan, scannedOnce = true, 0, false
ns.state = state
for _, cat in ipairs(ns.CATEGORIES) do state[cat.key] = {} end

-- Do you know this spell as a castable (non-passive) spell?
local function KnowsSpell(name)
    if not (C_Spell and C_Spell.GetSpellInfo) then return false end
    local ok, info = pcall(C_Spell.GetSpellInfo, name)
    if not ok or type(info) ~= "table" then return false end
    local id = Num(info.spellID)
    if not id then return false end
    local known
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok2, k = pcall(C_SpellBook.IsSpellKnown, id)
        if ok2 and Readable(k) then known = k end
    end
    if known == nil and IsSpellKnown then
        local ok2, k = pcall(IsSpellKnown, id)
        if ok2 and Readable(k) then known = k end
    end
    -- granted spells can read as not known; a spellbook slot counts too
    if not known and C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell then
        local ok2, slot = pcall(C_SpellBook.FindSpellBookSlotForSpell, id, false, false, false)
        if ok2 and Readable(slot) and slot then known = true end
    end
    if not known then return false end
    local passive
    if C_Spell.IsSpellPassive then
        local ok2, p = pcall(C_Spell.IsSpellPassive, id)
        if ok2 and Readable(p) then passive = p end
    end
    return passive ~= true
end

local knowsCache = {} -- spell name -> true/false (cleared when your spells change, in RebuildTracked)
local function KnowsSpellCached(name) -- (also Scan.Knows)
    local v = knowsCache[name]
    if v == nil then
        v = KnowsSpell(name) and true or false
        -- (in combat spell info can be hidden: a "no" then isn't kept)
        if v or not InCombatLockdown() then knowsCache[name] = v end
    end
    return v
end

-- Is this buff ticked in the Buff list? (stored only when unticked: new buffs are on)
function ns.NameKey(cat, name) return cat.key .. ":" .. name end
function ns.NameOn(cat, name)
    local db = ns.db
    return not (db and db.buffOn and db.buffOn[ns.NameKey(cat, name)] == false)
end

-- Which groups apply to you (class, known spells), and the name/ID lookups.
-- In combat spell info can be hidden: a rebuild then would see none of your
-- spells and drop your own buffs (armors, Aspects ...) until the next one. So
-- in combat the last list stays and the rebuild runs when the fight is over
-- (at login there's no list yet: it's built now, and again after combat).
local rebuildAfterCombat = false
function ns.RebuildTracked()
    if InCombatLockdown() and next(tracked) then
        rebuildAfterCombat = true
        return
    end
    rebuildAfterCombat = InCombatLockdown() and true or false
    wipe(tracked)
    wipe(nameToCat)
    wipe(idToCat)
    wipe(anyName)
    wipe(containsList)
    wipe(knownNames)
    wipe(knowsCache)
    for _, cat in ipairs(ns.CATEGORIES) do
        if ns.CategoryForClass(cat, ns.playerClass) then
            for _, part in ipairs(cat.contains or {}) do
                containsList[#containsList + 1] = { part:lower(), cat.key }
            end
        end
        for _, n in ipairs(cat.names or {}) do anyName[n:lower()] = true end
        for _, set in pairs(cat.nameSets or {}) do
            for _, n in ipairs(set) do anyName[n:lower()] = true end
        end
        if ns.CategoryForClass(cat, ns.playerClass) then
            for _, id in ipairs(cat.ids or {}) do idToCat[id] = cat.key end
            for v in pairs(ns.g.extra[cat.key] or {}) do
                if type(v) == "number" then idToCat[v] = cat.key end
            end
            -- the names ticked in the Buff list (all of them by default)
            local names = {}
            for _, n in ipairs(ns.CategoryNames(cat, ns.playerClass)) do
                if ns.NameOn(cat, n) then names[#names + 1] = n end
            end
            local on = true
            -- (learned: when you're the giver's class, only once you know it - a talent, or not yet trained)
            if cat.self or (cat.learned and cat.giver == ns.playerClass) then
                local known = {}
                for _, n in ipairs(names) do
                    if KnowsSpell(n) then known[#known + 1] = n end
                end
                knownNames[cat.key] = known
                on = #known > 0
            end
            tracked[cat.key] = on
            for _, n in ipairs(names) do nameToCat[n:lower()] = nameToCat[n:lower()] or cat.key end
            for v in pairs(ns.g.extra[cat.key] or {}) do
                if type(v) == "string" then
                    nameToCat[v:lower()] = cat.key
                    anyName[v:lower()] = true
                end
            end
        end
    end
    scanDirty = true
end

function ns.IsTracked(key) return tracked[key] end

-- Which group a buff belongs to: a listed spell ID, then exact name, then name
-- part. A spell ID learned from an earlier name match is only used when the
-- name can't be read (combat), so unticking a buff in the Buff list, or a
-- changed name list, takes effect even for buffs seen before.
local function KeyFor(name, id)
    local key = id and idToCat[id]
    if key then return key end
    if not name then return id and ns.g.learned[id] or nil end
    local lower = name:lower()
    key = nameToCat[lower]
    if key then return key end
    for _, c in ipairs(containsList) do
        if lower:find(c[1], 1, true) then return c[2] end
    end
    return nil
end

---------------------------------------------------------------------------
-- Reading your buffs
---------------------------------------------------------------------------
local meal -- the meal you're eating that gives Well Fed { at, seen (its Food / Drink buff was seen) }

-- a spell (or its buff) that gives Well Fed? Plain food and drinks don't.
local function IsMeal(id, name)
    if id and ns.MEAL_IDS[id] then return true end
    for _, m in ipairs(ns.MEAL_SPELLS) do
        if id == m or (name and name == ns.SpellName(m)) then return true end
    end
    return false
end

local function StartMeal(at)
    meal = { at = at }
    ns.eatStart, ns.eatFed = at, false
end

-- a spell you cast (UNIT_SPELLCAST_SUCCEEDED / _CHANNEL_START): a meal?
function Scan.OnCast(spellID)
    local id = Num(spellID)
    if not id then return end
    if IsMeal(id, ns.SpellName(id)) then
        StartMeal(GetTime())
        scanDirty = true
    end
end

local function ScanAuras(now)
    local found, complete = {}, true
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return found, false end
    local snapshot = Sleep.Snapshot(now) -- (your buffs when you used the sleeping bag, for 10 minutes)
    local candidates
    local seenAny = false
    local eating = {} -- the buffs you have while eating or drinking { start, gives (Well Fed) }
    local function AddEating(a, gives)
        local e, d = Num(a.expirationTime), Num(a.duration)
        eating[#eating + 1] = { start = (e and d and e > 0 and d > 0) and (e - d) or nil, gives = gives }
    end
    local inBag = false -- the "Resting" buff: lying in the sleeping bag
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok then complete = false break end -- (a read that fails is not "no more buffs")
        if type(a) ~= "table" then break end
        seenAny = true
        local name = Readable(a.name) and type(a.name) == "string" and a.name or nil
        local id = Num(a.spellId)
        if not name and not id then complete = false end
        local isRest = id == ns.RESTING_SPELL
        if isRest then inBag = true end -- (not the bag's own buff: never counted or learned as it)
        local key = not isRest and KeyFor(name, id) or nil
        local kcat = key and ns.CATEGORY_BY_KEY[key]
        local gives = IsMeal(id, name)
        if gives or (name and ns.EATING_NAMES[name:lower()]) then AddEating(a, gives) end
        if kcat and kcat.minDuration then
            -- too short to be the real thing (the eating buff before Well Fed): skip it
            local d = Num(a.duration)
            if d and d > 0 and d < kcat.minDuration then
                if key == "food" then AddEating(a, false) end
                key, kcat = nil, nil
            end
        end
        if key and state[key] and not (kcat or {}).weapon then
            -- remember the ID of a name match, so it still counts if only the ID is readable
            if id and name and not idToCat[id] then ns.g.learned[id] = key end
            local exp, dur = Num(a.expirationTime), Num(a.duration)
            local rem
            if exp then rem = (exp == 0) and math.huge or (exp - now) end
            local f = found[key]
            if not f or (rem and (not f.rem or rem > f.rem)) then
                found[key] = { rem = rem, exp = exp, dur = dur, name = name,
                               icon = Readable(a.icon) and a.icon or nil, stacks = Num(a.applications) }
            end
        elseif name and not isRest and snapshot and not snapshot[name] and not anyName[name:lower()] then
            -- a new, longer buff right after using the bag, not cast by someone
            -- else and not one of our known buffs: maybe the bag's own buff
            local dur = Num(a.duration)
            local src = Readable(a.sourceUnit) and a.sourceUnit or nil
            local fromOther = src and src ~= "player"
            if dur and (dur == 0 or dur >= 300) and not fromOther then
                candidates = candidates or {}
                candidates[#candidates + 1] = name
            end
        end
    end
    -- A meal lasts until its own Food / Drink buff goes (or a while, if that's never seen). Only a buff that
    -- began with the meal is its own: plain food eaten before or after it doesn't count.
    local onMeal = false
    for _, b in ipairs(eating) do
        if b.gives and (not meal or (b.start and b.start > meal.at + 2)) then StartMeal(b.start or now) end
        if meal and (not b.start or math.abs(b.start - meal.at) <= 2) then onMeal = true end
    end
    if meal then
        if onMeal then
            meal.seen = true
        elseif (complete and meal.seen) or now - meal.at > 30 then
            meal = nil
        end
    end
    if not meal then ns.eatStart, ns.eatFed = nil, false end
    -- In combat the game can hide your buffs from addons entirely: an empty list
    -- then means "can't see", not "no buffs". (Out of combat it's believed.)
    -- Right after a loading screen the list can also still be empty for a moment.
    if not seenAny and (InCombatLockdown() or now < ns.quietUntil) then complete = false end
    -- A second look by name, as HealKit does (C_UnitAuras.GetAuraDataBySpellName):
    -- a tracked buff the walk over your buff list didn't return still counts.
    if C_UnitAuras.GetAuraDataBySpellName then
        for _, cat in ipairs(ns.CATEGORIES) do
            if tracked[cat.key] and not cat.weapon and not found[cat.key] then
                local names = {}
                for _, n in ipairs(ns.CategoryNames(cat, ns.playerClass)) do
                    if ns.NameOn(cat, n) then names[#names + 1] = n end
                end
                for v in pairs(ns.g.extra[cat.key] or {}) do
                    if type(v) == "string" then names[#names + 1] = v end
                end
                for _, n in ipairs(names) do
                    local ok, a = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", n, "HELPFUL")
                    local d = ok and type(a) == "table" and Num(a.duration)
                    if d and d > 0 and cat.minDuration and d < cat.minDuration then a = nil end -- (too short)
                    -- a shared name whose spell ID belongs to another group (Nightfin Soup's
                    -- "Mana Regeneration" is food, not Mageblood): not this one
                    local aid = ok and type(a) == "table" and Num(a.spellId)
                    if aid and idToCat[aid] and idToCat[aid] ~= cat.key then a = nil end
                    if aid == ns.RESTING_SPELL then a = nil end
                    if ok and type(a) == "table" then
                        local exp, dur = Num(a.expirationTime), Num(a.duration)
                        local rem
                        if exp then rem = (exp == 0) and math.huge or (exp - now) end
                        found[cat.key] = { rem = rem, exp = exp, dur = dur, name = n,
                                           icon = Readable(a.icon) and a.icon or nil, stacks = Num(a.applications) }
                        ns.byNameOnly = ns.byNameOnly or {}
                        ns.byNameOnly[n] = true -- (for /bsent status: buffs the list walk missed)
                        break
                    end
                end
            end
        end
    end
    Sleep.LearnBuff(candidates, found.sleep ~= nil)
    return found, complete, inBag
end

-- Names of the minimap tracking types that are on (lower case). Tries the
-- modern C_Minimap API, the older globals, and finally the classic single
-- tracking icon compared to each spell's icon.
local function ActiveTracking(cat)
    local active = {}
    local numFn = (C_Minimap and C_Minimap.GetNumTrackingTypes) or GetNumTrackingTypes
    local infoFn = (C_Minimap and C_Minimap.GetTrackingInfo) or GetTrackingInfo
    if numFn and infoFn then
        local ok, n = pcall(numFn)
        n = ok and Num(n) or 0
        for i = 1, n do
            local ok2, a, _, c = pcall(infoFn, i)
            if ok2 then
                local name, on
                if type(a) == "table" then name, on = a.name, a.active else name, on = a, c end
                if Readable(name) and type(name) == "string" and Readable(on) and on then
                    active[name:lower()] = { icon = type(a) == "table" and Readable(a.texture) and a.texture or nil }
                end
            end
        end
    end
    if GetTrackingTexture and C_Spell and C_Spell.GetSpellTexture then
        local ok, tex = pcall(GetTrackingTexture)
        if ok and Readable(tex) and tex then
            for _, n in ipairs(ns.CategoryNames(cat, ns.playerClass)) do
                local ok2, icon = pcall(C_Spell.GetSpellTexture, n)
                if ok2 and Readable(icon) and icon and icon == tex then active[n:lower()] = { icon = tex } end
            end
        end
    end
    return active
end

-- Tracking groups: a tracking type that's on counts like a buff without a time limit.
local function AddTracking(found)
    for _, cat in ipairs(ns.CATEGORIES) do
        if cat.tracking and tracked[cat.key] and not found[cat.key] then
            local active = ActiveTracking(cat)
            for _, n in ipairs(ns.CategoryNames(cat, ns.playerClass)) do
                local hit = ns.NameOn(cat, n) and active[n:lower()]
                if hit then
                    found[cat.key] = { exp = 0, rem = math.huge, name = n, icon = hit.icon }
                    break
                end
            end
        end
    end
end

local function UpdateBuffState(now)
    local found, complete, inBag = ScanAuras(now)
    if inBag or complete then Sleep.OnInBag(inBag or false, now, scannedOnce) end
    -- blind: the game hid (some of) your buffs this time (combat). Buffs seen
    -- before stay up until their known end; nothing new is reported missing.
    ns.blind = not complete
    AddTracking(found)
    for _, cat in ipairs(ns.CATEGORIES) do
        if not cat.weapon then
            local s, f = state[cat.key], found[cat.key]
            if f then
                local wasHas, prevStacks = s.has, (s.has and s.stacks) or 0
                -- (its end time moved up: the buff was renewed)
                local renewed = wasHas and f.exp and s.expires and f.exp > s.expires + 1 or false
                if cat.key == "food" and (not wasHas or renewed) and ns.eatStart and not ns.eatFed and scannedOnce then
                    -- Well Fed just arrived (or was renewed) while eating: this meal is done
                    ns.eatFed = true
                end
                s.has = true
                if f.exp == 0 then
                    s.permanent, s.expires = true, nil
                elseif f.exp then
                    s.permanent, s.expires = false, f.exp
                elseif s.expires and s.expires <= now then
                    s.expires = nil -- end time hidden (combat) and the old one has passed: unknown
                end
                if f.dur and f.dur > 0 then s.maxTime = f.dur end
                s.icon = f.icon or s.icon
                s.name = f.name or s.name
                if f.name and (cat.self or cat.giver == ns.playerClass) and KnowsSpellCached(f.name) then
                    -- (remembered for the click on its bar: which of the group's spells to cast)
                    ns.db.lastBuff = ns.db.lastBuff or {}
                    ns.db.lastBuff[cat.key] = f.name
                end
                if f.stacks then s.stacks = f.stacks end
                if cat.key == "sleep" then Sleep.OnBuff(f, wasHas, prevStacks, renewed, now, scannedOnce) end
            elseif complete or not s.has or (s.expires and s.expires <= now) then
                s.has, s.expires, s.permanent, s.stacks = false, nil, nil, nil
                if cat.key == "sleep" then Sleep.OnNoBuff() end
            end
        end
    end
    scannedOnce = true
end

local function Remaining(s, now)
    if not s.has then return nil end
    if s.permanent then return math.huge end
    if s.expires then return math.max(0, s.expires - now) end
    return nil
end

function ns.ListAuras()
    if InCombatLockdown() then Print("buff names can be hidden in combat; try again out of combat.") end
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then Print("aura API not available.") return end
    local now = GetTime()
    Print("your buffs:")
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or type(a) ~= "table" then break end
        local name = Readable(a.name) and a.name or "(hidden)"
        local id = Num(a.spellId)
        local exp = Num(a.expirationTime)
        local key = KeyFor(Readable(a.name) and type(a.name) == "string" and a.name or nil, id)
        local rem = exp and (exp == 0 and "no time limit" or FormatTime(exp - now)) or "?"
        local stacks = Num(a.applications)
        if stacks and stacks > 1 then rem = rem .. ", " .. stacks .. " stacks" end
        local dur = Num(a.duration)
        if dur and dur > 0 then rem = rem .. " of " .. FormatTime(dur) end
        print(string.format("  %s (spell %s) - %s%s", name, tostring(id or "?"), rem,
            key and ("  |cff33ff99[" .. key .. "]|r") or ""))
    end
end

-- Read your buffs now (also before a warning that has to be up to date).
Scan.Update = UpdateBuffState

-- In the update loop: read your buffs when they changed, and every second.
-- (While zoning the buff list reads empty: the last state stays until it's back.)
function Scan.Refresh(now)
    if ns.zoning or not (scanDirty or now - lastScan >= 1) then return end
    scanDirty = false
    lastScan = now
    UpdateBuffState(now)
end

-- Something changed (UNIT_AURA, tracking, a zone): read again at the next update.
function Scan.MarkDirty() scanDirty = true end

-- After combat: the rebuild your spells changing during the fight waited for.
function Scan.AfterCombat()
    if rebuildAfterCombat then ns.RebuildTracked() end
end

-- seconds left on a group's buff (math.huge: no time limit), nil = not up or unknown
Scan.Remaining = Remaining

-- Do you know this spell? (cached until your spells change)
Scan.Knows = KnowsSpellCached

-- self groups: the names of theirs you know as spells
function Scan.KnownNames(key) return knownNames[key] end
