"""Plugins and mods for the web panel: search Modrinth, add to a waiting list, install them all at the next start.

Like the control center (lib/mc/plugins.zsh): only projects for the server's loader (Paper, Spigot, Bukkit,
Purpur – or Fabric for mods) and its Minecraft version, only files from Modrinth's own download server, each
checked against its SHA-512 before it is kept. Required dependencies come along. What Lotus installed is noted in
.lotus/plugins.tsv (project id, slug, title, version, file, icon), the same file the terminal uses, so updates
replace the old file.

Geyser and Floodgate (Bedrock players on a Java server) are the exception to Modrinth: Floodgate's Paper build is
only on GeyserMC's own download server, so both come from there, each checked against its SHA-256. "geyser" in
[plugins] install = … (or the Bedrock card on the Plugins page) brings both.

A plugin can only be loaded when the server starts. So nothing goes into plugins/ while it runs: what you add
waits, already downloaded and checked, in .lotus/pending/ – and is moved in when the server is stopped or before
it starts again. "Install now" restarts the server for that.
"""
import hashlib
import json
import os
import re
import shutil
import time
import urllib.parse
import urllib.request
import zipfile

API = os.environ.get("LOTUS_MODRINTH_API", "https://api.modrinth.com/v2")
CDN = os.environ.get("LOTUS_MODRINTH_CDN", "https://cdn.modrinth.com/")
PLUGIN_LOADERS = ["paper", "spigot", "bukkit", "purpur"]
MOD_LOADERS = ["fabric"]
CATEGORIES = ["management", "utility", "economy", "social", "game-mechanics", "optimization", "worldgen",
              "minigame", "adventure", "magic", "mobs", "technology", "transportation", "decoration", "storage"]
FILE = re.compile(r"^[A-Za-z0-9._+ ()\[\]-]{1,120}\.jar$")
GEYSER_API = os.environ.get("LOTUS_GEYSER_API", "https://download.geysermc.org/v2")
GEYSER = [("geyser", "Geyser", "Geyser-Spigot.jar"), ("floodgate", "Floodgate", "floodgate-spigot.jar")]


def kind(srv):
    """plugins (Paper), mods (Fabric) or None (Vanilla can load neither)."""
    if srv.type in ("paper", "spigot", "purpur", "folia"):
        return "plugins"
    if srv.type in ("fabric", "quilt"):
        return "mods"
    return None


def loaders(srv):
    return MOD_LOADERS if kind(srv) == "mods" else PLUGIN_LOADERS


def folder(srv):
    return os.path.join(srv.dir, kind(srv) or "plugins")


def get_json(url, ua, timeout=15):
    req = urllib.request.Request(url, headers={"User-Agent": ua, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read(8 << 20).decode("utf-8"))


def search(srv, query, offset, category, ua):
    ls = loaders(srv)
    facets = [["categories:" + l for l in ls], ["versions:" + srv.version]]
    if kind(srv) == "mods":
        facets.append(["project_type:mod"])
        facets.append(["server_side:required", "server_side:optional"])
    if category in CATEGORIES:
        facets.append(["categories:" + category])
    q = {
        "query": query or "", "limit": "24", "offset": str(max(0, int(offset or 0))),
        "index": "relevance" if query else "downloads", "facets": json.dumps(facets),
    }
    d = get_json(API + "/search?" + urllib.parse.urlencode(q), ua)
    hits = []
    for h in d.get("hits", []):
        hits.append({
            "id": h.get("project_id"), "slug": h.get("slug"), "title": h.get("title"),
            "about": (h.get("description") or "")[:240], "downloads": h.get("downloads", 0),
            "author": h.get("author", ""), "icon": h.get("icon_url") or "",
            "categories": [c for c in h.get("display_categories", h.get("categories", [])) if c not in ls][:3],
        })
    return {"total": d.get("total_hits", 0), "hits": hits}


def pick(srv, pid, ua):
    """The newest file of a project for this server: (version, url, filename, sha512, [required project ids])."""
    q = urllib.parse.urlencode({"loaders": json.dumps(loaders(srv)), "game_versions": json.dumps([srv.version])})
    vs = get_json("%s/project/%s/version?%s" % (API, urllib.parse.quote(pid), q), ua)
    if not isinstance(vs, list) or not vs:
        return None
    rel = [v for v in vs if v.get("version_type") == "release"] or vs
    v = rel[0]
    files = v.get("files") or []
    f = next((x for x in files if x.get("primary")), files[0] if files else None)
    if not f:
        return None
    deps = [d.get("project_id") for d in v.get("dependencies", [])
            if d.get("dependency_type") == "required" and d.get("project_id")]
    return v.get("version_number", "?"), f.get("url", ""), f.get("filename", ""), \
        (f.get("hashes") or {}).get("sha512", ""), deps


def project(pid, ua):
    try:
        return get_json("%s/project/%s" % (API, urllib.parse.quote(pid)), ua)
    except Exception:
        return {}


def sha512(path):
    h = hashlib.sha512()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# ── What is installed, what waits ────────────────────────────

def mine(srv):
    """.lotus/plugins.tsv → {project id: [slug, title, version, file, icon]}"""
    out = {}
    try:
        with open(os.path.join(srv.s, "plugins.tsv"), encoding="utf-8") as f:
            for line in f:
                p = line.rstrip("\n").split("\t")
                if len(p) >= 5 and p[0]:
                    out[p[0]] = (p[1:] + [""])[:5]
    except OSError:
        pass
    return out


def mine_save(srv, m):
    os.makedirs(srv.s, exist_ok=True)
    text = "".join("\t".join([pid] + [str(x) for x in row]) + "\n" for pid, row in m.items())
    tmp = os.path.join(srv.s, "plugins.tsv.part")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, os.path.join(srv.s, "plugins.tsv"))


def pending(srv):
    """.lotus/pending.tsv → [{id, slug, title, version, file, from, icon}]"""
    out = []
    try:
        with open(os.path.join(srv.s, "pending.tsv"), encoding="utf-8") as f:
            for line in f:
                p = line.rstrip("\n").split("\t")
                if len(p) >= 6 and os.path.exists(os.path.join(srv.s, "pending", p[4])):
                    out.append({"id": p[0], "slug": p[1], "title": p[2], "version": p[3], "file": p[4],
                                "from": p[5], "icon": p[6] if len(p) > 6 else ""})
    except OSError:
        pass
    return out


def pending_save(srv, rows):
    os.makedirs(srv.s, exist_ok=True)
    text = "".join("\t".join([r["id"], r["slug"], r["title"], r["version"], r["file"], r["from"], r.get("icon", "")])
                   + "\n" for r in rows)
    tmp = os.path.join(srv.s, "pending.tsv.part")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, os.path.join(srv.s, "pending.tsv"))


def jar_info(path):
    """Name, version and kind of a .jar: ("plugin"|"mod"|None, name, version, why-not)."""
    try:
        with zipfile.ZipFile(path) as z:
            names = set(z.namelist())
            for y in ("plugin.yml", "paper-plugin.yml"):
                if y in names:
                    text = z.read(y)[:65536].decode("utf-8", "replace")
                    name = _yml(text, "name") or os.path.basename(path)[:-4]
                    return "plugin", name, _yml(text, "version") or "?", None
            if "fabric.mod.json" in names:
                try:
                    d = json.loads(z.read("fabric.mod.json")[:262144].decode("utf-8", "replace"), strict=False)
                except ValueError:
                    d = {}
                return "mod", d.get("name") or d.get("id") or os.path.basename(path)[:-4], d.get("version", "?"), None
            if "quilt.mod.json" in names:
                return "mod", os.path.basename(path)[:-4], "?", None
            if any(n.endswith("mods.toml") for n in names):
                return None, os.path.basename(path)[:-4], "?", "forge"
            return None, os.path.basename(path)[:-4], "?", "none"
    except (zipfile.BadZipFile, OSError, KeyError):
        return None, os.path.basename(path), "?", "notjar"


def _yml(text, key):
    m = re.search(r"^%s:\s*['\"]?([^'\"\r\n#]+?)['\"]?\s*(#.*)?$" % key, text, re.M)
    return m.group(1).strip() if m else None


def installed(srv):
    k = kind(srv)
    if not k:
        return []
    d = folder(srv)
    m = mine(srv)
    byfile = {row[3]: (pid, row) for pid, row in m.items()}
    out = []
    try:
        files = sorted(f for f in os.listdir(d) if f.endswith(".jar") and not f.startswith("."))
    except OSError:
        files = []
    for f in files:
        if f == "LotusBridge.jar":
            out.append({"file": f, "name": "Lotus", "version": "", "from": "lotus", "icon": ""})
            continue
        if f in byfile:
            pid, row = byfile[f]
            out.append({"file": f, "name": row[1], "version": row[2], "from": "geysermc" if pid.startswith("geyser:") else "modrinth", "id": pid,
                        "slug": row[0], "icon": row[4] if len(row) > 4 else ""})
            continue
        _, name, ver, _ = jar_info(os.path.join(d, f))
        out.append({"file": f, "name": name, "version": ver, "from": "own", "icon": ""})
    return out


def geyser_latest(proj, ua):
    """The newest build of Geyser or Floodgate for Paper → (version, url, file name, sha256)"""
    b = get_json("%s/projects/%s/versions/latest/builds/latest" % (GEYSER_API, proj), ua)
    dl = (b.get("downloads") or {}).get("spigot") or {}
    ver, build = str(b.get("version") or ""), str(b.get("build") or "")
    if not re.fullmatch(r"[0-9A-Za-z.+-]{1,32}", ver) or not build.isdigit() or not re.fullmatch(r"[0-9a-f]{64}", dl.get("sha256") or ""):
        raise ValueError("GeyserMC did not answer as expected")
    url = "%s/projects/%s/versions/%s/builds/%s/downloads/spigot" % (GEYSER_API, proj, ver, build)
    return "%s-b%s" % (ver, build), url, dl.get("name"), dl["sha256"]


def queue_geyser(srv, ua, which=("geyser", "floodgate")):
    """Geyser and Floodgate from GeyserMC – Bedrock players (phones, consoles, Windows) join too, Floodgate lets them
    in without a Java account → [titles added]; raises ValueError."""
    if kind(srv) != "plugins":
        raise ValueError("Geyser runs on Paper servers")
    done = []
    pdir = os.path.join(srv.s, "pending")
    os.makedirs(pdir, exist_ok=True)
    for proj, title, fallback in GEYSER:
        if proj not in which:
            continue
        ver, url, fname, want = geyser_latest(proj, ua)
        if not FILE.match(fname or "") or fname.startswith("."):
            fname = fallback
        part = os.path.join(pdir, "." + fname + ".part")
        req = urllib.request.Request(url, headers={"User-Agent": ua})
        try:
            with urllib.request.urlopen(req, timeout=180) as r, open(part, "wb") as f:
                shutil.copyfileobj(r, f, 1 << 20)
        except Exception:
            _rm(part)
            raise ValueError("%s: the download failed" % title)
        h = hashlib.sha256()
        with open(part, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        if h.hexdigest() != want:
            _rm(part)
            raise ValueError("%s: checksum mismatch – nothing was installed" % title)
        os.replace(part, os.path.join(pdir, fname))
        rows = [r for r in pending(srv) if r["id"] != "geyser:" + proj]
        rows.append({"id": "geyser:" + proj, "slug": proj, "title": title, "version": ver, "file": fname,
                     "from": "geysermc", "icon": ""})
        pending_save(srv, rows)
        done.append("%s %s" % (title, ver))
    return done


def queue(srv, pid, ua, depth=0, done=None):
    """Downloads a project (and what it needs) into .lotus/pending/ → [titles added]; raises ValueError."""
    low = (pid or "").lower()
    if low in ("geyser", "geysermc", "geyser:geyser", "floodgate", "geyser:floodgate"):
        got = queue_geyser(srv, ua, ("floodgate",) if "floodgate" in low else ("geyser", "floodgate"))
        if done is not None:
            done.extend(got)
        return got
    done = done if done is not None else []
    if not re.fullmatch(r"[A-Za-z0-9_-]{2,64}", pid or ""):
        raise ValueError("not a Modrinth project: %s" % pid)
    k = kind(srv)
    if not k:
        raise ValueError("vanilla")
    proj = project(pid, ua)
    title = proj.get("title") or pid
    slug = proj.get("slug") or pid
    pid = proj.get("id") or pid
    got = pick(srv, pid, ua)
    if not got:
        raise ValueError("%s has no version for Minecraft %s" % (title, srv.version))
    ver, url, fname, want, deps = got
    if not url.startswith(CDN):
        raise ValueError("%s: unexpected download address" % title)
    if not FILE.match(fname or "") or fname.startswith("."):
        fname = re.sub(r"[^A-Za-z0-9._-]", "-", slug) + ".jar"
    pdir = os.path.join(srv.s, "pending")
    os.makedirs(pdir, exist_ok=True)
    part = os.path.join(pdir, "." + fname + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": ua})
    try:
        with urllib.request.urlopen(req, timeout=120) as r, open(part, "wb") as f:
            shutil.copyfileobj(r, f, 1 << 20)
    except Exception:
        _rm(part)
        raise ValueError("%s: the download failed" % title)
    if want and sha512(part) != want:
        _rm(part)
        raise ValueError("%s: checksum mismatch – nothing was installed" % title)
    os.replace(part, os.path.join(pdir, fname))
    rows = [r for r in pending(srv) if r["id"] != pid]
    rows.append({"id": pid, "slug": slug, "title": title, "version": ver, "file": fname, "from": "modrinth",
                 "icon": proj.get("icon_url") or ""})
    pending_save(srv, rows)
    done.append("%s %s" % (title, ver))
    if depth < 2:
        have = set(mine(srv)) | {r["id"] for r in pending(srv)}
        for dep in deps:
            if dep not in have:
                try:
                    queue(srv, dep, ua, depth + 1, done)
                except ValueError as e:
                    done.append("! %s needs %s: %s" % (title, dep, e))
    return done


def add_upload(srv, filename, data):
    """A .jar dropped on the page → into the waiting list. → (name, why-not)"""
    k = kind(srv)
    if not k:
        return None, "vanilla"
    base = os.path.basename(str(filename or ""))
    if not base.lower().endswith(".jar"):
        return None, "notjar"
    if not FILE.match(base) or base.startswith("."):
        base = re.sub(r"[^A-Za-z0-9._-]", "-", base)[-100:]
    pdir = os.path.join(srv.s, "pending")
    os.makedirs(pdir, exist_ok=True)
    part = os.path.join(pdir, "." + base + ".part")
    with open(part, "wb") as f:
        f.write(data)
    what, name, ver, why = jar_info(part)
    want = "plugin" if k == "plugins" else "mod"
    if what != want:
        _rm(part)
        if why == "forge":
            return None, "forge"
        if what in ("plugin", "mod"):
            return None, "wrongkind:" + what
        return None, why or "none"
    os.replace(part, os.path.join(pdir, base))
    rows = [r for r in pending(srv) if r["file"] != base]
    rows.append({"id": "upload:" + base, "slug": "", "title": name, "version": ver, "file": base, "from": "upload",
                 "icon": ""})
    pending_save(srv, rows)
    return name, None


def unqueue(srv, pid):
    rows = pending(srv)
    keep = []
    for r in rows:
        if r["id"] == pid:
            _rm(os.path.join(srv.s, "pending", r["file"]))
        else:
            keep.append(r)
    pending_save(srv, keep)


def apply(srv):
    """Moves what waits into plugins/ (or mods/) – only while the server is stopped. → [titles]"""
    rows = pending(srv)
    if not rows:
        return []
    dest = folder(srv)
    os.makedirs(dest, exist_ok=True)
    m = mine(srv)
    done = []
    for r in rows:
        src = os.path.join(srv.s, "pending", r["file"])
        if r["from"] in ("modrinth", "geysermc"):
            old = m.get(r["id"])
            if old and old[3] and old[3] != r["file"] and "/" not in old[3]:
                _rm(os.path.join(dest, old[3]))
            m[r["id"]] = [r["slug"], r["title"], r["version"], r["file"], r.get("icon", "")]
        try:
            os.replace(src, os.path.join(dest, r["file"]))
            done.append("%s %s" % (r["title"], r["version"]))
        except OSError:
            continue
    mine_save(srv, m)
    pending_save(srv, [])
    return done


def remove(srv, fname):
    """Takes a plugin out (its data folder stays, so it keeps its settings if it comes back)."""
    if not FILE.match(fname or "") or fname.startswith(".") or "/" in fname or fname == "LotusBridge.jar":
        return False
    p = os.path.join(folder(srv), fname)
    if not os.path.isfile(p):
        return False
    _rm(p)
    m = mine(srv)
    for pid in [pid for pid, row in m.items() if row[3] == fname]:
        del m[pid]
    mine_save(srv, m)
    return True


def updates(srv, ua):
    """Newer versions of the plugins installed from Modrinth: [{id, title, version, newer}] (one request)."""
    m = mine(srv)
    if not m:
        return []
    hashes = {}
    out = []
    for pid, row in m.items():
        if pid.startswith("geyser:"):
            # Geyser and Floodgate: GeyserMC's newest build
            try:
                ver = geyser_latest(pid[7:], ua)[0]
                if os.path.isfile(os.path.join(folder(srv), row[3])) and ver != row[2]:
                    out.append({"id": pid, "title": row[1], "version": row[2], "newer": ver})
            except Exception:
                pass
            continue
        p = os.path.join(folder(srv), row[3])
        if os.path.isfile(p):
            hashes[sha512(p)] = pid
    if not hashes:
        return out
    body = json.dumps({"hashes": list(hashes), "algorithm": "sha512", "loaders": loaders(srv),
                       "game_versions": [srv.version]}).encode()
    req = urllib.request.Request(API + "/version_files/update", data=body, method="POST",
                                 headers={"User-Agent": ua, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            d = json.loads(r.read(4 << 20).decode("utf-8"))
    except Exception:
        return out
    for h, v in d.items():
        pid = hashes.get(h)
        if not pid or not isinstance(v, dict):
            continue
        row = m[pid]
        if v.get("version_number") and v.get("version_number") != row[2]:
            out.append({"id": pid, "title": row[1], "version": row[2], "newer": v["version_number"]})
    return out


def geyser_quick(srv):
    """Only whether Geyser is in plugins/ and its port – cheap enough for every status answer → (bool, port)"""
    try:
        there = any(f.lower().startswith("geyser") and f.endswith(".jar") for f in os.listdir(folder(srv)))
    except OSError:
        return False, 19132
    return there, (geyser_port(srv) if there else 19132)


def geyser_port(srv):
    try:
        with open(os.path.join(folder(srv), "Geyser-Spigot", "config.yml"), encoding="utf-8") as f:
            text = f.read(200000)
        m = re.search(r"^bedrock:\s*\n(?:[ \t]+.*\n|\s*\n)*?[ \t]+port:\s*(\d{2,5})", text, re.M)
        if m:
            return int(m.group(1))
    except OSError:
        pass
    return 19132


def geyser_state(srv):
    """Bedrock players: is Geyser there (or waiting), Floodgate too, and the port they join on (UDP)"""
    files = {f["file"].lower(): f for f in installed(srv)}
    waits = {r["id"] for r in pending(srv)}
    port = geyser_port(srv)
    return {"geyser": any(f.startswith("geyser") for f in files), "floodgate": any(f.startswith("floodgate") for f in files),
            "waiting": "geyser:geyser" in waits or "geyser:floodgate" in waits, "port": port}


def _rm(p):
    try:
        os.remove(p)
    except OSError:
        pass
