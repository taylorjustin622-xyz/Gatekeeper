# Legacy Python projects: review notes (for Gatekeeper)

## PythonProject3/battle.py (1157 lines, pygame) — READ FULLY
- Commands: FIGHT / SCOUT / ITEM / RUN (2x2). Per-monster command (Command-style, every turn): skill list = Attack + learned + Defend, MP shown, scrolling 3-row list.
- SCOUT (DQM Joker style): actor "intimidates" target; scout% += clamp(ATK/targetMaxHP*10, 1..25), shown above enemy sprite in green. Recruit on victory: last killed enemy, chance = 5% + meat bonus*100 + scout%.
- Meat items: Rib/BeefJerky/PorkChop +10%, Sirloin +20%, BadMeat -5% recruit bonus. Herb 30 / Potion 60 heal.
- Recruit flow: "X stands up! Join?" -> NICKNAME input (10 chars) -> if party full: overflow menu [Send to Farm | Swap Member] -> swap picker.
- Enemy variants ("variant" prefix on name, override sprite), A/B/C suffixes, stat variance 0.9-1.1, exp_yield = base exp*(1+0.2*lvl).
- Eggs in party are skipped. Arena mode: no scout, no run.
- Level-up report queue -> menu.draw_level_up_window after battle.
- Turn: speed = AGI + rand(0..5); Priority/Defense effects +999; Defend +999. Enemy AI: 40% random skill if MP else attack, random target.
- Run 60%. On fail, enemies get free round.
- End of turn: poison = maxHP/10 per turn, 3 turns; all int statuses tick down; field effects tick down with "The X effect faded."
- Status checks: stun (lose 1 turn), sleep (33% wake), paralyze (15% recover/turn), mana_leak (lose 10% MP on act).
- **Synergy**: using same move TYPE as the last move used (by anyone) = x1.5 "Synergy boost!".
- **Field_Gravity**: 3 turns, blocks Wind/Flying element moves.
- **Second Wind** passive: everyone, once per battle, at <10% HP heal 25%.
- **Echo** (Buff_Echo): next Magic repeats at 50%.
- **Sacrifice/cover** status: protector takes single hits for team.
- Reflect: reflect_magic / reflect_breath / reflect_phys statuses bounce to caster.
- Effects implemented: Equalize_HP, Drain_HP_Percent (10% cur HP, heal cap 200), Cure_X/Cure_All, Heal (power+INT/4), Revive (50%), MP_Transfer (25% own HP -> 20% target maxMP), Drain_MP/Steal_MP (10-20), Summon_Ghost (ATK/2), Mimicry (copy family), Dispel_Buffs, Invincible_Turn, Buff_X (3 turns), Stance_X, Reflect_X, Agi_Check_Stun (if faster, 70% hit + stun), Punish_Buffs/Punish_Def_Buff (x2 vs buffed, strips buffs), Status_X/Debuff_X with chance, Instant_Death (chance x family death resist), Attack_Twice/4_Times, Random_Effect (casts random skill), Summon_* (enemy calls help), Die_Self (sacrifice), Nuke/Crit (x2.5+100), Decay_AOE (each subsequent target x0.7), Mana_Shield (dmg to MP), Phys_PartyHeal (dmg split as heal to allies), Attack_Then_DrainMP (steal dmg/2 MP), Reactive heal (RegenGuard: 50% of phys dmg back, 3 turns), Recoil_Hit 25%, poison-on-hit, Final_Curse (on death: killer gets def_down/stopspell/slow).
- Damage: Physical = ATK/2 - DEF/4 + power (x2 DEF when defending, x1.5 buff_def), Pierce halves DEF, Slayer x1.5 vs family, chargeup x2. Magic = power + INT/16. Breath = power + INT/32, halved by breath_resist. All x family element resistance, x0.9-1.1.
- GhostStrike fixed = level*3. Invincible -> 0.
- Old-name mapping: Seal_Magic->StopSpell, Seal_Breath->MouthShut, Stun_* -> Stun, Fly_Then_Hit -> Crit_Priority, Copy_Incoming_Skill -> Reflect_Magic.

## PythonProject3/skills.py (413 lines) — READ FULLY
- 189 moves. Fields: name, cost, power (abs number OR multiplier <2 for physical e.g. 0.75), type (Physical/Magic/Breath/Support/Special/Passive/Field), target (Enemy/Ally/All_Enemies/All_Allies/Self/Field/Random/All_Enemies_Random/All_Random), effect, effect_chance %, element (Fire/Ice/Wind/Lightning/Explosion/Light/Earth), desc (short).
- Section 1 = 34 USER-ORIGINAL moves (keep names): BloodWhip, LifeTap, RavenBeak, SonicThrust, CanOpener, GhostStrike, MirrorShield, MPGift, VenomMist, ElementalWard, GraveyardCall, SacrificePlay, RustBreath, ManaLeak, SecondWind, ManaShield, SolarFlare, Synergy, GravityWell, FinalCurse, Mimicry, BloodLink, FlashStep, VoidWave, Contagion, SpiritSap, Lure, ChaosBreath, GambleSlash, EchoChant, PressurePoint, Shatter, SoulLink, RegenGuard.
- Section 2 "Restored DWM classics" + Section 3 "Core" = DQ names (rename in Gatekeeper, keep mechanics).
- Notable mechanic ideas beyond DWM1: Field-type overworld moves (Repel/Tiptoe reduce encounters, EagleEye locate items, Smell locate monsters, Identify items, Whistle instant encounter, Passtime day/night, StepGuard safe floor, MapMagic show map); Passive moves (SecondWind, FinalCurse); Field battle effects (GravityWell, VoidWave, ThickFog seal all magic, Synergy); dance category (DanceShut seals dances); summons (CallHelp/YellHelp/GraveyardCall); gender-based stun (Ahhh); Focus = act twice next turn; HighJump = fly (untargetable) then hit; Imitate copy last skill; Parry; Berserker/Massacre hit anyone; Decay_AOE tail swipe; RockThrow Earth element; MegaMagic uses all MP.
- Tiered spell families (small/med/heavy) per element; breaths 4 tiers; slayers per family incl. Metal; elemental slashes.

## PythonProject3/level_manager.py (217) — READ FULLY
- SKILL_EVOLUTIONS: skill upgrades with level + stat requirements (e.g. Blaze->Blazemore at Lv13 & INT116) — same idea as DWM skill learn conditions. Weaker versions removed when stronger owned. Max 8 skills.
- EXP to next = 10 * L^2.2 * growth_rate/10 (cap 99).
- award_exp returns a level-up REPORT dict {stats gains summed, new_skills, evolved_skills} shown in a window after battle.
- Stats come from get_stats_for_level(real_name, level) (curve-based), gains = difference.

## PythonProject3/monsters.py (579) + monsters.json + growth_curves.json + families.py — READ
- monsters.json: 315 monsters (DWM2 roster; DQ names/sprites -> do NOT import). Schema: id, name, family, desc, base_stats{hp,mp,atk,def,agi,int}, growth_ids{HP..INT -> curve id}, skills[{name,lvl}], sprite, growth_rate (EXP speed, few have it).
- 11 families: Slime, Dragon, Beast, Bird, Plant, Bug, Devil, Zombie, Material, Water, Boss (+ Metal in resist table).
- Stat(level) = base + sum(curve[2..level]) — per-stat curve id. 32 ROM-derived curves w/ human names (CURVE_NAMES: "Warrior", "Mage", "Late Bloomer", "Early Peak", "Plateau", "Metal Slime", "Boss", "Godlike"...).
- growth_curves.json (dev_tools): 33 NAMED curves, each = 100 per-level increments, named by shape + total at Lv99: "Linear Standard 300", "BloomEarly350", "BloomLate700", "HiLoHiLo550", "Jumpy125", "EarlyPeak525", "MidPeak415", "ExtremeEarlyFalloff725", "BossTier999", "UltraLow10"... -> great model for a Gatekeeper Curve Editor (shape + total).
- families.py: family default resistance profiles over 11 categories (Fire, Ice, Wind, Lightning, Explosion, Heat(breath), Cold(breath), Status, Death, Magic, Physical); tiers WEAK 1.0 / STRONG 0.4 / IMMUNE 0 / ABSORB -0.5 (heals); per-monster override dict. Personality per family (Zombies immune to status, Metal immune to all but physical, Devils immune to death).

## PythonProject3/breeding.py (404) — READ FULLY
- Recipes: SPECIAL (species+species, either order), same family -> pedigree species, FAMILY table (pedigree fam + mate fam -> species; 8x8 grid), FAMILY_DEFAULTS fallback. (All DQ names -> Gatekeeper needs its own recipe data; Breeding Tree editor.)
- Child is an **EGG** first (name "Egg", egg.png, is_egg, real_name hidden) -> hatches later (eggs skipped in battle). Nice reveal mechanic.
- plus = max(parent plus)+1. Stats = child base + (p1+p2)/4. Inherits ALL parent skills (minus Attack/Defend/Wait) + child's Lv1 natural skills; keeps child's skill_tree for future learning. Gender random +/-.

## breeding_menu.py (191) / farm_system.py (130) / custom_recipes.json — READ FULLY
- Breeding UI: pick Pedigree (A) then Partner (B) from Party [P] + Farm [F] (tags), both Lv10+ rule, can't self-breed, gender check present but commented out (testing). Confirm screen shows "EGG: <real species> (+plus)", HP/ATK/INT preview, first 3 skills. Parents removed, egg goes to farm.
- Farm: WITHDRAW / DEPOSIT / EXIT, party max 3, can't deposit last monster, list shows "Egg" or Lv.
- custom_recipes.json: "A|B": child strings — written by breeding_tool.py (recipe editor output).

## encounters.py (143) / arena.py (225) — READ FULLY
- Encounter regions keyed by map id (incl. procedural "tutorial_cave_floor_N", "mid_game_mountain_floor_0"): encounter_rate per step, min/max enemies, min/max level, weighted pool {species: weight}; name-substring fallbacks for generated floors; 5-step safety buffer after a battle; rate ramps +5% after 20 steps, +10% after 40. -> Gatekeeper "Encounter table" editor per map/floor.
- Arena: ranks G..S, entry fee, 3 rounds of fixed 3-monster teams, prize gold + item, 20% HP heal between rounds, defeat revives party at 1 HP (no softlock), no scout/run in arena. Inventory cap 20.

## items.py / shop.py / save_manager.py / settings.py / player.py — READ FULLY
- ITEM_DEX: Potion (HEAL 30), HiPotion (HEAL 100), Rib (SCOUT +20%), Sirloin (SCOUT +50%) — effect/value/price/desc. Shop has its own table (Potion, Rib, Warp Wing = escape dungeon). Merchant NPC passes stock list + greeting to shop. Inventory = flat list (cap 20).
- Save: pickle {current_map, player_pos, gold, inventory, party, farm, opened_chests}; tolerant loading with defaults + legacy key. Dungeons regenerate (not saved).
- 800x600, 32px tiles, Z interact / X menu, WASD+arrows.

## PythonProject3/main.py (1119) — READ FULLY (overworld engine)
- Screen = one 15x11-tile chunk (480x352) + 64px HUD (party sprites + HP/MP). Zelda-style screen-flip camera: when player crosses a screen edge, camera scrolls 16px/frame to the next screen (state SCROLLING). (GBC Gatekeeper: 10x9 screen of 16px tiles.)
- Grid movement 4px/frame, 2-frame walk anim per facing from hero sheet (4 rows: down/up/left/right). LEDGE tile 'J': walking down onto it hops 2 tiles with sine arc.
- Tile letters: X floor, W wall, S side, T/B/C corners, D door, G gate (2-frame animated portal), V void, J ledge, K chest, O opened chest. Per-map tileset via map_config; separate collision_data layer.
- Chests: opened set (map,x,y) persists; loot roll 40% Potion / 30% Rib / 30% 100G.
- NPC roles: DIALOGUE, SHOP (stock list + greeting), HEALER (full restore), FARM, BREEDER (also HATCHES an egg in party: reveals species), DEBUG (gives Lv10 breeding pair), DEBUG_LEVEL (+1000 XP), MONSTER (visible overworld monster "M:Name:Lv" -> battle, removed), BOSS (dialogue then battle; removed after win). NPCs turn to face player. Signs (read when stepped on or faced).
- Warps (map,x,y)->(map,x,y); 'DUNGEON' warp generates a multi-floor dungeon on entry; spiral black-tile wipe transition for dungeon/floor changes.
- Encounters only on dungeon-ish maps (_floor_, mtn_, keep_) via step counter.
- create_new_monster: stats from curves x0.9-1.1, starting skills = Lv-appropriate non-evolved, max 3; 1/100 SHINY chance (uses <name>_shiny.png if present); variants with manual sprite; eggs; gender.
- Wipe -> respawn at start "shrine" fully healed. Starter "Slimey" gets hero bonus stats. Start inventory 3 Potion 2 Rib, 500G.
- Keys: Space interact/advance, I inventory, M/Enter menu, L load, B debug battle.

## PythonProject3/menu.py (421) — READ FULLY
- DWM-style field menu: 2x2 command grid INFO / ITEM / SKIL / OPTN + gold window + 3 party sprites (4x) + footer (name, gender symbol coloured +red/-blue, Lv, H, M).
- STATUS screen: big sprite, nickname, gender, TYPE (family), LEADER tag (slot 0), LV/HP/MP/ATK/DEF/AGI/INT, EXP bar with "NEXT: n XP", skills (first 4). Left/right cycles party; Space = make leader (move to slot 0).
- OPTN: SAVE / EXIT. ITEMS: field use (Potion heals leader).
- Level-up report window: "<name> is Level N!", +stats in 2 columns, "<old> turned into <new>!" (blue), "Learned <skill>!", "Press A".

## npcs.py (316) — READ: earlier standalone overworld prototype (smooth-follow camera clamped to map, NPC sheet, warp tiles D/G, Z interact). Superseded by main.py (screen-flip camera). Nothing unique.

## maps.py (map editor export) + exported_map.txt — READ
- World: hub "out_tree_test" (15x22, tileset 'test', int tile indices) with HEALER/DEBUG NPCs; doors to room_0, temp_farm_room (FARM npc), temp_breeder_room (BREEDER npc), temp_warp_room = **gate room with 3 doors -> DUNGEON warps: tutorial_cave, mid_game_mountain, high_level_keep** (DWM Great-Tree-of-gates pattern). Interiors use tileset 'interior'. Start at hub (9,4).
- Map cells are either int tile index (tileset grid) or letter codes; collision layer separate (0/1). Warp value ('DUNGEON', type, 0) triggers generation.

## PythonProject3/dungeon_gen.py (273) — READ FULLY
- DUNGEON_TYPES: tutorial_cave 3 floors, mid_game_mountain 5, high_level_keep 8 (+tileset).
- Floor = 3x3 grid of 15x11 chunks; spanning tree via DFS (random backtracker) gives N/S/E/W connections; each chunk from TEMPLATES keyed by sorted exits (e.g. 'N','NSEW'), else procedural box room with centred 3-wide doors. Start = centre of top-left chunk, stairs 'G' = centre of bottom-right chunk; floors linked hole->next start; floor_0 = entrance. Names "<type>_floor_<n>". (Gatekeeper uses DWM's 4x4 screen algorithm; user's chunk-template idea = our hand layouts.)

## PythonProject3/map_editor.py (1179) — READ (logic fully; draw code skimmed)
- Two layers toggled by tabs/TAB: VISUAL (tile art from per-map tileset, int index) and LOGIC (collision 0/1 + entities). Auto-derives collision from brush solidity when missing.
- Tools: PAINT (drag), RECT (drag rectangle), FILL (flood); Alt+click = eyedropper; right-click = erase (visual->Void, logic->remove entity + floor); pan with Space/middle mouse; Shift+arrows resize map (min 5); H toggles 15x11 SCREEN/CHUNK GUIDE overlay; cursor POS readout.
- Map list (scrollable, 6 visible): New (25x15 void), Rename (inline text), Duplicate (incl. entities), Delete (confirm modal, keeps >=1). Per-map tileset dropdown; tile palette grid from the tileset image (scroll).
- Entities: NPC (role dropdown DIALOGUE/SHOP/FARM/BREEDER/HEALER/DEBUG/DEBUG_LEVEL, sheet dropdown, facing dropdown, sprite index cycle 0-7, text), WARP (mode STATIC -> dest map + x/y, or DUNGEON -> dungeon type list), SPAWN (unique player start), SIGN (text). Click existing entity to select/inspect.
- Export (Ctrl+S / button with "SAVED!" feedback) writes maps.py: world_map, collision_data, map_warps, map_npcs, map_signs, map_config, chest_data, start_config.
- (map_editor_backup*.py are older copies — not staged; same lineage.)

## dungeon_chunk_editor.py (363) — READ
- One 15x11 chunk at a time; pick CHUNK TYPE (ROOM, HALL_V/H, 4 corners, 4 T-junctions, CROSS_4WAY, 4 DEAD_ENDs, BOSS_ARENA) and BIOME (DEFAULT, GRASS, CAVE, ICE, FIRE, TOWER, WATER, SKY; each loads tileset_<biome>.png or a coloured placeholder).
- COLLISION mode (keys 1-4: W wall / . floor / X void / G gate, colour overlay with letters) and VISUAL mode (tile palette).
- Smart connection guides: required sides per type; edge cells that are floor are AUTO-DETECTED as exits (green), missing required exits show cyan centre-3 suggestions.
- Export prints chunk_data {type, biome, exits (auto), collision rows, visual (col,row) rows} — to be pasted into the generator's template library.

## tileset_slicer.py (102) / sprite_ripper.py (140) + assets/sprite_ripper_pil.py — READ
- Tileset slicer: open a screenshot, cut into 32x32 cells, DE-DUPLICATE identical tiles (byte hash), pack unique tiles 10 wide into PROCESSED_<name>.png. -> Tile Creator "import screenshot -> unique tiles".
- Sprite ripper (OpenCV; PIL variant too): background = top-left pixel with tolerance (JPG noise), mask -> external contours, drop specks < area 50, sort in READING ORDER (row clustering, 20px), crop each, make bg transparent (looser tolerance), save numbered or by optional names list. -> Pixel Forge "sheet slicer" for the user's own art sheets.

## sprite_editor.py (474) — READ FULLY
- 48x48 grid, palette 5 slots (0 = eraser/transparent + 4 colours), active slot, click palette swatch to recolour (colorchooser), zoom +/- & mouse wheel, middle-drag pan, scrollbars, right-click = eyedropper, Flood Fill toggle, Clear, Auto-Crop (centre content), Replace Color (index->index), grid lines toggle, Load PNG -> MANUAL CROP popup (drag red rectangle or "Full Image"), Save PNG.
- Import: fit into 48x48 keeping aspect, background key = most common PERIMETER colour, monster pixels = alpha>100 and >60 from key; palette = top-4 DISTINCT frequent colours (min weighted distance) as k-means seeds -> k-means 4, sorted dark->light; map pixels to nearest (weighted RGB distance).

## monster_editor.py (707, pygame "Pro Edition") — READ (logic fully, drawing skimmed)
- Backed by SQLite via monsters_db (fetch_all/save_all) and also exports monsters_db.py FULL_MONSTER_DB.
- Sidebar: New, Save (Ctrl+S), live SEARCH box filtering list, scrollable list; unsaved-changes indicator.
- Fields (click to type): NAME (rename), hp, mp, attack, defense, agility, intelligence, resistance, growth_rate, exp, gold, family (dropdown: Slime..Water, Boss, ???), sprite filename (live 128px preview with red-X placeholder if missing). Duplicate / Delete buttons.
- Skills column: "Add skill" dropdown with SEARCH, scroll; each learned skill has REQUIREMENTS: lvl, hp, mp, atk, def, int, agi (DWM learn conditions) editable; delete selected; hover TOOLTIP shows skill info (desc/cost/power/type from skills_data).
- Data sanitizer upgrades old string skill lists to dicts.

## dev_tools.py (1111, tkinter "DWM2 Dev Tools") — READ FULLY  *** closest ancestor of Gatekeeper Studio ***
- Desktop/MOBILE toggle (480x800, big fonts, 50px rows, touch ScrollableFrame with drag-scroll). Tabs: Edit | Mass | Sim | VS | Census | Curve. Edits monsters.json (+backup path) and growth_curves.json.
- Edit: list + search, New/Copy/Del; fields Name, Family (combo), Sprite (+preview), XP Rate; Stats grid = BASE value + CURVE dropdown per stat; Skills text "Name:lvl" lines + multi-select Skill Picker with level entry; Apply / Save File.
- Mass: sortable table (Name, Family, BST, XP rate, 6 bases, 6 curve ids), family filter, BULK edit: attribute + Set To / Add / Multiply + value over filtered rows; double-click cell edits (curve cells -> curve chooser); delete selection.
- Sim: monster + level slider 1-99 -> stats with progress bars.
- VS: two monsters at a level, mirrored bar chart per stat.
- Census: rank all monsters by BST at Lv99, sortable.
- Curve: pick curve, Rename, New (98 increments), TARGET MAX + "Scale" (rescale increments to hit an exact Lv99 total, distributing remainder), raw text edit, plot cumulative curve with DRAGGABLE KEYFRAME HANDLES at Lv 5,10..95,99 — dragging redistributes increments evenly between neighbouring keyframes while preserving later totals; "Max:" label. Save curves JSON.

## mass_stat_editor.py (451) — READ (earlier generation of dev_tools Mass tab)
- SQLite monsters.db (name PK, base stats, resistance, growth_rate, exp, gold, family, sprite, skills JSON, growth_hp..int as AVERAGE gain per level). Sortable/filterable table w/ inline edit, family filter, BST column, Save & Sync DB (+ export monsters_db.py), Reload.
- GrowthGraph: all 6 stats plotted together to Lv99 (colour-coded legend: HP red, MP blue, ATK orange, DEF green, AGI teal, INT purple).

## skill_editor.py (277, "DWM Ultimate Skill Editor") — READ FULLY
- Form: Name, MP Cost, Power/Mult (float ok), Type (Physical/Magic/Breath/Special/Support/Field), Element (None, Fire, Ice, Wind, Lightning, Explosion, Light, Earth, Metal, Flying), Target (Enemy, All_Enemies, All_Enemies_Random, Random, Self, Ally, All_Allies, Party, Field), Effect Logic (sorted dropdown of the effect library, grouped: Healing & Cures / Damage Modifiers / Slayers / Status / Special / Buffs&Debuffs / Defensive / Suicide&Gamble / Field&Utility incl. Show_Map, Force_Encounter, Immune_Dmg_Tiles, Drastically_Reduce_Dmg), Effect Chance slider 0-100, VALID FAMILIES list (restrict who can learn). Clear / Save to Memory / WRITE TO FILE (pprint skills.py via ast-safe load).

## breeding_tool.py (257) — READ FULLY
- Fast recipe entry: Pedigree(s) + Mate(s) comboboxes accept COMMA LISTS -> cartesian product of recipes for one Child; names validated against monsters+families (typo warning lists skipped names); LOCK checkboxes on pedigree and child keep values between entries; swap ⇅; Enter = add; smart focus/clearing; sortable table (family recipes first), delete key removes; load/save by regex-rewriting SPECIAL_RECIPES block in breeding.py.

## convert_csv_to_db.py (434) + DWM2 CSVs + monsters_db.py (252K data) + maintenance scripts — READ
- CSV pipeline: family sheets (Name, MaxLvl, Exp, HP..INT) + Calculators (per-monster growth curve ids) + StatChart (per-level increments for curves 1-31, averaged) + Skills sheet (skill, MP, learn LV + HP/ATK/DEF/AGL/INT reqs) -> merged FULL_MONSTER_DB (exp, gold=5 default). DWM2 data — reference only.
- Maintenance scripts reveal recurring DATA-INTEGRITY pain: cleanup_attack.py / fix_attack_bug.py strip "Attack"/"Defend" accidentally stored as learnable skills; force_strip_skills.py / strip_evolved_skills.py remove tier-2/3 skills from base lists (they should come via evolution); name case/spelling mismatches ("Whitefire" vs "Whiteair", "Biattack" vs "BiAttack"); check_db.py/debug_image.py quick inspectors.
  -> LESSON for Gatekeeper Studio: stable lowercase IDs separate from display names, references by id, and a built-in DATA VALIDATOR (unknown refs, upgrades listed as base skills, reserved Attack/Defend, missing sprites) run on save.
- DWM2 Skills.csv columns: Skill, MP, LV, HP/ATK/DEF/AGL/INT reqs, Learns Naturally (monster list), **Learn by Combining** (skills learned when a monster knows component skills, e.g. Aquawall from Bounce+Tidalwave — DWM2 skill fusion), Upgrades Into, Description. Calculators sheet = breeding stat calculator (parents -> child Lv1 stats, gains per 10 levels).

## Pixel art monster maker (uploaded attachment, 3582 lines = newest; ripperv4.py = older 1241-line version with engines A-F only) — engines READ earlier; UI READ now
- MOBILE-FIRST tkinter run on ANDROID (Pydroid: defaults to /sdcard): 48x48 canvas, 2 compact header rows (LOAD / RIP / SAVE ; OUT outline / MIR mirror / GRD grid / CRP auto-crop), tools row (UNDO, PEN, FILL, GET eyedropper, HAND pan, MV:ALL/REF/ART move-target cycle), palette row (EDT + slots T,1-4).
- REFERENCE IMAGE LAYER for tracing: IMG load, S-/S+ scale, ref opacity slider, art opacity slider, eyedropper can sample the reference into the current slot.
- ThumbnailFileBrowser: full-screen, 6 thumbnails/page, background-thread thumbnail loading, UP/BACK, SYS (system picker), first/prev/next/last, page slider + jump entry.
- VirtualKeyboard for filenames (no OS keyboard needed). Undo history. Auto-outline (fill transparent cells touching non-outline colour with index 1).
- Engine picker A-H; A/E two-phase VariationSelector (6 strategy previews -> 6 outline previews); F/G Ink+Detail (G = live sliders + presets + auto-tune BG threshold from corner luminance spread); H = Game-Ready Pixelizer with sliders BG thresh/Edge thresh/Smooth/Cleanup and two live previews (Clean vs Outline) rendered on a worker thread with render tokens (debounced), APPLY under preferred one. RIP = crop dialog -> Safe Fill engine.

## Tactics/monster_builder.py (302, "Beast Tactics Dev") — READ FULLY (different game idea)
- Android-targeted (/storage/emulated/0). Portrait scrolling form: 200px portrait + "BROWSE GALLERY" (ImagePickerPopup: Folders/Images tabs, UP, paged grid, PREV/NEXT, page jump GO; copies chosen image into project monster_images/), Name entry with tap-to-focus + X clear, Family dropdown (Paladin/Orc/Beast/Undead/Construct), Class (Warrior/Berserker/Sage/Rogue/Knight/Priest), 6 stat SLIDERS 1-40 (Strength, Agility, Defence, Constitution, Resistance, Arcana) with live value, big SAVE UNIT -> monster_db.json append. (monster_images has one AI-generated image.)

## PythonProject2 (earlier generation, 3190 lines) — READ (battle, monsters, skills, breeding, world, tiles, dungeon_gen, menus)
- Hub START_ROOM with 3 GATE portals (Beginning Forest / Underground Cave / Calm Lake) + Farm and Shop buildings; each gate has name, encounter_rate, weighted pool (rare Metaly 5).
- Monsters: MONSTER_DEX with named growth rates (Very Fast 0.5 .. Very Slow 1.5 EXP multiplier), base stats, starting skills, LEARNSET {level: skill}, sprite_file + FALLBACK_COLOR (coloured placeholder when art missing), to_dict/from_dict saves. Buff stages: +-25% per stage, clamp 0.25x..2x.
- Battle: FIGHT / ITEM / SCOUT / RUN; SCOUT = +20% recruit chance per use; meat items add scout%; recruit = last enemy "stood up" + nickname; rewards XP = lvl*20, gold = lvl*10 per enemy; level-up report screen.
- Breeding: BREEDING_CHART (species/family pairs both orders), same-family defaults, child stats = max((p1+p2)/4, child base), inherits union of skills, predict_child() preview.
- Dungeon gen v1: 40x30 random rooms (5-10, 25 attempts, no overlap) + L-shaped tunnels (roguelike).
- tiles.py: GENERATED placeholder tileset in code (grass, brick wall, water w/ glint, tall grass, red carpet w/ gold trim) — no art needed to start.
- party_menu: right-side panel list + selected monster sprite & stats.

## PythonProject1/dwm_clone.py + PythonProject/DMW_Clone (earliest) — READ
- First prototypes: single-file grid walker + 1v1 battle (640x480, GB-ish palette), then a src/ package (entities/systems): SpriteSheet loader (colorkey from top-left, grid slicing w/ margins/padding), centred CameraGroup, 16x16 walls, 3-enemy battle layout mock (centre/left/right). Historical only.

## "PythonProject3 - Copy (2)" (older snapshot) — DIFFED vs current
- dungeon_gen (richer than current!): DUNGEON PRESETS {prefix, floors, base_level, level_growth per floor, monster list, BOSS species + boss sprite + boss dialogue, biome}; per-floor spawn table min/max level = base + (floor-1)*growth; named chunk templates (dead ends N/S/E/W, 'NS' Pillar Room, 'EW' Wide Hall, corners, T's, 'NSEW' Donut Room w/ central pillar); final BOSS ROOM (15x15) with BOSS NPC (dialogue -> battle at base+floors*growth+2) and a RETURN GATE to overworld.
- level_manager: deterministic "growth personality" per species+stat via md5 hash -> Linear / Early bloomer (x1.5 <30, x0.5 60+) / Late bloomer (x0.5 <30, x1.6 60+) / Wavy (x1.3/x0.7 alternating decades); EXP = 10*L^2.3*rate/10; bigger SKILL_EVOLUTIONS table (Cover->Guardian, TatsuCall->DiagoCall->SamsiCall->BazooCall summons chain, MPass tiers, TailWind->StormWind, WaterShot->TidalWave...).
- skills.py older (no custom section yet), battle.py older (stat calc from base+growth/8).
- "PythonProject3 - Copy" = same lineage (not separately diffed beyond file list; sizes match Copy(2)).

=== REVIEW COMPLETE: all project code files read (pip/venv/.idea excluded); DQ-ripped art (assets/*.png ~250 sprites, npc sheets, master_sheet) and DWM2 data noted but not used. ===
