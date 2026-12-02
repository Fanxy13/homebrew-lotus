"""World events: for a while, the overworld's new land is made differently – amplified, superflat, floating islands,
one biome, a flood, or nothing at all. They are [events] of lotus.txt:

    on = on                                        the Lotus plugin makes the overworld's new land (bukkit.yml)
    event = Mountain madness | amplified | 10m | daily 20:00 | height=1.4

The panel starts one (by hand, every day at a time, or every few hours), tells the plugin (panel.json, "event"),
announces it, and ends it on time; the plugin makes the land (lib/mc/bridge/EventGenerator.java) and shows the
players a bar with the time left. Land that was there before an event stays as it was – only new chunks change.
What runs now is kept in .lotus/event.json, so a restart of the panel does not lose it.
"""
import json
import os
import re
import time

import conf

# what each kind does, its icon in the game, and its settings (kind, default, lowest, highest)
KINDS = {
    "amplified": {"label": "Amplified", "icon": "⛰", "line": "new land is amplified",
                  "about": "Towering mountains and deep valleys, with caves, ores and trees",
                  "options": {"height": ("number", 1.0, 0.3, 2.0)}},
    "superflat": {"label": "Superflat", "icon": "▭", "line": "new land is flat",
                  "about": "Flat land at one height – grass, sand, snow or any block on top",
                  "options": {"height": ("int", 64, -50, 300), "top": ("block", "grass_block", None, None),
                              "trees": ("bool", "off", None, None)}},
    "islands": {"label": "Floating islands", "icon": "☁", "line": "new land floats in the sky",
                "about": "Islands in the sky with grass and trees – and nothing below them",
                "options": {"height": ("int", 130, 40, 280), "size": ("number", 0.5, 0.1, 0.9)}},
    "biome": {"label": "One biome", "icon": "❀", "line": "all new land is one biome",
              "about": "Minecraft's land, but everything is one biome – a cherry grove, a desert, mushroom fields …",
              "options": {"biome": ("biome", "cherry_grove", None, None)}},
    "flood": {"label": "Flood", "icon": "≈", "line": "new land is under water",
              "about": "Minecraft's land under water, up to a height – only the mountains look out",
              "options": {"level": ("int", 120, 63, 300)}},
    "void": {"label": "Void", "icon": "○", "line": "there is no new land",
             "about": "No new land at all – careful, whoever walks into it falls",
             "options": {}},
}
BIOMES = ["cherry_grove", "mushroom_fields", "desert", "badlands", "jungle", "bamboo_jungle", "snowy_plains",
          "ice_spikes", "dark_forest", "pale_garden", "flower_forest", "sunflower_plains", "savanna", "swamp",
          "mangrove_swamp", "taiga", "meadow", "birch_forest", "beach", "warm_ocean"]
BLOCKS = ["grass_block", "sand", "red_sand", "snow_block", "moss_block", "podzol", "mycelium", "stone", "gravel",
          "terracotta", "packed_ice", "end_stone"]
GENERATOR = "LotusBridge:events"


def _id(name, i):
    return "%s-%d" % (re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:32] or "event", i)


def settings(cfg):
    """[events] → ({on, announce, bar}, [events with an id])"""
    v = conf.section_values(cfg, "events", conf.EVENTS, conf.EVENTS_DEFAULTS) if cfg else dict(conf.EVENTS_DEFAULTS)
    out = []
    for i, line in enumerate(cfg.all("events", "event") if cfg else []):
        e = conf.event_line(line)
        if e:
            e["id"] = _id(e["name"], i + 1)
            out.append(e)
    return v, out


def clean_options(kind, opts):
    """Only the settings a kind has, each within its range"""
    out = {}
    for k, (typ, d, lo, hi) in KINDS.get(kind, {}).get("options", {}).items():
        v = (opts or {}).get(k)
        if v is None or v == "":
            continue
        try:
            if typ == "number":
                out[k] = "%g" % max(lo, min(hi, float(v)))
            elif typ == "int":
                out[k] = str(int(max(lo, min(hi, round(float(v))))))
            elif typ == "bool":
                out[k] = "on" if conf.yes(v) else "off"
            elif typ in ("block", "biome") and re.fullmatch(r"[a-z_]{2,40}", str(v)):
                out[k] = str(v)
        except (TypeError, ValueError):
            continue
    return out


# ── What runs now ───────────────────────────────────────────

def _path(srv):
    return os.path.join(srv.s, "event.json")


def running(srv):
    """The event that runs now (or None) – {id, name, kind, options, started, until, by}"""
    try:
        with open(_path(srv), encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return None
    run = d.get("running") if isinstance(d, dict) else None
    if isinstance(run, dict) and run.get("until", 0) > time.time():
        return run
    return None


def _state(srv):
    try:
        with open(_path(srv), encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def _save(srv, d):
    os.makedirs(srv.s, exist_ok=True)
    tmp = _path(srv) + ".part"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(d, f)
    os.replace(tmp, _path(srv))


def start(panel, srv, e, by="panel"):
    """Starts an event now (another one that runs ends first) → the running event"""
    d = _state(srv)
    now = time.time()
    run = {"id": e["id"], "name": e["name"], "kind": e["kind"], "options": clean_options(e["kind"], e.get("options")),
           "started": int(now), "until": int(now + e["seconds"]), "seconds": int(e["seconds"]), "by": by}
    d["running"] = run
    d.setdefault("last", {})[e["id"]] = int(now)
    hist = d.setdefault("history", [])
    hist.insert(0, {"id": e["id"], "name": e["name"], "kind": e["kind"], "started": int(now), "seconds": int(e["seconds"]), "by": by})
    del hist[20:]
    _save(srv, d)
    v, _ = settings(srv.cfg)
    if conf.yes(v["announce"]):
        k = KINDS[e["kind"]]
        mins = e["seconds"] // 60
        span = ("%d minutes" % mins) if mins >= 2 else ("%d seconds" % e["seconds"]) if e["seconds"] < 60 else "a minute"
        panel.announce(srv, "<gradient:#ff8ab4:#ffd27a><b>%s %s</b></gradient>" % (k["icon"], _esc(e["name"])),
                       "&7For %s, %s" % (span, k["line"]))
    panel.log("%s: event %s (%s) for %ds" % (srv.id, e["name"], e["kind"], e["seconds"]))
    panel.update_plugin(srv, force=True)
    return run


def stop(panel, srv, why="stopped"):
    """Ends the event that runs (when there is one) → True when one ended"""
    d = _state(srv)
    run = d.get("running")
    if not isinstance(run, dict):
        return False
    d["running"] = None
    for h in d.get("history", []):
        if h.get("id") == run.get("id") and h.get("started") == run.get("started"):
            h["ended"] = int(time.time())
            h["why"] = why
            break
    _save(srv, d)
    v, _ = settings(srv.cfg)
    if conf.yes(v["announce"]) and srv.running():
        panel.announce(srv, "&7%s is over" % _esc(run.get("name", "The event")), "&8New land is as always again", sound=False)
    panel.log("%s: event %s ended (%s)" % (srv.id, run.get("name"), why))
    panel.update_plugin(srv, force=True)
    return True


def history(srv):
    return _state(srv).get("history", [])


def due(e, last, now):
    """Is a planned event due now? (daily at a time: once a day from then; every …: that long after the last)"""
    w = e["when"]
    if w.startswith("daily "):
        h, m = conf.clock(w[6:])
        lt = time.localtime(now)
        at = time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday, h, m, 0, 0, 0, -1))
        return now >= at and (last is None or last < at) and now - at < 3600
    if w.startswith("every "):
        every = conf.duration(w[6:]) or 0
        return every >= 600 and last is not None and now - last >= every
    return False


def tick(panel, srv):
    """Every few seconds: end an event on time, start a planned one that is due"""
    d = _state(srv)
    run = d.get("running")
    now = time.time()
    if isinstance(run, dict) and run.get("until", 0) <= now:
        stop(panel, srv, "time")
        d = _state(srv)
        run = None
    if not srv.running() or not srv.cfg:
        return
    v, evs = settings(srv.cfg)
    if not conf.yes(v["on"]) or isinstance(d.get("running"), dict):
        return
    last = d.get("last", {})
    changed = False
    for e in evs:
        if e["when"] == "manual":
            continue
        if e["when"].startswith("every ") and e["id"] not in last:
            # a new plan counts from now
            last[e["id"]] = int(now)
            changed = True
            continue
        if due(e, last.get(e["id"]), now):
            start(panel, srv, e, "plan")
            return
    if changed:
        d["last"] = last
        _save(srv, d)


def next_start(e, last, now=None):
    """When a planned event starts next (a time, or None)"""
    now = now or time.time()
    w = e["when"]
    if w.startswith("daily "):
        h, m = conf.clock(w[6:])
        lt = time.localtime(now)
        at = time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday, h, m, 0, 0, 0, -1))
        if at <= now and last is not None and last >= at:
            at += 86400
        elif at <= now and now - at >= 3600:
            at += 86400
        return int(at)
    if w.startswith("every "):
        every = conf.duration(w[6:]) or 0
        return int((last or now) + every) if every else None
    return None


def plugin_settings(srv):
    """What the plugin needs (panel.json "event"), or None"""
    run = running(srv)
    if not run:
        return None
    v, _ = settings(srv.cfg)
    k = KINDS.get(run["kind"], {})
    return {"id": "%s-%d" % (run["id"], run["started"]), "name": run["name"], "kind": run["kind"],
            "until": int(run["until"] * 1000), "seconds": run["seconds"], "options": run.get("options") or {},
            "line": k.get("line", ""), "bar": conf.yes(v["bar"])}


def _esc(s):
    return str(s).replace("\\", "\\\\").replace("&", "\\&").replace("<", "\\<")


# ── bukkit.yml: the Lotus plugin makes the overworld's new land ──

def generator(srv_dir, world, on=None):
    """bukkit.yml's worlds: <world>: generator: – is it ours (on=None), or make it ours / take ours away → True/False.
    Raises ValueError("other:<generator>") when another plugin makes the world's land."""
    p = os.path.join(srv_dir, "bukkit.yml")
    try:
        with open(p, encoding="utf-8") as f:
            lines = f.read().split("\n")
    except OSError:
        lines = None
    w_rx = re.compile(r"^  (['\"]?)%s\1:\s*(#.*)?$" % re.escape(world))
    # where are worlds: and worlds: <world>:, and its generator line
    top = sec = gen = None
    if lines is not None:
        for i, line in enumerate(lines):
            if re.match(r"^worlds:", line):
                top = i                          # (worlds: {} is an empty one: written again below)
            elif top is not None and i > top and re.match(r"^\S", line):
                break
            elif top is not None and sec is None and w_rx.match(line):
                sec = i
            elif sec is not None:
                if re.match(r"^  \S", line):
                    break
                m = re.match(r"^    generator:\s*(.*?)\s*$", line)
                if m:
                    gen = (i, m.group(1).strip("'\""))
    ours = bool(gen and gen[1].split(":")[0] == "LotusBridge")
    if on is None:
        return ours
    if on == ours:
        return ours
    if on and gen and gen[1]:
        # another plugin makes this world's land: Lotus does not take it over
        raise ValueError("other:" + gen[1])
    if lines is None:
        lines = [""]
    if on:
        if gen:
            lines[gen[0]] = "    generator: " + GENERATOR
        elif sec is not None:
            lines.insert(sec + 1, "    generator: " + GENERATOR)
        elif top is not None:
            lines[top] = "worlds:"
            lines[top + 1:top + 1] = ["  %s:" % world, "    generator: " + GENERATOR]
        else:
            while lines and lines[-1] == "":
                lines.pop()
            lines += ["worlds:", "  %s:" % world, "    generator: " + GENERATOR, ""]
    elif gen:
        del lines[gen[0]]
    tmp = p + ".part"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    os.replace(tmp, p)
    return on
