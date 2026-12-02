"""lotus.txt – all settings of one Minecraft server in one text file, and presets in the same format.

    [section]
    key = value        # a note after the value
    # a line of notes

Keys can repeat where the order matters (line = … in [leaderboard], message = … in [announcements]).
The format is explained for people in data/minecraft/README.md – keep both in step.
"""
import os
import re

HEADER = """\
# Lotus · the settings of this Minecraft server, all in one file.
# Change them in the web panel (/mc web) or right here – the panel picks up what you write.
# [section] starts a group, key = value sets one setting, # starts a note.
# Every key is explained at https://github.com/Fanxy13/homebrew-lotus/blob/main/data/minecraft/README.md
"""

# The sections in the order they are written, each with its note
SECTIONS = [
    ("preset", "What this preset is (only in preset files)"),
    ("server", "The server itself – a new memory or port counts from the next start"),
    ("world", "The game – the same settings as server.properties"),
    ("look", "How the server looks in the server list: two lines of description (colors: &a, <gradient:#ff8ab4:#ffd27a>…)"),
    ("players", "Names, separated by commas – the panel keeps these lists up to date"),
    ("plugins", "Plugins (or mods) from Modrinth by their name there – a new one is installed with the next restart"),
    ("leaderboard", "The scoreboard at the side of the screen – one line = … per line, from top to bottom"),
    ("announcements", "Big text in the middle of every player's screen, again and again – message = title | subtitle"),
    ("schedule", "Restarts on their own, with a countdown"),
    ("economy", "Money, the shop, /pay and /sell – prices and the glitch check on the panel's Economy page"),
    ("island", "The spawn island in the sky: its design, height, protection and the spawn elytra"),
    ("events", "World events: for a while, new land is made differently – event = name | kind | how long | when | options"),
    ("welcome", "What a player sees when joining – {player} {server} {online} {money} are filled in"),
    ("chat", "The chat: plugin-messages = admins shows messages of other plugins to operators only"),
    ("dashboard", "The tiles of the panel's dashboard, in their order, each with its size: s, m or l"),
    ("panel", "The web panel"),
]

# [world] key → (server.properties key, kind, default)
WORLD = {
    "gamemode": ("gamemode", "enum:survival|creative|adventure|spectator", "survival"),
    "difficulty": ("difficulty", "enum:peaceful|easy|normal|hard", "easy"),
    "hardcore": ("hardcore", "bool", "off"),
    "pvp": ("pvp", "bool", "on"),
    "max-players": ("max-players", "int:1:500", "20"),
    "view-distance": ("view-distance", "int:3:32", "10"),
    "simulation-distance": ("simulation-distance", "int:3:32", "10"),
    "spawn-protection": ("spawn-protection", "int:0:64", "16"),
    "whitelist": ("white-list", "bool", "off"),
    "online-mode": ("online-mode", "bool", "on"),
    "allow-flight": ("allow-flight", "bool", "off"),
    "command-blocks": ("enable-command-block", "bool", "off"),
    "nether": ("allow-nether", "bool", "on"),
    "structures": ("generate-structures", "bool", "on"),
    "force-gamemode": ("force-gamemode", "bool", "off"),
    "idle-kick": ("player-idle-timeout", "int:0:1440", "0"),
    "seed": ("level-seed", "text", ""),
    "world-type": ("level-type", "enum:normal|flat|large_biomes|amplified", "normal"),
    "world-name": ("level-name", "text", "world"),
}
SERVER = {
    "port": ("server-port", "int:1:65535", "25565"),
}
BOOL_PROPS = {v[0] for v in list(WORLD.values()) + list(SERVER.values()) if v[1] == "bool"}

STATS = ["kills", "deaths", "mobkills", "playtime", "money", "mined", "jumps", "walked", "fish", "damage", "kd",
         "level", "trades", "diamonds"]
WIDGETS = ["status", "players", "tps", "memory", "cpu", "chart", "map", "console", "address", "board", "schedule",
           "announce", "plugins", "events", "world"]
DEFAULT_WIDGETS = "status m, players m, tps s, memory s, chart l, map m, console m, address s, schedule s"
DEFAULT_BOARD = ["space", "top kills 3", "space", "mine kills", "mine playtime", "online", "countdown", "space",
                 "address"]


def yes(v):
    return str(v).strip().lower() in ("on", "yes", "true", "1", "y", "an", "ja", "oui", "si", "sí")


class Config:
    """The settings as sections of (key, value) lines – the order of repeated keys is kept."""

    def __init__(self):
        self.sec = {}

    @classmethod
    def parse(cls, text):
        c = cls()
        cur = None
        for raw in str(text or "").splitlines():
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            m = re.fullmatch(r"\[([A-Za-z0-9_-]+)\]", line)
            if m:
                cur = m.group(1).lower()
                c.sec.setdefault(cur, [])
                continue
            if cur is None or "=" not in line:
                continue
            k, v = line.split("=", 1)
            k = k.strip().lower()
            v = _strip_note(v.strip())
            if k:
                c.sec[cur].append((k, v))
        return c

    def get(self, sec, key, default=None):
        for k, v in reversed(self.sec.get(sec, [])):
            if k == key:
                return v
        return default

    def all(self, sec, key):
        return [v for k, v in self.sec.get(sec, []) if k == key]

    def set(self, sec, key, value):
        """One value for a key (it replaces all of them); None removes the key."""
        lines = self.sec.setdefault(sec, [])
        at = next((i for i, (k, _) in enumerate(lines) if k == key), None)
        lines[:] = [(k, v) for k, v in lines if k != key]
        if value is None:
            return
        value = str(value).replace("\n", " ").strip()
        if at is None or at > len(lines):
            lines.append((key, value))
        else:
            lines.insert(at, (key, value))

    def set_all(self, sec, key, values):
        lines = self.sec.setdefault(sec, [])
        at = next((i for i, (k, _) in enumerate(lines) if k == key), len(lines))
        rest = [(k, v) for k, v in lines if k != key]
        at = min(at, len(rest))
        lines[:] = rest[:at] + [(key, str(v).replace("\n", " ").strip()) for v in values] + rest[at:]

    def section(self, sec):
        return list(self.sec.get(sec, []))

    def copy(self):
        c = Config()
        c.sec = {k: list(v) for k, v in self.sec.items()}
        return c

    def text(self, header=HEADER):
        out = [header.rstrip("\n"), ""]
        names = [s for s, _ in SECTIONS] + [s for s in self.sec if s not in dict(SECTIONS)]
        notes = dict(SECTIONS)
        for s in names:
            lines = self.sec.get(s)
            if not lines:
                continue
            out.append("[%s]" % s)
            if s in notes:
                out.append("# " + notes[s])
            for k, v in lines:
                out.append("%s = %s" % (k, _keep_hash(v)))
            out.append("")
        return "\n".join(out).rstrip("\n") + "\n"


def _strip_note(v):
    """value  # note → value. A # that belongs to the value (a color: #ff8ab4, or written \\#) stays."""
    out = []
    i = 0
    while i < len(v):
        c = v[i]
        if c == "\\" and i + 1 < len(v) and v[i + 1] == "#":
            out.append("#")
            i += 2
            continue
        if c == "#" and (i == 0 or v[i - 1] in " \t") and not re.match(r"#[0-9a-fA-F]{6}\b", v[i:]):
            break
        out.append(c)
        i += 1
    return "".join(out).strip()


def _keep_hash(v):
    """A # that would start a note when the file is read again is written \\#."""
    return re.sub(r"(^|(?<=[ \t]))#(?![0-9a-fA-F]{6}\b)", r"\\#", v)


def names(v):
    return [n for n in (x.strip() for x in re.split(r"[,\s]+", v or "")) if re.fullmatch(r"[A-Za-z0-9_.]{1,16}", n)]


def names_or_slugs(v):
    """Modrinth projects by their name there (the slug) or id: essentialsx, luckperms …"""
    return [n for n in (x.strip().lower() for x in re.split(r"[,\s]+", v or "")) if re.fullmatch(r"[a-z0-9_-]{2,64}", n)]


def check_value(kind, v):
    """A value for a key of [world]: cleaned, or None when it is not one."""
    v = str(v).strip()
    if kind == "bool":
        low = v.lower()
        if low in ("on", "yes", "true", "1", "y"):
            return "on"
        if low in ("off", "no", "false", "0", "n"):
            return "off"
        return None
    if kind.startswith("int:"):
        _, lo, hi = kind.split(":")
        try:
            n = int(float(v))
        except ValueError:
            return None
        return str(max(int(lo), min(int(hi), n)))
    if kind.startswith("enum:"):
        opts = kind[5:].split("|")
        low = v.lower().replace("minecraft:", "").replace(" ", "_")
        return low if low in opts else None
    return v.replace("\n", " ")


def to_prop(key, kind, v):
    """[world] value → server.properties value."""
    if kind == "bool":
        return "true" if v == "on" else "false"
    if key == "level-type":
        return "minecraft:" + v
    return v


def from_prop(kind, v):
    if kind == "bool":
        return "on" if str(v).strip().lower() == "true" else "off"
    if kind.startswith("enum:"):
        return check_value(kind, v) or v
    return v


def memory(v):
    """4G, 4 GB, 4096M → "4G" / "4096M", or None."""
    m = re.fullmatch(r"\s*(\d{1,6})\s*([GgMm])?[Bb]?\s*", str(v or ""))
    if not m:
        return None
    n, u = int(m.group(1)), (m.group(2) or "G").upper()
    if u == "G" and not 1 <= n <= 256:
        return None
    if u == "M" and not 512 <= n <= 262144:
        return None
    return "%d%s" % (n, u)


def board_line(v):
    """One line = … of [leaderboard] → a brick {kind, …}, or None.

        top kills 3                    the three with the most kills
        top kills,playtime,money 5     top lists that take turns (every 8 seconds)
        top kills 3 | Best fighters    … with a heading of its own
        mine playtime | Time here      the player's own number, with its own label
        text &7Hi {player}!            text; {online} {max} {player} {ping} {money} {world} and %placeholders% of
                                       PlaceholderAPI are filled in for each player
    """
    v = str(v or "").strip()
    label = None
    if "|" in v and v.split(None, 1)[0].lower() in ("top", "mine"):
        v, _, label = v.partition("|")
        v, label = v.strip(), label.strip()[:40] or None
    w = v.split(None, 1)
    if not w:
        return None
    kind, rest = w[0].lower(), (w[1] if len(w) > 1 else "")
    if kind == "text":
        return {"kind": "text", "text": rest}
    if kind in ("space", "online", "countdown", "address"):
        return {"kind": kind}
    if kind == "top":
        p = rest.split()
        stats = [x for x in (p[0].lower().split(",") if p else []) if x]
        if not stats or any(x not in STATS for x in stats):
            return None
        n = 3
        if len(p) > 1 and p[1].isdigit():
            n = max(1, min(10, int(p[1])))
        b = {"kind": "top", "stat": stats[0], "count": n}
        if len(stats) > 1:
            b["stats"] = stats[:6]
        if label:
            b["label"] = label
        return b
    if kind == "mine":
        p = rest.split()
        if not p or p[0].lower() not in STATS:
            return None
        b = {"kind": "mine", "stat": p[0].lower()}
        if label:
            b["label"] = label
        return b
    return None


def board_text(b):
    k = b.get("kind")
    label = str(b.get("label") or "").replace("|", "/").strip()[:40]
    if k == "text":
        return "text " + str(b.get("text", ""))
    if k == "top":
        stats = [x for x in (b.get("stats") or [b.get("stat")]) if x in STATS] or ["kills"]
        return "top %s %d" % (",".join(stats[:6]), int(b.get("count") or 3)) + (" | " + label if label else "")
    if k == "mine":
        return "mine %s" % b.get("stat") + (" | " + label if label else "")
    return k


def widgets(v):
    out = []
    for part in str(v or "").split(","):
        p = part.split()
        if not p or p[0].lower() not in WIDGETS:
            continue
        size = p[1].lower() if len(p) > 1 and p[1].lower() in ("s", "m", "l") else "m"
        if p[0].lower() not in [w for w, _ in out]:
            out.append((p[0].lower(), size))
    return out


def duration(v):
    """10m, 30s, 1h, 90 → seconds (a bare number is minutes), or None."""
    m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*(s|sec|m|min|h|hr|d)?\s*", str(v or "").lower())
    if not m:
        return None
    n = float(m.group(1))
    u = m.group(2) or "m"
    return int(n * {"s": 1, "sec": 1, "m": 60, "min": 60, "h": 3600, "hr": 3600, "d": 86400}[u])


def clock(v):
    """04:00 → (4, 0), or None."""
    m = re.fullmatch(r"\s*(\d{1,2})[:.](\d{2})\s*", str(v or ""))
    if not m:
        return None
    h, mi = int(m.group(1)), int(m.group(2))
    if h > 23 or mi > 59:
        return None
    return h, mi


# [economy]: daily-limit is what one player can sell for in a day, dupe-limit the part of it for what dupers make;
# allow-dupes lets pistons, tripwire hooks and end portals duplicate again (Paper's unsupported-settings)
ECONOMY = {
    "on": "bool", "currency": "text", "symbol": "text", "decimals": "bool", "start": "money", "sell-ratio": "percent",
    "dupe-ratio": "percent", "daily-limit": "money", "dupe-limit": "money", "allow-dupes": "bool",
}
ECONOMY_DEFAULTS = {
    "on": "off", "currency": "Coins", "symbol": "⛃", "decimals": "on", "start": "1000", "sell-ratio": "30%",
    "dupe-ratio": "35%", "daily-limit": "5000", "dupe-limit": "1500", "allow-dupes": "off",
}
ISLAND = {
    "on": "bool", "design": "text", "height": "int:0:400", "elytra": "bool", "boost": "number", "rescue": "bool",
    "always": "bool", "x": "intany", "z": "intany", "build": "int:0:1000000",
}
ISLAND_DEFAULTS = {"on": "off", "design": "lotus-pond", "height": "200", "elytra": "on", "boost": "2.2", "rescue": "on",
                   "always": "on", "build": "0"}


WELCOME = {"on": "bool", "title": "text", "subtitle": "text", "chat": "text", "first-title": "text",
           "first-subtitle": "text", "sound": "bool"}
WELCOME_DEFAULTS = {
    "on": "on", "title": "<gradient:#ff8ab4:#ffd27a><b>Welcome, {player}!</b></gradient>", "subtitle": "&7Have fun on {server}",
    "chat": "&7Welcome, &f{player}&7! &8· &7{online} online", "first-title": "<gradient:#ff8ab4:#ffd27a><b>Welcome to {server}!</b></gradient>",
    "first-subtitle": "&7Nice to have you here, {player}", "sound": "on",
}
CHAT = {"plugin-messages": "enum:admins|everyone"}
CHAT_DEFAULTS = {"plugin-messages": "admins"}

# [events]: on lets the Lotus plugin make the overworld's new land (bukkit.yml, from the next start); each
# event = name | kind | how long | when | options – when: manual, daily 20:00, every 3h
EVENTS = {"on": "bool", "announce": "bool", "bar": "bool"}
EVENTS_DEFAULTS = {"on": "off", "announce": "on", "bar": "on"}
EVENT_KINDS = ("amplified", "superflat", "islands", "biome", "flood", "void")


def event_line(v):
    """One event = … line → {name, kind, seconds, when, options} or None"""
    parts = [p.strip() for p in str(v or "").split("|")]
    if len(parts) < 3 or not parts[0] or parts[1].lower() not in EVENT_KINDS:
        return None
    secs = duration(parts[2])
    if not secs or secs < 10 or secs > 24 * 3600:
        return None
    when = event_when(parts[3] if len(parts) > 3 else "manual")
    if when is None:
        return None
    opts = {}
    for w in (parts[4] if len(parts) > 4 else "").split():
        k, eq, val = w.partition("=")
        if eq and re.fullmatch(r"[a-z]{1,16}", k) and re.fullmatch(r"[A-Za-z0-9_.:-]{1,40}", val):
            opts[k] = val
    return {"name": parts[0][:40], "kind": parts[1].lower(), "seconds": secs, "when": when, "options": opts}


def event_when(v):
    """manual, daily 20:00, every 3h → cleaned, or None"""
    v = " ".join(str(v or "manual").lower().split())
    if v in ("", "manual", "off"):
        return "manual"
    m = re.fullmatch(r"daily (\d{1,2}[:.]\d{2})", v)
    if m and clock(m.group(1)):
        return "daily %02d:%02d" % clock(m.group(1))
    m = re.fullmatch(r"every (.+)", v)
    if m and duration(m.group(1)) and duration(m.group(1)) >= 600:
        return "every " + m.group(1).replace(" ", "")
    return None


def event_text(e):
    secs = int(e.get("seconds") or 600)
    dur = "%dh" % (secs // 3600) if secs % 3600 == 0 else "%dm" % (secs // 60) if secs % 60 == 0 else "%ds" % secs
    opts = " ".join("%s=%s" % (k, v) for k, v in sorted((e.get("options") or {}).items())
                    if re.fullmatch(r"[a-z]{1,16}", k) and re.fullmatch(r"[A-Za-z0-9_.:-]{1,40}", str(v)))
    name = str(e.get("name") or "Event").replace("|", "/").strip()[:40]
    parts = [name, e.get("kind", "amplified"), dur, event_when(e.get("when")) or "manual"]
    if opts:
        parts.append(opts)
    return " | ".join(parts)


def percent(v):
    """30%, 30, 0.3 → 0.3 (or None)"""
    m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*(%)?\s*", str(v or ""))
    if not m:
        return None
    n = float(m.group(1))
    if m.group(2) or n > 1:
        n /= 100.0
    return n if 0 <= n <= 1 else None


def coins(v):
    """1000, 12.50, 1'000 → cents (or None)"""
    m = re.fullmatch(r"\s*(\d{1,13})(?:[.,](\d{1,2}))?\s*", str(v or "").replace("'", ""))
    if not m:
        return None
    return int(m.group(1)) * 100 + (int((m.group(2) + "0")[:2]) if m.group(2) else 0)


def check_kind(kind, v):
    """A value for [economy] or [island]: cleaned, or None"""
    if kind == "percent":
        n = percent(v)
        return None if n is None else "%g%%" % round(n * 100, 2)
    if kind == "money":
        c = coins(v)
        return None if c is None else ("%d" % (c // 100) if c % 100 == 0 else "%.2f" % (c / 100.0))
    if kind == "number":
        try:
            return "%g" % float(v)
        except ValueError:
            return None
    if kind == "intany":
        try:
            return str(int(float(v)))
        except ValueError:
            return None
    return check_value(kind, v)


def section_values(c, sec, kinds, defaults):
    """[economy] or [island] → {key: cleaned value}, defaults where nothing (or nothing valid) is written"""
    out = dict(defaults)
    for k, kind in kinds.items():
        v = c.get(sec, k) if c else None
        if v is not None:
            cv = check_kind(kind, v)
            if cv is not None:
                out[k] = cv
    return out


def problems(c):
    """What in a file is not understood – each one a short line for the panel."""
    out = []
    known = dict(SECTIONS)
    for s in c.sec:
        if s not in known:
            out.append("[%s] is not a section Lotus knows" % s)
    for k, v in c.section("world"):
        if k not in WORLD:
            out.append("[world] %s is not a setting Lotus knows" % k)
        elif check_value(WORLD[k][1], v) is None:
            out.append("[world] %s = %s is not a valid value" % (k, v))
    m = c.get("server", "memory")
    if m is not None and memory(m) is None:
        out.append("[server] memory = %s – write it like 4G" % m)
    for v in c.all("leaderboard", "line"):
        if board_line(v) is None:
            out.append("[leaderboard] line = %s is not a line Lotus knows" % v)
    for k, v in c.section("events"):
        if k == "event":
            if event_line(v) is None:
                out.append("[events] event = %s – write it like: Mountains | amplified | 10m | daily 20:00" % v)
        elif k not in EVENTS:
            out.append("[events] %s is not a setting Lotus knows" % k)
        elif check_value(EVENTS[k], v) is None:
            out.append("[events] %s = %s is not a valid value" % (k, v))
    for sec, kinds in (("economy", ECONOMY), ("island", ISLAND), ("welcome", WELCOME), ("chat", CHAT)):
        for k, v in c.section(sec):
            if k not in kinds:
                out.append("[%s] %s is not a setting Lotus knows" % (sec, k))
            elif check_kind(kinds[k], v) is None:
                out.append("[%s] %s = %s is not a valid value" % (sec, k, v))
    r = c.get("schedule", "restart")
    if r and r.lower() not in ("off", "no") and clock(r) is None:
        out.append("[schedule] restart = %s – write a time like 04:00, or off" % r)
    return out


# ── Presets ──────────────────────────────────────────────────

def preset_dirs(root, home):
    return [os.path.join(root, "data", "minecraft", "presets"), os.path.join(home, "presets")]


def presets(root, home):
    """The presets Lotus brings and the ones in ~/Minecraft/presets: [{id, name, text, mine}]."""
    out = []
    for i, d in enumerate(preset_dirs(root, home)):
        try:
            files = sorted(f for f in os.listdir(d) if f.endswith(".txt") and not f.startswith("."))
        except OSError:
            continue
        for f in files:
            p = os.path.join(d, f)
            try:
                with open(p, encoding="utf-8") as fh:
                    text = fh.read(65536)
            except (OSError, UnicodeDecodeError):
                continue
            c = Config.parse(text)
            out.append({
                "id": ("mine:" if i else "") + f[:-4],
                "name": c.get("preset", "name") or f[:-4].replace("-", " ").title(),
                "about": c.get("preset", "about", ""),
                "icon": c.get("preset", "icon", "grass"),
                "mine": bool(i),
                "text": text,
            })
    return out
