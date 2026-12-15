# Buff Sentinel: instructions for agents

## Respect the addon's structure
The addon is split into files with one job each (the full map is the Files table in `README.md`). Put new code
where it belongs; don't grow `Core.lua` back into a catch-all.
- `Util.lua`: shared helpers (secret-safe reads, items, spells, cooldowns). Reuse them; a helper needed in two
  files goes here instead of being copied.
- `Data.lua`: **what** is tracked, as data. Buff groups are `ns.CATEGORIES`, cooldown groups `ns.COOLDOWNS`; both
  use the same shape (key, label, icon, tip, mode, names / spells) and the same handling: a "When to track" each,
  a tick per buff or cooldown, Alt+Right-click to turn a group off. A new buff or cooldown is a new entry there,
  not a special case in code. If an entry needs something the code can't do yet, add a general field (and
  document it in the comment above the table), not an `if key == "..."` branch.
- `Weapons.lua`, `Whispers.lua`, `Sleep.lua`, `Scan.lua`, `ProfCooldowns.lua`, `Reals.lua`: one feature each.
- `Bars.lua` draws; `Core.lua` decides (settings, what's on here, warnings, the list of bars, events);
  `Options.lua` is the panel and `/bsent`; `EditMode.lua` Edit Mode.
- Files reach each other only through the addon namespace `ns`, no new globals. A file uses what files before it
  in `BuffSentinel.toc` made at load time; anything further down only when called.
- Options: general settings go in the right section of the main page (Warnings, Checks, Bars, Frame, Group and
  loot); what's tracked goes on the Buff list or Cooldowns page, which are built from the data tables, never by hand.
- Game reads are guarded (`pcall`, `ns.Readable` / `ns.Num` for secret values in combat), and updates run through
  `ns.Try` so an error is printed once instead of breaking the addon.
- A new file: add it to `BuffSentinel.toc` and the README's Files table, and note in the changelog that the game
  needs a restart (a `/reload` doesn't load new files).
- Saved variables: renaming or reshaping one needs a migration that keeps players' settings and timers (and a test
  for it, see below).

## New features: check the other classes and professions
When adding something for one class or profession, check whether the others have an equivalent that belongs with
it. For example, a self buff for one class: the other classes' self buffs. A profession cooldown: every other
profession's cooldowns (Alchemy, Tailoring, Leatherworking, Enchanting, Engineering ...). A consumable: the same
kind for casters and physical classes.
- Look them up (see "Game facts" below), then add the ones that fit as data entries in the same change, or list
  them in your report and ask the user which to add.
- Build the feature so the others are just more entries (see the structure rules above), even if you only add one.
- Mention which classes and professions you checked, and why any were left out.

## Every change comes with tests
- **Every new feature, behaviour change and bug fix gets a test** in `tests/`, in the same change. Don't call
  work done, commit or release without one.
- A bug fix: first write a test that fails because of the bug, then fix it and watch it pass. If the fix has to
  wait, add the test and mark it right after with `T[#T].knownBug = true`: it is then expected to fail (see
  `tests/run.lua`), and the run says FIXED once it passes.
- A changed behaviour: update the tests that describe the old behaviour. Don't delete a test just to get a green
  run; if a test no longer applies, say why in the commit message.
- Settings that change shape (a renamed or removed option, a new default): add a test that loads the old saved
  variables (`W.new{ saved = ... }`, see `tests/test_profcd.lua`) and checks they carry over.
- Test what a player would see: bars (`C:bar`), warnings (`C:warned`), chat (`C:said`), clicks (`C:click`),
  saved variables. Not internal functions.

## Running them
- `luajit tests/run.lua` in this folder (optionally a word: only tests whose name contains it). It runs a static
  check (every file compiles, uses only globals listed in `tests/globals.lua`), then the scenarios against the fake
  client in `tests/wow.lua`. CI runs the same on every push (`.github/workflows/test.yml`).
- Run it after every change, and the whole suite before a commit. All tests must pass.
- A new game API the addon calls: add it to `tests/globals.lua` and model it in `tests/wow.lua`, so it can be tested.
- Pick the suite that fits (`test_core`, `test_features`, `test_weapons`, `test_profcd`, `test_reals`,
  `test_options`, `test_review`); a new suite file must be added to `SUITES` in `tests/run.lua`.

## Game facts: check, don't guess
Never guess a fact about the game: spell, item or instance IDs, buff names, durations and cooldowns, which
cooldowns are shared, what an API returns or whether it exists on this client, how the game hides values in combat.
- Look it up on the web first: Wowhead (Classic), warcraft.wiki.gg for the API, wago.tools for game data. Prefer
  data for this client's build over memory.
- The other addons in the AddOns folder (`..`) run on this same client and are a good reference: how they call an
  API on Forever, and game data they ship. For example HealKit (`BuffHelper.lua`: aura and known-spell checks),
  Crafter's Journal and OneForAll (professions, recipes, crafting), PoisonWatch and SealTwister (the user's own),
  ForeverDungeonJournal (Forever's instances), QuestieDB and AtlasLoot (item, NPC and loot data). Read them, don't
  edit them; don't copy large pieces of other authors' code; and still say where a fact came from (e.g. "as
  HealKit reads it"). An addon can be outdated or wrong too: when it disagrees with the web, ask the user.
- WoW Forever is not plain Classic: Classic content on a modern client (Interface 16001), with its own items,
  spells and talents (Legionite, Dedicated Study, Magical Awareness ...). When the web has nothing, sources
  disagree, or Forever may differ, **ask the user** before building on it. They can check in game.
- Write down where a fact came from in a comment next to it (source and date, e.g. "wago SpellCategories, checked
  03.12.2026", or "seen in game"), so the next person knows what is confirmed.
- The fake client in `tests/wow.lua` only models the game: a passing test doesn't prove the game behaves that way.
  When a change rests on something unconfirmed, say so when reporting the work and list what to check in game.

## Releasing
Add a line to `CHANGELOG.md` for every user-visible change. A release is a pushed `v<version>` tag matching
`## Version` in `BuffSentinel.toc`; `.github/workflows/release.yml` uploads it to CurseForge.
