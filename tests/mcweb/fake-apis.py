# Stand-ins for the services the Minecraft web panel talks to, for tests/test-mcweb.zsh:
#   python3 fake-apis.py <port>
# /mojang/…     Mojang's version list and one version (1.21.4, Java 21, a server.jar with its SHA-1)
# /paper/…      PaperMC's API: the versions and the newest build of 1.21.4 (SHA-256); 1.0.0 has a wrong checksum
# /modrinth/…   Modrinth: search (two plugins), projects, versions; "broken" has a wrong SHA-512, "needsdep" needs "dep"
# /geyser/…     GeyserMC's download API: the newest build of Geyser and Floodgate (SHA-256), and the files
# /cdn/<file>   the files
# Every request is noted in $FAKE_LOG (path and User-Agent) when it is set.
import hashlib
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORT = int(sys.argv[1])
B = "http://127.0.0.1:%d" % PORT


def jar(name):
    """A tiny but real .jar (a zip) with a plugin.yml."""
    import io
    import zipfile
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("plugin.yml", "name: %s\nversion: '1.0'\nmain: x.Y\n" % name)
    return buf.getvalue()


FILES = {
    "server.jar": b"vanilla server jar",
    "paper.jar": b"paper server jar",
    "good.jar": jar("Good"),
    "broken.jar": jar("Broken"),
    "needsdep.jar": jar("NeedsDep"),
    "dep.jar": jar("Dep"),
    "geyser.jar": jar("Geyser-Spigot"),
    "floodgate.jar": jar("floodgate"),
}
PROJECTS = {
    "good": ("AAAAgood", "Good Plugin", "good.jar", []),
    "broken": ("AAAbroken", "Broken Plugin", "broken.jar", []),
    "needsdep": ("AAneedsdep", "Needs Dep", "needsdep.jar", ["AAAAAAdep"]),
    "dep": ("AAAAAAdep", "The Dep", "dep.jar", []),
}
BYID = {v[0]: k for k, v in PROJECTS.items()}


def sha(name, algo):
    return hashlib.new(algo, FILES[name]).hexdigest()


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def note(self):
        if os.environ.get("FAKE_LOG"):
            with open(os.environ["FAKE_LOG"], "a") as f:
                f.write(json.dumps({"path": self.path, "ua": self.headers.get("User-Agent")}) + "\n")

    def do_POST(self):
        self.note()
        if urlparse(self.path).path == "/modrinth/version_files/update":
            return self.send(200, {})
        self.send(404, {"error": "not found"})

    def do_GET(self):
        self.note()
        u = urlparse(self.path)
        q = parse_qs(u.query)
        p = u.path
        if p == "/mojang/version_manifest_v2.json":
            return self.send(200, {"latest": {"release": "1.21.4"}, "versions": [
                {"id": "1.21.4", "type": "release", "url": B + "/mojang/1.21.4.json"},
                {"id": "1.0.0", "type": "release", "url": B + "/mojang/1.0.0.json"}]})
        if p == "/mojang/1.21.4.json":
            return self.send(200, {"javaVersion": {"majorVersion": 21}, "downloads": {"server": {
                "url": B + "/cdn/server.jar", "sha1": sha("server.jar", "sha1")}}})
        if p == "/mojang/1.0.0.json":
            return self.send(200, {"javaVersion": {"majorVersion": 21}, "downloads": {"server": {
                "url": B + "/cdn/server.jar", "sha1": "0" * 40}}})
        if p == "/paper":
            return self.send(200, {"versions": {"1.21": ["1.21.4", "1.21.3"], "1.0": ["1.0.0"]}})
        if p == "/paper/versions/1.21.4/builds/latest":
            return self.send(200, {"id": 7, "downloads": {"server:default": {
                "url": B + "/cdn/paper.jar", "checksums": {"sha256": sha("paper.jar", "sha256")}}}})
        if p == "/paper/versions/1.0.0/builds/latest":
            return self.send(200, {"id": 1, "downloads": {"server:default": {
                "url": B + "/cdn/paper.jar", "checksums": {"sha256": "0" * 64}}}})
        if p == "/modrinth/search":
            facets = q.get("facets", ["[]"])[0]
            hits = []
            for slug in ("good", "needsdep"):
                pid, title, _, _ = PROJECTS[slug]
                hits.append({"project_id": pid, "slug": slug, "title": title, "description": "A plugin for tests",
                             "downloads": 1234, "author": "lotus", "icon_url": "", "display_categories": ["paper", "utility"]})
            return self.send(200, {"total_hits": len(hits), "hits": hits, "facets": facets})
        parts = p.split("/")
        if len(parts) >= 4 and parts[1] == "modrinth" and parts[2] == "project":
            key = parts[3]
            slug = key if key in PROJECTS else BYID.get(key)
            if not slug:
                return self.send(404, {"error": "not found"})
            pid, title, fname, deps = PROJECTS[slug]
            if len(parts) == 4:
                return self.send(200, {"id": pid, "slug": slug, "title": title, "icon_url": ""})
            if parts[4] == "version":
                h512 = sha(fname, "sha512") if slug != "broken" else "0" * 128
                return self.send(200, [{"version_number": "1.0", "version_type": "release", "files": [
                    {"primary": True, "url": B + "/cdn/" + fname, "filename": fname, "hashes": {"sha512": h512}}],
                    "dependencies": [{"dependency_type": "required", "project_id": d} for d in deps]}])
        if p.startswith("/geyser/projects/"):
            parts = p.split("/")
            proj = parts[3] if len(parts) > 3 else ""
            if proj in ("geyser", "floodgate"):
                fname = proj + ".jar"
                if p.endswith("/versions/latest/builds/latest"):
                    return self.send(200, {"project_id": proj, "version": "2.9.0", "build": 77, "downloads": {"spigot": {
                        "name": "Geyser-Spigot.jar" if proj == "geyser" else "floodgate-spigot.jar",
                        "sha256": sha(fname, "sha256")}}})
                if p == "/geyser/projects/%s/versions/2.9.0/builds/77/downloads/spigot" % proj:
                    return self.send(200, FILES[fname], "application/java-archive")
        if p.startswith("/cdn/") and p[5:] in FILES:
            return self.send(200, FILES[p[5:]], "application/java-archive")
        self.send(404, {"error": "not found"})


ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
