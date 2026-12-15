-- Buff Sentinel: who in your group can give you a buff, and whispering them
-- for it (a click on its bar, or by itself on a ready check). Used by Core.lua.
local _, ns = ...
local Readable, Num, Print, JoinAnd = ns.Readable, ns.Num, ns.Print, ns.JoinAnd

local Wh = {}
ns.Whispers = Wh

-- classes of the online members of your group, refreshed at most every 3 s
-- (and right away on roster / online-status changes, see ns.ResetGivers)
-- giverCache: the whole group; partyCache: only your party (in a raid: your
-- raid group), for buffs that only reach the caster's party (paladin auras).
-- giverNames / partyNames: class -> names of those members (to whisper them).
local giverCache, partyCache, giverAt = {}, {}, -10
local giverNames, partyNames = {}, {}

-- A member's name to whisper ("Name" or "Name-Realm"), or nil if unreadable.
local function WhisperName(u)
    if not GetUnitName then return nil end
    local ok, name = pcall(GetUnitName, u, true)
    if not ok or not Readable(name) or type(name) ~= "string" or name == "" then return nil end
    if UNKNOWNOBJECT and name == UNKNOWNOBJECT then return nil end
    return name
end

local function AddName(t, class, name)
    t[class] = t[class] or {}
    table.insert(t[class], name)
end

-- A raid member's group number (1-8), or nil if it can't be read.
local function RaidSubgroup(i)
    if not GetRaidRosterInfo then return nil end
    local ok, _, _, sub = pcall(GetRaidRosterInfo, i)
    return ok and Num(sub) or nil
end

local function GiverPresent(class, partyOnly)
    if class == ns.playerClass then return true end
    local now = GetTime()
    if now - giverAt > 3 then
        giverAt = now
        wipe(giverCache)
        wipe(partyCache)
        wipe(giverNames)
        wipe(partyNames)
        local n = Num(GetNumGroupMembers and GetNumGroupMembers()) or 0
        local raid = IsInRaid and IsInRaid()
        if not Readable(raid) then raid = false end
        -- your own raid group (unknown: everyone counts as your party)
        local mySub
        if raid then
            for i = 1, n do
                local me = UnitIsUnit("raid" .. i, "player")
                if Readable(me) and me then mySub = RaidSubgroup(i) break end
            end
        end
        local unknown = false
        for i = 1, n do
            local u = raid and ("raid" .. i) or ("party" .. i)
            if UnitExists(u) then
                -- offline members can't buff you (unreadable status: assume online)
                local online = UnitIsConnected(u)
                if not Readable(online) then online = true end
                if online then
                    local _, c = UnitClass(u)
                    if Readable(c) and c then
                        giverCache[c] = true
                        local sub = raid and RaidSubgroup(i)
                        local inParty = not raid or not mySub or not sub or sub == mySub
                        if inParty then partyCache[c] = true end
                        -- (names for whispers: not you, not dead)
                        local me = UnitIsUnit(u, "player")
                        local dead = UnitIsDeadOrGhost(u)
                        if not (Readable(me) and me) and not (Readable(dead) and dead) then
                            local name = WhisperName(u)
                            if name then
                                AddName(giverNames, c, name)
                                if inParty then AddName(partyNames, c, name) end
                            end
                        end
                    else
                        unknown = true -- (just joined: class not loaded yet)
                    end
                end
            end
        end
        -- someone's class isn't known yet: look again shortly instead of in 3 s
        if unknown then giverAt = now - 2.5 end
    end
    return (partyOnly and partyCache or giverCache)[class] == true
end
function ns.ResetGivers() giverAt = -10 end

-- The group members who could give you this group buff (empty for your own
-- class's buffs: you cast those yourself).
local function GiversOf(cat)
    if not cat.giver or cat.giver == ns.playerClass then return {} end
    GiverPresent(cat.giver, cat.giverParty) -- (refreshes the lists when they're old)
    return (cat.giverParty and partyNames or giverNames)[cat.giver] or {}
end

---------------------------------------------------------------------------
-- Whispers: ask the priest / mage / druid / paladin in your group for a
-- buff you're missing (or that runs out soon). By a click on its bar, and
-- optionally by itself on a ready check. One whisper per person, naming
-- everything you'd like from them.
---------------------------------------------------------------------------
local whisperedAt = {} -- name -> GetTime() of the last whisper
local WHISPER_GAP_CLICK, WHISPER_GAP_AUTO = 5, 60 -- seconds before the same person is whispered again

local function WhisperText(asks)
    local text = ns.db.whisperText
    if type(text) ~= "string" or text == "" then text = ns.DEFAULTS.whisperText end
    local what = JoinAnd(asks)
    if text:find("%s", 1, true) then
        return (text:gsub("%%s", function() return what end))
    end
    return text .. " (" .. what .. ")"
end

-- cats: the groups to ask for. Returns the names whispered.
local function SendWhispers(cats, auto)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return {} end
    local asks, order = {}, {}
    for _, cat in ipairs(cats) do
        for _, name in ipairs(GiversOf(cat)) do
            if not asks[name] then
                asks[name] = {}
                order[#order + 1] = name
            end
            table.insert(asks[name], cat.ask or cat.label)
        end
    end
    local now, gap, sent = GetTime(), auto and WHISPER_GAP_AUTO or WHISPER_GAP_CLICK, {}
    for _, name in ipairs(order) do
        if not whisperedAt[name] or now - whisperedAt[name] >= gap then
            local ok, err = pcall(send, WhisperText(asks[name]), "WHISPER", nil, name)
            if ok then
                whisperedAt[name] = now
                sent[#sent + 1] = name
            else
                Print("|cffff5555could not whisper " .. name .. ":|r " .. tostring(err))
            end
        end
    end
    return sent
end

-- The click on a group buff's bar: whisper whoever can give it.
local function WhisperAction(cat)
    if ns.db.whisperMode == "off" then return nil end
    local names = GiversOf(cat)
    if #names == 0 then return nil end
    local who = #names <= 3 and JoinAnd(names) or string.format("the %d %ss", #names,
        (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cat.giver] or cat.giver):lower())
    return { type = "none", value = "whisper:" .. cat.key,
             tip = string.format("Click to whisper %s for %s", who, cat.ask or cat.label),
             onClick = function()
                 local sent = SendWhispers({ cat }, false)
                 if #sent == 0 then Print("already asked just now.") end
             end }
end

Wh.GiverPresent = GiverPresent -- (class, partyOnly): is someone of that class in your group (or party)?
Wh.Send = SendWhispers         -- (cats, auto): whisper the givers of these groups; returns the names
Wh.Action = WhisperAction      -- (cat): the click action of a missing group buff's bar, or nil
