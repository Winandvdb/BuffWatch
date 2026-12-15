-- Buff Sentinel: warns when an alchemy transmute, or another profession cooldown
-- (Mooncloth, Salt Shaker, Dedicated Study), is off cooldown again.
-- Each transmute you cast is remembered per character with the (real) time it
-- will be ready, so it also works across logouts: cooldowns run while offline.
local _, ns = ...
local Readable, Num, Print, FormatTime = ns.Readable, ns.Num, ns.Print, ns.FormatTime

local T = {}
ns.Transmutes = T

ns.ARCANITE = 17187
-- Transmutes with a cooldown, and the cooldown used when the game doesn't
-- report one (it is read from the game whenever it can be).
-- On Forever (spell category 310 "Transmute - Alchemy", wago SpellCategories /
-- SpellCooldowns, as checked for OneForAll on 03.12.2026) Arcanite, the
-- elemental transmutes, Refined Scale of Onyxia and Legionite share one long
-- cooldown; Iron to Gold and Mithril to Truesilver have an hour of their own each.
local DEFAULT_CD = {
    [17187] = 172800, -- Arcanite
    [17559] = 86400,  -- Air to Fire
    [17560] = 86400,  -- Fire to Earth
    [17561] = 86400,  -- Earth to Water
    [17562] = 86400,  -- Water to Air
    [17563] = 86400,  -- Undeath to Water
    [17564] = 86400,  -- Water to Undeath
    [17565] = 86400,  -- Life to Earth
    [17566] = 86400,  -- Earth to Life
    [22430] = 172800, -- Refined Scale of Onyxia
    [1317279] = 172800, -- Legionite
    [11479] = 3600,   -- Iron to Gold (one hour, its own)
    [11480] = 3600,   -- Mithril to Truesilver (one hour, its own)
    [18560] = 345600, -- Mooncloth (Tailoring, 4 days)
    [19566] = 259200, -- Salt Shaker (Leatherworking, the item's spell, 3 days)
}
-- the one-hour transmutes: their own warning option, never on the long cooldown's line
local HOURLY = { [11479] = true, [11480] = true }
-- other profession cooldowns: each its own timer and bar, option profCdWarn.
-- Dedicated Study (a Legacy talent: +1 to your lowest tradeskill, 23-hour
-- cooldown) is added by name: its spell ID is found in game (see AddStudy).
local OTHER = { [18560] = true, [19566] = true }
local SALT_SHAKER, SALT_SHAKER_ITEM = 19566, 15846
local STUDY_NAME, STUDY_CD = "Dedicated Study", 82800
local study -- Dedicated Study's spell ID, once known
-- the profession a recipe bar's recipe is made in: transmutes in Alchemy, the
-- rest listed here (Salt Shaker and Dedicated Study are used / cast, not crafted).
-- line = the profession's skill line ID.
local ALCHEMY = { name = "Alchemy", line = 171 }
local PROFESSION = { [18560] = { name = "Tailoring", line = 197 } }
local function ProfessionOf(id) return PROFESSION[id] or ALCHEMY end
local CHECK_EVERY = 10
local warnedThisSession = {} -- spell ID -> readyAt it was announced for

local function db() return ns.db end

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, id)
        if ok and Readable(n) and n then return n end
    end
    if GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, id)
        if ok and Readable(n) and n then return n end
    end
    return "Transmute " .. id
end

local function ItemCount(item)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not fn then return 0 end
    local ok, n = pcall(fn, item)
    return ok and Num(n) or 0
end

-- seconds left on the spell's cooldown as the game reports it (0 = ready), nil = unknown
local function GameCooldown(id)
    local start, dur
    if id == SALT_SHAKER then
        -- (the Salt Shaker's cooldown is the item's)
        local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
        if not fn or ItemCount(SALT_SHAKER_ITEM) == 0 then return nil end
        local ok, s, d = pcall(fn, SALT_SHAKER_ITEM)
        if ok then start, dur = Num(s), Num(d) end
    elseif C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, id)
        if ok and type(info) == "table" then start, dur = Num(info.startTime), Num(info.duration) end
    elseif GetSpellCooldown then
        local ok, s, d = pcall(GetSpellCooldown, id)
        if ok then start, dur = Num(s), Num(d) end
    end
    return ns.CooldownLeft(start, dur) -- (also takes back a start time from before the client started)
end

-- Dedicated Study's spell ID: remembered, cast, or looked up by name (a spell you know)
local function AddStudy(id)
    id = Num(id)
    if not id or study == id then return end
    study = id
    DEFAULT_CD[id] = STUDY_CD
    OTHER[id] = true
    if ns.g then ns.g.studyID = id end
end

local function FindStudy()
    if study then return end
    if ns.g and Num(ns.g.studyID) then return AddStudy(ns.g.studyID) end
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, STUDY_NAME)
        if ok and type(info) == "table" and Num(info.spellID) then return AddStudy(info.spellID) end
    end
    if GetSpellInfo then
        local ok, _, _, _, _, _, _, id = pcall(GetSpellInfo, STUDY_NAME)
        if ok and Num(id) then AddStudy(id) end
    end
end

-- Your Leatherworking skill (0 = you don't have it), nil = can't tell
local LEATHERWORKING, SALT_SHAKER_SKILL = 165, 250 -- (skill line ID; the Salt Shaker needs 250)
local function LeatherworkingSkill()
    if GetProfessions and GetProfessionInfo then
        local ok, p1, p2 = pcall(GetProfessions)
        if ok then
            local seen = false
            for _, idx in ipairs({ p1 or false, p2 or false }) do
                if idx then
                    local ok2, name, _, rank, _, _, _, line = pcall(GetProfessionInfo, idx)
                    if ok2 and Readable(name) then
                        seen = true
                        if Num(line) == LEATHERWORKING or name == "Leatherworking" then return Num(rank) or 0 end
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
                if name == "Leatherworking" and not header then return Num(rank) or 0 end
                if header and not expanded then sure = false end
            end
        end
        if sure then return 0 end
    end
    return nil
end

-- Is this transmute one of yours? (cast here, seen in your profession window, or known as a spell)
local function IsYours(id)
    if id == SALT_SHAKER then
        -- (an item, not a recipe: yours when you carry it, or have used it, and have
        -- the Leatherworking to use it; without that skill it's never yours)
        local skill = LeatherworkingSkill()
        if skill and skill < SALT_SHAKER_SKILL then
            db().transmuteKnown[id] = nil
            return false
        end
        if db().transmuteKnown[id] then return true end
        if ItemCount(SALT_SHAKER_ITEM) == 0 or not skill then return false end
        db().transmuteKnown[id] = true
        return true
    end
    if db().transmuteKnown[id] then return true end
    -- (recipes are spellbook spells on Forever)
    for _, fn in ipairs({ C_SpellBook and C_SpellBook.IsSpellKnown or false, IsPlayerSpell or false }) do
        if fn then
            local ok, k = pcall(fn, id)
            if ok and Readable(k) and k then
                db().transmuteKnown[id] = true
                return true
            end
        end
    end
    return false
end

-- Crafting from a bar, the way Crafter's Journal does it on Forever: the
-- recipe (its spell ID) is opened with C_TradeSkillUI.OpenRecipe, and made with
-- C_TradeSkillUI.CraftRecipe in the same click (Forever blocks crafting from a
-- timer). With its profession window closed (or another profession's open) the
-- game hasn't loaded the recipe yet: the first click opens it, the second makes it.

-- Is the open profession window the one this recipe is made in? true / false,
-- nil = can't tell. (As Crafter's Journal and OneForAll read it on Forever:
-- C_TradeSkillUI.GetBaseProfessionInfo, else the old window's GetTradeSkillLine.)
local function WindowIsFor(id)
    local want = ProfessionOf(id)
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

local function TradeSkillReady(id)
    local shown = (ProfessionsFrame and ProfessionsFrame:IsShown()) or (TradeSkillFrame and TradeSkillFrame:IsShown())
    if not shown then return false end
    local TS = C_TradeSkillUI
    if not TS then return false end
    -- (another profession's window: CraftRecipe would try to make it from there)
    if WindowIsFor(id) == false then return false end
    if TS.IsTradeSkillReady then
        local ok, ready = pcall(TS.IsTradeSkillReady)
        if ok and ready == false then return false end
    end
    local ok, info = pcall(TS.GetRecipeInfo or function() end, id)
    return ok and type(info) == "table"
end

local function OpenRecipe(id)
    local TS = C_TradeSkillUI
    if TS and TS.OpenRecipe and pcall(TS.OpenRecipe, id) then return true end
    Print("open your " .. ProfessionOf(id).name .. " window to make " .. SpellName(id) .. ".")
    return false
end

-- the bar's click (a real mouse click: crafting is allowed)
local function OnBarClick(id)
    if InCombatLockdown() then return end
    if not TradeSkillReady(id) then
        OpenRecipe(id)
        return
    end
    OpenRecipe(id)
    local TS = C_TradeSkillUI
    if not (TS and TS.CraftRecipe) then return end
    local ok, err = pcall(TS.CraftRecipe, id, 1)
    if not ok then Print("|cffff5555could not make " .. SpellName(id) .. ":|r " .. tostring(err)) end
end

-- profession window open: note which transmutes you know
local function ScanTradeSkills()
    local found = false
    -- (Forever: the recipe info, while the profession is open)
    local TS = C_TradeSkillUI
    if TS and TS.GetRecipeInfo then
        for id in pairs(DEFAULT_CD) do
            local ok, info = pcall(TS.GetRecipeInfo, id)
            if ok and type(info) == "table" and info.learned == true and not db().transmuteKnown[id] then
                db().transmuteKnown[id] = true
                found = true
            end
        end
    end
    if not (GetNumTradeSkills and GetTradeSkillInfo) then return found end
    local byName = {}
    for id in pairs(DEFAULT_CD) do byName[SpellName(id)] = id end
    local ok, n = pcall(GetNumTradeSkills)
    n = ok and Num(n) or 0
    for i = 1, n do
        local ok2, name, kind = pcall(GetTradeSkillInfo, i)
        if ok2 and Readable(name) and kind ~= "header" and byName[name] then
            if not db().transmuteKnown[byName[name]] then found = true end
            db().transmuteKnown[byName[name]] = true
        end
    end
    return found
end

local function Enabled(id)
    local mode = db() and db().transmuteWarn
    if db().transmuteHidden[id] then return false end -- (Alt+Right-click on its bar)
    if OTHER[id] then return db().profCdWarn ~= false end
    if HOURLY[id] then return db().transmuteHourWarn ~= false end
    if mode == "all" then return true end
    if mode == "arcanite" then return id == ns.ARCANITE end
    return false
end

-- Bring the stored ready times in line with what the game reports, for your
-- transmutes only (several transmutes share one cooldown, including ones you
-- don't know: those are left out).
local function Sync()
    FindStudy()
    local list = db().transmutes
    local now = time()
    for id in pairs(DEFAULT_CD) do
        if not IsYours(id) then
            list[id] = nil
        else
            local left = GameCooldown(id)
            if left and left > 1.5 then
                list[id] = now + math.floor(left + 0.5)
            elseif left == 0 then
                list[id] = math.min(list[id] or now, now)
            end
        end
    end
end

-- names of transmutes, Arcanite first; the ones on the shared long cooldown (same
-- ready time) become one entry. A one-hour transmute is always an entry of its own.
local function Groups(ids)
    local list = db().transmutes
    table.sort(ids, function(a, b)
        if list[a] ~= list[b] then return list[a] < list[b] end
        if a == ns.ARCANITE or b == ns.ARCANITE then return a == ns.ARCANITE end
        return a < b
    end)
    local groups, byKey = {}, {}
    for _, id in ipairs(ids) do
        local key = (HOURLY[id] or OTHER[id]) and id or "shared"
        local last = byKey[key]
        if last and math.abs(list[id] - last.readyAt) <= 5 then
            last.ids[#last.ids + 1] = id
            last.names[#last.names + 1] = (SpellName(id):gsub("^Transmute: ", ""))
        else
            last = { readyAt = list[id], id = id, ids = { id }, names = { SpellName(id) }, hourly = HOURLY[id], other = OTHER[id] }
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
    local ok, dead = pcall(UnitIsDeadOrGhost, "player")
    return not (ok and Readable(dead) and dead)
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

-- after a transmute: its ready time (the game's cooldown once it shows, else the default)
local function OnCast(id)
    db().transmuteKnown[id] = true
    db().transmutes[id] = time() + DEFAULT_CD[id]
    warnedThisSession[id] = nil
    C_Timer.After(1, function() pcall(Sync) end)
end

function T.Init()
    local d = db()
    d.transmutes = type(d.transmutes) == "table" and d.transmutes or {}         -- spell ID -> time() it's ready
    d.transmuteKnown = type(d.transmuteKnown) == "table" and d.transmuteKnown or {} -- spell ID -> true
    d.transmuteHidden = type(d.transmuteHidden) == "table" and d.transmuteHidden or {} -- spell ID -> true
    if d.transmuteWarn ~= "all" and d.transmuteWarn ~= "arcanite" and d.transmuteWarn ~= "off" then
        d.transmuteWarn = ns.DEFAULTS.transmuteWarn
    end
    pcall(FindStudy)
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
            if not DEFAULT_CD[spellID] and not study and SpellName(spellID) == STUDY_NAME then AddStudy(spellID) end
            if DEFAULT_CD[spellID] then pcall(OnCast, spellID) end
        else
            local ok, found = pcall(ScanTradeSkills)
            if ok and found then pcall(Sync) end
        end
    end)
    -- (a few seconds after login: the game's cooldowns are in, then check every 10 s)
    C_Timer.After(6, function() pcall(Sync) end)
    C_Timer.NewTicker(CHECK_EVERY, function()
        local ok, err = pcall(Check)
        if not ok then Print("|cffff5555error (transmutes):|r " .. tostring(err)) end
    end)
end

-- /bsent status and /bsent transmutes
function T.Report(onlyIfAny)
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


-- /bsent transmutes forget: drop the remembered transmutes of this character
function T.Forget()
    if db() then wipe(db().transmutes); wipe(db().transmuteKnown); wipe(db().transmuteHidden) end
    wipe(warnedThisSession)
end

local function SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, icon = pcall(C_Spell.GetSpellTexture, id)
        if ok and Readable(icon) and icon then return icon end
    end
    return "Interface\\Icons\\INV_Misc_Stonetablet_05"
end

-- bars for the frame: one per (shared) cooldown that is ready, until you transmute again
function T.Entries()
    local out = {}
    local list = db() and db().transmutes
    if not list then return out end
    local now = time()
    local ready = {}
    for id, readyAt in pairs(list) do
        if Enabled(id) and now >= readyAt then ready[#ready + 1] = id end
    end
    if #ready == 0 then return out end
    for _, gr in ipairs(Groups(ready)) do
        local name = SpellName(gr.id)
        local action
        if db().clickable and not InCombatLockdown() then
            local id = gr.id
            if id == SALT_SHAKER then
                -- (use the Salt Shaker, if it's in your bags)
                if ItemCount(SALT_SHAKER_ITEM) > 0 then
                    action = { type = "item", value = "item:" .. SALT_SHAKER_ITEM, tip = "Click to use the Salt Shaker" }
                end
            elseif id == study then
                action = { type = "spell", value = name, tip = "Click to cast " .. name }
            else
                -- (the first click opens the recipe in its profession, the next one makes it)
                action = { type = "none", value = name, onClick = function() OnBarClick(id) end,
                           tip = TradeSkillReady(id) and ("Click to make " .. name)
                                 or ("Click to open " .. name .. ", then click again to make it") }
            end
        end
        out[#out + 1] = { kind = "sleeping", label = gr.text, icon = SpellIcon(gr.id),
                          timeText = "|cff00ff00ready|r", progress = 1, sort = 0, action = action,
                          key = "transmute:" .. table.concat(gr.ids, ",") } -- (Alt+Right-click: hide these)
    end
    return out
end

-- Alt+Right-click on a transmute bar: hide those transmutes (only them), and undo that.
-- key = "transmute:17187,17559" (the spell IDs on that bar). Returns their names.
function T.Hide(key, hide)
    local names = {}
    for id in key:gmatch("%d+") do
        id = tonumber(id)
        db().transmuteHidden[id] = hide or nil
        names[#names + 1] = SpellName(id)
    end
    return table.concat(names, ", ")
end

-- /bsent transmutes show: show every hidden transmute again
function T.ShowAll()
    wipe(db().transmuteHidden)
end
