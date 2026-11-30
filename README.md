# Gear Check for Legendary Mir

Hover any piece of gear: a box beside its tooltip says whether it is **better, worse or about
the same** as what you wear in that slot, **for your class**, as an overall change with the
attack and defence parts and the plain stat differences. Upgrades in the bag, storage or any
other item window get a **green frame and arrow**. `/gear` lists the upgrades in your bag and in
any storage you've opened this session, best first. `/gear marks` turns the marks off and on.

**Every piece of gear** in the bag or storage carries a small figure in its corner: green
`+12%` for better, red `-8%` for worse, amber for an upgrade a level or two away, so you can
compare at a glance (`/gear numbers` hides them). Hovering anything you can't wear yet still
shows what it *would* do, greyed, under the reason ("Needs level 60").

**Coming levels**: gear that needs up to N more levels than you have (default 1, the next level;
a slider on the addon's page, 0 turns it off) and would be an upgrade then is marked **amber**
in the bag, storage and on the floor, and listed after the wear-now upgrades in `/gear`.

Gear you can't wear is never suggested: wrong class, above your level (beyond the amber reach),
or short of a stat it requires (the tooltip's "Requires 20 Destruction", checked against your
totals now).

**On the floor**, an upgrade's cell is filled green with "Upgrade +6%" over it, and a line in
chat says so once when it drops. It judges the pile as picking it up would give it (its own
rolls, via `tlom.ground_item`), so it's the same verdict the bag would show. Loot owned by
someone else is skipped. `/gear ground` (or the tick box on the addon's page) turns it off.

## How it judges

It simulates the swap against your real totals (`tlom.stats()`) and scores the result with the
rules in the game's guide (legendarymir.uk/guide/combat.html, character.html):

| | Attack is worked out from |
|---|---|
| Warrior, Assassin | DC (less the foe's AC) × hit chance (accuracy + 1 against the foe's agility) × swing speed (1.4 s less 47 ms per attack speed, floor 0.8 s) × criticals |
| Wizard | MC (less the foe's MR) × criticals. No accuracy, no swing speed: spells don't use them |
| Taoist | 80 % SC as a spell, 20 % DC as blows |

Luck lifts each roll towards the top of the range. Defence is AC + MR + ½ agility + HP/10
(+ MP/20 for casters). The overall figure weights attack and defence by class: warrior 60/40,
wizard 80/20, taoist 65/35, assassin 75/25. Rings and bracelets are compared with whichever
of your two they'd best replace; an empty slot counts as wearing nothing.

The foe is the monster you have targeted (its AC, MR and agility), or the last one you did,
or a plain one with the agility set on the addon's page (default 20).

## Judgement calls (the guide doesn't say)

- How far luck pulls: taken as luck 10 always rolls the top.
- An item's Critical Damage: taken as tenths of a percent, as a hermit point is.
- The attack/defence balance per class and the defence weights above.
- Not counted: set bonuses, elemental attack and resistance, weight limits, durability left.
- Floor loot: a pile with an `owner` that isn't you is taken to be someone else's and skipped.

## Install

```sh
./install.sh   # copies gear_check/ into the game's addons folder, then /reload in the game
lua5.4 test/sim.lua gear_check   # the model and the tooltip/mark logic against stand-ins
```
