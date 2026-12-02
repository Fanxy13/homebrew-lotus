"""The leaderboard: what every player did, from Minecraft's own statistics files (world/stats/<uuid>.json – also
for players who are offline) and, fresher, from the Lotus plugin for those online; money comes from the plugin
(Vault). Bricks of [leaderboard] become the lines of the scoreboard at the side of the screen.
"""
import json
import os
import re
import time

import conf
import mctext

LABEL = {
    "kills": ("⚔", "Kills"), "deaths": ("☠", "Deaths"), "mobkills": ("✦", "Mob kills"),
    "playtime": ("⌚", "Playtime"), "money": ("⛃", "Money"), "mined": ("⛏", "Blocks mined"),
    "jumps": ("⤴", "Jumps"), "walked": ("➹", "Walked"), "fish": ("≈", "Fish caught"),
    "damage": ("✸", "Damage dealt"), "kd": ("⚖", "K/D"), "level": ("✧", "Level"),
    "trades": ("⚘", "Trades"), "diamonds": ("◆", "Diamonds"), "placed": ("▣", "Blocks placed"),
}
CUSTOM = {
    "kills": "player_kills", "deaths": "deaths", "mobkills": "mob_kills", "jumps": "jump",
    "fish": "fish_caught", "damage": "damage_dealt", "trades": "traded_with_villager",
}


def money(v, cur):
    """An amount in the server's money: 1’234.50 ⛃ (short from a million on: 1.2M ⛃)"""
    symbol, decimals = cur[0], cur[1]
    if v >= 1e6:
        s = ("%.1fM" % (v / 1e6)).replace(".0M", "M")
    else:
        cents = int(round(v * 100))
        s = "{:,}".format(cents // 100).replace(",", "\u2019")
        if decimals and cents % 100:
            s += ".%02d" % (cents % 100)
    return s + (" " + symbol if symbol else "")


def fmt(stat, v, cur=None):
    if v is None:
        return "–"
    if stat == "money" and cur:
        return money(v, cur)
    if stat == "playtime":
        m = int(v) // 1200
        return "%dh %dm" % (m // 60, m % 60) if m >= 60 else "%dm" % m
    if stat == "walked":
        km = v / 100000.0
        return "%.1f km" % km if km >= 1 else "%d m" % int(v / 100)
    if stat == "kd":
        return "%.2f" % v
    if stat == "damage":
        return "%d" % int(v / 10)
    if stat == "money":
        if v >= 1e6:
            return "%.1fM" % (v / 1e6)
        if v >= 1e4:
            return "%.1fk" % (v / 1e3)
        return ("%.2f" % v).rstrip("0").rstrip(".")
    v = int(v)
    if v >= 100000:
        return "%.0fk" % (v / 1000.0)
    return "{:,}".format(v).replace(",", "'")


class Stats:
    """All players' numbers, read again when a file changed."""

    def __init__(self, server):
        self.srv = server
        self.cur = None             # (symbol, cents) when the server has Lotus' economy
        self.cache = {}
        self.names = {}
        self.names_at = None

    def _names(self):
        p = os.path.join(self.srv.dir, "usercache.json")
        try:
            st = os.stat(p).st_mtime_ns
        except OSError:
            st = None
        if st != self.names_at:
            self.names_at = st
            self.names = {}
            for e in self.srv.json_list("usercache.json"):
                if e.get("uuid") and e.get("name"):
                    self.names[e["uuid"]] = e["name"]
        return self.names

    def from_files(self):
        lvl = re.sub(r"[^A-Za-z0-9._ -]", "", self.srv.props_load().get("level-name", "world")) or "world"
        d = os.path.join(self.srv.dir, lvl, "stats")
        out = {}
        try:
            files = [f for f in os.listdir(d) if f.endswith(".json")]
        except OSError:
            files = []
        seen = set()
        for f in files:
            uid = f[:-5]
            seen.add(uid)
            p = os.path.join(d, f)
            try:
                mt = os.stat(p).st_mtime_ns
            except OSError:
                continue
            c = self.cache.get(uid)
            if not c or c[0] != mt:
                try:
                    with open(p, encoding="utf-8") as fh:
                        s = json.load(fh).get("stats", {})
                except (OSError, ValueError, AttributeError):
                    continue
                self.cache[uid] = (mt, digest(s))
            out[uid] = dict(self.cache[uid][1])
        for uid in list(self.cache):
            if uid not in seen:
                del self.cache[uid]
        return out

    def all(self):
        """{uuid: {"name": …, stat: number}} – files, then the plugin's numbers for those online on top."""
        names = self._names()
        data = self.from_files()
        b = self.srv.bridge or {}
        for p in b.get("players", []) or []:
            uid = p.get("uuid")
            if not uid:
                continue
            row = data.setdefault(uid, {})
            for k, v in (p.get("stats") or {}).items():
                if isinstance(v, (int, float)):
                    row[k] = v
            if "level" in p:
                row["level"] = p["level"]
            if isinstance(p.get("money"), (int, float)):
                row["money"] = p["money"]
            names[uid] = p.get("name", names.get(uid))
        for uid, m in (self.money() or {}).items():
            if isinstance(m, (int, float)) and uid in data or isinstance(m, (int, float)) and uid in names:
                data.setdefault(uid, {}).setdefault("money", m)
        for uid, row in data.items():
            row["name"] = names.get(uid) or row.get("name") or uid[:8]
            if "kills" in row or "deaths" in row:
                row["kd"] = row.get("kills", 0) / max(1, row.get("deaths", 0))
        return data

    def money(self):
        p = os.path.join(self.srv.plugin_dir(), "money.json")
        try:
            if time.time() - os.stat(p).st_mtime > 3600:
                return None
            with open(p, encoding="utf-8") as fh:
                d = json.load(fh)
            return d if isinstance(d, dict) else None
        except (OSError, ValueError):
            return None

    def has_money(self):
        b = self.srv.bridge or {}
        return bool(b.get("economy")) or self.money() is not None

    def top(self, stat, n=10, data=None):
        data = data if data is not None else self.all()
        rows = [(row.get(stat), uid, row["name"]) for uid, row in data.items()
                if isinstance(row.get(stat), (int, float)) and row.get(stat) > 0]
        rows.sort(key=lambda r: (-r[0], r[2].lower()))
        return [{"uuid": uid, "name": name, "value": v, "text": fmt(stat, v, self.cur)} for v, uid, name in rows[:n]]

    def label(self, stat):
        icon, label = LABEL.get(stat, ("•", stat))
        if stat == "money" and self.cur:
            return (self.cur[0] or icon), (self.cur[2] if len(self.cur) > 2 and self.cur[2] else label)
        return icon, label


def digest(s):
    """Minecraft's statistics of one player → the numbers the leaderboard knows."""
    def sec(name):
        return s.get("minecraft:" + name, {}) if isinstance(s.get("minecraft:" + name), dict) else {}
    custom, mined, used = sec("custom"), sec("mined"), sec("used")
    out = {}
    for k, key in CUSTOM.items():
        v = custom.get("minecraft:" + key)
        if isinstance(v, (int, float)):
            out[k] = v
    pt = custom.get("minecraft:play_time", custom.get("minecraft:play_one_minute"))
    if isinstance(pt, (int, float)):
        out["playtime"] = pt
    walked = sum(v for k, v in custom.items() if k in ("minecraft:walk_one_cm", "minecraft:sprint_one_cm",
                                                       "minecraft:crouch_one_cm", "minecraft:walk_on_water_one_cm",
                                                       "minecraft:walk_under_water_one_cm")
                 and isinstance(v, (int, float)))
    if walked:
        out["walked"] = walked
    m = sum(v for v in mined.values() if isinstance(v, (int, float)))
    if m:
        out["mined"] = m
    dia = sum(mined.get("minecraft:" + k, 0) for k in ("diamond_ore", "deepslate_diamond_ore"))
    if dia:
        out["diamonds"] = dia
    return out


def bricks(cfg):
    lines = cfg.all("leaderboard", "line") if cfg else []
    if not lines:
        lines = conf.DEFAULT_BOARD
    return [b for b in (conf.board_line(v) for v in lines) if b]


def colors(cfg, theme):
    c = (cfg.get("leaderboard", "colors") if cfg else None) or ""
    found = re.findall(r"#[0-9a-fA-F]{6}", c)
    if len(found) >= 2:
        return found[0].lower(), found[1].lower()
    if len(found) == 1:
        return found[0].lower(), found[0].lower()
    return theme.get("logo", "#f8b8d0"), theme.get("salute", "#f5d39b")


def resolve(srv, cfg, stats, theme, server_name, address):
    """The bricks → the lines for the plugin: legacy text, with {online} {max} {countdown} {mine:<stat>} {money} for it
    to fill in per player and per second, and %placeholders% for PlaceholderAPI. Top lists that take turns are one
    {"rotate": [lines, lines …], "every": 8}. → (title, lines, mine values per uuid, preview tops)"""
    a, b = colors(cfg, theme)
    data = stats.all()
    title = cfg.get("leaderboard", "title") if cfg else None
    if not title:
        title = "<gradient:%s:%s><b>%s</b></gradient>" % (a, b, _escape(server_name))
    lines = []
    used = 0
    mine_stats = set()
    tops = {}

    def top_lines(st, n, label):
        icon, name = stats.label(st)
        head = _escape(label) if label else "Top " + name.lower()
        out = [mctext.legacy("<gradient:%s:%s>%s %s</gradient>" % (a, b, icon, head))]
        rows = stats.top(st, n, data)
        tops[st] = rows
        if not rows:
            out.append(mctext.legacy("&8  nobody yet"))
        for i, r in enumerate(rows):
            out.append(mctext.legacy("&7%d. &f%s &8· <%s>%s" % (i + 1, _escape(r["name"]), b, _escape(r["text"]))))
        return out

    for br in bricks(cfg):
        if used >= 15:
            break
        k = br["kind"]
        if k == "text":
            t = br["text"].replace("{server}", _escape(server_name))
            lines.append(mctext.legacy_keep(t))
        elif k == "space":
            lines.append("")
        elif k == "top":
            stats_ = br.get("stats") or [br["stat"]]
            pages = [top_lines(st, br["count"], br.get("label") if len(stats_) == 1 else None) for st in stats_]
            if len(pages) == 1:
                lines.extend(pages[0][:15 - used])
                used += min(len(pages[0]), 15 - used)
                continue
            n = min(max(len(p) for p in pages), 15 - used)
            pages = [(p + [""] * n)[:n] for p in pages]
            lines.append({"rotate": pages, "every": 8})
            used += n
            continue
        elif k == "mine":
            st = br["stat"]
            icon, label = stats.label(st)
            label = _escape(br["label"]) if br.get("label") else label
            if st == "money" and stats.cur:
                lines.append(mctext.legacy("<%s>%s &7%s " % (a, icon, label)) + "§f{money}")
            else:
                mine_stats.add(st)
                lines.append(mctext.legacy("<%s>%s &7%s " % (a, icon, label)) + "§f{mine:%s}" % st)
        elif k == "online":
            lines.append(mctext.legacy("<%s>● &7Online " % a) + "§f{online}§8/§7{max}")
        elif k == "countdown":
            lines.append("{countdown}")
        elif k == "address":
            lines.append(mctext.legacy("&7" + _escape(address)))
        used += 1
    mine = {}
    for uid, row in data.items():
        vals = {st: fmt(st, row.get(st), stats.cur) if row.get(st) is not None else "0" for st in mine_stats}
        if vals:
            mine[uid] = vals
    return mctext.legacy(title), lines, mine, tops


def everything(stats, limit=200):
    """For PlaceholderAPI (%lotus_stat_kills%, %lotus_top_kills_1_name% …): every number of the players with the most
    playtime, and the top ten of every number → ({uuid: {stat: text}}, {stat: [[name, text] …]})"""
    data = stats.all()
    order = sorted(data.items(), key=lambda kv: -(kv[1].get("playtime") or 0))[:limit]
    per = {uid: {st: fmt(st, row.get(st), stats.cur) for st in conf.STATS if row.get(st) is not None} for uid, row in order}
    tops = {st: [[r["name"], r["text"]] for r in stats.top(st, 10, data)] for st in conf.STATS}
    return per, tops


def _escape(s):
    return str(s).replace("\\", "\\\\").replace("&", "\\&").replace("<", "\\<")
