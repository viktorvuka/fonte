#!/usr/bin/env python3
"""Relève les familles OFL des fonderies libres sur GitHub et écrit macos/fonderies.json.

Chaque famille est figée sur un commit : les liens pointent vers raw.githubusercontent.com/<dépôt>/<sha>/…,
donc le catalogue ne bouge pas tant qu'on ne relance pas ce script. Seules les familles dont le dépôt
porte la licence SIL Open Font License sont retenues (fichier de licence lu, pas seulement le badge GitHub).

Usage : python3 fonderies.py   (demande `gh` connecté, pour la limite d'appels)
"""
import io, json, re, subprocess, sys, urllib.request
from pathlib import Path
from fontTools.ttLib import TTFont

FONDERIES = {
    "velvetyne": "Velvetyne",
    "collletttivo": "Collletttivo",
    "theleagueof": "The League of Moveable Type",
    "omnibus-type": "Omnibus-Type",
}
EXCLUS = re.compile(r"(^|/)(sources?|src|web|webfonts?|woff2?|test|tests|old|archives?|proofs?|specimens?|docs?|dev|"
                    r"ufo|glyphs|vfb|build|tools|unhinted|variable_ttf_old)(/|$)", re.I)
SORTIE = Path(__file__).resolve().parent.parent / "macos" / "fonderies.json"


def gh(chemin, pages=False):
    r = subprocess.run(["gh", "api"] + (["--paginate", "--slurp"] if pages else []) + [chemin], capture_output=True, text=True)
    if r.returncode:
        return None
    d = json.loads(r.stdout)
    return [x for page in d for x in page] if pages else d


def brut(depot, sha, chemin):
    url = f"https://raw.githubusercontent.com/{depot}/{sha}/{urllib.parse.quote(chemin)}"
    with urllib.request.urlopen(url, timeout=30) as f:
        return url, f.read()


def nom_famille(data):
    f = TTFont(io.BytesIO(data), fontNumber=0, lazy=True)
    n = f["name"]
    fam = n.getDebugName(16) or n.getDebugName(1)
    style = n.getDebugName(17) or n.getDebugName(2) or "Regular"
    return fam, style


def releve(proprio, fonderie):
    depots = gh(f"users/{proprio}/repos?per_page=100", pages=True) or []
    familles = []
    for d in depots:
        if d.get("fork"):
            continue
        depot = d["full_name"]
        branche = d["default_branch"]
        ref = gh(f"repos/{depot}/commits/{branche}")
        if not ref:
            continue
        sha = ref["sha"]
        arbre = gh(f"repos/{depot}/git/trees/{sha}?recursive=1")
        if not arbre:
            continue
        chemins = [e["path"] for e in arbre["tree"] if e["type"] == "blob"]
        licences = [c for c in chemins if re.search(r"(^|/)(OFL|LICEN[CS]E|COPYING|Open Font License)[^/]*$", c, re.I) and c.count("/") <= 1]
        ofl = False
        for c in licences[:3]:
            try:
                _, t = brut(depot, sha, c)
                if b"Open Font License" in t or b"OFL" in t[:400]:
                    ofl = True; break
            except Exception:
                pass
        if not ofl:
            print(f"  – {depot} : pas de licence OFL lue, écarté", file=sys.stderr)
            continue
        polices = [c for c in chemins if c.lower().endswith((".otf", ".ttf")) and not EXCLUS.search(c)
                   and not Path(c).name.startswith("._")]
        # Un style par nom de fichier : l'OTF passe devant le TTF.
        par_nom = {}
        for c in sorted(polices, key=lambda c: (not c.lower().endswith(".otf"), c)):
            par_nom.setdefault(Path(c).stem.lower(), c)
        polices = sorted(par_nom.values())
        if not polices or len(polices) > 60:
            print(f"  – {depot} : {len(polices)} fichiers, écarté", file=sys.stderr)
            continue
        groupes = {}
        for c in polices:
            try:
                url, data = brut(depot, sha, c)
                fam, style = nom_famille(data)
                fam = fam or d["name"].replace("-", " ").replace("_", " ")
            except Exception as e:
                print(f"  – {depot}/{c} : {e}", file=sys.stderr)
                continue
            g = groupes.setdefault(fam, {"nom": fam, "fonderie": fonderie, "licence": "OFL-1.1",
                                          "page": d["html_url"], "commit": sha, "fichiers": []})
            g["fichiers"].append({"style": style, "url": url})
        for g in groupes.values():
            print(f"  + {g['nom']} ({len(g['fichiers'])})", file=sys.stderr)
            familles.append(g)
    return familles


if __name__ == "__main__":
    import urllib.parse  # noqa: F401
    tout = []
    for proprio, fonderie in FONDERIES.items():
        print(fonderie, file=sys.stderr)
        tout += releve(proprio, fonderie)
    tout.sort(key=lambda g: g["nom"].lower())
    SORTIE.write_text(json.dumps(tout, ensure_ascii=False, indent=1))
    print(f"{len(tout)} familles → {SORTIE}")
