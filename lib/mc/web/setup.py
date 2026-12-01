"""A new Minecraft server from the web panel's setup – the same server /minecraft makes in the terminal.

Server files come only from where Minecraft and its server makers publish them, each checked before it is used:
Mojang (Vanilla, SHA-1 from Mojang), PaperMC (Paper, SHA-256 from PaperMC's API), FabricMC (Fabric: the installer
from Fabric's Maven with its SHA-256; it fetches Mojang's server and Fabric's libraries itself).
The folder gets what lib/mc/control.zsh and run.zsh expect: start.command, eula.txt, server.properties,
.lotus/server.conf – and lotus.txt with every setting.
"""
import base64
import hashlib
import json
import os
import re
import shutil
import subprocess
import urllib.request

import conf
import mctext
import servers

MOJANG = os.environ.get("LOTUS_MOJANG_META", "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")
PAPER = os.environ.get("LOTUS_PAPER_API", "https://fill.papermc.io/v3/projects/paper")
FABRIC = os.environ.get("LOTUS_FABRIC_META", "https://meta.fabricmc.net/v2")
TYPES = ("paper", "vanilla", "fabric")


def get(url, ua, timeout=20, limit=16 << 20):
    req = urllib.request.Request(url, headers={"User-Agent": ua})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read(limit)


def get_json(url, ua, timeout=20):
    return json.loads(get(url, ua, timeout).decode("utf-8"))


def versions(kind, ua):
    """The releases a server type offers, newest first."""
    if kind == "vanilla":
        d = get_json(MOJANG, ua)
        return [v["id"] for v in d.get("versions", []) if v.get("type") == "release"][:60]
    if kind == "paper":
        d = get_json(PAPER, ua)
        vs = d.get("versions", {})
        flat = []
        if isinstance(vs, dict):
            for group in vs.values():
                flat.extend(group if isinstance(group, list) else [])
        elif isinstance(vs, list):
            flat = vs
        flat = [v for v in flat if isinstance(v, str) and re.fullmatch(r"\d+(\.\d+)+", v)]
        flat.sort(key=lambda v: [int(x) for x in v.split(".")], reverse=True)
        return flat[:60]
    if kind == "fabric":
        d = get_json(FABRIC + "/versions/game", ua)
        return [v["version"] for v in d if v.get("stable") and re.fullmatch(r"\d+(\.\d+)+", v.get("version", ""))][:60]
    return []


def java_need(version, ua):
    d = get_json(MOJANG, ua)
    url = next((v["url"] for v in d.get("versions", []) if v.get("id") == version), None)
    if not url:
        return None, None
    vj = get_json(url, ua)
    return int((vj.get("javaVersion") or {}).get("majorVersion") or 21), vj


def find_java(root, major):
    """Lotus' own search for a Java (lib/platform: java_home on a Mac, the usual folders on Linux) → home or None.
    LOTUS_MC_JAVA_HOME names one to use instead (the tests do, and so can you)."""
    own = os.environ.get("LOTUS_MC_JAVA_HOME")
    if own and os.path.isfile(os.path.join(own, "bin", "java")):
        return own
    zsh = shutil.which("zsh") or "/bin/zsh"
    env = dict(os.environ, LOTUS_ROOT=root)
    env.setdefault("LOTUS_CACHE", os.path.join(os.path.expanduser("~"), ".cache", "lotus"))
    env.setdefault("LOTUS_DATA", os.path.join(os.environ.get("XDG_DATA_HOME") or
                                              os.path.join(os.path.expanduser("~"), ".local", "share"), "lotus"))
    try:
        r = subprocess.run([zsh, "-fc", 'source "$LOTUS_ROOT/lib/platform.zsh" 2>/dev/null; lotus_os_java %d && '
                            'print -r -- $REPLY' % int(major)], capture_output=True, text=True, env=env, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return None
    home = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
    return home if home and os.path.isfile(os.path.join(home, "bin", "java")) else None


def java_label(home):
    try:
        r = subprocess.run([os.path.join(home, "bin", "java"), "-version"], capture_output=True, text=True, timeout=10)
        m = re.search(r'"(\d[^"]*)"', r.stderr + r.stdout)
        return "Java " + m.group(1) if m else "Java"
    except (OSError, subprocess.SubprocessError):
        return "Java"


def download(url, path, ua, algo, want, job, label):
    """A file, checked against its checksum; the job shows how far it is."""
    req = urllib.request.Request(url, headers={"User-Agent": ua})
    h = hashlib.new(algo)
    part = path + ".part"
    with urllib.request.urlopen(req, timeout=60) as r, open(part, "wb") as f:
        total = int(r.headers.get("Content-Length") or 0)
        got = 0
        while True:
            chunk = r.read(1 << 18)
            if not chunk:
                break
            f.write(chunk)
            h.update(chunk)
            got += len(chunk)
            job.progress(label, got / total if total else None)
    if want and h.hexdigest().lower() != want.lower():
        os.remove(part)
        raise ValueError("checksum")
    os.replace(part, path)


def folder_name(name):
    n = re.sub(r"[^A-Za-z0-9._-]+", "-", str(name or "").strip()).strip("-.")[:48]
    return n or None


def create(panel, job, req):
    """The whole setup as one job: req = {name, text (lotus.txt), eula, icon (PNG, base64), start}."""
    ua = panel.ua
    cfg = conf.Config.parse(req.get("text", ""))
    kind = (cfg.get("server", "type") or "paper").lower()
    if kind not in TYPES:
        raise ValueError("type")
    version = (cfg.get("server", "version") or "").strip()
    name = folder_name(req.get("name") or cfg.get("server", "name") or "%s-%s" % (kind, version))
    if not name:
        raise ValueError("name")
    d = os.path.join(panel.home, name)
    if os.path.exists(d):
        raise ValueError("exists")
    mem = conf.memory(cfg.get("server", "memory") or "4G") or "4G"

    job.step("version")
    if not version:
        vs = versions(kind, ua)
        if not vs:
            raise ValueError("versions")
        version = vs[0]
    major, vj = java_need(version, ua)
    if not major:
        raise ValueError("version")

    job.step("java")
    home = find_java(panel.root, major)
    if not home:
        job.data["java"] = major
        raise ValueError("java")
    java = os.path.join(home, "bin", "java")
    job.data["javaLabel"] = java_label(home)

    os.makedirs(os.path.join(d, ".lotus"), exist_ok=True)
    try:
        job.step("download")
        jar = "server.jar"
        if kind == "vanilla":
            dl = (vj.get("downloads") or {}).get("server") or {}
            if not dl.get("url"):
                raise ValueError("noserver")
            download(dl["url"], os.path.join(d, "server.jar"), ua, "sha1", dl.get("sha1"), job, "Minecraft")
        elif kind == "paper":
            b = get_json("%s/versions/%s/builds/latest" % (PAPER, version), ua)
            dl = (b.get("downloads") or {}).get("server:default") or {}
            if not dl.get("url"):
                raise ValueError("noserver")
            download(dl["url"], os.path.join(d, "server.jar"), ua, "sha256",
                     (dl.get("checksums") or {}).get("sha256"), job, "Paper")
        else:
            inst = get_json(FABRIC + "/versions/installer", ua)
            stable = next((i for i in inst if i.get("stable")), inst[0] if inst else None)
            if not stable or not str(stable.get("url", "")).startswith("https://maven.fabricmc.net/"):
                raise ValueError("noserver")
            want = get(stable["url"] + ".sha256", ua).decode().split()[0]
            ipath = os.path.join(d, ".lotus", "fabric-installer.jar")
            download(stable["url"], ipath, ua, "sha256", want, job, "Fabric")
            job.step("fabric")
            r = subprocess.run([java, "-jar", ipath, "server", "-dir", d, "-mcversion", version, "-downloadMinecraft"],
                               capture_output=True, text=True, timeout=600)
            os.remove(ipath)
            if r.returncode != 0 or not os.path.exists(os.path.join(d, "fabric-server-launch.jar")):
                job.data["detail"] = (r.stdout + r.stderr)[-600:]
                raise ValueError("fabric")
            jar = "fabric-server-launch.jar"

        job.step("files")
        write_files(panel, d, kind, version, java, mem, jar, cfg, req)
        srv = panel.server(name, fresh=True)

        plugs = conf.names_or_slugs(cfg.get("plugins", "install", ""))
        if plugs and srv and srv.type in ("paper", "fabric"):
            import market
            for p in plugs:
                job.step("plugins", p)
                try:
                    market.queue(srv, p, ua)
                except Exception as e:
                    job.note("%s: %s" % (p, e))
            market.apply(srv)
        job.data["server"] = name
        if req.get("start") and req.get("eula") and srv:
            job.step("start")
            srv.start()
        job.step("done")
    except BaseException:
        # nothing half-made stays behind
        shutil.rmtree(d, ignore_errors=True)
        raise


def write_files(panel, d, kind, version, java, mem, jar, cfg, req):
    with open(os.path.join(d, "eula.txt"), "w") as f:
        f.write("# Accepted in the Lotus web panel by the person who set up this server\n"
                if req.get("eula") else "# Accept the Minecraft EULA (https://aka.ms/MinecraftEULA) to start the server\n")
        f.write("eula=%s\n" % ("true" if req.get("eula") else "false"))
    props = {"server-port": cfg.get("server", "port") or "25565", "online-mode": "true", "white-list": "false"}
    for key, (prop, typ, default) in conf.WORLD.items():
        v = cfg.get("world", key)
        if v is None:
            continue
        v = conf.check_value(typ, v)
        if v is not None:
            props[prop] = conf.to_prop(prop, typ, v)
    if props.get("white-list") == "true":
        props["enforce-whitelist"] = "true"
    m1, m2 = cfg.get("look", "motd") or "", cfg.get("look", "motd2") or ""
    if m1 or m2:
        props["motd"] = mctext.legacy(m1, hexes=False) + ("\n" + mctext.legacy(m2, hexes=False) if m2 else "")
    text = "#Minecraft server properties\n# Made by Lotus – the server adds all other settings when it first starts\n"
    with open(os.path.join(d, "server.properties"), "w") as f:
        f.write(servers.props_update(text, props))
    start = ("#!%s\n# %s Stop it by typing: stop\ncd \"${0:A:h}\"\nexec \"%s\" -Xms%s -Xmx%s -jar %s nogui\n" % (
        "/bin/zsh" if os.uname().sysname == "Darwin" else "/usr/bin/env zsh",
        "Double-click to start the server." if os.uname().sysname == "Darwin" else "Run this to start the server.",
        java, mem, mem, jar))
    p = os.path.join(d, "start.command")
    with open(p, "w") as f:
        f.write(start)
    os.chmod(p, 0o755)
    with open(os.path.join(d, ".lotus", "server.conf"), "w") as f:
        f.write("type=%s\nversion=%s\n" % (kind, version))
    # the players: their UUIDs from Mojang (or the offline ones)
    online = props.get("online-mode", "true") == "true"
    for file, key, extra in (("whitelist.json", "whitelist", {}), ("ops.json", "ops", {"level": 4, "bypassesPlayerLimit": False})):
        rows = []
        for n in conf.names(cfg.get("players", key, "")):
            got = servers.mojang_uuid(n, panel.ua) if online else (servers.offline_uuid(n), n)
            if got:
                e = {"uuid": got[0], "name": got[1]}
                e.update(extra)
                rows.append(e)
        if rows:
            with open(os.path.join(d, file), "w") as f:
                f.write(json.dumps(rows, indent=2) + "\n")
    icon = req.get("icon")
    if icon:
        data = base64.b64decode(icon.split(",", 1)[-1])
        if panel.check_icon(data):
            with open(os.path.join(d, "server-icon.png"), "wb") as f:
                f.write(data)
    # lotus.txt: everything, as the panel will keep it
    c = cfg.copy()
    c.sec.pop("preset", None)
    c.set("server", "type", kind)
    c.set("server", "version", version)
    c.set("server", "memory", mem)
    c.set("server", "name", cfg.get("server", "name") or os.path.basename(d))
    c.set("plugins", "install", None)
    text = c.text()
    with open(os.path.join(d, "lotus.txt"), "w", encoding="utf-8") as f:
        f.write(text)
    with open(os.path.join(d, ".lotus", "lotus.last"), "w", encoding="utf-8") as f:
        f.write(text)
