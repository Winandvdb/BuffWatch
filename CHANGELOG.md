# Buff Sentinel

## 1.5.5
- Fixed: the eating timer also showed for plain food that doesn't give Well Fed. It now only starts for food and drinks
  that do.

## 1.5.4
- Fixed: the sleeping bag timer counted down far too long. A stack always takes a minute, so that's what it now
  counts, from when you lie down. At 3/3 stacks it counts down to the refresh (at most a minute) instead of showing
  Well-Rested's whole time, then says "done". The timings are no longer learned, so `/bsent sleepreset` is gone.
- Fixed: the "Resting" buff you have while in the bag could be mistaken for the bag's own buff, hiding your stacks.
- Fixed: the eating timer now also shows while you still have Well Fed, until it's renewed. It always counts 10
  seconds; the time is no longer learned.
- Fixed: the eating timer didn't start for Forever's drinks that give Well Fed. It now starts from the meal's own cast
  (Nutritious Food / Nutritious Drink), so it no longer depends on which buff you see while eating.

## 1.5.3
- More cooldowns: a warning and a bar when Mooncloth (Tailoring), the Salt Shaker (Leatherworking) or Dedicated
  Study (the Legacy talent) is off cooldown again, each with its own timer. Click the bar to open Mooncloth in
  Tailoring (again to make it), use the Salt Shaker, or cast Dedicated Study. Only cooldowns you can make count:
  Mooncloth and Dedicated Study when you know the spell, the Salt Shaker when you carry it (or have used it) and
  have Leatherworking 250 or more.
- Cooldowns work like buffs now. Every cooldown group (transmutes on the shared cooldown, one-hour transmutes,
  Mooncloth, Salt Shaker, Dedicated Study) has its own "When to track" on a new **Cooldowns** options page, with a
  tick per cooldown, just like the Buff list; Alt+Right-click on a cooldown bar turns its group off (`/bsent undo`
  brings it back). This replaces the options "Transmute ready warning" (All / Only Arcanite / Off) and "One-hour
  transmute warning": your choices carry over (Only Arcanite = only Arcanite ticked). A new cooldown is one entry
  in `ns.COOLDOWNS` (Data.lua).
- `/bsent cooldowns` (or `cds`, `transmutes`) shows the timers; `/bsent cooldowns forget` clears them. The old
  `all / arcanite / off / hour / show` arguments are gone: use the Cooldowns page.
- The main options page is split into sections: Warnings, Checks, Bars, Frame, Group and loot.
- New "When to track" choice: Dungeons only. Magical Awareness (Elemental Attractor / Arcane Censer) now uses it
  by default, as motes don't drop in raids; if you never changed it, it moves over by itself.
- Fixed: your own buffs (armors, Aspects, Inner Fire ...) could stop being tracked after a fight when your spells
  changed during it. Spell changes in combat are now picked up once the fight is over.
- Fixed: after logging in during the sleeping bag's cooldown, its bar could show a time of over a thousand hours.
- Fixed: clicking the Mooncloth bar with the Alchemy window open (or a transmute bar with Tailoring open) tried to
  make it from the wrong window. It now opens the recipe in its own profession first; click again to make it.
- The code is split into more files (nothing changes in game). After updating, restart the game: a `/reload`
  doesn't load new files.

## 1.5.2
- One-hour transmutes: Iron to Gold and Mithril to Truesilver have a one-hour cooldown of their own on Forever (they
  were treated as 2 days). Each now gets its own timer, bar and line in `/bsent transmutes`, never merged with the
  long transmute cooldown, and its own option "One-hour transmute warning" (`/bsent transmutes hour` toggles it).
- Refined Scale of Onyxia and Legionite count as transmutes on the long shared cooldown.
- Fixed: clicking a bar to apply its buff could also whisper someone for the buff on the bar below it (with "cast on
  key down", the bar was gone and the bars had moved up before the mouse button was let go).

## 1.5.1
- Priest buffs: Divine Spirit (for priests once they have the talent; off by default for others), Shadow Protection
  (off by default: turn it on for the fights that need it) and Shadowform.
- Righteous Fury for paladins: only reported missing while your group role is Tank.
- Find Treasure (the dwarf racial tracking) now counts for the tracking group, so dwarves get reminded to turn it back
  on after dying, like Find Herbs and Find Minerals.
- Fixed: a bar's click button could stay clickable (and show its tooltip) after the bar itself was gone, e.g. after
  casting Lightning Shield, when a bar above it had no click action. The click buttons are also hidden by the game
  itself whenever you're in combat.

## 1.5.0
- Tarnished Undermine Real: a warning when a loot window closes with a Real still in it, and a reminder 15 seconds
  after killing a boss that can drop one (Sunken Temple, BRD, LBRS, UBRS, Scholomance, Stratholme) if you haven't
  looted it. Bosses you've had a Real from today are skipped until the daily reset (one per boss per day);
  `/bsent status` lists them. Option "Undermine Real loot reminder".
- Whisper for buffs: click a missing or low Fortitude / Mark of the Wild / Arcane Intellect / blessing bar to
  whisper the priest, druid, mage or paladin in your group for it. Option "Whisper for missing buffs" (When you
  click its bar / Click + on ready checks / Off) and `/bsent whisper` to change when, or the text.
- Transmute cooldowns: a warning when a transmute (Arcanite, Iron to Gold, Mithril to Truesilver, the elemental
  ones) is off cooldown again, at login and while playing (held during combat). Remembered per character once you
  cast it; the cooldown keeps running while you're offline. Option "Transmute ready warning" (All transmutes / Only
  Transmute: Arcanite / Off) and `/bsent transmutes`.
  Only your own transmutes are listed (cast once, seen in your Alchemy window, or known as a spell); ones that
  share a cooldown are shown as one line. Cooldowns from before the game started are read correctly.
  A ready transmute also gets a bar ("Transmute: Arcanite - ready") that stays until you transmute again. Click it
  (out of combat) to open the transmute in Alchemy; click again to make it. Alt+Right-click it to hide only that transmute (`/bsent undo` or `/bsent transmutes show`
  brings it back).

## 1.4.0
- Alt+Right-click a bar to hide it: its group is no longer tracked (When to track: Off). `/bsent undo` brings
  the last one back.

## 1.3.0
- Renamed from BuffWatch to Buff Sentinel (folder `BuffSentinel`, command `/bsent`).
- Click a bar to fix it (out of combat): casts your own buff on you (armors, Inner Fire, Aspects, tracking,
  your class's blessing or Fortitude), uses the sleeping bag or Elemental Attractor / Arcane Censer, equips the
  Argent Dawn Commission, or puts the poison or oil that was on a weapon back on. Hover a bar to see what a click
  does. Option: "Click a bar to fix it".
- Argent Dawn: reminds you to equip the Argent Dawn Commission (or Seal / Rune of the Dawn) in Stratholme,
  Scholomance and the Plaguelands.
- Paladin auras are tracked; they're only reported missing when a paladin is in your own party (in a raid: your
  raid group), as auras only reach the paladin's party.
- Offline group members no longer count as someone who can buff you.

## 1.2.0
- Eating timer, sleeping bag stack cap, smooth bars.

## 1.1.0
- Combat-safe buff reading, warnings held until combat ends.

## 1.0.0
- First release.
