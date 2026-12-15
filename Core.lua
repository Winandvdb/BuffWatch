-- Buff Sentinel core: decides what matters right now (leveling, dungeon, raid),
-- warns before buffs run out (also after combat and after a death), builds the
-- list of bars, and runs the settings, the update loop and the game events.
-- The parts: Scan.lua reads your buffs, Sleep.lua the sleeping bag,
-- Whispers.lua your group's buff givers, Bars.lua draws the bars, Weapons.lua
-- reads weapon enchants, ProfCooldowns.lua and Reals.lua run on their own.
-- (Files reach each other through ns. Each takes what the files before it in
-- the TOC made when it loads; a file further down is reached when called.)
local _, ns = ...
local Readable, Num, Print, FormatTime = ns.Readable, ns.Num, ns.Print, ns.FormatTime
local W, Scan, Sleep, Whispers, Bars = ns.Weapons, ns.Scan, ns.Sleep, ns.Whispers, ns.Bars
local BW = ns.frame

ns.DEFAULTS = {
    warnMin        = 3,     -- minutes: warn when less than this remains
    chargeWarn     = 20,    -- poisons: warn when charges drop below this
    sound          = true,
    raidWarning    = true,  -- big center-screen text
    chat           = true,
    combatCheck    = true,  -- entering combat: warn about missing weapon enchants (and buffs in instances)
    quietInCombat  = true,  -- hold "running out" / "worn off" warnings until the fight ends
    instanceCheck  = true,  -- entering a dungeon/raid: list what's missing
    readyCheck     = true,  -- ready check: list what's missing or low
    showMissing    = true,  -- show a bar for buffs that are missing
    onlyWhenNeeded = true,  -- hide bars of buffs that are fine
    sleepTimer     = true,
    realWarn       = true,  -- Tarnished Undermine Real: left in the loot, or a boss that drops it not looted
    transmuteWarn  = "all", -- alchemy transmute off its long (shared) cooldown: "all" / "arcanite" / "off"
    transmuteHourWarn = true, -- the one-hour transmutes (Iron to Gold, Mithril to Truesilver) off cooldown
    profCdWarn     = true,  -- other profession cooldowns (Mooncloth, Salt Shaker, Dedicated Study) off cooldown
    clickable      = true,  -- click a bar to cast / use / apply what it's missing (out of combat)
    whisperMode    = "click", -- whisper the giver of a missing group buff: "click" / "readycheck" (click + ready checks) / "off"
    whisperText    = "Hi! Could I have %s, please? Thanks!", -- %s = the buffs asked for
    locked        = true,  -- unlocked = all bars shown so the frame can be placed
    scale          = 1,
    width          = 230,
    point          = { "CENTER", "UIParent", "CENTER", 0, -140 },
}
-- "mode_<key>" defaults are added per class at login

local db            -- this character's settings (BuffSentinelDB; also ns.db)
local g             -- shared by all characters (BuffSentinelGlobal; also ns.g): added names/IDs, learned IDs, sleep timings
local playerClass   -- (also ns.playerClass)
local state = ns.state -- group key -> { has, expires, ... } (Scan.lua) + had, lastRem, warnedLow (the warnings here)
local wstate = { mh = {}, oh = {} } -- weapon enchant warnings, per hand
local testMode, testStart = false, 0
local lastCombatWarn = 0
ns.quietUntil = 0

local Remaining, UpdateBuffState, KnowsSpellCached = Scan.Remaining, Scan.Update, Scan.Knows

---------------------------------------------------------------------------
-- Warnings
---------------------------------------------------------------------------
local function PlayWarnSound()
    if not db.sound then return end
    if SOUNDKIT and SOUNDKIT.RAID_WARNING then
        PlaySound(SOUNDKIT.RAID_WARNING, "Master")
    else
        PlaySound(8959, "Master")
    end
end

function ns.Warn(msg)
    if db.raidWarning and RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
    end
    if db.chat then Print("|cffff5555" .. msg .. "|r") end
    PlayWarnSound()
end

local IsDead = ns.IsDead

---------------------------------------------------------------------------
-- Game info (all guarded: a missing or secret value never breaks anything)
---------------------------------------------------------------------------
local ItemCount, ItemCooldown, ItemIcon, ItemName = ns.ItemCount, ns.ItemCooldown, ns.ItemIcon, ns.ItemName

-- the first of the group's items you carry, or nil
function ns.OwnedItem(cat)
    for _, id in ipairs(cat.items or {}) do
        if ItemCount(id) > 0 then return id end
    end
    return nil
end

local function CanGainXP()
    if IsXPUserDisabled then
        local ok, off = pcall(IsXPUserDisabled)
        if ok and Readable(off) and off then return false end
    end
    -- (a fixed cap: on Forever's modern client the expansion max-level APIs
    -- may not report Classic's 60)
    local lvl = Num(UnitLevel("player")) or 1
    return lvl < ns.MAX_LEVEL
end

local function GetContext()
    local ok, _, itype = pcall(IsInInstance)
    if not ok or not Readable(itype) then itype = nil end
    local instanceID
    if itype == "party" or itype == "raid" then
        local ok2, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
        instanceID = ok2 and Num(id) or nil
    end
    -- the zone map you're on (for groups limited to outdoor zones)
    local mapID
    if C_Map and C_Map.GetBestMapForUnit then
        local ok3, m = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = ok3 and Num(m) or nil
    end
    return { leveling = CanGainXP(), dungeon = itype == "party", raid = itype == "raid", instanceID = instanceID,
             mapID = mapID }
end
ns.GetContext = GetContext

local function ModeOn(mode, ctx)
    if mode == "always" then return true
    elseif mode == "leveling" then return ctx.leveling
    elseif mode == "leveling_instances" then return ctx.leveling or ctx.dungeon or ctx.raid
    elseif mode == "instances" then return ctx.dungeon or ctx.raid
    elseif mode == "raids" then return ctx.raid
    elseif mode == "world" then return not (ctx.dungeon or ctx.raid)
    end
    return false
end

local function CatOn(cat, ctx)
    if not ns.IsTracked(cat.key) then return false end
    if cat.weapon and ns.weaponOff then return false end
    -- limited to certain instances (the instances field, plus /bsent here)
    -- and/or outdoor zones (the zones field)? Any match counts.
    local fixed, mine, zones = cat.instances, g.instances[cat.key], cat.zones
    if (fixed and #fixed > 0) or (mine and next(mine)) or (zones and #zones > 0) then
        local id = ctx.instanceID
        local ok = id and mine and mine[id]
        if not ok and id and fixed then
            for _, v in ipairs(fixed) do if v == id then ok = true break end end
        end
        if not ok and zones and ctx.mapID and not id then
            for _, v in ipairs(zones) do if v == ctx.mapID then ok = true break end end
        end
        if not ok then return false end
    end
    return ModeOn(db["mode_" .. cat.key], ctx) and true or false
end
ns.CatOn = CatOn

-- Your group role ("TANK", "HEALER", "DAMAGER", "NONE"), or nil if unreadable.
local function PlayerRole()
    if not UnitGroupRolesAssigned then return nil end
    local ok, role = pcall(UnitGroupRolesAssigned, "player")
    if not ok or not Readable(role) or type(role) ~= "string" then return nil end
    return role
end

-- Is the buff worth reporting as missing right now?
local function MissingCounts(cat)
    if cat.items and not ns.OwnedItem(cat) then return false end
    if cat.manaOnly and not ns.MANA_CLASSES[playerClass] then return false end
    if cat.role and PlayerRole() ~= cat.role then return false end
    if cat.giver and not Whispers.GiverPresent(cat.giver, cat.giverParty) then return false end
    return true
end

-- What a missing group is called on its bar: the buff you had last ("Find
-- Minerals", "Blessing of Might"), else the spells of it you know, else the
-- group's name.
local function MissingLabel(cat, s)
    if s.name then return s.name end
    local known = Scan.KnownNames(cat.key)
    if known and #known > 0 then return table.concat(known, " / ", 1, math.min(#known, 2)) end
    return cat.label
end

local function MissingIcon(cat, s)
    if s.icon then return s.icon end
    local known = Scan.KnownNames(cat.key)
    return ns.SpellIcon(s.name or (known and known[1])) or cat.icon
end

---------------------------------------------------------------------------
-- Warning checks
---------------------------------------------------------------------------
-- The warning time for one buff: never more than a quarter of its full
-- duration, so a 2-minute buff doesn't warn the moment it's cast.
local function WarnSecFor(s, warnSec)
    if s.maxTime and s.maxTime > 0 then return math.min(warnSec, s.maxTime / 4) end
    return warnSec
end

-- Warnings held back during combat (option "Hold warnings during combat"):
-- { kind = "low" / "off" / "charges", key = group key or weapon = slot info, name }
local held = {}

local function HoldingWarnings()
    return db.quietInCombat and InCombatLockdown()
end

local function Hold(item)
    for _, h in ipairs(held) do
        if h.name == item.name and h.key == item.key and h.weapon == item.weapon then
            h.kind = item.kind -- (the latest news for that buff wins)
            return
        end
    end
    held[#held + 1] = item
end

local function CheckBuffWarnings(cat, s, rem, on, warnSec, now)
    warnSec = WarnSecFor(s, warnSec)
    local quiet = not on or cat.warn == false or ns.zoning or now < ns.quietUntil or IsDead()
    local name = s.name or cat.label
    if s.has then
        if not s.had or (s.lastRem and rem and rem > s.lastRem + 5) then s.warnedLow = false end
        if not quiet and not s.warnedLow and rem and rem > 0 and rem <= warnSec then
            s.warnedLow = true
            if HoldingWarnings() then
                Hold({ kind = "low", key = cat.key, name = name })
            else
                ns.Warn(string.format("%s: %s left!", name, FormatTime(rem)))
            end
        end
    elseif s.had and not quiet then
        if HoldingWarnings() then
            Hold({ kind = "off", key = cat.key, name = name })
        else
            ns.Warn(string.format("%s has worn off!", name))
        end
    end
    s.had = s.has
    s.lastRem = rem
end

local function WeaponLabel(info)
    if playerClass == "ROGUE" then return info.label .. " poison" end
    return info.label .. " enchant"
end

local function CheckWeaponWarnings(info, s, d, on, warnSec, now)
    local itemID = GetInventoryItemID("player", info.invSlot)
    if not Readable(itemID) then itemID = s.itemID end
    local quiet = not on or ns.zoning or now < ns.quietUntil or IsDead()

    if d.has then
        if (s.lastRemaining and d.remaining > s.lastRemaining + 5)
            or (s.lastCharges and d.charges > s.lastCharges) then
            -- freshly applied: what's left now is the full duration
            s.warnedTime, s.warnedCharges = false, false
            s.maxTime = d.remaining
            s.maxCharges = d.charges
        elseif not s.had then
            -- first seen (login, swap): the full duration isn't known. Rogue poisons
            -- last 30 min; other enchants (5-minute shaman imbues) start from what's left
            s.warnedTime, s.warnedCharges = false, false
            s.maxTime = playerClass == "ROGUE" and math.max(d.remaining, 1800) or d.remaining
            s.maxCharges = d.charges
        end
        s.maxTime = math.max(s.maxTime or 0, d.remaining)
        s.maxCharges = math.max(s.maxCharges or 0, d.charges)
        warnSec = WarnSecFor(s, warnSec) -- (never more than a quarter of the full duration)

        if not quiet and not s.warnedTime and d.remaining > 0 and d.remaining <= warnSec then
            s.warnedTime = true
            if HoldingWarnings() then
                Hold({ kind = "low", weapon = info, name = WeaponLabel(info) })
            else
                ns.Warn(string.format("%s: %s left!", WeaponLabel(info), FormatTime(d.remaining)))
            end
        end
        if not quiet and not s.warnedCharges and d.charges > 0 and d.charges < db.chargeWarn then
            s.warnedCharges = true
            if HoldingWarnings() then
                Hold({ kind = "charges", weapon = info, name = WeaponLabel(info) })
            else
                ns.Warn(string.format("%s: only %d charges left!", WeaponLabel(info), d.charges))
            end
        end
    elseif not quiet and s.had and s.itemID == itemID and itemID
        and ((s.lastRemaining or 0) < 5 or (s.lastCharges or 0) <= 1) then
        -- same weapon, enchant was about to end and is now gone
        if HoldingWarnings() then
            Hold({ kind = "off", weapon = info, name = WeaponLabel(info) })
        else
            ns.Warn(string.format("%s has worn off!", WeaponLabel(info)))
        end
    end

    s.had = d.has
    s.itemID = itemID
    s.lastRemaining = d.has and d.remaining or nil
    s.lastCharges = d.has and d.charges or nil
end

-- After combat: one warning with what was held back, as it stands now. A buff
-- you refreshed during the fight is left out; one that ran out says so.
local function ReleaseHeld()
    if #held == 0 then return end
    local items = held
    held = {}
    if IsDead() then return end -- (died in the fight: "Lost on death" covers it)
    local now = GetTime()
    UpdateBuffState(now)
    local warnSec = db.warnMin * 60
    local parts = {}
    for _, h in ipairs(items) do
        if h.weapon then
            if W.HasWeapon(h.weapon.invSlot) then
                local d = W.ReadSlot(h.weapon, now)
                local s = wstate[h.weapon.key]
                if not d.has then
                    parts[#parts + 1] = h.name .. " has worn off"
                elseif h.kind == "charges" and d.charges > 0 and d.charges < db.chargeWarn then
                    parts[#parts + 1] = string.format("%s: %d charges left", h.name, d.charges)
                elseif h.kind ~= "charges" and d.remaining <= WarnSecFor(s, warnSec) then
                    parts[#parts + 1] = string.format("%s: %s left", h.name, FormatTime(d.remaining))
                end
            end
        else
            local s = state[h.key]
            if s and s.has then
                local rem = Remaining(s, now)
                if rem and rem ~= math.huge and rem <= WarnSecFor(s, warnSec) then
                    parts[#parts + 1] = string.format("%s: %s left", h.name, FormatTime(rem))
                end
            elseif s then
                parts[#parts + 1] = h.name .. " has worn off"
            end
        end
    end
    if #parts > 0 then ns.Warn("After combat: " .. table.concat(parts, ", ")) end
end

-- What's missing (and, with lowSec, what runs out within lowSec seconds).
-- buffsOnlyInInstance: only weapons count outside dungeons and raids.
local function MissingList(lowSec, buffsOnlyInInstance)
    local ctx, now = GetContext(), GetTime()
    local inInst = ctx.dungeon or ctx.raid
    local missing, low = {}, {}
    for _, cat in ipairs(ns.CATEGORIES) do
        if CatOn(cat, ctx) then
            if cat.weapon then
                for _, info in ipairs(W.SLOTS) do
                    if W.HasWeapon(info.invSlot) then
                        local d = W.ReadSlot(info, now)
                        if not d.has then
                            missing[#missing + 1] = WeaponLabel(info)
                        elseif lowSec and d.remaining <= lowSec then
                            low[#low + 1] = string.format("%s (%s)", WeaponLabel(info), FormatTime(d.remaining))
                        end
                    end
                end
            elseif cat.warn ~= false and (inInst or not buffsOnlyInInstance) then
                local s = state[cat.key]
                if not s.has then
                    if MissingCounts(cat) then missing[#missing + 1] = MissingLabel(cat, s) end
                else
                    local rem = Remaining(s, now)
                    if lowSec and rem and rem <= lowSec then
                        low[#low + 1] = string.format("%s (%s)", s.name or cat.label, FormatTime(rem))
                    end
                end
            end
        end
    end
    return missing, low
end

local function CombatCheck()
    if not db.combatCheck or testMode or IsDead() then return end
    local now = GetTime()
    if now - lastCombatWarn < 60 then return end
    local missing = MissingList(nil, true)
    if #missing > 0 then
        lastCombatWarn = now
        ns.Warn("Missing: " .. table.concat(missing, ", "))
    end
end

local function ReportGroupCheck(withLow)
    if testMode or IsDead() then return end
    UpdateBuffState(GetTime())
    local missing, low = MissingList(withLow and 600 or nil, false)
    if #missing > 0 then ns.Warn("Missing: " .. table.concat(missing, ", ")) end
    if #low > 0 then Print("running low: " .. table.concat(low, ", ")) end
    if withLow and db.whisperMode == "readycheck" then
        -- ask the givers for what's missing or runs out within 10 minutes
        local ctx, now, cats = GetContext(), GetTime(), {}
        for _, cat in ipairs(ns.CATEGORIES) do
            if cat.giver and cat.giver ~= playerClass and not cat.noWhisper and cat.warn ~= false
                and CatOn(cat, ctx) and MissingCounts(cat) then
                local s = state[cat.key]
                local rem = Remaining(s, now)
                if not s.has or (rem and rem <= 600) then cats[#cats + 1] = cat end
            end
        end
        if #cats > 0 then
            local sent = Whispers.Send(cats, true)
            if #sent > 0 then Print("whispered " .. ns.JoinAnd(sent) .. " for buffs.") end
        end
    end
end

---------------------------------------------------------------------------
-- Lost on death: while you're dead the normal warnings stay quiet (every
-- buff dropping would warn at once). Instead, what was up when you died is
-- remembered, and shortly after you're back on your feet one warning lists
-- what's still gone: "Lost on death: Find Minerals, Well Fed, Fortitude".
---------------------------------------------------------------------------
local deathSnapshot -- { { key, name } or { weapon = slot info, name } } taken when you died
local wasDead = false
local revivePending = false
local REVIVE_DELAY = 2 -- seconds: lets the buff scan catch up (auto-applied buffs come back)

-- Called the moment you die (PLAYER_DEAD), or by the update loop as a fallback.
-- `state` still holds the last scan from while you were alive.
local function TakeDeathSnapshot()
    if deathSnapshot or testMode then return end
    local snap = {}
    for _, cat in ipairs(ns.CATEGORIES) do
        if cat.weapon then
            for _, info in ipairs(W.SLOTS) do
                if wstate[info.key].had then snap[#snap + 1] = { weapon = info, name = WeaponLabel(info) } end
            end
        elseif ns.IsTracked(cat.key) and state[cat.key].has then
            snap[#snap + 1] = { key = cat.key, name = state[cat.key].name or cat.label }
        end
    end
    deathSnapshot = snap
end

local function ReportLostOnDeath()
    revivePending = false
    if IsDead() then return end -- died again (or still a ghost): keep the snapshot for the next revive
    local snap = deathSnapshot
    deathSnapshot = nil
    if not snap or #snap == 0 or testMode then return end
    local now = GetTime()
    UpdateBuffState(now) -- a fresh read: anything already back on doesn't count
    local ctx = GetContext()
    local weaponCat = ns.CATEGORY_BY_KEY.weapon
    local lost = {}
    for _, item in ipairs(snap) do
        if item.weapon then
            if weaponCat and CatOn(weaponCat, ctx) and W.HasWeapon(item.weapon.invSlot)
                and not W.ReadSlot(item.weapon, now).has then
                lost[#lost + 1] = item.name
            end
        else
            local cat = ns.CATEGORY_BY_KEY[item.key]
            local s = state[item.key]
            if cat and s and not s.has and cat.warn ~= false and CatOn(cat, ctx) and MissingCounts(cat) then
                lost[#lost + 1] = item.name
            end
        end
    end
    if #lost > 0 then ns.Warn("Lost on death: " .. table.concat(lost, ", ")) end
end

-- Dead -> alive: report once, after the delay.
local function OnRevived()
    if revivePending or not deathSnapshot then return end
    revivePending = true
    C_Timer.After(REVIVE_DELAY, function() ns.Try(ReportLostOnDeath) end)
end

-- Run every update (before the buff scan): catches the change either way.
local function CheckDeathState()
    local dead = IsDead()
    if dead and not wasDead then
        TakeDeathSnapshot() -- (normally PLAYER_DEAD already took it)
    elseif wasDead and not dead then
        OnRevived()
    end
    wasDead = dead
end

---------------------------------------------------------------------------
-- Click actions: a bar whose fix is clear gets a click (out of combat only):
-- your own buff spell (cast on yourself), the group's item (use or equip),
-- the poison / oil that was on the weapon (apply it to that hand), or a
-- whisper to whoever gives the buff. (Bars.lua puts the click buttons on.)
---------------------------------------------------------------------------
-- The action for a buff group's bar, or nil when it isn't clear what to do.
local function BuffAction(cat, s)
    if not db.clickable or InCombatLockdown() then return nil end -- (no clicks then anyway)
    local item = cat.items and ns.OwnedItem(cat)
    if item then
        local name = ItemName(item) or "the item"
        return { type = "item", value = "item:" .. item,
                 tip = (cat.equip and "Click to equip " or "Click to use ") .. name }
    end
    if cat.items then return nil end -- (an item group without the item: nothing to click)
    -- someone else's buff (Fortitude from a priest ...): whisper them for it
    if cat.giver and cat.giver ~= playerClass then
        if cat.noWhisper then return nil end
        -- (only when it's missing or running low: not for a buff that's fine)
        local rem = Remaining(s, GetTime())
        if s.has and not (rem and rem <= WarnSecFor(s, db.warnMin * 60)) then return nil end
        return Whispers.Action(cat)
    end
    -- your own spells only: self buffs, and group buffs of your own class
    if not (cat.self or (cat.giver and cat.giver == playerClass)) then return nil end
    -- the one you had last (this session, else remembered from before), if it's your spell
    local last = db.lastBuff and db.lastBuff[cat.key]
    for _, n in ipairs({ s.name or false, last or false }) do
        if n and KnowsSpellCached(n) then
            return { type = "spell", value = n, tip = "Click to cast " .. n }
        end
    end
    -- else only when exactly one of the group's spells is yours (Frost or Ice
    -- Armor, Find Herbs or Minerals: not clear until you've had one)
    local only
    for _, n in ipairs(ns.CategoryNames(cat, playerClass)) do
        if ns.NameOn(cat, n) and KnowsSpellCached(n) then
            if only then return nil end
            only = n
        end
    end
    return only and { type = "spell", value = only, tip = "Click to cast " .. only } or nil
end

-- The action for a weapon bar: the poison / oil last seen on that hand, if
-- it's an item in your bags (a sharpening stone's enchant name isn't).
local function WeaponAction(info, name)
    if not db.clickable or InCombatLockdown() then return nil end
    if not name or name == "Enchant" then return nil end
    if ItemCount(name) <= 0 then return nil end
    return { type = "macro", value = "/use " .. name .. "\n/use " .. info.invSlot,
             tip = string.format("Click to apply %s to your %s", name, info.label:lower()) }
end

---------------------------------------------------------------------------
-- Building the list of bars
---------------------------------------------------------------------------

-- Eating something that may give Well Fed? (Plain food never does: once Well
-- Fed is 5 s overdue, the eating bar gives way to the normal missing bar.)
local function EatingForWellFed(now)
    return ns.eatStart ~= nil and now - ns.eatStart <= (g.eatDelay or ns.EAT_DELAY) + 5
end

-- While eating, before Well Fed: how long until it comes.
local function EatEntry(now, cat)
    local delay = g.eatDelay or ns.EAT_DELAY
    local since = now - ns.eatStart
    local left = delay - since
    return { kind = "sleeping", label = "Eating", icon = cat.icon, sort = 0,
             timeText = left > 0 and ("Well Fed in " .. FormatTime(math.ceil(left))) or "Well Fed soon",
             progress = math.min(1, math.max(0, since / math.max(delay, 1))),
             anim = { up = true, start = ns.eatStart, dur = delay } }
end

local function BuildEntries(now, warnSec, preview)
    local ctx = GetContext()
    local entries = {}
    local dead = IsDead()

    for _, cat in ipairs(ns.CATEGORIES) do
        local first = #entries + 1 -- (the bars this group adds get its key, for Alt+Right-click)
        local on = CatOn(cat, ctx) and not dead
        if cat.weapon then
            if on then
                for _, info in ipairs(W.SLOTS) do
                    if W.HasWeapon(info.invSlot) then
                        local d = W.ReadSlot(info, now)
                        local s = wstate[info.key]
                        CheckWeaponWarnings(info, s, d, on, warnSec, now)
                        local icon = GetInventoryItemTexture("player", info.invSlot)
                        if not Readable(icon) then icon = nil end
                        if d.has then
                            -- remember what was on this hand, to put it back on with a click
                            if d.name and d.name ~= "Enchant" then
                                db.lastEnchant = db.lastEnchant or {}
                                db.lastEnchant[info.key] = d.name
                            end
                            local ws = WarnSecFor(s, warnSec)
                            local low = (d.remaining > 0 and d.remaining <= ws)
                                or (d.charges > 0 and d.charges < db.chargeWarn)
                            if preview or not db.onlyWhenNeeded or low then
                                entries[#entries + 1] = { kind = "buff", label = d.name .. " (" .. info.short .. ")",
                                    icon = icon, remaining = d.remaining, maxTime = s.maxTime, charges = d.charges,
                                    maxCharges = s.maxCharges, low = low, warnSec = ws, weapon = true,
                                    sort = low and 1 or 2, action = WeaponAction(info, d.name) }
                            end
                        elseif db.showMissing or preview then
                            local last = db.lastEnchant and db.lastEnchant[info.key]
                            entries[#entries + 1] = { kind = "missing", label = WeaponLabel(info), icon = icon,
                                weapon = true, sort = 0, action = WeaponAction(info, last) }
                        end
                    end
                end
            end
        elseif ns.IsTracked(cat.key) then
            local s = state[cat.key]
            local rem = Remaining(s, now)
            CheckBuffWarnings(cat, s, rem, on, warnSec, now)
            if cat.key == "sleep" and Sleep.Active() and db.sleepTimer and db["mode_sleep"] ~= "off" and not dead then
                entries[#entries + 1] = Sleep.Entry(now, cat)
            end
            if cat.key == "food" and EatingForWellFed(now) and not s.has and on then
                entries[#entries + 1] = EatEntry(now, cat)
            end
            if on then
                if s.has then
                    local ws = WarnSecFor(s, warnSec)
                    local low = rem and rem <= ws
                    if preview or not db.onlyWhenNeeded or low then
                        entries[#entries + 1] = { kind = "buff", label = s.name or cat.label, icon = s.icon or cat.icon,
                            remaining = rem, maxTime = s.maxTime, low = low, warnSec = ws, sort = low and 1 or 2,
                            action = BuffAction(cat, s) }
                    end
                elseif (db.showMissing or preview) and MissingCounts(cat)
                    and not ns.blind -- (buffs hidden in combat: can't tell it's missing)
                    and not (cat.key == "sleep" and Sleep.Active()) -- (asleep: the timer bar says it all)
                    and not (cat.key == "food" and EatingForWellFed(now)) -- (eating: the eating bar says it all)
                    and not (cat.combatOnly and not InCombatLockdown()) then
                    local e = { kind = "missing", label = MissingLabel(cat, s), icon = MissingIcon(cat, s), sort = 0,
                                action = BuffAction(cat, s) }
                    local item = cat.items and ns.OwnedItem(cat)
                    if item then
                        e.icon = ItemIcon(item) or cat.icon
                        local cd = not cat.equip and ItemCooldown(item)
                        if cat.equip then e.timeText = "|cffffff00equip it|r" -- (a trinket: no cooldown to show)
                        elseif cd and cd > 0 then e.timeText = "ready in " .. FormatTime(cd)
                        elseif cd then e.timeText = "|cff00ff00ready|r" end
                    end
                    entries[#entries + 1] = e
                end
            end
        end
        for i = first, #entries do entries[i].key = cat.key end
    end
    -- profession cooldowns that are over: a bar until you use them again
    if ns.ProfCooldowns then
        for _, e in ipairs(ns.ProfCooldowns.Entries()) do entries[#entries + 1] = e end
    end

    table.sort(entries, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        local ra, rb = a.remaining or math.huge, b.remaining or math.huge
        if ra ~= rb then return ra < rb end
        return (a.label or "") < (b.label or "")
    end)
    return entries
end

local function TestEntries(now)
    local t = (now - testStart) * 20 -- time runs x20
    local warnSec = db.warnMin * 60
    local food = math.max(0, 900 - t)
    local poison = math.max(0, 400 - t)
    return {
        { kind = "missing", label = "Flask", icon = "Interface\\Icons\\INV_Potion_62", sort = 0 },
        { kind = "sleeping", label = string.format("Sleeping %s - %d stacks", FormatTime(t), math.floor(t / 300)),
          icon = "Interface\\Icons\\INV_Misc_Bag_08", timeText = "next " .. FormatTime(300 - t % 300),
          progress = (t % 300) / 300, sort = 0 },
        { kind = "buff", label = "Well Fed", icon = "Interface\\Icons\\Spell_Misc_Food", remaining = food,
          maxTime = 900, low = food <= warnSec, sort = 1 },
        { kind = "buff", label = "Instant Poison VI (MH)", icon = "Interface\\Icons\\Ability_Poisons", remaining = poison,
          maxTime = 1800, charges = math.max(0, 40 - math.floor(t / 15)), maxCharges = 115, low = true, sort = 1 },
    }
end

local function UpdateUnsafe()
    local now = GetTime()
    if not testMode then CheckDeathState() end -- (before the scan: `state` is still from before a death)
    Scan.Refresh(now)
    local warnSec = db.warnMin * 60
    local preview = testMode or not db.locked or ns.editMode or (SettingsPanel and SettingsPanel:IsShown())
    local entries = testMode and TestEntries(now) or BuildEntries(now, warnSec, preview)
    -- "Hold warnings during combat": no buff bars during a fight either (they're
    -- built anyway, so warnings and states keep running). Weapon enchant bars
    -- stay: poison charges matter mid-fight.
    if db.quietInCombat and InCombatLockdown() and not preview then
        local kept = {}
        for _, e in ipairs(entries) do
            if e.weapon then kept[#kept + 1] = e end
        end
        entries = kept
    end
    if preview and #entries == 0 then
        -- unlocked with nothing tracked here: still something to grab and move
        entries[1] = { kind = "sleeping", label = "Buff Sentinel: nothing to track here",
                       icon = "Interface\\Icons\\Spell_Misc_Food", timeText = "", progress = 0, sort = 0 }
    end
    Bars.Show(entries, now, warnSec, preview)
end

-- Errors are hidden by the game by default: report each new one once.
local lastError
function ns.Update()
    if not db then return end
    local ok, err = pcall(UpdateUnsafe)
    if not ok and err ~= lastError then
        lastError = err
        Print("|cffff5555error:|r " .. tostring(err) .. " - /bsent status helps when reporting this.")
    end
end

local elapsedAcc = 0
local function OnUpdate(_, elapsed)
    elapsedAcc = elapsedAcc + elapsed
    if elapsedAcc < 0.25 then return end
    elapsedAcc = 0
    ns.Update()
end

---------------------------------------------------------------------------
-- Commands used by Options.lua
---------------------------------------------------------------------------
function ns.SetTest(on)
    testMode = on
    testStart = GetTime()
    ns.Update()
end
function ns.IsTest() return testMode end

-- Alt+Right-click on a bar: its group's "When to track" goes to Off.
-- /bsent undo puts the last one back.
local lastHidden
function ns.HideGroup(key)
    -- (a transmute bar: only the transmute(s) on that bar are hidden)
    if key:find("^transmute:") then
        local names = ns.ProfCooldowns.Hide(key, true)
        lastHidden = { transmute = key, label = names }
        ns.Update()
        Print(string.format("%s hidden (no bar or warning). |cffffff00/bsent undo|r brings it back, |cffffff00/bsent transmutes show|r shows every hidden transmute again.", names))
        return
    end
    local cat = ns.CATEGORY_BY_KEY[key]
    local k = "mode_" .. key
    if not cat or db[k] == "off" then return end
    lastHidden = { option = k, value = db[k], label = cat.label }
    ns.SetOption(k, "off")
    Print(string.format("%s hidden (When to track: Off). |cffffff00/bsent undo|r brings it back, or change it in Esc > Options > AddOns > Buff Sentinel > Buff list.", cat.label))
end

function ns.UndoHide()
    if not lastHidden then
        Print("nothing to undo.")
        return
    end
    local h = lastHidden
    lastHidden = nil
    if h.transmute then
        ns.ProfCooldowns.Hide(h.transmute, false)
        ns.Update()
    else
        ns.SetOption(h.option, h.value)
    end
    Print(string.format("%s is on again.", h.label))
end

-- Added names (strings) and spell IDs (numbers) live in g.extra[key].
function ns.AddName(key, value)
    local cat = ns.CATEGORY_BY_KEY[key]
    if not cat or cat.weapon then return false end
    g.extra[key] = g.extra[key] or {}
    g.extra[key][tonumber(value) or value] = true
    ns.RebuildTracked()
    return true
end

function ns.RemoveName(key, value)
    local cat = ns.CATEGORY_BY_KEY[key]
    if not cat then return false end
    local id = tonumber(value)
    local extra = g.extra[key]
    if extra then
        if id then
            extra[id] = nil
        else
            for v in pairs(extra) do
                if type(v) == "string" and v:lower() == value:lower() then extra[v] = nil end
            end
        end
    end
    -- forget automatically learned IDs of this group (still-listed names relearn them)
    for learnedID, k in pairs(g.learned) do
        if k == key and (not id or learnedID == id) then g.learned[learnedID] = nil end
    end
    ns.RebuildTracked()
    return true
end

function ns.Status()
    local ctx = GetContext()
    Print(string.format("class %s, leveling: %s, dungeon: %s, raid: %s", tostring(playerClass),
        tostring(ctx.leveling), tostring(ctx.dungeon), tostring(ctx.raid)))
    if ns.weaponOff then print("  weapons: left to PoisonWatch (it is enabled)") end
    if ns.byNameOnly and next(ns.byNameOnly) then
        local names = {}
        for n in pairs(ns.byNameOnly) do names[#names + 1] = n end
        table.sort(names)
        print("  only found by name (missing from the buff list): " .. table.concat(names, ", "))
    end
    if ns.blind then print("  |cffffff00your buffs are hidden by the game right now (combat): the list below is from before|r") end
    local now = GetTime()
    for _, cat in ipairs(ns.CATEGORIES) do
        if ns.CategoryForClass(cat, playerClass) then
            local s = state[cat.key]
            local info
            if not ns.IsTracked(cat.key) then
                info = "|cff888888spell not known|r"
            elseif cat.weapon then
                info = CatOn(cat, ctx) and "on" or "off here"
            else
                info = (CatOn(cat, ctx) and "on" or "off here") .. ", "
                    .. (s.has and ("up, " .. FormatTime(Remaining(s, now))) or "not up")
            end
            print(string.format("  %s [%s] mode %s: %s", cat.label, cat.key, tostring(db["mode_" .. cat.key]), info))
        end
    end
    Sleep.Status(now)
    if ns.ProfCooldowns then ns.ProfCooldowns.Report(true) end
    if ns.Reals then ns.Reals.Report() end
end

function ns.WeaponsDebug() W.Debug() end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function InitDB()
    local isNew = type(BuffSentinelDB) ~= "table" -- (a new character starts on today's defaults)
    BuffSentinelDB = isNew and {} or BuffSentinelDB
    for _, cat in ipairs(ns.CATEGORIES) do
        ns.DEFAULTS["mode_" .. cat.key] = ns.DefaultMode(cat, playerClass)
    end
    for k, v in pairs(ns.DEFAULTS) do
        if BuffSentinelDB[k] == nil then
            BuffSentinelDB[k] = (type(v) == "table") and { unpack(v) } or v
        end
    end
    db = BuffSentinelDB
    ns.db = db
    BuffSentinelGlobal = type(BuffSentinelGlobal) == "table" and BuffSentinelGlobal or {}
    g = BuffSentinelGlobal
    ns.g = g
    g.extra = type(g.extra) == "table" and g.extra or {}
    g.learned = type(g.learned) == "table" and g.learned or {}
    g.instances = type(g.instances) == "table" and g.instances or {} -- group key -> { [instanceID] = name }
    db.buffOn = type(db.buffOn) == "table" and db.buffOn or {}      -- "group:Buff Name" -> false when unticked
    db.scale = math.max(0.5, math.min(2, tonumber(db.scale) or 1))
    db.width = math.max(140, math.min(400, tonumber(db.width) or 230))
    db.warnMin = math.max(1, math.min(30, tonumber(db.warnMin) or 3))
    if db.whisperMode ~= "click" and db.whisperMode ~= "readycheck" and db.whisperMode ~= "off" then
        db.whisperMode = ns.DEFAULTS.whisperMode
    end
    -- defaults that changed since this character's settings were saved: a group
    -- still on its old default moves to the new one (your own choices stay)
    local ver = isNew and ns.DEFAULTS_VERSION or (tonumber(db.defaultsVersion) or 1)
    for v = ver + 1, ns.DEFAULTS_VERSION do
        for _, change in ipairs(ns.DEFAULT_CHANGES[v] or {}) do
            for _, cat in ipairs(ns.CATEGORIES) do
                local k = "mode_" .. cat.key
                if change.applies(cat, playerClass) and db[k] == change.old and ns.DEFAULTS[k] ~= change.old then
                    db[k] = ns.DEFAULTS[k]
                end
            end
        end
    end
    db.defaultsVersion = ns.DEFAULTS_VERSION
    -- a mode name from an older or newer version: back to the default
    local valid = {}
    for _, m in ipairs(ns.MODES) do valid[m[1]] = true end
    for _, cat in ipairs(ns.CATEGORIES) do
        if not valid[db["mode_" .. cat.key]] then db["mode_" .. cat.key] = ns.DEFAULTS["mode_" .. cat.key] end
    end
end

function ns.ResetSettings()
    -- (in place: the options panel is bound to these tables)
    local buffOn, transmutes, transmuteKnown, realsToday = db.buffOn, db.transmutes, db.transmuteKnown, db.realsToday
    for k in pairs(db) do db[k] = nil end
    for k, v in pairs(ns.DEFAULTS) do db[k] = (type(v) == "table") and { unpack(v) } or v end
    wipe(buffOn)
    db.buffOn = buffOn
    db.transmutes, db.transmuteKnown = transmutes or {}, transmuteKnown or {}
    db.transmuteHidden = {} -- (hidden transmutes are a setting: shown again)
    db.realsToday = realsToday or {} -- (what you looted today isn't a setting: kept)
    db.defaultsVersion = ns.DEFAULTS_VERSION
    ns.RebuildTracked()
end

-- /bsent here <group>: limit a group to the current dungeon/raid, or undo that.
-- Returns "added" / "removed" / nil (not in an instance), and the instance name.
function ns.ToggleHere(key)
    local ok, name, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
    id = ok and Num(id) or nil
    local ctx = GetContext()
    if not id or not (ctx.dungeon or ctx.raid) then return nil end
    name = Readable(name) and name or tostring(id)
    g.instances[key] = g.instances[key] or {}
    local list = g.instances[key]
    if list[id] then
        list[id] = nil
        if not next(list) then g.instances[key] = nil end
        return "removed", name
    end
    list[id] = name
    return "added", name
end

-- the instances a group is limited to, as text ("" = every one)
function ns.HereList(key)
    local names = {}
    for _, n in pairs(g.instances[key] or {}) do names[#names + 1] = tostring(n) end
    table.sort(names)
    return table.concat(names, ", ")
end

local function OnEvent(self, event, arg1, arg2, arg3)
    if event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        playerClass = Readable(class) and class or "UNKNOWN"
        ns.playerClass = playerClass
        InitDB()
        local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
        -- PoisonWatch only runs for rogues: only then leave weapons to it
        if playerClass == "ROGUE" and isLoaded and isLoaded("PoisonWatch") then
            ns.weaponOff = true
            Print("PoisonWatch is enabled too, so Buff Sentinel leaves your poisons to it. Disable PoisonWatch in the AddOns list to use Buff Sentinel's poison bars instead.")
        end
        Sleep.LoadBagSpell()
        ns.RebuildTracked()
        Bars.Build()
        if ns.ProfCooldowns then ns.ProfCooldowns.Init() end
        if ns.Reals then ns.Reals.Init() end
        if ns.CreateOptions then ns.CreateOptions() end

        if self.RegisterUnitEvent then
            self:RegisterUnitEvent("UNIT_AURA", "player")
            self:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
            self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
            self:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
        else
            self:RegisterEvent("UNIT_AURA")
            self:RegisterEvent("UNIT_INVENTORY_CHANGED")
            self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
            self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
        end
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
                             "READY_CHECK", "GROUP_ROSTER_UPDATE", "UNIT_CONNECTION", "SPELLS_CHANGED",
                             "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED", "MINIMAP_UPDATE_TRACKING",
                             "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_UPDATE_RESTING",
                             "PLAYER_LEAVING_WORLD", "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED",
                             "ZONE_CHANGED_NEW_AREA" }) do
            pcall(self.RegisterEvent, self, e)
        end
        self:SetScript("OnUpdate", OnUpdate)
        ns.quietUntil = GetTime() + 5
        ns.Update()

    elseif event == "UNIT_AURA" then
        if arg1 == "player" then Scan.MarkDirty() end
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 == "player" then W.TooltipChanged() end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        -- (arg1 unit, arg2 cast GUID, arg3 spell ID)
        if arg1 == "player" then Sleep.OnCast(arg3) end
    elseif event == "PLAYER_UPDATE_RESTING" then
        Sleep.OnRestingChanged()
    elseif event == "PLAYER_REGEN_DISABLED" then
        Bars.ReleaseButtons() -- (first: the last moment secure buttons can be changed)
        Sleep.Stop()
        pcall(CombatCheck)
    elseif event == "PLAYER_REGEN_ENABLED" then
        Scan.AfterCombat() -- (your spells changed during the fight: the rebuild that waited)
        Scan.MarkDirty()
        -- (a second later: buffs are readable again and the scan has caught up)
        C_Timer.After(1, function() ns.Try(ReleaseHeld) end)
    elseif event == "MINIMAP_UPDATE_TRACKING" or event == "ZONE_CHANGED_NEW_AREA" then
        Scan.MarkDirty()
    elseif event == "PLAYER_LEAVING_WORLD" or event == "LOADING_SCREEN_ENABLED" then
        -- zoning: the game reports no buffs (and no tracking) for a moment.
        -- Keep what was seen before and stay quiet until the new zone is in.
        ns.zoning = true
    elseif event == "LOADING_SCREEN_DISABLED" then
        ns.zoning = false
        ns.quietUntil = math.max(ns.quietUntil, GetTime() + 5)
        Scan.MarkDirty()
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.zoning = false
        ns.quietUntil = GetTime() + 5
        Sleep.Stop()
        Scan.MarkDirty()
        C_Timer.After(8, function()
            if not db.instanceCheck then return end
            local ctx = GetContext()
            if ctx.dungeon or ctx.raid then pcall(ReportGroupCheck, false) end
        end)
    elseif event == "READY_CHECK" then
        if db.readyCheck then pcall(ReportGroupCheck, true) end
    elseif event == "PLAYER_DEAD" then
        TakeDeathSnapshot()
        wasDead = true
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        -- (PLAYER_ALIVE also fires when you release and become a ghost: still dead, so wait)
        if not IsDead() then
            wasDead = false
            OnRevived()
        end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "UNIT_CONNECTION" then
        -- someone joined, left, went offline or came back: redraw now
        ns.ResetGivers()
        ns.Update()
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_LEVEL_UP" then
        ns.RebuildTracked()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        Sleep.OnItemInfo(arg1)
    end
end

local lastEventError
BW:RegisterEvent("PLAYER_LOGIN")
BW:SetScript("OnEvent", function(self, event, ...)
    local ok, err = pcall(OnEvent, self, event, ...)
    if not ok and err ~= lastEventError then
        lastEventError = err
        Print("|cffff5555error (" .. tostring(event) .. "):|r " .. tostring(err))
    end
end)
