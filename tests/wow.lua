-- A fake WoW client for Buff Sentinel's tests: just enough of the game's API
-- for the addon to load and run, with a clock the tests move forward.
--
--   local C = W.new{ class = "MAGE", level = 60 }
--   C:learn("Frost Armor", 168)
--   C:login()
--   C:buff("Frost Armor", { id = 168, duration = 1800, remaining = 200 })
--   C:advance(30)                     -- 30 seconds of game time
--   assert(C:warned("Frost Armor"))
--
-- Everything here is a model of the game, not the game: how Forever really
-- answers (secret values, what a lookup returns) still needs checking in game.
local W = {}
W.WRAP = 4294967.296 -- (2^32 ms: how far ahead a cooldown from before the client started can report its start)

local function noop() end

local function copy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local t = {}
    seen[v] = t
    for k, x in pairs(v) do t[copy(k, seen)] = copy(x, seen) end
    return t
end
W.copy = copy

-- text without colour codes
local function plain(s)
    if type(s) ~= "string" then return s end
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
W.plain = plain

---------------------------------------------------------------------------
-- Assertions
---------------------------------------------------------------------------
function W.ok(v, msg) if not v then error(msg or "expected true", 2) end return v end
function W.no(v, msg) if v then error(msg or ("expected nothing, got " .. tostring(v)), 2) end end
function W.eq(a, b, msg)
    if a ~= b then error(string.format("%s: expected %s, got %s", msg or "eq", tostring(b), tostring(a)), 2) end
end

---------------------------------------------------------------------------
-- The TOC's files, in load order
---------------------------------------------------------------------------
function W.tocFiles()
    local files = {}
    for line in io.lines(W.root .. "BuffSentinel.toc") do
        line = line:gsub("\r", ""):match("^%s*(.-)%s*$")
        if line ~= "" and not line:match("^#") then files[#files + 1] = line end
    end
    return files
end

---------------------------------------------------------------------------
-- Frames, textures and font strings
---------------------------------------------------------------------------
local Methods = {}
local ObjectMeta = {
    __index = function(_, k)
        local m = Methods[k]
        if m then return m end
        -- any other API method (capitalised, as all of WoW's are) does nothing;
        -- lower-case keys are the addon's own fields: nil until it sets them
        if type(k) == "string" and k:match("^%u") then return noop end
        return nil
    end,
}

local function makeObject(C, kind, name, parent)
    local o = setmetatable({
        _C = C, _kind = kind, _name = name, _parent = parent, _children = {}, _scripts = {}, _hooks = {},
        _events = {}, _unitEvents = {}, _shown = true, _attrs = {}, _points = {}, _alpha = 1,
    }, ObjectMeta)
    if type(parent) == "table" and parent._children then table.insert(parent._children, o) end
    if kind ~= "Texture" and kind ~= "FontString" then table.insert(C.frames, o) end
    if name then C.env[name] = o end
    return o
end

function Methods.SetScript(self, n, fn) self._scripts[n] = fn end
function Methods.GetScript(self, n) return self._scripts[n] end
function Methods.HookScript(self, n, fn)
    self._hooks[n] = self._hooks[n] or {}
    table.insert(self._hooks[n], fn)
end
function Methods.RegisterEvent(self, e) self._events[e] = true end
function Methods.UnregisterEvent(self, e) self._events[e] = nil self._unitEvents[e] = nil end
function Methods.UnregisterAllEvents(self) self._events, self._unitEvents = {}, {} end
function Methods.RegisterUnitEvent(self, e, u1, u2) self._unitEvents[e] = { u1, u2 } end
function Methods.IsEventRegistered(self, e) return self._events[e] or self._unitEvents[e] ~= nil end
function Methods.Show(self) self._shown = true end
function Methods.Hide(self) self._shown = false end
function Methods.SetShown(self, on) self._shown = on and true or false end
function Methods.IsShown(self) return self._shown end
function Methods.IsVisible(self)
    local o = self
    while type(o) == "table" and o._shown ~= nil do
        if not o._shown then return false end
        o = o._parent
    end
    return true
end
function Methods.SetAlpha(self, a) self._alpha = a end
function Methods.GetAlpha(self) return self._alpha end
function Methods.SetPoint(self, ...) table.insert(self._points, { ... }) end
function Methods.GetPoint(self, i)
    local p = self._points[i or 1]
    if not p then return nil end
    return unpack(p)
end
function Methods.ClearAllPoints(self) self._points = {} self._anchor = nil end
function Methods.SetAllPoints(self, rel) self._anchor = rel or self._parent end
function Methods.SetAttribute(self, k, v) self._attrs[k] = v end
function Methods.GetAttribute(self, k) return self._attrs[k] end
function Methods.CreateTexture(self) return makeObject(self._C, "Texture", nil, self) end
function Methods.CreateFontString(self) return makeObject(self._C, "FontString", nil, self) end
function Methods.SetText(self, t) self._text = t end
function Methods.GetText(self) return self._text end
function Methods.SetTextColor(self, r, g, b, a) self._color = { r, g, b, a } end
function Methods.SetWidth(self, w) self._width = w end
function Methods.GetWidth(self) return self._width or 200 end
function Methods.SetHeight(self, h) self._height = h end
function Methods.GetHeight(self) return self._height or 24 end
function Methods.SetSize(self, w, h) self._width, self._height = w, h end
function Methods.SetFrameLevel(self, l) self._level = l end
function Methods.GetFrameLevel(self) return self._level or 1 end
function Methods.GetFrameStrata() return "MEDIUM" end
function Methods.GetButtonState() return "NORMAL" end
function Methods.IsMouseOver() return false end
function Methods.NumLines() return 0 end
function Methods.EnableMouse(self, on) self._mouse = on and true or false end
function Methods.IsMouseEnabled(self) return self._mouse end
function Methods.GetName(self) return self._name end
function Methods.GetParent(self) return self._parent end
function Methods.SetValue(self, v) self._value = v end
function Methods.GetValue(self) return self._value end
function Methods.IsOwned() return false end
function Methods.SetDesaturated(self, on) self._desaturated = on end

-- run a script and its hooks, as the game does
local function RunScript(o, name, ...)
    local fn = o._scripts[name]
    if fn then fn(o, ...) end
    for _, h in ipairs(o._hooks[name] or {}) do h(o, ...) end
end
W.RunScript = RunScript

---------------------------------------------------------------------------
-- The client
---------------------------------------------------------------------------
local Client = {}
Client.__index = Client

W.clients = {} -- (every client a test made: the runner checks their chat for errors)

-- opts: class, level, now (GetTime at start), time (time() at start), saved = { db, global }
function W.new(opts)
    opts = opts or {}
    local C = setmetatable({}, Client)
    C.opts = opts
    C.class = opts.class or "MAGE"
    C.level = opts.level or 60
    C.now = opts.now or 5000
    C.epoch = (opts.time or 1800000000) - C.now
    C.combat, C.dead, C.resting, C.alt = false, false, false, false
    C.instance, C.instanceID, C.instanceName, C.mapID = nil, nil, nil, 1453
    C.group, C.raid, C.role = {}, false, "NONE"
    C.units = {}          -- target, focus, mouseover, boss1 ... -> { name, dead, guid }
    C.auras = {}          -- your buffs, in order
    C.spells = {}         -- id -> { id, name, known, passive, icon, cd = { start, dur } }
    C.items = {}          -- id -> { id, name, count, cd = { start, dur }, spell = { name, id }, icon, equipLoc }
    C.equip = {}          -- inventory slot -> item id
    C.enchants = {}       -- inventory slot -> { name, expires (GetTime), charges }
    C.professions = {}    -- { name, rank, line }
    C.recipes = {}        -- recipe spell id -> profession name
    C.openProfession = nil
    C.tracking = {}       -- { name, active, texture }
    C.loot, C.lootable = {}, {}
    C.resetIn = 4 * 3600  -- GetQuestResetTime
    C.addons = {}
    C.frames, C.timers = {}, {}
    C.chat, C.warnings, C.whispers, C.casts, C.used, C.macros = {}, {}, {}, {}, {}, {}
    C.crafted, C.opened, C.sounds = {}, {}, 0
    -- models of how the game hides things (see the review tests)
    C.spellInfoHiddenInCombat = false
    C.aurasHiddenInCombat = false
    table.insert(W.clients, C)
    C:makeEnv()
    C:loadAddon(opts.saved)
    return C
end

-- A new session for the same character: its saved variables, `gap` seconds later.
function W.relog(old, gap, opts)
    opts = copy(opts or old.opts)
    opts.saved = old:saved()
    opts.time = old:time() + (gap or 0)
    return W.new(opts)
end

function Client:time() return math.floor(self.epoch + self.now) end

function Client:makeEnv()
    local C = self
    local env = setmetatable({}, { __index = _G })
    C.env = env
    env._G = env
    env.time = function() return C:time() end
    env.GetTime = function() return C.now end
    env.print = function(...)
        local t = {}
        for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
        table.insert(C.chat, plain(table.concat(t, " ")))
    end
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.issecretvalue = function(v) return type(v) == "table" and rawget(v, "__secret") ~= nil end
    env.SlashCmdList = {}
    env.CreateFrame = function(kind, name, parent) return makeObject(C, kind, name, parent) end
    env.UIParent = makeObject(C, "Frame", "UIParent")
    env.WorldFrame = makeObject(C, "Frame", "WorldFrame")
    env.GameTooltip = makeObject(C, "GameTooltip", "GameTooltip")
    env.SettingsPanel = makeObject(C, "Frame", "SettingsPanel")
    env.SettingsPanel:Hide()
    env.ProfessionsFrame = makeObject(C, "Frame", "ProfessionsFrame")
    env.ProfessionsFrame:Hide()
    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) table.insert(C.chat, plain(msg)) end }
    env.RaidWarningFrame = {}
    env.RaidNotice_AddMessage = function(_, msg) table.insert(C.warnings, plain(msg)) end
    env.ChatTypeInfo = { RAID_WARNING = { r = 1, g = 0.3, b = 0 } }
    env.SOUNDKIT = { RAID_WARNING = 8959 }
    env.PlaySound = function() C.sounds = C.sounds + 1 end
    env.RegisterStateDriver = noop
    env.InCombatLockdown = function() return C.combat end
    env.IsAltKeyDown = function() return C.alt end
    env.LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", ROGUE = "Rogue", HUNTER = "Hunter", MAGE = "Mage",
        WARLOCK = "Warlock", PRIEST = "Priest", DRUID = "Druid", PALADIN = "Paladin", SHAMAN = "Shaman" }
    env.UNKNOWNOBJECT = "Unknown"
    env.NORMAL_FONT_COLOR = { r = 1, g = 0.82, b = 0 }
    env.C_AddOns = { IsAddOnLoaded = function(n) return C.addons[n] or false end }
    env.C_Texture = { GetAtlasInfo = function() return nil end } -- (no atlases: the plain fallbacks)

    -- timers
    env.C_Timer = {
        After = function(d, fn) table.insert(C.timers, { at = C.now + d, fn = fn }) end,
        NewTicker = function(d, fn, n)
            local t = { at = C.now + d, fn = fn, every = d, left = n }
            table.insert(C.timers, t)
            return { Cancel = function() t.cancelled = true end, IsCancelled = function() return t.cancelled end }
        end,
    }

    -- you
    local function member(u)
        local i = type(u) == "string" and tonumber(u:match("^party(%d)$") or u:match("^raid(%d+)$"))
        return i and C.group[i]
    end
    env.UnitClass = function(u)
        if u == "player" then return env.LOCALIZED_CLASS_NAMES_MALE[C.class], C.class end
        local m = member(u)
        if m then return env.LOCALIZED_CLASS_NAMES_MALE[m.class], m.class end
        return nil
    end
    env.UnitLevel = function(u) return u == "player" and C.level or 60 end
    env.UnitExists = function(u)
        if u == "player" then return true end
        return member(u) ~= nil or C.units[u] ~= nil
    end
    env.UnitIsUnit = function(a, b) return a == b end
    env.UnitIsDeadOrGhost = function(u)
        if u == "player" then return C.dead end
        local m = member(u) or C.units[u]
        return m and m.dead or false
    end
    env.UnitIsConnected = function(u)
        local m = member(u)
        return not m or m.online ~= false
    end
    env.UnitName = function(u)
        if u == "player" then return "Tester" end
        local m = member(u) or C.units[u]
        return m and m.name
    end
    env.GetUnitName = function(u) return env.UnitName(u) end
    env.UnitGUID = function(u)
        if u == "player" then return "Player-1-00000001" end
        local m = C.units[u]
        return m and m.guid
    end
    env.UnitGroupRolesAssigned = function() return C.role end
    env.GetNumGroupMembers = function() return #C.group > 0 and #C.group + 1 or 0 end
    env.IsInRaid = function() return C.raid end
    env.GetRaidRosterInfo = function(i) local m = C.group[i] return m and m.name, 0, m and m.sub or 1 end
    env.IsInInstance = function() return C.instance ~= nil, C.instance or "none" end
    env.GetInstanceInfo = function()
        return C.instanceName or "Eastern Kingdoms", C.instance or "none", 0, "", 5, 0, false, C.instanceID or 0
    end
    env.C_Map = { GetBestMapForUnit = function() return C.mapID end }
    env.IsResting = function() return C.resting end
    env.IsXPUserDisabled = function() return false end
    env.GetQuestResetTime = function() return C.resetIn end

    -- buffs
    local function auraCopy(a)
        if C.combat and C.aurasHiddenInCombat then return nil end
        return copy(a)
    end
    env.C_UnitAuras = {
        GetAuraDataByIndex = function(u, i)
            if u ~= "player" or not C.auras[i] then return nil end
            return auraCopy(C.auras[i])
        end,
        GetAuraDataBySpellName = function(u, name)
            if u ~= "player" then return nil end
            for _, a in ipairs(C.auras) do if a.name == name then return auraCopy(a) end end
            return nil
        end,
    }
    env.C_Minimap = {
        GetNumTrackingTypes = function() return #C.tracking end,
        GetTrackingInfo = function(i) return copy(C.tracking[i]) end,
    }

    -- spells (by name only the ones you know, as in game)
    local function spellBy(x)
        if type(x) == "number" then return C.spells[x] end
        for _, s in pairs(C.spells) do if s.name == x and s.known then return s end end
        return nil
    end
    env.C_Spell = {
        GetSpellInfo = function(x)
            if C.spellInfoHiddenInCombat and C.combat then return nil end
            local s = spellBy(x)
            return s and { name = s.name, spellID = s.id, iconID = s.icon }
        end,
        GetSpellName = function(id) local s = C.spells[id] return s and s.name end,
        GetSpellTexture = function(x) local s = spellBy(x) return s and s.icon end,
        GetSpellCooldown = function(id)
            local s = C.spells[id]
            local cd = s and s.cd
            return { startTime = cd and cd.start or 0, duration = cd and cd.dur or 0, isEnabled = true }
        end,
        IsSpellPassive = function(id) local s = C.spells[id] return s and s.passive or false end,
    }
    env.C_SpellBook = {
        IsSpellKnown = function(id) local s = C.spells[id] return s and s.known or false end,
        FindSpellBookSlotForSpell = function() return nil end,
    }
    env.IsPlayerSpell = function(id) local s = C.spells[id] return s and s.known or false end

    -- items
    local function itemBy(x)
        if type(x) == "number" then return C.items[x] end
        if type(x) == "string" then
            local id = tonumber(x:match("item:(%d+)"))
            if id then return C.items[id] end
            for _, it in pairs(C.items) do if it.name == x then return it end end
        end
        return nil
    end
    env.C_Item = {
        GetItemCount = function(x) local it = itemBy(x) return it and it.count or 0 end,
        GetItemNameByID = function(id) local it = C.items[id] return it and it.name end,
        GetItemIconByID = function(id) local it = C.items[id] return it and (it.icon or 134400) end,
        GetItemSpell = function(id)
            local it = C.items[id]
            if it and it.spell then return it.spell.name, it.spell.id end
            return nil
        end,
        GetItemInfoInstant = function(x)
            local it = itemBy(x)
            if not it then return nil end
            return it.id, "Weapon", "", it.equipLoc or "INVTYPE_WEAPON", it.icon
        end,
        RequestLoadItemDataByID = noop,
    }
    env.C_Container = {
        GetItemCooldown = function(id)
            local it = C.items[id]
            if it and it.cd then return it.cd.start, it.cd.dur, 1 end
            return 0, 0, 1
        end,
    }
    env.GetInventoryItemID = function(_, slot) return C.equip[slot] end
    env.GetInventoryItemLink = function(_, slot)
        local id = C.equip[slot]
        local it = id and C.items[id]
        return it and string.format("|cffffffff|Hitem:%d::|h[%s]|h|r", id, it.name)
    end
    env.GetInventoryItemTexture = function(_, slot)
        local id = C.equip[slot]
        local it = id and C.items[id]
        return it and (it.icon or 135274)
    end

    -- weapon enchants (the old API, and the tooltip line the addon reads names and charges from)
    env.GetWeaponEnchantInfo = function()
        local function one(slot)
            local e = C.enchants[slot]
            if not e then return false, 0, 0, 0 end
            return true, math.max(0, e.expires - C.now) * 1000, e.charges or 0, 1
        end
        local a, b, c, d = one(16)
        return a, b, c, d, one(17)
    end
    env.C_TooltipInfo = {
        GetInventoryItem = function(_, slot)
            local id = C.equip[slot]
            local it = id and C.items[id]
            if not it then return nil end
            local lines = { { leftText = it.name } }
            local e = C.enchants[slot]
            if e then
                local mins = math.max(1, math.ceil((e.expires - C.now) / 60))
                local text = string.format("%s (%d min)", e.name, mins)
                if e.charges and e.charges > 0 then text = text .. string.format(" (%d Charges)", e.charges) end
                lines[#lines + 1] = { leftText = text }
            end
            return { lines = lines }
        end,
    }

    -- professions
    env.GetProfessions = function()
        return C.professions[1] and 1 or nil, C.professions[2] and 2 or nil
    end
    env.GetProfessionInfo = function(i)
        local p = C.professions[i]
        if not p then return nil end
        return p.name, 136240, p.rank, 300, 0, 0, p.line
    end
    -- GetRecipeInfo answers for a recipe you know while any profession window
    -- is open (a model: whether Forever checks the window is unknown)
    local LINES = { Alchemy = 171, Tailoring = 197, Leatherworking = 165 }
    env.C_TradeSkillUI = {
        IsTradeSkillReady = function() return C.openProfession ~= nil end,
        -- the open profession window (C.baseProfessionInfo = false: the API answers nothing)
        GetBaseProfessionInfo = function()
            if not C.openProfession or C.baseProfessionInfo == false then return nil end
            return { professionID = LINES[C.openProfession], professionName = C.openProfession }
        end,
        GetRecipeInfo = function(id)
            if C.openProfession and C.recipes[id] then return { recipeID = id, learned = true } end
            return nil
        end,
        OpenRecipe = function(id) table.insert(C.opened, id) end,
        CraftRecipe = function(id, n) table.insert(C.crafted, id) end,
    }

    -- loot
    env.GetNumLootItems = function() return #C.loot end
    env.GetLootSlotLink = function(i) local l = C.loot[i] return l and l.link end
    env.GetLootSlotInfo = function(i) local l = C.loot[i] return l and 133784, l and l.name end
    env.GetLootSourceInfo = function(i) local l = C.loot[i] return l and l.source, 1 end
    env.CanLootUnit = function(guid) return C.lootable[guid] or false end

    -- chat
    local function send(msg, kind, _, target)
        table.insert(C.whispers, { msg = msg, kind = kind, target = target })
    end
    env.C_ChatInfo = { SendChatMessage = send }
    env.SendChatMessage = send

    -- the options panel: settings that store their value; the rest only takes calls
    local stubMeta = {}
    stubMeta.__index = function() return function() return setmetatable({}, stubMeta) end end
    local function stub() return setmetatable({}, stubMeta) end
    env.Settings = setmetatable({
        RegisterVerticalLayoutCategory = function() return stub(), stub() end,
        RegisterVerticalLayoutSubcategory = function() return stub(), stub() end,
        RegisterAddOnSetting = function(_, _, key, tbl, _, _, default)
            local s = { key = key, tbl = tbl, default = default }
            function s:SetValueChangedCallback(fn) self.cb = fn end
            function s:GetValue() return self.tbl[self.key] end
            function s:SetValue(v)
                self.tbl[self.key] = v
                if self.cb then self.cb(self, v) end
            end
            if tbl[key] == nil then tbl[key] = default end
            return s
        end,
    }, stubMeta)
    env.CreateSettingsListSectionHeaderInitializer = function() return stub() end
    env.MinimalSliderWithSteppersMixin = { Label = { Right = 1 } }
end

function Client:loadAddon(saved)
    self.ns = {}
    for _, file in ipairs(W.tocFiles()) do
        local chunk = assert(loadfile(W.root .. file))
        setfenv(chunk, self.env)
        chunk("BuffSentinel", self.ns)
    end
    -- (the game sets the saved variables after the files ran, before login)
    if saved then
        self.env.BuffSentinelDB = copy(saved.db)
        self.env.BuffSentinelGlobal = copy(saved.global)
    end
end

function Client:saved()
    return { db = copy(self.env.BuffSentinelDB), global = copy(self.env.BuffSentinelGlobal) }
end

---------------------------------------------------------------------------
-- Events and time
---------------------------------------------------------------------------
function Client:fire(event, ...)
    local unit = ...
    local list = {}
    for i, f in ipairs(self.frames) do list[i] = f end
    for _, f in ipairs(list) do
        local ue = f._unitEvents[event]
        if f._events[event] or (ue and (unit == ue[1] or unit == ue[2])) then
            local fn = f._scripts.OnEvent
            if fn then fn(f, event, ...) end
        end
    end
end

function Client:runTimers()
    for _ = 1, 100000 do
        local best
        for _, t in ipairs(self.timers) do
            if not t.cancelled and t.at <= self.now and (not best or t.at < best.at) then best = t end
        end
        if not best then return end
        if best.every then
            best.at = best.at + best.every
            if best.left then
                best.left = best.left - 1
                if best.left <= 0 then best.cancelled = true end
            end
        else
            best.cancelled = true
        end
        best.fn()
    end
    error("timers never settle")
end

function Client:expireAuras()
    local changed = false
    for i = #self.auras, 1, -1 do
        local a = self.auras[i]
        if a.expirationTime > 0 and a.expirationTime <= self.now then
            table.remove(self.auras, i)
            changed = true
        end
    end
    if changed then self:fire("UNIT_AURA", "player") end
    -- (a weapon enchant whose time is up is gone, as in game)
    for slot, e in pairs(self.enchants) do
        if e.expires <= self.now then
            self.enchants[slot] = nil
            self:fire("UNIT_INVENTORY_CHANGED", "player")
        end
    end
end

-- Move the clock `sec` seconds, in steps of `step` (default 0.25 s, the
-- addon's update rate): timers run, buffs run out, OnUpdate scripts run.
function Client:advance(sec, step)
    step = step or 0.25
    local done = 0
    while done < sec - 1e-9 do
        local d = math.min(step, sec - done)
        done = done + d
        self.now = self.now + d
        self:expireAuras()
        self:runTimers()
        for _, f in ipairs(self.frames) do
            local fn = f._scripts.OnUpdate
            if fn and f:IsVisible() then fn(f, d) end
        end
    end
end

-- Log in: the login events, then 6 seconds (the addon stays quiet for 5)
function Client:login()
    self:fire("PLAYER_LOGIN")
    self:fire("PLAYER_ENTERING_WORLD", true, false)
    self:advance(6)
end

function Client:enterCombat()
    self:fire("PLAYER_REGEN_DISABLED") -- (the game fires it just before lockdown starts)
    self.combat = true
end

function Client:leaveCombat()
    self.combat = false
    self:fire("PLAYER_REGEN_ENABLED")
end

function Client:die()
    self.dead = true
    self:fire("PLAYER_DEAD")
    self.auras = {}
    self:fire("UNIT_AURA", "player")
end

function Client:revive()
    self.dead = false
    self:fire("PLAYER_ALIVE")
end

function Client:enterInstance(kind, id, name)
    self.instance, self.instanceID, self.instanceName = kind, id, name
    self:fire("PLAYER_ENTERING_WORLD", false, false)
end

---------------------------------------------------------------------------
-- Setup helpers
---------------------------------------------------------------------------
-- a spell you know (known = false: exists, not learned)
function Client:learn(name, id, o)
    o = o or {}
    self.spells[id] = { id = id, name = name, known = o.known ~= false, passive = o.passive,
                        icon = o.icon or (100000 + id), cd = o.cd }
    return self.spells[id]
end

function Client:item(id, name, o)
    o = o or {}
    self.items[id] = { id = id, name = name, count = o.count or 1, cd = o.cd, spell = o.spell,
                       icon = o.icon, equipLoc = o.equipLoc }
    return self.items[id]
end

-- a buff on you; o: id, duration (0 = no time limit), remaining, stacks, source
function Client:buff(name, o)
    o = o or {}
    local dur = o.duration or 1800
    local rem = o.remaining or dur
    for i = #self.auras, 1, -1 do
        if self.auras[i].name == name then table.remove(self.auras, i) end
    end
    table.insert(self.auras, { name = name, spellId = o.id, duration = dur,
        expirationTime = dur == 0 and 0 or self.now + rem, icon = o.icon or 136000,
        applications = o.stacks or 0, sourceUnit = o.source or "player" })
    self:fire("UNIT_AURA", "player")
end

function Client:unbuff(name)
    for i = #self.auras, 1, -1 do
        if self.auras[i].name == name then table.remove(self.auras, i) end
    end
    self:fire("UNIT_AURA", "player")
end

-- you cast a spell (the spell's own cooldown is whatever the test set)
function Client:cast(id)
    self:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-0", id)
end

function Client:slash(msg)
    self.env.SlashCmdList.BUFFSENTINEL(msg)
end

---------------------------------------------------------------------------
-- Looking at the result
---------------------------------------------------------------------------
-- the bars shown, top to bottom: { label, time, row, index }
function Client:bars()
    local out = {}
    local BW = self.env.BuffSentinelFrame
    if not BW or BW._alpha == 0 then return out end
    for _, row in ipairs(BW._children) do
        if rawget(row, "name") and row._shown then
            out[#out + 1] = { label = plain(row.name._text or ""), time = plain(row.time._text or ""),
                              row = row, index = #out + 1 }
        end
    end
    return out
end

-- the first bar whose label contains `text`
function Client:bar(text)
    for _, b in ipairs(self:bars()) do
        if b.label:find(text, 1, true) then return b end
    end
    return nil
end

function Client:barLabels()
    local t = {}
    for _, b in ipairs(self:bars()) do t[#t + 1] = b.label .. " [" .. b.time .. "]" end
    return table.concat(t, "; ")
end

local function actionButton(C, b)
    local btn = C.env["BuffSentinelAction" .. b.index]
    if btn and btn._shown and btn._anchor == b.row and not C.combat then return btn end
    return nil
end

-- Left-click a bar. Returns what its click did ("spell", "item", "macro",
-- "none" = the addon's own click only), or nil when the bar has no click.
function Client:click(text)
    local b = W.ok(self:bar(text), "no bar with " .. text .. " (bars: " .. self:barLabels() .. ")")
    local btn = actionButton(self, b)
    if not btn then return nil end
    local a = btn._attrs
    if a.type1 == "spell" then table.insert(self.casts, a.spell1)
    elseif a.type1 == "item" then table.insert(self.used, a.item1)
    elseif a.type1 == "macro" then table.insert(self.macros, a.macrotext1) end
    RunScript(btn, "OnClick", "LeftButton", true)
    RunScript(btn, "OnClick", "LeftButton", false)
    return a.type1 or "none"
end

-- Alt+Right-click a bar (on its click button if it has one, else on the bar)
function Client:altRightClick(text)
    local b = W.ok(self:bar(text), "no bar with " .. text .. " (bars: " .. self:barLabels() .. ")")
    self.alt = true
    local btn = actionButton(self, b)
    if btn then
        RunScript(btn, "OnClick", "RightButton", false)
    else
        W.ok(b.row._mouse, "the bar takes no clicks")
        RunScript(b.row, "OnMouseUp", "RightButton")
    end
    self.alt = false
end

local function find(list, text)
    for _, line in ipairs(list) do
        local s = type(line) == "table" and line.msg or line
        if s:find(text, 1, true) then return s end
    end
    return nil
end

-- a center-screen warning containing `text`
function Client:warned(text) return find(self.warnings, text) end
-- a chat line containing `text`
function Client:said(text) return find(self.chat, text) end

function Client:clearLog()
    self.chat, self.warnings, self.whispers, self.casts, self.used, self.macros = {}, {}, {}, {}, {}, {}
    self.crafted, self.opened = {}, {}
end

return W
