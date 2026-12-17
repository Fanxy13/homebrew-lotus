# A tiny radio-browser.info and three radio stations for tests/test-radio.zsh: python3 fake-radio.py <folder> <port file>
# It listens on a free port of 127.0.0.1 and writes it to the port file. Every request is a line of <folder>/requests.log
# ("<path>?<query> <User-Agent>").
#   /json/stations/search   stations whose name (name=) or genre (tag=) has the words, or of a country (countrycode=)
#   /json/url/<uuid>        a play is counted (its line in the log is what the test looks at)
#   /stream /slogan         a live AAC stream of silence (<folder>/silence.aac, made by the test) with ICY titles about
#                           every second: "Test Artist - Test Song" – /slogan sends the station's own name instead (no song)
#   /list.pls               a playlist with /stream in it
#   anything else           404 – the station that never plays
import json, os, socketserver, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

FOLDER = sys.argv[1]
AUDIO = open(os.path.join(FOLDER, "silence.aac"), "rb").read()
META = 512          # bytes of audio between two titles: the silence is small, about a second of it
BASE = ""

def station(uuid, name, path, cc, codec, bitrate, tags):
    return {"stationuuid": uuid, "name": name, "url": BASE + path, "url_resolved": BASE + path, "countrycode": cc,
            "codec": codec, "bitrate": bitrate, "favicon": "", "homepage": "https://example.com/" + uuid,
            "tags": tags, "clickcount": 100, "votes": 5, "lastcheckok": 1}

def stations():
    return [
        station("u-test", "Test Station", "/stream", "CH", "AAC", 64, "pop,test"),
        station("u-other", "Other\tStation", "/stream?other", "DE", "MP3", 128, "jazz"),
        station("u-slogan", "Slogan FM", "/slogan", "CH", "AAC", 64, "news"),
        station("u-dead", "Dead Radio", "/gone", "FR", "MP3", 128, "rock"),
        station("u-test2", "Test Station", "/stream", "CH", "AAC", 64, "pop,test"),   # the same stream twice: shown once
    ]

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, *a):
        pass

    def send(self, code, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        u = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        with open(os.path.join(FOLDER, "requests.log"), "a") as f:
            f.write(f"{u.path}?{u.query} {self.headers.get('User-Agent', '')}\n")
        if u.path == "/json/stations/search":
            found = stations()
            if q.get("name"):
                words = q["name"].lower().split()
                found = [s for s in found if all(w in s["name"].lower() for w in words)]
            if q.get("tag"):
                found = [s for s in found if q["tag"].lower() in s["tags"]]
            if q.get("countrycode"):
                found = [s for s in found if s["countrycode"] == q["countrycode"]]
            return self.send(200, found[: int(q.get("limit", "40"))])
        if u.path.startswith("/json/url/"):
            return self.send(200, {"ok": True, "message": "retrieved station url"})
        if u.path == "/list.pls":
            return self.send(200, f"[playlist]\nNumberOfEntries=1\nFile1={BASE}/stream\nTitle1=Test\n".encode(), "audio/x-scpls")
        if u.path in ("/stream", "/slogan"):
            return self.stream("Slogan FM - the best mix - slogan.example" if u.path == "/slogan" else "Test Artist - Test Song")
        return self.send(404, b"gone", "text/plain")

    def stream(self, title):
        icy = self.headers.get("Icy-MetaData") == "1"
        self.send_response(200)
        self.send_header("Content-Type", "audio/aac")
        self.send_header("icy-name", "Test")
        if icy:
            self.send_header("icy-metaint", str(META))
        self.end_headers()
        text = f"StreamTitle='{title}';".encode()
        block = bytes([(len(text) + 15) // 16]) + text.ljust(((len(text) + 15) // 16) * 16, b"\0")
        pos = 0
        try:
            while True:
                chunk = AUDIO[pos:pos + META]
                pos += META
                if len(chunk) < META:
                    pos = META - len(chunk)
                    chunk += AUDIO[:pos]
                self.wfile.write(chunk)
                if icy:
                    self.wfile.write(block)
                self.wfile.flush()
                time.sleep(0.25)      # about twice as fast as it plays: it stays a live stream
        except (BrokenPipeError, ConnectionResetError):
            pass

class Server(ThreadingHTTPServer):
    # HTTPServer looks up the name of 127.0.0.1 when it starts (socket.getfqdn); on a CI Mac that can take seconds
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "127.0.0.1", self.server_address[1]

server = Server(("127.0.0.1", 0), H)
server.daemon_threads = True
BASE = f"http://127.0.0.1:{server.server_port}"
with open(sys.argv[2] + ".tmp", "w") as f:
    f.write(str(server.server_port))
os.replace(sys.argv[2] + ".tmp", sys.argv[2])
server.serve_forever()
