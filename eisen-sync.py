#!/usr/bin/env python3
"""eisen-sync — universal sessions between opencode and eisencode.

A session changed in either app can be resumed in the other: new messages
flow across on every sync, both apps keep working on their own database,
and each session's title carries a badge showing which app handled it last.

    eisen-sync sync          # one-shot bidirectional sync (all sessions)
    eisen-sync import        # opencode → eisencode only
    eisen-sync backfill      # eisencode → opencode only
    eisen-sync watch         # keep syncing whenever either database changes
    eisen-sync status        # list sessions on both sides and their sync state

How it works: opencode (v1 storage) and eisencode (v2 storage) share one
architecture — sessions, messages and parts in SQLite with per-session
sequence numbers. eisen-sync reads each database through a schema-aware
mapper, then writes only NEW rows into the other side with INSERT OR IGNORE,
so re-syncing is always safe and never fights the apps' own writes.

Zero dependencies: python3 standard library only.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sqlite3
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

EISENCODE_DB = Path(os.environ.get("EISENCODE_DB", Path.home() / ".local/share/eisencode/eisencode.db"))
# EISEN_OPENCODE_DB is eisencode's own override for the opencode database
OPENCODE_DB = Path(
    os.environ.get("EISEN_OPENCODE_DB") or os.environ.get("OPENCODE_DB", Path.home() / ".local/share/opencode/opencode.db")
)

BADGE = re.compile(r"\s*\[(?:eisencode|opencode)\]\s*$")


def connect(path: Path) -> sqlite3.Connection:
    db = sqlite3.connect(str(path), timeout=10)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA busy_timeout=10000")
    db.execute("PRAGMA journal_mode=WAL")
    return db


def tables(db: sqlite3.Connection) -> set[str]:
    return {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}


def now_ms() -> int:
    return int(time.time() * 1000)


def new_id(prefix: str) -> str:
    return f"{prefix}_{os.urandom(12).hex()}"


# --- normalized model ---------------------------------------------------------


@dataclass
class Part:
    type: str
    data: dict


@dataclass
class Message:
    id: str
    role: str  # user | assistant
    time_created: int
    time_updated: int
    text: str = ""
    parts: list[Part] = field(default_factory=list)
    model: dict = field(default_factory=dict)
    agent: str = "build"
    finish: str = ""
    tokens: dict = field(default_factory=dict)
    cost: float = 0.0
    error: dict = field(default_factory=dict)


@dataclass
class Session:
    id: str
    title: str
    directory: str
    slug: str = ""
    version: str = ""
    time_created: int = 0
    time_updated: int = 0
    messages: list[Message] = field(default_factory=list)


# --- opencode (v1 storage: session / message / part / event) ------------------


def read_opencode(db: sqlite3.Connection) -> dict[str, Session]:
    out: dict[str, Session] = {}
    if "session" in tables(db):
        for r in db.execute("SELECT * FROM session"):
            sess = Session(
                id=r["id"],
                title=r["title"] or "",
                directory=r["directory"] or "",
                slug=r["slug"] or "",
                version=str(r["version"] or ""),
                time_created=int(r["time_created"] or 0),
                time_updated=int(r["time_updated"] or 0),
            )
            out[sess.id] = sess
        for r in db.execute("SELECT * FROM message ORDER BY session_id, time_created, id"):
            sess = out.get(r["session_id"])
            if sess is None:
                continue
            try:
                data = json.loads(r["data"]) if r["data"] else {}
            except json.JSONDecodeError:
                data = {}
            # an assistant message carries modelID/providerID at the top level,
            # a user message a nested model ref; capture both plus the finish state
            model = data.get("model") or {}
            if data.get("modelID"):
                model = {**model, "id": data.get("modelID"), "providerID": data.get("providerID")}
            msg = Message(
                id=r["id"],
                role=data.get("role", "user"),
                time_created=int(r["time_created"] or 0),
                time_updated=int(r["time_updated"] or 0),
                model=model,
                agent=data.get("agent", "build"),
                finish=data.get("finish", ""),
                tokens=data.get("tokens") or {},
                cost=data.get("cost") or 0,
                error=data.get("error") or {},
            )
            sess.messages.append(msg)
        for r in db.execute("SELECT * FROM part ORDER BY message_id, time_created, id"):
            target = None
            for sess in out.values():
                for m in sess.messages:
                    if m.id == r["message_id"]:
                        target = m
                        break
                if target:
                    break
            if target is None:
                continue
            try:
                pdata = json.loads(r["data"]) if r["data"] else {}
            except json.JSONDecodeError:
                pdata = {}
            target.parts.append(Part(type=pdata.get("type", "text"), data=pdata))
            target.time_updated = max(target.time_updated, int(r["time_updated"] or 0))
        for sess in out.values():
            for m in sess.messages:
                m.text = "\n".join(p.data.get("text", "") for p in m.parts if p.type == "text" and p.data.get("text"))
    return out


def write_opencode(db: sqlite3.Connection, sess: Session) -> int:
    """Write a session into opencode's v1 storage. Returns rows written."""
    existing = db.execute("SELECT 1 FROM session WHERE id=?", (sess.id,)).fetchone()
    written = 0
    t = lambda ms: str(ms)
    if existing is None:
        db.execute(
            "INSERT OR IGNORE INTO session (id, directory, slug, title, version, time_created, time_updated) "
            "VALUES (?,?,?,?,?,?,?)",
            (sess.id, sess.directory or os.getcwd(), sess.slug or "eisen-sync", sess.title, sess.version or "eisencode", t(sess.time_created), t(sess.time_updated or now_ms())),
        )
        written += 1
    prev = None
    for m in sess.messages:
        if db.execute("SELECT 1 FROM message WHERE id=?", (m.id,)).fetchone():
            prev = m.id
            continue
        data = {
            "role": m.role,
            "time": {"created": m.time_created},
            "agent": m.agent,
            "model": m.model or {"providerID": "eisencode", "modelID": "synced"},
            "summary": {"diffs": []},
        }
        if prev is not None and m.role == "assistant":
            data["parentID"] = prev
        db.execute(
            "INSERT OR IGNORE INTO message (id, session_id, time_created, time_updated, data) VALUES (?,?,?,?,?)",
            (m.id, sess.id, t(m.time_created), t(m.time_updated), json.dumps(data, separators=(",", ":"))),
        )
        written += 1
        if m.role == "user":
            if m.text:
                db.execute(
                    "INSERT OR IGNORE INTO part (id, message_id, session_id, time_created, time_updated, data) VALUES (?,?,?,?,?,?)",
                    (new_id("prt"), m.id, sess.id, t(m.time_created), t(m.time_updated), json.dumps({"type": "text", "text": m.text}, separators=(",", ":"))),
                )
                written += 1
        else:
            keep = [p for p in m.parts if p.type == "text"]
            for i, p in enumerate(keep):
                db.execute(
                    "INSERT OR IGNORE INTO part (id, message_id, session_id, time_created, time_updated, data) VALUES (?,?,?,?,?,?)",
                    (new_id("prt"), m.id, sess.id, t(m.time_created), t(m.time_updated), json.dumps(p.data, separators=(",", ":"))),
                )
                written += 1
        prev = m.id
    db.execute(
        "UPDATE session SET time_updated=max(time_updated, ?) WHERE id=?",
        (t(max((m.time_updated for m in sess.messages), default=sess.time_updated)), sess.id),
    )
    db.execute("INSERT OR IGNORE INTO event_sequence (aggregate_id, seq) VALUES (?,?)", (sess.id, len(sess.messages)))
    db.execute("UPDATE event_sequence SET seq=max(seq, ?) WHERE aggregate_id=?", (len(sess.messages), sess.id))
    db.commit()
    return written





# --- eisencode (v2 storage: session_v2 / session_message / session_part) ------


def read_eisencode(db: sqlite3.Connection) -> dict[str, Session]:
    out: dict[str, Session] = {}
    for r in db.execute("SELECT * FROM session_v2"):
        sess = Session(
            id=r["id"],
            title=r["title"] or "",
            directory=r["directory"] or "",
            slug=r["slug"] or "",
            version=str(r["version"] or ""),
            time_created=int(r["time_created"] or 0),
            time_updated=int(r["time_updated"] or 0),
        )
        out[sess.id] = sess
    parts: dict[str, list[tuple[int, Part]]] = {}
    if "session_part" in tables(db):
        for r in db.execute("SELECT * FROM session_part ORDER BY message_id, ordinal"):
            try:
                pdata = json.loads(r["data"]) if r["data"] else {}
            except json.JSONDecodeError:
                pdata = {}
            parts.setdefault(r["message_id"], []).append((r["ordinal"], Part(type=pdata.get("type", "text"), data=pdata)))
    for r in db.execute("SELECT * FROM session_message ORDER BY session_id, seq"):
        sess = out.get(r["session_id"])
        if sess is None:
            continue
        try:
            data = json.loads(r["data"]) if r["data"] else {}
        except json.JSONDecodeError:
            data = {}
        if r["type"] not in ("user", "assistant"):
            continue  # idle/compaction markers are eisencode-internal
        msg = Message(
            id=r["id"],
            role=r["type"],
            time_created=int(r["time_created"] or 0),
            time_updated=int(r["time_updated"] or 0),
            text=data.get("text", ""),
            model=data.get("model") or {},
            agent=data.get("agent", "build"),
        )
        for _, p in sorted(parts.get(msg.id, []), key=lambda x: x[0]):
            msg.parts.append(p)
        sess.messages.append(msg)
    return out


def _project_id(db: sqlite3.Connection, directory: str) -> str:
    row = db.execute(
        "SELECT project_id FROM project_directory WHERE directory=? ORDER BY time_created DESC LIMIT 1", (directory,)
    ).fetchone()
    if row:
        return row["project_id"]
    import hashlib

    pid = hashlib.sha1(directory.encode()).hexdigest()
    now = now_ms()
    db.execute(
        "INSERT OR IGNORE INTO project (id, worktree, vcs, name, sandboxes, commands, time_created, time_updated) "
        "VALUES (?,?,?,?,?,?,?,?)",
        (pid, directory, "none", os.path.basename(directory) or directory, "[]", "[]", now, now),
    )
    db.execute(
        "INSERT OR IGNORE INTO project_directory (project_id, directory, type, strategy, time_created) VALUES (?,?,?,?,?)",
        (pid, directory, "primary", "manual", now),
    )
    db.commit()
    return pid


def emap(model: dict | None) -> dict:
    """Map an opencode-style model ref ({providerID, modelID}) into eisencode's
    {id, providerID, variant}; an empty ref fails eisencode's decoder."""
    src = model or {}
    return {
        "id": src.get("id") or src.get("modelID") or "synced",
        "providerID": src.get("providerID") or "opencode",
        "variant": src.get("variant") or "default",
    }


def write_eisencode(db: sqlite3.Connection, sess: Session) -> int:
    """Write a session into eisencode's v2 storage. Returns rows written."""
    written = 0
    existing = db.execute("SELECT 1 FROM session_v2 WHERE id=?", (sess.id,)).fetchone()
    if existing is None:
        db.execute(
            "INSERT OR IGNORE INTO session_v2 (id, project_id, slug, directory, title, version, agent, model, time_created, time_updated) "
            "VALUES (?,?,?,?,?,?,?,?,?,?)",
            (
                sess.id,
                _project_id(db, sess.directory or os.getcwd()),
                sess.slug or "eisen-sync",
                sess.directory or os.getcwd(),
                sess.title,
                sess.version or "opencode",
                "build",
                json.dumps(emap(sess.messages[-1].model if sess.messages else None), separators=(",", ":")),
                sess.time_created,
                sess.time_updated or now_ms(),
            ),
        )
        written += 1
    for m in sess.messages:
        if db.execute("SELECT 1 FROM session_message WHERE id=?", (m.id,)).fetchone():
            continue
        latest = db.execute("SELECT max(seq) FROM session_message WHERE session_id=?", (sess.id,)).fetchone()[0]
        seq = (latest if latest is not None else -1) + 1  # seq 0 is falsy: never use `or` here
        if m.role == "user":
            data = {"time": {"created": m.time_created}, "text": m.text, "files": [], "agents": []}
        else:
            # opencode's model is {providerID, modelID}; eisencode decodes
            # {id, providerID, variant} — an empty model fails MessageDecode
            model = emap(m.model)
            data = {
                "time": {"created": m.time_created, "completed": m.time_updated or m.time_created},
                "agent": m.agent,
                "model": model,
                "content": [],
                # "stop" is the completed value both apps' decoders accept;
                # "stopped" fails eisencode's MessageDecode
                "finish": m.finish or "stop",
            }
            if m.error:
                data["error"] = m.error
            if m.tokens:
                data["tokens"] = m.tokens
                data["tokens"].pop("total", None)
                data["cost"] = m.cost
        db.execute(
            "INSERT OR IGNORE INTO session_message (id, session_id, type, seq, time_created, time_updated, data) "
            "VALUES (?,?,?,?,?,?,?)",
            (m.id, sess.id, m.role, seq, m.time_created, m.time_updated or m.time_created, json.dumps(data, separators=(",", ":"))),
        )
        written += 1
        if m.role == "assistant":
            # the fork's part decoder accepts opencode's text parts; reasoning /
            # step-start / step-finish shapes diverge and fail MessageDecode, so
            # they stay in their origin app
            keep = [p for p in m.parts if p.type == "text"]
            for i, p in enumerate(keep):
                db.execute(
                    "INSERT OR IGNORE INTO session_part (message_id, session_id, ordinal, type, call_id, time_created, time_updated, data) "
                    "VALUES (?,?,?,?,?,?,?,?)",
                    (
                        m.id,
                        sess.id,
                        i,
                        p.type,
                        p.data.get("id") if p.type in ("tool", "step") else None,
                        m.time_created,
                        m.time_updated or m.time_created,
                        json.dumps(p.data, separators=(",", ":")),
                    ),
                )
                written += 1
    db.execute(
        "UPDATE session_v2 SET time_updated=max(time_updated, ?) WHERE id=?",
        (max((m.time_updated for m in sess.messages), default=sess.time_updated), sess.id),
    )
    top = db.execute("SELECT max(seq) FROM session_message WHERE session_id=?", (sess.id,)).fetchone()[0]
    top = top if top is not None else -1
    db.execute(
        "INSERT INTO event_sequence (aggregate_id, seq, owner_id) VALUES (?,?,NULL) "
        "ON CONFLICT(aggregate_id) DO UPDATE SET seq=max(seq, excluded.seq)",
        (sess.id, top),
    )
    db.commit()
    return written


# --- indicator ----------------------------------------------------------------


def strip_badge(title: str | None) -> str:
    return BADGE.sub("", title or "").strip()


def last_activity(sess: Session) -> int:
    return max((m.time_updated for m in sess.messages), default=sess.time_updated)


def apply_indicators(edb: sqlite3.Connection, odb: sqlite3.Connection, sessions: set[str]) -> None:
    """Badge every shared session's title with the app that handled it last."""
    for sid in sessions:
        erow = edb.execute("SELECT title FROM session_v2 WHERE id=?", (sid,)).fetchone()
        orow = odb.execute("SELECT title FROM session WHERE id=?", (sid,)).fetchone()
        if erow is None or orow is None:
            continue
        e_latest = edb.execute(
            "SELECT max(time_updated) FROM session_message WHERE session_id=?", (sid,)
        ).fetchone()[0] or 0
        o_latest = odb.execute("SELECT max(time_updated) FROM message WHERE session_id=?", (sid,)).fetchone()[0] or 0
        badge = "[eisencode]" if e_latest >= o_latest else "[opencode]"
        for db, row in ((edb, erow), (odb, orow)):
            base = strip_badge(row["title"])
            want = f"{base} {badge}"
            if row["title"] != want:
                table = "session_v2" if db is edb else "session"
                db.execute(f"UPDATE {table} SET title=? WHERE id=?", (want, sid))
        edb.commit()
        odb.commit()


# --- sync ----------------------------------------------------------------------


def sync(edb: sqlite3.Connection, odb: sqlite3.Connection, direction: str = "both") -> dict[str, int]:
    e_all = read_eisencode(edb)
    o_all = read_opencode(odb)
    stats = {"eisen→opencode": 0, "opencode→eisen": 0, "sessions": 0}
    shared: set[str] = set()

    # new/updated messages flow to the side that does not have them yet
    for sid, osess in o_all.items():
        if direction == "eisen":
            continue
        esess = e_all.get(sid)
        if esess is None or {m.id for m in osess.messages} - {m.id for m in esess.messages}:
            n = write_eisencode(edb, osess)
            if n:
                stats["opencode→eisen"] += n
                stats["sessions"] += 1
        if sid in e_all:
            shared.add(sid)
    for sid, esess in e_all.items():
        if direction == "opencode":
            continue
        osess = o_all.get(sid)
        if osess is None or {m.id for m in esess.messages} - {m.id for m in osess.messages}:
            n = write_opencode(odb, esess)
            if n:
                stats["eisen→opencode"] += n
                stats["sessions"] += 1
        if sid in o_all:
            shared.add(sid)

    apply_indicators(edb, odb, shared)
    return stats


def cmd_status(edb: sqlite3.Connection, odb: sqlite3.Connection) -> None:
    e_all = read_eisencode(edb)
    o_all = read_opencode(odb)
    ids = sorted(set(e_all) | set(o_all), key=lambda s: -(last_activity(e_all.get(s) or o_all.get(s))))
    print(f"  eisencode: {EISENCODE_DB}")
    print(f"  opencode:  {OPENCODE_DB}")
    print()
    for sid in ids:
        e, o = e_all.get(sid), o_all.get(sid)
        em = len(e.messages) if e else 0
        om = len(o.messages) if o else 0
        title = strip_badge((e or o).title)
        where = "both" if e and o else ("eisencode" if e else "opencode")
        badge = "· eisencode" if e and (not o or last_activity(e) >= last_activity(o)) else "· opencode"
        print(f"  {sid[:24]}…  [{where:8}] eisen:{em:3}  open:{om:3}  {badge:12}  {title[:48]}")


def mtime(path: Path) -> float:
    best = 0.0
    for suffix in ("", "-wal", "-shm"):
        try:
            best = max(best, os.stat(str(path) + suffix).st_mtime)
        except OSError:
            pass
    return best


def cmd_watch(edb_path: Path, odb_path: Path, interval: int) -> None:
    print(f"watching eisencode + opencode (every {interval}s) — Ctrl-C to stop")
    stamp = 0.0
    while True:
        current = max(mtime(edb_path), mtime(odb_path))
        if current > stamp:
            edb, odb = connect(edb_path), connect(odb_path)
            stats = sync(edb, odb)
            if stats["sessions"]:
                print(f"{time.strftime('%H:%M:%S')} synced {stats['sessions']} session(s): {stats}")
            stamp = max(mtime(edb_path), mtime(odb_path))
            edb.close()
            odb.close()
        time.sleep(interval)


def main() -> int:
    ap = argparse.ArgumentParser(prog="eisen-sync", description="universal sessions between opencode and eisencode")
    ap.add_argument("command", choices=["sync", "import", "backfill", "status", "watch"], help="what to do")
    ap.add_argument("--eisencode", default=str(EISENCODE_DB), help="eisencode database path")
    ap.add_argument("--opencode", default=str(OPENCODE_DB), help="opencode database path")
    ap.add_argument("--interval", type=int, default=5, help="watch poll interval in seconds")
    args = ap.parse_args()

    edb_path, odb_path = Path(args.eisencode), Path(args.opencode)
    if not edb_path.exists():
        print(f"eisen-sync: no eisencode database at {edb_path}", file=sys.stderr)
        return 1
    if not odb_path.exists():
        print(f"eisen-sync: no opencode database at {odb_path}", file=sys.stderr)
        return 1
    if args.command == "watch":
        cmd_watch(edb_path, odb_path, args.interval)
        return 0

    edb, odb = connect(edb_path), connect(odb_path)
    try:
        if args.command == "status":
            cmd_status(edb, odb)
            return 0
        direction = {"sync": "both", "import": "opencode", "backfill": "eisen"}[args.command]
        stats = sync(edb, odb, direction)
        print(f"synced: {stats['sessions']} session(s) changed, {stats['opencode→eisen']} rows → eisencode, {stats['eisen→opencode']} rows → opencode")
        return 0
    finally:
        edb.close()
        odb.close()


if __name__ == "__main__":
    sys.exit(main())
