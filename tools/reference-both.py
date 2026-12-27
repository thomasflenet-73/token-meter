#!/usr/bin/env python3
"""Écrit Fixtures/both/reference.json : les totaux des faux journaux de Claude
Code et de Codex lus ensemble, plus la part de chaque agent.

Rien ne vient de l'app : la partie Claude Code est Fixtures/claude/reference.json
(tools/reference.py), la partie Codex est refaite ici à partir des vraies
demandes notées par tools/make-codex-fixtures.py (`truth`), sans relire les
journaux ni les réécrire.

    python3 tools/reference-both.py
"""
import importlib.util
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "Fixtures", "both", "reference.json")

spec = importlib.util.spec_from_file_location("codex_fixtures", os.path.join(HERE, "make-codex-fixtures.py"))
codex = importlib.util.module_from_spec(spec)
spec.loader.exec_module(codex)
codex.build()  # remplit codex.truth, n'écrit rien
cx = codex.reference()

# Le coût de chaque projet de Codex, que reference.json de Codex ne garde pas.
for t in codex.truth:
    cost = codex.price(t["model"] or "unknown", t["mode"], t["usage"])
    p = cx["projects"][t["project"]]
    p.setdefault("cost", 0.0)
    p.setdefault("unknownPriceResponses", 0)
    if cost is None:
        p["unknownPriceResponses"] += 1
    else:
        p["cost"] += cost
for p in cx["projects"].values():
    p["cost"] = round(p["cost"], 6)

cl = json.load(open(os.path.join(ROOT, "Fixtures", "claude", "reference.json")))


def merge(a, b):
    out = {}
    for key in sorted(set(a) | set(b)):
        x, y = a.get(key, {}), b.get(key, {})
        out[key] = {
            "responses": x.get("responses", 0) + y.get("responses", 0),
            "tokens": x.get("tokens", 0) + y.get("tokens", 0),
            "cost": round(x.get("cost", 0.0) + y.get("cost", 0.0), 6),
            "unknownPriceResponses": x.get("unknownPriceResponses", 0) + y.get("unknownPriceResponses", 0),
        }
    return out


def part(ref, sessions):
    active = sorted(d for d, v in ref["days"].items() if v["responses"] > 0)
    return {
        "responses": ref["responses"],
        "tokens": ref["tokens"]["total"],
        "knownCost": ref["knownCost"],
        "unknownPriceResponses": ref["unknownPriceResponses"],
        "sessions": sessions,
        "activeDays": len(active),
        "lastDay": active[-1] if active else None,
        "days": ref["days"],
        "projects": ref["projects"],
        "models": ref["models"],
    }


days = merge(cl["days"], cx["days"])
active = sorted(d for d, v in days.items() if v["responses"] > 0)
both = {
    "responses": cl["responses"] + cx["responses"],
    "unknownPriceResponses": cl["unknownPriceResponses"] + cx["unknownPriceResponses"],
    "tokens": {"total": cl["tokens"]["total"] + cx["tokens"]["total"]},
    "knownCost": round(cl["knownCost"] + cx["knownCost"], 6),
    "days": days,
    "projects": merge(cl["projects"], cx["projects"]),
    "models": merge(cl["models"], cx["models"]),
    "activeDays": len(active),
    "firstDay": active[0],
    "lastDay": active[-1],
    # Projets et jours travaillés par les deux agents : là où la somme des parts doit tomber juste.
    "sharedProjects": sorted(set(cl["projects"]) & set(cx["projects"])),
    "sharedDays": sorted(d for d in set(cl["days"]) & set(cx["days"])
                         if cl["days"][d]["responses"] > 0 and cx["days"][d]["responses"] > 0),
    "agents": {
        # Les sessions de Codex comptent celle qui n'a aucun relevé (incomplète).
        "claude-code": part(cl, cl["sessions"]),
        "codex": dict(part(cx, cx["sessions"]), incompleteSessions=len(cx["incompleteSessions"])),
    },
}

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(both, f, indent=1, sort_keys=True, ensure_ascii=False)
    f.write("\n")
print("%d réponses (%d Claude Code, %d Codex), %d projets en commun, %d jours en commun"
      % (both["responses"], cl["responses"], cx["responses"], len(both["sharedProjects"]), len(both["sharedDays"])))
