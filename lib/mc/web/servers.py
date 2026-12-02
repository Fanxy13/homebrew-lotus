"""One Minecraft server for the web panel: whether it runs, its console, its players, its numbers, its files.

It works the way the terminal's control center does (lib/mc/control.zsh), so both can watch the same server:
lib/mc/run.zsh runs it in the background, its console is the pipe .lotus/console, what it prints goes to
.lotus/console.log, and .lotus/pid, wrapper and exit say how it is. A server started some other way is found
by its working folder and shown from logs/latest.log, without a console to write to.
"""
import collections
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import threading
import time
import urllib.request
import uuid as uuidlib

import conf
import mctext

ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
STAMP = re.compile(r"^\[(\d\d:\d\d:\d\d)[^\]]*\]\s*(?:\[[^\]]*\]\s*)?:?\s*(.*)$")
NAME = r"[A-Za-z0-9_.*]{1,17}"
DEATH = re.compile(r"^(" + NAME + r") (was |died|drowned|fell |burned|blew up|hit the ground|went up in flames|walked into|"
                   r"suffocated|starved|froze|withered|experienced kinetic|tried to swim|discovered the floor|"
                   r"didn't want to live|left the confines|went off with a bang|was killed)")
SAFE_NAME = re.compile(r"^[A-Za-z0-9._ -]{1,64}$")
PLAYER = re.compile(r"^[A-Za-z0-9_]{1,16}$")
LOG_KEEP = 4000


def read(path, limit=4 << 20):
    try:
        with open(path, "rb") as f:
            return f.read(limit).decode("utf-8", "replace")
    except OSError:
        return None


def write(path, text, mode=None):
    """Written whole or not at all: a temporary file next to it, then moved over it."""
    tmp = "%s.%d.part" % (path, os.getpid())
    data = text.encode("utf-8") if isinstance(text, str) else text
    with open(tmp, "wb") as f:
        f.write(data)
    if mode is not None:
        os.chmod(tmp, mode)
    os.replace(tmp, path)


def alive(pid):
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


def comm(pid):
    try:
        return subprocess.run(["ps", "-o", "comm=", "-p", str(pid)], capture_output=True, text=True,
                              timeout=3).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


_CWDS = [0.0, {}]


def java_cwds():
    """Running java programs with their working folder: {pid: folder} – asked once for every server, every 8 s."""
    if time.time() - _CWDS[0] < 8:
        return dict(_CWDS[1])
    out = _scan_cwds()
    _CWDS[0], _CWDS[1] = time.time(), out
    return dict(out)


def _scan_cwds():
    out = {}
    if os.path.isdir("/proc/self"):
        for d in os.listdir("/proc"):
            if not d.isdigit():
                continue
            try:
                with open("/proc/%s/comm" % d) as f:
                    if f.read().strip() != "java":
                        continue
                out[int(d)] = os.path.realpath("/proc/%s/cwd" % d)
            except OSError:
                pass
        return out
    try:
        r = subprocess.run(["lsof", "-a", "-d", "cwd", "-c", "java", "-Fpn"], capture_output=True, text=True,
                           timeout=8)
    except (OSError, subprocess.SubprocessError):
        return out
    pid = 0
    for line in r.stdout.splitlines():
        if line.startswith("p"):
            pid = int(line[1:] or 0)
        elif line.startswith("n") and pid:
            out[pid] = line[1:]
    return out


def lan_ip():
    """This computer's address in its network (a UDP socket that is only connected – nothing is sent)."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))
        ip = s.getsockname()[0]
        return None if ip.startswith("127.") else ip
    except OSError:
        return None
    finally:
        s.close()


# ── server.properties as Java writes it ──────────────────────

def prop_escape(v, key=False):
    out = []
    for i, c in enumerate(str(v)):
        o = ord(c)
        if c == "\\":
            out.append("\\\\")
        elif c == "\n":
            out.append("\\n")
        elif c in "=:" and key:
            out.append("\\" + c)
        elif c in "#!" and i == 0:
            out.append("\\" + c)
        elif o < 32:
            continue
        elif o < 127:
            out.append(c)
        elif o > 0xFFFF:
            o -= 0x10000
            out.append("\\u%04X\\u%04X" % (0xD800 + (o >> 10), 0xDC00 + (o & 0x3FF)))
        else:
            out.append("\\u%04X" % o)
    return "".join(out)


def prop_unescape(s):
    out = []
    i = 0
    while i < len(s):
        c = s[i]
        if c == "\\" and i + 1 < len(s):
            n = s[i + 1]
            if n == "u" and re.fullmatch(r"[0-9A-Fa-f]{4}", s[i + 2:i + 6] or ""):
                out.append(chr(int(s[i + 2:i + 6], 16)))
                i += 6
                continue
            out.append({"n": "\n", "t": "\t", "r": "\r", "f": "\f"}.get(n, n))
            i += 2
            continue
        out.append(c)
        i += 1
    t = "".join(out)
    # surrogate pairs written as two \u escapes
    return t.encode("utf-16", "surrogatepass").decode("utf-16", "replace")


def props_parse(text):
    out = {}
    for line in (text or "").splitlines():
        l = line.lstrip()
        if not l or l[0] in "#!" or "=" not in l:
            continue
        k, v = l.split("=", 1)
        out[prop_unescape(k.strip())] = prop_unescape(v)
    return out


def props_update(text, changes):
    """server.properties with some keys changed (or added at the end) – every other line stays as it was."""
    lines = (text or "").splitlines()
    done = set()
    out = []
    for line in lines:
        l = line.lstrip()
        if l and l[0] not in "#!" and "=" in l:
            k = prop_unescape(l.split("=", 1)[0].strip())
            if k in changes:
                done.add(k)
                if changes[k] is not None:
                    out.append("%s=%s" % (prop_escape(k, True), prop_escape(changes[k])))
                continue
        out.append(line)
    for k, v in changes.items():
        if k not in done and v is not None:
            out.append("%s=%s" % (prop_escape(k, True), prop_escape(v)))
    return "\n".join(out) + "\n"


# ── Players by name: their UUID ──────────────────────────────

def offline_uuid(name):
    """The UUID an offline-mode server gives a name (version 3, from "OfflinePlayer:<name>")."""
    import hashlib
    h = bytearray(hashlib.md5(("OfflinePlayer:" + name).encode("utf-8")).digest())
    h[6] = (h[6] & 0x0F) | 0x30
    h[8] = (h[8] & 0x3F) | 0x80
    return str(uuidlib.UUID(bytes=bytes(h)))


def dashed(u):
    u = u.replace("-", "").lower()
    return "%s-%s-%s-%s-%s" % (u[:8], u[8:12], u[12:16], u[16:20], u[20:]) if len(u) == 32 else u


def mojang_uuid(name, ua):
    """A player's UUID from Mojang (online-mode servers) → (uuid, name as Mojang writes it), or None."""
    try:
        req = urllib.request.Request("https://api.mojang.com/users/profiles/minecraft/" + name,
                                     headers={"User-Agent": ua})
        with urllib.request.urlopen(req, timeout=8) as r:
            if r.status != 200:
                return None
            d = json.loads(r.read(4096).decode("utf-8"))
        return dashed(d["id"]), d.get("name", name)
    except Exception:
        return None


class Server:
    def __init__(self, panel, path):
        self.panel = panel
        self.dir = os.path.realpath(path)
        self.id = os.path.basename(self.dir)
        self.s = os.path.join(self.dir, ".lotus")
        self.lock = threading.RLock()
        self.type, self.version = "vanilla", ""
        self.state, self.mode = "stopped", None
        self.pid = self.wrap = self.xpid = 0
        self.want_stop = False
        self.stop_at = 0
        self.restart_after = None        # what to do once it stopped: "start"
        self.problem = None
        self.ready = False
        self.log_stop = False
        self.progress = 0
        self.exit = -1
        self.log_path = None
        self.log_off = 0
        self.log_part = b""
        self.lines = collections.deque(maxlen=LOG_KEEP)
        self.line_no = 0
        self.events = collections.deque(maxlen=80)
        self.log_players = collections.OrderedDict()
        self.probe_at = 0.0
        self.ext_at = 0.0
        self.bridge = None
        self.bridge_at = 0
        self.cpu = self.rss = self.up = 0
        self.world_kb = -1
        self.size_at = 0.0
        self.fine = collections.deque(maxlen=720)
        self.coarse = collections.deque(maxlen=10080)
        self.minute = []
        self.sample_at = 0.0
        self.props = {}
        self.props_stamp = None
        self.cfg = None
        self.cfg_stamp = None
        self.applying = None
        self.detect()
        self.load_stats()

    # ── What it is ──────────────────────────────────────────

    def detect(self):
        conf_txt = read(os.path.join(self.s, "server.conf")) or ""
        for line in conf_txt.splitlines():
            if line.startswith("type="):
                self.type = line[5:].strip() or self.type
            elif line.startswith("version="):
                self.version = line[8:].strip()
        if not conf_txt:
            if os.path.isdir(os.path.join(self.dir, "libraries", "io", "papermc")) or \
                    os.path.exists(os.path.join(self.dir, "config", "paper-global.yml")):
                self.type = "paper"
            elif os.path.exists(os.path.join(self.dir, "fabric-server-launch.jar")):
                self.type = "fabric"
            m = re.match(r"(vanilla|paper|fabric)-([0-9][0-9.]*)", self.id)
            if m:
                self.type, self.version = m.group(1), m.group(2)

    def save_conf(self):
        os.makedirs(self.s, exist_ok=True)
        write(os.path.join(self.s, "server.conf"), "type=%s\nversion=%s\n" % (self.type, self.version))

    def xmx(self):
        sc = read(os.path.join(self.dir, "start.command")) or ""
        m = re.search(r"-Xmx(\d+)([GgMm])", sc)
        if not m:
            return 0
        n = int(m.group(1))
        return n * 1024 if m.group(2) in "Gg" else n

    def java(self):
        sc = read(os.path.join(self.dir, "start.command")) or ""
        m = re.search(r'^exec "([^"]+)"', sc, re.M)
        return m.group(1) if m else "java"

    def set_memory(self, mem):
        """-Xms and -Xmx in start.command – from the next start."""
        p = os.path.join(self.dir, "start.command")
        sc = read(p)
        if sc is None or not conf.memory(mem):
            return False
        mem = conf.memory(mem)
        sc2 = re.sub(r"-Xms\d+[GgMm]", "-Xms" + mem, re.sub(r"-Xmx\d+[GgMm]", "-Xmx" + mem, sc))
        if sc2 != sc:
            write(p, sc2, 0o755)
        return True

    def props_load(self):
        p = os.path.join(self.dir, "server.properties")
        try:
            st = os.stat(p)
        except OSError:
            self.props, self.props_stamp = {}, None
            return self.props
        stamp = (st.st_mtime_ns, st.st_size)
        if stamp != self.props_stamp:
            self.props = props_parse(read(p) or "")
            self.props_stamp = stamp
        return self.props

    def props_set(self, changes):
        p = os.path.join(self.dir, "server.properties")
        text = props_update(read(p) or "", changes)
        write(p, text)
        write(os.path.join(self.s, "props.last"), text)
        self.props_stamp = None
        self.props_load()

    def port(self):
        try:
            return int(self.props_load().get("server-port", "25565"))
        except ValueError:
            return 25565

    def eula(self):
        return "eula=true" in (read(os.path.join(self.dir, "eula.txt")) or "").replace(" ", "").lower()

    # ── Whether it runs ─────────────────────────────────────

    def probe(self):
        pid = wrap = 0
        try:
            pid = int((read(os.path.join(self.s, "pid")) or "0").strip() or 0)
        except ValueError:
            pid = 0
        try:
            wrap = int((read(os.path.join(self.s, "wrapper")) or "0").strip() or 0)
        except ValueError:
            wrap = 0
        # a pid file from before a restart of the computer can name another program
        if pid and pid != self.pid and not re.search(r"java|start\.command|zsh", comm(pid)):
            pid = 0
        if wrap and wrap != self.wrap and "zsh" not in comm(wrap):
            wrap = 0
        pid = pid if alive(pid) else 0
        wrap = wrap if alive(wrap) else 0
        self.pid, self.wrap = pid, wrap
        if pid or wrap:
            if self.mode != "ours":
                self.mode = "ours"
                self.log_open(os.path.join(self.s, "console.log"))
            if self.want_stop or self.log_stop:
                self.state = "stopping"
            elif not pid:
                self.state = "preparing"
            elif self.ready:
                self.state = "running"
            else:
                self.state = "starting"
            return
        if self.mode == "external" and alive(self.xpid):
            self.pid = self.xpid
            self.state = "stopping" if self.want_stop else "running"
            return
        now = time.time()
        if self.mode not in ("ours", "external") and now - self.ext_at > 10:
            self.ext_at = now
            found = [p for p, d in java_cwds().items() if os.path.realpath(d) == self.dir]
            if found:
                self.pid = self.xpid = found[0]
                if self.mode != "external":
                    self.mode = "external"
                    self.log_open(os.path.join(self.dir, "logs", "latest.log"))
                self.state = "stopping" if self.want_stop else "running"
                return
        if self.state not in ("stopped", "crashed") or self.mode is None:
            try:
                self.exit = int((read(os.path.join(self.s, "exit")) or "-1").strip() or -1)
            except ValueError:
                self.exit = -1
            if self.want_stop or self.exit <= 0 or self.exit in (130, 143):
                self.state = "stopped"
            else:
                self.state = "crashed"
            if self.mode is None and not os.path.exists(os.path.join(self.s, "exit")):
                self.state = "stopped"
            if self.mode in (None, "external"):
                self.log_open(os.path.join(self.s, "console.log"))
            self.mode = "stopped"
            self.want_stop = False
            self.bridge = None
            self.cpu = self.rss = self.up = 0

    def running(self):
        return self.state in ("running", "starting", "preparing", "stopping")

    def refresh(self, force=False):
        """Probe, read the new lines of the log and what the plugin wrote – at most every half second."""
        with self.lock:
            now = time.time()
            if not force and now - self.probe_at < 0.5:
                return
            self.probe_at = now
            was = self.state
            self.probe()
            self.log_poll()
            self.probe()
            self.read_bridge()
            if was != self.state:
                self.panel.changed(self, was)
            if self.state in ("stopped", "crashed") and self.restart_after:
                todo, self.restart_after = self.restart_after, None
                self.panel.after_stop(self, todo)

    # ── Start, stop, commands ───────────────────────────────

    def start(self):
        with self.lock:
            self.refresh(force=True)
            if self.running():
                return None
            if not self.eula():
                self.problem = "eula"
                return "eula"
            if not os.path.exists(os.path.join(self.dir, "start.command")):
                return "nostart"
            self.panel.before_start(self)
            self.problem = None
            self.ready = self.log_stop = self.want_stop = False
            self.progress = 0
            self.exit = -1
            os.makedirs(self.s, exist_ok=True)
            fifo = os.path.join(self.s, "console")
            for f in (fifo, os.path.join(self.s, "exit")):
                try:
                    os.remove(f)
                except OSError:
                    pass
            try:
                os.mkfifo(fifo)
            except OSError:
                return "fifo"
            write(os.path.join(self.s, "console.log"), b"")
            self.log_open(os.path.join(self.s, "console.log"))
            zsh = shutil.which("zsh") or "/bin/zsh"
            subprocess.Popen([zsh, os.path.join(self.panel.root, "lib", "mc", "run.zsh"), self.dir],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True, close_fds=True)
            self.mode, self.state, self.up = "ours", "preparing", 0
            for _ in range(20):
                if os.path.exists(os.path.join(self.s, "wrapper")):
                    break
                time.sleep(0.05)
            self.panel.log("Server started: " + self.id)
            return None

    def stop(self, then=None):
        with self.lock:
            self.refresh(force=True)
            if not self.running():
                if then == "start":
                    return self.start()
                return None
            self.want_stop, self.stop_at, self.state = True, time.time(), "stopping"
            self.restart_after = then
            if self.mode == "ours" and self.pid:
                self.send("stop", echo=False)
            elif self.pid:
                try:
                    os.kill(self.pid, signal.SIGTERM)
                except OSError:
                    pass
            elif self.wrap:
                try:
                    os.killpg(self.wrap, signal.SIGTERM)
                except OSError:
                    try:
                        os.kill(self.wrap, signal.SIGTERM)
                    except OSError:
                        pass
            self.panel.log("Server stopped: " + self.id)
            return None

    def kill(self):
        """Still stopping after a while: Java is told to end now (it saves the world on that signal)."""
        with self.lock:
            if self.pid:
                try:
                    os.kill(self.pid, signal.SIGTERM)
                except OSError:
                    pass
            return None

    def can_send(self):
        return self.mode == "ours" and bool(self.pid) and os.path.exists(os.path.join(self.s, "console"))

    def send(self, cmd, echo=True):
        cmd = str(cmd).replace("\r", " ").replace("\n", " ").strip()
        if cmd.startswith("/"):
            cmd = cmd[1:]
        if not cmd or not self.can_send():
            return False
        try:
            fd = os.open(os.path.join(self.s, "console"), os.O_RDWR | os.O_NONBLOCK)
            try:
                os.write(fd, (cmd + "\n").encode("utf-8"))
            finally:
                os.close(fd)
        except OSError:
            return False
        if echo:
            with open(os.path.join(self.s, "console.log"), "ab") as f:
                f.write(("[Lotus] > %s\n" % cmd).encode("utf-8"))
            self.history_add(cmd)
        return True

    def history(self):
        t = read(os.path.join(self.s, "history")) or ""
        return [l for l in t.splitlines() if l.strip()][-100:]

    def history_add(self, cmd):
        h = [x for x in self.history() if x != cmd] + [cmd]
        try:
            write(os.path.join(self.s, "history"), "\n".join(h[-100:]) + "\n")
        except OSError:
            pass

    # ── The console log ─────────────────────────────────────

    def log_open(self, path):
        self.log_path, self.log_off, self.log_part = path, 0, b""
        self.lines.clear()
        self.events.clear()
        self.log_players.clear()
        self.ready = self.log_stop = False
        self.progress = 0
        try:
            size = os.path.getsize(path)
        except OSError:
            return
        if size > 400000:
            with open(path, "rb") as f:
                f.seek(size - 400000)
                f.readline()
                self.log_off = f.tell()

    def log_poll(self):
        if not self.log_path:
            return
        try:
            size = os.path.getsize(self.log_path)
        except OSError:
            return
        if size < self.log_off:
            self.log_open(self.log_path)
        if size <= self.log_off:
            return
        try:
            with open(self.log_path, "rb") as f:
                f.seek(self.log_off)
                chunk = f.read(min(size - self.log_off, 4 << 20))
                self.log_off = f.tell()
        except OSError:
            return
        buf = self.log_part + chunk
        parts = buf.split(b"\n")
        self.log_part = parts.pop()
        for raw in parts:
            self.line(raw.decode("utf-8", "replace"))

    def line(self, l):
        l = ANSI.sub("", l.replace("\r", "")).replace("\t", "    ")
        hms, msg = None, l
        m = STAMP.match(l)
        if m:
            hms, msg = m.group(1), m.group(2)
        # Paper 26 and newer write what players see with what it is in front: "System chat: Steve joined the game"
        sc = re.match(r"(?:System|Player|Disguised) chat: (.*)", msg)
        if sc:
            msg = sc.group(1)
            l = (l[:m.start(2)] if m else "") + msg
        kind = "info"
        if re.search(r"\b(WARN|WARNING)\b", l[:60]):
            kind = "warn"
        if re.search(r"\b(ERROR|SEVERE|FATAL)\b", l[:60]) or l.startswith(("Exception", "\tat ", "    at ", "Caused by")):
            kind = "error"
        if l.startswith("[Lotus] >"):
            kind = "cmd"
        elif l.startswith("[Lotus]"):
            kind = "lotus"
        now = hms or time.strftime("%H:%M:%S")
        mm = None
        if re.fullmatch(r"(" + NAME + r") joined the game", msg):
            name = msg.split(" ", 1)[0]
            self.log_players[name] = now
            self.event(now, "join", name)
            kind = "join"
        elif re.fullmatch(r"(" + NAME + r") (left the game|lost connection:.*)", msg):
            name = msg.split(" ", 1)[0]
            if name in self.log_players:
                self.log_players.pop(name, None)
                self.event(now, "leave", name)
            kind = "leave"
        else:
            mm = re.fullmatch(r"(?:\[Not Secure\] )?<([^>]{1,40})> (.*)", msg)
            if mm:
                self.event(now, "chat", mm.group(1), mm.group(2)[:200])
                kind = "chat"
            elif re.match(r"(" + NAME + r") has (made the advancement|completed the challenge|reached the goal) \[(.*)\]",
                          msg):
                a = re.match(r"(" + NAME + r") has (?:made the advancement|completed the challenge|reached the goal) \[(.*)\]",
                             msg)
                self.event(now, "goal", a.group(1), a.group(2))
                kind = "goal"
            elif msg.startswith("Done (") or "For help, type" in msg:
                if not self.ready:
                    self.event(now, "ready", "")
                self.ready, self.progress = True, 100
            elif msg.startswith("Starting minecraft server version "):
                v = msg.split("version ", 1)[1].split()[0]
                if v != self.version:
                    self.version = v
                    try:
                        self.save_conf()
                    except OSError:
                        pass
            elif "Preparing spawn area:" in msg:
                p = re.search(r"Preparing spawn area: (\d+)%", msg)
                if p:
                    self.progress = int(p.group(1))
            elif msg.startswith(("Stopping server", "Stopping the server")):
                self.log_stop = True
                self.event(now, "stop", "")
            elif "You need to agree to the EULA" in msg:
                self.problem = "eula"
            elif "FAILED TO BIND TO PORT" in msg:
                self.problem = "port"
            else:
                d = DEATH.match(msg)
                if d and (d.group(1) in self.log_players or self.bridge and any(
                        p.get("name") == d.group(1) for p in self.bridge.get("players", []))):
                    self.event(now, "death", d.group(1), msg[len(d.group(1)) + 1:][:160])
                    kind = "death"
        self.line_no += 1
        self.lines.append((self.line_no, kind, l[:2000]))

    def event(self, hms, kind, who, text=""):
        self.events.append({"t": hms[:5], "kind": kind, "who": who, "text": text})

    def console(self, since=0, limit=600):
        with self.lock:
            out = [{"n": n, "k": k, "t": t} for n, k, t in self.lines if n > since]
            return out[-limit:], self.line_no

    # ── What the Lotus plugin says ──────────────────────────

    def plugin_dir(self):
        return os.path.join(self.dir, "plugins", "LotusBridge")

    def read_bridge(self):
        if not self.pid:
            self.bridge = None
            return
        p = os.path.join(self.plugin_dir(), "state.json")
        try:
            st = os.stat(p)
        except OSError:
            st = None
        if st and time.time() - st.st_mtime < 6:
            if st.st_mtime_ns != self.bridge_at:
                try:
                    d = json.loads(read(p) or "{}")
                    if isinstance(d, dict):
                        d["kind"] = "full"
                        self.bridge, self.bridge_at = d, st.st_mtime_ns
                except ValueError:
                    pass
            return
        # the older bridge: status.tsv (ping and TPS only)
        p = os.path.join(self.plugin_dir(), "status.tsv")
        try:
            st = os.stat(p)
        except OSError:
            self.bridge = None
            return
        if time.time() - st.st_mtime > 8:
            self.bridge = None
            return
        d = {"kind": "basic", "players": []}
        for line in (read(p) or "").splitlines():
            f = line.split("\t")
            if f[0] == "tps" and len(f) >= 3:
                d["tps"] = None if f[1] == "-" else float(f[1])
                d["mspt"] = None if f[2] == "-" else float(f[2])
            elif f[0] == "player" and len(f) >= 7:
                d["players"].append({"name": f[1], "ping": int(f[2] or -1), "world": f[3],
                                     "health": float(f[4] or 0), "mode": f[5], "level": int(f[6] or 0)})
        self.bridge = d

    def players_online(self):
        """Who is online: from the plugin when it runs (with where they are), otherwise from the log."""
        b = self.bridge
        if b and b.get("players") is not None and b.get("kind") in ("full", "basic"):
            out = list(b["players"])
            names = {p["name"] for p in out}
            if b.get("kind") == "basic":
                for n, since in self.log_players.items():
                    if n not in names:
                        out.append({"name": n})
            for p in out:
                p.setdefault("since", self.log_players.get(p.get("name")))
            return out
        return [{"name": n, "since": s} for n, s in self.log_players.items()]

    def inbox(self, msg):
        """A one-time job for the plugin (a title for everyone, a chat line): a file in its inbox folder."""
        d = os.path.join(self.plugin_dir(), "inbox")
        try:
            os.makedirs(d, exist_ok=True)
            name = "%d-%04x.json" % (int(time.time() * 1000), int.from_bytes(os.urandom(2), "big"))
            write(os.path.join(d, name), json.dumps(msg, ensure_ascii=False))
            return True
        except OSError:
            return False

    def has_plugin(self):
        b = self.bridge
        return bool(b and b.get("kind") == "full")

    # ── Numbers over time ───────────────────────────────────

    def sample(self):
        now = time.time()
        if now - self.sample_at < 5:
            return
        self.sample_at = now
        if self.pid:
            try:
                r = subprocess.run(["ps", "-o", "rss=,%cpu=,etime=", "-p", str(self.pid)], capture_output=True,
                                   text=True, timeout=3).stdout.split()
                if len(r) >= 3:
                    self.rss = int(r[0]) // 1024
                    self.cpu = float(r[1].replace(",", "."))
                    self.up = etime(r[2])
            except (OSError, subprocess.SubprocessError, ValueError):
                pass
        b = self.bridge or {}
        heap = b.get("heap") or [None, None]
        row = (int(now), round(self.cpu, 1) if self.pid else None, self.rss if self.pid else None,
               heap[0] if self.pid else None, b.get("tps") if self.pid else None,
               b.get("mspt") if self.pid else None, len(self.players_online()) if self.pid else None)
        self.fine.append(row)
        self.minute.append(row)
        if now - self.minute[0][0] >= 60:
            rows = self.minute
            self.minute = []
            agg = [rows[-1][0]]
            for i in range(1, 7):
                vals = [r[i] for r in rows if r[i] is not None]
                agg.append(round(sum(vals) / len(vals), 1) if vals else None)
            self.coarse.append(tuple(agg))
            # a stopped server writes one empty row (the gap in the chart), not one a minute for ever
            empty = all(v is None for v in agg[1:])
            if not (empty and getattr(self, "gap_written", False)):
                self.gap_written = empty
                try:
                    with open(os.path.join(self.s, "stats.tsv"), "a") as f:
                        f.write("\t".join("-" if v is None else str(v) for v in agg) + "\n")
                except OSError:
                    pass
        if now - self.size_at > 60 and self.pid or self.world_kb < 0 and now - self.size_at > 60:
            self.size_at = now
            threading.Thread(target=self.measure, daemon=True).start()

    def measure(self):
        lvl = re.sub(r"[^A-Za-z0-9._ -]", "", self.props_load().get("level-name", "world")) or "world"
        total = 0
        for d in (lvl, lvl + "_nether", lvl + "_the_end"):
            for root, _, files in os.walk(os.path.join(self.dir, d)):
                for f in files:
                    try:
                        total += os.lstat(os.path.join(root, f)).st_blocks * 512
                    except OSError:
                        pass
        self.world_kb = total // 1024

    def load_stats(self):
        t = read(os.path.join(self.s, "stats.tsv"), 8 << 20)
        if not t:
            return
        cut = time.time() - 7 * 86400
        rows = []
        for line in t.splitlines():
            f = line.split("\t")
            if len(f) != 7:
                continue
            try:
                row = tuple([int(f[0])] + [None if x == "-" else float(x) for x in f[1:]])
            except ValueError:
                continue
            if row[0] >= cut:
                rows.append(row)
        self.coarse.extend(rows[-10080:])
        if len(t.splitlines()) > len(rows) + 2000:
            try:
                write(os.path.join(self.s, "stats.tsv"),
                      "".join("\t".join("-" if v is None else str(v) for v in r) + "\n" for r in rows))
            except OSError:
                pass

    def series(self, rng):
        names = ["t", "cpu", "ram", "heap", "tps", "mspt", "players"]
        if rng == "1h":
            rows = list(self.fine)
        else:
            span = 86400 if rng == "24h" else 7 * 86400
            cut = time.time() - span
            rows = [r for r in self.coarse if r[0] >= cut]
            if rng == "7d" and len(rows) > 720:
                step = len(rows) // 720 + 1
                out = []
                for i in range(0, len(rows), step):
                    chunk = rows[i:i + step]
                    agg = [chunk[-1][0]]
                    for j in range(1, 7):
                        vals = [r[j] for r in chunk if r[j] is not None]
                        agg.append(round(sum(vals) / len(vals), 1) if vals else None)
                    out.append(agg)
                rows = out
        return {n: [r[i] for r in rows] for i, n in enumerate(names)}

    # ── Players: whitelist, operators, bans ─────────────────

    def json_list(self, name):
        try:
            d = json.loads(read(os.path.join(self.dir, name)) or "[]")
            return d if isinstance(d, list) else []
        except ValueError:
            return []

    def player_lists(self):
        wl = [{"name": e.get("name", "?"), "uuid": e.get("uuid")} for e in self.json_list("whitelist.json")]
        ops = [{"name": e.get("name", "?"), "uuid": e.get("uuid"), "level": e.get("level", 4)}
               for e in self.json_list("ops.json")]
        bans = [{"name": e.get("name", "?"), "uuid": e.get("uuid"), "reason": e.get("reason", ""),
                 "since": e.get("created", ""), "until": e.get("expires", "forever")}
                for e in self.json_list("banned-players.json")]
        ipbans = [{"ip": e.get("ip", "?"), "reason": e.get("reason", "")} for e in self.json_list("banned-ips.json")]
        known = [{"name": e.get("name"), "uuid": e.get("uuid")} for e in self.json_list("usercache.json")
                 if e.get("name")]
        return {"whitelist": wl, "ops": ops, "banned": bans, "bannedIps": ipbans, "known": known,
                "whitelistOn": conf.yes(self.props_load().get("white-list", "false"))}

    def uuid_for(self, name):
        for e in self.json_list("usercache.json"):
            if e.get("name", "").lower() == name.lower():
                return e.get("uuid"), e.get("name")
        if not conf.yes(self.props_load().get("online-mode", "true")):
            return offline_uuid(name), name
        return mojang_uuid(name, self.panel.ua) or (None, name)

    def edit_list(self, file, name, add, extra=None):
        """whitelist.json, ops.json or banned-players.json while the server is stopped (it reads them when it starts)."""
        lst = self.json_list(file)
        rest = [e for e in lst if e.get("name", "").lower() != name.lower()]
        if add:
            uid, real = self.uuid_for(name)
            if not uid:
                return "unknown"
            e = {"uuid": uid, "name": real}
            e.update(extra or {})
            rest.append(e)
        elif len(rest) == len(lst):
            return None
        write(os.path.join(self.dir, file), json.dumps(rest, indent=2, ensure_ascii=False) + "\n")
        return None

    def player_action(self, action, name, reason="", mode=""):
        """Whitelist, operator, ban, kick, game mode: by console while the server runs, in its files while not."""
        if action not in ("whitelist-on", "whitelist-off") and not PLAYER.match(name or ""):
            return "name"
        reason = re.sub(r"[\r\n]", " ", reason or "")[:200]
        live = self.can_send()
        if self.running() and not live:
            return "external"
        cmds = {
            "whitelist-add": "whitelist add %s", "whitelist-remove": "whitelist remove %s",
            "op": "op %s", "deop": "deop %s", "ban": "ban %s" + (" " + reason if reason else ""),
            "pardon": "pardon %s", "kick": "kick %s" + (" " + reason if reason else ""),
            "whitelist-on": "whitelist on", "whitelist-off": "whitelist off",
        }
        if action == "gamemode":
            if mode not in ("survival", "creative", "adventure", "spectator"):
                return "mode"
            return None if live and self.send("gamemode %s %s" % (mode, name)) else "offline"
        if action == "message":
            text = mctext.tojson("&7[Server] &f" + reason)
            return None if live and self.send("tellraw %s %s" % (name, text)) else "offline"
        if action not in cmds:
            return "action"
        if live:
            c = cmds[action] % name if "%s" in cmds[action] else cmds[action]
            ok = self.send(c)
            if action in ("whitelist-on", "whitelist-off"):
                self.props_set({"white-list": "true" if action == "whitelist-on" else "false"})
                self.panel.props_changed(self)
            return None if ok else "send"
        if action == "kick":
            return "offline"
        if action in ("whitelist-on", "whitelist-off"):
            self.props_set({"white-list": "true" if action == "whitelist-on" else "false"})
            self.panel.props_changed(self)
            return None
        if action in ("whitelist-add", "whitelist-remove"):
            return self.edit_list("whitelist.json", name, action == "whitelist-add")
        if action in ("op", "deop"):
            return self.edit_list("ops.json", name, action == "op", {"level": 4, "bypassesPlayerLimit": False})
        if action in ("ban", "pardon"):
            return self.edit_list("banned-players.json", name, action == "ban", {
                "created": time.strftime("%Y-%m-%d %H:%M:%S %z"), "source": "Lotus", "expires": "forever",
                "reason": reason or "Banned by an operator."})
        return "action"

    # ── A short and a long summary ──────────────────────────

    def address(self):
        port = self.port()
        ip = self.panel.lan
        here = "localhost" + ("" if port == 25565 else ":%d" % port)
        lan = (ip + ("" if port == 25565 else ":%d" % port)) if ip else None
        return {"here": here, "lan": lan, "port": port}

    def summary(self):
        self.refresh()
        props = self.props_load()
        return {
            "id": self.id, "type": self.type, "version": self.version, "state": self.state,
            "players": len(self.players_online()) if self.running() else 0,
            "max": int(props.get("max-players", "20") or 20) if props.get("max-players", "").isdigit() else 20,
            "motd": mctext.plain(mctext.from_legacy(props.get("motd", "A Minecraft Server"))).split("\n")[0][:80],
            "icon": os.path.exists(os.path.join(self.dir, "server-icon.png")),
            "name": (self.cfg.get("server", "name") if self.cfg else None) or self.id,
        }

    def status(self):
        self.refresh()
        props = self.props_load()
        b = self.bridge or {}
        with self.lock:
            out = self.summary()
            out.update({
                "mode": self.mode, "pid": self.pid, "uptime": self.up, "cpu": self.cpu, "ram": self.rss,
                "xmx": self.xmx(), "tps": b.get("tps"), "mspt": b.get("mspt"), "heap": b.get("heap"),
                "plugin": b.get("kind") or ("waiting" if self.running() and self.type == "paper" else "none"),
                "online": self.players_online() if self.running() else [],
                "worlds": b.get("worlds", []), "progress": self.progress, "problem": self.problem,
                "events": list(self.events)[-30:], "eula": self.eula(), "address": self.address(),
                "canSend": self.can_send(), "worldKb": self.world_kb, "dir": self.dir,
                "difficulty": props.get("difficulty", "easy"), "gamemode": props.get("gamemode", "survival"),
                "stopFor": int(time.time() - self.stop_at) if self.state == "stopping" else 0,
                "applying": self.applying,
            })
        return out


def etime(e):
    """ps' elapsed time ([[dd-]hh:]mm:ss) → seconds."""
    d = 0
    if "-" in e:
        d, e = e.split("-", 1)
        d = int(d)
    p = [int(x) for x in e.split(":")]
    while len(p) < 3:
        p.insert(0, 0)
    return d * 86400 + p[0] * 3600 + p[1] * 60 + p[2]
