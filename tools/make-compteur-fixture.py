#!/usr/bin/env python3
"""Fabrique Fixtures/compteur/Compteur.sqlite et Fixtures/compteur/reference.json.

Une base au format de Compteur (l'app d'où vient Token Meter, format 1),
telle que Compteur l'aurait remplie :
- toutes les réponses des faux journaux de Fixtures/claude/projects/, lues
  avec les règles de tools/reference.py (mêmes clés, mêmes tokens) ;
- des réponses dont le journal a disparu (Claude Code efface ses vieux
  journaux) : jours d'avant les faux journaux, et un jour qu'ils ont aussi ;
- des réponses d'un serveur, dont les journaux portent un préfixe `@serveur-…:`
  et les projets le préfixe `serveur:`, dont un ancien projet en `-2` pas
  encore regroupé ;
- une réponse locale rangée dans une session du serveur (cas vu dans une vraie base).

reference.json donne les totaux par jour (heure de Paris) de toute la base,
calculés ici, sans code Swift : après la lecture des faux journaux puis
l'import, Token Meter doit avoir exactement ces jours.

    python3 tools/make-compteur-fixture.py
"""
import datetime as dt
import json
import math
import os
import random
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import reference as ref  # noqa: E402

ROOT = os.path.dirname(HERE)
LOGS = os.path.join(ROOT, "Fixtures", "claude", "projects")
OUT = os.path.join(ROOT, "Fixtures", "compteur")

SCHEMA = """
CREATE TABLE journals(
    id INTEGER PRIMARY KEY,
    path TEXT NOT NULL UNIQUE,
    session TEXT NOT NULL,
    is_subagent INTEGER NOT NULL,
    size INTEGER NOT NULL,
    position INTEGER NOT NULL,
    mtime REAL NOT NULL,
    head_hash BLOB NOT NULL,
    tail_hash BLOB NOT NULL,
    absent INTEGER NOT NULL DEFAULT 0);
CREATE TABLE sessions(
    id TEXT PRIMARY KEY,
    project TEXT,
    folder TEXT,
    first_ts REAL,
    last_ts REAL);
CREATE TABLE responses(
    id INTEGER PRIMARY KEY,
    key TEXT NOT NULL UNIQUE,
    ts REAL NOT NULL,
    slot INTEGER NOT NULL,
    model TEXT NOT NULL,
    session TEXT NOT NULL,
    is_subagent INTEGER NOT NULL,
    input INTEGER NOT NULL,
    output INTEGER NOT NULL,
    cache_write_5m INTEGER NOT NULL,
    cache_write_1h INTEGER NOT NULL,
    cache_read INTEGER NOT NULL,
    web_searches INTEGER NOT NULL,
    fast INTEGER NOT NULL,
    geo TEXT,
    stop_reason TEXT,
    long_prompt INTEGER NOT NULL,
    journal_id INTEGER NOT NULL);
CREATE INDEX responses_journal ON responses(journal_id);
CREATE INDEX responses_session ON responses(session);
CREATE INDEX responses_totals ON responses(
    slot, model, fast, geo, long_prompt, input, output, cache_write_5m, cache_write_1h, cache_read, web_searches);
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
"""

MODELS = ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-2"]


def load_logs():
    """Les réponses des faux journaux, avec le journal de la ligne gardée."""
    original = ref.to_response

    def with_journal(obj, journal, offset, session, is_sub):
        r = original(obj, journal, offset, session, is_sub)
        if r is not None:
            r["journal"] = journal
        return r

    ref.to_response = with_journal
    try:
        return ref.load(LOGS)
    finally:
        ref.to_response = original


def made_up(rng, key, ts, session, journal, model=None, fast=False, geo=None, sub=False):
    tok = {"input": rng.randint(3, 900), "output": rng.randint(40, 4000), "w5": rng.choice([0, 0, rng.randint(100, 9000)]),
           "w1": rng.choice([0, rng.randint(500, 30000)]), "read": rng.randint(0, 120000), "web": rng.choice([0, 0, 0, 1])}
    return {"key": key, "ts": ts, "model": model or rng.choice(MODELS), "session": session, "sub": sub, "tok": tok,
            "fast": fast, "geo": geo, "stop": "end_turn", "journal": journal}


def at(text):
    return dt.datetime.strptime(text, "%Y-%m-%dT%H:%M:%S.%fZ").replace(tzinfo=dt.timezone.utc)


def main():
    rng = random.Random(4004)
    journals, sessions, first_cwd, unique, _ = load_logs()
    from_logs = len(unique)

    # Journal rows: every fake journal, present, read to its end.
    rows = []  # (path, session, is_subagent, size, absent)
    for path, session, is_sub in journals:
        rows.append((os.path.relpath(path, LOGS), session, is_sub, os.path.getsize(path), 0))
    project_of = {s: first_cwd.get(s) for s in sessions}
    folder_of = {}
    for path, session, is_sub in journals:
        folder_of.setdefault(session, os.path.relpath(path, LOGS).split("/")[0])

    extra = {}  # key -> response
    kinds = {"deleted": 0, "server": 0}

    def add(r, kind):
        assert r["key"] not in unique and r["key"] not in extra
        extra[r["key"]] = r
        kinds[kind] += 1

    # Journals Claude Code has deleted: days before the fake journals (October and November 2025)
    # and one day the fake journals have too (2026-06-15).
    deleted = [
        ("-Users-demo-Documents-Claude-Code-Agenda", "de1e7ed0-0000-4000-8000-000000000001",
         "/Users/demo/Documents/Claude_Code/Agenda", "2025-10-06T08:15:00.000Z", 24),
        ("-Users-demo-Documents-Claude-Code-Newsletter", "de1e7ed0-0000-4000-8000-000000000002",
         "/Users/demo/Documents/Claude_Code/Newsletter", "2025-11-03T21:50:00.000Z", 31),
        ("-Users-demo-Projets-api", "de1e7ed0-0000-4000-8000-000000000003",
         "/Users/demo/Projets/api", "2025-11-30T22:40:00.000Z", 12),
        ("-Users-demo-Documents-Claude-Code-Agenda", "de1e7ed0-0000-4000-8000-000000000004",
         "/Users/demo/Documents/Claude_Code/Agenda", "2026-06-15T09:00:00.000Z", 9),
    ]
    for folder, session, project, start, count in deleted:
        journal = "%s/%s.jsonl" % (folder, session)
        rows.append((journal, session, False, 0, 1))
        project_of[session] = project
        folder_of[session] = folder
        t = at(start)
        for i in range(count):
            t += dt.timedelta(minutes=rng.randint(1, 25), seconds=rng.randint(0, 59))
            add(made_up(rng, "msg_de1e7ed%s%03d|req_de1e7ed%s%03d" % (session[-1], i, session[-1], i), t, session, journal,
                        fast=(i == 3 and session.endswith("1")), geo=("us" if i % 7 == 0 else None)), "deleted")
        # A response with no request id: its key is the journal's path and the line's place.
        add(made_up(rng, "line:%s#%d" % (journal, 1000 + count), t + dt.timedelta(minutes=2), session, journal), "deleted")
    # A sub-agent of a deleted session.
    sub_journal = "-Users-demo-Documents-Claude-Code-Agenda/de1e7ed0-0000-4000-8000-000000000001/subagents/agent-ade1e7ed001.jsonl"
    rows.append((sub_journal, "de1e7ed0-0000-4000-8000-000000000001", True, 0, 1))
    t = at("2025-10-06T09:30:00.000Z")
    for i in range(6):
        t += dt.timedelta(minutes=3)
        add(made_up(rng, "msg_de1e7edsub%03d|req_de1e7edsub%03d" % (i, i), t,
                    "de1e7ed0-0000-4000-8000-000000000001", sub_journal, model="claude-haiku-5-5", sub=True), "deleted")

    # The server: two folders copied by Compteur, `@serveur-claude:` and `@serveur-autonome:`.
    server = [
        ("@serveur-autonome:-home-demo-projets-agenda-2", "5e7e0000-0000-4000-8000-000000000001",
         "serveur:/home/demo/projets/agenda-2", "2026-11-20T01:10:00.000Z", 40),   # old row, before the -2 rule
        ("@serveur-autonome:-home-demo-projets-agenda", "5e7e0000-0000-4000-8000-000000000002",
         "serveur:/home/demo/projets/agenda", "2026-11-21T02:05:00.000Z", 35),
        ("@serveur-autonome:-home-demo-projets-agenda-3", "5e7e0000-0000-4000-8000-000000000003",
         "serveur:/home/demo/projets/agenda", "2026-11-27T23:30:00.000Z", 18),    # grouped by a newer Compteur
        ("@serveur-claude:-home-demo-projets-meteo", "5e7e0000-0000-4000-8000-000000000004",
         "serveur:/home/demo/projets/meteo", "2026-07-02T10:00:00.000Z", 22),
        ("@serveur-claude:-home-demo-projets-meteo-1", "5e7e0000-0000-4000-8000-000000000005",
         "serveur:/home/demo/projets/meteo-1", "2026-12-01T05:00:00.000Z", 7),     # -1 is not a second copy
    ]
    for folder, session, project, start, count in server:
        journal = "%s/%s.jsonl" % (folder, session)
        rows.append((journal, session, False, 4096, 0))
        project_of[session] = project
        folder_of[session] = folder
        t = at(start)
        for i in range(count):
            t += dt.timedelta(minutes=rng.randint(2, 20), seconds=rng.randint(0, 59))
            add(made_up(rng, "msg_5e7e%s%03d|req_5e7e%s%03d" % (session[-1], i, session[-1], i), t, session, journal),
                "server")
        add(made_up(rng, "line:%s#%d" % (journal, 777), t + dt.timedelta(minutes=1), session, journal), "server")
    # A local response kept in a server session (a session resumed on this Mac).
    local_in_server = "-Users-demo-Documents-Claude-Code-Agenda/5e7e0000-0000-4000-8000-000000000002.jsonl"
    rows.append((local_in_server, "5e7e0000-0000-4000-8000-000000000002", False, 0, 1))
    add(made_up(rng, "msg_5e7elocal001|req_5e7elocal001", at("2026-11-21T09:00:00.000Z"),
                "5e7e0000-0000-4000-8000-000000000002", local_in_server), "deleted")

    everything = dict(unique)
    everything.update(extra)

    os.makedirs(OUT, exist_ok=True)
    db_path = os.path.join(OUT, "Compteur.sqlite")
    for suffix in ("", "-wal", "-shm", "-journal"):
        if os.path.exists(db_path + suffix):
            os.remove(db_path + suffix)
    db = sqlite3.connect(db_path)
    db.execute("PRAGMA journal_mode=DELETE")
    db.executescript(SCHEMA)
    ids = {}
    for path, session, is_sub, size, absent in rows:
        cur = db.execute("INSERT INTO journals(path,session,is_subagent,size,position,mtime,head_hash,tail_hash,absent) "
                         "VALUES(?,?,?,?,?,0,x'',x'',?)", (path, session, int(is_sub), size, size, absent))
        ids[path] = cur.lastrowid
    spans = {}
    for r in sorted(everything.values(), key=lambda r: (r["ts"], r["key"])):
        t = r["tok"]
        ts = r["ts"].timestamp()
        prompt = t["input"] + t["w5"] + t["w1"] + t["read"]
        long_prompt = int(ref.price_row(r["model"], prompt)[1] == "claude-haiku-5-5" and prompt > ref.LONG_PROMPT)
        db.execute("INSERT INTO responses(key,ts,slot,model,session,is_subagent,input,output,cache_write_5m,cache_write_1h,"
                   "cache_read,web_searches,fast,geo,stop_reason,long_prompt,journal_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                   (r["key"], ts, math.floor(ts / 900), r["model"], r["session"], int(r["sub"]), t["input"], t["output"],
                    t["w5"], t["w1"], t["read"], t["web"], int(r["fast"]), r["geo"], r["stop"], long_prompt,
                    ids[r["journal"]]))
        lo, hi = spans.get(r["session"], (ts, ts))
        spans[r["session"]] = (min(lo, ts), max(hi, ts))
    for session in sorted(project_of):
        lo, hi = spans.get(session, (None, None))
        db.execute("INSERT INTO sessions(id,project,folder,first_ts,last_ts) VALUES(?,?,?,?,?)",
                   (session, project_of[session], folder_of.get(session), lo, hi))
    db.execute("INSERT INTO meta(key,value) VALUES('initial_read_complete','1')")
    db.execute("PRAGMA user_version = 1")
    db.commit()
    db.execute("VACUUM")
    db.close()

    # Totals by Paris day of the whole base, and what the import must find.
    days = {}
    servers = {}
    for r in everything.values():
        t = r["tok"]
        total = t["input"] + t["output"] + t["w5"] + t["w1"] + t["read"]
        c = ref.cost_of(r["model"], t, r["fast"], r["geo"])
        ref.add(days.setdefault(r["ts"].astimezone(ref.PARIS).date().isoformat(), ref.blank()), total, c)
        if r["journal"].startswith("@"):
            servers[r["key"]] = r
    logs_days = {r["ts"].astimezone(ref.PARIS).date().isoformat() for r in unique.values()}
    # A project is its session's, as in Compteur: the local answer kept in a server session counts for it.
    server_projects = {}
    for r in everything.values():
        p = project_of.get(r["session"]) or ""
        if not p.startswith("serveur:"):
            continue
        grouped = {"serveur:/home/demo/projets/agenda-2": "serveur:/home/demo/projets/agenda"}.get(p, p)
        server_projects[grouped] = server_projects.get(grouped, 0) + 1
    result = {
        "responses": len(everything),
        "fromLogs": from_logs,
        "onlyHere": len(extra),
        "deletedJournals": kinds["deleted"],
        "serverResponses": kinds["server"],
        "sessions": len(project_of),
        "daysOnlyHere": sorted(set(days) - logs_days),
        "serverProjects": dict(sorted(server_projects.items())),
        "days": {k: ref.fin(days[k]) for k in sorted(days)},
    }
    with open(os.path.join(OUT, "reference.json"), "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")
    print("Compteur.sqlite : %d réponses (%d des faux journaux, %d de journaux effacés, %d du serveur), %d jours, "
          "%d jours que seuls Compteur a" % (len(everything), from_logs, kinds["deleted"], kinds["server"], len(days),
                                             len(result["daysOnlyHere"])))


if __name__ == "__main__":
    main()
