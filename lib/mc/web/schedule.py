"""Restarts and updates at a time, with a countdown – and the big announcements that come again and again.

A planned restart shows in the leaderboard as a countdown, players read warnings in the chat (10 minutes, 5, 1,
30 seconds, 10 by default) and see the last five seconds as big numbers in the middle of the screen. The Lotus
plugin draws all of that; a server without it (Vanilla, Fabric) gets the same words and numbers through
Minecraft's own /tellraw and /title. At zero the panel stops the server, puts in what waits (plugins, mods, a
newer server build for an update) and starts it again.
"""
import json
import os
import time
import uuid as uuidlib

import conf
import mctext

WHAT = ("restart", "update", "stop")
WARN = [600, 300, 60, 30, 10]
LABEL = {"restart": "Restart", "update": "Update", "stop": "Stop"}


def load(srv):
    try:
        with open(os.path.join(srv.s, "schedule.json"), encoding="utf-8") as f:
            d = json.load(f)
        return [p for p in d if isinstance(p, dict) and p.get("what") in WHAT and isinstance(p.get("at"), (int, float))]
    except (OSError, ValueError):
        return []


def save(srv, plans):
    os.makedirs(srv.s, exist_ok=True)
    tmp = os.path.join(srv.s, "schedule.json.part")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(plans, f, indent=1)
    os.replace(tmp, os.path.join(srv.s, "schedule.json"))


def plan(srv, what, at, by="panel"):
    if what not in WHAT:
        raise ValueError("what")
    plans = [p for p in load(srv) if p["at"] > time.time() - 5]
    p = {"id": uuidlib.uuid4().hex[:8], "what": what, "at": int(at), "by": by}
    plans.append(p)
    plans.sort(key=lambda x: x["at"])
    save(srv, plans)
    return p


def cancel(srv, pid=None):
    plans = load(srv)
    keep = [p for p in plans if pid and p["id"] != pid]
    save(srv, keep)
    return len(plans) - len(keep)


def warnings(cfg):
    w = cfg.get("schedule", "warn") if cfg else None
    if not w:
        return WARN
    out = sorted({d for d in (conf.duration(x) for x in w.replace(",", " ").split()) if d and d <= 3600}, reverse=True)
    return out or WARN


def daily(cfg, now):
    """The next restart of [schedule] restart = 04:00 → epoch, or None."""
    r = cfg.get("schedule", "restart") if cfg else None
    hm = conf.clock(r) if r else None
    if not hm:
        return None
    t = time.localtime(now)
    at = time.mktime((t.tm_year, t.tm_mon, t.tm_mday, hm[0], hm[1], 0, 0, 0, -1))
    # today's, until a minute after it (so it can still go off), then tomorrow's
    if at <= now - 60:
        at = time.mktime((t.tm_year, t.tm_mon, t.tm_mday + 1, hm[0], hm[1], 0, 0, 0, -1))
    return int(at)


def upcoming(srv, cfg, now=None, done=()):
    """What comes: the planned ones and the daily one, soonest first."""
    now = now or time.time()
    out = [dict(p) for p in load(srv) if p["at"] > now - 60]
    d = daily(cfg, now)
    if d and ("daily", d) in done:
        d = daily(cfg, d + 61)
    if d and not any(abs(p["at"] - d) < 90 for p in out):
        upd = conf.yes(cfg.get("schedule", "update", "off")) if cfg else False
        out.append({"id": "daily", "what": "update" if upd else "restart", "at": d, "by": "daily"})
    out.sort(key=lambda p: p["at"])
    return out


class Clock:
    """Called every second by the panel for each server."""

    def __init__(self, panel):
        self.panel = panel
        self.sent = {}       # server id → set of (plan id, second) already said
        self.ann_at = {}     # server id → when the last announcement went out
        self.ann_i = {}

    def tick(self, srv, cfg):
        now = time.time()
        plans = upcoming(srv, cfg, now, self.sent.get(srv.id, ()))
        nxt = plans[0] if plans else None
        warn = warnings(cfg)
        lead = max(warn) if warn else 600
        cd = None
        if nxt and srv.running() and srv.state != "stopping":
            left = nxt["at"] - now
            if left <= lead:
                cd = {"until": int(nxt["at"] * 1000), "label": LABEL[nxt["what"]], "what": nxt["what"],
                      "warn": warn, "id": nxt["id"]}
                if not srv.has_plugin():
                    self.vanilla(srv, nxt, left, warn)
            if left <= 0:
                self.fire(srv, nxt)
                cd = None
        elif nxt and nxt["at"] <= now and not srv.running():
            # it was not running at that time: an update is put in now, a restart has nothing to do
            if nxt["what"] == "update" and nxt["id"] != "daily":
                self.panel.update_now(srv)
            self.done(srv, nxt)
        srv.countdown = cd
        self.announcements(srv, cfg, now)
        return cd

    def fire(self, srv, p):
        self.done(srv, p)
        self.panel.log("Planned %s of %s" % (p["what"], srv.id))
        if p["what"] == "stop":
            srv.stop()
        elif p["what"] == "update":
            srv.stop(then="update")
        else:
            srv.stop(then="start")

    def done(self, srv, p):
        if p["id"] == "daily":
            # the daily one is not saved – it comes again tomorrow; today's is marked as done
            self.sent.setdefault(srv.id, set()).add(("daily", int(p["at"])))
            return
        save(srv, [x for x in load(srv) if x["id"] != p["id"]])

    def vanilla(self, srv, p, left, warn):
        """Without the plugin: the warnings by /tellraw and the last five seconds by /title."""
        key = (p["id"], int(p["at"]))
        said = self.sent.setdefault(srv.id, set())
        for w in warn:
            # each warning once, also when a tick came a little late
            if w - 3 < left <= w and (key, w) not in said:
                said.add((key, w))
                what = LABEL[p["what"]].lower()
                when = "%d minute%s" % (w // 60, "" if w == 60 else "s") if w >= 60 else "%d seconds" % w
                srv.send("tellraw @a " + mctext.tojson("&8[&dLotus&8] &7The server will %s in &f%s" % (what, when)),
                         echo=False)
        sec = int(left + 0.999)
        if 1 <= sec <= 5 and (key, -sec) not in said:
            said.add((key, -sec))
            theme = self.panel.theme_hex()
            col = mctext.mix([theme["logo"], theme["salute"]], (5 - sec) / 4.0)
            srv.send("title @a times 0 25 5", echo=False)
            srv.send("title @a title " + mctext.tojson("<%s><b>%d</b>" % (col, sec)), echo=False)

    def announcements(self, srv, cfg, now):
        if not cfg or not srv.running() or srv.state != "running":
            return
        every = conf.duration(cfg.get("announcements", "every") or "")
        msgs = [m for m in cfg.all("announcements", "message") if m.strip()]
        if not every or every < 60 or not msgs or not srv.players_online():
            return
        last = self.ann_at.get(srv.id)
        if last is None:
            self.ann_at[srv.id] = now
            return
        if now - last < every:
            return
        self.ann_at[srv.id] = now
        i = self.ann_i.get(srv.id, 0) % len(msgs)
        self.ann_i[srv.id] = i + 1
        title, _, sub = msgs[i].partition("|")
        self.panel.announce(srv, title.strip(), sub.strip())
