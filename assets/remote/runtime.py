"""AgentLink v2. Per-connection ACP bridge with durable, ordered subscriptions."""
import fcntl
import hashlib
import json
import os
import select
import signal
import sqlite3
import subprocess
import sys
import time
import uuid
from pathlib import Path

os.umask(0o077)
root = Path.home() / ".agentlink-acp"
root.mkdir(mode=0o700, exist_ok=True)
if root.is_symlink() or root.stat().st_uid != os.getuid() or root.stat().st_mode & 0o077:
    raise PermissionError("unsafe-directory")
if sys.argv[1] == "serve":
    pid = os.fork()
    if pid:
        os.close(1)
        sys.exit(os.waitpid(pid, 0)[1] != 0)
    os.setsid()
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
db = sqlite3.connect(root / "runtime.db", timeout=4)
db.executescript("""
PRAGMA journal_mode=WAL;
CREATE TABLE IF NOT EXISTS sessions(
 scope TEXT, sid TEXT, owner TEXT, epoch INTEGER, running INTEGER, updated INTEGER,
 PRIMARY KEY(scope,sid));
CREATE TABLE IF NOT EXISTS providers(scope TEXT,sid TEXT,kind TEXT,PRIMARY KEY(scope,sid));
CREATE TABLE IF NOT EXISTS locations(scope TEXT,sid TEXT,cwd TEXT,PRIMARY KEY(scope,sid));
CREATE TABLE IF NOT EXISTS events(
 scope TEXT,sid TEXT,seq INTEGER PRIMARY KEY AUTOINCREMENT,body TEXT);
CREATE INDEX IF NOT EXISTS replay ON events(scope,sid,seq);
CREATE TABLE IF NOT EXISTS requests(scope TEXT,sid TEXT,nonce TEXT,PRIMARY KEY(scope,sid,nonce));
CREATE TABLE IF NOT EXISTS inbox(scope TEXT,sid TEXT,epoch INTEGER,body TEXT);
CREATE TABLE IF NOT EXISTS pending(scope TEXT,sid TEXT,k TEXT,body TEXT,expires REAL,PRIMARY KEY(scope,sid,k));
""")
if sys.argv[1] == "health":
    with db:
        db.execute("DELETE FROM events WHERE (scope,sid) IN (SELECT scope,sid FROM sessions WHERE running=0 AND updated<?)", (int(time.time())-604800,))
        page_size = db.execute("PRAGMA page_size").fetchone()[0]
        used = db.execute("PRAGMA page_count").fetchone()[0] - db.execute("PRAGMA freelist_count").fetchone()[0]
        if page_size * used > 512*1024*1024:
            db.execute("DELETE FROM events WHERE (scope,sid) IN (SELECT scope,sid FROM sessions JOIN events USING(scope,sid) WHERE running=0 GROUP BY scope,sid ORDER BY updated LIMIT 100)")
    print(json.dumps(dict(protocol=2, capabilities=["subscribe","takeover","approval","catalog"],
                          bytes=(root/"runtime.db").stat().st_size)))
    sys.exit()

scope, client = sys.argv[2:4]
sid = ""
epoch = cursor = 0
active = following = False
lock = prompt = loading = None
calls = {}
waiting = {}
online = True
strict = sys.argv[4:5] == ["deny"]


def dump(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def query(sql, *args):
    return db.execute(sql, (scope, sid, *args))


def state():
    return query("SELECT owner,epoch,running FROM sessions WHERE scope=? AND sid=?").fetchone()


def register(cwd=None):
    with db:
        query("INSERT OR IGNORE INTO locations VALUES(?,?,?)",cwd or os.getcwd())
        query("INSERT OR IGNORE INTO sessions VALUES(?,?,?,1,0,?)", client, int(time.time()))


def claim(expected):
    with db:
        query("UPDATE sessions SET owner=?3,epoch=epoch+1 WHERE scope=?1 AND sid=?2 AND epoch=?4",
              client, expected)


if sys.argv[1] == "catalog":
    print(dump([dict(id=s, running=bool(r), updated=t,cwd=c,provider=k) for s,r,t,c,k in db.execute(
        "SELECT sid,running,updated,cwd,kind FROM sessions LEFT JOIN locations USING(scope,sid) LEFT JOIN providers USING(scope,sid) WHERE scope=? ORDER BY updated DESC", (scope,))]))
    sys.exit()
if sys.argv[1] == "control":
    sid, op, expected = sys.argv[5:8]
    register(sys.argv[9] if len(sys.argv)>9 else None)
    if len(sys.argv)>8:
        with db:
            query("INSERT OR IGNORE INTO providers VALUES(?,?,?)", sys.argv[8])
    if op == "takeover":
        claim(int(expected))
    owner, generation, _ = state()
    print(dump(dict(control=owner == client, epoch=generation)))
    sys.exit()

agent = subprocess.Popen(sys.argv[5:], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL)
out = agent.stdout.fileno()
buffers = {0: b"", out: b""}
os.set_blocking(1, False)


def emit(obj):
    global online
    if online:
        try:
            # Bound backpressure from a suspended phone. A stalled SSH
            # stream may disappear, but must never stall the agent forever.
            data = memoryview((dump(obj) + "\n").encode())
            while data:
                try:
                    data = data[os.write(1, data):]
                except BlockingIOError:
                    if not select.select([], [1], [], 3)[1]:
                        raise TimeoutError()
        except OSError:
            online = False
            buffers.pop(0, None)
            os.close(1)


def forward(obj):
    agent.stdin.write((dump(obj) + "\n").encode())
    agent.stdin.flush()


def notice(method, **args):
    emit(dict(jsonrpc="2.0", method="agentlink/"+method, params=dict(sessionId=sid, **args)))


def reply(key, **result):
    emit(dict(jsonrpc="2.0", id=key, result=result))


def deny(key):
    if key is not None:
        emit(dict(jsonrpc="2.0", id=key, error=dict(code=-32001, message="unavailable")))


def journal(frame):
    global cursor
    cursor = query("INSERT INTO events(scope,sid,body) VALUES(?,?,?)", dump(frame)).lastrowid
    frame["agentLinkSeq"] = cursor


def enriched_history(frames):
    # Recover details omitted by session/load only on the same ordinal and text.
    # Keep native text authoritative, including edits and repeated prompts.
    def groups(stream):
        group = []
        for frame in stream:
            update = frame["params"]["update"]
            if update.get("sessionUpdate") == "user_message_chunk":
                yield group
                group = []
            group.append(frame)
        yield group

    def prompt_key(group):
        if group:
            return group[0]["params"]["update"].get("content", {}).get("text")

    def detail(frame):
        u = frame["params"]["update"]
        kind = u.get("sessionUpdate")
        if kind in ("plan", "agentlink_usage"):
            return kind
        if kind in ("tool_call", "tool_call_update") and u.get("toolCallId"):
            if any(c.get("type") in ("diff", "content") for c in u.get("content") or [] if isinstance(c, dict)):
                return ("tool", u["toolCallId"])
        if kind == "agent_message_chunk":
            c = u.get("content") or {}
            if c.get("type") == "resource_link":
                return ("resource", c.get("uri"))

    prior = groups(json.loads(row[0]) for row in query(
        "SELECT body FROM events WHERE scope=? AND sid=? ORDER BY seq"))
    for index, group in enumerate(groups(frames)):
        previous = next(prior, [])
        yield from group
        if not index or not prompt_key(group) or prompt_key(previous) != prompt_key(group):
            continue
        known = {detail(item) for item in group}
        for item in previous:
            key = detail(item)
            if key and key not in known:
                yield item


def replay(after):
    global cursor
    cursor = after
    for seq, body in query("SELECT seq,body FROM events WHERE scope=? AND sid=? AND seq>? ORDER BY seq", after):
        frame = json.loads(body)
        frame["agentLinkSeq"] = cursor = seq
        emit(frame)


def acquire():
    global lock
    if lock is not None:
        return False
    handle = os.open(root / hashlib.sha256(sid.encode()).hexdigest(),
                     os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.close(handle)
        return False
    lock = handle
    return True


def release():
    global lock
    os.close(lock)
    lock = None


def ownership(force=False):
    global epoch
    owner, version, running = state()
    if force or version != epoch:
        epoch = version
        waiting.clear()
        notice("control", control=owner == client, epoch=epoch)
    return owner == client, running


def interaction(obj):
    key = obj.get("id")
    if obj.get("method") == "session/cancel":
        forward(obj)
    elif key is not None:
        with db:
            removed = query("DELETE FROM pending WHERE scope=? AND sid=? AND k=? AND expires>?",
                            dump(key), time.time()).rowcount
        if removed:
            forward(obj)


def incoming(frame):
    global sid, prompt, loading, active, following, cursor
    method, key = frame.get("method"), frame.get("id")
    params = frame.get("params", {})
    if method == "session/load":
        requested = params["sessionId"]
        if (sid and sid != requested) or loading is not None:
            return deny(key)
        sid = requested
        register(params.get("cwd"))
        owner, running = ownership(True)
        if active or not acquire():
            following = not active
            replay(0)
            reply(key, sessionId=sid, agentLinkBusy=True, stream=True, cursor=cursor)
            return
        following = False
        loading = key
        with db:
            query("UPDATE sessions SET running=0 WHERE scope=? AND sid=?")
            query("DELETE FROM pending WHERE scope=? AND sid=?")
        calls[key] = method
        forward(frame)
        return
    if method in ("initialize", "session/list") or (method == "session/new" and not sid):
        calls[key] = params if method == "session/new" else method
        forward(frame)
        return
    if not sid or params.get("sessionId", sid) != sid:
        return deny(key)
    if method == "agentlink/takeover":
        claim(params["epoch"])
        owner, _ = ownership(True)
        return reply(key, control=owner)
    version = frame.pop("agentLinkEpoch", None)
    if not ownership()[0] or version != epoch:
        return deny(key)
    if not method or method == "session/cancel":
        if active:
            interaction(frame)
        elif following:
            with db:
                query("INSERT INTO inbox VALUES(?,?,?,?)", epoch, dump(frame))
        return
    if following or active:
        return deny(key)
    if method == "session/prompt":
        if not acquire():
            return deny(key)
        nonce = frame.pop("agentLinkRequest", None)
        with db:
            db.execute("BEGIN IMMEDIATE")
            if not nonce or state()[:2] != (client, version) or not query(
                    "INSERT OR IGNORE INTO requests VALUES(?,?,?)", nonce).rowcount:
                release()
                return deny(key)
            query("UPDATE sessions SET running=1,updated=?3 WHERE scope=?1 AND sid=?2",int(time.time()))
            query("DELETE FROM inbox WHERE scope=? AND sid=?")
            for part in params["prompt"]:
                if part["type"] == "text":
                    journal(dict(jsonrpc="2.0",method="session/update",params=dict(
                        sessionId=sid,update=dict(sessionUpdate="user_message_chunk",content=part))))
        prompt, active = key, True
        forward(frame)
        notice("forwarded", cursor=cursor)
        return
    forward(frame)


def outgoing(frame):
    global sid, loading, prompt, active, cursor
    method, key = frame.get("method"), frame.get("id")
    if method == "session/request_permission":
        if strict or not active:
            forward(dict(jsonrpc="2.0",id=key,result=dict(outcome=dict(outcome="cancelled"))))
        else:
            with db:
                query("INSERT OR REPLACE INTO pending VALUES(?,?,?,?,?)",dump(key),dump(frame),time.time()+1800)
        return
    if method == "session/update" and frame["params"].get("sessionId") == sid:
        if loading is not None:
            history.append(frame)
            return
        elif active:
            with db:
                journal(frame)
        emit(frame)
        return
    if not method:
        call = calls.pop(key, None)
        res = frame.get("result")
        if call == "initialize" and res:
            res["agentLinkProtocol"] = 2
        if isinstance(call, dict) and res:
            sid = res["sessionId"]
            register(call.get("cwd"))
            ownership(True)
        if loading is not None and key == loading:
            if res is not None and res.get("sessionId",sid)==sid:
                merged = list(enriched_history(history))
                with db:
                    query("DELETE FROM events WHERE scope=? AND sid=?")
                    cursor = 0
                    for item in merged:
                        journal(item)
                for item in merged:
                    emit(item)
                res.update(stream=True,cursor=cursor)
            history.clear()
            loading = None
            release()
        if prompt is not None and key == prompt:
            with db:
                if isinstance(res, dict) and isinstance(res.get("usage"), dict):
                    journal(dict(jsonrpc="2.0", method="session/update", params=dict(
                        sessionId=sid, update=dict(sessionUpdate="agentlink_usage", usage=res["usage"]))))
                query("UPDATE sessions SET running=0,updated=?3 WHERE scope=?1 AND sid=?2",int(time.time()))
                query("DELETE FROM pending WHERE scope=? AND sid=?")
            prompt,active = None,False
            release()
    emit(frame)


def tick():
    global following
    owner, running = ownership()
    if active:
        for rowid, version, body in list(query("SELECT rowid,epoch,body FROM inbox WHERE scope=? AND sid=?")):
            with db:
                db.execute("DELETE FROM inbox WHERE rowid=?", (rowid,))
            if version == epoch:
                interaction(json.loads(body))
    if not active and not following and loading is None and running:
        following=True
        notice("refresh")
        return
    if following:
        if not running or acquire():
            if lock is not None:
                release()
            following = False
            replay(cursor)
            notice("refresh")
        else:
            replay(cursor)
    current = set()
    for k,body,expires in list(query("SELECT k,body,expires FROM pending WHERE scope=? AND sid=?")):
        if active and time.time()>=expires:
            with db:
                query("DELETE FROM pending WHERE scope=? AND sid=? AND k=?", k)
            forward(dict(jsonrpc="2.0",id=json.loads(k),result=dict(outcome=dict(outcome="cancelled"))))
        elif owner and online:
            current.add(k)
            if k not in waiting:
                emit(json.loads(body))
                waiting[k] = True
    for k in set(waiting)-current:
        notice("resolved", key=json.loads(k))
        del waiting[k]


history = []
try:
    while online or active:
        for fd in select.select(list(buffers), [], [], .15 if sid else 60)[0]:
            try:
                data = os.read(fd, 65536)
            except OSError:
                data = b""
            if not data:
                if fd == out:
                    sys.exit(0)
                buffers.pop(0,None)
                online = False
                continue
            lines = (buffers[fd]+data).split(b"\n")
            buffers[fd] = lines.pop()
            if len(buffers[fd])>32000000:
                raise ValueError("frame size")
            for line in lines:
                (incoming if fd==0 else outgoing)(json.loads(line))
        if sid and (active or online):
            tick()
finally:
    agent.stdin.close()
    try:
        agent.wait(timeout=5)
    except subprocess.TimeoutExpired:
        agent.terminate()
