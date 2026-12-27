#!/usr/bin/env python3
"""Recalcule les totaux de Fixtures/claude/projects/ et écrit Fixtures/claude/reference.json.

Implémentation indépendante des règles du contrat (docs/REGLES.md), sans
code Swift. Python 3.9, bibliothèque standard seulement.

    python3 tools/reference.py [dossier des journaux] [fichier de sortie]
"""
import datetime as dt
import json
import math
import os
import re
import sys
from zoneinfo import ZoneInfo

PARIS = ZoneInfo("Europe/Paris")
HERE = os.path.dirname(os.path.abspath(__file__))
FIX = os.path.join(os.path.dirname(HERE), "Fixtures", "claude")

# $ par million de tokens : entrée, écriture 5 min, écriture 1 h, lecture cache, sortie
PRICES = {
    "claude-opus-5-6": (4, 5, 8, 0.20, 20),
    "claude-opus-5-5": (4, 5, 8, 0.20, 20),
    "claude-opus-5": (5, 6.25, 10, 0.50, 25),
    "claude-opus-4-8": (5, 6.25, 10, 0.50, 25),
    "claude-fable-5-2": (8, 10, 16, 0.20, 40),
    "claude-fable-5-1": (10, 12.5, 20, 0.25, 50),
    "claude-fable-5": (10, 12.5, 20, 1, 50),
    "claude-sonnet-5-6": (2, 2.5, 4, 0.10, 10),
    "claude-sonnet-5-5": (2, 2.5, 4, 0.10, 10),
    "claude-sonnet-5": (2, 2.5, 4, 0.20, 10),
    "claude-haiku-5-5": (0.10, 0.125, 0.20, 0.01, 0.50),
    "claude-haiku-4-5-20251001": (1, 1.25, 2, 0.10, 5),
}
HAIKU_HIGH = (0.50, 0.625, 1, 0.05, 2.50)
# Prix du mode rapide publiés par Anthropic (page des prix, relevée le 2026-12-27) : deux fois le prix
# standard. Sur un autre modèle Claude, la vitesse ne change rien.
FAST_MODELS = ("claude-opus-5-6", "claude-opus-5-5", "claude-opus-5", "claude-fable-5-2")
LONG_PROMPT = 100000
SEARCH = 0.01


def price_row(model, prompt_len):
    row = None
    name = model
    if name in PRICES:
        row = PRICES[name]
    else:
        m = re.match(r"^(.*)-\d{8}$", name)
        if m and m.group(1) in PRICES:
            name = m.group(1)
            row = PRICES[name]
    if row is None:
        return None, None
    if name == "claude-haiku-5-5" and prompt_len > LONG_PROMPT:
        row = HAIKU_HIGH
    return row, name


def cost_of(model, tok, fast, geo):
    """Dollars, ou None quand le modèle n'a pas de prix."""
    prompt = tok["input"] + tok["w5"] + tok["w1"] + tok["read"]
    row, name = price_row(model, prompt)
    if row is None:
        return None
    mult = 1.0
    if fast and name in FAST_MODELS:
        mult *= 2.0
    if geo == "us" and not model.startswith("claude-haiku-4-5"):
        mult *= 1.1
    per_token = (tok["input"] * row[0] + tok["w5"] * row[1] + tok["w1"] * row[2]
                 + tok["read"] * row[3] + tok["output"] * row[4]) / 1e6
    return per_token * mult + tok["web"] * SEARCH


def parse_ts(s):
    return dt.datetime.strptime(s, "%Y-%m-%dT%H:%M:%S.%fZ").replace(tzinfo=dt.timezone.utc)


def find_journals(root):
    """(chemin, session, est_sous_agent) pour chaque journal, dans l'ordre alphabétique."""
    found = []
    for proj in sorted(os.listdir(root)):
        pdir = os.path.join(root, proj)
        if not os.path.isdir(pdir):
            continue
        for name in sorted(os.listdir(pdir)):
            full = os.path.join(pdir, name)
            if name.endswith(".jsonl") and os.path.isfile(full):
                found.append((full, name[:-6], False))
            elif os.path.isdir(full):
                sub = os.path.join(full, "subagents")
                if os.path.isdir(sub):
                    # Sous-agents, et journaux des workflows (subagents/workflows/<workflow>/...) :
                    # tout *.jsonl sous subagents/, sous-dossiers compris.
                    for dirpath, dirnames, filenames in os.walk(sub):
                        dirnames.sort()
                        for sn in sorted(filenames):
                            if sn.endswith(".jsonl"):
                                found.append((os.path.join(dirpath, sn), name, True))
    return found


def read_lines(path, stats):
    """Lignes complètes (terminées par \\n) ; la fin sans retour à la ligne est laissée de côté."""
    with open(path, "rb") as f:
        data = f.read()
    parts = data.split(b"\n")
    tail = parts.pop()  # ce qui suit le dernier \n (vide quand le fichier se termine par \n)
    if tail:
        stats["incompleteFinalLines"] += 1
    return parts


def int0(v):
    return v if isinstance(v, int) and not isinstance(v, bool) else 0


def to_response(obj, journal, offset, session, is_sub):
    msg = obj.get("message")
    if obj.get("type") != "assistant" or not isinstance(msg, dict):
        return None
    usage = msg.get("usage")
    if not isinstance(usage, dict) or msg.get("model") == "<synthetic>":
        return None
    cc = usage.get("cache_creation")
    if not isinstance(cc, dict):
        # pas de détail 5 min / 1 h : tout cache_creation_input_tokens compte en écriture 5 min
        cc = {"ephemeral_5m_input_tokens": int0(usage.get("cache_creation_input_tokens"))}
    st = usage.get("server_tool_use") if isinstance(usage.get("server_tool_use"), dict) else {}
    tok = {"input": int0(usage.get("input_tokens")), "output": int0(usage.get("output_tokens")),
           "w5": int0(cc.get("ephemeral_5m_input_tokens")), "w1": int0(cc.get("ephemeral_1h_input_tokens")),
           "read": int0(usage.get("cache_read_input_tokens")), "web": int0(st.get("web_search_requests"))}
    mid, rid = msg.get("id"), obj.get("requestId")
    if mid and rid:
        key = "%s|%s" % (mid, rid)
    else:
        key = "line:%s#%d" % (journal, offset)
    try:
        ts = parse_ts(obj["timestamp"])
    except (KeyError, TypeError, ValueError):
        return None  # ligne sans horodatage lisible : ignorée
    return {"key": key, "ts": ts, "model": msg.get("model"), "session": session,
            "sub": is_sub, "cwd": obj.get("cwd"), "tok": tok, "fast": usage.get("speed") == "fast",
            "geo": usage.get("inference_geo"), "stop": msg.get("stop_reason")}


def prefers(cand, cur):
    if (cand["stop"] is not None) != (cur["stop"] is not None):
        return cand["stop"] is not None
    return cand["tok"]["output"] > cur["tok"]["output"]


def load(root):
    stats = {"assistantLines": 0, "syntheticLines": 0, "brokenLines": 0, "incompleteFinalLines": 0,
             "duplicateLinesMerged": 0}
    journals = find_journals(root)
    unique = {}
    sessions = {}
    first_cwd = {}
    for path, session, is_sub in journals:
        sessions.setdefault(session, True)
        offset = 0
        for raw in read_lines(path, stats):
            line_off = offset
            offset += len(raw) + 1
            if not raw.strip():
                continue
            try:
                obj = json.loads(raw.decode("utf-8"))
            except ValueError:
                stats["brokenLines"] += 1
                continue
            if not isinstance(obj, dict):
                continue
            if not is_sub and session not in first_cwd and isinstance(obj.get("cwd"), str):
                first_cwd[session] = obj["cwd"]
            if obj.get("type") == "assistant" and isinstance(obj.get("message"), dict):
                if obj["message"].get("model") == "<synthetic>":
                    stats["syntheticLines"] += 1
            r = to_response(obj, os.path.relpath(path, root), line_off, session, is_sub)
            if r is None:
                continue
            stats["assistantLines"] += 1
            cur = unique.get(r["key"])
            if cur is None:
                unique[r["key"]] = r
                continue
            stats["duplicateLinesMerged"] += 1
            oldest = min(cur["ts"], r["ts"])
            if prefers(r, cur):
                keep = dict(r)
                for k in ("session", "cwd", "sub"):
                    keep[k] = cur[k]
            else:
                keep = cur
            keep["ts"] = oldest
            unique[r["key"]] = keep
    return journals, sessions, first_cwd, unique, stats


def blank():
    return {"responses": 0, "tokens": 0, "cost": [], "unknownPriceResponses": 0}


def add(b, tok_total, cost):
    b["responses"] += 1
    b["tokens"] += tok_total
    if cost is None:
        b["unknownPriceResponses"] += 1
    else:
        b["cost"].append(cost)


def fin(b):
    return {"responses": b["responses"], "tokens": b["tokens"], "cost": round(math.fsum(b["cost"]), 6),
            "unknownPriceResponses": b["unknownPriceResponses"]}


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(FIX, "projects")
    out_path = sys.argv[2] if len(sys.argv) > 2 else os.path.join(FIX, "reference.json")
    journals, sessions, first_cwd, unique, stats = load(root)

    cats = {"input": 0, "output": 0, "cacheWrite5m": 0, "cacheWrite1h": 0, "cacheRead": 0}
    web = 0
    allb = blank()
    days, models, projects = {}, {}, {}
    for r in unique.values():
        t = r["tok"]
        total = t["input"] + t["output"] + t["w5"] + t["w1"] + t["read"]
        cats["input"] += t["input"]
        cats["output"] += t["output"]
        cats["cacheWrite5m"] += t["w5"]
        cats["cacheWrite1h"] += t["w1"]
        cats["cacheRead"] += t["read"]
        web += t["web"]
        c = cost_of(r["model"], t, r["fast"], r["geo"])
        add(allb, total, c)
        day = r["ts"].astimezone(PARIS).date().isoformat()
        add(days.setdefault(day, blank()), total, c)
        add(models.setdefault(r["model"], blank()), total, c)
        proj = first_cwd.get(r["session"], "(inconnu)")
        add(projects.setdefault(proj, blank()), total, c)

    day_keys = sorted(days)
    d_objs = [dt.date.fromisoformat(k) for k in day_keys]
    longest = cur = 0
    prev = None
    for d in d_objs:
        cur = cur + 1 if prev is not None and (d - prev).days == 1 else 1
        longest = max(longest, cur)
        prev = d

    res = {
        "journals": len(journals),
        "sessions": len(sessions),
        "responses": allb["responses"],
        "unknownPriceResponses": allb["unknownPriceResponses"],
        "tokens": {"input": cats["input"], "output": cats["output"], "cacheWrite5m": cats["cacheWrite5m"],
                   "cacheWrite1h": cats["cacheWrite1h"], "cacheRead": cats["cacheRead"],
                   "total": sum(cats.values())},
        "webSearches": web,
        "knownCost": round(math.fsum(allb["cost"]), 6),
        "activeDays": len(days),
        "longestStreak": longest,
        "firstDay": day_keys[0], "lastDay": day_keys[-1],
        "days": {k: fin(days[k]) for k in day_keys},
        "models": {k: fin(models[k]) for k in sorted(models)},
        "projects": {k: fin(projects[k]) for k in sorted(projects)},
        "diagnostics": stats,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(res, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    print("journaux %d, sessions %d, réponses %d, prix inconnu %d, tokens %d, coût %.6f $, jours actifs %d, série %d"
          % (res["journals"], res["sessions"], res["responses"], res["unknownPriceResponses"],
             res["tokens"]["total"], res["knownCost"], res["activeDays"], res["longestStreak"]))


if __name__ == "__main__":
    main()
