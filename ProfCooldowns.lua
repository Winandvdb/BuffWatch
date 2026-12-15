-- Buff Sentinel: profession cooldowns. A warning and a bar when an alchemy
-- transmute, Mooncloth, the Salt Shaker or Dedicated Study is off cooldown again.
-- Each one you use is remembered per character with the (real) time it will be
-- ready, so it also works across logouts: cooldowns run while offline.
-- (Saved as db.transmutes, db.transmuteKnown and db.transmuteHidden, keyed by
-- spell ID: the names from before the other cooldowns came, so timers carry over.)
local _, ns = ...
local Readable, Num, Print, FormatTime = ns.Readable, ns.Num, ns.Print, ns.FormatTime
local ItemCount = ns.ItemCount

local P = {}
ns.ProfCooldowns = P

-- Professions: name and skill line ID.
local ALCHEMY = { name = "Alchemy", line = 171 }
local TAILORING = { name = "Tailoring", line = 197 }
local LEATHERWORKING = { name = "Leatherworking", line = 165 }

-- One record per cooldown:
--   id      its spell (the Salt Shaker: the item's spell); nil until found in game by name
--   name    its name (shown when the game's can't be read; finds the ones without an id)
--   cd      seconds, used until the game reports the cooldown (read from the game whenever it can be)
--   warn    the option that turns it on: "long" = transmuteWarn (these share one cooldown:
--           one bar, one line), "hour" = transmuteHourWarn, "other" = profCdWarn
--   recipe  made in that profession: its bar opens the recipe, the next click makes it
--   item    used, not made: its bar uses the item (and the cooldown is the item's)
--   skill   the skill needed to use it ({ profession, rank }): without it, it's never yours
--   savedAs where the spell ID found in game is remembered (BuffSentinelGlobal)
--   (no recipe or item: a spell, its bar casts it)
-- On Forever (spell category 310 "Transmute - Alchemy", wago SpellCategories /
-- SpellCooldowns, as checked for OneForAll on 03.12.2026) Arcanite, the
-- elemental transmutes, Refined Scale of Onyxia and Legionite share one long
-- cooldown; Iron to Gold and Mithril to Truesilver have an hour of their own each.
local ARCANITE = 17187
local COOLDOWNS = {
    { id = ARCANITE, name = "Transmute: Arcanite",              cd = 172800, warn = "long", recipe = ALCHEMY },
    { id = 17559,    name = "Transmute: Air to Fire",           cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 17560,    name = "Transmute: Fire to Earth",         cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 17561,    name = "Transmute: Earth to Water",        cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 17562,    name = "Transmute: Water to Air",          cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 17563,    name = "Transmute: Undeath to Water",      cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 17564,    name = "Transmute: Water to Undeath",      cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 17565,    name = "Transmute: Life to Earth",         cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 17566,    name = "Transmute: Earth to Life",         cd = 86400,  warn = "long", recipe = ALCHEMY },
    { id = 22430,    name = "Refined Scale of Onyxia",          cd = 172800, warn = "long", recipe = ALCHEMY },
    { id = 1317279,  name = "Transmute: Legionite",             cd = 172800, warn = "long", recipe = ALCHEMY },
    { id = 11479,    name = "Transmute: Iron to Gold",          cd = 3600,   warn = "hour", recipe = ALCHEMY },
    { id = 11480,    name = "Transmute: Mithril to Truesilver", cd = 3600,   warn = "hour", recipe = ALCHEMY },
    { id = 18560,    name = "Mooncloth",                        cd = 345600, warn = "other", recipe = TAILORING }, -- 4 days
    { id = 19566,    name = "Salt Shaker",                      cd = 259200, warn = "other", item = 15846,       -- 3 days
      skill = { LEATHERWORKING, 250 } },
    -- a Legacy talent: +1 to your lowest tradeskill, 23-hour cooldown
    { name = "Dedicated Study",                                 cd = 82800,  warn = "other", savedAs = "studyID" },
}
local BY_ID = {} -- spell ID -> record
for _, c in ipairs(COOLDOWNS) do
    if c.id then BY_ID[c.id] = c end
end

local CHECK_EVERY = 10
local STONE_TABLET = "Interface\\Icons\\INV_Misc_Stonetablet_05"
local warnedThisSession = {} -- spell ID -> readyAt it was announced for

local function db() return ns.db end

local function SpellName(id)
    return ns.SpellName(id) or (BY_ID[id] and BY_ID[id].name) or ("Transmute " .. id)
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
-- Cooldowns found by name (Dedicated Study): their spell ID is remembered,
-- looked up as a spell you know, or learned when you cast it.
---------------------------------------------------------------------------
local function SetID(c, id)
    id = Num(id)
    if not id or c.id then return end
    c.id = id
    BY_ID[id] = c
    if ns.g then ns.g[c.savedAs] = id end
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
    for _, c in ipairs(COOLDOWNS) do
        if not c.id then SetID(c, ns.g and Num(ns.g[c.savedAs]) or SpellIDByName(c.name)) end
    end
end

-- a spell you cast that isn't known yet: one of those?
local function LearnFromCast(id)
    if BY_ID[id] then return end
    local name = ns.SpellName(id)
    if not name then return end
    for _, c in ipairs(COOLDOWNS) do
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
    local known = db().transmuteKnown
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
    local known = db().transmuteKnown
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
local function Enabled(id)
    local c, d = BY_ID[id], db()
    if not c or d.transmuteHidden[id] then return false end -- (hidden: Alt+Right-click on its bar)
    if c.warn == "other" then return d.profCdWarn ~= false end
    if c.warn == "hour" then return d.transmuteHourWarn ~= false end
    return d.transmuteWarn == "all" or (d.transmuteWarn == "arcanite" and id == ARCANITE)
end

-- Bring the stored ready times in line with what the game reports, for your
-- cooldowns only (several transmutes share one cooldown, including ones you
-- don't know: those are left out).
local function Sync()
    FindByName()
    local list = db().transmutes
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

-- Names, Arcanite first. The long transmutes on the shared cooldown (same ready
-- time) become one entry; every other cooldown is an entry of its own.
local function Groups(ids)
    local list = db().transmutes
    table.sort(ids, function(a, b)
        if list[a] ~= list[b] then return list[a] < list[b] end
        if a == ARCANITE or b == ARCANITE then return a == ARCANITE end
        return a < b
    end)
    local groups, byKey = {}, {}
    for _, id in ipairs(ids) do
        local c = BY_ID[id] or { warn = "long" } -- (one no longer in the table, until Sync drops it)
        local key = c.warn == "long" and "shared" or id
        local last = byKey[key]
        if last and math.abs(list[id] - last.readyAt) <= 5 then
            last.ids[#last.ids + 1] = id
            last.names[#last.names + 1] = (SpellName(id):gsub("^Transmute: ", ""))
        else
            last = { readyAt = list[id], id = id, ids = { id }, names = { SpellName(id) }, hourly = c.warn == "hour" }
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
    local now = time()
    local ready = {}
    for id, readyAt in pairs(db().transmutes) do
        if Enabled(id) and now >= readyAt and warnedThisSession[id] ~= readyAt then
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
    db().transmuteKnown[c.id] = true
    db().transmutes[c.id] = time() + c.cd
    warnedThisSession[c.id] = nil
    C_Timer.After(1, function() pcall(Sync) end)
end

function P.Init()
    local d = db()
    d.transmutes = type(d.transmutes) == "table" and d.transmutes or {}         -- spell ID -> time() it's ready
    d.transmuteKnown = type(d.transmuteKnown) == "table" and d.transmuteKnown or {} -- spell ID -> true
    d.transmuteHidden = type(d.transmuteHidden) == "table" and d.transmuteHidden or {} -- spell ID -> true
    if d.transmuteWarn ~= "all" and d.transmuteWarn ~= "arcanite" and d.transmuteWarn ~= "off" then
        d.transmuteWarn = ns.DEFAULTS.transmuteWarn
    end
    pcall(FindByName)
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
    C_Timer.NewTicker(CHECK_EVERY, function() ns.Try(Check, "profession cooldowns") end)
end

-- /bsent status and /bsent transmutes
function P.Report(onlyIfAny)
    pcall(Sync)
    local list = db() and db().transmutes
    if not list or not next(list) then
        if onlyIfAny then return end
        Print("profession cooldowns: none known on this character yet. Open your Alchemy or Tailoring window once, or make a transmute or Mooncloth, use the Salt Shaker or cast Dedicated Study.")
        return
    end
    Print(string.format("profession cooldowns (transmute warning: %s, one-hour ones: %s, other cooldowns: %s):",
        tostring(db().transmuteWarn), db().transmuteHourWarn ~= false and "on" or "off",
        db().profCdWarn ~= false and "on" or "off"))
    local now = time()
    local ids = {}
    for id in pairs(list) do ids[#ids + 1] = id end
    for _, gr in ipairs(Groups(ids)) do
        local left = gr.readyAt - now
        local hidden = db().transmuteHidden[gr.id] and " |cff888888(hidden)|r" or ""
        local hour = gr.hourly and " |cff888888(1-hour cooldown)|r" or ""
        print(string.format("  %s%s: %s%s", gr.text, hour, left > 0 and Long(left) or "|cff00ff00ready|r", hidden))
    end
end

-- /bsent transmutes forget: drop this character's remembered cooldowns
function P.Forget()
    if db() then wipe(db().transmutes); wipe(db().transmuteKnown); wipe(db().transmuteHidden) end
    wipe(warnedThisSession)
end

-- bars for the frame: one per (shared) cooldown that is ready, until you use it again
function P.Entries()
    local out = {}
    local list = db() and db().transmutes
    if not list then return out end
    local now = time()
    local ready = {}
    for id, readyAt in pairs(list) do
        if Enabled(id) and now >= readyAt then ready[#ready + 1] = id end
    end
    if #ready == 0 then return out end
    local clicks = db().clickable and not InCombatLockdown()
    for _, gr in ipairs(Groups(ready)) do
        out[#out + 1] = { kind = "sleeping", label = gr.text, icon = ns.SpellIcon(gr.id) or STONE_TABLET,
                          timeText = "|cff00ff00ready|r", progress = 1, sort = 0,
                          action = clicks and BarAction(BY_ID[gr.id]) or nil,
                          key = "transmute:" .. table.concat(gr.ids, ",") } -- (Alt+Right-click: hide these)
    end
    return out
end

-- Alt+Right-click on a cooldown's bar: hide those cooldowns (only them), and undo that.
-- key = "transmute:17187,17559" (the spell IDs on that bar). Returns their names.
function P.Hide(key, hide)
    local names = {}
    for id in key:gmatch("%d+") do
        id = tonumber(id)
        db().transmuteHidden[id] = hide or nil
        names[#names + 1] = SpellName(id)
    end
    return table.concat(names, ", ")
end

-- /bsent transmutes show: show every hidden cooldown again
function P.ShowAll()
    wipe(db().transmuteHidden)
end
