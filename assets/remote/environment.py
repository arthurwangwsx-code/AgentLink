"""AgentLink SSH worker. One JSON request via stdin, never echo payloads."""
import fcntl
import hashlib
import json
import os
import platform
import re
import shlex
import secrets
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

os.umask(0o077)
home = Path.home()
root = home / ".agentlink"
packages = {"codex": "@openai/codex", "claude": "@anthropic-ai/claude-code"}


def require(ok, reason="conflict"):
    if not ok:
        raise ValueError(reason)


def safe_dir(path, create=False, private=True):
    require(not path.is_symlink())
    if not path.exists() and create:
        path.mkdir(mode=0o700)
    if path.exists():
        s = path.stat()
        require(path.is_dir() and s.st_uid == os.getuid() and
                not s.st_mode & (0o077 if private else 0o022))


def read(path):
    require(not path.is_symlink())
    if not path.exists():
        return b""
    s = path.stat()
    require(stat.S_ISREG(s.st_mode) and s.st_uid == os.getuid()
            and s.st_nlink == 1 and s.st_size < 1048576)
    return path.read_bytes()


def write(path, data, mode=0o600):
    fd, tmp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            os.fchmod(fd, mode)
            f.flush()
            os.fsync(fd)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def run(args, timeout=15):
    return subprocess.check_output(args, stdin=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, timeout=timeout,
                                   cwd=home, text=True).strip()


def version(exe):
    if exe:
        try:
            with tempfile.TemporaryDirectory() as isolated:
                env = dict(HOME=isolated, PATH=os.environ["PATH"], CODEX_HOME=isolated,
                           CLAUDE_CONFIG_DIR=isolated, NO_COLOR="1")
                out = subprocess.check_output([exe, "--version"], env=env, cwd=isolated,
                        stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15, text=True)
                return re.search(r"\d+\.\d+\.\d+", out).group()
        except Exception:
            pass
    return ""


def switch(path, dest):
    with tempfile.TemporaryDirectory(dir=path.parent) as d:
        temp = Path(d) / "link"
        temp.symlink_to(dest)
        os.replace(temp, path)


def install(cli, action, expected):
    require(shutil.which("npm") and shutil.which("node"), "npm")
    require(shutil.disk_usage(home).free > 1024**3, "space")
    prefix = root / ("runtime-" + cli)
    safe_dir(prefix, True)
    current = prefix / "current"
    require(not current.exists() or current.is_symlink())
    package = packages[cli]
    registry = "--registry=https://registry.npmjs.org/"
    target = expected if action == "repair" and expected else "latest"
    stage = Path(tempfile.mkdtemp(dir=prefix))
    try:
        run(["npm", "install", registry, "--prefix", str(stage), "--no-audit",
             "--no-fund", "--no-save", package + "@" + target], 180)
        exe = stage / "node_modules" / ".bin" / cli
        require(version(exe), "install")
        if current.is_symlink():
            switch(prefix / "previous", current.resolve())
        switch(current, stage)
    except Exception:
        shutil.rmtree(stage)
        raise


def vault_command(storage, ref, remove=False):
    require(re.fullmatch(r"[a-f0-9]{32}", ref))
    if storage == "Keychain":
        return ["/usr/bin/security", "delete-generic-password" if remove else
                "find-generic-password", "-s", "AgentLink", "-a", ref] + ([] if remove else ["-w"])
    require(storage == "Secret Service")
    return ["/usr/bin/secret-tool", "clear" if remove else "lookup",
            "application", "AgentLink", "profile", ref]


def vault_store(storage, ref, value):
    if storage == "Keychain":
        # security interactive mode takes hex on stdin. No secret in argv.
        cmd = ["/usr/bin/security", "-i"]
        data = "add-generic-password -s AgentLink -a " + ref + " -X " + value.encode().hex() + "\n"
    else:
        cmd = ["/usr/bin/secret-tool", "store", "--label=AgentLink", "application",
               "AgentLink", "profile", ref]
        data = value
    subprocess.run(cmd, input=data, text=True, check=True, timeout=30,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    require(run(vault_command(storage, ref)) == value, "vault")


def worker(q):
    cli, name, action = q["cli"], q["name"], q["action"]
    require(cli in packages and re.fullmatch(cli + r"-[a-z0-9][a-z0-9_-]{0,39}", name))
    require(platform.system() in ("Darwin", "Linux") and
            platform.machine() in ("arm64", "aarch64", "x86_64"), "platform")
    require(not re.search(r"[\r\n]", str(home)))
    profile = root / name
    local, bins = home / ".local", home / ".local/bin"
    launcher = bins / name
    runtime = root / ("runtime-" + cli)
    managed = runtime / "current/node_modules/.bin" / cli
    shell = Path(os.environ.get("SHELL", "")).name
    rc = home / (".zshrc" if shell == "zsh" else ".bashrc")
    marker = root / ("default-" + cli)
    safe_dir(root, action != "probe")
    if action != "probe":
        lock = os.open(root, os.O_RDONLY)
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    safe_dir(runtime)
    safe_dir(profile)
    safe_dir(local, private=False)
    safe_dir(bins, private=False)
    exe = str(managed) if managed.exists() else shutil.which(cli)
    current = version(exe)
    previous = runtime / "previous"
    prior = version(previous / "node_modules/.bin" / cli) if previous.is_symlink() else ""
    original = read(rc)
    state = json.loads(read(marker) or b"{}")
    active = launcher.is_symlink() and os.readlink(launcher) == str(profile / cli)
    occupied = not active and (launcher.exists() or launcher.is_symlink())
    manifest = json.loads(read(profile / "manifest") or b"{}")
    available = ("Keychain" if platform.system() == "Darwin" and Path("/usr/bin/security").exists()
                 else "Secret Service" if Path("/usr/bin/secret-tool").exists() else "")
    old_store = manifest.get("storage", "file")
    safe_dir(profile / "home")
    def profile_hash():
        return digest(b"".join(read(profile / f) for f in (cli, "home/config.toml", "secret")))
    drift = bool(manifest and (manifest["hash"] != profile_hash() or not active))
    info = dict(vault=available, storage=old_store, os=platform.system(), arch=platform.machine(), version=current,
                exe=exe or "", managed=managed.exists(), previous=prior, npm=bool(shutil.which("npm")),
                node=version(shutil.which("node")), free=shutil.disk_usage(home).free // 10**9,
                shell=shell, rc=str(rc), path=str(launcher), installed=active,
                occupied=occupied, drift=drift, default=state.get("name", ""),
                model=manifest.get("model", ""), url=manifest.get("url", ""),
                channelRevision=manifest.get("channelRevision", 0), source=manifest.get("source", ""), home=str(home),
                profiles=sorted(p.name for p in root.glob(cli+"-*") if (p/"manifest").is_file()))
    info["revision"] = digest(json.dumps([{k:v for k,v in info.items() if k != "free"}, digest(original), state, manifest],
                                         sort_keys=True).encode())
    if action == "probe":
        return info
    require(q["revision"] == info["revision"])
    if action == "restoreRuntime":
        require(prior and previous.resolve().parent == runtime)
        active_runtime = runtime / "current"
        require(active_runtime.is_symlink() and active_runtime.resolve().parent == runtime)
        old = active_runtime.resolve()
        switch(active_runtime, previous.resolve())
        switch(previous, old)
        return {"ok": True}
    if action in ("install", "upgrade", "repair"):
        install(cli, action, current)
        return {"ok": True}
    if action == "rollback":
        require(state.get("name") == name and state["after"] == digest(original))
        backup = marker.with_suffix(".bak")
        before = read(backup)
        require(digest(before) == state["before"])
        if state["exists"]:
            write(rc, before, state["mode"])
        else:
            rc.unlink()
        marker.unlink()
        backup.unlink()
        return {"ok": True}
    require(not drift and not occupied)
    if action == "default":
        require(active and manifest and not state and shell in ("bash", "zsh"))
        # No alias expansion or rewriting existing login files.
        block = ("\n# AgentLink " + name + "\nalias " + cli + "=" +
                 shlex.quote(shlex.quote(str(launcher))) + "\n").encode()
        mode = rc.stat().st_mode & 0o777 if rc.exists() else 0o600
        require(not mode & 0o022)
        data = original + block
        write(marker.with_suffix(".bak"), original)
        write(marker, json.dumps(dict(name=name, exists=rc.exists(), mode=mode,
                                     before=digest(original), after=digest(data))).encode())
        try:
            require(read(rc) == original)
            write(rc, data, mode)
        except Exception:
            marker.unlink()
            raise
        return {"ok": True}
    require(state.get("name") != name)
    if action == "remove":
        require(active and manifest)
        if old_store != "file":
            run(vault_command(old_store, manifest["ref"], True))
        else:
            (profile / "secret").unlink()
        launcher.unlink()
        (profile / "manifest").unlink()
        (profile / cli).unlink()
        if cli == "codex":
            (profile / "home/config.toml").unlink(missing_ok=True)
        return {"ok": True}
    require(action == "apply" and current)
    storage = q.get("storage", "file")
    require((storage == "file" and q.get("fileConsent") is True) or
            (available and storage == available))
    ref = secrets.token_hex(16) if storage != "file" else ""
    require((manifest and active) or (not active and not any(
        (profile / f).exists() for f in ("secret", cli, "home/config.toml"))))
    url, model, secret = q["url"], q["model"], q["secret"]
    require(url.startswith("https://") and secret and not re.search(r"[\r\n\x00]", secret))
    require(re.fullmatch(r"[a-zA-Z0-9_.:/@+-]{1,200}", model))
    safe_dir(local, True, False)
    safe_dir(bins, True, False)
    safe_dir(profile, True)
    safe_dir(profile / "home", True)
    quote = shlex.quote
    lookup = ("/bin/cat " + quote(str(profile / "secret")) if not ref else
              shlex.join(vault_command(storage, ref)))
    script = "#!/bin/sh\nset -eu\nunset OPENAI_API_KEY ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN\n"
    if cli == "codex":
        require(q["protocol"] == "responses")
        config = ('model = ' + json.dumps(model) + '\nmodel_provider = "agentlink"\n'
                  '[model_providers.agentlink]\nname = "AgentLink"\nwire_api = "responses"\n'
                  'env_key = "AGENTLINK_API_KEY"\nbase_url = ' + json.dumps(url) + "\n")
        script += "export CODEX_HOME=" + quote(str(profile / "home")) + "\n"
        script += 'AGENTLINK_API_KEY="$(' + lookup + ')"\nexport AGENTLINK_API_KEY\n'
    else:
        require(q["protocol"] == "anthropic_messages" and url.endswith("/v1"))
        script += "export CLAUDE_CONFIG_DIR=" + quote(str(profile / "home")) + "\n"
        script += "export ANTHROPIC_BASE_URL=" + quote(url[:-3]) + "\n"
        script += "export ANTHROPIC_MODEL=" + quote(model) + "\n"
        var = "ANTHROPIC_AUTH_TOKEN" if q.get("bearer") else "ANTHROPIC_API_KEY"
        script += var + '="$(' + lookup + ')"\nexport ' + var + '\n'
    script += "exec " + quote(exe) + ' "$@"\n'
    config_file = profile / "home/config.toml"
    paths = [profile / "secret", profile / cli, profile / "manifest"]
    if cli == "codex":
        paths.append(config_file)
        require(not config_file.exists() or manifest.get("config") == digest(read(config_file)))
    saved = {p: read(p) if p.exists() else None for p in paths}
    try:
        if cli == "codex":
            write(config_file, config.encode())
        if ref:
            vault_store(storage, ref, secret)
            (profile / "secret").unlink(missing_ok=True)
        else:
            write(profile / "secret", secret.encode())
        write(profile / cli, script.encode(), 0o700)
        require(version(profile / cli) == current, "launch")
        write(profile / "manifest", json.dumps(dict(storage=storage, ref=ref, model=model, url=url, hash=profile_hash(),
              config=digest(read(config_file)) if cli=="codex" else "", channelRevision=q.get("channelRevision", 0), source=q["source"])).encode())
        if not active:
            launcher.symlink_to(profile / cli)
    except Exception:
        if ref:
            try:
                run(vault_command(storage, ref, True))
            except Exception:
                pass
        for p, data in saved.items():
            if data is None:
                p.unlink(missing_ok=True)
            else:
                write(p, data, 0o700 if p.name == cli else 0o600)
        raise
    if manifest and old_store != "file":
        run(vault_command(old_store, manifest["ref"], True))
    return {"ok": True}


try:
    print(json.dumps(worker(json.loads(sys.stdin.buffer.readline()))))
except Exception as e:
    reason = str(e) if type(e) is ValueError else ""
    print(json.dumps({"error": reason if reason in ("platform", "npm", "space",
          "conflict", "install", "launch") else "failed"}))
