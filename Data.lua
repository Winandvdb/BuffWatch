-- Buff Sentinel: the table of buff groups it tracks (the helpers are in Util.lua).
-- To add a buff or a class, add or edit an entry in ns.CATEGORIES below.
local _, ns = ...

---------------------------------------------------------------------------
-- When a group is tracked. "Leveling" = your character can still gain
-- experience (below max level and XP not turned off).
---------------------------------------------------------------------------
ns.MODES = {
    { "off",                "Off" },
    { "leveling",           "While leveling" },
    { "leveling_instances", "Leveling + dungeons & raids" },
    { "instances",          "Dungeons & raids" },
    { "world",              "Outside dungeons & raids" },
    { "dungeons",           "Dungeons only" },
    { "raids",              "Raids only" },
    { "always",             "Always" },
}

ns.SLEEPING_BAG_ITEM = 211527 -- Cozy Sleeping Bag
ns.SLEEP_MAX_STACKS = 3        -- Well-Rested's cap (seen in game: at 3, sleeping refreshes its time instead)
ns.SLEEP_STACK_TIME = 60       -- seconds in the bag per stack, and for the refresh at 3 (user, in game, 29.12.2026; iSealTwist uses it too)
ns.RESTING_SPELL = 1331671     -- "Resting": on you while you lie in the bag, no time limit (as iSealTwist reads it; Wowhead Forever: a marker aura)
ns.MAX_LEVEL = 60              -- "leveling" groups switch off at this level
ns.EAT_DELAY = 10              -- seconds of eating before Well Fed (Wowhead Forever: Nutritious Food triggers it every 10 s; checked 29.12.2026)
ns.EATING_NAMES = { ["food"] = true, ["food & drink"] = true, ["drink"] = true } -- the buff while you eat or drink (lower case); plain food has it too

-- Forever's meals (Wowhead Forever, checked 29.12.2026): casting one puts a hidden 10-second buff on you that gives
-- Well Fed when it ends. What you see is a plain "Food" or "Drink", so the cast (by name, any rank) is the signal.
ns.MEAL_SPELLS = { 1248395, 1248377, 1249918, 1249906 } -- Nutritious Food, Nutritious Drink
-- A few foods give Well Fed from a spell with a plain name, so these count by ID only (Wowhead Forever tooltips,
-- checked 30.12.2026; other "Food" spells, e.g. 1129, 1131 and 24005, give no Well Fed):
ns.MEAL_IDS = {
    [5004] = true,  -- Food: Lollipop, Candy Bar, Chocolate Square, Cactus Apple Surprise, Gingerbread Cookie
    [10256] = true, -- Food: Clamlette Surprise
    [21149] = true, -- Egg Nog
    [24869] = true, -- Food: Bobbing Apple, Winter Veil Cookie
    [25660] = true, -- Food: Dirge's Kickin' Chimaerok Chops
}

local ALL_BUT = function(...)
    local t = { WARRIOR = true, ROGUE = true, HUNTER = true, MAGE = true, WARLOCK = true,
                PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }
    for _, c in ipairs({ ... }) do t[c] = nil end
    return t
end

ns.MANA_CLASSES = { PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true, PALADIN = true, SHAMAN = true, HUNTER = true }

---------------------------------------------------------------------------
-- Buff groups. A group is "up" when any buff with one of its names is on you
-- (upper/lower case doesn't matter; only whole names match). Fields:
--   key, label, icon, tip  - id, name in the options, fallback icon, help text
--   names     - buff names that count
--   ids       - buff spell IDs that count (for buffs that share a name)
--   contains  - lower-case name parts: a buff whose name contains one counts
--               (checked after exact names, for buffs whose name isn't known)
--   nameSets + setsByClass - instead of names: named lists, picked per class
--   combatOnly - only shown as missing while you're in combat
--   minDuration - a matching buff whose full duration is shorter (seconds)
--               doesn't count (e.g. the eating buff before Well Fed)
--   warn      - false: show the bar, but no low / worn-off warnings
--               (the warning time is never more than a quarter of the
--               buff's full duration, so short buffs don't warn at once)
--   mode      - default "when to track" (see ns.MODES); your own class's
--               buffs (giver = you, or self) default to "always"
--   modeByClass - default mode for particular classes
--   classes   - only for these classes (nil = every class)
--   self      - your own spell: only tracked once you know one of its names
--               as a castable spell (not too low, talent taken, racial owned)
--   giver     - cast by that class: only reported missing while someone of
--               that class is in your group (or you are that class)
--   giverParty - with giver: the giver must be in your party (in a raid:
--               your raid group), e.g. paladin auras
--   ask       - with giver: what a whisper to the giver asks for
--   learned   - with giver: when you are that class, only tracked once you
--               know one of its names (a talent, or not trained yet)
--   noWhisper - with giver: never whisper the giver for it
--   manaOnly  - only for classes that use mana
--   role      - only reported missing while your group role is this ("TANK")
--   item / items - only tracked while you carry (one of) these item(s)
--   instances - only in these instances (instance IDs); empty = every one.
--               In game: /bsent here <group> adds or removes the current one
--   zones     - also (or only) in these outdoor zones (uiMapIDs). With
--               instances and/or zones, the group is on where any matches
--   equip     - the item is equipped, not used: a missing bar says "equip it"
--               instead of showing the item's cooldown
--   noPicker  - no per-buff checkboxes in the options' Buff list
--   tracking  - minimap tracking (Find Herbs ...), read from the tracking
--               menu as well as from your buffs
--   weapon    - temporary weapon enchants per hand (Weapons.lua)
-- Unknown fields are ignored; a misspelled buff name just never matches.
-- In game: /bsent add <group key> <buff name or spell ID> adds a name.
---------------------------------------------------------------------------
ns.CATEGORIES = {
    -- Leveling ---------------------------------------------------------------
    { key = "sleep", label = "Sleeping Bag", mode = "leveling", item = ns.SLEEPING_BAG_ITEM,
      icon = "Interface\\Icons\\INV_Misc_Bag_08",
      tip = "The Cozy Sleeping Bag's buff, plus a timer while you sleep that counts down to your next stack. Only reported missing while the bag is in your bags; the row then shows when the bag can be used again. If the buff isn't recognised, Buff Sentinel learns its name the first time you use the bag.",
      names = { "Well-Rested", "Well Rested", "Cozy Sleeping Bag", "Sleeping Bag" },
      ids = { 429959 }, -- Well-Rested (seen in game: 1:20:00 after sleeping)
      contains = { "sleep", "cozy", "rested" }, -- any buff whose name contains one of these
      noPicker = true }, -- (its names are guesses: no per-buff ticks in the Buff list)

    { key = "food", label = "Food (Well Fed)", mode = "leveling_instances",
      icon = "Interface\\Icons\\Spell_Misc_Food",
      tip = "Any Well Fed style food buff.",
      minDuration = 120, -- (the short buff while you're still eating doesn't count: only the real one)
      names = { "Well Fed", "Increased Agility", "Increased Intellect", "Increased Stamina",
                "Increased Strength", "Increased Spirit" },
      ids = { 18194 } }, -- Nightfin Soup ("Mana Regeneration", same name as Mageblood)

    { key = "gathering", label = "Gathering / treasure tracking", mode = "world", self = true, tracking = true,
      icon = "Interface\\Icons\\INV_Misc_Flower_02",
      tip = "Find Herbs, Find Minerals, Find Fish or the dwarf racial Find Treasure (only one can be on at a time; any of them counts). Only tracked once you know one of them. Tracking is lost when you die: this reminds you to turn it back on.",
      names = { "Find Herbs", "Find Minerals", "Find Fish", "Find Treasure" } },

    -- WoW Forever: Unstable Magic ------------------------------------------
    { key = "attractor", label = "Magical Awareness (Unstable Magic)", mode = "dungeons",
      items = { 281371, 275730 }, -- Elemental Attractor (Horde), Arcane Censer (Alliance)
      icon = "Interface\\Icons\\Spell_Arcane_Arcane04",
      tip = "The 2-hour buff from the Elemental Attractor / Arcane Censer that lets you collect Motes of Unstable Magic. Only while you carry one of them. By default in every dungeon (not raids); to limit it to the dungeons where motes drop, stand in one and type /bsent here attractor (again to remove it).",
      names = { "Magical Awareness" },
      ids = { 1297774 } },

    -- Argent Dawn: Scourgestones ------------------------------------------
    { key = "argentdawn", label = "Argent Dawn Commission", mode = "always", equip = true, warn = false,
      items = { 12846, 13209, 19812 }, -- Argent Dawn Commission, Seal of the Dawn, Rune of the Dawn
      instances = { 329, 289 },        -- Stratholme, Scholomance
      zones = { 1422, 1423 },          -- Western / Eastern Plaguelands
      icon = "Interface\\Icons\\INV_Jewelry_Talisman_07",
      tip = "The Argent Dawn Commission (or Seal / Rune of the Dawn) trinket, which you need equipped to collect Scourgestones. Only while you carry one, and only in Stratholme, Scholomance and the Plaguelands; add another dungeon by standing in it and typing /bsent here argentdawn.",
      names = { "Argent Dawn Commission", "Seal of the Dawn", "Rune of the Dawn" },
      ids = { 17670 },              -- Argent Dawn Commission's equip aura
      contains = { "argent dawn" },
      noPicker = true }, -- (the Seal / Rune buff names are guesses)

    -- Raid consumables -----------------------------------------------------
    { key = "flask", label = "Flask", mode = "raids",
      icon = "Interface\\Icons\\INV_Potion_62",
      tip = "Flask of the Titans, Distilled Wisdom, Supreme Power, Chromatic Resistance or Petrification.",
      names = { "Flask of the Titans", "Distilled Wisdom", "Supreme Power", "Chromatic Resistance", "Petrification" } },

    { key = "elixir", label = "Elixir", mode = "raids",
      icon = "Interface\\Icons\\INV_Potion_32",
      tip = "Physical classes: Mongoose, Giants, Brute Force, Greater Agility, and the lesser ones (Agility, Lesser / Minor Agility, Ogre's / Lion's Strength). Casters: Greater Arcane, Arcane, Shadow Power, Greater Firepower, Firepower, Frost Power, Sages, Greater Intellect, Wisdom, Mageblood. Druids, paladins and shamans: any of them.",
      nameSets = {
          physical = { "Elixir of the Mongoose", "Elixir of the Giants", "Elixir of Brute Force", "Greater Agility",
                       "Lesser Agility", "Minor Agility", "Lesser Strength" },
          caster   = { "Greater Arcane Elixir", "Arcane Elixir", "Shadow Power", "Greater Firepower", "Fire Power",
                       "Frost Power", "Elixir of the Sages", "Greater Intellect", "Lesser Intellect",
                       "Mana Regeneration" }, -- (Mageblood; Nightfin Soup's buff of that name is food, by its ID)
      },
      contains = { "mageblood" }, -- WoW Forever's Minor / Lesser / Greater Mageblood Elixirs
      ids = { 24363,   -- Mageblood Potion ("Mana Regeneration", same name as Nightfin Soup)
              11328,   -- Elixir of Agility ("Agility", same name as Scroll of Agility)
              3164 },  -- Elixir of Ogre's Strength ("Strength", same name as Scroll of Strength)
      setsByClass = {
          WARRIOR = { "physical" }, ROGUE = { "physical" }, HUNTER = { "physical" },
          MAGE = { "caster" }, WARLOCK = { "caster" }, PRIEST = { "caster" },
          DRUID = { "physical", "caster" }, PALADIN = { "physical", "caster" }, SHAMAN = { "physical", "caster" },
      } },

    { key = "zanza", label = "Zanza", mode = "raids",
      icon = "Interface\\Icons\\INV_Potion_30",
      tip = "Spirit, Swiftness or Sheen of Zanza.",
      names = { "Spirit of Zanza", "Swiftness of Zanza", "Sheen of Zanza" } },

    -- Group buffs from other players ----------------------------------------
    -- (ask: how a whisper asks for it, "Could I have <ask>, please?")
    { key = "fort", label = "Fortitude", mode = "instances", giver = "PRIEST", ask = "Fortitude",
      icon = "Interface\\Icons\\Spell_Holy_WordFortitude",
      tip = "Power Word / Prayer of Fortitude. Only reported missing when a priest is in your group (or you are one).",
      names = { "Power Word: Fortitude", "Prayer of Fortitude" } },

    { key = "spirit", label = "Divine Spirit", mode = "off", giver = "PRIEST", learned = true, manaOnly = true,
      ask = "Divine Spirit",
      icon = "Interface\\Icons\\Spell_Holy_DivineSpirit",
      tip = "Divine Spirit / Prayer of Spirit, a Discipline talent. For priests: tracked once you have it. Off by default for everyone else (not every priest has it); turn it on if yours does. Mana users only.",
      names = { "Divine Spirit", "Prayer of Spirit" } },

    { key = "shadowprot", label = "Shadow Protection", mode = "off", giver = "PRIEST", learned = true,
      modeByClass = { PRIEST = "off" }, -- (only some fights need it: turn it on for those)
      ask = "Shadow Protection",
      icon = "Interface\\Icons\\Spell_Shadow_AntiShadow",
      tip = "Shadow Protection / Prayer of Shadow Protection. Off by default, priests included: only some fights need it. Turn it on (e.g. Raids only) when they do.",
      names = { "Shadow Protection", "Prayer of Shadow Protection" } },

    { key = "motw", label = "Mark of the Wild", mode = "instances", giver = "DRUID", ask = "Mark of the Wild",
      icon = "Interface\\Icons\\Spell_Nature_Regeneration",
      tip = "Mark / Gift of the Wild. Only reported missing when a druid is in your group (or you are one).",
      names = { "Mark of the Wild", "Gift of the Wild" } },

    { key = "int", label = "Arcane Intellect", mode = "instances", giver = "MAGE", manaOnly = true, ask = "Arcane Intellect",
      icon = "Interface\\Icons\\Spell_Holy_MagicalSentry",
      tip = "Arcane Intellect / Brilliance. Mana users only; only reported missing when a mage is in your group (or you are one).",
      names = { "Arcane Intellect", "Arcane Brilliance" } },

    { key = "blessing", label = "Paladin blessing", mode = "instances", giver = "PALADIN", ask = "a blessing",
      icon = "Interface\\Icons\\Spell_Magic_GreaterBlessingofKings",
      tip = "Any (Greater) Blessing. Only reported missing when a paladin is in your group (or you are one).",
      names = { "Blessing of Kings", "Greater Blessing of Kings", "Blessing of Might", "Greater Blessing of Might",
                "Blessing of Wisdom", "Greater Blessing of Wisdom", "Blessing of Salvation", "Greater Blessing of Salvation",
                "Blessing of Light", "Greater Blessing of Light", "Blessing of Sanctuary", "Greater Blessing of Sanctuary" } },

    { key = "paladinaura", label = "Paladin aura", mode = "instances", giver = "PALADIN", giverParty = true, noWhisper = true,
      warn = false, -- (drops whenever you leave the paladin's range: bar only, no worn-off warnings)
      icon = "Interface\\Icons\\Spell_Holy_DevotionAura",
      tip = "Any paladin aura. Auras only reach the paladin's own party, so it's only reported missing when a paladin is in your party (in a raid: your raid group), or you are one.",
      names = { "Devotion Aura", "Retribution Aura", "Concentration Aura", "Sanctity Aura",
                "Shadow Resistance Aura", "Frost Resistance Aura", "Fire Resistance Aura" } },

    -- Class self buffs (only once you know the spell) ------------------------
    { key = "shout", label = "Battle Shout", mode = "always", classes = { WARRIOR = true }, self = true,
      warn = false,       -- 2 minutes, drops between every pull: bar only
      combatOnly = true,  -- only shown missing while you're in combat
      icon = "Interface\\Icons\\Ability_Warrior_BattleShout",
      names = { "Battle Shout" } },

    { key = "aspect", label = "Aspect", mode = "always", classes = { HUNTER = true }, self = true,
      icon = "Interface\\Icons\\Ability_Hunter_AspectOfTheMonkey",
      tip = "Any Aspect.",
      names = { "Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah", "Aspect of the Pack",
                "Aspect of the Wild", "Aspect of the Beast" } },

    { key = "trueshot", label = "Trueshot Aura", mode = "always", classes = { HUNTER = true }, self = true,
      icon = "Interface\\Icons\\Ability_TrueShot",
      names = { "Trueshot Aura" } },

    { key = "magearmor", label = "Mage armor", mode = "always", classes = { MAGE = true }, self = true,
      icon = "Interface\\Icons\\Spell_Frost_FrostArmor02",
      tip = "Frost, Ice or Mage Armor.",
      names = { "Frost Armor", "Ice Armor", "Mage Armor", "Molten Armor" } },

    { key = "demonarmor", label = "Demon armor", mode = "always", classes = { WARLOCK = true }, self = true,
      icon = "Interface\\Icons\\Spell_Shadow_RagingScream",
      tip = "Demon Skin or Demon Armor.",
      names = { "Demon Skin", "Demon Armor" } },

    { key = "innerfire", label = "Inner Fire", mode = "always", classes = { PRIEST = true }, self = true,
      icon = "Interface\\Icons\\Spell_Holy_InnerFire",
      names = { "Inner Fire" } },

    { key = "shadowform", label = "Shadowform", mode = "always", classes = { PRIEST = true }, self = true,
      icon = "Interface\\Icons\\Spell_Shadow_Shadowform",
      tip = "Shadow priests: Shadowform drops when you die. Only tracked once you have the talent.",
      names = { "Shadowform" } },

    { key = "touchweak", label = "Touch of Weakness", mode = "always", classes = { PRIEST = true }, self = true,
      icon = "Interface\\Icons\\Spell_Shadow_DeadofNight",
      names = { "Touch of Weakness" } },

    { key = "shadowguard", label = "Shadowguard", mode = "always", classes = { PRIEST = true }, self = true,
      icon = "Interface\\Icons\\Spell_Nature_LightningShield",
      names = { "Shadowguard" } },

    { key = "rfury", label = "Righteous Fury (tanks)", mode = "always", classes = { PALADIN = true }, self = true,
      role = "TANK",
      icon = "Interface\\Icons\\Spell_Holy_SealOfFury",
      tip = "Only reported missing while your group role is Tank (set it in the group finder or by right-clicking your portrait).",
      names = { "Righteous Fury" } },

    { key = "thorns", label = "Thorns", mode = "always", classes = { DRUID = true }, self = true,
      icon = "Interface\\Icons\\Spell_Nature_Thorns",
      names = { "Thorns" } },

    { key = "shield", label = "Lightning / Water Shield", mode = "always", classes = { SHAMAN = true }, self = true,
      icon = "Interface\\Icons\\Spell_Nature_LightningShield",
      names = { "Lightning Shield", "Water Shield" } },

    -- Weapon enchants ---------------------------------------------------------
    { key = "weapon", label = "Weapon poison / oil / imbue", mode = "raids", weapon = true,
      classes = ALL_BUT("HUNTER", "DRUID"),
      modeByClass = { ROGUE = "always", SHAMAN = "always" },
      icon = "Interface\\Icons\\Ability_Poisons",
      tip = "Temporary weapon enchants on your main and off hand: rogue poisons (time and charges), shaman imbues, sharpening stones, weightstones and oils. This replaces PoisonWatch: while PoisonWatch is enabled, Buff Sentinel leaves weapons to it.",
      names = {} },
}

ns.CATEGORY_BY_KEY = {}
for _, cat in ipairs(ns.CATEGORIES) do
    ns.CATEGORY_BY_KEY[cat.key] = cat
    if cat.item and not cat.items then cat.items = { cat.item } end -- (one form for the code)
end

---------------------------------------------------------------------------
-- Cooldown groups (ProfCooldowns.lua): a warning and a bar when a cooldown is
-- over, until you use it again. Set up like the buff groups: each has its own
-- "When to track" in the options (Cooldowns page), a tick per cooldown when it
-- has more than one, and Alt+Right-click on its bar turns it off. Fields:
--   key, label, icon, tip, mode, classes - as for the buff groups (mode
--               defaults to "always")
--   shared    - the cooldowns in the group share one timer (using one starts
--               them all): one bar and one warning for all of them.
--               Without it every cooldown has its own bar and timer.
--   spells    - the cooldowns, each:
--     id      its spell (an item's: the item's spell); nil = found in game by name
--     name    its name (shown when the game's can't be read; finds the ones without an id)
--     cd      seconds, used until the game reports the cooldown
--     recipe  made in this profession (ns.PROFESSIONS): its bar opens the recipe,
--             the next click makes it
--     item    used, not made: its bar uses the item (and the cooldown is the item's)
--     skill   { profession, rank } needed to use it: without it, it's never yours
--     savedAs (no id) where the spell ID found in game is remembered (BuffSentinelGlobal)
--     (no recipe or item: a spell, its bar casts it)
-- A cooldown counts once it's yours: used once, seen in your profession window,
-- known as a spell, or (an item) carried with the skill it needs.
---------------------------------------------------------------------------
ns.PROFESSIONS = {
    alchemy        = { name = "Alchemy",        line = 171 },
    tailoring      = { name = "Tailoring",      line = 197 },
    leatherworking = { name = "Leatherworking", line = 165 },
}
local ALCHEMY, TAILORING, LEATHERWORKING = ns.PROFESSIONS.alchemy, ns.PROFESSIONS.tailoring, ns.PROFESSIONS.leatherworking

-- On Forever (spell category 310 "Transmute - Alchemy", wago SpellCategories /
-- SpellCooldowns, as checked for OneForAll on 03.12.2026) Arcanite, the
-- elemental transmutes, Refined Scale of Onyxia and Legionite share one long
-- cooldown; Iron to Gold and Mithril to Truesilver have an hour of their own each.
ns.COOLDOWNS = {
    { key = "transmute", label = "Transmutes (shared cooldown)", shared = true,
      icon = "Interface\\Icons\\INV_Misc_Stonetablet_05",
      tip = "The long alchemy transmute cooldown that Arcanite, the elemental transmutes, Refined Scale of Onyxia and Legionite share: one bar for all of them. Untick the ones you don't want named (for example to only hear about Arcanite).",
      spells = {
          { id = 17187,   name = "Transmute: Arcanite",         cd = 172800, recipe = ALCHEMY },
          { id = 17559,   name = "Transmute: Air to Fire",      cd = 86400,  recipe = ALCHEMY },
          { id = 17560,   name = "Transmute: Fire to Earth",    cd = 86400,  recipe = ALCHEMY },
          { id = 17561,   name = "Transmute: Earth to Water",   cd = 86400,  recipe = ALCHEMY },
          { id = 17562,   name = "Transmute: Water to Air",     cd = 86400,  recipe = ALCHEMY },
          { id = 17563,   name = "Transmute: Undeath to Water", cd = 86400,  recipe = ALCHEMY },
          { id = 17564,   name = "Transmute: Water to Undeath", cd = 86400,  recipe = ALCHEMY },
          { id = 17565,   name = "Transmute: Life to Earth",    cd = 86400,  recipe = ALCHEMY },
          { id = 17566,   name = "Transmute: Earth to Life",    cd = 86400,  recipe = ALCHEMY },
          { id = 22430,   name = "Refined Scale of Onyxia",     cd = 172800, recipe = ALCHEMY },
          { id = 1317279, name = "Transmute: Legionite",        cd = 172800, recipe = ALCHEMY },
      } },

    { key = "transmute1h", label = "One-hour transmutes",
      icon = "Interface\\Icons\\Trade_Alchemy",
      tip = "Iron to Gold and Mithril to Truesilver: a one-hour cooldown each, apart from the long transmute cooldown.",
      spells = {
          { id = 11479, name = "Transmute: Iron to Gold",          cd = 3600, recipe = ALCHEMY },
          { id = 11480, name = "Transmute: Mithril to Truesilver", cd = 3600, recipe = ALCHEMY },
      } },

    { key = "mooncloth", label = "Mooncloth",
      icon = "Interface\\Icons\\Trade_Tailoring",
      tip = "Tailoring, a 4-day cooldown. Its bar opens Mooncloth in Tailoring; click again to make it.",
      spells = { { id = 18560, name = "Mooncloth", cd = 345600, recipe = TAILORING } } },

    { key = "saltshaker", label = "Salt Shaker",
      icon = "Interface\\Icons\\Trade_LeatherWorking",
      tip = "Leatherworking 250, a 3-day cooldown. Only while you carry it. Its bar uses it.",
      spells = { { id = 19566, name = "Salt Shaker", cd = 259200, item = 15846, skill = { LEATHERWORKING, 250 } } } },

    { key = "study", label = "Dedicated Study",
      icon = "Interface\\Icons\\INV_Misc_Book_09",
      tip = "The Legacy talent: +1 to your lowest tradeskill, a 23-hour cooldown. Its bar casts it.",
      spells = { { name = "Dedicated Study", cd = 82800, savedAs = "studyID" } } },
}

ns.COOLDOWN_BY_KEY = {}
for gi, grp in ipairs(ns.COOLDOWNS) do
    -- (buff groups and cooldown groups share one set of keys: "mode_<key>", Alt+Right-click)
    assert(not ns.CATEGORY_BY_KEY[grp.key] and not ns.COOLDOWN_BY_KEY[grp.key], "Buff Sentinel: group key used twice: " .. grp.key)
    ns.COOLDOWN_BY_KEY[grp.key] = grp
    grp.mode = grp.mode or "always"
    grp.names = {} -- (the per-cooldown ticks in the options, like a buff group's names)
    for i, sp in ipairs(grp.spells) do
        sp.group, sp.order = grp, gi * 1000 + i -- (bars and lists: in table order)
        grp.names[i] = sp.name
    end
end

-- A buff group or a cooldown group, by key.
function ns.GroupByKey(key)
    return ns.CATEGORY_BY_KEY[key] or ns.COOLDOWN_BY_KEY[key]
end

-- The buff names that count for this group for your class.
function ns.CategoryNames(cat, class)
    if cat.nameSets then
        local out = {}
        local sets = (cat.setsByClass and cat.setsByClass[class]) or {}
        if #sets == 0 then
            sets = {} -- unknown class: any of them
            for name in pairs(cat.nameSets) do sets[#sets + 1] = name end
        end
        for _, setName in ipairs(sets) do
            for _, n in ipairs(cat.nameSets[setName] or {}) do out[#out + 1] = n end
        end
        return out
    end
    return cat.names or {}
end

-- Does this group apply to your class at all (shown in the options)?
function ns.CategoryForClass(cat, class)
    return cat.classes == nil or cat.classes[class] == true
end

-- Default "when to track". Your own class's buffs (a paladin's blessing, a
-- priest's Fortitude, every self buff) are tracked everywhere.
function ns.DefaultMode(cat, class)
    if cat.modeByClass and cat.modeByClass[class] then return cat.modeByClass[class] end
    if cat.giver and cat.giver == class then return "always" end
    if cat.self then return "always" end
    return cat.mode or "off"
end

-- Defaults that changed: saved settings still on an old default move to the
-- new one (a choice you made yourself is kept). Version -> list of
-- { group key, old default, applies(cat, class) }.
ns.DEFAULT_CHANGES = {
    [2] = { -- 1.1: your own class's buffs everywhere instead of dungeons & raids only
        { old = "instances", applies = function(cat, class) return (cat.giver == class) or cat.self end },
    },
    [3] = { -- Magical Awareness in dungeons only, not raids
        { old = "instances", applies = function(cat) return cat.key == "attractor" end },
    },
}
ns.DEFAULTS_VERSION = 3
