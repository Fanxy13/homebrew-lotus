"""The web panel's tools for an AI, over MCP (Model Context Protocol, JSON-RPC 2.0).

The panel answers at POST /mcp (Streamable HTTP, plain JSON answers) with its key as a Bearer token;
lotus mc mcp speaks the same over stdin and stdout for programs that start their tools themselves
(Claude Code: claude mcp add lotus-minecraft -- lotus mc mcp). Every tool does what a button of the panel
does – nothing more: accepting the Minecraft EULA stays with the person, in the panel.
"""
import json
import time

import board
import conf
import market
import schedule
import servers

PROTOCOLS = ("2025-06-18", "2025-03-26", "2024-11-05")
MARKUP = ("Text can have Minecraft colors and styles: &a green, &c red, &6 gold, &l bold, &o italic, &#ff8ab4 any "
          "color, <gradient:#ff8ab4:#ffd27a>text</gradient>, <rainbow>text</rainbow>, <b>bold</b>.")
S = {"type": "string", "description": "The server's folder name, from list_servers"}


def _tool(name, description, props=None, required=None):
    return {"name": name, "description": description,
            "inputSchema": {"type": "object", "properties": props or {}, "required": required or [],
                            "additionalProperties": False}}


TOOLS = [
    _tool("list_servers", "The Minecraft servers of this computer (in ~/Minecraft) with their state, version and "
          "players online."),
    _tool("server_status", "Everything about one server now: running or not, players online with where they are, "
          "TPS, memory, CPU, uptime, the address to join, a planned restart, plugins waiting to be installed.",
          {"server": S}, ["server"]),
    _tool("power", "Start, stop or restart a server. Stopping saves the world. A server whose Minecraft EULA is not "
          "accepted yet cannot start – then the person has to accept it in the panel.",
          {"server": S, "action": {"type": "string", "enum": ["start", "stop", "restart"]}}, ["server", "action"]),
    _tool("run_command", "Run a command in the server's console, as an operator would (without the /). Only for a "
          "server started from Lotus. Examples: time set day, weather clear, give Steve diamond 3, say hello.",
          {"server": S, "command": {"type": "string"}}, ["server", "command"]),
    _tool("read_console", "The newest lines of the server's console.",
          {"server": S, "lines": {"type": "integer", "minimum": 1, "maximum": 300, "default": 60}}, ["server"]),
    _tool("players", "Players: who is online (with position, health, ping), the whitelist, operators and bans.",
          {"server": S}, ["server"]),
    _tool("manage_player", "Whitelist, operator, ban, kick, game mode or a private message for one player. Works "
          "while the server runs and while it is stopped (then in its files; kick and game mode need it running).",
          {"server": S, "action": {"type": "string", "enum": ["whitelist-add", "whitelist-remove", "op", "deop",
                                                               "ban", "pardon", "kick", "gamemode", "message"]},
           "name": {"type": "string", "description": "The player's Minecraft name"},
           "reason": {"type": "string", "description": "For ban and kick; the text for message"},
           "gamemode": {"type": "string", "enum": ["survival", "creative", "adventure", "spectator"]}},
          ["server", "action", "name"]),
    _tool("whitelist_mode", "Turn the whitelist on (only listed players may join) or off.",
          {"server": S, "on": {"type": "boolean"}}, ["server", "on"]),
    _tool("announce", "Big text in the middle of every player's screen (a title, with an optional subtitle). " + MARKUP,
          {"server": S, "title": {"type": "string"}, "subtitle": {"type": "string"}}, ["server", "title"]),
    _tool("get_settings", "The game settings of a server (difficulty, game mode, max players, view distance, pvp, "
          "whitelist, memory …).", {"server": S}, ["server"]),
    _tool("change_settings", "Change game settings. Keys: " + ", ".join(list(conf.WORLD) + ["port", "memory", "name",
          "address"]) + ". Booleans are on/off. Most count from the next restart; difficulty and whitelist at once.",
          {"server": S, "settings": {"type": "object", "additionalProperties": {"type": ["string", "number",
                                                                                         "boolean"]}}},
          ["server", "settings"]),
    _tool("set_motd", "The two lines under the server's name in the multiplayer list. " + MARKUP,
          {"server": S, "line1": {"type": "string"}, "line2": {"type": "string"}}, ["server", "line1"]),
    _tool("plugins", "The plugins (or mods) installed and the ones waiting for the next restart.",
          {"server": S}, ["server"]),
    _tool("search_plugins", "Search Modrinth for plugins (Paper) or mods (Fabric) that fit the server's version.",
          {"server": S, "query": {"type": "string"},
           "category": {"type": "string", "enum": [""] + market.CATEGORIES}}, ["server"]),
    _tool("add_plugin", "Download a plugin from Modrinth (by its id or slug from search_plugins) and its required "
          "plugins, checked, into the waiting list. It is installed with the next restart (see install_plugins).",
          {"server": S, "project": {"type": "string"}}, ["server", "project"]),
    _tool("remove_plugin", "Take an installed plugin out (by its file name from plugins); gone after a restart.",
          {"server": S, "file": {"type": "string"}}, ["server", "file"]),
    _tool("install_plugins", "Install what waits: now (a running server restarts at once) or in some minutes, with "
          "a countdown for the players. A stopped server gets them right away.",
          {"server": S, "when": {"type": "string", "enum": ["now", "later"]},
           "minutes": {"type": "integer", "minimum": 1, "maximum": 120}}, ["server"]),
    _tool("schedule", "Plan a restart, an update (newest server build + waiting plugins) or a stop in some minutes. "
          "Players see a countdown in the leaderboard, warnings in the chat and the last 5 seconds as big numbers.",
          {"server": S, "what": {"type": "string", "enum": ["restart", "update", "stop"]},
           "minutes": {"type": "number", "minimum": 0.5, "maximum": 10080}}, ["server", "what", "minutes"]),
    _tool("cancel_schedule", "Cancel planned restarts (one by its id, or all).",
          {"server": S, "id": {"type": "string"}}, ["server"]),
    _tool("daily_restart", "A restart every day at a time (24-hour clock, like 04:00), or off.",
          {"server": S, "time": {"type": "string"}, "update": {"type": "boolean"}}, ["server", "time"]),
    _tool("get_leaderboard", "The leaderboard at the side of the players' screen: its lines, and the top players "
          "for kills, deaths, playtime and more.", {"server": S}, ["server"]),
    _tool("set_leaderboard", "Change the leaderboard. Lines, top to bottom: 'top <stat> <count>', 'mine <stat>', "
          "'text <text>', 'space', 'online', 'countdown', 'address'. Stats: " + ", ".join(conf.STATS) + ". " + MARKUP,
          {"server": S, "show": {"type": "boolean"}, "title": {"type": "string"},
           "lines": {"type": "array", "items": {"type": "string"}, "maxItems": 15}}, ["server"]),
    _tool("stats", "How the server did over time: averages and the latest TPS, memory, CPU and players.",
          {"server": S, "range": {"type": "string", "enum": ["1h", "24h", "7d"]}}, ["server"]),
    _tool("get_config", "The server's lotus.txt – every setting of Lotus in one text file.", {"server": S},
          ["server"]),
    _tool("set_config", "Replace the server's lotus.txt (get it first with get_config and change what you need).",
          {"server": S, "text": {"type": "string"}}, ["server", "text"]),
    _tool("list_presets", "The presets a new server can start from (survival, creative, hardcore …)."),
    _tool("create_server", "Set up a new server: download it (checked) and write its files. The person still has "
          "to accept the Minecraft EULA in the panel before it can start. Returns a job – see job_status.",
          {"name": {"type": "string"}, "type": {"type": "string", "enum": ["paper", "vanilla", "fabric"]},
           "version": {"type": "string", "description": "Minecraft version; empty for the newest"},
           "memory": {"type": "string", "description": "Like 4G"},
           "preset": {"type": "string", "description": "A preset id from list_presets"}}, ["name"]),
    _tool("job_status", "How far a job (create_server) is.", {"job": {"type": "string"}}, ["job"]),
    _tool("panel_link", "The link that opens the web panel in the browser."),
]


class Fail(Exception):
    pass


def _srv(panel, args):
    srv = panel.server(str(args.get("server", "")))
    if not srv:
        raise Fail("There is no server called %r. list_servers names them." % args.get("server"))
    return srv


def _why(why):
    return {
        "eula": "The Minecraft EULA is not accepted for this server. The person has to accept it in the panel "
                "(the start button asks).",
        "external": "This server was started outside Lotus, so Lotus cannot type into its console.",
        "offline": "The server is not running.", "send": "The command could not be sent.",
        "name": "That is not a Minecraft name.", "unknown": "Mojang does not know that name.",
        "mode": "Not a game mode.", "action": "Not an action Lotus knows.",
    }.get(why, why)


def call(panel, name, a):
    if name == "list_servers":
        return [s.summary() for s in panel.all()]
    if name == "panel_link":
        return {"link": "http://127.0.0.1:%d/?key=%s" % (panel.port, panel.key),
                "note": "Opening it signs the browser in to the panel."}
    if name == "list_presets":
        return [{"id": p["id"], "name": p["name"], "about": p["about"]} for p in conf.presets(panel.root, panel.home)]
    if name == "job_status":
        job = panel.jobs.get(str(a.get("job", "")))
        if not job:
            raise Fail("No such job.")
        return job.view()
    if name == "create_server":
        return _create(panel, a)
    srv = _srv(panel, a)
    if name == "server_status":
        st = srv.status()
        keep = ("id", "name", "type", "version", "state", "players", "max", "uptime", "cpu", "ram", "xmx", "tps",
                "mspt", "plugin", "online", "address", "problem", "difficulty", "gamemode", "eula")
        out = {k: st.get(k) for k in keep}
        out["countdown"] = getattr(srv, "countdown", None)
        out["planned"] = schedule.upcoming(srv, srv.cfg) if srv.cfg else []
        out["pendingPlugins"] = [p["title"] for p in market.pending(srv)]
        out["recent"] = st.get("events", [])[-10:]
        return out
    if name == "power":
        act = a.get("action")
        why = srv.start() if act == "start" else srv.stop() if act == "stop" else \
            srv.stop(then="start") if act == "restart" else "action"
        if why:
            raise Fail(_why(why))
        return {"ok": True, "state": srv.state}
    if name == "run_command":
        if not srv.can_send():
            raise Fail(_why("external" if srv.running() else "offline"))
        cmd = str(a.get("command", ""))[:1000]
        _, before = srv.console(0, 1)
        if not srv.send(cmd):
            raise Fail(_why("send"))
        time.sleep(0.8)
        srv.refresh(force=True)
        lines, _ = srv.console(before)
        return {"ok": True, "output": [l["t"] for l in lines if l["k"] != "cmd"][-20:]}
    if name == "read_console":
        n = max(1, min(300, int(a.get("lines") or 60)))
        srv.refresh(force=True)
        lines, _ = srv.console(0)
        return [l["t"] for l in lines[-n:]]
    if name == "players":
        d = srv.player_lists()
        d.pop("known", None)
        d["online"] = srv.players_online() if srv.running() else []
        return d
    if name == "manage_player":
        act = str(a.get("action", ""))
        why = srv.player_action(act, str(a.get("name", "")), str(a.get("reason", "")), str(a.get("gamemode", "")))
        if why:
            raise Fail(_why(why))
        panel.sync(srv, force=True)
        return {"ok": True}
    if name == "whitelist_mode":
        why = srv.player_action("whitelist-on" if a.get("on") else "whitelist-off", "")
        if why:
            raise Fail(_why(why))
        return {"ok": True}
    if name == "announce":
        why = panel.announce(srv, str(a.get("title", ""))[:300], str(a.get("subtitle", ""))[:300])
        if why:
            raise Fail(_why(why))
        return {"ok": True}
    if name == "get_settings":
        panel.sync(srv, force=True)
        c = srv.cfg
        d = {k: c.get("world", k) for k in conf.WORLD}
        d.update({"port": c.get("server", "port"), "memory": c.get("server", "memory"),
                  "name": c.get("server", "name"), "address": c.get("server", "address")})
        return d
    if name == "change_settings":
        st = a.get("settings")
        if not isinstance(st, dict) or not st:
            raise Fail("settings must be an object of key: value")
        ch = {k: ("on" if v is True else "off" if v is False else str(v)) for k, v in st.items()}
        bad = panel.set_settings(srv, ch)
        return {"ok": not bad, "notChanged": bad, "restartNeeded": srv.running()}
    if name == "set_motd":
        panel.sync(srv, force=True)
        c = srv.cfg.copy()
        l1, l2 = str(a.get("line1", ""))[:400], str(a.get("line2", "") or "")[:400]
        c.set("look", "motd", l1)
        c.set("look", "motd2", l2 or None)
        srv.props_set({"motd": panel.props_motd(c)})
        panel.save_cfg(srv, c)
        panel.update_plugin(srv, force=True)
        return {"ok": True, "live": srv.has_plugin()}
    if name == "plugins":
        return {"kind": market.kind(srv), "installed": market.installed(srv), "waiting": market.pending(srv)}
    if name == "search_plugins":
        if not market.kind(srv):
            raise Fail("A Vanilla server cannot load plugins or mods. Paper runs plugins, Fabric runs mods.")
        r = market.search(srv, str(a.get("query", ""))[:100], 0, str(a.get("category", "")), panel.ua)
        return [{"id": h["id"], "slug": h["slug"], "title": h["title"], "about": h["about"],
                 "downloads": h["downloads"]} for h in r["hits"][:15]]
    if name == "add_plugin":
        try:
            return {"added": market.queue(srv, str(a.get("project", "")), panel.ua),
                    "note": "Waiting for the next restart – install_plugins puts them in."}
        except ValueError as e:
            raise Fail(str(e))
    if name == "remove_plugin":
        if not market.remove(srv, str(a.get("file", ""))):
            raise Fail("No such plugin file (or it is Lotus' own).")
        return {"ok": True}
    if name == "install_plugins":
        if not srv.running():
            return {"installed": market.apply(srv)}
        if a.get("when", "now") == "now":
            srv.stop(then="start")
            return {"restarting": True}
        mins = max(1, min(120, int(a.get("minutes") or 5)))
        return {"planned": schedule.plan(srv, "restart", time.time() + mins * 60, "ai")}
    if name == "schedule":
        mins = float(a.get("minutes") or 5)
        return schedule.plan(srv, str(a.get("what", "restart")), time.time() + max(30, mins * 60), "ai")
    if name == "cancel_schedule":
        return {"cancelled": schedule.cancel(srv, a.get("id"))}
    if name == "daily_restart":
        panel.sync(srv, force=True)
        c = srv.cfg.copy()
        t = str(a.get("time", "off"))
        c.set("schedule", "restart", t if conf.clock(t) else "off")
        if "update" in a:
            c.set("schedule", "update", "on" if a["update"] else "off")
        panel.save_cfg(srv, c)
        return {"ok": True, "restart": c.get("schedule", "restart")}
    if name == "get_leaderboard":
        panel.sync(srv, force=True)
        st = panel.stats.setdefault(srv.id, board.Stats(srv))
        data = st.all()
        return {"show": conf.yes(srv.cfg.get("leaderboard", "show", "off")),
                "title": srv.cfg.get("leaderboard", "title"),
                "lines": [conf.board_text(b) for b in board.bricks(srv.cfg)],
                "top": {s: [(r["name"], r["text"]) for r in st.top(s, 5, data)]
                        for s in ("kills", "deaths", "playtime", "mined", "money")}}
    if name == "set_leaderboard":
        panel.sync(srv, force=True)
        c = srv.cfg.copy()
        if "show" in a:
            c.set("leaderboard", "show", "on" if a["show"] else "off")
        if "title" in a:
            c.set("leaderboard", "title", str(a["title"])[:300] or None)
        bad = []
        if "lines" in a:
            good = []
            for l in a["lines"][:15]:
                (good if conf.board_line(l) else bad).append(str(l))
            c.set_all("leaderboard", "line", good)
        panel.save_cfg(srv, c)
        panel.update_plugin(srv, force=True)
        return {"ok": not bad, "notUnderstood": bad}
    if name == "stats":
        rng = a.get("range") if a.get("range") in ("1h", "24h", "7d") else "1h"
        s = srv.series(rng)
        out = {"range": rng, "points": len(s["t"])}
        for k in ("cpu", "ram", "heap", "tps", "mspt", "players"):
            vals = [v for v in s[k] if v is not None]
            if vals:
                out[k] = {"latest": vals[-1], "average": round(sum(vals) / len(vals), 1), "max": max(vals),
                          "min": min(vals)}
        return out
    if name == "get_config":
        panel.sync(srv, force=True)
        return {"text": servers.read(srv.dir + "/lotus.txt") or srv.cfg.text()}
    if name == "set_config":
        bad = panel.set_cfg_text(srv, str(a.get("text", ""))[:200000])
        return {"ok": not bad, "problems": bad}
    raise Fail("Unknown tool: " + name)


def _create(panel, a):
    import setup
    c = conf.Config()
    pid = str(a.get("preset") or "")
    if pid:
        p = next((p for p in conf.presets(panel.root, panel.home) if p["id"] == pid), None)
        if not p:
            raise Fail("No preset %r – list_presets names them." % pid)
        c = conf.Config.parse(p["text"])
    c.set("server", "type", a.get("type") or c.get("server", "type") or "paper")
    if a.get("version"):
        c.set("server", "version", a["version"])
    if a.get("memory"):
        c.set("server", "memory", a["memory"])
    c.set("server", "name", a.get("name"))
    job = panel.new_job("create")
    import threading

    def run():
        try:
            setup.create(panel, job, {"name": a.get("name"), "text": c.text(), "eula": False, "start": False})
        except ValueError as e:
            job.error = str(e)
        except Exception as e:
            job.error = "failed"
            job.data["detail"] = str(e)[:300]
        finally:
            job.done = True
            panel.scan(force=True)
    threading.Thread(target=run, daemon=True).start()
    return {"job": job.id, "note": "Downloading and setting up. The person accepts the Minecraft EULA in the panel "
                                   "before the first start."}


def handle(panel, raw):
    """One HTTP body → the answer (dict or list), or None when nothing is to be answered (notifications)."""
    try:
        msg = json.loads(raw.decode("utf-8") if isinstance(raw, bytes) else raw)
    except ValueError:
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
    if isinstance(msg, list):
        out = [r for r in (one(panel, m) for m in msg) if r is not None]
        return out or None
    return one(panel, msg)


def one(panel, m):
    if not isinstance(m, dict) or m.get("jsonrpc") != "2.0":
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32600, "message": "Invalid request"}}
    mid, method, params = m.get("id"), m.get("method"), m.get("params") or {}
    if method is None:
        return None          # a response from the client – nothing to say
    if "id" not in m:
        return None          # notifications/initialized and others
    def res(r):
        return {"jsonrpc": "2.0", "id": mid, "result": r}
    if method == "initialize":
        want = params.get("protocolVersion")
        return res({"protocolVersion": want if want in PROTOCOLS else PROTOCOLS[0],
                    "capabilities": {"tools": {"listChanged": False}},
                    "serverInfo": {"name": "lotus-minecraft", "title": "Lotus Minecraft", "version": panel.version},
                    "instructions": "Tools for the Minecraft servers that Lotus runs on this computer. Start with "
                                    "list_servers. The server parameter is the folder name it gives."})
    if method == "ping":
        return res({})
    if method == "tools/list":
        return res({"tools": TOOLS})
    if method == "tools/call":
        name = params.get("name")
        args = params.get("arguments") or {}
        if not any(t["name"] == name for t in TOOLS):
            return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32602, "message": "Unknown tool: %s" % name}}
        try:
            out = call(panel, name, args if isinstance(args, dict) else {})
            return res({"content": [{"type": "text", "text": json.dumps(out, ensure_ascii=False, indent=1)}],
                        "isError": False})
        except Fail as e:
            return res({"content": [{"type": "text", "text": str(e)}], "isError": True})
        except Exception as e:
            panel.log("mcp %s: %r" % (name, e))
            return res({"content": [{"type": "text", "text": "That did not work: %s" % str(e)[:200]}],
                        "isError": True})
    if method in ("resources/list", "prompts/list"):
        return res({method.split("/")[0]: []})
    return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": "Method not found: %s" % method}}
