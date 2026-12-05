-- Buff Sentinel: don't leave a Tarnished Undermine Real behind (WoW Forever).
-- Two warnings:
--  * a loot window that had a Real closes while the Real is still in it
--    (bags full, closed too fast, ...);
--  * you kill a boss that can drop one and don't loot it: a reminder after
--    15 seconds (held while you're in combat, dead or zoning).
local _, ns = ...
local Readable, Num, Print = ns.Readable, ns.Num, ns.Print

local R = {}
ns.Reals = R

R.ITEM = 226404
R.NAME = "Tarnished Undermine Real"

-- Bosses that drop it (from AtlasLoot Forever's changelog, which takes them
-- from Wowhead Forever). Lower case is matched; English names only.
local BOSSES = {
    -- The Temple of Atal'Hakkar
    "Atal'alarion", "Avatar of Hakkar", "Jammal'an the Prophet", "Dreamscythe", "Morphaz", "Shade of Eranikus",
    -- Blackrock Depths
    "Lord Incendius", "Golem Lord Argelmach", "Magmus", "Emperor Dagran Thaurissan",
    -- Lower Blackrock Spire
    "Highlord Omokk", "Shadow Hunter Vosh'gajin", "War Master Voone", "Mother Smolderweb", "Urok Doomhowl",
    "Halycon", "Gizrul the Slavener", "Overlord Wyrmthalak",
    -- Upper Blackrock Spire
    "Pyroguard Emberseer", "Warchief Rend Blackhand", "General Drakkisath",
    -- Scholomance
    "Kirtonos the Herald", "Jandice Barov", "Rattlegore", "Ras Frostwhisper", "Instructor Malicia",
    "Doctor Theolen Krastinov", "Lorekeeper Polkelt", "The Ravenian", "Lord Alexei Barov", "Lady Illucia Barov",
    "Darkmaster Gandling",
    -- Stratholme
    "The Unforgiven", "Timmy the Cruel", "Malor the Zealous", "Archivist Galford", "Balnazzar",
    "Magistrate Barthilas", "Baroness Anastari", "Maleki the Pallid", "Ramstein the Gorger", "Baron Rivendare",
}
local isBoss = {} -- lower case -> the name as written above
for _, n in ipairs(BOSSES) do isBoss[n:lower()] = n end

local REMIND_AFTER = 15 -- seconds after the kill
local RETRY = 5         -- while the reminder has to wait (combat, dead, zoning)
local GIVE_UP = 180     -- seconds after the kill: forget it

local pending = {}  -- lower-case boss name -> { name, guid, at, count }
local seenKill = {} -- lower-case boss name -> true (this instance: one reminder per boss)
local lootReals = {} -- loot slot -> corpse GUID (or true) while the open loot window has a Real in it
local lootCountAtOpen -- Reals in your bags when that loot window opened
local killedGUID = {} -- corpse GUID -> lower-case boss name (bosses killed this instance)
local lastKill        -- { key, at }: the boss killed last

local function On() return ns.db and ns.db.realWarn end

---------------------------------------------------------------------------
-- One Real per boss per day: a boss you've had one from today won't drop
-- another until the daily reset, so it gets no reminder. Kept per character
-- in BuffSentinelDB.realsToday: lower-case boss name -> time() of the reset.
---------------------------------------------------------------------------
local function NextReset()
    if GetQuestResetTime then
        local ok, sec = pcall(GetQuestResetTime)
        sec = ok and Num(sec)
        if sec and sec > 0 and sec <= 86400 then return time() + sec end
    end
    local now = time()
    return now - now % 86400 + 86400 -- (unknown: next midnight UTC)
end

local function DoneToday(key)
    local t = ns.db.realsToday[key]
    return t and t > time() or false
end

local function MarkLooted(key)
    if not key or not isBoss[key] then return end
    ns.db.realsToday[key] = NextReset()
    pending[key] = nil
end

-- the boss a Real just looted came from: its corpse, else the boss killed last (within 3 min)
local function BossFor(guid)
    if type(guid) == "string" and killedGUID[guid] then return killedGUID[guid] end
    if lastKill and GetTime() - lastKill.at <= GIVE_UP then return lastKill.key end
    return nil
end

local function InInstance()
    local ok, _, itype = pcall(IsInInstance)
    return ok and Readable(itype) and (itype == "party" or itype == "raid")
end

local function IsDead(u)
    local ok, dead = pcall(UnitIsDeadOrGhost, u)
    return ok and Readable(dead) and dead and true or false
end

local function SafeGUID(u)
    local ok, guid = pcall(UnitGUID, u)
    return ok and Readable(guid) and guid or nil
end

local function RealCount()
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not fn then return nil end
    local ok, n = pcall(fn, R.ITEM)
    return ok and Num(n) or nil
end

-- Does the corpse still have loot for you? true / false, nil = can't tell
local function HasLoot(guid)
    if not (guid and CanLootUnit) then return nil end
    local ok, has = pcall(CanLootUnit, guid)
    if ok and Readable(has) then return has and true or false end
    return nil
end

local function IsRealSlot(slot)
    if GetLootSlotLink then
        local ok, link = pcall(GetLootSlotLink, slot)
        if ok and Readable(link) and type(link) == "string" and tonumber(link:match("item:(%d+)")) == R.ITEM then
            return true
        end
    end
    if GetLootSlotInfo then
        local ok, _, name = pcall(GetLootSlotInfo, slot)
        if ok and Readable(name) and type(name) == "string" and name:lower():find("undermine real", 1, true) then
            return true
        end
    end
    return false
end

local function NumLoot()
    local ok, n = pcall(GetNumLootItems)
    return ok and Num(n) or 0
end

-- the corpses the open loot window comes from
local function LootSources()
    local t = {}
    if not GetLootSourceInfo then return t end
    for i = 1, NumLoot() do
        local ok, guid = pcall(GetLootSourceInfo, i)
        if ok and Readable(guid) and type(guid) == "string" then t[guid] = true end
    end
    return t
end

local function Remind(key)
    local p = pending[key]
    if not p or not On() then pending[key] = nil return end
    if GetTime() - p.at > GIVE_UP then pending[key] = nil return end
    -- looted already (a Real more in your bags, or nothing left on the corpse)
    local count = RealCount()
    if count and p.count and count > p.count then MarkLooted(key) return end
    if DoneToday(key) then pending[key] = nil return end
    if HasLoot(p.guid) == false then pending[key] = nil return end
    if InCombatLockdown() or ns.zoning or IsDead("player") then
        C_Timer.After(RETRY, function() pcall(Remind, key) end)
        return
    end
    pending[key] = nil
    ns.Warn(string.format("Loot %s: it can drop a %s!", p.name, R.NAME))
end

local function BossKilled(name, guid)
    if not On() or type(name) ~= "string" then return end
    local key = name:lower()
    if not isBoss[key] then return end
    if guid then killedGUID[guid] = key end
    if seenKill[key] then return end
    seenKill[key] = true
    lastKill = { key = key, at = GetTime() }
    if DoneToday(key) then return end -- (had its Real today: it won't drop another)
    pending[key] = { name = name, guid = guid, at = GetTime(), count = RealCount() }
    C_Timer.After(REMIND_AFTER, function()
        local ok, err = pcall(Remind, key)
        if not ok then Print("|cffff5555error (Undermine Real):|r " .. tostring(err)) end
    end)
end

-- A dead boss you're looking at (target, focus, mouseover, boss frames): it was killed.
local UNITS = { "target", "focus", "mouseover", "boss1", "boss2", "boss3", "boss4", "boss5" }
local function CheckUnits()
    if not On() or not InInstance() then return end
    for _, u in ipairs(UNITS) do
        local ok, exists = pcall(UnitExists, u)
        if ok and Readable(exists) and exists and IsDead(u) then
            local ok2, name = pcall(UnitName, u)
            if ok2 and Readable(name) then BossKilled(name, SafeGUID(u)) end
        end
    end
end

-- The boss's corpse, if one of those units is it (for a kill reported by name only).
local function FindGUID(name)
    for _, u in ipairs(UNITS) do
        local ok, n = pcall(UnitName, u)
        if ok and Readable(n) and n == name then return SafeGUID(u) end
    end
    return nil
end

local function OnLootOpened()
    wipe(lootReals)
    lootCountAtOpen = RealCount()
    for i = 1, NumLoot() do
        if IsRealSlot(i) then
            local guid
            if GetLootSourceInfo then
                local ok, g = pcall(GetLootSourceInfo, i)
                if ok and Readable(g) and type(g) == "string" then guid = g end
            end
            lootReals[i] = guid or true
        end
    end
    -- the corpse was looked at: its reminder isn't needed any more (a boss
    -- whose corpse isn't known: any loot window counts)
    local src = LootSources()
    for key, p in pairs(pending) do
        if not p.guid or not next(src) or src[p.guid] then pending[key] = nil end
    end
end

local function OnLootClosed()
    local left, before = next(lootReals) ~= nil, lootCountAtOpen
    wipe(lootReals)
    if not left or not On() then return end
    -- (a second later: with auto loot the slot can still read as full while
    -- the Real is on its way to your bags)
    C_Timer.After(1, function()
        local now = RealCount()
        if now and before and now > before then return end
        ns.Warn(R.NAME .. " left in the loot! Loot it again (bags full?)")
    end)
end

-- /bsent status: the bosses you've had a Real from today.
function R.Report()
    local d = ns.db
    if not (d and d.realWarn and d.realsToday) then return end
    local now, names, reset = time(), {}, nil
    for k, t in pairs(d.realsToday) do
        if type(t) == "number" and t > now then
            names[#names + 1] = isBoss[k] or k
            reset = reset and math.min(reset, t) or t
        end
    end
    if #names == 0 then
        Print("Undermine Real: no boss looted today.")
        return
    end
    table.sort(names)
    Print(string.format("Undermine Real looted today (%d): %s. Resets in %s.", #names,
        table.concat(names, ", "), ns.FormatTime(reset - now)))
end

function R.Init()
    local d = ns.db
    if d.realWarn == nil then d.realWarn = ns.DEFAULTS.realWarn end
    d.realsToday = type(d.realsToday) == "table" and d.realsToday or {}
    local now = time()
    for k, t in pairs(d.realsToday) do
        if type(t) ~= "number" or t <= now then d.realsToday[k] = nil end -- (past the reset: forget it)
    end
    local f = CreateFrame("Frame")
    for _, e in ipairs({ "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED", "ENCOUNTER_END",
                         "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
                         "INSTANCE_ENCOUNTER_ENGAGE_UNIT", "PLAYER_ENTERING_WORLD" }) do
        pcall(f.RegisterEvent, f, e)
    end
    f:SetScript("OnEvent", function(_, event, a1, a2, _, _, a5)
        local ok, err = pcall(function()
            if event == "LOOT_OPENED" then
                OnLootOpened()
            elseif event == "LOOT_SLOT_CLEARED" then
                local slot = Num(a1)
                local src = slot and lootReals[slot]
                if src then
                    lootReals[slot] = nil
                    -- a Real taken: that boss is done for today, once it's in your
                    -- bags (in a group someone else may have taken it)
                    local key, before = BossFor(src), lootCountAtOpen
                    if key then
                        C_Timer.After(1, function()
                            local now = RealCount()
                            if not (now and before) or now > before then MarkLooted(key) end
                        end)
                    end
                end
            elseif event == "LOOT_CLOSED" then
                OnLootClosed()
            elseif event == "ENCOUNTER_END" then
                -- (encounterID, encounterName, difficultyID, groupSize, success)
                if Num(a5) == 1 and Readable(a2) and type(a2) == "string" then BossKilled(a2, FindGUID(a2)) end
            elseif event == "PLAYER_ENTERING_WORLD" then
                -- a new instance (or the same one after a loading screen): start over
                if not InInstance() then wipe(seenKill) wipe(pending) wipe(killedGUID) lastKill = nil end
            else
                CheckUnits()
            end
        end)
        if not ok then Print("|cffff5555error (Undermine Real):|r " .. tostring(err)) end
    end)
end
