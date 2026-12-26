#!/usr/bin/env python3
"""Génère Fixtures/claude/projects/ : de faux journaux Claude Code, au format des vrais.

Python 3.9 (macOS), bibliothèque standard seulement. Graine fixe : deux
exécutions donnent exactement les mêmes octets. Le contenu des messages est
inventé et neutre. Voir Fixtures/claude/README.md pour la liste des cas spéciaux.

    python3 tools/make-fixtures.py
"""
import datetime as dt
import json
import math
import re
import shutil
import uuid
from pathlib import Path
from random import Random
from zoneinfo import ZoneInfo

PARIS = ZoneInfo("Europe/Paris")
UTC = dt.timezone.utc
EPOCH = dt.datetime(1970, 1, 1, tzinfo=UTC)
ROOT = Path(__file__).resolve().parent.parent / "Fixtures" / "claude" / "projects"

rng = Random(20261201)

HOME = "/Users/demo"
PROJECTS = [
    HOME + "/Documents/Claude_Code/Agenda",
    HOME + "/Documents/Claude_Code/Newsletter",
    HOME + "/Documents/Claude_Code/Site Boulangerie",
    HOME + "/Projets/api",
    HOME + "/Documents/Clients/api",  # même nom que le précédent, autre parent
    HOME + "/Documents/Claude_Code/Carnets de route",
]
P_AGENDA, P_NEWS, P_BOUL, P_API1, P_API2, P_CARN = range(6)
# (premier jour, dernier jour, poids) : fenêtre d'activité de chaque projet.
PROJECT_WINDOWS = [
    (dt.date(2026, 9, 1), dt.date(2026, 12, 1), 3.0),
    (dt.date(2025, 12, 2), dt.date(2026, 12, 1), 1.8),
    (dt.date(2025, 12, 2), dt.date(2026, 4, 30), 1.4),
    (dt.date(2026, 2, 1), dt.date(2026, 9, 30), 1.5),
    (dt.date(2026, 6, 1), dt.date(2026, 12, 1), 1.0),
    (dt.date(2025, 12, 2), dt.date(2026, 12, 1), 1.5),
]

OPUS, FABLE, SONNET, HAIKU, NOVA = (
    "claude-opus-5-5", "claude-fable-5-2", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-nova-1")
SONNET_DATED = "claude-sonnet-5-5-20261001"
HAIKU45 = "claude-haiku-4-5-20251001"

BRANCHES = ["main", "feat/carte", "fix/dates", "dev"]
TEXTS = [
    "Voici une réponse de démonstration.", "J'ai relu le fichier et tout semble cohérent.",
    "Je propose trois étapes simples.", "Le résultat est conforme à ce qui était attendu.",
    "Je lance la vérification maintenant.", "Texte neutre inventé pour le jeu d'essai.",
]
PROMPTS = [
    "Peux-tu relire ce fichier de démonstration ?", "Ajoute une ligne d'exemple.",
    "Quel est le résultat du test ?", "Continue avec l'étape suivante.", "Merci, c'est bon.",
]


# ---------------------------------------------------------------- temps

def pms(y, m, d, h=0, mi=0, s=0, ms=0):
    """Heure de Paris -> millisecondes depuis l'epoch."""
    return round(dt.datetime(y, m, d, h, mi, s, tzinfo=PARIS).timestamp() * 1000) + ms


def utc(y, m, d, h=0, mi=0, s=0, ms=0):
    return round(dt.datetime(y, m, d, h, mi, s, tzinfo=UTC).timestamp() * 1000) + ms


def iso(ms):
    t = EPOCH + dt.timedelta(milliseconds=ms)
    return t.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (t.microsecond // 1000)


def paris_day(ms):
    return (EPOCH + dt.timedelta(milliseconds=ms)).astimezone(PARIS).date()


# ---------------------------------------------------------------- ids

ALNUM = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"


def alnum(n):
    return "".join(rng.choice(ALNUM) for _ in range(n))


def hexs(n):
    return "".join(rng.choice("0123456789abcdef") for _ in range(n))


def uid():
    return str(uuid.UUID(int=rng.getrandbits(128), version=4))


def msg_id():
    return "msg_01" + alnum(22)


def req_id():
    return "req_01" + alnum(22)


def tool_id():
    return "toolu_01" + alnum(22)


def special_id(block, n):
    return "5eed%04d-0000-4000-8000-%012d" % (block, n)


def dumps(o):
    return json.dumps(o, ensure_ascii=False, separators=(",", ":"))


def encode_dir(path):
    return re.sub(r"[^A-Za-z0-9]", "-", path)


# ---------------------------------------------------------------- réponses

class Resp:
    """Une réponse à écrire : jetons, modèle, ids, lignes."""

    def __init__(self, t, model, inp=2, out=200, w5=0, w1=0, read=50000, ws=0,
                 fast=False, geo=None, lines=None, mid="auto", rid="auto", synthetic=False,
                 no_usage=False, no_cc=False):
        self.t = t
        self.model = model
        self.tok = dict(inp=inp, out=out, w5=w5, w1=w1, read=read, ws=ws)
        self.fast = fast
        self.geo = geo
        # lines : liste de (décalage ms, stop_reason, tokens de sortie)
        self.lines = lines if lines is not None else [(0, "end_turn", out)]
        self.mid = mid
        self.rid = rid
        self.synthetic = synthetic
        self.no_usage = no_usage
        self.no_cc = no_cc  # usage sans le détail cache_creation (5 min / 1 h)
        self.out_lines = []  # lignes écrites (texte), gardées pour les copies de session reprise


class Session:
    def __init__(self, sid, proj, resps, subs=None, cwd_changes=None, tail=None, meta_tail=True,
                 copy_from=None, empty_file=False, broken=None, extra_user=None, user_only=False):
        self.sid = sid
        self.proj = proj
        self.resps = resps
        self.subs = subs or []        # liste de Sub
        self.cwd_changes = cwd_changes or []  # [(index de réponse, cwd)]
        self.tail = tail              # None | "truncate" | "nonl"
        self.meta_tail = meta_tail
        self.copy_from = copy_from    # (Session, [indices de réponses à recopier], lignes complètes ou finale seule)
        self.empty_file = empty_file
        self.broken = broken or {}    # {index de réponse: "after"} lignes cassées intercalées (voir render)
        self.user_only = user_only
        self.start_ms = resps[0].t if resps else 0
        self.entry = "claude-desktop" if rng.random() < 0.84 else "cli"
        self.branch = rng.choice(BRANCHES)
        self.version = "2.1.286"

    def cwd_at(self, i):
        cwd = PROJECTS[self.proj]
        for idx, c in self.cwd_changes:
            if i >= idx:
                cwd = c
        return cwd


class Sub:
    def __init__(self, agent_id, after, resps, prefix=True):
        self.agent_id = agent_id
        self.after = after            # index de la réponse du parent après laquelle il tourne
        self.resps = resps
        self.prefix = prefix


def version_for(ms):
    d = paris_day(ms)
    idx = (d - dt.date(2025, 12, 2)).days
    return "2.1.%d" % (200 + max(0, min(364, idx)) * 131 // 364)


# ---------------------------------------------------------------- jetons

def draw_out(median=250, sigma=1.0):
    v = int(math.exp(rng.gauss(math.log(median), sigma)))
    return max(5, min(16000, v))


class Ctx:
    """Taille de contexte qui grandit au fil d'une session (cache lu)."""

    def __init__(self, cap, start_lo=8000, start_hi=30000):
        self.cap = cap
        self.size = rng.randint(start_lo, start_hi)
        self.first = True

    def next(self, out_median):
        out = draw_out(out_median)
        if self.first:
            w = self.size
            read = 0
            self.first = False
        else:
            w = rng.randint(300, 9000)
            read = self.size
        self.size += w + out
        if self.size > self.cap:
            self.size = rng.randint(12000, 25000)
            self.first = True
        r = rng.random()
        if r < 0.75:
            w5, w1 = 0, w
        elif r < 0.9:
            w5, w1 = w, 0
        else:
            w5 = w // 3
            w1 = w - w5
        inp = rng.randint(1, 6) if rng.random() > 0.03 else rng.randint(100, 900)
        return dict(inp=inp, out=out, w5=w5, w1=w1, read=read)


def line_plan(out, stop):
    """Une réponse sur 1 à 3 lignes ; brouillon (5 jetons, pas de stop_reason) une fois sur huit."""
    r = rng.random()
    n = 1 if r < 0.5 else (2 if r < 0.8 else 3)
    if n == 1:
        return [(0, stop, out)]
    draft = rng.random() < 0.125 * 2 and True
    offs, t = [], 0
    for _ in range(n):
        offs.append(t)
        t += rng.randint(2, 2400)
    if draft:
        return [(offs[i], None, 5) for i in range(n - 1)] + [(offs[-1], stop, out)]
    return [(o, stop, out) for o in offs]


# ---------------------------------------------------------------- lignes

def usage_obj(r, out):
    t = r.tok
    u = {
        "input_tokens": t["inp"],
        "cache_creation_input_tokens": t["w5"] + t["w1"],
        "cache_read_input_tokens": t["read"],
        "output_tokens": out,
        "server_tool_use": {"web_search_requests": t["ws"], "web_fetch_requests": 0},
        "service_tier": "standard",
        "cache_creation": {"ephemeral_1h_input_tokens": t["w1"], "ephemeral_5m_input_tokens": t["w5"]},
        "inference_geo": r.geo or "not_available",
        "speed": "fast" if r.fast else "standard",
        "fallback_credit": None,
    }
    if r.no_cc:
        del u["cache_creation"]
    return u


def content_block(idx, n, stop):
    if idx < n - 1 and n > 1 and idx == 0 and rng.random() < 0.5:
        return {"type": "thinking", "thinking": "", "signature": "c2lnbmF0dXJlLWRlLWRlbW8="}
    if stop == "tool_use" and idx == n - 1:
        return {"type": "tool_use", "id": tool_id(), "name": rng.choice(["Read", "Bash", "Grep"]),
                "input": {"file_path": "/demo/exemple.txt"}}
    return {"type": "text", "text": rng.choice(TEXTS)}


class Writer:
    """Écrit les lignes d'une session (journal principal ou sous-agent)."""

    def __init__(self, sess, agent_id=None):
        self.s = sess
        self.agent = agent_id
        self.prev = None
        self.out = []

    def base(self, typ, ts, cwd, extra=None):
        u = uid()
        o = {"parentUuid": self.prev, "isSidechain": self.agent is not None, "userType": "external",
             "entrypoint": self.s.entry, "cwd": cwd, "sessionId": self.s.sid, "version": self.s.version,
             "gitBranch": self.s.branch, "type": typ}
        if self.agent:
            o["agentId"] = self.agent
        if extra:
            o.update(extra)
        o["uuid"] = u
        o["timestamp"] = iso(ts)
        self.prev = u
        return o

    def user(self, ts, cwd, tool_result):
        if tool_result:
            content = [{"type": "tool_result", "tool_use_id": tool_id(), "content": "ok"}]
        else:
            content = rng.choice(PROMPTS)
        o = self.base("user", ts, cwd, {"message": {"role": "user", "content": content}})
        self.out.append(dumps(o))

    def attachment(self, ts, cwd):
        o = self.base("attachment", ts, cwd, {"attachment": {"type": "hook_success", "hookName": "SessionStart"}})
        self.out.append(dumps(o))

    def system(self, ts, cwd):
        o = self.base("system", ts, cwd, {"subtype": "turn_duration", "durationMs": rng.randint(800, 40000),
                                          "level": "info"})
        self.out.append(dumps(o))

    def response(self, r, cwd):
        """Écrit les lignes d'une réponse, renvoie l'horodatage de la dernière."""
        mid = msg_id() if r.mid == "auto" else r.mid
        rid = req_id() if r.rid == "auto" else r.rid
        if r.synthetic:
            msg = {"id": None, "type": "message", "role": "assistant", "model": "<synthetic>",
                   "content": [{"type": "text", "text": "Aucune réponse demandée."}],
                   "stop_reason": "stop_sequence", "stop_sequence": "", "stop_details": None,
                   "usage": {"input_tokens": 0, "output_tokens": 0, "cache_creation_input_tokens": 0,
                             "cache_read_input_tokens": 0,
                             "server_tool_use": {"web_search_requests": 0, "web_fetch_requests": 0},
                             "service_tier": None, "cache_creation": {"ephemeral_1h_input_tokens": 0,
                                                                      "ephemeral_5m_input_tokens": 0}},
                   "container": None, "context_management": None}
            del msg["id"]
            o = self.base("assistant", r.t, cwd, {"message": msg})
            line = dumps(o)
            self.out.append(line)
            r.out_lines = [line]
            return r.t
        n = len(r.lines)
        r.out_lines = []
        last = r.t
        for i, (off, stop, out) in enumerate(r.lines):
            msg = {}
            if mid is not None:
                msg["id"] = mid
            msg.update({"type": "message", "role": "assistant", "model": r.model,
                        "content": [content_block(i, n, stop)], "stop_reason": stop, "stop_sequence": None,
                        "stop_details": None})
            if not r.no_usage:
                msg["usage"] = usage_obj(r, out)
            msg["container"] = None
            msg["context_management"] = None
            extra = {"message": msg}
            if rid is not None:
                extra["requestId"] = rid
            o = self.base("assistant", r.t + off, cwd, extra)
            line = dumps(o)
            self.out.append(line)
            r.out_lines.append(line)
            last = r.t + off
        return last


def meta_tail(w, sess, title_no):
    sid = sess.sid
    w.out.append(dumps({"type": "custom-title", "customTitle": "Séance de démonstration %d" % title_no,
                        "sessionId": sid}))
    w.out.append(dumps({"type": "agent-name", "agentName": "demo-%d" % title_no, "sessionId": sid}))
    w.out.append(dumps({"type": "last-prompt", "lastPrompt": "Merci, c'est bon.", "leafUuid": uid(),
                        "sessionId": sid}))


def render_resps(w, sess, resps, cwd_fn, with_tools=True):
    n = len(resps)
    for i, r in enumerate(resps):
        cwd = cwd_fn(i)
        if i > 0 and rng.random() < 0.25:
            w.attachment(max(0, r.t - 1500), cwd)
        last = w.response(r, cwd)
        if i < n - 1:
            nxt = resps[i + 1].t
            gap = min(rng.randint(300, 2500), max(1, (nxt - last) // 2))
            w.user(last + gap, cwd, True)
            if rng.random() < 0.05:
                w.system(last + gap + 1, cwd)


def render_session(sess, title_no):
    """Renvoie {chemin relatif: contenu (str)} pour une session."""
    files = {}
    pdir = encode_dir(PROJECTS[sess.proj])
    base = pdir + "/" + sess.sid
    if sess.empty_file:
        files[base + ".jsonl"] = ""
        return files
    w = Writer(sess)
    if rng.random() < 0.5:
        w.out.append(dumps({"type": "file-history-snapshot", "messageId": uid(),
                            "snapshot": {"messageId": uid(), "trackedFileBackups": {}, "timestamp": iso(sess.start_ms)},
                            "isSnapshotUpdate": False}))
    if sess.copy_from:
        src, idxs, only_last = sess.copy_from
        for k, i in enumerate(idxs):
            lines = src.resps[i].out_lines
            w.out.extend(lines[-1:] if (k in only_last) else lines)
    cwd0 = sess.cwd_at(0)
    first_t = sess.resps[0].t if sess.resps else sess.start_ms
    w.user(first_t - 4000, cwd0, False)
    render_resps(w, sess, sess.resps, sess.cwd_at)
    for i, kind in sorted(sess.broken.items()):
        pass
    if sess.user_only:
        pass
    # sous-agents
    for k, sub in enumerate(sess.subs):
        sw = Writer(sess, sub.agent_id)
        cwd = sess.cwd_at(sub.after)
        sw.user(sub.resps[0].t - 1000, cwd, False)
        render_resps(sw, sess, sub.resps, lambda i: cwd)
        files["%s/subagents/agent-%s.jsonl" % (base, sub.agent_id)] = "\n".join(sw.out) + "\n"
        files["%s/subagents/agent-%s.meta.json" % (base, sub.agent_id)] = dumps({
            "agentType": rng.choice(["general-purpose", "Explore"]),
            "description": "Tâche de démonstration %d" % (k + 1), "requestNonInteractive": False,
            "requestShape": "standard", "spawnDepth": 1, "toolUseId": tool_id()}) + "\n"
        if sub.prefix:
            files["%s/subagents/agent-%s.prefix.json" % (base, sub.agent_id)] = dumps(
                {"prefix": "Contexte de démonstration."}) + "\n"
    if sess.tail == "truncate":
        last = w.out[-1]
        w.out[-1] = last[: int(len(last) * 0.6)]
        files[base + ".jsonl"] = "\n".join(w.out)
    elif sess.tail == "nonl":
        files[base + ".jsonl"] = "\n".join(w.out)
    else:
        if sess.meta_tail:
            meta_tail(w, sess, title_no)
        files[base + ".jsonl"] = "\n".join(w.out) + "\n"
    return files


# ---------------------------------------------------------------- planification

DAYS = [dt.date(2025, 12, 2) + dt.timedelta(i) for i in range(365)]
TODAY = dt.date(2026, 12, 1)
SESSIONS = []


def add(sess):
    sess.version = version_for(sess.start_ms) if sess.resps else "2.1.286"
    SESSIONS.append(sess)
    return sess


def mk(t, model, **kw):
    return Resp(t, model, **kw)


def std_tokens(model, ctx, median=250):
    return ctx.next(median)


def chain(t0, n, gap=(8000, 40000)):
    ts, t = [], t0
    for _ in range(n):
        ts.append(t)
        t += rng.randint(*gap)
    return ts


def simple(t0, model, n, ctx=None, **kw):
    """n réponses ordinaires (une ligne) à partir de t0."""
    ctx = ctx or Ctx(180000)
    out = []
    for t in chain(t0, n):
        tk = ctx.next(250)
        out.append(Resp(t, model, inp=tk["inp"], out=tk["out"], w5=tk["w5"], w1=tk["w1"], read=tk["read"], **kw))
    return out


def build_specials():
    # --- S01 brouillons et préférence de ligne (2026-09-22, Agenda)
    t = pms(2026, 9, 22, 10, 0)
    c = lambda **k: dict(inp=2, w1=1200, read=40000, **k)
    cases = []
    # r1 : 3 lignes, brouillons puis 380 en sortie
    cases.append(Resp(t, OPUS, out=380, w1=1200, read=40000, lines=[(0, None, 5), (900, None, 5), (2100, "end_turn", 380)]))
    # r2 : 2 lignes, brouillon puis 61
    cases.append(Resp(t + 20000, OPUS, out=61, w1=800, read=41200, lines=[(0, None, 5), (1500, "tool_use", 61)]))
    # r3 : deux stop_reason, 90 puis 250 -> 250
    cases.append(Resp(t + 40000, OPUS, out=250, w1=500, read=42000, lines=[(0, "tool_use", 90), (1200, "end_turn", 250)]))
    # r4 : deux stop_reason, 250 puis 90 -> 250
    cases.append(Resp(t + 60000, OPUS, out=250, w1=500, read=42500, lines=[(0, "end_turn", 250), (1200, "tool_use", 90)]))
    # r5 : 1re ligne avec stop_reason (120), 2e sans (400) -> 120
    cases.append(Resp(t + 80000, OPUS, out=120, w1=700, read=43000, lines=[(0, "end_turn", 120), (1000, None, 400)]))
    # r6 : 1re ligne sans stop_reason (400), 2e avec (120) -> 120
    cases.append(Resp(t + 100000, OPUS, out=120, w1=700, read=43700, lines=[(0, None, 400), (1000, "end_turn", 120)]))
    # r7 : aucune des deux lignes n'a de stop_reason : plus grande sortie (200)
    cases.append(Resp(t + 120000, OPUS, out=200, w1=300, read=44400, lines=[(0, None, 30), (1000, None, 200)]))
    # r8 : trois lignes identiques
    cases.append(Resp(t + 140000, OPUS, out=77, w1=300, read=44700, lines=[(0, "end_turn", 77), (500, "end_turn", 77), (1100, "end_turn", 77)]))
    # r9 : sortie identique sans stop_reason des deux côtés : la ligne déjà gardée
    cases.append(Resp(t + 160000, OPUS, out=40, w1=300, read=45000, lines=[(0, None, 40), (700, None, 40)]))
    add(Session(special_id(1, 1), P_AGENDA, cases))

    # --- S02 clés manquantes ou partagées (2026-08-25, Newsletter)
    t = pms(2026, 8, 25, 9, 30)
    rs, k = [], 0

    def nxt():
        nonlocal k
        k += 1
        return t + k * 30000
    for _ in range(4):   # message.id sans requestId
        rs.append(Resp(nxt(), SONNET, out=150, w1=900, read=30000 + _ * 900, rid=None))
    for _ in range(2):   # ni message.id ni requestId
        rs.append(Resp(nxt(), SONNET, out=160, w1=900, read=34000 + _ * 900, mid=None, rid=None))
    for _ in range(2):   # requestId sans message.id
        rs.append(Resp(nxt(), SONNET, out=170, w1=900, read=36000 + _ * 900, mid=None))
    for _ in range(2):   # message.id sans requestId, écrit sur 2 lignes : jamais fusionné (2 réponses par réponse)
        rs.append(Resp(nxt(), SONNET, out=180, w1=900, read=38000 + _ * 900, rid=None,
                       lines=[(0, "end_turn", 180), (800, "end_turn", 180)]))
    # même message.id, deux requestId : deux réponses
    rs.append(Resp(nxt(), SONNET, out=190, w1=900, read=40000, mid="msg_01SharedMessageIdAAAAAAAA", rid="req_01SharedMsgReqOneAAAAAAA"))
    rs.append(Resp(nxt(), SONNET, out=191, w1=900, read=41000, mid="msg_01SharedMessageIdAAAAAAAA", rid="req_01SharedMsgReqTwoAAAAAAA"))
    # même requestId, deux message.id : deux réponses
    rs.append(Resp(nxt(), SONNET, out=192, w1=900, read=42000, mid="msg_01SharedRequestOneAAAAAA", rid="req_01SharedRequestIdAAAAAAA"))
    rs.append(Resp(nxt(), SONNET, out=193, w1=900, read=43000, mid="msg_01SharedRequestTwoAAAAAA", rid="req_01SharedRequestIdAAAAAAA"))
    add(Session(special_id(2, 1), P_NEWS, rs))

    # --- S03 session reprise qui recopie des lignes (A le 2026-06-02, B le 2026-06-04, Carnets)
    ts = chain(pms(2026, 6, 2, 14, 0), 30)
    ctx = Ctx(150000)
    a_resps = []
    for i, tt in enumerate(ts):
        tk = ctx.next(260)
        if i % 4 == 1:
            lines = [(0, None, 5), (1500, "tool_use", tk["out"])]
        elif i % 4 == 2:
            lines = [(0, "tool_use", tk["out"]), (700, "tool_use", tk["out"]), (1600, "tool_use", tk["out"])]
        else:
            lines = None
        a_resps.append(Resp(tt, OPUS, inp=tk["inp"], out=tk["out"], w5=tk["w5"], w1=tk["w1"], read=tk["read"], lines=lines))
    sa = add(Session(special_id(3, 1), P_CARN, a_resps))
    b_resps = simple(pms(2026, 6, 4, 9, 30), OPUS, 10)
    add(Session(special_id(3, 2), P_CARN, b_resps, copy_from=(sa, list(range(16, 30)), {3, 8})))

    # --- S04 cwd qui change en cours de route (2026-10-06, Agenda)
    r = simple(pms(2026, 10, 6, 15, 0), OPUS, 20)
    sub_r = simple(r[12].t + 3000, HAIKU, 6, Ctx(60000, 3000, 15000))
    add(Session(special_id(4, 1), P_AGENDA, r,
                cwd_changes=[(8, PROJECTS[P_AGENDA] + "/Sources"), (14, PROJECTS[P_NEWS])],
                subs=[Sub("a5eed004000000001", 12, sub_r)]))

    # --- S05 sous-agents (2026-05-12, Carnets) : trois fichiers, modèles différents
    r = simple(pms(2026, 5, 12, 10, 0), OPUS, 14)
    subs = []
    for n, (model, after, cnt) in enumerate([(HAIKU, 3, 9), (SONNET, 6, 7), (OPUS, 10, 5)]):
        subs.append(Sub("a5eed00500000000%d" % (n + 1), after,
                        simple(r[after].t + 3000, model, cnt, Ctx(70000, 3000, 20000)), prefix=(n != 2)))
    add(Session(special_id(5, 1), P_CARN, r, subs=subs))

    # --- S06 lignes <synthetic> (2026-07-02, Agenda)
    base = simple(pms(2026, 7, 2, 11, 0), SONNET, 12)
    for pos in (2, 5, 6, 9, 11):
        s = Resp(base[pos].t + 4000, "<synthetic>", synthetic=True)
        base.append(s)
    base.sort(key=lambda x: x.t)
    add(Session(special_id(6, 1), P_AGENDA, base))

    # --- S07 modèle absent de la table : claude-nova-1 (2026-11-09 à 2026-11-13, Newsletter)
    for n, day in enumerate([9, 10, 11, 12, 13]):
        r = simple(pms(2026, 11, day, 14, 0), NOVA, 10 + n)
        subs = [Sub("a5eed007000000%03d" % (n + 1), 4, simple(r[4].t + 3000, NOVA, 3, Ctx(50000, 3000, 9000)))] if n == 2 else []
        add(Session(special_id(7, n + 1), P_NEWS, r, subs=subs))

    # --- S08 mode rapide (2026-10-20 et 2026-10-21)
    ctx = Ctx(150000)
    rs = []
    for i, tt in enumerate(chain(pms(2026, 10, 20, 10, 0), 22)):
        tk = ctx.next(260)
        rs.append(Resp(tt, OPUS, inp=tk["inp"], out=tk["out"], w5=tk["w5"], w1=tk["w1"], read=tk["read"],
                       fast=(4 <= i < 19)))
    add(Session(special_id(8, 1), P_AGENDA, rs))
    ctx = Ctx(150000)
    rs = []
    for i, tt in enumerate(chain(pms(2026, 10, 21, 10, 0), 12)):
        tk = ctx.next(260)
        rs.append(Resp(tt, FABLE, inp=tk["inp"], out=tk["out"], w5=tk["w5"], w1=tk["w1"], read=tk["read"],
                       fast=(i >= 4)))
    sub = simple(rs[-1].t + 20000, SONNET, 3, Ctx(40000, 3000, 9000), fast=True)  # fast sur Sonnet : sans effet
    add(Session(special_id(8, 2), P_AGENDA, rs + sub))

    # --- S09 recherches web (2026-08-26, Newsletter) et combinaisons
    ctx = Ctx(150000)
    rs = []
    models = [OPUS] * 6 + [FABLE] * 4 + [SONNET] * 4 + [HAIKU] * 2 + [NOVA] * 2
    for i, (tt, m) in enumerate(zip(chain(pms(2026, 8, 26, 10, 0), len(models)), models)):
        tk = ctx.next(260)
        rs.append(Resp(tt, m, inp=tk["inp"], out=tk["out"], w5=tk["w5"], w1=tk["w1"],
                       read=tk["read"] if m != HAIKU else min(tk["read"], 60000), ws=(i % 3) + 1))
    # fast + geo us + 2 recherches : prix doublé et x1,1, recherches au prix normal
    rs.append(Resp(rs[-1].t + 30000, OPUS, inp=3, out=500, w1=2000, read=60000, ws=2, fast=True, geo="us"))
    add(Session(special_id(9, 1), P_NEWS, rs))

    # --- S10 Haiku 5.5 au-delà de 100 000 (2026-09-15, Carnets)
    parent = simple(pms(2026, 9, 15, 10, 0), SONNET, 8)
    prompts = [
        # (input, w5, w1, read, out)
        (2, 0, 0, 99998, 300),        # prompt = 100 000 pile : tarif bas
        (2, 0, 0, 99999, 300),        # 100 001 : tarif haut
        (10, 40000, 30000, 29990, 200),  # 100 000 via trois catégories : tarif bas
        (10, 40000, 30000, 29991, 200),  # 100 001 : tarif haut
        (3, 0, 5000, 90000, 30000),   # prompt 95 003, grosse sortie (exclue du palier) : tarif bas
        (4, 0, 0, 120000, 400), (4, 0, 2000, 150000, 350), (6, 3000, 0, 180000, 90),
        (3, 0, 0, 210000, 500), (2, 0, 0, 230000, 60),
        (5, 0, 0, 45000, 300), (5, 0, 1000, 60000, 300), (5, 0, 0, 88000, 300),
    ]
    sub = []
    for tt, (i_, w5, w1, rd, o) in zip(chain(parent[2].t + 3000, len(prompts), (4000, 12000)), prompts):
        sub.append(Resp(tt, HAIKU, inp=i_, out=o, w5=w5, w1=w1, read=rd))
    add(Session(special_id(10, 1), P_CARN, parent, subs=[Sub("a5eed010000000001", 2, sub)]))

    # --- S12 modèles à identifiant daté (2026-05-20, Carnets)
    rs = []
    ts = chain(pms(2026, 5, 20, 10, 0), 12)
    for i, tt in enumerate(ts):
        m = HAIKU45 if i < 6 else SONNET_DATED
        rs.append(Resp(tt, m, inp=3, out=200 + i, w1=1500, read=20000 + i * 1000,
                       geo="us" if i % 2 == 0 else None))
    add(Session(special_id(12, 1), P_CARN, rs))

    # --- S13 minuit à Paris (fuseau)
    def one(t, **kw):
        return Resp(t, SONNET, inp=2, out=111, w1=1000, read=30000, **kw)
    # été (UTC+2) : minuit Paris = 22:00Z
    rs = [one(utc(2026, 7, 14, 21, 59, 59, 999)), one(utc(2026, 7, 14, 22, 0, 0, 0)),
          one(utc(2026, 7, 14, 21, 30)), one(utc(2026, 7, 14, 23, 30))]
    add(Session(special_id(13, 1), P_NEWS, sorted(rs, key=lambda x: x.t)))
    # hiver (UTC+1) : minuit Paris = 23:00Z
    rs = [one(utc(2026, 1, 20, 22, 59, 59, 999)), one(utc(2026, 1, 20, 23, 0, 0, 0)),
          one(utc(2026, 1, 20, 22, 0)), one(utc(2026, 1, 20, 23, 45))]
    add(Session(special_id(13, 2), P_NEWS, sorted(rs, key=lambda x: x.t)))
    # jour UTC différent du jour de Paris, sans passage de minuit proche
    rs = [one(utc(2026, 6, 10, 23, 30)), one(utc(2026, 6, 10, 22, 5)), one(utc(2026, 3, 5, 0, 20)),
          one(utc(2026, 3, 5, 0, 25))]
    add(Session(special_id(13, 3), P_NEWS, sorted(rs, key=lambda x: x.t)))
    # changements d'heure : 2026-03-29 (été) et 2026-10-25 (hiver)
    rs = [one(utc(2026, 3, 28, 22, 30)), one(utc(2026, 3, 28, 23, 30)), one(utc(2026, 3, 29, 0, 30)),
          one(utc(2026, 3, 29, 21, 59)), one(utc(2026, 3, 29, 22, 1)),
          one(utc(2026, 10, 24, 22, 30)), one(utc(2026, 10, 24, 21, 30)),
          one(utc(2026, 10, 25, 22, 30)), one(utc(2026, 10, 25, 23, 30))]
    add(Session(special_id(13, 4), P_NEWS, sorted(rs, key=lambda x: x.t)))
    # une réponse écrite sur deux lignes de part et d'autre de minuit : le jour est celui de la plus ancienne
    rs = [Resp(utc(2026, 9, 8, 21, 59, 59, 700), SONNET, out=222, w1=1000, read=30000,
               lines=[(0, None, 5), (600, "end_turn", 222)]),
          Resp(utc(2026, 9, 8, 21, 40), SONNET, out=111, w1=1000, read=29000)]
    add(Session(special_id(13, 5), P_NEWS, sorted(rs, key=lambda x: x.t)))

    # --- S14 ligne finale incomplète, sans retour à la ligne (aujourd'hui, 2026-12-01, Agenda)
    r = simple(pms(2026, 12, 1, 9, 15), OPUS, 12)
    r[-1].lines = [(0, "end_turn", r[-1].tok["out"])]
    add(Session(special_id(14, 1), P_AGENDA, r, tail="truncate"))
    # --- S15 dernière ligne complète mais sans retour à la ligne (2026-11-30)
    r = simple(pms(2026, 11, 30, 16, 0), SONNET, 8)
    r[-1].lines = [(0, "end_turn", r[-1].tok["out"])]
    add(Session(special_id(15, 1), P_AGENDA, r, tail="nonl"))

    # --- S18 usage sans `cache_creation` (2026-09-29, Agenda) : tout `cache_creation_input_tokens` compte en 5 min
    rs = [Resp(pms(2026, 9, 29, 11, 0), OPUS, inp=3, out=300, w1=4000, read=50000, no_cc=True),
          Resp(pms(2026, 9, 29, 11, 1), OPUS, inp=3, out=310, w5=2500, read=54000, no_cc=True),
          Resp(pms(2026, 9, 29, 11, 2), OPUS, inp=3, out=320, w1=1500, read=56000, no_cc=True,
               lines=[(0, None, 5), (900, "end_turn", 320)])]
    add(Session(special_id(18, 1), P_AGENDA, rs))

    # --- S17 sessions sans réponse et journal vide (Carnets)
    add(Session(special_id(17, 1), P_CARN, [], empty_file=True))
    for n, (m, d) in enumerate([(3, 7), (5, 21), (9, 4), (11, 17)]):
        s = Session(special_id(17, n + 2), P_CARN, [Resp(pms(2026, m, d, 17, 0), SONNET)], user_only=True)
        s.resps = []  # voir render_user_only
        s.start_ms = pms(2026, m, d, 17, 0)
        s.version = version_for(s.start_ms)
        SESSIONS.append(s)


def special_days():
    days = []
    for s in SESSIONS:
        for r in s.resps:
            days.append(paris_day(r.t))
        for sub in s.subs:
            for r in sub.resps:
                days.append(paris_day(r.t))
        if not s.resps and not s.empty_file:
            days.append(paris_day(s.start_ms))
    out = sorted(set(days))
    return out


def plan_days():
    spec = special_days()
    active = {}
    for d in DAYS:
        wd = d.weekday()
        p = 0.80 if wd < 5 else (0.42 if wd == 5 else 0.30)
        active[d] = rng.random() < p
    def rng_days(a, b):
        return [a + dt.timedelta(i) for i in range((b - a).days + 1)]
    forced_empty = (rng_days(dt.date(2025, 12, 24), dt.date(2026, 1, 2)) + rng_days(dt.date(2026, 2, 14), dt.date(2026, 2, 22))
                    + rng_days(dt.date(2026, 5, 1), dt.date(2026, 5, 3)) + rng_days(dt.date(2026, 8, 3), dt.date(2026, 8, 16))
                    + [dt.date(2026, 4, 5), dt.date(2026, 4, 18)])
    streak = rng_days(dt.date(2026, 4, 6), dt.date(2026, 4, 17))
    for d in forced_empty:
        active[d] = False
    for d in streak:
        active[d] = True
    for d in spec:
        assert d not in forced_empty, d
        active[d] = True
    active[DAYS[0]] = True  # le premier jour de l'année a de l'activité
    protect = set(spec) | set(streak) | {DAYS[0]}
    # casser toute autre série de 10 jours ou plus
    changed = True
    while changed:
        changed = False
        run = []
        for d in DAYS + [DAYS[-1] + dt.timedelta(1)]:
            if d in active and active[d] and d <= DAYS[-1]:
                run.append(d)
                continue
            if len(run) >= 10 and set(run) != set(streak):
                cands = [x for x in run[2:-2] if x not in protect]
                if cands:
                    active[cands[len(cands) // 2]] = False
                    changed = True
                    break
            run = []
    return active, set(streak), spec


def pick_project(day):
    cands = [(i, w) for i, (a, b, w) in enumerate(PROJECT_WINDOWS) if a <= day <= b]
    tot = sum(w for _, w in cands)
    x = rng.random() * tot
    for i, w in cands:
        x -= w
        if x <= 0:
            return i
    return cands[-1][0]


def pick_main_model():
    x = rng.random()
    return OPUS if x < 0.45 else FABLE if x < 0.62 else SONNET if x < 0.92 else HAIKU


def pick_sub_model():
    x = rng.random()
    return HAIKU if x < 0.55 else SONNET if x < 0.85 else OPUS


def make_times(day, n):
    ws, we = pms(day.year, day.month, day.day, 7, 0), pms(day.year, day.month, day.day, 23, 40)
    g = rng.choice([30000, 60000, 90000, 150000])
    gaps = [max(6000, min(1500000, int(rng.expovariate(1.0 / g)))) for _ in range(n - 1)]
    total = sum(gaps)
    h = rng.random()
    hour = rng.randint(9, 12) if h < 0.35 else rng.randint(14, 18) if h < 0.75 else rng.randint(20, 22) if h < 0.95 else rng.randint(7, 8)
    s0 = pms(day.year, day.month, day.day, hour, rng.randint(0, 59), rng.randint(0, 59), rng.randint(0, 999))
    if s0 + total > we:
        s0 = max(ws, we - total)
    if s0 + total > we:
        scale = (we - s0) / float(total)
        gaps = [max(6000, int(x * scale)) for x in gaps]
    ts = [s0]
    for x in gaps:
        ts.append(ts[-1] + x)
    return ts


def random_session(day, n, idx):
    proj = pick_project(day)
    model = pick_main_model()
    cap = 90000 if model == HAIKU else 190000
    ctx = Ctx(cap, 3000 if model == HAIKU else 8000, 20000 if model == HAIKU else 30000)
    geo = "us" if (model != HAIKU and rng.random() < 0.07) else None
    times = make_times(day, n)
    resps = []
    for t in times:
        tk = ctx.next(260 if model != HAIKU else 150)
        stop = "tool_use" if rng.random() < 0.6 else "end_turn"
        r = Resp(t, model, inp=tk["inp"], out=tk["out"], w5=tk["w5"], w1=tk["w1"], read=tk["read"], geo=geo,
                 lines=line_plan(tk["out"], stop))
        if rng.random() < 0.004:
            r.rid = None
            r.lines = [(0, stop, tk["out"])]
        resps.append(r)
    cwd_changes = []
    if rng.random() < 0.15 and n >= 6:
        cwd_changes = [(n // 2, PROJECTS[proj] + rng.choice(["/src", "/docs", "/Sources"]))]
    subs = []
    if n >= 10 and rng.random() < 0.35:
        for _ in range(rng.choice([1, 1, 2, 3])):
            after = rng.randint(1, n - 1)
            m = pick_sub_model()
            cnt = rng.randint(4, 22)
            t = resps[after].t + 3000
            sub_ts, tt = [], t
            for _ in range(cnt):
                sub_ts.append(tt)
                tt += rng.randint(4000, 12000)
            sctx = Ctx(90000, 3000, 20000)
            sr = []
            for st in sub_ts:
                tk = sctx.next(150)
                sr.append(Resp(st, m, inp=tk["inp"], out=tk["out"], w5=tk["w5"], w1=tk["w1"], read=tk["read"],
                               lines=line_plan(tk["out"], "tool_use")))
            subs.append(Sub("a" + hexs(16), after, sr, prefix=rng.random() < 0.6))
    return Session(uid(), proj, resps, subs=subs, cwd_changes=cwd_changes)


def build_random(active, streak, spec):
    days = [d for d in DAYS if active[d]]
    spec_set = set(spec)
    candidates = [d for d in days if d.weekday() < 5 and d not in spec_set and d not in streak and d != TODAY]
    peaks = set()
    while len(peaks) < 7:
        peaks.add(candidates[rng.randrange(len(candidates))])
    for d in days:
        if d in peaks:
            n = rng.randint(150, 290)
        else:
            n = max(3, min(90, int(math.exp(rng.gauss(2.5, 0.75)))))
            if d.weekday() >= 5:
                n = max(3, int(n * 0.6))
            if d in spec_set:
                n = max(3, min(n, 15))
        if d == TODAY:
            n = min(n, 20)
        k = 1 if n < 25 else (2 if n < 60 else max(2, (n + 44) // 45))
        parts = [n // k + (1 if i < n % k else 0) for i in range(k)]
        for i, c in enumerate(parts):
            add(random_session(d, c, i))


# ---------------------------------------------------------------- sortie

def render_user_only(sess, title_no):
    pdir = encode_dir(PROJECTS[sess.proj])
    w = Writer(sess)
    t = sess.start_ms
    w.user(t, PROJECTS[sess.proj], False)
    w.attachment(t + 1500, PROJECTS[sess.proj])
    meta_tail(w, sess, title_no)
    return {pdir + "/" + sess.sid + ".jsonl": "\n".join(w.out) + "\n"}


def special_extras(files):
    """Cas qui touchent plusieurs lignes d'un même journal : lignes cassées, lignes sans usage, bruit."""
    pass


def build_broken_session():
    """S16 (2026-11-25, Agenda) : lignes illisibles au milieu d'un journal, lignes sans usage."""
    r = simple(pms(2026, 11, 25, 10, 0), OPUS, 10)
    # la réponse 3 n'a qu'une ligne ; la ligne sera cassée (réponse perdue)
    r[3].lines = [(0, "end_turn", r[3].tok["out"])]
    # la réponse 5 : un brouillon (5 jetons) puis une 2e ligne qui sera cassée (réponse comptée avec 5 jetons de sortie)
    r[5].lines = [(0, None, 5), (900, "end_turn", r[5].tok["out"])]
    # la réponse 7 : une ligne assistant sans message.usage (ignorée)
    s = Session(special_id(16, 1), P_AGENDA, r, meta_tail=True)
    s.broken = {3: "whole", 5: "last"}
    s.extra_user = True
    add(s)
    return s


def write_all():
    if ROOT.exists():
        shutil.rmtree(ROOT)
    ROOT.mkdir(parents=True)
    files = {}
    n = 0
    for s in SESSIONS:
        n += 1
        if s.user_only:
            files.update(render_user_only(s, n))
        else:
            files.update(render_session(s, n))
    for rel in sorted(files):
        p = ROOT / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(files[rel].encode("utf-8"))
    # fichiers qui ne sont pas des journaux : ignorés
    memo = ROOT / encode_dir(PROJECTS[P_AGENDA]) / "memory" / "MEMORY.md"
    memo.parent.mkdir(parents=True, exist_ok=True)
    memo.write_bytes("# Mémoire de démonstration\n\nTexte neutre inventé.\n".encode("utf-8"))
    return files


def post_process_broken(files):
    """Applique les lignes cassées de S16 sur le journal rendu."""
    key = encode_dir(PROJECTS[P_AGENDA]) + "/" + special_id(16, 1) + ".jsonl"
    lines = files[key].split("\n")
    out = []
    s = [x for x in SESSIONS if x.sid == special_id(16, 1)][0]
    whole = s.resps[3].out_lines
    last5 = s.resps[5].out_lines[-1]
    junk_done = False
    for ln in lines:
        if ln in whole:
            out.append(ln[: int(len(ln) * 0.55)])           # JSON coupé, retour à la ligne conservé
            continue
        if ln == last5:
            out.append(ln[: int(len(ln) * 0.7)])
            continue
        out.append(ln)
        if ln in s.resps[6].out_lines and not junk_done:
            junk_done = True
            out.append("ceci n'est pas du JSON {")
            # ligne assistant sans message.usage : ignorée
            a = json.loads(s.resps[6].out_lines[0])
            del a["message"]["usage"]
            a["message"]["id"] = msg_id()
            a["requestId"] = req_id()
            a["uuid"] = uid()
            out.append(dumps(a))
            # ligne user qui parle d'assistants : n'est pas une réponse
            out.append(dumps({"type": "user", "message": {"role": "user",
                       "content": "Le champ type vaut assistant et usage contient des jetons (texte inventé)."},
                       "uuid": uid(), "timestamp": iso(s.resps[6].t + 5000), "sessionId": s.sid,
                       "cwd": PROJECTS[P_AGENDA], "parentUuid": None, "isSidechain": False,
                       "userType": "external", "version": s.version, "gitBranch": s.branch}))
    files[key] = "\n".join(out)
    (ROOT / key).write_bytes(files[key].encode("utf-8"))


def main():
    build_specials()
    build_broken_session()
    active, streak, spec = plan_days()
    build_random(active, streak, spec)
    # ordre stable : par date de début puis identifiant (les copies de reprise restent après leur source)
    files = write_all()
    post_process_broken(files)
    total = sum(len(v.encode("utf-8")) for v in files.values())
    print("journaux et fichiers écrits : %d, %.1f Mo" % (len(files), total / 1e6))


if __name__ == "__main__":
    main()
