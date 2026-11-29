# Gatekeeper

An original monster-taming RPG in the style of the Game Boy Color classics. It is built in
**Godot 4.4** and designed to be played and developed on an Android phone.

All names, art and music are original. Only the game mechanics are modelled on the genre.

## Play it on your phone

1. Install **Godot Engine 4.4** for Android: Google Play, search "Godot Engine".
2. On this GitHub page, tap **Code → Download ZIP**. Extract it, for example to `Documents/Gatekeeper`.
3. Open Godot. Tap **Import**, pick the folder's `project.godot` and open it.
4. Tap ▶ (Run Project). The title screen offers **Continue**, **New Game**, **Load Game**, the
   **Bestiary**, the **Studio** and a **Test Battle**.
   In battle, the top half is the game screen and the bottom half has the D-pad, A/B and MENU.

To update later, download the ZIP again and replace the folder. **First send your Studio work**
(below), or replacing the folder will overwrite it.

### Sending your Studio changes to Claude

Studio → **Export** → **Make ZIP**. It finds every sprite, monster, move, map and so on you
changed or added (compared with the game as shipped, listed in `export_manifest.json`) and
packs them into `Gatekeeper_changes_<date>.zip` in the folder above the game (e.g. Documents).
Attach that one file in the chat. To rescue work from an older copy of the game, unzip the new
version to a new folder, open it, and use **Scan another folder** on the old one; files that
are just older shipped versions are ignored, so only your own edits are packed.

## Controls

| Touch | Keyboard | Action |
|---|---|---|
| D-pad | Arrow keys | Move the cursor |
| A | Z / Enter / Space | Confirm, or skip a message |
| B | X / Esc | Back |

## Families and traits

- 20 families. Seven have broader player-facing names (ids unchanged in the data): orc = **Horde**,
  troll = **Giant**, wyld = **Beast**, golem = **Construct**, myconid = **Verdant**, roc = **Sky**,
  deep = **Abyss** (`FAMILY_NAMES` in `scripts/core/effects.gd`).
- Every monster has its own list of 1-3 **traits** (`"traits"` in its species file, edited in the
  Monster Creator). Each family has a *usual* trait (`"family"` in `data/traits.json`) that new
  monsters start with; it is no longer forced on the whole family.

## No two monsters alike

Every monster rolls its own hidden **potential** (0-15 per stat; above average adds +1 to that stat on some level-ups, below average takes 1 away), a **quirk** (Balanced, or one stat up and one down, e.g. Brawny +ATK -INT), a **build** (small / normal / large for its kind: large has more HP and ATK, less AGL, and hits half a size harder with weight moves) and, 1 time in 10, a **talent** (a personal trait such as Lucky, Hardy or Stubborn). Hatchlings average their parents' potential with a small upward drift and may inherit a talent. The party status screen shows it all (A to page: stats, moves, profile, traits). Logic in `scripts/core/individual.gd`.

## Learning moves

Each monster starts with its own 2-4 moves and learns 3-5 general moves as it levels (`"learns": [[level, move id], ...]` in its species file, up to 8 moves in all). A wild monster arrives already knowing what it would have learned by its level. `tools/gen_learnsets.py` drew the first learnsets from each monster's stats, element, size and family (`--write --keep` only fills monsters that have none, so hand edits survive). Every monster's main signature move also grows into a stronger form late in its career.

## Moves that grow

Many general moves grow into a stronger version at a set level (`"upgrade": {"to": id, "level": N}` in skills.json): Ember becomes Firebolt at 24, Rush becomes Blink Strike at 22, Body Slam becomes Landslide at 24, and so on. The swap happens on level-up (with a message) and when a battle starts, so a high-level wild monster already has the grown move. If a monster already knows the grown move, the old one is dropped.

Physical moves can also scale in new ways: `weight` (size vs size), `use_def` / `use_agl`, `accuracy`, `sure_hit`, `keen_edge`, `execute`, `desperation`, `vs_ailing` and `revenge`.

Support and disruption have their own toolkit: `heal_pct`, `regen`, `transfuse`, `barrier`, `reraise` (gets back up once), `haste`, `focus` (next spell x1.5), `buff_all`, `spikes`; and on foes `burn`, `seed` (drains HP to the caster), `drowsy` (asleep next turn), `heal_block`, `slow`, `expose` (takes more damage), `provoke` (can only attack the caster) and `pilfer` (steals raised stats). Most of these moves grow too (Soothe → Restore → Miracle, Ward → Aegis, Mark → Death Mark...).

Damaging spells have their own tricks: `imbue` leaves an element on the target and a different element sets off a reaction (Melt x2, Shatter can stun, Firestorm, Magma, Grounding... +60%); `weather` boosts one element +50% and weakens its opposite for 4 turns; `escalate` (stronger each cast in a row), `channel` (charge a turn, then x2.2), `delayed` (lands later), `overload` (spends all MP), `wild` (random power), `psychic` (INT vs INT), `vitality` (weaker when hurt), `overflow` (damage past a kill spills over), `unblockable` and `pure`.

## Saving

- The game **autosaves** whenever you change maps (including gate floors), at the healer, and
  when you go back to the title. There are also **3 save slots** in the map menu (MENU > SAVE).
- Saves live in Godot's user folder (`user://saves/slot_N.json`, slot 0 = autosave). They keep
  the party, farm, bag, gold, seen/owned monsters, position, opened chests, the gate you're in
  (its floors are rebuilt from the saved seed), play time and progress flags.
- Species data is looked up again on load, so Studio edits reach old saves. Monsters, moves,
  items or maps that were deleted are dropped with a warning instead of breaking the save.

## Map menu

MENU on the map opens **Party** (status pages, moves, traits, set the lead), **Bag** (use
Herbs and Antidotes on the map), **Monsters** (the Bestiary), **Save** and **Title**.
In a Studio walk-test, MENU still returns to the Studio.

## Current state (M1, in progress)

- **Battle engine** (`scripts/core/`), using the original's documented formulas:
  - normal damage bands, crits, dodge by AGL and the 3rd-slot penalty
  - resistance tables A to D, status accuracy and buff caps
  - turn order by speed score, sleep, confusion and poison
  - running, recruiting by friendship points and the wild-level multipliers
  - EXP and level-ups
- **Personality**: plan training tables, the 27-row affinity table and the obedience check.
- **AI**: plan-weighted skill scoring and the original targeting rules. This is a v1 subset of the
  original's ~150 rules.
- **Playable test battle** (`scenes/battle_test.tscn`): Fight, Plan (Charge, Mixed, Cautious,
  Command), Item (Herb, Jerky, Antidote) and Run, plus recruiting.
- **Studio** (`scenes/studio.tscn`): the in-game creator tools, built touch-first for a phone.
  - **Move Creator**: searchable move list. Each move has a type (Physical, Magic, Breath, Support,
    Special, Passive, Field), a target, an element, MP, and power (or ATK multiplier and hits).
    On top of that, a list of effects from the **effect library** (`scripts/core/effects.gd`): 70+
    effects in 11 groups (statuses, restoring, buffs, debuffs, damage riders, protect, sacrifice,
    special, field, passive, overworld), each with its own chance and value. The live summary shows
    damage at each resistance level and which monsters know the move. Saving runs the data check
    first and refuses broken data.
  - **Animation Maker**: frame-by-frame move animations (32x32 or 64x64), onion skin, per-frame
    flash and shake, one-tap generators, live preview, zoom. Battles play them.
  - **Monster Creator**: species (sprite, family, base stats, a named growth curve per stat,
    resistances, up to 8 moves), plus Curves (draggable graph, shapes, scale to total), Sim, VS
    and Census pages.
  - **Breeding**: recipe priority (monster+monster, monster+family, family+family, family table,
    else the pedigree), eggs, plus, stat inheritance. The editor has comma-list recipe entry with
    locks and typo checks, the family table, a pair tester, a family tree view and rules.
  - **Pixel Forge**: any picture (phone files or system picker) to a game sprite with up to 8
    colours. Pixel art is read on its own pixel grid (JPEG seams ignored) and only shrunk by whole
    steps or a small squeeze, so nothing smears; boxed-in background and soft edge fringes are
    removed. Pick the monster first and its body size sets the box: small 64, medium 96,
    large 128. `tools/import_art.gd` batch-converts a family, and `tools/restore_accent.py` wins
    back an accent colour (glowing eyes, fire) that the 8-colour palette dropped.
    Monsters > Edit > **Edit / recolour art** opens a monster's sprite here for touch-ups,
    Hue/Sat/Light palette swaps, and **Save variant** copies.
  - **Tile Creator**: 32x32 tiles with 4-colour palettes (max 8 per set), behaviour flags, a 3x3
    repeat preview, and screenshot import that skips duplicate tiles. Saves JSON + a PNG atlas.
  - **Map Creator**: Ground / Deco / Logic layers; Pen, Rect, Fill, Pick and Hand; zoom; the
    screen guide (10x9 tiles = one game screen); undo. Things: NPCs (talk, healer, shop, farm,
    breeder, boss), warps, signs, the player start, chests and visible monsters. Map page:
    name, tileset, size and the wild encounter table. **WALK** saves and opens the walk-test.
  - **Gate editor**: dungeon presets (tileset tiles, floors, screens per floor, levels per floor,
    battle chance, boss with dialogue), a weighted monster pool with floor ranges, hand-made
    10x9 rooms whose exits are detected from their edges, and a floor preview with any seed.
    Floors are generated: screens joined by a random tree plus loops, hand-made rooms where the
    exits fit, stairs in the farthest screen, the boss guarding the exit on the last floor.
- **Walk-test** (`scenes/walk.tscn`): grid walking, ledge hops, warps between maps, signs, NPCs
  (talking across counters, the healer heals), chests, visible monsters, and wild battles in
  tall grass that return you to the map afterwards. Starter maps: Rootvale and its house; the
  south exit leads into the Mossy Cave gate (3 floors + boss).
- **Screen**: 320x576 portrait, integer-scaled. The battle screen is laid out in 160x288 units
  drawn at 2x, so text is chunky while monster sprites (64/96/128 px by body size) show every
  pixel, standing on one ground line.
- **Content**: 73 monsters in 12 families (the roster in `docs/monster_roster.md`, built by
  `tools/gen_roster.py` with stand-in moves). All 72 roster monsters have real pixel art; ten
  (Frostwhelp, Blobbit, Inkling, Tomebiter, Ashpelt, Winterhowl, Honeymaw, Quillwing, Stormbeak,
  Cliffshriek) are placeholders waiting on redesigns and 53 moves, including the 34 original moves from the old Python
  prototype (BloodWhip, LifeTap, SoulLink, GravityWell...), plus 50 move animations. All of it is
  JSON in `data/`.

## Layout

```
data/            species/*.json, skills.json, items.json, index.json, curves.json,
                 breeding.json, anims.json, tilesets/*.json, maps/*.json, gates.json
scripts/core/    pure logic: rng, formulas, battler, personality, ai, battle_engine, effects,
                 curves, breeding, pixel_forge, tiles, maps, gates, anim
scripts/studio/  the Studio tools
scripts/ui/      pixel_text (8x8 bitmap font), battle_screen, walk_screen, launcher
scripts/autoload Data (loads JSON), Game (party, inventory)
assets/          fonts/, art/monsters/
tests/           headless tests and a UI driver
tools/           asset and data generators
```

## Developer commands

```
godot --headless --path . -s tests/run_tests.gd      # logic tests
godot --headless --path . -s tests/print_battle.gd   # print one battle log
xvfb-run godot --path . -s tests/ui_driver.gd --rendering-driver opengl3   # UI screenshots
python3 tools/gen_assets.py path/to/font8x8_basic.h  # regenerate font + placeholder sprites
python3 tools/gen_test_data.py                       # regenerate test JSON
python3 tools/gen_tilesets.py                        # regenerate the starter tilesets
python3 tools/gen_maps.py                            # regenerate the starter maps
python3 tools/gen_roster.py                          # add new roster monsters (skips existing)
```

## Bestiary PDF

`python3 tools/gen_bestiary_pdf.py` prints every monster to `docs/Gatekeeper_Bestiary.pdf`
(phone-shaped pages: cover, contents, a page per family and per monster).

## Art clean-up

`tools/clean_art.py <src> <dst.png>` removes the background (keeping white parts inside the
monster), ground shadows, watermarks and specks before `tools/import_art.gd`; `tools/despeck.py`
tidies finished sprites.

## Balance tools

`tools/auto_balance.py` runs the balance tourney at Lv 10, 25 and 45 and nudges monsters outside 36-63% duel wins (base stats at Lv 10, growth curve steps above it), skipping support monsters whose team win% is fine.

- `tests/balance_tourney.gd`: round-robin tournament within each rank (1v1 and 3v3) at one level
  (`LV=25`). Writes `/tmp/tourney.tsv` (win % per monster). Healthy: everyone ~35-65%.
- `tests/rank_check.gd`: how often each rank beats the rank below at the same level.
- `tests/move_audit.gd`: uses every move and checks each of its effects actually happens.

Balance rules of thumb: every rank grows on a steady (linear) curve, higher ranks with bigger totals;
a move's strength (`mult`) scales its damage; spells grow +1.67% per INT, breath per avg(ATK, INT);
healing +0.6% per INT; free multi-hit moves total about 1.2x a normal attack.
