import json
K=["fire","ice","bolt","wind","blast","sleep","confuse","poison","paralyze","surround","weaken","death"]
R=lambda **k:{**{x:0 for x in K},**k}
S=lambda *v:dict(zip(["hp","mp","atk","def","agl","int"],v))
def sp(id,name,fam,base,gr,crit,expt,skills,res):
    return dict(id=id,name=name,family=fam,sprite=f"res://assets/art/monsters/{id}.png",base=base,growth=gr,
                max_level=40,crit_type=crit,exp_type=expt,skills=skills,resist=res)
species=[
 sp("blobbit","Blobbit","jelly",S(18,8,11,9,12,20),S(4,2,3,3,3,2),1,1,["mend","drowse","bubble_shield"],R(ice=1,sleep=1,poison=2)),
 sp("cinderling","Cinderling","dragon",S(24,6,16,12,8,12),S(5,1,4,3,2,1),1,3,["ember","scorch_breath","tailspin"],R(fire=3,blast=1,weaken=1)),
 sp("bristlehog","Bristlehog","beast",S(22,4,15,14,10,8),S(5,1,4,4,2,1),2,2,["twin_jab","ironhide","charge_up"],R(surround=1,confuse=1,paralyze=1)),
 sp("gustling","Gustling","bird",S(16,10,12,8,20,16),S(3,2,3,2,5,2),1,2,["gale","quicken","muddle"],R(wind=3,surround=2,sleep=1)),
 sp("sproutkin","Sproutkin","plant",S(20,10,10,11,9,18),S(4,3,2,3,2,2),0,1,["venom_spore","mend_all","soften"],R(poison=3,sleep=2,ice=1)),
 sp("burrowbug","Burrowbug","bug",S(19,6,13,16,11,10),S(4,1,3,4,3,1),1,1,["spark","frost_breath","sidestep"],R(bolt=2,blast=2,poison=1,death=1)),
]
for s in species: json.dump(s,open(f"data/species/{s['id']}.json","w"),indent=1)
json.dump({"species":[s["id"] for s in species]},open("data/index.json","w"),indent=1)
skills=[
 dict(id="ember",name="Ember",kind="damage",dmg_type=1,element="fire",target="one_enemy",mp=2,power=[8,4],enemy_power=[8,4]),
 dict(id="emberstorm",name="Emberstorm",kind="damage",dmg_type=1,element="fire",target="all_enemies",mp=6,power=[12,6],enemy_power=[10,5]),
 dict(id="spark",name="Spark",kind="damage",dmg_type=1,element="bolt",target="one_enemy",mp=3,power=[10,5],enemy_power=[10,5]),
 dict(id="gale",name="Gale",kind="damage",dmg_type=1,element="wind",target="all_enemies",mp=4,power=[7,5],enemy_power=[6,4]),
 dict(id="scorch_breath",name="ScorchBrth",kind="damage",dmg_type=2,element="fire",target="all_enemies",mp=0,power=[6,4],enemy_power=[6,4]),
 dict(id="frost_breath",name="FrostBrth",kind="damage",dmg_type=2,element="ice",target="all_enemies",mp=0,power=[6,4],enemy_power=[6,4]),
 dict(id="mend",name="Mend",kind="heal",target="one_ally",mp=2,power=[25,10],enemy_power=[20,8]),
 dict(id="mend_all",name="MendAll",kind="heal",target="all_allies",mp=6,power=[18,8],enemy_power=[14,6]),
 dict(id="drowse",name="Drowse",kind="status",status="sleep",element="sleep",acc="b",target="all_enemies",mp=3),
 dict(id="muddle",name="Muddle",kind="status",status="confuse",element="confuse",acc="b",target="one_enemy",mp=3),
 dict(id="venom_spore",name="VenomSpore",kind="status",status="poison",element="poison",acc="a",target="all_enemies",mp=3),
 dict(id="soften",name="Soften",kind="debuff",stat="def",element="weaken",acc="a",target="all_enemies",mp=3),
 dict(id="ironhide",name="Ironhide",kind="buff",stat="def",target="self",mp=2),
 dict(id="bubble_shield",name="BubbleWall",kind="buff",stat="def",target="all_allies",mp=4),
 dict(id="quicken",name="Quicken",kind="buff",stat="agl",target="all_allies",mp=3),
 dict(id="twin_jab",name="TwinJab",kind="strike",hits=2,mult=[3,4],target="one_enemy",mp=0),
 dict(id="tailspin",name="Tailspin",kind="strike",hits=4,mult=[5,8],random_targets=True,target="all_enemies",mp=0),
 dict(id="charge_up",name="ChargeUp",kind="charge",target="self",mp=0),
 dict(id="sidestep",name="Sidestep",kind="guard",guard="dodge",target="self",mp=0,priority=1536),
]
json.dump({"skills":skills},open("data/skills.json","w"),indent=1)
json.dump({"items":[
 dict(id="herb",name="Herb",kind="heal",power=[30,5],price=10),
 dict(id="jerky",name="Jerky",kind="meat",fp=30,price=30),
 dict(id="antidote",name="Antidote",kind="cure",status="poison",price=10)]},open("data/items.json","w"),indent=1)
print(len(skills),"skills")
