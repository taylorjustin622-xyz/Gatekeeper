#!/usr/bin/env python3
"""Phone-friendly growth-pick planner page (one HTML file, art embedded).
   python3 tools/gen_planner_page.py out.html
Picks typed in the page are saved to the artifact's database (collection "picks", one doc per monster)."""
import base64
import io
import json
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1] if len(sys.argv) > 1 else "/home/claude/out/planner.html"
FAMILIES = ["orc", "accursed", "gnoll", "wyrm", "naga", "golem", "arcane", "troll", "warg", "wyld", "roc",
            "myconid", "chimera", "deep", "fae", "ooze", "fiend", "celestial", "saurian", "void"]
NAMES = {"orc": "Horde", "troll": "Giant", "wyld": "Beast", "golem": "Construct",
         "myconid": "Verdant", "roc": "Sky", "deep": "Abyss"}
RANKS = ["", "Rookie", "Common", "Common", "Rare", "Elite", "Legendary"]
TARGETS = {"one_enemy": "1 foe", "all_enemies": "all foes", "random_enemies": "random foes", "self": "self",
           "one_ally": "1 ally", "all_allies": "party", "one_any": "anyone", "field": "field"}
RES_WORDS = ["", "resists", "strong vs", "immune to"]


def fam(f):
    return NAMES.get(f, f.capitalize())


def eff_text(e):
    t = e["id"].replace("_", " ")
    if "chance" in e:
        return "%s %d%%" % (t, e["chance"])
    if "value" in e:
        return "%s %s" % (t, e["value"])
    return t


def power_text(sk):
    if "mult" in sk or sk.get("type") == "physical":
        m = sk.get("mult", [1, 1])
        hits = int(sk.get("hits", 1))
        s = "x%s" % (("%.2f" % (m[0] / m[1])).rstrip("0").rstrip("."))
        return s + (" x%d hits" % hits if hits > 1 else "")
    if "power" in sk:
        p = sk["power"]
        return "%d-%d" % (p[0], p[0] + p[1])
    return ""


SKILLS = {}


def up_text(k):
    u = k.get("upgrade")
    if not u or u.get("to") not in SKILLS:
        return ""
    return "grows into %s at Lv %d" % (SKILLS[u["to"]]["name"], int(u["level"]))


def sprite_b64(path):
    p = os.path.join(ROOT, path.replace("res://", ""))
    try:
        im = Image.open(p).convert("RGBA")
    except Exception:
        return ""
    buf = io.BytesIO()
    im.save(buf, "PNG", optimize=True)
    return "data:image/png;base64," + base64.b64encode(buf.getvalue()).decode()


def main():
    sp = {}
    for f in os.listdir(os.path.join(ROOT, "data", "species")):
        if f.endswith(".json"):
            d = json.load(open(os.path.join(ROOT, "data", "species", f)))
            sp[d["id"]] = d
    idx = json.load(open(os.path.join(ROOT, "data", "index.json")))["species"]
    idx += [k for k in sp if k not in idx]
    order = sorted(sp, key=lambda i: (FAMILIES.index(sp[i]["family"]), int(sp[i].get("tier", 9)), idx.index(i)))
    skills = {s["id"]: s for s in json.load(open(os.path.join(ROOT, "data", "skills.json")))["skills"]}
    SKILLS.update(skills)
    tr = json.load(open(os.path.join(ROOT, "data", "traits.json")))
    traits = {t["id"]: t for t in tr["traits"]}
    br = json.load(open(os.path.join(ROOT, "data", "breeding.json")))

    def ways(cid):
        out = [(r["a"], r["b"]) for r in br.get("recipes", []) if r.get("child") == cid]
        for pf, row in br.get("family_table", {}).items():
            for mf, c in row.items():
                if c == cid:
                    out.append((pf, mf))
        nm = lambda v: sp[v]["name"] if v in sp else "any " + fam(v)
        return ["%s + %s" % (nm(a), nm(b)) for a, b in out]

    mons = []
    for n, sid in enumerate(order, 1):
        s = sp[sid]
        tier = max(1, min(6, int(s.get("tier", 1))))
        mx = int(s.get("max_level", 40))
        sig = s.get("signature", [])
        mv = []
        for m in s.get("skills", []):
            if m not in skills:
                continue
            k = skills[m]
            mv.append({"n": k["name"], "sig": m in sig, "t": k.get("type", ""), "el": k.get("element", "none"),
                       "tg": TARGETS.get(k.get("target", ""), k.get("target", "")), "mp": int(k.get("mp", 0)),
                       "pw": power_text(k), "fx": ", ".join(eff_text(e) for e in k.get("effects", [])),
                       "d": k.get("desc", ""), "pri": int(k.get("priority", 0)), "up": up_text(k)})
        learns = []
        for lv, m in s.get("learns", []):
            if m not in skills:
                continue
            k = skills[m]
            learns.append({"lv": int(lv), "n": k["name"], "sig": m in sig, "t": k.get("type", ""), "el": k.get("element", "none"),
                           "tg": TARGETS.get(k.get("target", ""), k.get("target", "")), "mp": int(k.get("mp", 0)),
                           "pw": power_text(k), "fx": ", ".join(eff_text(e) for e in k.get("effects", [])),
                           "d": k.get("desc", ""), "pri": int(k.get("priority", 0)), "up": up_text(k)})
        res = {1: [], 2: [], 3: []}
        for k, v in s.get("resist", {}).items():
            v = max(0, min(3, int(v)))
            if v:
                res[v].append(k)
        mons.append({
            "id": sid, "no": n, "name": s["name"], "fam": s["family"], "famName": fam(s["family"]),
            "rank": "%d %s" % (tier, RANKS[tier]), "size": s.get("size", "").capitalize(), "max": mx,
            "lv": list(range(10, mx + 1, 10)), "base": s.get("base", {}),
            "traits": [{"n": traits[t]["name"], "d": traits[t].get("desc", "")} for t in s.get("traits", []) if t in traits],
            "moves": mv, "learns": learns, "res": ["%s %s" % (RES_WORDS[l], ", ".join(res[l])) for l in (3, 2, 1) if res[l]],
            "desc": s.get("desc", ""), "ways": ways(sid), "img": sprite_b64(s.get("sprite", "")),
        })
    gen = []
    for k in skills.values():
        if k.get("signature"):
            continue
        gen.append({"n": k["name"], "sig": False, "t": k.get("type", ""), "el": k.get("element", "none"),
                    "tg": TARGETS.get(k.get("target", ""), k.get("target", "")), "mp": int(k.get("mp", 0)),
                    "pw": power_text(k), "fx": ", ".join(eff_text(e) for e in k.get("effects", [])),
                    "d": k.get("desc", ""), "pri": int(k.get("priority", 0)), "up": up_text(k)})
    tord = ["physical", "magic", "breath", "support", "special", "passive"]
    parent = {k["upgrade"]["to"]: k["id"] for k in skills.values() if k.get("upgrade")}
    byname = {k["name"]: k["id"] for k in skills.values()}

    def line(m):
        i, depth = byname[m["n"]], 0
        while i in parent and depth < 5:
            i, depth = parent[i], depth + 1
        r = skills[i]
        return (int(r.get("mp", 0)), r["name"], depth)
    gen.sort(key=lambda m: (tord.index(m["t"]) if m["t"] in tord else 9, m["el"]) + line(m))
    fams = [{"id": f, "name": fam(f), "count": sum(1 for m in mons if m["fam"] == f)} for f in FAMILIES]
    data = json.dumps({"mons": mons, "fams": fams, "gen": gen}).replace("<", "\\u003c")
    html = TEMPLATE.replace("__DATA__", data)
    open(OUT, "w").write(html)
    print("wrote", OUT, len(html) // 1024, "KB,", len(mons), "monsters")


TEMPLATE = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Gatekeeper Monster Planner</title>
<style>
:root{--bg:#10191f;--panel:#1a2a33;--panel2:#22353f;--text:#e2e2d6;--dim:#93a8a8;--acc:#e8be60;--line:#2e4650;
--hp:#d66056;--mp:#628cd6;--atk:#e2a048;--def:#96a078;--agl:#6ec48c;--int:#b078d2;--ok:#6ec48c}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.4 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
header{position:sticky;top:0;z-index:5;background:var(--bg);padding:10px 12px 8px;border-bottom:1px solid var(--line)}
h1{margin:0 0 8px;font-size:18px;letter-spacing:.06em;color:var(--acc)}
.row{display:flex;gap:8px;align-items:center}
input[type=search]{flex:1;min-width:0;padding:9px 10px;border-radius:8px;border:1px solid var(--line);background:var(--panel);color:var(--text);font-size:15px}
select{padding:9px 6px;border-radius:8px;border:1px solid var(--line);background:var(--panel);color:var(--text);font-size:15px;max-width:42%}
#status{font-size:12px;color:var(--dim);margin-top:6px;min-height:16px}
main{padding:8px 10px 60px}
.famhead{margin:18px 4px 6px;font-size:13px;letter-spacing:.1em;color:var(--dim);text-transform:uppercase}
.card{background:var(--panel);border-radius:10px;margin:6px 0;overflow:hidden;border:1px solid var(--line)}
.top{display:flex;align-items:center;gap:10px;padding:8px 10px;cursor:pointer;user-select:none}
.top img{width:48px;height:48px;object-fit:contain;image-rendering:pixelated;flex:none}
.top .nm{font-weight:650;font-size:16px}
.top .sub{font-size:12.5px;color:var(--dim)}
.top .pk{margin-left:auto;font-size:12px;color:var(--dim);text-align:right;flex:none}
.top .pk b{color:var(--acc);font-weight:600}
.body{display:none;padding:2px 12px 12px;border-top:1px solid var(--line)}
.card.open .body{display:block}
.art{display:flex;justify-content:center;background:var(--panel2);border-radius:8px;margin:10px 0}
.art img{width:160px;height:160px;object-fit:contain;image-rendering:pixelated}
h3{margin:14px 0 6px;font-size:12px;letter-spacing:.12em;color:var(--acc)}
.stats{display:grid;grid-template-columns:36px 30px 1fr;gap:3px 8px;align-items:center;font-size:13px}
.bar{height:7px;background:#29404a;border-radius:4px;overflow:hidden}.bar i{display:block;height:100%}
.item{margin:6px 0}.item b{font-weight:600}.item .d{color:var(--dim);font-size:13.5px}
.tag{display:inline-block;font-size:11px;padding:1px 6px;border-radius:9px;background:#3a3020;color:var(--acc);margin-left:4px;vertical-align:1px}
.meta{font-size:12px;color:var(--dim)}
.grow{font-size:12.5px;color:var(--ok);margin-top:2px}
.lore{font-style:italic;color:#c9c9bd;font-size:14px;margin-top:8px}
.picks label{display:block;font-size:12px;color:var(--dim);margin:8px 0 3px}
.picks textarea{width:100%;min-height:42px;padding:8px;border-radius:8px;border:1px solid var(--line);background:var(--bg);color:var(--text);font:14px/1.35 system-ui,sans-serif;resize:vertical}
.picks textarea:focus{outline:none;border-color:var(--acc)}
.empty{color:var(--dim);text-align:center;margin:40px 0}
.note{font-size:12.5px;color:var(--dim);margin:4px 2px 0}
</style></head><body>
<header>
 <h1>GATEKEEPER · MONSTER PLANNER</h1>
 <div class="row"><input id="q" type="search" placeholder="Search monsters, moves, traits"><select id="fam"></select></div>
 <div id="status">Loading…</div>
</header>
<main id="list"></main>
<script id="data" type="application/json">__DATA__</script>
<script>
const DATA = JSON.parse(document.getElementById("data").textContent);
const STATS = [["HP","hp"],["MP","mp"],["ATK","atk"],["DEF","def"],["AGL","agl"],["INT","int"]];
const picks = {};           // monster id -> {lv10: "...", ...}
let db = null;
const statusEl = document.getElementById("status");
function setStatus(t){ statusEl.textContent = t; }
function el(tag, cls, text){ const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }

// --- saving: the artifact's database when available, this browser otherwise ---------------
function localLoad(){ try { return JSON.parse(localStorage.getItem("gk_picks") || "{}"); } catch(e){ return {}; } }
function localSave(){ try { localStorage.setItem("gk_picks", JSON.stringify(picks)); } catch(e){} }
const timers = {};
function savePick(id){
  localSave();
  if (!db) { setStatus("Saved on this device only (not synced)."); return; }
  clearTimeout(timers[id]);
  setStatus("Saving…");
  timers[id] = setTimeout(async () => {
    try { await db.doc("picks/" + id).set(picks[id]); setStatus("Saved."); }
    catch(e){ setStatus("Couldn't save to the cloud; kept on this device."); }
  }, 700);
}
function countFilled(m){ const p = picks[m.id] || {}; return m.lv.filter(l => (p["lv"+l]||"").trim()).length; }

// --- rendering ----------------------------------------------------------------------------
const famSel = document.getElementById("fam");
famSel.appendChild(new Option("All families", ""));
famSel.appendChild(new Option("General moves (" + DATA.gen.length + ")", "@moves"));
for (const f of DATA.fams) famSel.appendChild(new Option(f.name + " (" + f.count + ")", f.id));
const list = document.getElementById("list");
const cards = {};

function buildBody(m, body){
  body.textContent = "";
  if (m.img){ const a = el("div","art"); const im = new Image(); im.src = m.img; im.alt = m.name; a.appendChild(im); body.appendChild(a); }
  body.appendChild(el("div","meta", m.famName + " · " + m.rank + " · " + m.size + " · max level " + m.max + " · " + m.lv.length + " picks"));
  body.appendChild(el("div","lore", m.desc));
  body.appendChild(el("h3", null, "STATS AT LEVEL 1"));
  const st = el("div","stats");
  for (const [lab,k] of STATS){
    const v = m.base[k] || 0;
    st.appendChild(el("span", null, lab)); st.appendChild(el("b", null, String(v)));
    const b = el("div","bar"); const i = el("i"); i.style.width = Math.min(100, v/64*100) + "%"; i.style.background = "var(--" + k + ")"; b.appendChild(i); st.appendChild(b);
  }
  body.appendChild(st);
  body.appendChild(el("h3", null, "TRAITS"));
  if (!m.traits.length) body.appendChild(el("div","d","None."));
  for (const t of m.traits){ const it = el("div","item"); it.appendChild(el("b", null, t.n)); it.appendChild(el("div","d", t.d)); body.appendChild(it); }
  body.appendChild(el("h3", null, "BORN KNOWING (" + m.moves.length + ")"));
  for (const mv of m.moves) body.appendChild(moveItem(mv));
  if (m.learns.length){
    body.appendChild(el("h3", null, "LEARNS BY LEVEL"));
    for (const mv of m.learns){ const it = moveItem(mv); it.firstChild.textContent = "Lv " + mv.lv + "  " + mv.n; body.appendChild(it); }
  }
  if (m.res.length){ body.appendChild(el("h3", null, "RESISTANCES")); for (const r of m.res) body.appendChild(el("div","d", r)); }
  body.appendChild(el("h3", null, "BRED FROM"));
  body.appendChild(el("div","d", m.ways.length ? m.ways.join("  ·  ") : "Wild only."));
  body.appendChild(el("h3", null, "YOUR PICKS"));
  body.appendChild(el("div","note","One choice per level. Write it however you like, e.g. \"+10% ATK\", \"learn Ember\", \"gain Thick Fur\"."));
  const pw = el("div","picks");
  for (const l of m.lv){
    const lab = el("label", null, "Level " + l); const ta = document.createElement("textarea");
    ta.value = (picks[m.id] || {})["lv"+l] || ""; ta.rows = 2;
    ta.addEventListener("input", () => { picks[m.id] = picks[m.id] || {}; picks[m.id]["lv"+l] = ta.value; savePick(m.id); updateCount(m); });
    pw.appendChild(lab); pw.appendChild(ta);
  }
  const nl = el("label", null, "Notes"); const nt = document.createElement("textarea");
  nt.value = (picks[m.id] || {}).notes || ""; nt.rows = 2;
  nt.addEventListener("input", () => { picks[m.id] = picks[m.id] || {}; picks[m.id].notes = nt.value; savePick(m.id); });
  pw.appendChild(nl); pw.appendChild(nt);
  body.appendChild(pw);
}
function moveItem(mv){
  const it = el("div","item"); it.appendChild(el("b", null, mv.n));
  if (mv.sig) it.appendChild(el("span","tag","signature"));
  const bits = [mv.t, mv.el !== "none" ? mv.el : null, mv.tg, mv.mp ? mv.mp + " MP" : "free", mv.pw ? "power " + mv.pw : null, mv.pri > 0 ? "goes first" : (mv.pri < 0 ? "goes last" : null)].filter(Boolean);
  it.appendChild(el("div","meta", bits.join(" · ") + (mv.fx ? " · " + mv.fx : "")));
  it.appendChild(el("div","d", mv.d));
  if (mv.up) it.appendChild(el("div","grow", "↑ " + mv.up));
  return it;
}
function updateCount(m){ const c = cards[m.id]; if (c) c.pk.innerHTML = ""; if (c){ const b = el("b", null, countFilled(m) + "/" + m.lv.length); c.pk.appendChild(b); c.pk.appendChild(document.createTextNode(" picks")); } }

function render(){
  const q = document.getElementById("q").value.trim().toLowerCase();
  const f = famSel.value;
  list.textContent = "";
  let lastFam = "", shown = 0;
  if (f === "@moves" || (!f && q)){
    const mvs = DATA.gen.filter(mv => !q || (mv.n + " " + mv.el + " " + mv.t + " " + mv.fx + " " + mv.d).toLowerCase().includes(q));
    if (mvs.length){
      list.appendChild(el("div","famhead", "General moves · any monster can learn these"));
      const box = el("div","card"); const body = el("div","body"); body.style.display = "block"; let lastT = "";
      for (const mv of mvs){
        if (mv.t !== lastT){ body.appendChild(el("h3", null, mv.t.toUpperCase())); lastT = mv.t; }
        body.appendChild(moveItem(mv));
      }
      box.appendChild(body); list.appendChild(box); shown++;
    }
    if (f === "@moves"){ if (!shown) list.appendChild(el("div","empty","No moves match.")); return; }
  }
  for (const m of DATA.mons){
    if (f && m.fam !== f) continue;
    if (q){
      const hay = (m.name + " " + m.famName + " " + m.traits.map(t=>t.n).join(" ") + " " + m.moves.map(x=>x.n).join(" ") + " " + m.learns.map(x=>x.n).join(" ")).toLowerCase();
      if (!hay.includes(q)) continue;
    }
    if (m.fam !== lastFam){ list.appendChild(el("div","famhead", m.famName)); lastFam = m.fam; }
    let c = cards[m.id];
    if (!c){
      const card = el("div","card"); const top = el("div","top");
      if (m.img){ const im = new Image(); im.src = m.img; im.alt = ""; top.appendChild(im); }
      const t = el("div"); t.appendChild(el("div","nm", m.name)); t.appendChild(el("div","sub", "No." + String(m.no).padStart(3,"0") + " · " + m.rank)); top.appendChild(t);
      const pk = el("div","pk"); top.appendChild(pk);
      const body = el("div","body");
      top.addEventListener("click", () => { const open = card.classList.toggle("open"); if (open && !body.dataset.built){ buildBody(m, body); body.dataset.built = "1"; } });
      card.appendChild(top); card.appendChild(body);
      c = cards[m.id] = {card, pk, body};
    }
    updateCount(m);
    list.appendChild(c.card); shown++;
  }
  if (!shown) list.appendChild(el("div","empty","No monsters match."));
}
document.getElementById("q").addEventListener("input", render);
famSel.addEventListener("change", render);

Object.assign(picks, localLoad());
render();
setStatus("Connecting…");
(async () => {
  let done = false;
  const t = setTimeout(() => { if (!done) setStatus("Working offline: picks save on this device."); }, 10000);
  try {
    db = window.claude ? await window.claude.use("db") : null;
  } catch(e){ db = null; }
  if (!db){ done = true; clearTimeout(t); setStatus("Working offline: picks save on this device."); return; }
  try {
    const snap = await db.collection("picks").get();
    const docs = snap.docs || snap;
    for (const d of docs){
      const id = d.id; const val = typeof d.data === "function" ? d.data() : d.data;
      if (!val) continue;
      picks[id] = Object.assign({}, picks[id] || {}, val);
    }
    // anything typed offline before this load goes up now
    for (const id of Object.keys(picks)) if (!docs.some(d => d.id === id)) db.doc("picks/" + id).set(picks[id]).catch(()=>{});
    localSave();
    done = true; clearTimeout(t);
    for (const m of DATA.mons){ const c = cards[m.id]; if (c && c.body.dataset.built){ c.body.dataset.built = ""; if (c.card.classList.contains("open")){ buildBody(m, c.body); c.body.dataset.built = "1"; } } }
    render();
    setStatus("Picks sync to your planner. " + Object.keys(picks).length + " monsters started.");
  } catch(e){ done = true; clearTimeout(t); setStatus("Couldn't load saved picks; saving on this device."); }
})();
</script></body></html>
"""

if __name__ == "__main__":
    main()
