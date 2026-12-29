-- Buff Sentinel: the Cozy Sleeping Bag. Its spell, learning its buff, and the
-- sleep timer: how long you've slept and when Well-Rested's next stack (or, at
-- the cap, its refresh) comes: a minute each. Also /bsent castlog.
local _, ns = ...
local Readable, Num, FormatTime = ns.Readable, ns.Num, ns.FormatTime

local Sleep = {}
ns.Sleep = Sleep

local sleep       -- active sleeping session { start, lastGainAt, resumed, done }
                  -- (done: at the cap with its time renewed, nothing left to wait for)
local inBag = false -- the "Resting" buff is on you: you're lying in the bag
local bagSnapshot -- buff names on you when the bag was used (to learn its buff)

local function LoadBagSpell()
    if ns.bagSpellName then return end
    local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if not fn then return end
    local ok, name, id = pcall(fn, ns.SLEEPING_BAG_ITEM)
    if ok and Readable(name) and type(name) == "string" then
        ns.bagSpellName = name
        ns.bagSpellID = Num(id)
    elseif C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, ns.SLEEPING_BAG_ITEM)
    end
end
Sleep.LoadBagSpell = LoadBagSpell

-- the bag's item info came in (GET_ITEM_INFO_RECEIVED)
function Sleep.OnItemInfo(itemID)
    if itemID == ns.SLEEPING_BAG_ITEM and not ns.bagSpellName then LoadBagSpell() end
end

local function IsBagSpell(spellID)
    spellID = Num(spellID)
    if not spellID then return false end
    if ns.bagSpellID and spellID == ns.bagSpellID then return true end
    if ns.ItemCount(ns.SLEEPING_BAG_ITEM) == 0 then return false end -- (no bag: not worth looking up)
    LoadBagSpell()
    if ns.bagSpellID and spellID == ns.bagSpellID then return true end
    if ns.bagSpellName and C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        local n = ok and type(info) == "table" and info.name
        if Readable(n) and n == ns.bagSpellName then return true end
    end
    return false
end

-- not sleeping (any more)
function Sleep.Stop() sleep = nil end

-- the session while you sleep (truthy), else nil
function Sleep.Active() return sleep end

-- Was the bag put down in the last 10 minutes (seen being used, or its
-- cooldown started then)? Without that, resting or the buff turning up
-- (hearthing to an inn, zoning) isn't you lying down in it.
local function BagPlacedRecently(now)
    if ns.bagUsedAt and now - ns.bagUsedAt >= 0 and now - ns.bagUsedAt < 600 then return true end
    local placed = ns.ItemCooldownStart(ns.SLEEPING_BAG_ITEM)
    return placed and now - placed >= 0 and now - placed < 600 or false
end

-- A new stack of the sleeping bag buff (full: at the cap now).
local function OnSleepStack(now, full)
    -- (no session: already asleep before a /reload, or the bag wasn't seen being used)
    if not sleep then sleep = { start = now, resumed = true } end
    sleep.lastGainAt = now
    sleep.done = full
end

-- The scan found the sleeping bag's buff (f: what it found; wasHas,
-- prevStacks: before this scan; renewed: its end time moved up; seenBefore:
-- not the first scan).
function Sleep.OnBuff(f, wasHas, prevStacks, renewed, now, seenBefore)
    local resting = inBag or ns.IsResting()
    if sleep and not resting then
        sleep = nil -- out of a rested area: not sleeping, whatever the buff does
    end
    if not (seenBefore and ns.db.sleepTimer and resting) then return end
    local full = (f.stacks or 0) >= ns.SLEEP_MAX_STACKS
    if not wasHas and not sleep then
        -- the buff just appeared: you lay down (works even when using
        -- the bag isn't seen, e.g. when it's clicked as a placed object),
        -- but only if the bag was put down just now: after a hearth or
        -- a loading screen the buff list is resent and it looks "new"
        if BagPlacedRecently(now) then sleep = { start = now, done = full } end
    elseif (f.stacks or 0) > prevStacks or not wasHas then
        -- (Well-Rested gains stacks while you sleep: the count is the signal;
        -- its timer refreshing with each stack isn't counted twice)
        OnSleepStack(now, full)
    elseif sleep and full and renewed then
        sleep.done = true -- (no more stacks at the cap: the new end time is the signal)
    end
end

-- The scan didn't find the bag's buff: not sleeping, unless you're lying in
-- the bag waiting for the first stack.
function Sleep.OnNoBuff()
    if not inBag then sleep = nil end
end

-- The scan saw (or didn't see) the "Resting" buff: the minute runs from when
-- it turns up, not from when the bag was put down.
function Sleep.OnInBag(on, now, seenBefore)
    if on and not inBag and seenBefore and ns.db.sleepTimer and (sleep or BagPlacedRecently(now)) then
        sleep = { start = now }
    elseif inBag and not on then
        sleep = nil -- you got up
    end
    inBag = on
end

-- You started or stopped resting (PLAYER_UPDATE_RESTING).
function Sleep.OnRestingChanged()
    if inBag then return end -- (the "Resting" buff says it better)
    if not ns.IsResting() then
        sleep = nil
    elseif ns.db.sleepTimer and not sleep then
        -- you start resting within 10 minutes of putting the bag down (its
        -- cooldown starts then): that's lying down in it
        if BagPlacedRecently(GetTime()) then
            sleep = { start = GetTime() }
        end
    end
end

local function CurrentBuffNames()
    local names = {}
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return names end
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or type(a) ~= "table" then break end
        if Readable(a.name) and type(a.name) == "string" then names[a.name] = true end
    end
    return names
end

local function OnBagUsed()
    local now = GetTime()
    if sleep and not sleep.resumed and now - sleep.start < 3 then return end -- (channel start + succeeded)
    ns.bagUsedAt = now
    bagSnapshot = CurrentBuffNames()
    if ns.db.sleepTimer then
        sleep = { start = now }
    end
    ns.Scan.MarkDirty()
end

-- a spell you cast (UNIT_SPELLCAST_SUCCEEDED / _CHANNEL_START): the bag?
function Sleep.OnCast(spellID)
    if IsBagSpell(spellID) then OnBagUsed() end
end

---------------------------------------------------------------------------
-- Learning the bag's buff: a new buff that turns up right after you used
-- the bag (and isn't one of the known buffs) is it.
---------------------------------------------------------------------------
-- your buffs when you used the bag (name -> true), for 10 minutes; else nil
function Sleep.Snapshot(now)
    if bagSnapshot and ns.bagUsedAt and now - ns.bagUsedAt > 600 then bagSnapshot = nil end
    return bagSnapshot
end

-- After a scan: candidates = the new buffs that could be the bag's (nil = none);
-- haveIt = the bag's buff (as known) was found.
function Sleep.LearnBuff(candidates, haveIt)
    if candidates and #candidates == 1 and not haveIt then
        local name = candidates[1]
        local g = ns.g
        g.extra.sleep = g.extra.sleep or {}
        g.extra.sleep[name] = true
        bagSnapshot = nil
        ns.RebuildTracked()
        ns.Print(string.format("learned the sleeping bag buff: |cffffff00%s|r. (Wrong? /bsent remove sleep %s)", name, name))
    end
    if haveIt then bagSnapshot = nil end
end

---------------------------------------------------------------------------
-- The bar while you sleep
---------------------------------------------------------------------------
function Sleep.Entry(now, cat)
    local s = ns.state.sleep
    local stacks = (s.has and s.stacks) or 0
    local max, wait = ns.SLEEP_MAX_STACKS, ns.SLEEP_STACK_TIME
    local label = string.format("Sleeping %s", FormatTime(now - sleep.start))
    if stacks > 0 then label = label .. string.format(" - %d/%d stacks", stacks, max) end
    local e = { kind = "sleeping", label = label, icon = ns.ItemIcon(ns.SLEEPING_BAG_ITEM) or cat.icon, sort = 0 }
    if stacks >= max and sleep.done then
        e.timeText, e.progress = "done", 1 -- all stacks, full time: you can get up
        return e
    end
    -- (at the cap the same minute renews Well-Rested's time)
    local what = stacks >= max and "refresh" or "next"
    local base = sleep.lastGainAt or sleep.start
    local left = base + wait - now
    e.timeText = left > 0 and (what .. " " .. FormatTime(left)) or (what .. " soon")
    e.progress = math.min(1, (now - base) / wait)
    e.anim = { up = true, start = base, dur = wait }
    return e
end

-- the line in /bsent status
function Sleep.Status(now)
    ns.Print(string.format("sleep: %s (resting: %s, in the bag: %s), a stack every %s",
        sleep and ("asleep " .. FormatTime(now - sleep.start)) or "not sleeping", tostring(ns.IsResting()),
        tostring(inBag), FormatTime(ns.SLEEP_STACK_TIME)))
end

---------------------------------------------------------------------------
-- /bsent castlog: for 2 minutes, print what happens around the sleeping bag
-- (your casts, buffs gained/lost with stacks, resting, the bag's cooldown,
-- moving), to find the moment you actually lie down in it.
---------------------------------------------------------------------------
local logFrame = CreateFrame("Frame")
local logStart, logBuffs, logCd, logToken

local function Log(msg)
    print(string.format("|cff33ff99[BW %5.1fs]|r %s", GetTime() - logStart, msg))
end

local function SpellText(id)
    id = Num(id)
    local n
    if id and C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, id)
        if ok and type(info) == "table" and Readable(info.name) then n = info.name end
    end
    return string.format("%s (spell %s)", tostring(n or "?"), tostring(id or "?"))
end

local function BuffStacks()
    local t = {}
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or type(a) ~= "table" then break end
        if Readable(a.name) and type(a.name) == "string" then t[a.name] = Num(a.applications) or 0 end
    end
    return t
end

local LOG_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_AURA",
    "PLAYER_UPDATE_RESTING", "BAG_UPDATE_COOLDOWN", "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING" }

local function StopLog()
    if not logStart then return end
    logFrame:UnregisterAllEvents()
    Log("log stopped. Paste these lines to have the sleep start detected from them.")
    logStart, logToken = nil, nil
end

logFrame:SetScript("OnEvent", function(_, event, unit, _, spellID)
    local ok, err = pcall(function()
        if event:find("^UNIT_SPELLCAST") then
            if unit == "player" then Log((event:gsub("UNIT_SPELLCAST_", "cast ")) .. ": " .. SpellText(spellID)) end
        elseif event == "UNIT_AURA" then
            if unit ~= "player" then return end
            local now = BuffStacks()
            for n, st in pairs(now) do
                if logBuffs[n] == nil then Log("+ buff " .. n .. (st > 0 and (" (" .. st .. " stacks)") or ""))
                elseif logBuffs[n] ~= st then Log("  " .. n .. " stacks " .. logBuffs[n] .. " -> " .. st) end
            end
            for n in pairs(logBuffs) do
                if now[n] == nil then Log("- buff " .. n) end
            end
            logBuffs = now
        elseif event == "PLAYER_UPDATE_RESTING" then
            Log("resting: " .. tostring(ns.IsResting()))
        elseif event == "BAG_UPDATE_COOLDOWN" then
            local s = ns.ItemCooldownStart(ns.SLEEPING_BAG_ITEM)
            if s ~= logCd then
                logCd = s
                Log(s and "sleeping bag cooldown started" or "sleeping bag ready")
            end
        elseif event == "PLAYER_STARTED_MOVING" then
            Log("moving")
        elseif event == "PLAYER_STOPPED_MOVING" then
            Log("stopped moving")
        end
    end)
    if not ok then print("Buff Sentinel castlog error: " .. tostring(err)) end
end)

-- Toggles the log; returns true when it started.
function ns.ToggleCastLog()
    if logStart then StopLog() return false end
    logStart = GetTime()
    logBuffs = BuffStacks()
    logCd = ns.ItemCooldownStart(ns.SLEEPING_BAG_ITEM)
    for _, e in ipairs(LOG_EVENTS) do
        if e:find("^UNIT_") and logFrame.RegisterUnitEvent then
            pcall(logFrame.RegisterUnitEvent, logFrame, e, "player")
        else
            pcall(logFrame.RegisterEvent, logFrame, e)
        end
    end
    Log(string.format("log started (2 min). resting: %s, bag: %s, Well-Rested stacks: %s",
        tostring(ns.IsResting()), logCd and "on cooldown" or "ready",
        tostring(logBuffs["Well-Rested"] or "none")))
    local token = {}
    logToken = token
    C_Timer.After(120, function() if logToken == token then StopLog() end end)
    return true
end
