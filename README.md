# Buff Sentinel

Buff tracker for **WoW Forever** (interface 16001). Warns before your buffs run out and shows a bar for every buff
that is missing or running low, in the game's own modern HUD style.

## What it tracks
- **Leveling** (until you can't gain XP at level 60): the Cozy Sleeping Bag's **Well-Rested** buff, with a sleep timer
  ("Sleeping 4:12 - 2/3 stacks", counting down the minute to the next stack; at 3/3, to the refresh of its
  time), and **food** (Well Fed), with an eating timer ("Eating - Well Fed in 0:07", also while
  you renew one that's still up).
- **Dungeons & raids**: food, flask, elixirs (physical or caster, per class), Zanza, Fortitude, Mark of the Wild,
  Arcane Intellect, paladin blessings and auras (group buffs are only reported missing when that class is in your group).
- **Unstable Magic**: Magical Awareness from the Elemental Attractor / Arcane Censer, while you carry one.
- **Argent Dawn**: reminds you to equip the Argent Dawn Commission (or Seal / Rune of the Dawn) in Stratholme,
  Scholomance and the Plaguelands, so Scourgestones drop. Only while you carry one.
- **Gathering**: Find Herbs / Find Minerals, outside dungeons and raids.
- **Your class's own buffs**, everywhere: armors, Inner Fire, Aspects, shields, Thorns, your own blessing, and more
  (only once you know the spell).
- **Weapon enchants**: rogue poisons with time and charges (replaces PoisonWatch), shaman imbues, stones and oils.

After you die, one warning lists everything you lost: "Lost on death: Find Minerals, Well Fed, Fortitude".

During a fight, "running out" and "worn off" warnings wait and buff bars are hidden (weapon enchant bars stay); when
combat ends you get one warning with what still matters ("After combat: Well Fed has worn off, Blessing of Might: 1:30 left"). WoW Forever hides your buffs from
addons in combat: Buff Sentinel keeps what it saw before the fight and never reports a buff missing that it can't see.

**Click a bar to fix it** (out of combat), when it's clear what to do: your own buffs are cast on you (armors,
Inner Fire, Aspects, tracking, your class's blessing or Fortitude), the sleeping bag and Elemental Attractor /
Arcane Censer are used, the Argent Dawn Commission is equipped, and the poison or oil that was on a weapon is put
back on (if it's in your bags). Hover a bar to see what a click does. Food, flasks and elixirs aren't clickable.

**Whisper for buffs**: click a missing (or low) Fortitude, Mark of the Wild, Arcane Intellect or blessing bar to
whisper the priest, druid, mage or paladin in your group: "Hi! Could I have Fortitude, please? Thanks!" (one
whisper per person, naming everything you'd like from them). Option "Whisper for missing buffs": when you click
its bar, click + on ready checks (also whispers by itself when a ready check starts, the same person at most once a
minute), or Off. `/bsent whisper <text>` changes the text (`%s` = the buffs).

**Alt+Right-click a bar to hide it**: that group is no longer tracked (When to track: Off). `/bsent undo` brings the
last one back, or turn it on again in the Buff list (or the Cooldowns page).

**Tarnished Undermine Real**: a warning when a loot window closes with a Real still in it (bags full?), and a
reminder 15 seconds after you kill a boss that can drop one if you haven't looted its corpse yet ("Loot Baron
Rivendare: it can drop a Tarnished Undermine Real!"), held until you're out of combat. You get one Real per boss per
day: a boss you've had one from today gets no reminder until the daily reset (`/bsent status` lists them). Option
"Undermine Real loot reminder".

**Cooldowns**: a warning when one of your cooldowns is over again ("Transmute: Arcanite off cooldown"), at login
and while playing (held during combat), and a bar that stays until you use it again. Click the bar (out of combat)
to make it: a recipe opens in its profession (click again to make it), an item is used, a spell cast. Tracked:
- the alchemy **transmutes** on the long shared cooldown (Arcanite, the elemental transmutes, Refined Scale of
  Onyxia, Legionite): one bar for all of them,
- the **one-hour transmutes** (Iron to Gold, Mithril to Truesilver), each with its own timer,
- **Mooncloth** (Tailoring, 4 days), the **Salt Shaker** (Leatherworking 250, 3 days) and **Dedicated Study** (the
  Legacy talent, 23 hours).

Only your own count (used once, seen in your profession window, or known as a spell), and each is remembered per
character: its cooldown keeps running while you're offline. `/bsent cooldowns` shows the timers. Cooldowns are set up
like the buffs: each group has its own **When to track** on the **Cooldowns** page, a tick per cooldown (untick the
transmutes you don't want named), and Alt+Right-click on its bar turns it off. To add a cooldown, add it to
`ns.COOLDOWNS` in `Data.lua`.

## Install
Copy the `BuffSentinel` folder to `World of Warcraft\_forever_\Interface\AddOns\` and restart the game.
Rogues: disable PoisonWatch, Buff Sentinel leaves poisons to it while it's enabled.

## Settings
Esc > Options > AddOns > Buff Sentinel. The main page has the general settings in sections: **Warnings** (how you're
warned), **Checks** (when Buff Sentinel looks for what's missing), **Bars**, **Frame**, and **Group and loot**
(whispers, the Undermine Real reminder). What's tracked is on two pages set up the same way: the **Buff list**
(buff groups) and **Cooldowns** (cooldown groups). Each group has its own **When to track** (while leveling,
dungeons & raids, outside them, always, off ...) and a tick for each buff or cooldown in it. Move the bars in Edit
Mode or with `/bsent unlock`.

## Commands
| Command | |
|---|---|
| `/bsent` | help and options |
| `/bsent test` | preview the bars |
| `/bsent status` | what is tracked here and now |
| `/bsent auras` | your buffs with spell IDs (out of combat) |
| `/bsent add <group> <name or ID>` / `remove` | count another buff for a group |
| `/bsent here <group>` | only track a group in the dungeon you're in (again to undo) |
| `/bsent castlog` | for 2 minutes, print casts, buffs, resting and the sleeping bag (debugging the sleep timer) |
| `/bsent undo` | track the group you last hid with Alt+Right-click again |
| `/bsent cooldowns [forget]` | your cooldowns and when they're ready (also `/bsent cds`), or forget them |
| `/bsent whisper [click/readycheck/off/reset/<text>]` | when to whisper for buffs, or the whisper text |
| `/bsent lock` / `unlock` / `reset` | frame and settings |

## Files
| File | What's in it |
| --- | --- |
| `Util.lua` | helpers every file uses: secret-safe reads, cooldowns, items, spells |
| `Data.lua` | the buff groups (`ns.CATEGORIES`), the cooldown groups (`ns.COOLDOWNS`) and when each is tracked |
| `Weapons.lua` | weapon enchants and poisons (API, else the tooltip) |
| `Whispers.lua` | who in your group gives which buff, and whispering them |
| `Sleep.lua` | the sleeping bag: its buff, the sleep timer, `/bsent castlog` |
| `Scan.lua` | which groups apply to you, and reading your buffs |
| `Bars.lua` | the frame, the bars and their click buttons |
| `Core.lua` | settings, what's on here, warnings, lost on death, the list of bars, events |
| `ProfCooldowns.lua` | the cooldown groups: timers, warnings, bars and making a recipe from its bar |
| `Reals.lua` | Tarnished Undermine Reals |
| `Options.lua`, `EditMode.lua` | the options panel, `/bsent`, Edit Mode |

They load in that order (`BuffSentinel.toc`) and reach each other through the addon's namespace (`ns`).

## Tests
With [LuaJIT](https://luajit.org) installed, run `luajit tests/run.lua` in this folder. It checks that every file
compiles and uses only known globals, then plays scenarios against a fake WoW client (`tests/wow.lua`): buffs
running low, combat, death, the sleep timer, tracking, whispers, poisons, profession cooldowns, Undermine Reals and
the slash commands. The fake only models the game, so in-game checks are still needed. The `tests` folder isn't
packaged.

## Adding buffs
Everything lives in one table in `Data.lua` (`ns.CATEGORIES`): a buff group is a list of buff names (or spell IDs)
plus optional rules such as which classes, which class casts it, or an item you must carry. Unknown buffs and spells
are simply ignored.

Buff names are matched in English.
