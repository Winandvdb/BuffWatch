-- Buff Sentinel: the frame and its bars, in the game's own modern HUD style (as
-- HealKit does it): icons in the action-bar icon frame, bars in the bronze
-- unit-frame trim, filled with the cast bar's art. Every atlas is checked first;
-- a missing one falls back to a plain texture, so a different client never
-- breaks the display. Also the click buttons over the bars. Core.lua builds the
-- list of bars (entries) and hands it to Bars.Show.
local _, ns = ...
local FormatTime, HasAtlas = ns.FormatTime, ns.HasAtlas

local Bars = {}
ns.Bars = Bars

local BW = CreateFrame("Frame", "BuffSentinelFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
ns.frame = BW

local ROW_H, PAD = 24, 3
local rows = {}

local function FirstAtlas(...)
    for i = 1, select("#", ...) do
        local name = select(i, ...)
        if HasAtlas(name) then return name end
    end
    return nil
end

local ART -- filled on first use (atlases are only checked once the UI exists)
local function GetArt()
    if ART then return ART end
    ART = {
        slot     = FirstAtlas("ui-hud-actionbar-iconframe-slot"),
        iconRing = FirstAtlas("UI-HUD-ActionBar-IconFrame"),
        fill     = FirstAtlas("ui-castingbar-filling-standard"),
        fillLow  = FirstAtlas("ui-castingbar-filling-interrupted", "ui-castingbar-interrupted"),
        fillChan = FirstAtlas("ui-castingbar-filling-channel"),
        barBg    = FirstAtlas("ui-castingbar-background"),
        spark    = FirstAtlas("ui-castingbar-pip"),
    }
    return ART
end

-- The bronze trim: Blizzard's unit-frame trim cut out of the player frame art
-- (file 8036209, stored 2x). Coordinates measured by HealKit (FrameArt.lua).
local TRIM_FILE, TRIM_FW, TRIM_FH, TRIM_C = 8036209, 2048, 1024, 6
local TRIM = {
    cornerTR = { 379, 23, 390, 34 }, cornerBR = { 379, 108, 390, 119 },
    top = { 350, 23, 351, 34 }, bottom = { 350, 108, 351, 119 }, right = { 379, 70, 390, 71 },
}
local TRIM_INSET = 3.5
local function TrimCoords(tex, r, mirror)
    local l, t = (1203 + r[1]) / TRIM_FW, (1 + r[2]) / TRIM_FH
    local rr, bb = (1203 + r[3] + 1) / TRIM_FW, (1 + r[4] + 1) / TRIM_FH
    if mirror then tex:SetTexCoord(rr, l, t, bb) else tex:SetTexCoord(l, rr, t, bb) end
end

local function TrimBorder(parent)
    local t = {}
    for _, k in ipairs({ "TL", "TR", "BL", "BR", "T", "B", "L", "R" }) do
        local tex = parent:CreateTexture(nil, "BORDER", nil, 2)
        tex:SetTexture(TRIM_FILE)
        tex:SetVertexColor(0.85, 0.85, 0.85) -- HealKit's default brightness: full gold reads too shiny
        t[k] = tex
    end
    TrimCoords(t.TR, TRIM.cornerTR) TrimCoords(t.TL, TRIM.cornerTR, true)
    TrimCoords(t.BR, TRIM.cornerBR) TrimCoords(t.BL, TRIM.cornerBR, true)
    TrimCoords(t.T, TRIM.top) TrimCoords(t.B, TRIM.bottom)
    TrimCoords(t.R, TRIM.right) TrimCoords(t.L, TRIM.right, true)
    local C = TRIM_C
    t.TL:SetSize(C, C) t.TL:SetPoint("TOPLEFT")
    t.TR:SetSize(C, C) t.TR:SetPoint("TOPRIGHT")
    t.BL:SetSize(C, C) t.BL:SetPoint("BOTTOMLEFT")
    t.BR:SetSize(C, C) t.BR:SetPoint("BOTTOMRIGHT")
    t.T:SetPoint("TOPLEFT", t.TL, "TOPRIGHT") t.T:SetPoint("BOTTOMRIGHT", t.TR, "BOTTOMLEFT")
    t.B:SetPoint("TOPLEFT", t.BL, "TOPRIGHT") t.B:SetPoint("BOTTOMRIGHT", t.BR, "BOTTOMLEFT")
    t.L:SetPoint("TOPLEFT", t.TL, "BOTTOMLEFT") t.L:SetPoint("BOTTOMRIGHT", t.BL, "TOPRIGHT")
    t.R:SetPoint("TOPLEFT", t.TR, "BOTTOMLEFT") t.R:SetPoint("BOTTOMRIGHT", t.BR, "TOPRIGHT")
    return t
end

local function CreateRow()
    local art = GetArt()
    local row = CreateFrame("Frame", nil, BW)
    row:SetHeight(ROW_H)

    -- icon: action-bar slot, the icon, the action-bar ring over it
    row.slot = CreateFrame("Frame", nil, row)
    row.slot:SetSize(ROW_H, ROW_H)
    row.slot:SetPoint("LEFT")
    local slotBg = row.slot:CreateTexture(nil, "BACKGROUND")
    slotBg:SetAllPoints()
    if art.slot then slotBg:SetAtlas(art.slot) else slotBg:SetColorTexture(0, 0, 0, 0.6) end
    row.icon = row.slot:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("TOPLEFT", 1, -1)
    row.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    row.icon:SetTexCoord(0.06, 0.94, 0.06, 0.94) -- (a slight crop keeps the corners under the ring)
    if art.iconRing then
        local ring = row.slot:CreateTexture(nil, "OVERLAY")
        ring:SetAtlas(art.iconRing)
        ring:SetPoint("TOPLEFT")
        ring:SetSize(ROW_H * 46 / 45, ROW_H)
    end

    -- bar: bronze trim around a cast-bar fill
    row.frame = CreateFrame("Frame", nil, row)
    row.frame:SetPoint("TOPLEFT", row.slot, "TOPRIGHT", 3, 0)
    row.frame:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    TrimBorder(row.frame)

    row.bar = CreateFrame("StatusBar", nil, row.frame)
    row.bar:SetPoint("TOPLEFT", TRIM_INSET, -TRIM_INSET)
    row.bar:SetPoint("BOTTOMRIGHT", -TRIM_INSET, TRIM_INSET)
    row.bar:SetMinMaxValues(0, 1)
    row.bar:SetStatusBarTexture(art.fill or "Interface\\TargetingFrame\\UI-StatusBar")
    row.barBg = row.bar:CreateTexture(nil, "BACKGROUND")
    row.barBg:SetAllPoints()
    if art.barBg then row.barBg:SetAtlas(art.barBg) else row.barBg:SetColorTexture(0, 0, 0, 0.7) end
    -- missing buffs: a calm dark-red wash instead of a flashing red bar
    row.missingBg = row.bar:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.missingBg:SetAllPoints()
    row.missingBg:SetColorTexture(0.16, 0.02, 0.02, 0.9)
    row.missingBg:Hide()

    row.spark = row.bar:CreateTexture(nil, "OVERLAY")
    if art.spark then
        row.spark:SetAtlas(art.spark)
        row.spark:SetSize(6, ROW_H - 4)
    else
        row.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
        row.spark:SetBlendMode("ADD")
        row.spark:SetSize(14, ROW_H + 4)
    end
    row.spark:Hide()

    -- text on its own layer above the spark
    local text = CreateFrame("Frame", nil, row.bar)
    text:SetAllPoints()
    text:SetFrameLevel(row.bar:GetFrameLevel() + 2)
    row.name = text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.time = text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.time:SetPoint("RIGHT", -4, 0)
    row.time:SetJustifyH("RIGHT")
    row.name:SetPoint("RIGHT", row.time, "LEFT", -4, 0)
    row.fillKind = "fill"
    return row
end

-- the fill art for a state ("fill" gold, "fillLow" red, "fillChan" green);
-- without the art, the classic texture tinted to the same colour
local FALLBACK_COLOR = { fill = { 1, 0.7, 0 }, fillLow = { 0.85, 0.1, 0.1 }, fillChan = { 0, 0.8, 0 } }
local function SetFill(row, kind)
    local art = GetArt()
    local atlas = art[kind]
    if row.fillKind ~= kind then
        row.fillKind = kind
        if atlas then
            row.bar:SetStatusBarTexture(atlas)
        elseif art.fill and kind ~= "fill" then
            row.bar:SetStatusBarTexture(art.fill) -- tinted below
        else
            row.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        end
    end
    if atlas then
        row.bar:SetStatusBarColor(1, 1, 1)
    else
        local c = FALLBACK_COLOR[kind]
        row.bar:SetStatusBarColor(c[1], c[2], c[3])
    end
end

local function SetBarValue(row, v)
    v = math.max(0, math.min(1, v or 0))
    row.bar:SetValue(v)
    local w = row.bar:GetWidth()
    if v > 0.005 and v < 0.995 and w and w > 0 then
        row.spark:ClearAllPoints()
        row.spark:SetPoint("CENTER", row.bar, "LEFT", w * v, 0)
        row.spark:Show()
    else
        row.spark:Hide()
    end
end

local function SavePosition()
    local p, _, rp, x, y = BW:GetPoint()
    if p then ns.db.point = { p, "UIParent", rp, x, y } end
end

-- (Edit Mode drags the frame and calls this when it lets go)
function ns.StopMoving()
    BW:StopMovingOrSizing()
    SavePosition()
end

function ns.ApplyLayout()
    BW:SetScale(ns.db.scale)
    BW:SetWidth(ns.db.width)
    BW:ClearAllPoints()
    local p = ns.db.point
    BW:SetPoint(p[1], UIParent, p[3], p[4], p[5])
    BW:EnableMouse(not ns.db.locked)
    if BW.SetBackdropColor then
        if ns.db.locked then
            BW:SetBackdropColor(0, 0, 0, 0)
            BW:SetBackdropBorderColor(0, 0, 0, 0)
        else
            BW:SetBackdropColor(0, 0, 0, 0.5)
            BW:SetBackdropBorderColor(1, 0.82, 0, 1)
        end
    end
end

local function BuildUI()
    if BW.SetBackdrop then
        BW:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 },
        })
    end
    BW:SetFrameStrata("MEDIUM")
    BW:SetClampedToScreen(true)
    BW:SetMovable(true)
    BW:RegisterForDrag("LeftButton")
    BW:SetScript("OnDragStart", function(self) if not ns.db.locked then self:StartMoving() end end)
    BW:SetScript("OnDragStop", function() ns.StopMoving() end)
    BW:SetScript("OnEnter", function(self)
        if ns.db.locked then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Buff Sentinel")
        GameTooltip:AddLine("Drag to move (or use Edit Mode). /bsent lock to lock.", 1, 1, 1)
        GameTooltip:Show()
    end)
    BW:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.ApplyLayout()
end

local function ChargeColor(ch)
    if ch < ns.db.chargeWarn then return 1, 0.15, 0.15 end
    if ch < ns.db.chargeWarn * 2 then return 1, 0.65, 0 end
    return 0.55, 0.75, 1
end

-- Entry kinds: "missing", "buff", "sleeping"
-- Smooth bars: a bar that follows the clock redraws its fill every frame
-- (the rest of the row, text included, updates 4 times a second).
-- row.anim = { up = true, start, dur } fills up; { ends, max } drains.
local function RowAnimate(self)
    local a = self.anim
    if not a then return end
    local now = GetTime()
    if a.up then
        SetBarValue(self, (now - a.start) / math.max(a.dur, 0.01))
    else
        SetBarValue(self, (a.ends - now) / math.max(a.max, 1))
    end
end

local function SetRow(row, e, flash, warnSec)
    if not row.animHooked then
        row.animHooked = true
        row:SetScript("OnUpdate", RowAnimate)
    end
    row.anim = nil
    row.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.name:SetTextColor(1, 1, 1)
    row.time:SetTextColor(1, 1, 1)
    row.icon:SetAlpha(1)

    if e.kind == "missing" then
        row.missingBg:Show()
        row.icon:SetDesaturated(true)
        row.icon:SetAlpha(0.8)
        SetBarValue(row, 0) -- empty: nothing left of it
        row.name:SetTextColor(1, 0.45, 0.4)
        row.name:SetText(e.label)
        if e.timeText then
            row.time:SetText(e.timeText)
        else
            row.time:SetText("Missing")
            row.time:SetTextColor(1, 0.45, 0.4, flash and 1 or 0.6) -- (a gentle pulse, only the word)
        end
        return
    end

    row.missingBg:Hide()
    row.icon:SetDesaturated(false)

    if e.kind == "sleeping" then
        SetFill(row, "fillChan")
        SetBarValue(row, e.progress)
        row.anim = e.anim -- (eating / sleeping countdowns fill smoothly)
        row.name:SetText(e.label)
        row.time:SetText(e.timeText or "")
        return
    end

    local rem = e.remaining
    local ws = e.warnSec or warnSec
    SetFill(row, (rem and rem ~= math.huge and rem <= ws) and "fillLow" or "fill")
    if not rem or rem == math.huge then
        SetBarValue(row, 1)
    else
        SetBarValue(row, rem / math.max(e.maxTime or rem, 1))
        row.anim = { ends = GetTime() + rem, max = math.max(e.maxTime or rem, 1) }
    end

    local label = e.label
    if e.charges and e.charges > 0 then
        local cr, cg, cb = ChargeColor(e.charges)
        if e.charges < ns.db.chargeWarn and flash then cr, cg, cb = 1, 1, 0 end
        label = string.format("%s |cff%02x%02x%02x%d|r", label,
            math.floor(cr * 255), math.floor(cg * 255), math.floor(cb * 255), e.charges)
    end
    row.name:SetText(label)
    row.time:SetText(FormatTime(rem))
    if e.low and flash then row.time:SetTextColor(1, 0.82, 0) end
end

local actionButtons = {}
-- (buttons are made only for bars with an action, so the list can have gaps:
-- bar 1 without one, bar 2 with one. # and ipairs stop at a gap, so keep the
-- highest index made and loop up to that.)
local maxActionButton = 0

-- The click buttons live in a holder the game itself hides in combat (a
-- secure state driver). Addon code can't hide a secure button once lockdown
-- has started, so without this a button that wasn't let go of in time stayed
-- clickable over a bar that had already gone (buff applied mid-fight).
local actionHolder = CreateFrame("Frame", "BuffSentinelActionHolder", UIParent)
actionHolder:SetAllPoints(UIParent)
RegisterStateDriver(actionHolder, "visibility", "[combat] hide; show")

-- Let go of every click button. Must run before combat lockdown starts
-- (PLAYER_REGEN_DISABLED): after that, secure buttons can't be touched.
local function ReleaseActionButtons()
    if InCombatLockdown() then return end
    for _, b in pairs(actionButtons) do -- (pairs: the list can have gaps)
        b:Hide()
        b:ClearAllPoints()
    end
end

-- Alt+Right-click on a bar: stop tracking its group (When to track: Off).
-- Works on every bar with a group, clickable or not, in combat too.
local HIDE_HINT = "Alt+Right-click to hide this"
local function BarTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(self.tipTitle or "Buff Sentinel")
    if self.tipText then GameTooltip:AddLine(self.tipText, 1, 1, 1) end
    if self.hideKey then GameTooltip:AddLine(HIDE_HINT, 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

local function BarClicked(self, button, down)
    if button == "RightButton" and IsAltKeyDown() and self.hideKey and ns.HideGroup then
        ns.HideGroup(self.hideKey)
    elseif button == "LeftButton" and down then
        -- remember what this button did when pressed: with "cast on key down" the
        -- press can apply the buff, the bar goes, and the bars below move up, so
        -- by the release this button can hold the next bar's action (a whisper)
        self.pressedSig = self.sig
    elseif button == "LeftButton" and not down and self.onClick then
        local pressed = self.pressedSig
        self.pressedSig = nil
        if pressed ~= nil and pressed ~= self.sig then return end -- (another bar's action by now)
        -- (extra work for a click, after the secure action: e.g. making a transmute)
        ns.Try(self.onClick)
    end
end

local function GetActionButton(i)
    local b = actionButtons[i]
    if b then return b end
    b = CreateFrame("Button", "BuffSentinelAction" .. i, actionHolder, "SecureActionButtonTemplate")
    -- (left: both, the template acts on the one matching the "cast on key down"
    -- setting; right has no secure action, only Alt+Right-click to hide)
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown", "RightButtonUp")
    b:HookScript("OnClick", BarClicked)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    b:SetScript("OnEnter", BarTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:Hide()
    actionButtons[i] = b
    maxActionButton = math.max(maxActionButton, i)
    return b
end

local function SetAction(b, a)
    local sig = a.type .. "|" .. a.value
    if b.sig == sig then return end
    b.sig = sig
    b:SetAttribute("spell1", nil)
    b:SetAttribute("item1", nil)
    b:SetAttribute("macrotext1", nil)
    b:SetAttribute("unit1", nil)
    b:SetAttribute("type1", a.type ~= "none" and a.type or nil) -- ("none": only a.onClick)
    if a.type == "spell" then
        b:SetAttribute("spell1", a.value)
        b:SetAttribute("unit1", "player")
    elseif a.type == "item" then
        b:SetAttribute("item1", a.value)
    else
        b:SetAttribute("macrotext1", a.value)
    end
end

-- Out of combat: one click button over each row that has an action.
local function UpdateActionButtons(entries, preview)
    if InCombatLockdown() then return end
    -- not while a click button is held down: moving actions between buttons
    -- mid-click makes the release act on another bar (next update catches up)
    for _, b in pairs(actionButtons) do
        if b:IsShown() and b:GetButtonState() == "PUSHED" then return end
    end
    local on = ns.db.clickable and ns.db.locked and not preview
    for i = 1, math.max(#entries, maxActionButton) do
        local e = entries[i]
        local a = on and e and e.action
        if a and rows[i] then
            local b = GetActionButton(i)
            SetAction(b, a)
            b.tipTitle, b.tipText, b.hideKey, b.onClick = e.label, a.tip, e.key, a.onClick
            b:SetFrameStrata(BW:GetFrameStrata())
            b:SetFrameLevel(rows[i]:GetFrameLevel() + 10)
            b:ClearAllPoints()
            b:SetAllPoints(rows[i])
            b:Show()
        elseif actionButtons[i] then
            actionButtons[i]:Hide()
            actionButtons[i]:ClearAllPoints()
        end
    end
end

Bars.Build = BuildUI                    -- at login, once the settings are loaded
Bars.ReleaseButtons = ReleaseActionButtons -- entering combat: first thing

-- Show these bars (entries from Core.lua's BuildEntries; preview: unlocked,
-- test mode, Edit Mode or the options open: no clicks).
function Bars.Show(entries, now, warnSec, preview)
    local db = ns.db
    local flash = (math.floor(now * 2) % 2) == 0
    for i, e in ipairs(entries) do
        local row = rows[i]
        if not row then
            row = CreateRow()
            rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", BW, "TOPLEFT", PAD, -PAD - (i - 1) * (ROW_H + PAD))
        row:SetPoint("TOPRIGHT", BW, "TOPRIGHT", -PAD, -PAD - (i - 1) * (ROW_H + PAD))
        SetRow(row, e, flash, warnSec)
        -- (rows take the mouse only while locked: unlocked, the frame behind them is dragged)
        row.hideKey, row.tipTitle = e.key, e.label
        if not row.mouseHooked then
            row.mouseHooked = true
            row:SetScript("OnMouseUp", BarClicked)
            row:SetScript("OnEnter", BarTip)
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        row:EnableMouse(db.locked and not preview and e.key ~= nil)
        row:Show()
    end
    for i = #entries + 1, #rows do rows[i]:Hide() end
    UpdateActionButtons(entries, preview)

    -- nothing to show: invisible and click-through (not :Hide(), that stops OnUpdate)
    if #entries == 0 then
        BW:SetAlpha(0)
        BW:EnableMouse(false)
    else
        BW:SetAlpha(1)
        BW:EnableMouse(not db.locked)
    end
    BW:SetHeight(math.max(#entries, 1) * (ROW_H + PAD) + PAD)
end
