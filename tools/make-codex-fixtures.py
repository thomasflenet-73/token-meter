#!/usr/bin/env python3
"""Génère Fixtures/codex/ : de faux journaux de Codex, un cas par piège, et
leurs totaux (reference.json) calculés ici, sans le code de l'app.

Le format est celui des vrais journaux (« rollouts ») de Codex : une ligne JSON
par élément, `session_meta`, `turn_context`, `event_msg` (dont `token_count`),
`response_item`, `token_usage_record`, `compacted`. Les cas s'inspirent des
fichiers d'essai de ccusage (licence MIT, dossier rust/adapters/codex, version
20.1.4) et de ce que dit le code de Codex (rust-v0.180.0).

Les totaux de référence ne lisent pas les journaux : chaque vraie demande est
notée au moment où elle est écrite (`truth`), une seule fois, quels que soient
les pièges qui la recopient. Les prix viennent de tools/prices/official.json.

Tout est fixe : relancer le script redonne les mêmes octets (le fichier
compressé dépend de la version de l'outil zstd, notée dans le README).
"""
import json
import os
import shutil
import subprocess
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "Fixtures", "codex")
HOME = os.path.join(OUT, "home")
PARIS = ZoneInfo("Europe/Paris")
OFFICIAL = json.load(open(os.path.join(HERE, "prices", "official.json")))["models"]

AGENDA = "/Users/demo/Documents/Claude_Code/Agenda"          # aussi un projet de Fixtures/claude
NEWSLETTER = "/Users/demo/Documents/Claude_Code/Newsletter"  # aussi un projet de Fixtures/claude
API = "/Users/demo/Projets/api"
TEXT = "Texte neutre inventé."

truth = []          # les vraies demandes, une fois chacune
sessions = {}       # id -> projet (None : pas de cwd)
incomplete = set()  # sessions sans aucun relevé de tokens
unrecognized = 0    # lignes avec des tokens que le lecteur ne peut pas lire


def iso(dt):
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def sid(n):
    return "c0de%04x-0000-4000-8000-%012x" % (n, n)


def usage(inp, cached=0, write=0, out=0, reasoning=0):
    return {"input_tokens": inp, "cached_input_tokens": cached, "cache_write_input_tokens": write,
            "output_tokens": out, "reasoning_output_tokens": reasoning, "total_tokens": inp + out}


def add(a, b):
    return {k: a.get(k, 0) + b.get(k, 0) for k in sorted(set(a) | set(b))}


class Rollout:
    """Un journal en cours d'écriture."""

    def __init__(self, n, start, cwd, model=None, forked_from=None, spawned_by=None, provider="openai"):
        self.id = sid(n)
        self.start = start
        self.cwd = cwd
        self.lines = []
        self.total = None
        self.model = model
        self.mode = None
        self.project = cwd
        source = "cli" if spawned_by is None else {"subagent": {"thread_spawn": {"parent_thread_id": spawned_by, "depth": 1}}}
        meta = {"id": self.id, "timestamp": iso(start), "cwd": cwd, "originator": "codex_cli_rs",
                "cli_version": "0.180.0", "source": source, "model_provider": provider}
        if forked_from:
            meta["forked_from_id"] = forked_from
        self.line(start, "session_meta", meta)
        sessions[self.id] = cwd

    def line(self, at, type_, payload, stamp=True):
        entry = {"timestamp": iso(at), "type": type_, "payload": payload} if stamp else {"type": type_, "payload": payload}
        self.lines.append(json.dumps(entry, ensure_ascii=False, separators=(",", ":")))

    def raw(self, text):
        self.lines.append(text)

    def turn(self, at, model=None):
        if model:
            self.model = model
        self.line(at, "turn_context", {"cwd": self.cwd, "model": self.model, "approval_policy": "on-request"})
        self.line(at, "event_msg", {"type": "user_message", "message": TEXT})

    def answer(self, at):
        self.line(at, "response_item", {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": TEXT}]})

    def settings(self, at, tier="__absent__"):
        thread = {} if tier == "__absent__" else {"service_tier": tier}
        self.line(at, "event_msg", {"type": "thread_settings_applied", "thread_id": self.id, "thread_settings": thread})

    def request(self, at, u, repeat=0, truth_mode="__current__", count=True):
        """Une vraie demande : un relevé de tokens (et `repeat` copies à l'identique)."""
        self.total = add(self.total or {}, u)
        info = {"total_token_usage": dict(sorted(self.total.items())), "last_token_usage": u, "model_context_window": 272000}
        for i in range(1 + repeat):
            self.line(at + timedelta(milliseconds=150 * i), "event_msg", {"type": "token_count", "info": info, "rate_limits": None})
        if count:
            truth.append({"session": self.id, "at": at, "model": self.model, "usage": u, "project": self.project,
                          "mode": self.mode if truth_mode == "__current__" else truth_mode})

    def rate_limits_only(self, at):
        self.line(at, "event_msg", {"type": "token_count", "info": None, "rate_limits": {"primary": {"used_percent": 12.0}}})

    def path(self, folder, compressed=False, flat=False):
        name = "rollout-%s-%s.jsonl" % (self.start.astimezone(timezone.utc).strftime("%Y-%m-%dT%H-%M-%S"), self.id)
        sub = "" if flat else self.start.astimezone(timezone.utc).strftime("%Y/%m/%d")
        return os.path.join(HOME, folder, sub, name + (".zst" if compressed else ""))

    def text(self):
        return "\n".join(self.lines) + "\n"


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def write_zst(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = subprocess.run(["zstd", "-q", "-19", "-c", "--no-check"], input=text.encode("utf-8"),
                          capture_output=True, check=True).stdout
    with open(path, "wb") as f:
        f.write(data)


def build():
    global unrecognized
    luna = "gpt-5.6-luna"
    base = datetime(2026, 11, 2, 8, 0, tzinfo=timezone.utc)
    files = []  # (path, text, compressed)

    # 1. Session simple, projet Agenda (aussi travaillé par Claude Code) : relevés répétés à l'identique.
    r = Rollout(1, base, AGENDA, luna)
    for i in range(5):
        at = base + timedelta(minutes=10 + 7 * i)
        r.turn(at - timedelta(seconds=20))
        r.answer(at - timedelta(seconds=1))
        r.request(at, usage(12000 + 1500 * i, 8000 + 1000 * i, 0, 600 + 40 * i, 200 + 10 * i), repeat=1 if i % 2 == 0 else 0)
    r.rate_limits_only(base + timedelta(minutes=50))
    s1 = r
    files.append((r.path("sessions"), r.text(), False))
    # … et la même session dans archived_sessions : comptée une fois.
    files.append((r.path("archived_sessions", flat=True), r.text(), False))

    # 2. Cache lu et écrit, réflexion ; copie compressée dans archived_sessions.
    t = base + timedelta(days=1, hours=2)
    r = Rollout(2, t, NEWSLETTER, luna)
    r.turn(t + timedelta(seconds=5))
    r.request(t + timedelta(seconds=30), usage(20000, 0, 15000, 900, 400))
    r.turn(t + timedelta(minutes=3))
    r.request(t + timedelta(minutes=3, seconds=40), usage(26000, 15000, 9000, 1200, 700))
    r.request(t + timedelta(minutes=4), usage(30000, 24000, 4000, 300, 0))
    files.append((r.path("sessions"), r.text(), False))
    files.append((r.path("archived_sessions", compressed=True, flat=True), r.text(), True))

    # 3. Une session mère, puis une copie (fork) qui rejoue son historique sous la date de la copie.
    t = base + timedelta(days=8)
    parent = Rollout(3, t, API, luna)
    for i in range(4):
        at = t + timedelta(minutes=5 * i + 1)
        parent.turn(at - timedelta(seconds=10))
        parent.request(at, usage(40000 + 5000 * i, 30000 + 4000 * i, 0, 1500, 600))
    files.append((parent.path("sessions"), parent.text(), False))
    fork_at = t + timedelta(days=2, hours=3)
    child = Rollout(4, fork_at, API, luna, forked_from=parent.id)
    # L'historique de la mère, recopié avec la date de la copie : rien de neuf.
    for line in parent.lines:
        entry = json.loads(line)
        if "timestamp" in entry:
            entry["timestamp"] = iso(fork_at)
        child.raw(json.dumps(entry, ensure_ascii=False, separators=(",", ":")))
    child.total = dict(parent.total)
    for i in range(3):
        at = fork_at + timedelta(minutes=2 + 3 * i)
        child.turn(at - timedelta(seconds=15))
        child.request(at, usage(60000 + 2000 * i, 55000, 0, 800 + 100 * i, 300))
    files.append((child.path("sessions"), child.text(), False))

    # 4. Un sous-agent lancé par la mère : ses propres demandes comptent.
    t = base + timedelta(days=8, minutes=12)
    sub = Rollout(5, t, API, luna, spawned_by=parent.id)
    sub.turn(t + timedelta(seconds=2))
    sub.request(t + timedelta(seconds=40), usage(9000, 2000, 0, 450, 120))
    sub.request(t + timedelta(minutes=1, seconds=30), usage(11000, 8500, 0, 300, 80))
    files.append((sub.path("sessions"), sub.text(), False))

    # 5. Un vieux journal, seulement compressé, dans archived_sessions.
    t = datetime(2026, 10, 14, 15, 30, tzinfo=timezone.utc)
    r = Rollout(6, t, NEWSLETTER, luna)
    r.turn(t + timedelta(seconds=3))
    for i in range(3):
        r.request(t + timedelta(minutes=1 + i), usage(15000 + 1000 * i, 9000, 0, 500, 150), repeat=1)
    files.append((r.path("archived_sessions", compressed=True, flat=True), r.text(), True))

    # 6. Un journal et sa copie compressée dans le même dossier : seule la copie claire est lue.
    t = base + timedelta(days=12, hours=5)
    r = Rollout(7, t, AGENDA, luna)
    r.turn(t)
    r.request(t + timedelta(seconds=50), usage(18000, 12000, 0, 700, 250))
    files.append((r.path("sessions"), r.text(), False))
    files.append((r.path("sessions", compressed=True), r.text(), True))

    # 7. Un très vieux journal sans modèle (pas de turn_context) : « Modèle inconnu ».
    t = datetime(2025, 9, 10, 9, 0, tzinfo=timezone.utc)
    r = Rollout(8, t, API, None)
    r.line(t + timedelta(seconds=4), "event_msg", {"type": "user_message", "message": TEXT})
    r.request(t + timedelta(seconds=30), usage(7000, 0, 0, 350, 100))
    r.request(t + timedelta(minutes=2), usage(8200, 6500, 0, 420, 90))
    files.append((r.path("sessions"), r.text(), False))

    # 8. Une session sans aucun relevé de tokens (comme celles de codex exec) : incomplète.
    t = base + timedelta(days=15, hours=1)
    r = Rollout(9, t, AGENDA, "gpt-5.1-codex-mini")
    r.turn(t + timedelta(seconds=1))
    r.answer(t + timedelta(seconds=20))
    incomplete.add(r.id)
    files.append((r.path("sessions"), r.text(), False))

    # 9. Les modes : priority (rapide), flex (économique), default, un mode inconnu, puis un réglage sans mode.
    t = base + timedelta(days=16, hours=2)
    r = Rollout(10, t, NEWSLETTER, luna)
    r.turn(t)
    r.settings(t + timedelta(seconds=1), "priority")
    r.mode = "fast"
    r.request(t + timedelta(seconds=30), usage(10000, 6000, 0, 500, 100))
    r.request(t + timedelta(minutes=1), usage(11000, 9000, 0, 400, 50))
    r.settings(t + timedelta(minutes=2), "flex")
    r.mode = "flex"
    r.request(t + timedelta(minutes=2, seconds=30), usage(12000, 10000, 0, 600, 0))
    r.settings(t + timedelta(minutes=3), "default")
    r.mode = None
    r.request(t + timedelta(minutes=3, seconds=30), usage(13000, 11000, 0, 300, 0))
    r.settings(t + timedelta(minutes=4), "turbo")
    r.mode = "turbo"
    r.request(t + timedelta(minutes=4, seconds=30), usage(14000, 12000, 0, 250, 0))
    r.settings(t + timedelta(minutes=5))          # pas de service_tier : le mode reste
    r.request(t + timedelta(minutes=5, seconds=30), usage(15000, 13000, 0, 200, 0))
    files.append((r.path("sessions"), r.text(), False))

    # 10. Compactage : à distance (compté à part), et en local (déjà dans un relevé).
    t = base + timedelta(days=17, hours=3)
    r = Rollout(11, t, API, luna)
    r.turn(t)
    r.request(t + timedelta(seconds=20), usage(50000, 40000, 0, 1000, 300))
    remote = usage(90000, 0, 0, 3000, 0)
    r.line(t + timedelta(minutes=1), "token_usage_record", {
        "thread_id": r.id, "turn_id": "turn-2", "session_id": r.id, "root_turn_id": "turn-2",
        "response_id": "resp-remote-1", "model": luna, "usage": remote, "turn_token_usage": remote,
        "thread_token_usage": add(r.total, remote)})
    r.line(t + timedelta(minutes=1, seconds=1), "compacted", {"message": "", "compaction_response_id": "resp-remote-1"})
    truth.append({"session": r.id, "at": t + timedelta(minutes=1), "model": luna, "usage": remote, "project": API, "mode": None})
    local = usage(70000, 20000, 0, 2500, 0)
    r.line(t + timedelta(minutes=2), "token_usage_record", {
        "thread_id": r.id, "turn_id": "turn-3", "session_id": r.id, "root_turn_id": "turn-3",
        "response_id": "resp-local-1", "model": luna, "usage": local, "turn_token_usage": local,
        "thread_token_usage": add(r.total, local)})
    r.request(t + timedelta(minutes=2, seconds=1), local)
    r.line(t + timedelta(minutes=2, seconds=2), "compacted", {"message": "", "compaction_response_id": "resp-local-1"})
    r.request(t + timedelta(minutes=4), usage(20000, 15000, 0, 600, 100))
    files.append((r.path("sessions"), r.text(), False))

    # 11. Lignes difficiles : JSON cassé, relevé sans date, relevé illisible, relevé sans « last ».
    t = base + timedelta(days=18, hours=4)
    r = Rollout(12, t, API, luna)
    r.turn(t)
    r.request(t + timedelta(seconds=10), usage(8000, 5000, 0, 300, 50))
    r.raw('{"timestamp":"%s","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":' % iso(t + timedelta(seconds=20)))
    unrecognized += 1
    # Un relevé sans date : il ne compte pas, mais le total cumulé avance (comme ccusage).
    lost = usage(500, 0, 0, 20, 0)
    r.total = add(r.total, lost)
    r.raw(json.dumps({"type": "event_msg", "payload": {"type": "token_count", "info": {
        "total_token_usage": dict(sorted(r.total.items())), "last_token_usage": lost}}}, separators=(",", ":")))
    unrecognized += 1
    r.raw(json.dumps({"timestamp": iso(t + timedelta(seconds=40)), "type": "event_msg", "payload": {"type": "token_count", "info": {
        "total_token_usage": {"input_tokens": "beaucoup"}, "last_token_usage": {"input_tokens": "beaucoup"}}}}, separators=(",", ":")))
    unrecognized += 1
    # Un relevé qui n'a que le total cumulé : la demande est la différence.
    only_total = usage(9000, 7000, 0, 350, 60)
    r.total = add(r.total, only_total)
    r.line(t + timedelta(minutes=1), "event_msg", {"type": "token_count", "info": {"total_token_usage": dict(sorted(r.total.items()))}})
    truth.append({"session": r.id, "at": t + timedelta(minutes=1), "model": luna, "usage": only_total, "project": API, "mode": None})
    files.append((r.path("sessions"), r.text(), False))

    # 12. Un long prompt (plus de 272 000 tokens, cache compris) : toute la demande au tarif haut.
    t = base + timedelta(days=19, hours=6)
    r = Rollout(13, t, NEWSLETTER, luna)
    r.turn(t)
    r.request(t + timedelta(minutes=1), usage(300000, 250000, 10000, 4000, 1000))
    files.append((r.path("sessions"), r.text(), False))

    # 13. Le modèle des sessions de Codex du Mac de départ, et un alias sans prix.
    t = base + timedelta(days=20, hours=1)
    r = Rollout(14, t, AGENDA, "gpt-5.1-codex-mini")
    r.turn(t)
    r.request(t + timedelta(seconds=40), usage(16000, 0, 0, 900, 300))
    r.request(t + timedelta(minutes=2), usage(19000, 15000, 0, 700, 200))
    r.turn(t + timedelta(minutes=5), "codex-auto-review")
    r.request(t + timedelta(minutes=5, seconds=30), usage(6000, 0, 0, 200, 50))
    files.append((r.path("sessions"), r.text(), False))

    # 14. Près de minuit à Paris : 22:59:59.500Z le 25 novembre et 23:00Z (le 26 à Paris).
    t = datetime(2026, 11, 25, 22, 50, tzinfo=timezone.utc)
    r = Rollout(15, t, API, luna)
    r.turn(t)
    r.request(datetime(2026, 11, 25, 22, 59, 59, 500000, tzinfo=timezone.utc), usage(5000, 3000, 0, 200, 0))
    r.request(datetime(2026, 11, 25, 23, 0, 0, tzinfo=timezone.utc), usage(6000, 4000, 0, 250, 0))
    files.append((r.path("sessions"), r.text(), False))
    return files, s1


# ---- Prix (dollars par million), comme les règles de l'app (docs/REGLES.md) ----

def price(model, mode, u):
    """Coût d'une demande, ou None (prix inconnu)."""
    m = OFFICIAL.get(model)
    if not m:
        return None
    inp, cached, write, out = u["input_tokens"], u["cached_input_tokens"], u["cache_write_input_tokens"], u["output_tokens"]
    prompt = inp  # l'entrée de Codex comprend déjà le cache
    p = m["price"]
    long = m.get("threshold") and prompt > m["threshold"]
    if long:
        p = m["long"]
    factor = 1.0
    if mode:
        modes = (m.get("modes") or {}).get(mode)
        if not modes:
            return None
        rule = modes[0]
        if long and not rule.get("long"):
            return None
        factor = rule["factor"]
    rate_in = p["input"]
    rate_read = p.get("cacheRead") if p.get("cacheRead") is not None else rate_in
    rate_write = p.get("cacheWrite5m") if p.get("cacheWrite5m") is not None else rate_in
    plain = inp - cached - write
    return factor * (plain * rate_in + cached * rate_read + write * rate_write + out * p["output"]) / 1e6


def reference():
    days, projects = {}, {}
    tot = {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "reasoning": 0, "total": 0}
    known, unknown = 0.0, 0
    models = {}
    for t in truth:
        u = t["usage"]
        plain = u["input_tokens"] - u["cached_input_tokens"] - u["cache_write_input_tokens"]
        tokens = u["input_tokens"] + u["output_tokens"]
        model = t["model"] or "unknown"
        cost = price(model, t["mode"], u)
        day = t["at"].astimezone(PARIS).strftime("%Y-%m-%d")
        d = days.setdefault(day, {"cost": 0.0, "responses": 0, "tokens": 0, "unknownPriceResponses": 0})
        d["responses"] += 1
        d["tokens"] += tokens
        mm = models.setdefault(model, {"responses": 0, "tokens": 0, "cost": 0.0, "unknownPriceResponses": 0})
        mm["responses"] += 1
        mm["tokens"] += tokens
        if cost is None:
            d["unknownPriceResponses"] += 1
            mm["unknownPriceResponses"] += 1
            unknown += 1
        else:
            d["cost"] += cost
            mm["cost"] += cost
            known += cost
        pr = projects.setdefault(t["project"], {"responses": 0, "tokens": 0})
        pr["responses"] += 1
        pr["tokens"] += tokens
        tot["input"] += plain
        tot["cacheRead"] += u["cached_input_tokens"]
        tot["cacheWrite"] += u["cache_write_input_tokens"]
        tot["output"] += u["output_tokens"]
        tot["reasoning"] += u["reasoning_output_tokens"]
        tot["total"] += tokens
    for d in list(days.values()) + list(models.values()):
        d["cost"] = round(d["cost"], 6)
    return {
        "responses": len(truth),
        "tokens": tot,
        "knownCost": round(known, 6),
        "unknownPriceResponses": unknown,
        "days": dict(sorted(days.items())),
        "models": dict(sorted(models.items())),
        "projects": dict(sorted(projects.items())),
        "sessions": len(sessions),
        "incompleteSessions": sorted(incomplete),
        "sessionProjects": dict(sorted(sessions.items())),
        "unrecognizedLines": unrecognized,
    }


def main():
    if os.path.exists(HOME):
        shutil.rmtree(HOME)
    files, _ = build()
    for path, text, compressed in files:
        (write_zst if compressed else write)(path, text)
    with open(os.path.join(OUT, "reference.json"), "w", encoding="utf-8") as f:
        json.dump(reference(), f, indent=1, sort_keys=True, ensure_ascii=False)
        f.write("\n")
    print("%d journaux, %d demandes" % (len(files), len(truth)))


if __name__ == "__main__":
    main()
