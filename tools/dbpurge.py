"""Purge runaway e2e junk sessions from an eisencode/opencode session DB and vacuum.

A batch of end-to-end test sessions left ~855 sessions holding 457k messages
(15-18k messages each) in a 5 GB SQLite file, which makes every session-list
query and every write crawl. Sessions with more than LIMIT messages are
machine-generated test traffic; real chat sessions never get near that.

Usage: python3 dbpurge.py <db-path> [limit]
"""
import sqlite3
import sys
import time

path = sys.argv[1]
limit = int(sys.argv[2]) if len(sys.argv) > 2 else 2000

db = sqlite3.connect(path, timeout=30)
db.execute("PRAGMA foreign_keys=ON")

print(f"== {path} ==")
print("size before: %.2f GB" % (db.execute(
    "select (page_count * page_size) / 1048576000.0 from pragma_page_count(), pragma_page_size()"
).fetchone()[0] / 1.0) if False else "")
page = db.execute("pragma page_count").fetchone()[0]
size = db.execute("pragma page_size").fetchone()[0]
print(f"size before: {page * size / 1e9:.2f} GB ({page} pages)")

row = db.execute(
    "select count(*), (select count(*) from session_message) from session_v2"
).fetchone()
print(f"sessions: {row[0]}, messages: {row[1]}")

junk = db.execute(
    """select s.id, coalesce(s.title, '(no title)'), count(m.id) c
       from session_v2 s join session_message m on m.session_id = s.id
       group by s.id having c > ? order by c desc""",
    (limit,),
).fetchall()
print(f"junk sessions (>{limit} messages): {len(junk)}")
for sid, title, c in junk[:20]:
    print(f"  {c:7d}  {sid}  {title[:60]}")
if len(junk) > 20:
    print(f"  ... and {len(junk) - 20} more")

with open("/tmp/eisen-junk-sessions.txt", "w") as f:
    for sid, title, c in junk:
        f.write(f"{sid}\t{c}\t{title}\n")
print("manifest: /tmp/eisen-junk-sessions.txt")

if not junk:
    print("nothing to purge")
else:
    ids = [sid for sid, _, _ in junk]
    marks = ",".join("?" * len(ids))

    # Column that links each table to a session, explicit deletes first so
    # nothing without a cascade can hold a session back.
    refs = {
        "event": "aggregate_id",
        "event_sequence": "aggregate_id",
        "session_inbox": "session_id",
        "session_message": "session_id",
        "session_part": "session_id",
        "blob_ref": "session_id",
        "instruction_entry": "session_id",
        "instruction_state": "session_id",
    }
    for table, col in refs.items():
        try:
            cur = db.execute(f"delete from {table} where {col} in ({marks})", ids)
            print(f"  deleted {cur.rowcount:7d} from {table}")
        except sqlite3.Error as e:
            print(f"  SKIP {table}: {e}")

    cur = db.execute(f"delete from session_v2 where id in ({marks})", ids)
    print(f"  deleted {cur.rowcount:7d} from session_v2")
    db.commit()

row = db.execute(
    "select count(*), (select count(*) from session_message) from session_v2"
).fetchone()
print(f"sessions after purge: {row[0]}, messages: {row[1]}")

print("wal checkpoint...")
print(db.execute("PRAGMA wal_checkpoint(TRUNCATE)").fetchone())

print("vacuum (this rewrites the file; give it minutes)...")
t0 = time.time()
db.execute("VACUUM")
db.close()
print(f"vacuum done in {time.time() - t0:.0f}s")

db = sqlite3.connect(path)
page = db.execute("pragma page_count").fetchone()[0]
size = db.execute("pragma page_size").fetchone()[0]
print(f"size after: {page * size / 1e9:.2f} GB ({page} pages)")
integrity = db.execute("PRAGMA integrity_check").fetchone()[0]
print(f"integrity: {integrity}")
db.close()
