-- Buff Sentinel: cooldowns. A warning and a bar when a cooldown from
-- ns.COOLDOWNS (Data.lua: transmutes, Mooncloth, the Salt Shaker, Dedicated
-- Study ...) is over again, until you use it. Each one is remembered per
-- character with the (real) time it will be ready, so it also works across
-- logouts: cooldowns run while offline. Which ones warn is set like the buff
-- groups: "When to track" per group and a tick per cooldown (db.buffOn).
local _, ns = ...
local Readable, Num, Print, FormatTime = ns.Readable, ns.Num, ns.Print, ns.FormatTime
local ItemCount = ns.ItemCount

local P = {}
ns.ProfCooldowns = P

local BY_ID = {} -- spell ID -> cooldown (a record from a group's spells)
local ALL = {}   -- every cooldown, in table order
for _, grp in ipairs(ns.COOLDOWNS) do
    for _, c in ipairs(grp.spells) do
        ALL[#ALL + 1] = c
        if c.id then BY_ID[c.id] = c end
    end
end

local CHECK_EVERY = 10
local warnedThisSession = {} -- spell ID -> readyAt it was announced for

local function db() return ns.db end

local function SpellName(id)
    return ns.SpellName(id) or (BY_ID[id] and BY_ID[id].name) or ("Cooldown " .. id)
end

-- seconds left on the cooldown as the game reports it (0 = ready), nil = unknown
local function GameCooldown(c)
    if c.item then
        if ItemCount(c.item) == 0 then return nil end -- (read only while you carry it)
        return ns.ItemCooldown(c.item)
    end
    local start, dur
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, c.id)
        if ok and type(info) == "table" then start, dur = Num(info.startTime), Num(info.duration) end
    elseif GetSpellCooldown then
        local ok, s, d = pcall(GetSpellCooldown, c.id)
        if ok then start, dur = Num(s), Num(d) end
    end
    return ns.CooldownLeft(start, dur) -- (also takes back a start time from before the client started)
end

---------------------------------------------------------------------------
-- Cooldowns found by name (no id in the table, e.g. Dedicated Study): their
-- spell ID is remembered, looked up as a spell you know, or learned when you
-- cast it.
---------------------------------------------------------------------------
local function SetID(c, id)
    id = Num(id)
    if not id or c.id then return end
    c.id = id
    BY_ID[id] = c
    if ns.g and c.savedAs then ns.g[c.savedAs] = id end
end

local function SpellIDByName(name)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        if ok and type(info) == "table" and Num(info.spellID) then return Num(info.spellID) end
    end
    if GetSpellInfo then
        local ok, _, _, _, _, _, _, id = pcall(GetSpellInfo, name)
        if ok and Num(id) then return Num(id) end
    end
    return nil
end

local function FindByName()
    for _, c in ipairs(ALL) do
        if not c.id then SetID(c, (ns.g and c.savedAs and Num(ns.g[c.savedAs])) or SpellIDByName(c.name)) end
    end
end

-- a spell you cast that isn't known yet: one of those?
local function LearnFromCast(id)
    if BY_ID[id] then return end
    local name = ns.SpellName(id)
    if not name then return end
    for _, c in ipairs(ALL) do
        if not c.id and c.name == name then SetID(c, id) end
    end
end

---------------------------------------------------------------------------
-- Which cooldowns are yours
---------------------------------------------------------------------------
-- Your skill in a profession (0 = you don't have it), nil = can't tell
local function SkillRank(prof)
    if GetProfessions and GetProfessionInfo then
        local ok, p1, p2 = pcall(GetProfessions)
        if ok then
            local seen = false
            for _, idx in ipairs({ p1 or false, p2 or false }) do
                if idx then
                    local ok2, name, _, rank, _, _, _, line = pcall(GetProfessionInfo, idx)
                    if ok2 and Readable(name) then
                        seen = true
                        if Num(line) == prof.line or name == prof.name then return Num(rank) or 0 end
                    end
                end
            end
            if seen then return 0 end
        end
    end
    -- (Classic: the skill list; a collapsed header can hide it, then we can't tell)
    if GetNumSkillLines and GetSkillLineInfo then
        local ok, n = pcall(GetNumSkillLines)
        n = ok and Num(n) or 0
        local sure = n > 0
        for i = 1, n do
            local ok2, name, header, expanded, rank = pcall(GetSkillLineInfo, i)
            if ok2 and Readable(name) then
                if name == prof.name and not header then return Num(rank) or 0 end
                if header and not expanded then sure = false end
            end
        end
        if sure then return 0 end
    end
    return nil
end

-- Is this cooldown one of yours? (used here, seen in your profession window,
-- known as a spell; an item: carried or used, with the skill it needs)
local function IsYours(c)
    local known = db().cdKnown
    if c.item then
        local need = c.skill
        local rank = need and SkillRank(need[1])
        if need and rank and rank < need[2] then
            known[c.id] = nil
            return false
        end
        if known[c.id] then return true end
        if ItemCount(c.item) == 0 or (need and not rank) then return false end
        known[c.id] = true
        return true
    end
    if known[c.id] then return true end
    -- (recipes are spellbook spells on Forever)
    for _, fn in ipairs({ C_SpellBook and C_SpellBook.IsSpellKnown or false, IsPlayerSpell or false }) do
        if fn then
            local ok, k = pcall(fn, c.id)
            if ok and Readable(k) and k then
                known[c.id] = true
                return true
            end
        end
    end
    return false
end

-- profession window open: note which recipes you know
local function ScanTradeSkills()
    local known = db().cdKnown
    local found = false
    -- (Forever: the recipe info, while the profession is open)
    local TS = C_TradeSkillUI
    if TS and TS.GetRecipeInfo then
        for id, c in pairs(BY_ID) do
            if c.recipe then
                local ok, info = pcall(TS.GetRecipeInfo, id)
                if ok and type(info) == "table" and info.learned == true and not known[id] then
                    known[id] = true
                    found = true
                end
            end
        end
    end
    if not (GetNumTradeSkills and GetTradeSkillInfo) then return found end
    local byName = {}
    for id, c in pairs(BY_ID) do
        if c.recipe then byName[SpellName(id)] = id end
    end
    local ok, n = pcall(GetNumTradeSkills)
    n = ok and Num(n) or 0
    for i = 1, n do
        local ok2, name, kind = pcall(GetTradeSkillInfo, i)
        if ok2 and Readable(name) and kind ~= "header" and byName[name] then
            if not known[byName[name]] then found = true end
            known[byName[name]] = true
        end
    end
    return found
end

---------------------------------------------------------------------------
-- Making a recipe from its bar, the way Crafter's Journal does it on Forever:
-- the recipe (its spell ID) is opened with C_TradeSkillUI.OpenRecipe, and made
-- with C_TradeSkillUI.CraftRecipe in the same click (Forever blocks crafting
-- from a timer). With its profession window closed (or another profession's
-- open) the game hasn't loaded the recipe yet: the first click opens it, the
-- second makes it.
---------------------------------------------------------------------------
-- Is the open profession window the one this recipe is made in? true / false,
-- nil = can't tell. (As Crafter's Journal and OneForAll read it on Forever:
-- C_TradeSkillUI.GetBaseProfessionInfo, else the old window's GetTradeSkillLine.)
local function WindowIsFor(c)
    local want = c.recipe
    local TS = C_TradeSkillUI
    if TS and TS.GetBaseProfessionInfo then
        local ok, info = pcall(TS.GetBaseProfessionInfo)
        if ok and type(info) == "table" then
            local line = Num(info.professionID) or Num(info.skillLineID)
            local name = Readable(info.professionName) and type(info.professionName) == "string"
                and info.professionName ~= "" and info.professionName or nil
            if line or name then return line == want.line or name == want.name end
        end
    end
    if GetTradeSkillLine and TradeSkillFrame and TradeSkillFrame:IsShown() then
        local ok, name = pcall(GetTradeSkillLine)
        if ok and Readable(name) and type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then
            return name == want.name
        end
    end
    return nil
end

local function TradeSkillReady(c)
    local shown = (ProfessionsFrame and ProfessionsFrame:IsShown()) or (TradeSkillFrame and TradeSkillFrame:IsShown())
    if not shown then return false end
    local TS = C_TradeSkillUI
    if not TS then return false end
    -- (another profession's window: CraftRecipe would try to make it from there)
    if WindowIsFor(c) == false then return false end
    if TS.IsTradeSkillReady then
        local ok, ready = pcall(TS.IsTradeSkillReady)
        if ok and ready == false then return false end
    end
    local ok, info = pcall(TS.GetRecipeInfo or function() end, c.id)
    return ok and type(info) == "table"
end

local function OpenRecipe(c)
    local TS = C_TradeSkillUI
    if TS and TS.OpenRecipe and pcall(TS.OpenRecipe, c.id) then return true end
    Print("open your " .. c.recipe.name .. " window to make " .. SpellName(c.id) .. ".")
    return false
end

-- the bar's click (a real mouse click: crafting is allowed)
local function OnBarClick(c)
    if InCombatLockdown() then return end
    if not TradeSkillReady(c) then
        OpenRecipe(c)
        return
    end
    OpenRecipe(c)
    local TS = C_TradeSkillUI
    if not (TS and TS.CraftRecipe) then return end
    local ok, err = pcall(TS.CraftRecipe, c.id, 1)
    if not ok then Print("|cffff5555could not make " .. SpellName(c.id) .. ":|r " .. tostring(err)) end
end

-- what a click on the bar does, or nil
local function BarAction(c)
    local name = SpellName(c.id)
    if c.item then
        if ItemCount(c.item) == 0 then return nil end -- (use it: only if it's in your bags)
        return { type = "item", value = "item:" .. c.item, tip = "Click to use the " .. name }
    elseif c.recipe then
        return { type = "none", value = name, onClick = function() OnBarClick(c) end,
                 tip = TradeSkillReady(c) and ("Click to make " .. name)
                       or ("Click to open " .. name .. ", then click again to make it") }
    end
    return { type = "spell", value = name, tip = "Click to cast " .. name }
end

---------------------------------------------------------------------------
-- Timers and warnings
---------------------------------------------------------------------------
-- Is the cooldown's group on for this class and its "When to track" setting,
-- and the cooldown ticked? "on", "off" (switched off) or "off here" (not here).
local function State(c, ctx)
    local grp, d = c.group, db()
    if not ns.CategoryForClass(grp, ns.playerClass) or d["mode_" .. grp.key] == "off"
        or not ns.NameOn(grp, c.name) then
        return "off"
    end
    if not ns.ModeOn(d["mode_" .. grp.key], ctx) then return "off here" end
    return "on"
end

local function Enabled(id, ctx)
    return BY_ID[id] ~= nil and State(BY_ID[id], ctx) == "on"
end

-- Bring the stored ready times in line with what the game reports, for your
-- cooldowns only (a shared cooldown includes ones you don't know: those are left out).
local function Sync()
    FindByName()
    local list = db().cdReady
    local now = time()
    for id in pairs(list) do
        if not BY_ID[id] then list[id] = nil end -- (no longer one of the cooldowns)
    end
    for id, c in pairs(BY_ID) do
        if not IsYours(c) then
            list[id] = nil
        else
            local left = GameCooldown(c)
            if left and left > 1.5 then
                list[id] = now + math.floor(left + 0.5)
            elseif left == 0 then
                list[id] = math.min(list[id] or now, now)
            end
        end
    end
end

-- "Transmute: Air to Fire" after "Transmute: Arcanite": "Air to Fire"
local function Short(first, name)
    local prefix = first:match("^(.-: )")
    if prefix and name:sub(1, #prefix) == prefix then return name:sub(#prefix + 1) end
    return name
end

-- In table order. The cooldowns of a shared group (same ready time) become one
-- entry; every other cooldown is an entry of its own.
local function Groups(ids)
    local list = db().cdReady
    local function order(id) return BY_ID[id] and BY_ID[id].order or math.huge end
    table.sort(ids, function(a, b)
        if list[a] ~= list[b] then return list[a] < list[b] end
        if order(a) ~= order(b) then return order(a) < order(b) end
        return a < b
    end)
    local groups, byKey = {}, {}
    for _, id in ipairs(ids) do
        local c = BY_ID[id]
        local key = (c and c.group.shared) and c.group.key or id
        local last = byKey[key]
        if last and math.abs(list[id] - last.readyAt) <= 5 then
            last.ids[#last.ids + 1] = id
            last.names[#last.names + 1] = Short(last.names[1], SpellName(id))
        else
            last = { readyAt = list[id], id = id, ids = { id }, names = { SpellName(id) }, group = c and c.group }
            groups[#groups + 1] = last
            byKey[key] = last
        end
    end
    for _, gr in ipairs(groups) do gr.text = table.concat(gr.names, ", ") end
    return groups
end

-- 2 days 3:04:05 style
local function Long(sec)
    if sec >= 86400 then
        local d = math.floor(sec / 86400)
        return string.format("%d day%s %s", d, d == 1 and "" or "s", FormatTime(sec - d * 86400))
    end
    return FormatTime(sec)
end

local function CanWarnNow()
    if InCombatLockdown() or ns.zoning or GetTime() < (ns.quietUntil or 0) then return false end
    return not ns.IsDead()
end

local function Check()
    if not db() or not CanWarnNow() then return end
    local now, ctx = time(), ns.GetContext()
    local ready = {}
    for id, readyAt in pairs(db().cdReady) do
        if now >= readyAt and warnedThisSession[id] ~= readyAt and Enabled(id, ctx) then
            warnedThisSession[id] = readyAt
            ready[#ready + 1] = id
        end
    end
    if #ready == 0 then return end
    local texts = {}
    for i, gr in ipairs(Groups(ready)) do texts[i] = gr.text end
    ns.Warn(table.concat(texts, "; ") .. " off cooldown")
end

-- after you used one: its ready time (the game's cooldown once it shows, else the default)
local function OnCast(c)
    db().cdKnown[c.id] = true
    db().cdReady[c.id] = time() + c.cd
    warnedThisSession[c.id] = nil
    C_Timer.After(1, function() pcall(Sync) end)
end

-- Settings from before the cooldown groups (1.5.2 and older): the timers were
-- saved as transmutes / transmuteKnown, and there were three options and a
-- hidden list instead of each group's "When to track" and ticks.
local function Migrate(d)
    local function tbl(v) return type(v) == "table" and v or nil end
    d.cdReady = tbl(d.cdReady) or tbl(d.transmutes) or {}  -- spell ID -> time() it's ready
    d.cdKnown = tbl(d.cdKnown) or tbl(d.transmuteKnown) or {} -- spell ID -> true
    local function off(key) d["mode_" .. key] = "off" end
    local function untick(c) d.buffOn[ns.NameKey(c.group, c.name)] = false end
    for id in pairs(tbl(d.transmuteHidden) or {}) do
        if BY_ID[id] then untick(BY_ID[id]) end
    end
    local transmutes = ns.COOLDOWN_BY_KEY.transmute
    if d.transmuteWarn == "off" then
        off("transmute")
    elseif d.transmuteWarn == "arcanite" then
        for i, c in ipairs(transmutes.spells) do
            if i > 1 then untick(c) end -- (Arcanite is the first)
        end
    end
    if d.transmuteHourWarn == false then off("transmute1h") end
    if d.profCdWarn == false then off("mooncloth"); off("saltshaker"); off("study") end
    d.transmutes, d.transmuteKnown, d.transmuteHidden = nil, nil, nil
    d.transmuteWarn, d.transmuteHourWarn, d.profCdWarn = nil, nil, nil
end

function P.Init()
    pcall(FindByName)
    Migrate(db())
    local f = CreateFrame("Frame")
    if f.RegisterUnitEvent then
        f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    else
        f:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    end
    pcall(f.RegisterEvent, f, "TRADE_SKILL_SHOW")
    pcall(f.RegisterEvent, f, "TRADE_SKILL_UPDATE")
    f:SetScript("OnEvent", function(_, event, unit, _, spellID)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            spellID = Num(spellID)
            if unit ~= "player" or not spellID then return end
            LearnFromCast(spellID)
            if BY_ID[spellID] then pcall(OnCast, BY_ID[spellID]) end
        else
            local ok, found = pcall(ScanTradeSkills)
            if ok and found then pcall(Sync) end
        end
    end)
    -- (a few seconds after login: the game's cooldowns are in, then check every 10 s)
    C_Timer.After(6, function() pcall(Sync) end)
    C_Timer.NewTicker(CHECK_EVERY, function() ns.Try(Check, "cooldowns") end)
end

-- /bsent status and /bsent cooldowns
function P.Report(onlyIfAny)
    pcall(Sync)
    local list = db() and db().cdReady
    if not list or not next(list) then
        if onlyIfAny then return end
        Print("cooldowns: none known on this character yet. A cooldown counts once you've used it, seen it in your profession window, or know its spell (the Salt Shaker: while you carry it).")
        return
    end
    Print("cooldowns (choose which ones warn in Esc > Options > AddOns > Buff Sentinel > Cooldowns):")
    local now, ctx = time(), ns.GetContext()
    local ids = {}
    for id in pairs(list) do ids[#ids + 1] = id end
    for _, gr in ipairs(Groups(ids)) do
        local left = gr.readyAt - now
        local state = BY_ID[gr.id] and State(BY_ID[gr.id], ctx) or "off"
        local note = state ~= "on" and (" |cff888888(" .. state .. ")|r") or ""
        print(string.format("  %s: %s%s", gr.text, left > 0 and Long(left) or "|cff00ff00ready|r", note))
    end
end

-- /bsent cooldowns forget: drop this character's remembered cooldowns
function P.Forget()
    if db() then wipe(db().cdReady); wipe(db().cdKnown) end
    wipe(warnedThisSession)
end

-- bars for the frame: one per (shared) cooldown that is ready, until you use it again
function P.Entries()
    local out = {}
    local list = db() and db().cdReady
    if not list then return out end
    local now, ctx = time(), ns.GetContext()
    local ready = {}
    for id, readyAt in pairs(list) do
        if now >= readyAt and Enabled(id, ctx) then ready[#ready + 1] = id end
    end
    if #ready == 0 then return out end
    local clicks = db().clickable and not InCombatLockdown()
    for _, gr in ipairs(Groups(ready)) do
        out[#out + 1] = { kind = "sleeping", label = gr.text, icon = ns.SpellIcon(gr.id) or gr.group.icon,
                          timeText = "|cff00ff00ready|r", progress = 1, sort = 0,
                          action = clicks and BarAction(BY_ID[gr.id]) or nil,
                          key = gr.group.key } -- (Alt+Right-click: its group off, like a buff group)
    end
    return out
end
