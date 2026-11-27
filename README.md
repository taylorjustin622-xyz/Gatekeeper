# Gatekeeper

An original monster-taming RPG in the style of the Game Boy Color classics. It is built in
**Godot 4.4** and designed to be played and developed on an Android phone.

All names, art and music are original. Only the game mechanics are modelled on the genre.

## Play it on your phone

1. Install **Godot Engine 4.4** for Android: Google Play, search "Godot Engine".
2. On this GitHub page, tap **Code → Download ZIP**. Extract it, for example to `Documents/Gatekeeper`.
3. Open Godot. Tap **Import**, pick the folder's `project.godot` and open it.
4. Tap ▶ (Run Project). The launcher offers **Play Test Battle** and **Studio**.
   In battle, the top half is the game screen and the bottom half has the D-pad, A/B and MENU.

To update later, download the ZIP again and replace the folder.

## Controls

| Touch | Keyboard | Action |
|---|---|---|
| D-pad | Arrow keys | Move the cursor |
| A | Z / Enter / Space | Confirm, or skip a message |
| B | X / Esc | Back |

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
  - **Animation Maker**: frame-by-frame move animations (16x16 or 32x32), onion skin, per-frame
    flash and shake, one-tap generators, live preview. Battles play them.
  - Coming next: Monsters, Breeding, Maps, Tiles and Pixel Forge.
- **Content**: 6 test monsters and 53 moves, including the 34 original moves from the old Python
  prototype (BloodWhip, LifeTap, SoulLink, GravityWell...), plus 50 move animations. All of it is
  JSON in `data/`.

## Layout

```
data/            species/*.json, skills.json, items.json, index.json
scripts/core/    pure logic: rng, formulas, battler, personality, ai, battle_engine
scripts/ui/      pixel_text (8x8 bitmap font), battle_screen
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
```
