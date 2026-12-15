-- Buff Sentinel: helpers every file uses. Each game read is guarded: a missing
-- API or a secret value gives nil (or 0 / false), never an error.
local _, ns = ...

-- The Forever client is a modern client: some values can be "secret"
-- (unreadable by addons, mostly in combat). Comparing one throws an error.
local issecret = issecretvalue or issecret or function() return false end
ns.issecret = issecret

function ns.Readable(v)
    if v == nil then return false end
    if issecret(v) then return false end
    return true
end
local Readable = ns.Readable

function ns.Num(v)
    if not Readable(v) then return nil end
    return tonumber(v)
end
local Num = ns.Num

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Buff Sentinel|r: " .. msg)
end
local Print = ns.Print

-- Run fn; an error is printed (the game hides addon errors by default).
-- what: where it happened, in the message ("transmutes"). Returns true if fn ran.
function ns.Try(fn, what)
    local ok, err = pcall(fn)
    if not ok then
        Print("|cffff5555error" .. (what and (" (" .. what .. ")") or "") .. ":|r " .. tostring(err))
    end
    return ok
end

function ns.FormatTime(sec)
    if not sec then return "?" end
    if sec == math.huge then return "on" end
    sec = math.floor(sec)
    if sec <= 0 then return "0:00" end
    if sec >= 3600 then
        return string.format("%d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60)
    end
    return string.format("%d:%02d", sec / 60, sec % 60)
end

-- "a", "a and b", "a, b and c"
function ns.JoinAnd(list)
    if #list <= 1 then return list[1] or "" end
    return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end

-- A timing learned in game (sleep stacks, eating): the average with the last one.
function ns.Average(old, v)
    if not old then return v end
    return (old + v) / 2
end

---------------------------------------------------------------------------
-- Cooldowns, as the game reports them (start, duration on the GetTime()
-- clock). One that started before the client did (a relog mid-cooldown) can
-- report its start 2^32 ms ahead: that's taken back here.
---------------------------------------------------------------------------
local WRAP = 4294967.296

-- when the cooldown really started, or nil when it's ready or unknown
function ns.CooldownStart(start, dur)
    start, dur = Num(start), Num(dur)
    if not start or not dur or start <= 0 or dur <= 1.5 then return nil end
    if start > GetTime() + 1 then start = start - WRAP end
    return start
end

-- seconds left (0 = ready), nil = unknown
function ns.CooldownLeft(start, dur)
    start, dur = Num(start), Num(dur)
    if not start or not dur then return nil end
    if start <= 0 or dur <= 1.5 then return 0 end
    start = ns.CooldownStart(start, dur)
    local left = start + dur - GetTime()
    if left > dur + 1 then return nil end -- (still makes no sense: don't trust it)
    return math.max(0, left)
end

---------------------------------------------------------------------------
-- Items and spells
---------------------------------------------------------------------------
-- how many you carry (item ID or name)
function ns.ItemCount(item)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not fn then return 0 end
    local ok, n = pcall(fn, item)
    return ok and Num(n) or 0
end

-- the item's cooldown as the game reports it: start, duration (nil if unreadable)
local function ItemCooldownRaw(id)
    local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not fn then return nil end
    local ok, start, dur = pcall(fn, id)
    if not ok then return nil end
    return start, dur
end

-- when the item's cooldown started (GetTime() clock), or nil when it's ready
function ns.ItemCooldownStart(id) return ns.CooldownStart(ItemCooldownRaw(id)) end

-- seconds until the item can be used again (0 = ready), nil = unknown
function ns.ItemCooldown(id) return ns.CooldownLeft(ItemCooldownRaw(id)) end

function ns.ItemIcon(id)
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if not fn then return nil end
    local ok, icon = pcall(fn, id)
    return ok and Readable(icon) and icon or nil
end

function ns.ItemName(id)
    local fn = (C_Item and C_Item.GetItemNameByID) or GetItemInfo
    if not fn then return nil end
    local ok, name = pcall(fn, id)
    return ok and Readable(name) and type(name) == "string" and name or nil
end

-- a spell's name from its ID, or nil
function ns.SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, id)
        if ok and Readable(n) and n then return n end
    end
    if GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, id)
        if ok and Readable(n) and n then return n end
    end
    return nil
end

-- a spell's icon (name or ID), or nil
function ns.SpellIcon(spell)
    if not (spell and C_Spell and C_Spell.GetSpellTexture) then return nil end
    local ok, icon = pcall(C_Spell.GetSpellTexture, spell)
    return ok and Readable(icon) and icon or nil
end

---------------------------------------------------------------------------
-- You
---------------------------------------------------------------------------
function ns.IsDead(unit)
    local ok, dead = pcall(UnitIsDeadOrGhost, unit or "player")
    return ok and Readable(dead) and dead and true or false
end

-- In a rested area (an inn, a city, the sleeping bag's own)? Unknown = no.
function ns.IsResting()
    if not IsResting then return false end
    local ok, r = pcall(IsResting)
    return ok and Readable(r) and r and true or false
end

-- Does the client have this texture atlas? (the modern UI art, checked before use)
function ns.HasAtlas(name)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
    local ok, info = pcall(C_Texture.GetAtlasInfo, name)
    return ok and info ~= nil
end
