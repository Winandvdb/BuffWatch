-- The global names Buff Sentinel may use (checked by tests/check.lua).
-- A name the addon reads that isn't listed here is reported: a typo in an API
-- name, or a new API (then add it here, after checking it exists in game).
return {
    -- globals the addon may write (saved variables and slash commands)
    writes = {
        "BuffSentinelDB", "BuffSentinelGlobal", "SLASH_BUFFSENTINEL1", "SLASH_BUFFSENTINEL2",
    },
    reads = {
        -- Lua
        "_G", "assert", "ipairs", "math", "next", "pairs", "pcall", "print", "select", "string", "table", "tonumber",
        "tostring", "type", "unpack", "time",
        -- WoW: saved variables, frames, UI
        "BuffSentinelDB", "BuffSentinelGlobal", "BackdropTemplateMixin", "CreateFrame", "UIParent", "WorldFrame",
        "GameTooltip", "DEFAULT_CHAT_FRAME", "RaidNotice_AddMessage", "RaidWarningFrame", "ChatTypeInfo",
        "PlaySound", "SOUNDKIT", "RegisterStateDriver", "SlashCmdList", "EditModeManagerFrame", "SettingsPanel",
        "Settings", "CreateSettingsListSectionHeaderInitializer", "MinimalSliderWithSteppersMixin",
        "NORMAL_FONT_COLOR", "LOCALIZED_CLASS_NAMES_MALE", "UNKNOWNOBJECT", "ProfessionsFrame", "TradeSkillFrame",
        -- WoW: namespaces
        "C_AddOns", "C_ChatInfo", "C_Container", "C_Item", "C_Map", "C_Minimap", "C_PaperDollInfo", "C_Spell",
        "C_SpellBook", "C_Texture", "C_Timer", "C_TooltipInfo", "C_TradeSkillUI", "C_UnitAuras",
        -- WoW: functions
        "CanLootUnit", "GetInstanceInfo", "GetInventoryItemID", "GetInventoryItemLink", "GetInventoryItemTexture",
        "GetItemCooldown", "GetItemCount", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant", "GetItemSpell",
        "GetLootSlotInfo", "GetLootSlotLink", "GetLootSourceInfo", "GetNumGroupMembers", "GetNumLootItems",
        "GetNumSkillLines", "GetNumTrackingTypes", "GetNumTradeSkills", "GetProfessionInfo", "GetProfessions",
        "GetQuestResetTime", "GetRaidRosterInfo", "GetSkillLineInfo", "GetSpellCooldown", "GetSpellInfo", "GetTime",
        "GetTrackingInfo", "GetTrackingTexture", "GetTradeSkillInfo", "GetTradeSkillLine", "GetUnitName", "GetWeaponEnchantInfo",
        "InCombatLockdown", "IsAddOnLoaded", "IsAltKeyDown", "IsInInstance", "IsInRaid", "IsPlayerSpell", "IsResting",
        "IsSpellKnown", "IsXPUserDisabled", "SendChatMessage", "UnitClass", "UnitExists", "UnitGUID",
        "UnitGroupRolesAssigned", "UnitIsConnected", "UnitIsDeadOrGhost", "UnitIsUnit", "UnitLevel", "UnitName",
        "issecretvalue", "issecret", "wipe",
    },
}
