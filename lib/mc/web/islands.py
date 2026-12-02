"""The spawn island: the designs to choose from, their pictures, and what the plugin gets (panel.json "island").

    Lotus' designs   data/minecraft/islands/<id>.litematic (made by scripts/make-islands.py)
    a server's own   <server>/.lotus/islands/<id>.litematic (uploaded on the Island page) – ids start with own-

The chosen one is copied to plugins/LotusBridge/islands/, where the plugin builds it from (Island.java). It builds
again when the "generation" changes: another design, another height or place, or the panel's "Build again".
"""
import hashlib
import os
import re
import threading

import conf
import litematic

_cache = {}
_lock = threading.Lock()
OWN_MAX = 8 * 1024 * 1024
MARGIN = {"platform": 48}       # the 3×3 is a start: what is built around it in creative mode is protected too


def _dirs(root, srv_dir):
    return [(os.path.join(root, "data", "minecraft", "islands"), False), (os.path.join(srv_dir, ".lotus", "islands"), True)]


def path_of(root, srv_dir, did):
    """The file of a design (or None)"""
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,63}", did or ""):
        return None
    for d, own in _dirs(root, srv_dir):
        if own != did.startswith("own-"):
            continue
        p = os.path.join(d, did + ".litematic")
        if os.path.isfile(p):
            return p
    return None


def _info(p):
    """A design's name, size and blocks – read once per change of the file"""
    st = os.stat(p)
    key = (p, st.st_mtime_ns, st.st_size)
    with _lock:
        hit = _cache.get(key)
    if hit:
        return hit
    with open(p, "rb") as f:
        data = f.read()
    try:
        d = litematic.read(data)
        info = {"name": d["name"], "size": d["size"], "blocks": d["blocks"], "count": len(d["blocks"]), "ok": True,
                "hash": hashlib.sha256(data).hexdigest()[:16], "description": _description(data)}
    except litematic.Bad as e:
        info = {"name": "", "size": [0, 0, 0], "blocks": {}, "count": 0, "ok": False, "why": str(e), "hash": "",
                "description": ""}
    with _lock:
        for k in [k for k in _cache if k[0] == p]:
            _cache.pop(k, None)
        _cache[key] = info
    return info


def _description(data):
    try:
        import gzip
        raw = gzip.decompress(data)
        r = litematic._R(raw)
        r.u(">b")
        r.text()
        root = r.tag(10)
        return str((root.get("Metadata") or {}).get("Description") or "")
    except Exception:
        return ""


def designs(root, srv_dir):
    """Every design a server can choose → [{id, name, description, size, blocks, own}]"""
    out = []
    order = ["lotus-pond", "sky-garden", "cherry-hill", "cozy-camp", "crystal-isle", "platform"]
    for d, own in _dirs(root, srv_dir):
        try:
            names = sorted(os.listdir(d))
        except OSError:
            continue
        for n in names:
            if not n.endswith(".litematic"):
                continue
            did = n[:-len(".litematic")]
            if own != did.startswith("own-") or not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,63}", did):
                continue
            info = _info(os.path.join(d, n))
            out.append({"id": did, "name": info["name"] or did, "description": info["description"], "size": info["size"],
                        "blocks": info["count"], "own": own, "ok": info["ok"], "why": info.get("why")})
    out.sort(key=lambda x: (x["own"], order.index(x["id"]) if x["id"] in order else 99, x["name"].lower()))
    return out


def picture(root, srv_dir, did):
    p = path_of(root, srv_dir, did)
    if not p:
        return None
    info = _info(p)
    if "png" not in info:
        info["png"] = litematic.picture(info["blocks"])
    return info["png"]


def slug(name):
    s = re.sub(r"[^a-z0-9]+", "-", (name or "").lower()).strip("-")[:40]
    return s or "island"


def add_own(srv_dir, name, data):
    """An uploaded .litematic → its id (own-…). Raises litematic.Bad when it is no schematic Lotus can build."""
    if len(data) > OWN_MAX:
        raise litematic.Bad("too big (more than 8 MB)")
    d = litematic.read(data)
    if d["size"][1] > 200:
        raise litematic.Bad("too tall for the sky (more than 200 blocks)")
    base = "own-" + slug(os.path.splitext(name or "")[0] or d["name"])
    folder = os.path.join(srv_dir, ".lotus", "islands")
    os.makedirs(folder, exist_ok=True)
    did, k = base, 2
    while os.path.exists(os.path.join(folder, did + ".litematic")):
        did = "%s-%d" % (base, k)
        k += 1
    tmp = os.path.join(folder, did + ".part")
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, os.path.join(folder, did + ".litematic"))
    return did


def remove_own(srv_dir, did):
    if not did.startswith("own-") or not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,63}", did):
        return False
    p = os.path.join(srv_dir, ".lotus", "islands", did + ".litematic")
    if not os.path.isfile(p):
        return False
    os.remove(p)
    return True


def values(cfg):
    return conf.section_values(cfg, "island", conf.ISLAND, conf.ISLAND_DEFAULTS)


def plugin_settings(root, srv_dir, v):
    """[island] → what the plugin reads; the chosen design goes into the plugin's folder first"""
    on = conf.yes(v["on"])
    out = {"on": on, "elytra": conf.yes(v["elytra"]), "rescue": conf.yes(v["rescue"]), "always": conf.yes(v["always"]),
           "boost": float(v["boost"]), "height": int(v["height"]), "margin": MARGIN.get(v["design"], 2)}
    if v.get("x") is not None and v.get("z") is not None:
        out["x"], out["z"] = int(v["x"]), int(v["z"])
    p = path_of(root, srv_dir, v["design"])
    if not on or not p:
        out["file"] = None
        out["generation"] = 0
        return out
    info = _info(p)
    dest_dir = os.path.join(srv_dir, "plugins", "LotusBridge", "islands")
    dest = os.path.join(dest_dir, v["design"] + ".litematic")
    try:
        with open(dest, "rb") as f:
            same = hashlib.sha256(f.read()).hexdigest()[:16] == info["hash"]
    except OSError:
        same = False
    if not same:
        os.makedirs(dest_dir, exist_ok=True)
        with open(p, "rb") as f:
            data = f.read()
        tmp = dest + ".part"
        with open(tmp, "wb") as f:
            f.write(data)
        os.replace(tmp, dest)
    out["file"] = v["design"] + ".litematic"
    key = "%s|%s|%s|%s|%s|%s" % (v["design"], info["hash"], v["height"], v.get("x"), v.get("z"), v["build"])
    out["generation"] = int(hashlib.sha256(key.encode()).hexdigest()[:7], 16)
    return out
