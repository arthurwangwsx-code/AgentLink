"""One durable, user-approved read-only task per worker, no listening socket."""
import hashlib
import json
import os
import re
import signal
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time
from pathlib import Path

os.umask(0o077)
root = Path.home() / ".agentlink-jobs"
root.mkdir(mode=0o700, exist_ok=True)
if root.is_symlink() or root.stat().st_uid != os.getuid() or root.stat().st_mode & 0o077:
    raise PermissionError()
path = root / "jobs.db"
if path.is_symlink():
    raise PermissionError()
db = sqlite3.connect(path, timeout=5, isolation_level=None)
db.execute("""CREATE TABLE IF NOT EXISTS jobs
(id TEXT PRIMARY KEY, state TEXT, spec TEXT, due INTEGER, seq INTEGER, result TEXT, owner INTEGER)""")
req = json.loads(sys.stdin.buffer.readline())
key, action = req["id"], req["action"]
if not re.fullmatch("[a-z0-9-]{1,64}", key):
    raise ValueError()


def row():
    return db.execute("SELECT state,spec,due,seq,result,owner FROM jobs WHERE id=?", (key,)).fetchone()


def report():
    state, _, due, seq, result, pid = row()
    if state in ("scheduled", "running", "pausing"):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            state = "unknown"
    print(json.dumps(dict(state=state, due=due, seq=seq, result=result), ensure_ascii=False))


def verify(spec):
    exe = Path(spec["exe"])
    if not exe.is_absolute() or not re.fullmatch(r"(codex|claude)(-[a-z0-9_-]+)?", exe.name):
        raise ValueError()
    if not exe.is_file() or not os.access(exe, os.X_OK) or exe.stat().st_mode & stat.S_IWOTH:
        raise ValueError()
    if not Path(spec["cwd"]).is_absolute() or not Path(spec["cwd"]).is_dir():
        raise ValueError()
    s = exe.stat()
    return hashlib.sha256(str((exe.resolve(), s.st_ino, s.st_mtime_ns, s.st_size)).encode()).hexdigest()


def work(spec):
    pid = os.getpid()
    while True:
        state, _, due, seq, _, owner = row()
        if state == "pausing" and owner == pid:
            db.execute("UPDATE jobs SET state=\'paused\',seq=seq+1 WHERE id=? AND owner=? AND state=\'pausing\'", (key,pid))
            return
        if owner != pid or state != "scheduled":
            return
        if time.time() < due:
            time.sleep(max(0, min(5, due - time.time())))
            continue
        if not db.execute("UPDATE jobs SET state='running',seq=seq+1 WHERE id=? AND owner=? AND state='scheduled'",
                          (key, pid)).rowcount:
            return
        child = None
        try:
            if verify(spec) != spec["digest"]:
                raise ValueError()
            exe = spec["exe"]
            args = (["exec", "--ephemeral", "--sandbox", "read-only", "--skip-git-repo-check", "-"]
                    if Path(exe).name.startswith("codex") else ["-p", "--tools", "", "--output-format", "text"])
            with tempfile.TemporaryFile() as output, tempfile.TemporaryFile() as prompt:
                prompt.write(spec["task"].encode())
                prompt.seek(0)
                child = subprocess.Popen([exe, *args], stdin=prompt, stdout=output,
                                         stderr=subprocess.DEVNULL, cwd=spec["cwd"], start_new_session=True)
                end = time.monotonic() + 3600
                while child.poll() is None:
                    if row()[5] != pid or row()[0] != "running" or time.monotonic() > end or output.tell() > 2**20:
                        raise TimeoutError()
                    time.sleep(.5)
                output.seek(0)
                text = output.read(12000).decode(errors="replace")
                if child.returncode or not text.strip():
                    raise RuntimeError()
            interval = spec["interval"]
            db.execute("""UPDATE jobs SET state=?,due=?,seq=seq+1,result=?
                       WHERE id=? AND owner=? AND state='running'""",
                       ("scheduled" if interval else "completed", int(time.time())+interval,
                        text, key, pid))
        except Exception:
            if child and child.poll() is None:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                child.wait()
            db.execute("UPDATE jobs SET state=CASE WHEN state='pausing' THEN 'paused' ELSE 'blocked' END,seq=seq+1 WHERE id=? AND owner=? AND state IN ('running','pausing')", (key,pid))
            return


def start(spec):
    # Fresh interpreter, independent of the SSH session and parent's SQLite handles.
    source = job_source if "job_source" in globals() else Path(__file__).read_text()
    with tempfile.TemporaryFile() as request:
        request.write(json.dumps(dict(id=key, action="work")).encode())
        request.seek(0)
        child = subprocess.Popen([sys.executable, "-I", "-c", source], stdin=request,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 start_new_session=True)
    for _ in range(100):
        if row()[0] != "starting":
            return
        if child.poll() is not None:
            db.execute("UPDATE jobs SET state='blocked',seq=seq+1 WHERE id=? AND state='starting'", (key,))
            return
        time.sleep(.02)


if action == "work":
    if db.execute("UPDATE jobs SET owner=?,state='scheduled',seq=seq+1 WHERE id=? AND state='starting'",
                  (os.getpid(), key)).rowcount:
        work(json.loads(row()[1]))
    sys.exit(0)


if action == "submit":
    spec = req["spec"]
    if len(spec["task"].encode()) > 32000 or not (spec["interval"] == 0 or spec["interval"] >= 900):
        raise ValueError()
    spec["digest"] = verify(spec)
    if db.execute("INSERT OR IGNORE INTO jobs VALUES(?, 'starting', ?, ?, 0, '', 0)",
                  (key, json.dumps(spec), spec["due"])).rowcount:
        start(spec)
elif action in ("pause", "cancel"):
    db.execute("""UPDATE jobs SET state=CASE WHEN state='running' AND ?='pause' THEN 'pausing' ELSE ? END,seq=seq+1 WHERE id=? AND state IN
               ('scheduled','running','paused','blocked','starting')""",
               (action, "paused" if action=="pause" else "cancelled", key))
elif action == "resume":
    if db.execute("UPDATE jobs SET state='starting' WHERE id=? AND state IN ('paused','blocked')", (key,)).rowcount:
        start(json.loads(row()[1]))
report()
