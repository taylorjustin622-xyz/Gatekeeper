"""Rewrites data/skills.json in the effect-based move format and imports the
user's 34 original moves (from the old Python skills.py, section 1).
Run from the project root: python3 tools/migrate_moves.py"""
import json, re

def mv(id, name, desc, type, target, mp, power=None, element="none", mult=None, hits=None,
       priority=None, effects=(), enemy_power=None, airborne=False):
    m = {"id": id, "name": name, "desc": desc, "type": type, "element": element,
         "target": target, "mp": mp}
    if power: m["power"] = power
    if enemy_power: m["enemy_power"] = enemy_power
    if mult: m["mult"] = mult
    if hits: m["hits"] = hits
    if priority: m["priority"] = priority
    if airborne: m["airborne"] = True
    m["effects"] = [dict(e) for e in effects]
    return m

E = lambda id, **kw: dict(id=id, **kw)

old = {s["id"]: s for s in json.load(open("data/skills.json"))["skills"]}
moves = [
    # --- test moves, converted ---
    mv("ember", "Ember", "Small fire spell on one foe.", "magic", "one_enemy", 2, [8, 4], "fire"),
    mv("emberstorm", "Emberstorm", "Fire spell on all foes.", "magic", "all_enemies", 6, [12, 6], "fire", enemy_power=[10, 5]),
    mv("spark", "Spark", "Lightning on one foe.", "magic", "one_enemy", 3, [10, 5], "bolt"),
    mv("gale", "Gale", "Cutting wind on all foes.", "magic", "all_enemies", 4, [7, 5], "wind", enemy_power=[6, 4]),
    mv("scorch_breath", "ScorchBrth", "Fiery breath on all foes.", "breath", "all_enemies", 0, [6, 4], "fire"),
    mv("frost_breath", "FrostBrth", "Icy breath on all foes.", "breath", "all_enemies", 0, [6, 4], "ice"),
    mv("mend", "Mend", "Heals one ally.", "magic", "one_ally", 2, [25, 10], effects=[E("heal")], enemy_power=[20, 8]),
    mv("mend_all", "MendAll", "Heals the whole party.", "magic", "all_allies", 6, [18, 8], effects=[E("heal")], enemy_power=[14, 6]),
    mv("drowse", "Drowse", "Puts foes to sleep.", "magic", "all_enemies", 3, effects=[E("sleep", chance=85)]),
    mv("muddle", "Muddle", "Confuses one foe.", "magic", "one_enemy", 3, effects=[E("confuse", chance=85)]),
    mv("venom_spore", "VenomSpore", "Poison spores on all foes.", "breath", "all_enemies", 3, effects=[E("poison", chance=100)]),
    mv("soften", "Soften", "Lowers all foes' defense.", "magic", "all_enemies", 3, effects=[E("debuff_def", chance=100)]),
    mv("ironhide", "Ironhide", "Raises own defense.", "magic", "self", 2, effects=[E("buff_def")]),
    mv("bubble_shield", "BubbleWall", "Raises the party's defense.", "magic", "all_allies", 4, effects=[E("buff_def")]),
    mv("quicken", "Quicken", "Raises the party's agility.", "magic", "all_allies", 3, effects=[E("buff_agl")]),
    mv("twin_jab", "TwinJab", "Two quick hits.", "physical", "one_enemy", 0, mult=[3, 4], hits=2),
    mv("tailspin", "Tailspin", "Four hits on random foes.", "physical", "random_enemies", 0, mult=[5, 8], hits=4),
    mv("charge_up", "ChargeUp", "Next hit lands about 2.5x.", "support", "self", 0, effects=[E("charge")]),
    mv("sidestep", "Sidestep", "Dodges half the hits this turn; acts first.", "special", "self", 0, priority=1536,
       effects=[E("evasion", value=1)]),
    # --- the user's original moves (old skills.py section 1) ---
    mv("blood_whip", "BloodWhip", "Damage converts to party healing.", "physical", "one_enemy", 6, mult=[4, 5],
       effects=[E("party_heal", value=100)]),
    mv("life_tap", "LifeTap", "Drains 10% of the foe's HP (max 200).", "magic", "one_enemy", 4,
       effects=[E("hp_percent", value=10), E("drain_hp", value=100)]),
    mv("raven_beak", "RavenBeak", "Hit, then steal MP.", "physical", "one_enemy", 0, mult=[1, 1],
       effects=[E("steal_mp_hit", value=50)]),
    mv("sonic_thrust", "SonicThrust", "Strikes first and pierces half of DEF.", "physical", "one_enemy", 3, mult=[1, 1],
       priority=1024, effects=[E("pierce", value=50)]),
    mv("can_opener", "CanOpener", "Double damage against buffed foes; breaks buffs.", "physical", "one_enemy", 4,
       mult=[1, 1], effects=[E("punish_buffs")]),
    mv("ghost_strike", "GhostStrike", "True damage: level x 3.", "special", "one_enemy", 10,
       effects=[E("fixed_level", value=3)]),
    mv("mirror_shield", "MirrorShield", "Reflects physical attacks.", "support", "one_ally", 6,
       effects=[E("reflect_phys", value=2)]),
    mv("mp_gift", "MPGift", "Sacrifice HP to give MP.", "support", "one_ally", 0, effects=[E("mp_gift", value=25)]),
    mv("venom_mist", "VenomMist", "Badly poisons all foes.", "breath", "all_enemies", 5,
       effects=[E("deadly_poison", chance=80)]),
    mv("elemental_ward", "ElementalWard", "The party resists breath attacks.", "support", "all_allies", 8,
       effects=[E("resist_breath", value=4)]),
    mv("graveyard_call", "GraveyardCall", "Calls a fallen ally back to fight.", "special", "self", 15,
       effects=[E("summon", chance=100)]),
    mv("sacrifice_play", "SacrificePlay", "Falls to fully heal the party.", "support", "self", 0,
       effects=[E("sacrifice_heal")]),
    mv("rust_breath", "RustBreath", "Lowers all foes' defense and agility.", "breath", "all_enemies", 4,
       effects=[E("debuff_def", chance=85), E("debuff_agl", chance=85)]),
    mv("mana_leak", "ManaLeak", "The foe loses MP each time it acts.", "magic", "one_enemy", 4,
       effects=[E("mana_leak", chance=100, value=5)]),
    mv("second_wind", "SecondWind", "Passive: once per battle, heals 25% when nearly down.", "passive", "none", 0,
       effects=[E("second_wind")]),
    mv("mana_shield", "ManaShield", "Damage is taken from MP first.", "support", "self", 8,
       effects=[E("mana_shield", value=3)]),
    mv("solar_flare", "SolarFlare", "Light damage to all foes and may blind.", "magic", "all_enemies", 10, [36, 18], "light",
       effects=[E("blind", chance=60, value=4)]),
    mv("synergy", "Synergy", "Your side's next attack hits 1.5x.", "support", "none", 5, effects=[E("synergy")]),
    mv("gravity_well", "GravityWell", "Grounds wind and airborne moves.", "magic", "none", 12, effects=[E("gravity", value=3)]),
    mv("final_curse", "FinalCurse", "Passive: curses whoever fells it.", "passive", "none", 0, effects=[E("final_curse")]),
    mv("mimicry", "Mimicry", "Copies the foe's resistances.", "special", "one_enemy", 10, effects=[E("copy_resists")]),
    mv("blood_link", "BloodLink", "Curses the foe.", "magic", "one_enemy", 6, effects=[E("curse", chance=80, value=6)]),
    mv("flash_step", "FlashStep", "A weak hit that strikes first.", "physical", "one_enemy", 2, mult=[3, 4], priority=1024),
    mv("void_wave", "VoidWave", "Removes every field effect and buff.", "magic", "none", 15, effects=[E("void")]),
    mv("contagion", "Contagion", "Passes your ailments to the foe.", "special", "one_enemy", 5, effects=[E("contagion")]),
    mv("spirit_sap", "SpiritSap", "Steals the foe's attack power.", "magic", "one_enemy", 3, effects=[E("steal_atk", chance=80)]),
    mv("lure", "Lure", "Draws single-target attacks.", "support", "self", 4, effects=[E("taunt", value=3)]),
    mv("chaos_breath", "ChaosBreath", "A random ailment on every foe.", "breath", "all_enemies", 12,
       effects=[E("random_status", chance=100)]),
    mv("gamble_slash", "GambleSlash", "A critical hit or a miss.", "physical", "one_enemy", 2, mult=[1, 1],
       effects=[E("crit_or_miss", value=50)]),
    mv("echo_chant", "EchoChant", "The ally's next spell casts twice.", "support", "one_ally", 8, effects=[E("echo")]),
    mv("pressure_point", "PressurePoint", "Stuns the foe if the user is faster.", "physical", "one_enemy", 4, mult=[1, 1],
       effects=[E("stun_if_faster", chance=70)]),
    mv("shatter", "Shatter", "Breaks buffs; double damage against them.", "physical", "one_enemy", 6, mult=[1, 1],
       effects=[E("punish_buffs")]),
    mv("soul_link", "SoulLink", "The party shares its HP evenly.", "special", "all_allies", 12, effects=[E("equalize_hp")]),
    mv("regen_guard", "RegenGuard", "Heals half of physical damage taken.", "support", "one_ally", 10,
       effects=[E("regen_guard", value=3)]),
]
for m in moves:
    if m["id"] in old and old[m["id"]].get("anim"):
        m["anim"] = old[m["id"]]["anim"]
json.dump({"skills": moves}, open("data/skills.json", "w"), indent=1)

# Give each test monster two of the new moves so they show up in battles.
extra = {"blobbit": ["soul_link", "regen_guard"], "cinderling": ["solar_flare", "sonic_thrust"],
         "bristlehog": ["can_opener", "pressure_point"], "gustling": ["flash_step", "gravity_well"],
         "sproutkin": ["venom_mist", "life_tap"], "burrowbug": ["mirror_shield", "second_wind"]}
for sid, add in extra.items():
    p = f"data/species/{sid}.json"
    sp = json.load(open(p))
    for a in add:
        if a not in sp["skills"]:
            sp["skills"].append(a)
    json.dump(sp, open(p, "w"), indent=1)
print(len(moves), "moves written")
