#!/usr/bin/env python3
"""Génère Fixtures/test-agent/ : les faux journaux de l'agent d'essai, et leurs
totaux (reference.json) calculés ici, sans le code de l'app.

L'agent d'essai n'existe pas : il sert à prouver que deux lecteurs remplissent
la même base sans mélanger leurs réponses (ticket 02). Son format est inventé,
différent de celui de Claude Code, avec les pièges des vrais agents :
- l'entrée comprend le cache (le lecteur le retire) ;
- la réflexion est à part (montrée, jamais ajoutée : elle est dans la sortie) ;
- l'agent annonce son propre coût ;
- un mode de service (« flex ») dont le prix n'est pas connu ;
- une session qui porte le même identifiant qu'une session de Claude Code ;
- des réponses dans le même projet qu'une session de Claude Code ;
- une réponse écrite deux fois (comptée une fois) ;
- deux lignes avec des tokens qu'il ne comprend pas (comptées à part).
Tout est fixe : relancer le script redonne les mêmes octets.
"""
import json
import os
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "Fixtures", "test-agent")
SESSIONS = os.path.join(OUT, "sessions")
PARIS = ZoneInfo("Europe/Paris")
# Prix connus de l'app (dollars par million) : seul claude-sonnet-5-5 sert ici.
PRICES = {"claude-sonnet-5-5": {"input": 2.0, "read": 0.10, "output": 10.0}}

AGENDA = "/Users/demo/Documents/Claude_Code/Agenda"
NEWSLETTER = "/Users/demo/Documents/Claude_Code/Newsletter"
# Même identifiant qu'une session de Claude Code dans Fixtures/claude (cas 5eed0003).
SHARED_ID = "5eed0003-0000-4000-8000-000000000001"


def iso(dt):
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def turn(i, at, model, provider, cwd, inp, cached, out, reasoning, cost, mode=None):
    line = {"kind": "turn", "id": "t%03d" % i, "at": iso(at), "model": model, "provider": provider, "cwd": cwd,
            "tokens": {"input": inp, "cached": cached, "output": out, "reasoning": reasoning}, "cost": cost}
    if mode:
        line["mode"] = mode
    return line


def build():
    base = datetime(2026, 11, 20, 9, 0, tzinfo=timezone.utc)
    files = {}
    # Session 1 : projet Agenda, même identifiant qu'une session de Claude Code.
    s1 = []
    for i in range(1, 7):
        at = base + timedelta(hours=i * 5)
        s1.append(turn(i, at, "claude-sonnet-5-5", "anthropic", AGENDA, 1500 + 100 * i, 400 + 10 * i,
                       300 + 7 * i, 40 + i, round(0.004 + 0.001 * i, 6)))
    s1.insert(3, {"kind": "note", "at": iso(base + timedelta(hours=16)), "text": "Texte neutre inventé."})
    # t004 écrite une seconde fois, à l'identique : une seule réponse.
    s1.append(dict(s1[4]))
    # Une ligne avec des tokens d'une forme inconnue, et une ligne cassée.
    s1.append({"kind": "turn", "id": "t099", "at": iso(base + timedelta(days=2)), "model": "claude-sonnet-5-5",
               "tokens": "beaucoup"})
    files[SHARED_ID + ".jsonl"] = [json.dumps(x, ensure_ascii=False, separators=(",", ":")) for x in s1] + [
        '{"kind":"turn","id":"t100","tokens":{"input":12']
    # Session 2 : projet Newsletter, un modèle sans prix et un mode sans prix.
    s2 = []
    for i in range(1, 5):
        at = base + timedelta(days=3, hours=i * 3)
        model = "demo-model-1" if i % 2 else "claude-sonnet-5-5"
        s2.append(turn(100 + i, at, model, "demo" if i % 2 else "anthropic", NEWSLETTER, 900 * i, 100 * i,
                       150 * i, 0, None if i == 1 else round(0.002 * i, 6), mode="flex" if i == 4 else None))
    # Une réponse près de minuit à Paris : 22:59:59.500Z le 2026-11-24 reste le 24, 23:00Z passe au 25.
    s2.append(turn(110, datetime(2026, 11, 24, 22, 59, 59, 500000, tzinfo=timezone.utc), "claude-sonnet-5-5",
                   "anthropic", NEWSLETTER, 1000, 0, 100, 10, 0.003))
    s2.append(turn(111, datetime(2026, 11, 24, 23, 0, 0, tzinfo=timezone.utc), "claude-sonnet-5-5",
                   "anthropic", NEWSLETTER, 1000, 0, 100, 10, 0.003))
    files["demo-session-2.jsonl"] = [json.dumps(x, ensure_ascii=False, separators=(",", ":")) for x in s2]
    return files


def reference(files):
    seen = {}
    unrecognized = 0
    duplicates = 0
    for name, lines in files.items():
        session = name[:-6]
        for raw in lines:
            try:
                x = json.loads(raw)
            except ValueError:
                unrecognized += 1 if '"tokens"' in raw else 0
                continue
            if x.get("kind") != "turn":
                continue
            if not isinstance(x.get("tokens"), dict):
                unrecognized += 1
                continue
            key = "test-agent:%s:%s" % (session, x["id"])
            if key in seen:
                duplicates += 1
                continue
            seen[key] = (session, x)
    days, projects = {}, {}
    tot = {"input": 0, "output": 0, "cacheRead": 0, "reasoning": 0, "total": 0}
    known_cost = 0.0
    unknown = 0
    reported = 0.0
    sessions = {}
    for key, (session, x) in seen.items():
        t = x["tokens"]
        inp = t["input"] - t.get("cached", 0)
        read = t.get("cached", 0)
        out = t["output"]
        total = inp + read + out
        for k, v in (("input", inp), ("output", out), ("cacheRead", read), ("reasoning", t.get("reasoning", 0)),
                     ("total", total)):
            tot[k] += v
        price = PRICES.get(x["model"]) if not x.get("mode") else None
        cost = None if price is None else (inp * price["input"] + read * price["read"] + out * price["output"]) / 1e6
        at = datetime.strptime(x["at"], "%Y-%m-%dT%H:%M:%S.%fZ").replace(tzinfo=timezone.utc)
        day = at.astimezone(PARIS).strftime("%Y-%m-%d")
        d = days.setdefault(day, {"responses": 0, "tokens": 0, "cost": 0.0, "unknownPriceResponses": 0})
        p = projects.setdefault(x["cwd"], {"responses": 0, "tokens": 0})
        sessions.setdefault(session, x["cwd"])
        d["responses"] += 1
        d["tokens"] += total
        p["responses"] += 1
        p["tokens"] += total
        if cost is None:
            unknown += 1
            d["unknownPriceResponses"] += 1
        else:
            known_cost += cost
            d["cost"] += cost
        if x.get("cost") is not None:
            reported += x["cost"]
    for d in days.values():
        d["cost"] = round(d["cost"], 9)
    return {
        "responses": len(seen), "sessions": len(sessions), "journals": len(files),
        "tokens": tot, "knownCost": round(known_cost, 9), "unknownPriceResponses": unknown,
        "reportedCost": round(reported, 9), "unrecognizedLines": unrecognized, "duplicateLines": duplicates,
        "days": dict(sorted(days.items())), "projects": dict(sorted(projects.items())),
        "sessionProjects": dict(sorted(sessions.items())),
    }


def main():
    files = build()
    os.makedirs(SESSIONS, exist_ok=True)
    for old in os.listdir(SESSIONS):
        os.remove(os.path.join(SESSIONS, old))
    for name, lines in files.items():
        with open(os.path.join(SESSIONS, name), "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
    with open(os.path.join(OUT, "reference.json"), "w", encoding="utf-8") as f:
        json.dump(reference(files), f, indent=2, ensure_ascii=False, sort_keys=True)
        f.write("\n")


if __name__ == "__main__":
    main()
