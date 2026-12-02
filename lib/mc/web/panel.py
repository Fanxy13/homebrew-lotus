"""Lotus Minecraft web panel – every server in ~/Minecraft in the browser (lib/cmd/minecraft.zsh: /mc web).

    python3 panel.py                 runs the panel (lotus mc web starts it in the background and opens it)
    python3 panel.py --mcp-stdio     the panel's tools for an AI, over MCP on stdin and stdout (lotus mc mcp)

Python's standard library only. It listens on 127.0.0.1 – with LOTUS_MC_WEB_LAN=1 also in the Wi-Fi – and
answers only the names of this computer. The page signs in with the link lotus mc web opens (a key in
$LOTUS_STATE/mc-web/key, then a cookie); every change also needs that key in a header, so no other website can
send one. AI programs connect to /mcp with the same key, or through lotus mc mcp.
"""
import base64
import hashlib
import hmac
import json
import mimetypes
import os
import re
import secrets
import signal
import socket
import socketserver
import sys
import threading
import time
import traceback
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import board  # noqa: E402
import conf  # noqa: E402
import economy  # noqa: E402
import events  # noqa: E402
import islands  # noqa: E402
import litematic  # noqa: E402
import market  # noqa: E402
import mctext  # noqa: E402
import schedule  # noqa: E402
import servers  # noqa: E402
import setup  # noqa: E402

ROOT = os.environ.get("LOTUS_ROOT") or os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
VERSION = os.environ.get("LOTUS_VERSION", "dev")
PORTS = range(25580, 25600)
SKIN_HOSTS = ("textures.minecraft.net",)
THEME_NAMES = ["logo", "key", "accent", "key2", "salute", "border", "dim", "music"]


def env_dir(name, default):
    v = os.environ.get(name)
    return v if v and v.startswith("/") else default


class Job:
    def __init__(self, kind):
        self.id = secrets.token_hex(6)
        self.kind = kind
        self.name = "start"
        self.detail = ""
        self.frac = None
        self.label = ""
        self.notes = []
        self.data = {}
        self.done = False
        self.error = None
        self.at = time.time()

    def step(self, name, detail=""):
        self.name, self.detail, self.frac, self.label = name, detail, None, ""

    def progress(self, label, frac):
        self.label, self.frac = label, frac

    def note(self, text):
        self.notes.append(str(text)[:300])

    def view(self):
        return {"id": self.id, "kind": self.kind, "step": self.name, "detail": self.detail, "frac": self.frac,
                "label": self.label, "notes": self.notes[-20:], "data": self.data, "done": self.done,
                "error": self.error}


class Panel:
    def __init__(self):
        self.root = ROOT
        self.home = os.path.realpath(os.path.expanduser(os.environ.get("LOTUS_MC_HOME") or "~/Minecraft"))
        state = env_dir("LOTUS_STATE", os.path.join(os.environ.get("XDG_STATE_HOME") or
                                                    os.path.expanduser("~/.local/state"), "lotus"))
        self.state = os.path.join(state, "mc-web")
        self.cache = os.path.join(env_dir("LOTUS_CACHE", os.path.expanduser("~/.cache/lotus")), "mc-skins")
        os.makedirs(self.state, mode=0o700, exist_ok=True)
        self.key = self.load_key()
        self.ua = "Fanxy13/homebrew-lotus/%s (lotus minecraft web panel)" % VERSION
        self.lan = servers.lan_ip()
        self.lan_mode = os.environ.get("LOTUS_MC_WEB_LAN") == "1"
        self.port = 0
        self.lock = threading.RLock()
        self.servers = {}
        self.scan_at = 0
        self.jobs = {}
        self.clock = schedule.Clock(self)
        self.stats = {}
        self.board_at = {}
        self.plugin_last = {}
        self.sync_at = {}
        self.events_at = {}
        self.skin_fail = {}
        self.skin_lock = threading.Lock()
        self.names = {}
        self.started = time.time()
        self.version = VERSION
        # the lotus command an AI app should start: the one on the PATH (Homebrew's stays the same across updates)
        import shutil
        self.bin = shutil.which("lotus") or os.path.join(self.root, "bin", "lotus")

    def new_job(self, kind):
        job = Job(kind)
        self.jobs[job.id] = job
        return job

    # ── Small things ────────────────────────────────────────

    def load_key(self):
        p = os.path.join(self.state, "key")
        k = servers.read(p)
        if k and re.fullmatch(r"[A-Za-z0-9_-]{32,128}", k.strip()):
            return k.strip()
        k = secrets.token_urlsafe(32)
        servers.write(p, k + "\n", 0o600)
        return k

    def log(self, text):
        try:
            p = os.path.join(self.state, "panel.log")
            if os.path.exists(p) and os.path.getsize(p) > 512000:
                os.replace(p, p + ".1")
            with open(p, "a", encoding="utf-8") as f:
                f.write("%s %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), text))
        except OSError:
            pass

    def theme(self):
        """The user's Lotus theme: {name: "r g b"} from data/themes.tsv and the settings file."""
        name = os.environ.get("LOTUS_THEME") or "matcha"
        sp = os.environ.get("LOTUS_SETTINGS")
        if sp:
            for line in (servers.read(sp) or "").splitlines():
                if line.startswith("LOTUS_THEME="):
                    name = line.split("=", 1)[1].strip().strip("'\"") or name
        rows = {}
        for line in (servers.read(os.path.join(self.root, "data", "themes.tsv")) or "").splitlines():
            if line.startswith("#"):
                continue
            f = line.split("\t")
            if len(f) >= 10:
                rows[f[0]] = f[2:10]
        cols = rows.get(name) or rows.get("matcha") or []
        out = {}
        for i, n in enumerate(THEME_NAMES):
            if i < len(cols):
                rgb = [int(x) for x in cols[i].split(";") if x.isdigit()]
                if len(rgb) == 3:
                    out[n] = rgb
        return name, out

    def theme_hex(self):
        _, t = self.theme()
        out = {k: "#%02x%02x%02x" % tuple(v) for k, v in t.items()}
        out.setdefault("logo", "#f8b8d0")
        out.setdefault("salute", "#f5d39b")
        return out

    # ── The servers ─────────────────────────────────────────

    def scan(self, force=False):
        with self.lock:
            if not force and time.time() - self.scan_at < 5:
                return
            self.scan_at = time.time()
            found = {}
            try:
                names = sorted(os.listdir(self.home))
            except OSError:
                names = []
            for n in names:
                d = os.path.join(self.home, n)
                if not servers.SAFE_NAME.match(n) or n.startswith(".") or os.path.islink(d):
                    continue
                if os.path.isfile(os.path.join(d, "start.command")):
                    found[n] = self.servers.get(n) or servers.Server(self, d)
            self.servers = found

    def server(self, sid, fresh=False):
        if fresh:
            self.scan(force=True)
        else:
            self.scan()
        if not isinstance(sid, str) or not servers.SAFE_NAME.match(sid):
            return None
        srv = self.servers.get(sid)
        if srv and srv.cfg is None:
            self.sync(srv, force=True)
        return srv

    def all(self):
        self.scan()
        return list(self.servers.values())

    # hooks the servers call
    def changed(self, srv, was):
        self.log("%s: %s → %s" % (srv.id, was, srv.state))

    def before_start(self, srv):
        try:
            self.sync(srv, force=True)
            if srv.cfg:
                mem = conf.memory(srv.cfg.get("server", "memory") or "")
                if mem:
                    srv.set_memory(mem)
            done = market.apply(srv)
            if done:
                self.log("%s: installed %s" % (srv.id, ", ".join(done)))
            self.apply_dupes(srv)
            self.apply_events(srv)
            self.update_plugin(srv, force=True)
        except Exception:
            self.log(traceback.format_exc())

    def after_stop(self, srv, todo):
        def go():
            srv.applying = "update" if todo == "update" else "restart"
            try:
                if todo == "update":
                    self.update_now(srv)
                srv.start()
            finally:
                srv.applying = None
        threading.Thread(target=go, daemon=True).start()

    def update_now(self, srv):
        """While stopped: what waits goes in, and a Paper server gets the newest build of its version."""
        done = market.apply(srv)
        if srv.type == "paper" and srv.version:
            try:
                b = setup.get_json("%s/versions/%s/builds/latest" % (setup.PAPER, srv.version), self.ua)
                dl = (b.get("downloads") or {}).get("server:default") or {}
                want = (dl.get("checksums") or {}).get("sha256")
                jar = os.path.join(srv.dir, "server.jar")
                have = hashlib.sha256(open(jar, "rb").read()).hexdigest() if os.path.exists(jar) else ""
                if dl.get("url") and want and want != have:
                    job = Job("update")
                    setup.download(dl["url"], jar, self.ua, "sha256", want, job, "Paper")
                    done.append("Paper build %s" % b.get("id", "?"))
            except Exception as e:
                self.log("%s: update failed: %s" % (srv.id, e))
        if done:
            self.log("%s: updated %s" % (srv.id, ", ".join(done)))
        return done

    def props_changed(self, srv):
        self.sync(srv, force=True)

    # ── lotus.txt and server.properties, kept the same ──────

    def sync(self, srv, force=False):
        """Both files say the same: whoever changed one last wins, key by key (see conf.py)."""
        now = time.time()
        if not force and now - self.sync_at.get(srv.id, 0) < 2:
            return
        self.sync_at[srv.id] = now
        with srv.lock:
            txt_p = os.path.join(srv.dir, "lotus.txt")
            last_p = os.path.join(srv.s, "lotus.last")
            pl_p = os.path.join(srv.s, "props.last")
            props_text = servers.read(os.path.join(srv.dir, "server.properties"))
            txt = servers.read(txt_p)
            if txt is None:
                cfg = self.cfg_from_files(srv)
                self.save_cfg(srv, cfg)
                if props_text is not None:
                    servers.write(pl_p, props_text)
                return
            last = servers.read(last_p)
            if last is None:
                servers.write(last_p, txt)
                last = txt
            cfg = conf.Config.parse(txt)
            # 1. the file was changed by hand: what changed goes to the server
            if txt != last:
                self.apply_cfg(srv, conf.Config.parse(last), cfg)
                servers.write(last_p, txt)
                props_text = servers.read(os.path.join(srv.dir, "server.properties"))
            # 2. server.properties was changed elsewhere (the control center, by hand, the server's first start)
            pl = servers.read(pl_p)
            if props_text is not None and props_text != pl:
                old = servers.props_parse(pl or "")
                new = servers.props_parse(props_text)
                changed = False
                for key, (prop, typ, _) in list(conf.WORLD.items()) + list(conf.SERVER.items()):
                    if prop in new and (pl is None or old.get(prop) != new.get(prop)):
                        sec = "server" if key in conf.SERVER else "world"
                        v = conf.from_prop(typ, new[prop])
                        if cfg.get(sec, key) != v:
                            cfg.set(sec, key, v)
                            changed = True
                if "motd" in new and (pl is not None and old.get("motd") != new.get("motd")):
                    # only a description that looks different: the server writes ours back in its own § codes
                    mine = self.props_motd(cfg)
                    if not mctext.same_look(mine.replace("\n", " "), new["motd"].replace("\n", " ")):
                        l1, _, l2 = mctext.from_legacy(new["motd"]).partition("\n")
                        cfg.set("look", "motd", l1)
                        cfg.set("look", "motd2", l2 or None)
                        changed = True
                servers.write(pl_p, props_text)
                if changed:
                    self.save_cfg(srv, cfg)
            # 3. the player lists, as the server has them now
            if self.export_players(srv, cfg):
                self.save_cfg(srv, cfg)
            srv.cfg = cfg

    @staticmethod
    def props_motd(cfg):
        """The description of lotus.txt as server.properties gets it: the 16 colors only."""
        m1, m2 = cfg.get("look", "motd") or "", cfg.get("look", "motd2")
        return mctext.legacy(m1, hexes=False) + ("\n" + mctext.legacy(m2, hexes=False) if m2 else "")

    def cfg_from_files(self, srv):
        cfg = conf.Config()
        props = srv.props_load()
        cfg.set("server", "name", srv.id)
        cfg.set("server", "type", srv.type)
        if srv.version:
            cfg.set("server", "version", srv.version)
        x = srv.xmx()
        if x:
            cfg.set("server", "memory", "%dG" % (x // 1024) if x % 1024 == 0 else "%dM" % x)
        cfg.set("server", "port", props.get("server-port", "25565"))
        for key, (prop, typ, _) in conf.WORLD.items():
            if prop in props:
                cfg.set("world", key, conf.from_prop(typ, props[prop]))
        if "motd" in props:
            l1, _, l2 = mctext.from_legacy(props["motd"]).partition("\n")
            cfg.set("look", "motd", l1)
            if l2:
                cfg.set("look", "motd2", l2)
        cfg.set("leaderboard", "show", "off")
        cfg.set_all("leaderboard", "line", conf.DEFAULT_BOARD)
        cfg.set("schedule", "restart", "off")
        cfg.set("schedule", "warn", "10m 5m 1m 30s 10s")
        cfg.set("dashboard", "widgets", conf.DEFAULT_WIDGETS)
        self.export_players(srv, cfg)
        return cfg

    def save_cfg(self, srv, cfg):
        text = cfg.text()
        servers.write(os.path.join(srv.dir, "lotus.txt"), text)
        servers.write(os.path.join(srv.s, "lotus.last"), text)
        srv.cfg = cfg

    def export_players(self, srv, cfg):
        lists = srv.player_lists()
        changed = False
        for key, rows in (("whitelist", lists["whitelist"]), ("ops", lists["ops"]), ("banned", lists["banned"])):
            want = ", ".join(r["name"] for r in rows)
            if (cfg.get("players", key) or "") != want:
                cfg.set("players", key, want or None)
                changed = True
        return changed

    def apply_cfg(self, srv, old, new):
        """The changes someone wrote into lotus.txt → server.properties, start.command, the player lists, plugins."""
        props = {}
        for key, (prop, typ, _) in list(conf.WORLD.items()) + list(conf.SERVER.items()):
            sec = "server" if key in conf.SERVER else "world"
            v = new.get(sec, key)
            if v is not None and v != old.get(sec, key):
                v2 = conf.check_value(typ, v)
                if v2 is not None:
                    props[prop] = conf.to_prop(prop, typ, v2)
                    if prop == "white-list":
                        props["enforce-whitelist"] = props[prop]
        m1, m2 = new.get("look", "motd"), new.get("look", "motd2")
        if (m1, m2) != (old.get("look", "motd"), old.get("look", "motd2")):
            props["motd"] = self.props_motd(new)
        if props:
            srv.props_set(props)
        mem = new.get("server", "memory")
        if mem and mem != old.get("server", "memory"):
            srv.set_memory(mem)
        for key, add, rem in (("whitelist", "whitelist-add", "whitelist-remove"), ("ops", "op", "deop"),
                              ("banned", "ban", "pardon")):
            a = {n.lower(): n for n in conf.names(new.get("players", key, ""))}
            b = {n.lower(): n for n in conf.names(old.get("players", key, ""))}
            for n in set(a) - set(b):
                srv.player_action(add, a[n])
            for n in set(b) - set(a):
                srv.player_action(rem, b[n])
        plugs = conf.names_or_slugs(new.get("plugins", "install", ""))
        if plugs:
            new.set("plugins", "install", None)
            self.save_cfg(srv, new)

            def fetch():
                for p in plugs:
                    try:
                        market.queue(srv, p, self.ua)
                    except Exception as e:
                        self.log("%s: plugin %s: %s" % (srv.id, p, e))
            threading.Thread(target=fetch, daemon=True).start()

    def set_settings(self, srv, changes):
        """Settings from the panel (or an AI): into lotus.txt and server.properties at once. → {key: why not}"""
        self.sync(srv, force=True)
        cfg = srv.cfg.copy()
        props, bad = {}, {}
        for key, v in changes.items():
            if key in conf.WORLD or key in conf.SERVER:
                prop, typ, _ = conf.WORLD.get(key) or conf.SERVER[key]
                v2 = conf.check_value(typ, v)
                if v2 is None:
                    bad[key] = "value"
                    continue
                cfg.set("server" if key in conf.SERVER else "world", key, v2)
                props[prop] = conf.to_prop(prop, typ, v2)
                if prop == "white-list":
                    props["enforce-whitelist"] = props[prop]
            elif key == "memory":
                m = conf.memory(v)
                if not m:
                    bad[key] = "value"
                    continue
                cfg.set("server", "memory", m)
                srv.set_memory(m)
            elif key in ("name", "address"):
                cfg.set("server", key, str(v)[:64] or None)
            elif key == "plugin-messages":
                if v not in ("admins", "everyone"):
                    bad[key] = "value"
                    continue
                cfg.set("chat", "plugin-messages", v)
            else:
                bad[key] = "unknown"
        if props:
            srv.props_set(props)
        self.save_cfg(srv, cfg)
        # what the game can change while it runs
        if srv.can_send():
            if "difficulty" in changes and "difficulty" not in bad:
                srv.send("difficulty " + cfg.get("world", "difficulty"), echo=False)
            if "whitelist" in changes and "whitelist" not in bad:
                srv.send("whitelist " + cfg.get("world", "whitelist"), echo=False)
        return bad

    def set_cfg_text(self, srv, text):
        """A whole new lotus.txt (uploaded or from an AI): checked, then applied like a hand edit."""
        cfg = conf.Config.parse(text)
        bad = conf.problems(cfg)
        with srv.lock:
            servers.write(os.path.join(srv.dir, "lotus.txt"), cfg.text() if not text.strip().startswith("#") else text)
        self.sync(srv, force=True)
        self.update_plugin(srv, force=True)
        return bad

    def board_stats(self, srv):
        """The leaderboard's numbers of a server – money in its own currency when Lotus keeps the money"""
        st = self.stats.setdefault(srv.id, board.Stats(srv))
        ev = economy.values(srv.cfg, srv.dir) if srv.cfg else None
        st.cur = (ev["symbol"], conf.yes(ev["decimals"]), ev["currency"]) if ev and conf.yes(ev["on"]) else None
        return st

    @staticmethod
    def welcome(cfg, name):
        """[welcome] → what the plugin shows a player who joins (the placeholders stay for it to fill in)"""
        w = conf.section_values(cfg, "welcome", conf.WELCOME, conf.WELCOME_DEFAULTS)
        lg = lambda k: mctext.legacy_keep(w[k] or "")  # noqa: E731
        return {"on": conf.yes(w["on"]), "title": lg("title"), "subtitle": lg("subtitle"), "chat": lg("chat"),
                "firstTitle": lg("first-title"), "firstSubtitle": lg("first-subtitle"), "sound": conf.yes(w["sound"]),
                "server": mctext.plain(mctext.parse(name)) if name else ""}

    def level(self, srv):
        return re.sub(r"[^A-Za-z0-9._ -]", "", srv.props_load().get("level-name", "world")) or "world"

    def apply_events(self, srv):
        """[events] on → bukkit.yml makes the Lotus plugin the overworld's generator (read when the server starts)"""
        if srv.type != "paper" or not srv.cfg:
            return None
        v, _ = events.settings(srv.cfg)
        want = conf.yes(v["on"])
        try:
            if events.generator(srv.dir, self.level(srv)) != want:
                events.generator(srv.dir, self.level(srv), want)
                self.log("%s: world events %s" % (srv.id, "on (from the next start)" if want else "off"))
        except ValueError as e:
            return str(e)
        return None

    def apply_dupes(self, srv):
        """[economy] allow-dupes → Paper's config (read when the server starts) – only when lotus.txt says it"""
        v = srv.cfg.get("economy", "allow-dupes") if srv.cfg else None
        if v is not None and srv.type == "paper" and conf.check_value("bool", v):
            before = economy.paper_dupes(srv.dir)
            want = conf.yes(v)
            if before is not None and before != want:
                economy.paper_dupes(srv.dir, want)
                self.log("%s: dupes %s" % (srv.id, "allowed" if want else "blocked"))

    # ── The plugin's instructions: plugins/LotusBridge/panel.json ──

    def update_plugin(self, srv, force=False):
        cfg = srv.cfg
        if not cfg or srv.type != "paper":
            return
        now = time.time()
        if not force and now - self.board_at.get(srv.id, 0) < 10 and \
                self.plugin_last.get(srv.id, {}).get("cd") == getattr(srv, "countdown", None):
            return
        self.board_at[srv.id] = now
        st = self.board_stats(srv)
        name = cfg.get("server", "name") or srv.id
        addr = cfg.get("server", "address") or srv.address()["lan"] or srv.address()["here"]
        th = self.theme_hex()
        try:
            title, lines, mine, _ = board.resolve(srv, cfg, st, th, name, addr)
            per, tops = board.everything(st)
        except Exception:
            self.log(traceback.format_exc())
            return
        m1, m2 = cfg.get("look", "motd"), cfg.get("look", "motd2")
        ev = economy.values(cfg, srv.dir)
        try:
            # Paper writes its config when it first starts: dupes asked for before that are set now (for the next start)
            self.apply_dupes(srv)
            economy.rebuild(self.root, srv.dir, ev)
        except Exception:
            self.log(traceback.format_exc())
        try:
            island = islands.plugin_settings(self.root, srv.dir, islands.values(cfg))
        except Exception:
            self.log(traceback.format_exc())
            island = {"on": False}
        data = {
            "v": 1,
            "economy": economy.plugin_settings(ev),
            "island": island,
            "event": events.plugin_settings(srv),
            "welcome": self.welcome(cfg, name),
            "chat": {"pluginMessages": conf.section_values(cfg, "chat", conf.CHAT, conf.CHAT_DEFAULTS)["plugin-messages"]},
            "board": {"on": conf.yes(cfg.get("leaderboard", "show", "off")), "title": title, "lines": lines,
                      "all": per, "tops": tops,
                      "mine": mine},
            "motd": [mctext.legacy(m1 or ""), mctext.legacy(m2 or "")] if (m1 or m2) else None,
            "countdown": getattr(srv, "countdown", None),
            "colors": [th["logo"], th["salute"]],
            "labels": {"restart": "Restart", "update": "Update", "stop": "Stop", "in": "in", "cancelled": "cancelled"},
        }
        text = json.dumps(data, ensure_ascii=False, sort_keys=True)
        if not force and self.plugin_last.get(srv.id, {}).get("text") == text:
            return
        d = srv.plugin_dir()
        if not os.path.isdir(os.path.dirname(d)):
            return
        try:
            os.makedirs(d, exist_ok=True)
            servers.write(os.path.join(d, "panel.json"), text)
            self.plugin_last[srv.id] = {"text": text, "cd": data["countdown"]}
        except OSError:
            pass

    def announce(self, srv, title, sub="", sound=True):
        """Big text in the middle of every player's screen."""
        if not srv.running():
            return "offline"
        if srv.has_plugin():
            ok = srv.inbox({"type": "title", "title": mctext.legacy(title), "subtitle": mctext.legacy(sub or ""),
                            "sound": bool(sound), "times": [10, 70, 20]})
            return None if ok else "send"
        if not srv.can_send():
            return "external"
        srv.send("title @a times 10 70 20", echo=False)
        if sub:
            srv.send("title @a subtitle " + mctext.tojson(sub), echo=False)
        ok = srv.send("title @a title " + mctext.tojson(title or " "), echo=False)
        return None if ok else "send"

    # ── Every second ────────────────────────────────────────

    def loop(self):
        while True:
            t0 = time.time()
            for srv in self.all():
                try:
                    srv.refresh()
                    srv.sample()
                    self.sync(srv)
                    if srv.type == "paper" and t0 - self.events_at.get(srv.id, 0) >= 2:
                        self.events_at[srv.id] = t0
                        events.tick(self, srv)
                    if srv.cfg:
                        before = getattr(srv, "countdown", None)
                        self.clock.tick(srv, srv.cfg)
                        if srv.running():
                            self.update_plugin(srv, force=before != getattr(srv, "countdown", None))
                except Exception:
                    self.log(traceback.format_exc())
            for jid in [j for j, job in self.jobs.items() if job.done and time.time() - job.at > 3600]:
                self.jobs.pop(jid, None)
            time.sleep(max(0.2, 1.0 - (time.time() - t0)))

    # ── Player heads ────────────────────────────────────────

    def skin(self, who):
        """The skin of a player (PNG bytes), from Mojang, kept for a day → bytes or None."""
        who = str(who)
        uid = None
        if re.fullmatch(r"[0-9a-fA-F]{8}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{12}", who):
            uid = servers.dashed(who)
        elif servers.PLAYER.match(who):
            low = who.lower()
            for srv in self.all():
                for e in srv.json_list("usercache.json"):
                    if e.get("name", "").lower() == low:
                        uid = e.get("uuid")
                        break
                if uid:
                    break
            if not uid:
                if low in self.names:
                    uid = self.names[low]
                elif time.time() - self.skin_fail.get("n:" + low, 0) > 3600:
                    got = servers.mojang_uuid(who, self.ua)
                    if got:
                        uid = self.names[low] = got[0]
                    else:
                        self.skin_fail["n:" + low] = time.time()
        if not uid:
            return None
        os.makedirs(self.cache, exist_ok=True)
        p = os.path.join(self.cache, uid.replace("-", "") + ".png")
        try:
            if time.time() - os.path.getmtime(p) < 86400:
                return open(p, "rb").read()
        except OSError:
            pass
        if time.time() - self.skin_fail.get(uid, 0) < 3600:
            return open(p, "rb").read() if os.path.exists(p) else None
        with self.skin_lock:
            url = None
            for srv in self.all():
                for pl in (srv.bridge or {}).get("players", []) or []:
                    if pl.get("uuid") == uid and pl.get("skin"):
                        url = pl["skin"]
            if not url:
                try:
                    prof = setup.get_json("https://sessionserver.mojang.com/session/minecraft/profile/" +
                                          uid.replace("-", ""), self.ua, 8)
                    for prop in prof.get("properties", []):
                        if prop.get("name") == "textures":
                            tex = json.loads(base64.b64decode(prop["value"]).decode("utf-8"))
                            url = ((tex.get("textures") or {}).get("SKIN") or {}).get("url")
                except Exception:
                    url = None
            data = None
            if url:
                u = urllib.parse.urlsplit(url)
                if u.hostname in SKIN_HOSTS:
                    try:
                        data = setup.get("https://%s%s" % (u.hostname, u.path), self.ua, 8, 131072)
                    except Exception:
                        data = None
            if not data or not data.startswith(b"\x89PNG"):
                self.skin_fail[uid] = time.time()
                return open(p, "rb").read() if os.path.exists(p) else None
            servers.write(p, data)
            return data

    @staticmethod
    def check_icon(data):
        """A server icon must be a 64 × 64 PNG."""
        if not data or len(data) > 262144 or not data.startswith(b"\x89PNG\r\n\x1a\n") or data[12:16] != b"IHDR":
            return False
        w, h = int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
        return w == 64 and h == 64


# ── HTTP ─────────────────────────────────────────────────────

ROUTES = []


def route(method, pattern):
    def deco(fn):
        ROUTES.append((method, re.compile("^" + pattern + "$"), fn))
        return fn
    return deco


class Handler(BaseHTTPRequestHandler):
    server_version = "LotusPanel"
    protocol_version = "HTTP/1.1"
    panel = None

    def log_message(self, *a):
        pass

    # ── answers ──
    def send(self, code, body=b"", ctype="application/json; charset=utf-8", headers=None):
        if isinstance(body, (dict, list)):
            body = json.dumps(body, ensure_ascii=False).encode("utf-8")
        elif isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Cache-Control", "no-store")
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def ok(self, data=None):
        self.send(200, data if data is not None else {"ok": True})

    def fail(self, code, why, extra=None):
        d = {"error": why}
        d.update(extra or {})
        self.send(code, d)

    # ── who asks ──
    def host_ok(self):
        host = (self.headers.get("Host") or "").lower()
        port = self.panel.port
        allowed = {"127.0.0.1:%d" % port, "localhost:%d" % port, "[::1]:%d" % port}
        if self.panel.lan_mode and self.panel.lan:
            allowed.add("%s:%d" % (self.panel.lan, port))
            hn = socket.gethostname().lower()
            allowed.update({"%s:%d" % (hn, port), "%s.local:%d" % (hn.split(".")[0], port)})
        return host in allowed

    def cookie_key(self):
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "lotus_mc":
                return v
        return ""

    def signed_in(self):
        k = self.cookie_key() or self.headers.get("X-Lotus-Key") or ""
        return bool(k) and hmac.compare_digest(k, self.panel.key)

    def key_header(self):
        k = self.headers.get("X-Lotus-Key") or ""
        auth = self.headers.get("Authorization") or ""
        if auth.startswith("Bearer "):
            k = k or auth[7:].strip()
        return bool(k) and hmac.compare_digest(k, self.panel.key)

    def body(self, limit=2 << 20):
        n = int(self.headers.get("Content-Length") or 0)
        if n > limit:
            raise ValueError("too big")
        return self.rfile.read(n) if n else b""

    def jbody(self):
        b = self.body()
        if not b:
            return {}
        d = json.loads(b.decode("utf-8"))
        if not isinstance(d, dict):
            raise ValueError("not an object")
        return d

    # ── methods ──
    def do_GET(self):
        self.dispatch("GET")

    def do_HEAD(self):
        self.dispatch("GET")

    def do_POST(self):
        self.dispatch("POST")

    def do_PUT(self):
        self.dispatch("PUT")

    def do_DELETE(self):
        self.dispatch("DELETE")

    def do_OPTIONS(self):
        self.send(403, {"error": "no"})

    def dispatch(self, method):
        try:
            if not self.host_ok():
                return self.send(421, "This address is not the Lotus panel's.", "text/plain; charset=utf-8")
            u = urllib.parse.urlsplit(self.path)
            path = urllib.parse.unquote(u.path)
            self.query = dict(urllib.parse.parse_qsl(u.query))
            if path == "/" or path == "/index.html":
                return self.page()
            if path.startswith("/static/") or path in ("/favicon.svg", "/dotfont.txt", "/theme.css"):
                return self.static(path)
            if path == "/mcp":
                if not self.key_header():
                    return self.send(401, {"jsonrpc": "2.0", "error": {"code": -32001, "message": "key"}},
                                     headers={"WWW-Authenticate": "Bearer"})
                if method == "GET":
                    return self.send(405, {"error": "post"}, headers={"Allow": "POST"})
                import mcp
                reply = mcp.handle(self.panel, self.body(1 << 20))
                if reply is None:
                    return self.send(202, b"", "text/plain")
                return self.send(200, reply)
            if not path.startswith("/api/"):
                return self.send(404, "Not found", "text/plain; charset=utf-8")
            if not self.signed_in():
                return self.fail(401, "signin")
            if method != "GET":
                if not self.key_header():
                    return self.fail(403, "key")
                origin = self.headers.get("Origin")
                if origin and urllib.parse.urlsplit(origin).netloc.lower() != (self.headers.get("Host") or "").lower():
                    return self.fail(403, "origin")
            for m, rx, fn in ROUTES:
                if m == method:
                    mt = rx.match(path)
                    if mt:
                        args = list(mt.groups())
                        if args and fn.__code__.co_varnames[1:2] == ("srv",):
                            srv = self.panel.server(args[0])
                            if not srv:
                                return self.fail(404, "server")
                            args[0] = srv
                        return fn(self, *args)
            return self.fail(404, "route")
        except (ValueError, KeyError) as e:
            try:
                self.fail(400, "bad", {"detail": str(e)[:200]})
            except OSError:
                pass
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception:
            self.panel.log(traceback.format_exc())
            try:
                self.fail(500, "internal")
            except OSError:
                pass

    def page(self):
        k = self.query.get("key")
        if k is not None:
            if hmac.compare_digest(k, self.panel.key):
                return self.send(303, b"", "text/plain", {
                    "Location": "/",
                    "Set-Cookie": "lotus_mc=%s; Path=/; Max-Age=2592000; HttpOnly; SameSite=Strict" % self.panel.key})
            return self.locked("This link is not valid (any more). Open the panel from the terminal again: /mc web")
        if not self.signed_in():
            return self.locked("Open the panel from the terminal – the link there signs you in: /mc web")
        html = servers.read(os.path.join(HERE, "static", "index.html")) or ""
        html = html.replace("{{key}}", self.panel.key).replace("{{version}}", VERSION)
        self.send(200, html, "text/html; charset=utf-8", {
            "Content-Security-Policy": "default-src 'self'; img-src 'self' data: blob: https://cdn.modrinth.com; "
                                       "style-src 'self' 'unsafe-inline'; script-src 'self'; connect-src 'self'; "
                                       "frame-ancestors 'none'"})

    def locked(self, why):
        html = ("<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content='width=device-width'>"
                "<title>Lotus · Minecraft</title><link rel=icon href=/favicon.svg>"
                "<style>body{background:#0b0d0f;color:#e9ece9;font:16px/1.6 -apple-system,system-ui,sans-serif;"
                "display:grid;place-items:center;height:100vh;margin:0;text-align:center}code{background:#14181b;"
                "padding:6px 10px;border-radius:8px}</style><main><img src=/favicon.svg width=56 height=56 alt=''>"
                "<h1>Lotus · Minecraft</h1><p>%s</p></main>" % why.replace("/mc web", "<code>/mc web</code>"))
        self.send(401, html, "text/html; charset=utf-8")

    def static(self, path):
        if path == "/theme.css":
            name, t = self.panel.theme()
            css = ":root {\n" + "".join("  --%s: %d %d %d;\n" % (k, *v) for k, v in t.items()) + "}\n"
            return self.send(200, css, "text/css; charset=utf-8")
        if path == "/dotfont.txt":
            p = os.path.join(self.panel.root, "data", "dotfont.txt")
        elif path == "/favicon.svg":
            p = os.path.join(HERE, "static", "favicon.svg")
        else:
            rel = path[len("/static/"):]
            if ".." in rel.split("/") or rel.startswith("/") or "\\" in rel:
                return self.send(404, "Not found", "text/plain")
            p = os.path.join(HERE, "static", rel)
        if not os.path.isfile(p):
            return self.send(404, "Not found", "text/plain")
        ctype = {".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
                 ".svg": "image/svg+xml", ".txt": "text/plain; charset=utf-8", ".png": "image/png",
                 ".json": "application/json"}.get(os.path.splitext(p)[1], mimetypes.guess_type(p)[0] or "application/octet-stream")
        with open(p, "rb") as f:
            data = f.read()
        self.send(200, data, ctype, {"Cache-Control": "no-cache"})


# ── The routes ───────────────────────────────────────────────

@route("GET", r"/api/info")
def r_info(h):
    p = h.panel
    name, t = p.theme()
    ram = 0
    try:
        ram = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") // (1 << 30)
    except (ValueError, OSError, AttributeError):
        pass
    return h.ok({"version": VERSION, "home": p.home, "theme": name, "lan": p.lan, "lanMode": p.lan_mode,
                 "port": p.port, "servers": [s.summary() for s in p.all()], "os": os.uname().sysname.lower(),
                 "cores": os.cpu_count() or 1, "ramGb": ram, "mcp": {"url": "http://127.0.0.1:%d/mcp" % p.port}})


@route("GET", r"/api/market")
def r_market_any(h):
    """The marketplace before a server exists (the setup): for a kind and version."""
    import types
    kind = h.query.get("type", "paper")
    ver = h.query.get("version", "")
    if kind not in ("paper", "fabric") or not re.fullmatch(r"\d+(\.\d+)+", ver):
        return h.fail(400, "type")
    try:
        return h.ok(market.search(types.SimpleNamespace(type=kind, version=ver), h.query.get("q", "")[:100], 0,
                                  h.query.get("category", ""), h.panel.ua))
    except Exception:
        return h.fail(502, "modrinth")


@route("GET", r"/api/servers/([^/]+)")
def r_status(h, srv):
    st = srv.status()
    st["countdown"] = getattr(srv, "countdown", None)
    cfg = srv.cfg
    st["name"] = (cfg.get("server", "name") if cfg else None) or srv.id
    st["address"]["custom"] = cfg.get("server", "address") if cfg else None
    st["pending"] = len(market.pending(srv))
    st["kind"] = market.kind(srv)
    if st["kind"] == "plugins":
        there, port = market.geyser_quick(srv)
        if there:
            st["address"]["bedrock"] = {"ip": h.panel.lan or "localhost", "port": port}
    st["next"] = (schedule.upcoming(srv, cfg, done=h.panel.clock.sent.get(srv.id, ())) or [None])[0] if cfg else None
    return h.ok(st)


@route("POST", r"/api/servers/([^/]+)/power")
def r_power(h, srv):
    a = h.jbody().get("action")
    if a == "start":
        why = srv.start()
    elif a == "stop":
        why = srv.stop()
    elif a == "restart":
        why = srv.stop(then="start")
    elif a == "kill":
        why = srv.kill()
    elif a == "eula":
        with open(os.path.join(srv.dir, "eula.txt"), "w") as f:
            f.write("# Accepted in the Lotus web panel\neula=true\n")
        srv.problem = None
        why = None
    else:
        return h.fail(400, "action")
    return h.fail(409, why) if why else h.ok(srv.status())


@route("GET", r"/api/servers/([^/]+)/console")
def r_console(h, srv):
    since = int(h.query.get("since") or 0)
    srv.refresh(force=True)
    lines, last = srv.console(since)
    return h.ok({"lines": lines, "last": last, "canSend": srv.can_send(), "state": srv.state,
                 "history": srv.history() if since == 0 else None})


@route("POST", r"/api/servers/([^/]+)/console")
def r_send(h, srv):
    cmd = str(h.jbody().get("command", ""))[:1000]
    if not srv.can_send():
        return h.fail(409, "external" if srv.running() else "offline")
    return h.ok() if srv.send(cmd) else h.fail(409, "send")


@route("GET", r"/api/servers/([^/]+)/players")
def r_players(h, srv):
    d = srv.player_lists()
    d["online"] = srv.players_online() if srv.running() else []
    d["canSend"] = srv.can_send()
    d["state"] = srv.state
    return h.ok(d)


@route("POST", r"/api/servers/([^/]+)/players")
def r_player(h, srv):
    b = h.jbody()
    why = srv.player_action(str(b.get("action", "")), str(b.get("name", "")), str(b.get("reason", "")),
                            str(b.get("mode", "")))
    h.panel.sync(srv, force=True)
    return h.fail(409, why) if why else h.ok(srv.player_lists())


@route("GET", r"/api/servers/([^/]+)/settings")
def r_settings(h, srv):
    h.panel.sync(srv, force=True)
    cfg = srv.cfg
    vals = {k: cfg.get("world", k) for k in conf.WORLD}
    vals["port"] = cfg.get("server", "port")
    vals["memory"] = cfg.get("server", "memory")
    vals["name"] = cfg.get("server", "name")
    vals["address"] = cfg.get("server", "address")
    vals["plugin-messages"] = conf.section_values(cfg, "chat", conf.CHAT, conf.CHAT_DEFAULTS)["plugin-messages"]
    total = 0
    try:
        total = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") // (1 << 30)
    except (ValueError, OSError, AttributeError):
        pass
    return h.ok({"values": vals, "schema": {k: v[1] for k, v in conf.WORLD.items()}, "ramGb": total,
                 "running": srv.running()})


@route("POST", r"/api/servers/([^/]+)/settings")
def r_settings_set(h, srv):
    bad = h.panel.set_settings(srv, h.jbody())
    return h.ok({"bad": bad, "restart": srv.running()})


@route("GET", r"/api/servers/([^/]+)/look")
def r_look(h, srv):
    h.panel.sync(srv, force=True)
    cfg = srv.cfg
    return h.ok({"motd": cfg.get("look", "motd") or "", "motd2": cfg.get("look", "motd2") or "",
                 "icon": os.path.exists(os.path.join(srv.dir, "server-icon.png")), "plugin": srv.type == "paper",
                 "max": srv.props_load().get("max-players", "20"), "name": cfg.get("server", "name") or srv.id,
                 "welcome": conf.section_values(cfg, "welcome", conf.WELCOME, conf.WELCOME_DEFAULTS)})


@route("POST", r"/api/servers/([^/]+)/look")
def r_look_set(h, srv):
    b = h.jbody()
    h.panel.sync(srv, force=True)
    cfg = srv.cfg.copy()
    if isinstance(b.get("welcome"), dict):
        for k, v in b["welcome"].items():
            kind = conf.WELCOME.get(k)
            if not kind:
                continue
            if kind == "bool":
                cfg.set("welcome", k, "on" if v is True or conf.yes(v) else "off")
            else:
                cfg.set("welcome", k, str(v)[:300] or None)
        h.panel.save_cfg(srv, cfg)
        h.panel.update_plugin(srv, force=True)
        return h.ok({"live": srv.has_plugin()})
    m1, m2 = str(b.get("motd", ""))[:400], str(b.get("motd2", ""))[:400]
    cfg.set("look", "motd", m1)
    cfg.set("look", "motd2", m2 or None)
    srv.props_set({"motd": h.panel.props_motd(cfg)})
    h.panel.save_cfg(srv, cfg)
    h.panel.update_plugin(srv, force=True)
    return h.ok({"live": srv.has_plugin()})


@route("GET", r"/api/servers/([^/]+)/icon")
def r_icon(h, srv):
    p = os.path.join(srv.dir, "server-icon.png")
    if not os.path.isfile(p):
        return h.send(404, b"", "image/png")
    with open(p, "rb") as f:
        return h.send(200, f.read(), "image/png")


@route("PUT", r"/api/servers/([^/]+)/icon")
def r_icon_set(h, srv):
    data = h.body(300000)
    if not h.panel.check_icon(data):
        return h.fail(400, "icon")
    servers.write(os.path.join(srv.dir, "server-icon.png"), data)
    return h.ok({"live": srv.has_plugin()})


@route("DELETE", r"/api/servers/([^/]+)/icon")
def r_icon_del(h, srv):
    try:
        os.remove(os.path.join(srv.dir, "server-icon.png"))
    except OSError:
        pass
    return h.ok()


@route("GET", r"/api/servers/([^/]+)/plugins")
def r_plugins(h, srv):
    return h.ok({"kind": market.kind(srv), "installed": market.installed(srv), "pending": market.pending(srv),
                 "categories": market.CATEGORIES, "running": srv.running(), "version": srv.version,
                 "type": srv.type, "lan": h.panel.lan,
                 "bedrock": market.geyser_state(srv) if market.kind(srv) == "plugins" else None})


@route("GET", r"/api/servers/([^/]+)/market")
def r_market(h, srv):
    if not market.kind(srv):
        return h.fail(409, "vanilla")
    try:
        return h.ok(market.search(srv, h.query.get("q", "")[:100], h.query.get("offset", 0),
                                  h.query.get("category", ""), h.panel.ua))
    except Exception:
        return h.fail(502, "modrinth")


@route("GET", r"/api/servers/([^/]+)/updates")
def r_updates(h, srv):
    return h.ok({"updates": market.updates(srv, h.panel.ua)})


@route("POST", r"/api/servers/([^/]+)/plugins")
def r_plugin_do(h, srv):
    b = h.jbody()
    a = b.get("action")
    if a == "add":
        try:
            done = market.queue(srv, str(b.get("id", "")), h.panel.ua)
        except ValueError as e:
            return h.fail(409, "add", {"detail": str(e)})
        return h.ok({"added": done, "pending": market.pending(srv)})
    if a == "unqueue":
        market.unqueue(srv, str(b.get("id", "")))
        return h.ok({"pending": market.pending(srv)})
    if a == "remove":
        return h.ok({"installed": market.installed(srv)}) if market.remove(srv, str(b.get("file", ""))) \
            else h.fail(409, "remove")
    if a == "install":
        # now: a running server restarts (with a countdown when asked), a stopped one gets them right away
        when = b.get("when", "now")
        if not srv.running():
            return h.ok({"installed": market.apply(srv)})
        if when == "now":
            srv.stop(then="start")
            return h.ok({"restarting": True})
        mins = max(1, min(120, int(b.get("minutes") or 5)))
        schedule.plan(srv, "restart", time.time() + mins * 60)
        return h.ok({"planned": mins})
    return h.fail(400, "action")


@route("PUT", r"/api/servers/([^/]+)/upload")
def r_upload(h, srv):
    data = h.body(64 << 20)
    name, why = market.add_upload(srv, h.query.get("name", ""), data)
    return h.fail(409, why) if why else h.ok({"name": name, "pending": market.pending(srv)})


@route("GET", r"/api/servers/([^/]+)/board")
def r_board(h, srv):
    h.panel.sync(srv, force=True)
    cfg = srv.cfg
    st = h.panel.board_stats(srv)
    th = h.panel.theme_hex()
    name = cfg.get("server", "name") or srv.id
    addr = cfg.get("server", "address") or srv.address()["lan"] or srv.address()["here"]
    title, lines, mine, tops = board.resolve(srv, cfg, st, th, name, addr)
    data = st.all()
    return h.ok({
        "show": conf.yes(cfg.get("leaderboard", "show", "off")),
        "title": cfg.get("leaderboard", "title") or "",
        "colors": list(board.colors(cfg, th)),
        "bricks": board.bricks(cfg), "titleLegacy": title, "lines": lines, "mine": mine,
        "stats": [{"id": s, "icon": st.label(s)[0], "label": st.label(s)[1]} for s in conf.STATS
                  if s != "money" or st.has_money()],
        "tops": {s: st.top(s, 10, data) for s in conf.STATS if s in ("kills", "deaths", "playtime", "mined", "money",
                                                                     "mobkills", "jumps", "walked", "fish", "kd")},
        "players": len(data), "plugin": srv.type == "paper", "server": name,
        "money": board.money(1250, st.cur) if st.cur else None,
    })


@route("POST", r"/api/servers/([^/]+)/board")
def r_board_set(h, srv):
    b = h.jbody()
    h.panel.sync(srv, force=True)
    cfg = srv.cfg.copy()
    if "show" in b:
        cfg.set("leaderboard", "show", "on" if b["show"] else "off")
    if "title" in b:
        cfg.set("leaderboard", "title", str(b["title"])[:300] or None)
    if "colors" in b:
        cols = [c for c in b["colors"] if re.fullmatch(r"#[0-9a-fA-F]{6}", str(c))][:2]
        cfg.set("leaderboard", "colors", " ".join(cols) or None)
    if "bricks" in b:
        lines = []
        for br in b["bricks"][:15]:
            t = conf.board_text(br) if isinstance(br, dict) else str(br)
            if conf.board_line(t):
                lines.append(t)
        cfg.set_all("leaderboard", "line", lines)
    h.panel.save_cfg(srv, cfg)
    h.panel.update_plugin(srv, force=True)
    return r_board(h, srv)


# ── Money and the shop ──────────────────────────────────────

def _names(srv):
    return {e.get("uuid"): e.get("name") for e in srv.json_list("usercache.json") if e.get("uuid")}


@route("GET", r"/api/servers/([^/]+)/economy")
def r_economy(h, srv):
    h.panel.sync(srv, force=True)
    cfg = srv.cfg
    v = economy.values(cfg, srv.dir)
    pths = economy.paths(srv.dir)
    bal = economy.balances(srv.dir)
    names = _names(srv)
    top = sorted(bal.items(), key=lambda kv: -kv[1])
    rep = economy.read_json(pths["report"]) or {}
    b = srv.bridge if srv.has_plugin() else None
    log = economy.log(pths["log"], 40)
    return h.ok({
        "values": v, "explicitDupes": bool(cfg and cfg.get("economy", "allow-dupes")),
        "paperDupes": economy.paper_dupes(srv.dir), "plugin": srv.type == "paper", "running": srv.running(),
        "live": bool(b), "liveOn": bool(b and b.get("lotusEconomy")), "shopItems": b.get("shopItems") if b else None,
        "otherEconomy": bool(b and b.get("economy") and not b.get("lotusEconomy")),
        "vault": any(p.get("name", "").lower() == "vault" for p in market.installed(srv)),
        "report": {k: rep.get(k) for k in ("items", "rare", "fixes", "missing", "dupes", "version", "fromServer", "at")},
        "richest": [{"uuid": u, "name": names.get(u) or u[:8], "cents": c} for u, c in top[:10]],
        "accounts": len(bal), "total": sum(bal.values()), "log": log,
    })


@route("POST", r"/api/servers/([^/]+)/economy")
def r_economy_set(h, srv):
    b = h.jbody()
    h.panel.sync(srv, force=True)
    cfg = srv.cfg.copy()
    bad = {}
    for k, val in b.items():
        kind = conf.ECONOMY.get(k)
        if not kind:
            bad[k] = "unknown"
            continue
        cv = conf.check_kind(kind, val if not isinstance(val, bool) else ("on" if val else "off"))
        if cv is None or (kind == "text" and len(cv) > 24):
            bad[k] = "value"
            continue
        cfg.set("economy", k, cv)
    h.panel.save_cfg(srv, cfg)
    if "allow-dupes" in b and "allow-dupes" not in bad and not srv.running():
        h.panel.apply_dupes(srv)
    economy.rebuild(h.panel.root, srv.dir, economy.values(srv.cfg, srv.dir), force=True)
    h.panel.update_plugin(srv, force=True)
    return h.ok({"bad": bad, "restart": srv.running() and "allow-dupes" in b})


@route("GET", r"/api/servers/([^/]+)/prices")
def r_prices(h, srv):
    h.panel.sync(srv, force=True)
    v = economy.values(srv.cfg, srv.dir)
    economy.rebuild(h.panel.root, srv.dir, v)       # the plugin's file says the same as the page
    rows, rep = economy.prices_for(h.panel.root, srv.dir, v)
    out = []
    for k in sorted(rows):
        r = rows[k]
        out.append({"item": k, "name": r["name"], "cat": r["cat"], "buy": r["buy"], "sell": r["sell"], "dupe": r["dupe"],
                    "off": bool(r.get("off")), "own": bool(r.get("own")), "share": r.get("share")})
    return h.ok({"rows": out, "missing": rep.get("missing", []), "fixes": rep.get("fixes", []),
                 "cats": [c for c, _ in economy.CATEGORIES] + ["books", "misc"], "fromServer": rep.get("fromServer"),
                 "symbol": v["symbol"], "decimals": conf.yes(v["decimals"])})


@route("POST", r"/api/servers/([^/]+)/prices")
def r_prices_set(h, srv):
    b = h.jbody()
    item = str(b.get("item", ""))
    head, at, rest = item.partition("@")
    item = head.upper() + at + rest.lower()
    if not (re.fullmatch(r"[A-Z0-9_]{1,64}", item) or re.fullmatch(r"ENCHANTED_BOOK@[a-z0-9_.:/-]{1,60}:\d{1,2}", item)):
        return h.fail(400, "item")
    p = economy.paths(srv.dir)["own"]
    own = economy.load_own(p)
    o = own.get(item, {"buy": None, "sell": None, "off": False})
    if b.get("reset"):
        own.pop(item, None)
    else:
        for k in ("buy", "sell"):
            if k in b:
                if b[k] is None or b[k] == "":
                    o[k] = None
                else:
                    c = conf.coins(b[k]) if not isinstance(b[k], int) else b[k]
                    if c is None or c < 0:
                        return h.fail(400, k)
                    o[k] = c
        if "off" in b:
            o["off"] = bool(b["off"])
        own[item] = o
    economy.save_own(p, own)
    economy.rebuild(h.panel.root, srv.dir, economy.values(srv.cfg, srv.dir), force=True)
    return r_prices(h, srv)


@route("POST", r"/api/servers/([^/]+)/money")
def r_money(h, srv):
    b = h.jbody()
    name, act = str(b.get("name", "")).strip(), str(b.get("action", ""))
    cents = conf.coins(b.get("amount"))
    if not re.fullmatch(r"[A-Za-z0-9_]{1,16}", name) or act not in ("give", "take", "set") or cents is None:
        return h.fail(400, "bad")
    amount = "%d.%02d" % (cents // 100, cents % 100)
    if srv.running():
        if not (srv.has_plugin() and (srv.bridge or {}).get("lotusEconomy")):
            return h.fail(409, "economy")
        if not srv.can_send():
            return h.fail(409, "external")
        return h.ok() if srv.send("lotus:eco %s %s %s" % (act, name, amount), echo=False) else h.fail(409, "send")
    uid = None
    for e in srv.json_list("usercache.json"):
        if e.get("name", "").lower() == name.lower():
            uid = e.get("uuid")
    if not uid:
        return h.fail(404, "player")
    bal = economy.balances(srv.dir)
    now = bal.get(uid, conf.coins(economy.values(srv.cfg, srv.dir)["start"]) or 0)
    new = now + cents if act == "give" else max(0, now - cents) if act == "take" else cents
    if not economy.set_balance(srv.dir, uid, new):
        return h.fail(409, "file")
    return h.ok({"cents": new})


# ── World events ────────────────────────────────────────────

@route("GET", r"/api/servers/([^/]+)/events")
def r_events(h, srv):
    h.panel.sync(srv, force=True)
    v, evs = events.settings(srv.cfg)
    d = events._state(srv)
    last = d.get("last", {})
    b = srv.bridge if srv.has_plugin() else None
    live = (b or {}).get("events") or {}
    level = h.panel.level(srv)
    for e in evs:
        e["next"] = events.next_start(e, last.get(e["id"])) if e["when"] != "manual" else None
        e["last"] = last.get(e["id"])
    run = events.running(srv)
    return h.ok({
        "values": v, "events": evs, "running": run, "history": events.history(srv)[:10],
        "kinds": {k: {x: y for x, y in m.items() if x != "options"} for k, m in events.KINDS.items()},
        "options": {k: {o: {"type": t[0], "default": t[1], "min": t[2], "max": t[3]} for o, t in m["options"].items()}
                    for k, m in events.KINDS.items()},
        "biomes": events.BIOMES, "blocks": events.BLOCKS,
        "plugin": srv.type == "paper", "running_server": srv.running(),
        "generator": {"set": events.generator(srv.dir, level), "active": level in (live.get("generator") or []),
                      "world": level},
        "chunks": live.get("chunks") if run and live.get("id") == "%s-%d" % (run["id"], run["started"]) else None,
    })


@route("POST", r"/api/servers/([^/]+)/events")
def r_events_set(h, srv):
    b = h.jbody()
    a = b.get("action")
    h.panel.sync(srv, force=True)
    cfg = srv.cfg.copy()
    if a == "settings":
        for k in ("on", "announce", "bar"):
            if k in b:
                cfg.set("events", k, "on" if b[k] else "off")
        h.panel.save_cfg(srv, cfg)
        why = h.panel.apply_events(srv)
        if why:
            cfg.set("events", "on", "off")
            h.panel.save_cfg(srv, cfg)
            return h.fail(409, "generator", {"detail": why.split(":", 1)[1]})
        h.panel.update_plugin(srv, force=True)
        return r_events(h, srv)
    if a == "save":
        lines = []
        for e in (b.get("events") or [])[:30]:
            if not isinstance(e, dict) or e.get("kind") not in events.KINDS:
                continue
            e = {"name": str(e.get("name") or "Event")[:40], "kind": e["kind"],
                 "seconds": max(10, min(86400, int(e.get("seconds") or 600))), "when": conf.event_when(e.get("when")) or "manual",
                 "options": events.clean_options(e["kind"], e.get("options"))}
            lines.append(conf.event_text(e))
        cfg.set_all("events", "event", lines)
        h.panel.save_cfg(srv, cfg)
        return r_events(h, srv)
    if a == "start":
        if not srv.running():
            return h.fail(409, "offline")
        _, evs = events.settings(srv.cfg)
        e = next((x for x in evs if x["id"] == b.get("id")), None)
        if not e:
            return h.fail(404, "event")
        if events.running(srv):
            events.stop(h.panel, srv, "another")
        events.start(h.panel, srv, e, "panel")
        return r_events(h, srv)
    if a == "stop":
        events.stop(h.panel, srv, "stopped")
        return r_events(h, srv)
    return h.fail(400, "action")


# ── The spawn island ────────────────────────────────────────

@route("GET", r"/api/islands")
def r_islands_all(h):
    """Lotus' own designs – for the setup, before there is a server"""
    return h.ok({"designs": islands.designs(h.panel.root, os.path.join(h.panel.state, "none"))})


@route("GET", r"/api/islands/([a-z0-9-]+)\.png")
def r_islands_png(h, did):
    png = islands.picture(h.panel.root, os.path.join(h.panel.state, "none"), did)
    if png is None:
        return h.send(404, b"", "image/png")
    return h.send(200, png, "image/png")


@route("GET", r"/api/servers/([^/]+)/island")
def r_island(h, srv):
    h.panel.sync(srv, force=True)
    v = islands.values(srv.cfg)
    b = srv.bridge if srv.has_plugin() else None
    return h.ok({"values": v, "designs": islands.designs(h.panel.root, srv.dir), "plugin": srv.type == "paper",
                 "running": srv.running(), "live": (b or {}).get("island"),
                 "want": islands.plugin_settings(h.panel.root, srv.dir, v).get("generation")})


@route("POST", r"/api/servers/([^/]+)/island")
def r_island_set(h, srv):
    b = h.jbody()
    h.panel.sync(srv, force=True)
    cfg = srv.cfg.copy()
    bad = {}
    for k, val in b.items():
        if k == "rebuild":
            cur = islands.values(cfg)
            cfg.set("island", "build", str(int(cur["build"]) + 1))
            continue
        if k in ("x", "z") and val in (None, ""):
            cfg.set("island", k, None)
            continue
        kind = conf.ISLAND.get(k)
        if not kind or k == "build":
            bad[k] = "unknown"
            continue
        cv = conf.check_kind(kind, val if not isinstance(val, bool) else ("on" if val else "off"))
        if cv is None or (k == "design" and not islands.path_of(h.panel.root, srv.dir, cv)):
            bad[k] = "value"
            continue
        cfg.set("island", k, cv)
    h.panel.save_cfg(srv, cfg)
    h.panel.update_plugin(srv, force=True)
    return h.ok({"bad": bad})


@route("GET", r"/api/servers/([^/]+)/island/designs/([a-z0-9-]+)\.png")
def r_island_png(h, srv, did):
    png = islands.picture(h.panel.root, srv.dir, did)
    if png is None:
        return h.send(404, b"", "image/png")
    return h.send(200, png, "image/png")


@route("PUT", r"/api/servers/([^/]+)/island/upload")
def r_island_upload(h, srv):
    data = h.body(islands.OWN_MAX)
    try:
        did = islands.add_own(srv.dir, h.query.get("name", ""), data)
    except litematic.Bad as e:
        return h.fail(400, "litematic", {"detail": str(e)})
    return h.ok({"id": did, "designs": islands.designs(h.panel.root, srv.dir)})


@route("DELETE", r"/api/servers/([^/]+)/island/designs/([a-z0-9-]+)")
def r_island_del(h, srv, did):
    if islands.values(srv.cfg)["design"] == did:
        return h.fail(409, "chosen")
    if not islands.remove_own(srv.dir, did):
        return h.fail(404, "design")
    return h.ok({"designs": islands.designs(h.panel.root, srv.dir)})


@route("GET", r"/api/servers/([^/]+)/stats")
def r_stats(h, srv):
    rng = h.query.get("range", "1h")
    return h.ok(srv.series(rng if rng in ("1h", "24h", "7d") else "1h"))


@route("GET", r"/api/servers/([^/]+)/map")
def r_map(h, srv):
    base = os.path.join(srv.plugin_dir(), "map")
    worlds = []
    try:
        for w in sorted(os.listdir(base)):
            d = os.path.join(base, w)
            if not os.path.isdir(d) or not servers.SAFE_NAME.match(w):
                continue
            tiles = []
            for f in os.listdir(d):
                m = re.fullmatch(r"(-?\d+)_(-?\d+)\.png", f)
                if m:
                    tiles.append([int(m.group(1)), int(m.group(2)), int(os.path.getmtime(os.path.join(d, f)))])
            worlds.append({"name": w, "tiles": tiles})
    except OSError:
        pass
    b = srv.bridge or {}
    return h.ok({"worlds": worlds, "players": srv.players_online() if srv.running() else [],
                 "info": b.get("worlds", []), "plugin": srv.type == "paper", "size": 256})


@route("GET", r"/api/servers/([^/]+)/map/([^/]+)/(-?\d+)_(-?\d+)\.png")
def r_tile(h, srv, world, x, z):
    if not servers.SAFE_NAME.match(world) or world.startswith("."):
        return h.send(404, b"", "image/png")
    p = os.path.join(srv.plugin_dir(), "map", world, "%d_%d.png" % (int(x), int(z)))
    if not os.path.isfile(p):
        return h.send(404, b"", "image/png")
    with open(p, "rb") as f:
        return h.send(200, f.read(), "image/png", {"Cache-Control": "no-cache"})


@route("GET", r"/api/servers/([^/]+)/schedule")
def r_schedule(h, srv):
    h.panel.sync(srv, force=True)
    cfg = srv.cfg
    return h.ok({"upcoming": schedule.upcoming(srv, cfg, done=h.panel.clock.sent.get(srv.id, ())),
                 "daily": cfg.get("schedule", "restart") or "off",
                 "dailyUpdate": conf.yes(cfg.get("schedule", "update", "off")),
                 "warn": schedule.warnings(cfg), "countdown": getattr(srv, "countdown", None),
                 "every": cfg.get("announcements", "every") or "off",
                 "messages": cfg.all("announcements", "message"), "plugin": srv.has_plugin(),
                 "now": int(time.time())})


@route("POST", r"/api/servers/([^/]+)/schedule")
def r_schedule_set(h, srv):
    b = h.jbody()
    a = b.get("action")
    if a == "plan":
        what = b.get("what", "restart")
        if b.get("at"):
            at = float(b["at"])
        else:
            at = time.time() + max(10, min(7 * 86400, int(float(b.get("minutes", 5)) * 60)))
        if at < time.time() + 5:
            return h.fail(400, "past")
        return h.ok(schedule.plan(srv, what, at))
    if a == "cancel":
        n = schedule.cancel(srv, b.get("id"))
        if b.get("id") == "daily" or not b.get("id"):
            h.panel.clock.sent.setdefault(srv.id, set()).add(
                ("daily", schedule.daily(srv.cfg, time.time()) or 0))
        if getattr(srv, "countdown", None) and srv.has_plugin():
            srv.inbox({"type": "chat", "text": mctext.legacy("&8[&dLotus&8] &7The planned restart was cancelled.")})
        srv.countdown = None
        h.panel.update_plugin(srv, force=True)
        return h.ok({"cancelled": n})
    if a == "daily":
        cfg = srv.cfg.copy()
        t = str(b.get("time", "off"))
        cfg.set("schedule", "restart", t if conf.clock(t) else "off")
        if "update" in b:
            cfg.set("schedule", "update", "on" if b["update"] else "off")
        h.panel.save_cfg(srv, cfg)
        return h.ok()
    if a == "warn":
        cfg = srv.cfg.copy()
        ws = [w for w in (conf.duration(x) for x in b.get("warn", [])) if w]
        cfg.set("schedule", "warn", " ".join("%dm" % (w // 60) if w % 60 == 0 else "%ds" % w for w in ws) or None)
        h.panel.save_cfg(srv, cfg)
        return h.ok()
    if a == "announcements":
        cfg = srv.cfg.copy()
        cfg.set("announcements", "every", str(b.get("every") or "off"))
        cfg.set_all("announcements", "message", [str(m)[:300] for m in b.get("messages", []) if str(m).strip()][:20])
        h.panel.save_cfg(srv, cfg)
        return h.ok()
    return h.fail(400, "action")


@route("POST", r"/api/servers/([^/]+)/announce")
def r_announce(h, srv):
    b = h.jbody()
    why = h.panel.announce(srv, str(b.get("title", ""))[:300], str(b.get("subtitle", ""))[:300], b.get("sound", True))
    return h.fail(409, why) if why else h.ok()


@route("GET", r"/api/servers/([^/]+)/dashboard")
def r_dash(h, srv):
    h.panel.sync(srv, force=True)
    w = conf.widgets(srv.cfg.get("dashboard", "widgets") or conf.DEFAULT_WIDGETS)
    return h.ok({"widgets": [{"id": i, "size": s} for i, s in w], "all": conf.WIDGETS})


@route("POST", r"/api/servers/([^/]+)/dashboard")
def r_dash_set(h, srv):
    b = h.jbody()
    parts = []
    for w in b.get("widgets", [])[:24]:
        if isinstance(w, dict) and w.get("id") in conf.WIDGETS:
            parts.append("%s %s" % (w["id"], w.get("size") if w.get("size") in ("s", "m", "l") else "m"))
    cfg = srv.cfg.copy()
    cfg.set("dashboard", "widgets", ", ".join(parts))
    h.panel.save_cfg(srv, cfg)
    return h.ok()


@route("GET", r"/api/servers/([^/]+)/config")
def r_cfg(h, srv):
    h.panel.sync(srv, force=True)
    text = servers.read(os.path.join(srv.dir, "lotus.txt")) or srv.cfg.text()
    return h.ok({"text": text, "problems": conf.problems(conf.Config.parse(text)),
                 "path": os.path.join(srv.dir, "lotus.txt")})


@route("POST", r"/api/servers/([^/]+)/config")
def r_cfg_set(h, srv):
    text = str(h.jbody().get("text", ""))[:200000]
    bad = h.panel.set_cfg_text(srv, text)
    return h.ok({"problems": bad})


@route("GET", r"/api/presets")
def r_presets(h):
    return h.ok({"presets": conf.presets(h.panel.root, h.panel.home)})


@route("POST", r"/api/presets/check")
def r_preset_check(h):
    text = str(h.jbody().get("text", ""))[:200000]
    c = conf.Config.parse(text)
    return h.ok({"problems": conf.problems(c), "sections": {k: v for k, v in c.sec.items()}})


@route("GET", r"/api/versions")
def r_versions(h):
    kind = h.query.get("type", "paper")
    if kind not in setup.TYPES:
        return h.fail(400, "type")
    try:
        return h.ok({"versions": setup.versions(kind, h.panel.ua)})
    except Exception:
        return h.fail(502, "offline")


@route("GET", r"/api/java")
def r_java(h):
    v = h.query.get("version", "")
    try:
        major, _ = setup.java_need(v, h.panel.ua)
    except Exception:
        return h.fail(502, "offline")
    if not major:
        return h.fail(404, "version")
    home = setup.find_java(h.panel.root, major)
    return h.ok({"major": major, "home": home, "label": setup.java_label(home) if home else None})


@route("POST", r"/api/create")
def r_create(h):
    b = h.jbody()
    job = h.panel.new_job("create")

    def run():
        try:
            setup.create(h.panel, job, b)
        except ValueError as e:
            job.error = str(e)
        except Exception as e:
            job.error = "failed"
            job.data["detail"] = str(e)[:300]
            h.panel.log(traceback.format_exc())
        finally:
            job.done = True
            job.at = time.time()
            h.panel.scan(force=True)
    threading.Thread(target=run, daemon=True).start()
    return h.ok({"job": job.id})


@route("GET", r"/api/jobs/([a-f0-9]+)")
def r_job(h, jid):
    job = h.panel.jobs.get(jid)
    return h.ok(job.view()) if job else h.fail(404, "job")


@route("GET", r"/api/skin/([^/]+)")
def r_skin(h, who):
    data = h.panel.skin(who)
    if not data:
        return h.send(404, b"", "image/png", {"Cache-Control": "max-age=600"})
    return h.send(200, data, "image/png", {"Cache-Control": "max-age=86400"})


@route("GET", r"/api/mcp")
def r_mcp_info(h):
    import mcp
    return h.ok({"tools": [{"name": t["name"], "description": t["description"]} for t in mcp.TOOLS],
                 "url": "http://127.0.0.1:%d/mcp" % h.panel.port, "key": h.panel.key,
                 "command": "lotus mc mcp", "bin": h.panel.bin})


# ── Running it ───────────────────────────────────────────────

class PanelServer(ThreadingHTTPServer):
    daemon_threads = True

    def server_bind(self):
        # http.server would look up this computer's full name here (socket.getfqdn) – on some Macs that waits for
        # name servers for many seconds before the panel answers; the address itself is all it needs
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[0], self.server_address[1]

    def handle_error(self, request, client_address):
        pass                                    # a browser that went away in the middle of an answer


def serve():
    panel = Panel()
    Handler.panel = panel
    host = "0.0.0.0" if panel.lan_mode else "127.0.0.1"
    want = os.environ.get("LOTUS_MC_WEB_PORT")
    ports = [int(want)] if want and want.isdigit() else list(PORTS)
    httpd = None
    for p in ports:
        try:
            httpd = PanelServer((host, p), Handler)
            panel.port = p
            break
        except OSError:
            continue
    if not httpd:
        print("No free port for the panel", file=sys.stderr)
        sys.exit(1)
    httpd.daemon_threads = True
    info = os.path.join(panel.state, "panel.json")
    servers.write(info, json.dumps({"pid": os.getpid(), "port": panel.port, "lan": panel.lan_mode,
                                    "started": int(time.time()), "version": VERSION}), 0o600)

    def bye(*_):
        try:
            if json.loads(servers.read(info) or "{}").get("pid") == os.getpid():
                os.remove(info)
        except (OSError, ValueError):
            pass
        os._exit(0)
    signal.signal(signal.SIGTERM, bye)
    signal.signal(signal.SIGINT, bye)
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
    panel.log("Panel on port %d (%s)" % (panel.port, VERSION))
    threading.Thread(target=panel.loop, daemon=True).start()

    def pictures():
        # the island designs' pictures, drawn once now – the setup and the Island page show them at once
        none = os.path.join(panel.state, "none")
        for d in islands.designs(panel.root, none):
            try:
                islands.picture(panel.root, none, d["id"])
            except Exception:
                pass
    threading.Thread(target=pictures, daemon=True).start()
    print("http://127.0.0.1:%d/?key=%s" % (panel.port, panel.key), flush=True)
    httpd.serve_forever()


def mcp_stdio():
    """MCP over stdin/stdout for AI programs: each message goes to the running panel's /mcp."""
    state = os.path.join(env_dir("LOTUS_STATE", os.path.expanduser("~/.local/state/lotus")), "mc-web")
    try:
        info = json.loads(servers.read(os.path.join(state, "panel.json")) or "{}")
        key = (servers.read(os.path.join(state, "key")) or "").strip()
    except ValueError:
        info, key = {}, ""
    url = "http://127.0.0.1:%d/mcp" % int(info.get("port") or 0)
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = urllib.request.Request(url, data=line.encode("utf-8"), method="POST", headers={
                "Content-Type": "application/json", "Accept": "application/json, text/event-stream",
                "Authorization": "Bearer " + key, "Host": "127.0.0.1:%d" % int(info.get("port") or 0)})
            with urllib.request.urlopen(req, timeout=120) as r:
                body = r.read().decode("utf-8")
            if body.strip():
                sys.stdout.write(body.strip() + "\n")
                sys.stdout.flush()
        except Exception as e:
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if "id" in msg:
                sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": msg["id"], "error": {
                    "code": -32000, "message": "The Lotus Minecraft panel is not running – start it with: lotus mc web "
                                               "(%s)" % str(e)[:120]}}) + "\n")
                sys.stdout.flush()


if __name__ == "__main__":
    if "--mcp-stdio" in sys.argv:
        mcp_stdio()
    else:
        serve()
