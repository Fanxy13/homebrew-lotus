# The Minecraft web panel (lib/mc/web, /mc web): the text markup and its Minecraft codes, lotus.txt and presets, the
# panel's server (sign-in, the host check, every page's API) against a stand-in server that talks like Minecraft,
# lotus.txt and server.properties kept the same both ways, players in the files and by console, the leaderboard
# from statistics files, a planned restart with its countdown, plugins from a stand-in Modrinth (checked, waiting
# for a restart) and Geyser from a stand-in GeyserMC, the economy (prices from recipes, the glitch check, money),
# the spawn island (designs, pictures, uploads), a new server from stand-ins for Mojang and PaperMC, MCP over HTTP
# and stdio, /mc web itself, and the page's scripts (Node: their syntax, and the same markup rules as Python).
source $LOTUS_ROOT/lib/core.zsh
source $LOTUS_ROOT/lib/ui.zsh
lotus_load
if (( ! $+commands[python3] )); then print -r -- "  – no python3: skipped"; return 0; fi
zmodload zsh/net/tcp zsh/datetime
W=$LOTUS_ROOT/lib/mc/web
plain() { sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g' | tr -d '\r' }
wait_for() {   # <seconds> <command…>
  local -F end=$(( EPOCHREALTIME + $1 )); shift
  while (( EPOCHREALTIME < end )); do "$@" >/dev/null 2>&1 && return 0; sleep 0.2; done
  return 1
}
free_port() {
  local -i p
  for (( p = 42600 + RANDOM % 600; p < 43400; p++ )); do ztcp -l $p 2>/dev/null && { ztcp -c $REPLY; REPLY=$p; return }; done
  return 1
}
pyw() { (cd $W && python3 -B -c "$@") }
jstr() { python3 -c 'import json, sys; print(json.dumps(sys.argv[1]))' "$1" }

# ── The markup: what Minecraft reads ──
t() { pyw 'import sys, mctext; print(mctext.legacy(sys.argv[1], sys.argv[2] == "1"))' "$1" "${2:-1}" }
check_eq "colors and styles" "$(t '&aHello &lWorld')" "§aHello §lWorld"
check_eq "a color code ends the styles before it" "$(t '&l&aNot bold')" "§aNot bold"
check_eq "any color as §x" "$(t '&#ff8ab4pink')" "§x§f§f§8§a§b§4pink"
check_eq "tags for a part" "$(t '<b>Bold</b> plain <red>red</red> after')" "§lBold§r plain §cred§r after"
check_eq "a gradient, color by color" "$(t '<gradient:#ff0000:#0000ff>abc</gradient>')" "§x§f§f§0§0§0§0a§x§8§c§5§3§a§2b§x§0§0§0§0§f§fc"
check_eq "  for Vanilla: the nearest of the 16 colors" "$(t '<gradient:#ff0000:#0000ff>abc</gradient>' 0)" "§ca§5b§9c"
check_eq "  a space keeps the color before it" "$(t '<gradient:#ff8ab4:#ffd27a><b>Lotus</b> server</gradient>' 0)" "§c§lLo§7§ltu§6§ls§6 server"
check_eq "characters written with a backslash stay" "$(t 'a \<b> \& c')" "a <b> & c"
check_eq "an unknown tag is text" "$(t '<3 <nope>')" "<3 <nope>"
check_eq "the JSON of /tellraw and /title" "$(pyw 'import mctext; print(mctext.tojson("<gradient:#ff0000:#0000ff>ab</gradient> &aok"))')" \
  '{"text":"","extra":[{"text":"a","color":"#ff0000"},{"text":"b","color":"#0000ff"},{"text":" "},{"text":"ok","color":"green"}]}'
check_eq "server.properties' § codes → the markup" "$(pyw 'import mctext; print(mctext.from_legacy("§aHi §x§f§f§8§a§b§4there & <b>"))')" '&aHi &#ff8ab4there \& \<b>'
check_eq "  and back" "$(pyw 'import mctext; print(mctext.legacy(mctext.from_legacy("§aHi §x§f§f§8§a§b§4there & <b>")))')" "§aHi §x§f§f§8§a§b§4there & <b>"
check_eq "Paper's own way of writing the same look counts as the same" \
  "$(pyw 'import mctext; print(mctext.same_look("§c§lL§c§lo§7x", "§c§lLo§7x"), mctext.same_look("§cA", "§aA"))')" "True False"

# ── lotus.txt ──
check_eq "notes after a value go, colors stay" "$(pyw 'import conf; c = conf.Config.parse("[look]\nmotd = <gradient:#ff8ab4:#ffd27a>Hi</gradient> # a note\n# a line\n[world]\npvp = on"); print(c.get("look", "motd"), "|", c.get("world", "pvp"))')" "<gradient:#ff8ab4:#ffd27a>Hi</gradient> | on"
check_eq "a # of the value itself survives writing and reading" "$(pyw 'import conf; c = conf.Config(); c.set("look", "motd", "Server #1 &#ff8ab4pink"); print(conf.Config.parse(c.text()).get("look", "motd"))')" "Server #1 &#ff8ab4pink"
check_eq "repeated keys keep their order" "$(pyw 'import conf; c = conf.Config.parse("[leaderboard]\nline = top kills 3\nline = space\nline = online"); print(c.all("leaderboard", "line"))')" "['top kills 3', 'space', 'online']"
check_eq "lines of the board" "$(pyw 'import conf; print([conf.board_line(x) for x in ("top kills 20", "mine playtime", "text &aHi", "countdown", "top nonsense", "fly")])')" \
  "[{'kind': 'top', 'stat': 'kills', 'count': 10}, {'kind': 'mine', 'stat': 'playtime'}, {'kind': 'text', 'text': '&aHi'}, {'kind': 'countdown'}, None, None]"
check_eq "what a file gets wrong is named" "$(pyw 'import conf; print(conf.problems(conf.Config.parse("[world]\ndifficulty = extreme\nfly = on\n[server]\nmemory = lots\n[nope]\nx = 1")))')" \
  "['[nope] is not a section Lotus knows', '[world] difficulty = extreme is not a valid value', '[world] fly is not a setting Lotus knows', '[server] memory = lots – write it like 4G']"
check_eq "memory, durations, times" "$(pyw 'import conf; print(conf.memory("4 GB"), conf.memory("3072M"), conf.memory("0G"), conf.duration("10m"), conf.duration("30s"), conf.duration("2"), conf.clock("04:30"), conf.clock("25:00"))')" "4G 3072M None 600 30 120 (4, 30) None"
check_eq "the tiles of the dashboard" "$(pyw 'import conf; print(conf.widgets("status m, nope l, players x, status s, map l"))')" "[('status', 'm'), ('players', 'm'), ('map', 'l')]"
presets=$(pyw 'import conf, os; print(" ".join(p["id"] for p in conf.presets(os.environ["LOTUS_ROOT"], "/nowhere")))')
check_eq "the presets Lotus brings" "$presets" "creative hardcore peaceful pvp survival"
local f bad=
for f in $LOTUS_ROOT/data/minecraft/presets/*.txt; do
  [[ -n $(pyw 'import conf, sys; print("\n".join(conf.problems(conf.Config.parse(open(sys.argv[1]).read()))))' $f) ]] && bad+=" ${f:t}"
done
check_eq "  every one of them understood line by line" "$bad" ""
check_has "the format is explained for GitHub" "$(<$LOTUS_ROOT/data/minecraft/README.md)" "## [leaderboard] – the board at the side of the screen"

# ── A panel with a server that talks like Minecraft, and stand-ins for Mojang, PaperMC and Modrinth ──
free_port; FAKE=$REPLY
FAKE_LOG=$HOME/fake.log python3 -B $LOTUS_ROOT/tests/mcweb/fake-apis.py $FAKE &>/dev/null &!
FAKEPID=$!
MC=$HOME/Minecraft S=$MC/survival
mkdir -p $S/.lotus $S/world/stats $HOME/jdk/bin
cat > $S/fake.zsh <<'X'
ts() { print -r -- "[$(date +%H:%M:%S) INFO]: $*" }
ts "Starting minecraft server version 1.21.4"
ts 'Done (1.234s)! For help, type "help"'
ts "Steve joined the game"
ts "<Steve> hello there"
ts "Steve has made the advancement [Stone Age]"
ts $'System chat: \e[38;2;255;255;85mAlex joined the game\e[0m'
ts $'System chat: Alex has made the advancement \e[38;2;85;255;85m[Diamonds!]\e[0m'
while read -r line; do
  case $line in
    stop) ts "Stopping server"; exit 0 ;;
    *) ts "got: $line" ;;
  esac
done
X
print -r -- '#!/bin/zsh
cd "${0:A:h}"
exec /bin/zsh ./fake.zsh
exec "/nowhere/bin/java" -Xms3G -Xmx3G -jar server.jar nogui' > $S/start.command
chmod +x $S/start.command
print "eula=true" > $S/eula.txt
print -r -- $'motd=A Lotus \\u00A7aserver\nmax-players=8\nserver-port=25565\ndifficulty=easy\nonline-mode=false\nwhite-list=false' > $S/server.properties
print -r -- $'type=vanilla\nversion=1.21.4' > $S/.lotus/server.conf
print -r -- '[{"name":"Notch","uuid":"069a79f4-44e9-4726-a5be-fca90e38aaf5","expiresOn":"2030-01-01 00:00:00 +0000"},{"name":"Alex","uuid":"ec561538-f3fd-461d-aff5-086b22154bce","expiresOn":"2030-01-01 00:00:00 +0000"}]' > $S/usercache.json
print -r -- '{"stats":{"minecraft:custom":{"minecraft:player_kills":7,"minecraft:deaths":2,"minecraft:play_time":144000},"minecraft:mined":{"minecraft:stone":120,"minecraft:diamond_ore":3}},"DataVersion":4000}' > $S/world/stats/069a79f4-44e9-4726-a5be-fca90e38aaf5.json
print -r -- '{"stats":{"minecraft:custom":{"minecraft:player_kills":9,"minecraft:deaths":4,"minecraft:play_one_minute":72000}},"DataVersion":2000}' > $S/world/stats/ec561538-f3fd-461d-aff5-086b22154bce.json
# a Java for the setup (it only has to say its version)
print -r -- $'#!/bin/sh\necho \'openjdk version "21.0.4" 2024-07-16\' >&2' > $HOME/jdk/bin/java
chmod +x $HOME/jdk/bin/java

free_port; PORT=$REPLY B=http://127.0.0.1:$PORT
STATE=$HOME/.local/state/lotus
env LOTUS_STATE=$STATE LOTUS_CACHE=$HOME/.cache/lotus LOTUS_MC_HOME=$MC LOTUS_MC_WEB_PORT=$PORT LOTUS_VERSION=9.9.9 \
  LOTUS_MOJANG_META=http://127.0.0.1:$FAKE/mojang/version_manifest_v2.json LOTUS_PAPER_API=http://127.0.0.1:$FAKE/paper \
  LOTUS_MODRINTH_API=http://127.0.0.1:$FAKE/modrinth LOTUS_MODRINTH_CDN=http://127.0.0.1:$FAKE/cdn/ LOTUS_MC_JAVA_HOME=$HOME/jdk \
  LOTUS_GEYSER_API=http://127.0.0.1:$FAKE/geyser \
  python3 -B $W/panel.py > $HOME/panel.out 2>&1 &!
PANEL=$!
check "the panel answers" wait_for 30 curl -sf -o /dev/null $B/favicon.svg
KEY=$(<$STATE/mc-web/key)
check_eq "its key: only you can read it" "$(fmode $STATE/mc-web/key)" 600
check_has "it says where it is" "$(<$STATE/mc-web/panel.json)" "\"port\": $PORT"
api() { curl -s -H "X-Lotus-Key: $KEY" -H "Content-Type: application/json" "$@" }
jq_() { python3 -c "import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))" "$1" }
code() { curl -s -o /dev/null -w '%{http_code}' "$@" }

# ── who may ask ──
check_eq "without the key: 401" "$(code $B/api/info)" 401
check_eq "the page without the key: a page that says how to open it" "$(code $B/)" 401
check_eq "another name for this computer (DNS rebinding): 421" "$(code -H 'Host: evil.example:'$PORT $B/api/info)" 421
check_eq "a wrong key in the link: 401" "$(code "$B/?key=nope")" 401
check_has "the link with the key signs in with a cookie" "$(curl -s -D - -o /dev/null "$B/?key=$KEY" | tr -d '\r')" "Set-Cookie: lotus_mc=$KEY; Path=/; Max-Age=2592000; HttpOnly; SameSite=Strict"
check_has "  the page then has the key for its requests" "$(curl -s -b lotus_mc=$KEY $B/)" '<meta name="lotus-key" content="'$KEY'">'
check_eq "  reading with the cookie works" "$(code -b lotus_mc=$KEY $B/api/info)" 200
check_eq "  but a change needs the key in a header too (no other site can send one)" "$(code -b lotus_mc=$KEY -X POST $B/api/servers/survival/power)" 403
check_eq "  and a request from another origin is refused" "$(code -H "X-Lotus-Key: $KEY" -H 'Origin: http://evil.example' -X POST -d '{}' $B/api/servers/survival/power)" 403
check_eq "the scripts are there, nothing outside the folder" "$(code $B/static/js/app.js) $(code --path-as-is $B/static/../panel.py)" "200 404"
check_has "the theme's colors as CSS" "$(curl -s $B/theme.css)" "--logo:"

# ── the server, and lotus.txt ──
check_eq "the server is found" "$(api $B/api/info | jq_ '[s["id"] for s in d["servers"]]')" "['survival']"
api $B/api/servers/survival >/dev/null
check "lotus.txt is made from its files" test -f $S/lotus.txt
txt=$(<$S/lotus.txt)
check_has "  with the game's settings" "$txt" "difficulty = easy"
check_has "  the memory of start.command" "$txt" "memory = 3G"
check_has "  and the description, § codes as &" "$txt" "motd = A Lotus &aserver"
check_eq "state: stopped" "$(api $B/api/servers/survival | jq_ 'd["state"]')" stopped

check_eq "start" "$(api -X POST -d '{"action":"start"}' $B/api/servers/survival/power | jq_ 'd["mode"]')" ours
running() { [[ $(api $B/api/servers/survival | jq_ 'd["state"]') == running ]] }
check "  it runs" wait_for 10 running
st=$(api $B/api/servers/survival)
check_eq "  who is online, from the log (also as Paper 26 writes it: System chat: …)" "$(print -r -- $st | jq_ '[p["name"] for p in d["online"]]')" "['Steve', 'Alex']"
check_eq "  what happened: ready, a join, chat, a goal – and Alex's join and goal" "$(print -r -- $st | jq_ '[e["kind"] for e in d["events"]]')" "['ready', 'join', 'chat', 'goal', 'join', 'goal']"
cons=$(api "$B/api/servers/survival/console?since=0")
check_eq "  the console shows them without System chat: and without color codes" "$(print -r -- $cons | jq_ '[(l["k"], l["t"].split("]: ", 1)[1]) for l in d["lines"] if "Alex" in l["t"]]')" "[('join', 'Alex joined the game'), ('goal', 'Alex has made the advancement [Diamonds!]')]"
check_eq "  commands can be typed" "$(print -r -- $st | jq_ 'd["canSend"]')" True
check_eq "a command" "$(api -X POST -d '{"command":"/time set day"}' $B/api/servers/survival/console | jq_ 'd["ok"]')" True
check "  the server got it" wait_for 5 grep -q "got: time set day" $S/.lotus/console.log
con=$(api "$B/api/servers/survival/console?since=0")
check_eq "  the console shows it, with a kind per line" "$(print -r -- $con | jq_ '[(l["k"], l["t"]) for l in d["lines"] if l["k"] == "cmd"]')" "[('cmd', '[Lotus] > time set day')]"
check_eq "  and remembers it for ↑" "$(print -r -- $con | jq_ 'd["history"]')" "['time set day']"
check_eq "whitelist while it runs: by command" "$(api -X POST -d '{"action":"whitelist-add","name":"Alex"}' $B/api/servers/survival/players >/dev/null; wait_for 5 grep -q 'got: whitelist add Alex' $S/.lotus/console.log && print sent)" sent
check_eq "a bad name is refused" "$(api -X POST -d '{"action":"op","name":"no spaces"}' $B/api/servers/survival/players | jq_ 'd["error"]')" name
check_eq "an announcement on Vanilla: /title" "$(api -X POST -d '{"title":"<gradient:#ff0000:#0000ff>ab</gradient>","subtitle":"&7hi"}' $B/api/servers/survival/announce | jq_ 'd["ok"]')" True
check "  the title as JSON text" wait_for 5 grep -q 'got: title @a title {"text":"","extra":\[{"text":"a","color":"#ff0000"},{"text":"b","color":"#0000ff"}\]}' $S/.lotus/console.log
check "  and the subtitle" grep -q 'got: title @a subtitle {"text":"","extra":\[{"text":"hi","color":"gray"}\]}' $S/.lotus/console.log

# a planned restart: the warnings and the last seconds by /tellraw and /title, then a stop and a start
api -X POST -d '{"action":"warn","warn":["10s"]}' $B/api/servers/survival/schedule >/dev/null
check_eq "a restart in 12 seconds" "$(api -X POST -d '{"action":"plan","what":"restart","minutes":0.2}' $B/api/servers/survival/schedule | jq_ 'd["what"]')" restart
check_eq "  shows as the next one" "$(api $B/api/servers/survival/schedule | jq_ 'd["upcoming"][0]["what"]')" restart
check "  its countdown starts" wait_for 6 eval '[[ $(api $B/api/servers/survival | jq_ "(d[\"countdown\"] or {}).get(\"label\")") == Restart ]]'
check "  the players are warned 10 seconds before" wait_for 8 grep -q 'got: tellraw @a .*The server will restart in .*10 seconds' $S/.lotus/console.log
check "  and see the last seconds as big numbers" wait_for 9 grep -q 'got: title @a title .*"text":"3"' $S/.lotus/console.log
check "  then it stops" wait_for 12 grep -q "Stopping server" $S/.lotus/console.log
check "  and starts again" wait_for 15 eval 'running && grep -q "Steve joined" $S/.lotus/console.log'
check_eq "  nothing is planned any more" "$(api $B/api/servers/survival/schedule | jq_ 'd["upcoming"]')" "[]"
api -X POST -d '{"action":"plan","what":"stop","minutes":30}' $B/api/servers/survival/schedule >/dev/null
check_eq "a plan can be cancelled" "$(api -X POST -d '{"action":"cancel"}' $B/api/servers/survival/schedule | jq_ 'd["cancelled"]')" 1

check_eq "stop" "$(api -X POST -d '{"action":"stop"}' $B/api/servers/survival/power | jq_ 'd["state"]')" stopping
stopped() { [[ $(api $B/api/servers/survival | jq_ 'd["state"]') == stopped ]] }
check "  it stopped" wait_for 10 stopped
check_eq "whitelist while it is stopped: in whitelist.json (offline-mode UUID)" \
  "$(api -X POST -d '{"action":"whitelist-add","name":"Bob"}' $B/api/servers/survival/players | jq_ '[(e["name"], e["uuid"]) for e in d["whitelist"]]')" \
  "[('Bob', 'faa5dca3-c3d4-354b-ae1b-dde9e5a14b3b')]"
check_eq "  a ban with its reason" "$(api -X POST -d '{"action":"ban","name":"Alex","reason":"griefing"}' $B/api/servers/survival/players | jq_ '[(e["name"], e["reason"]) for e in d["banned"]]')" "[('Alex', 'griefing')]"
check "  lotus.txt has the lists too" wait_for 4 grep -q "^whitelist = Bob$" $S/lotus.txt
check "  kick needs a running server" eval '[[ $(api -X POST -d "{\"action\":\"kick\",\"name\":\"Bob\"}" $B/api/servers/survival/players | jq_ "d[\"error\"]") == offline ]]'

# ── both files say the same ──
sedi 's/^difficulty = easy$/difficulty = hard/; s/^whitelist = Bob$/whitelist = Bob, Carl/' $S/lotus.txt
check "lotus.txt changed by hand → server.properties" wait_for 5 grep -q "^difficulty=hard$" $S/server.properties
check "  a name added there → whitelist.json" wait_for 5 grep -q '"name": "Carl"' $S/whitelist.json
sedi 's/^max-players=8$/max-players=12/' $S/server.properties
check "server.properties changed elsewhere → lotus.txt" wait_for 5 grep -q "^max-players = 12$" $S/lotus.txt
check_eq "settings from the panel" "$(api -X POST -d '{"pvp":"off","view-distance":"40","difficulty":"extreme"}' $B/api/servers/survival/settings | jq_ 'd["bad"]')" "{'difficulty': 'value'}"
check "  pvp=false in server.properties" grep -q "^pvp=false$" $S/server.properties
check "  a number too big is made the biggest one" grep -q "^view-distance=32$" $S/server.properties
check "  and in lotus.txt" grep -q "^pvp = off$" $S/lotus.txt
api -X POST -d '{"memory":"5G"}' $B/api/servers/survival/settings >/dev/null
check "  the memory goes into start.command" grep -q -- "-Xms5G -Xmx5G" $S/start.command
api -X POST -d '{"motd":"<gradient:#ff8ab4:#ffd27a><b>Lotus</b> server</gradient>","motd2":"&7two"}' $B/api/servers/survival/look >/dev/null
check_eq "the description: server.properties gets the 16 colors" "$(grep '^motd=' $S/server.properties)" 'motd=\u00A7c\u00A7lLo\u00A77\u00A7ltu\u00A76\u00A7ls\u00A76 server\n\u00A77two'
check_has "  lotus.txt keeps the gradient" "$(<$S/lotus.txt)" "motd = <gradient:#ff8ab4:#ffd27a><b>Lotus</b> server</gradient>"
# Paper writes the same look back in its own codes when it starts – that is no change by hand
sedi 's/^motd=.*$/motd=§c§lL§c§lo§7§lt§7§lu§6§ls§6 server\\n§7two/' $S/server.properties
sleep 3
check_has "  the server writing it back its own way changes nothing" "$(<$S/lotus.txt)" "motd = <gradient:#ff8ab4:#ffd27a><b>Lotus</b> server</gradient>"

# ── the icon ──
python3 - $HOME/icon64.png 64 $HOME/icon32.png 32 <<'X'
import struct, sys, zlib
for path, n in ((sys.argv[1], int(sys.argv[2])), (sys.argv[3], int(sys.argv[4]))):
    raw = b"".join(b"\x00" + bytes([200, 100, 50] * n) for _ in range(n))
    c = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + c(b"IHDR", struct.pack(">IIBBBBB", n, n, 8, 2, 0, 0, 0)) + c(b"IDAT", zlib.compress(raw)) + c(b"IEND", b""))
X
check_eq "an icon that is not 64 × 64 is refused" "$(code -H "X-Lotus-Key: $KEY" -X PUT --data-binary @$HOME/icon32.png $B/api/servers/survival/icon)" 400
check_eq "a 64 × 64 PNG becomes server-icon.png" "$(code -H "X-Lotus-Key: $KEY" -X PUT --data-binary @$HOME/icon64.png $B/api/servers/survival/icon)" 200
check "  there it is" cmp -s $HOME/icon64.png $S/server-icon.png

# ── the leaderboard ──
board=$(api $B/api/servers/survival/board)
check_eq "top kills from the statistics files, offline players too" "$(print -r -- $board | jq_ '[(r["name"], r["text"]) for r in d["tops"]["kills"]]')" "[('Alex', '9'), ('Notch', '7')]"
check_eq "  playtime from both kinds of files (play_time, play_one_minute)" "$(print -r -- $board | jq_ '[(r["name"], r["text"]) for r in d["tops"]["playtime"]]')" "[('Notch', '2h 0m'), ('Alex', '1h 0m')]"
board=$(api -X POST -d '{"show":true,"title":"&6Top","bricks":[{"kind":"top","stat":"mined","count":2},{"kind":"mine","stat":"kills"},{"kind":"countdown"},{"kind":"nope"}]}' $B/api/servers/survival/board)
check_eq "bricks → the lines of lotus.txt (one it does not know is left out)" "$(grep '^line = ' $S/lotus.txt | tr '\n' '|')" "line = top mined 2|line = mine kills|line = countdown|"
check_eq "  the lines for the plugin" "$(print -r -- $board | jq_ 'd["lines"][1:]')" "['§71. §fNotch §8· §x§f§5§d§3§9§b123', '§x§f§8§b§8§d§0⚔ §7Kills §f{mine:kills}', '{countdown}']"
check_eq "  each player's own numbers" "$(print -r -- $board | jq_ 'd["mine"]["069a79f4-44e9-4726-a5be-fca90e38aaf5"]')" "{'kills': '7'}"

# ── plugins: Vanilla has none, a Paper server gets them from Modrinth ──
check_eq "Vanilla: no marketplace" "$(api "$B/api/servers/survival/market?q=x" | jq_ 'd["error"]')" vanilla
print -r -- $'type=paper\nversion=1.21.4' > $S/.lotus/server.conf
kill $PANEL 2>/dev/null; sleep 0.5
env LOTUS_STATE=$STATE LOTUS_CACHE=$HOME/.cache/lotus LOTUS_MC_HOME=$MC LOTUS_MC_WEB_PORT=$PORT LOTUS_VERSION=9.9.9 \
  LOTUS_MOJANG_META=http://127.0.0.1:$FAKE/mojang/version_manifest_v2.json LOTUS_PAPER_API=http://127.0.0.1:$FAKE/paper \
  LOTUS_MODRINTH_API=http://127.0.0.1:$FAKE/modrinth LOTUS_MODRINTH_CDN=http://127.0.0.1:$FAKE/cdn/ LOTUS_MC_JAVA_HOME=$HOME/jdk \
  LOTUS_GEYSER_API=http://127.0.0.1:$FAKE/geyser \
  python3 -B $W/panel.py > $HOME/panel.out 2>&1 &!
PANEL=$!
check "the panel starts again with the same key" eval 'wait_for 30 curl -sf -o /dev/null $B/favicon.svg && [[ $(<$STATE/mc-web/key) == $KEY ]]'
check_eq "search: plugins for this version" "$(api "$B/api/servers/survival/market?q=good" | jq_ '[h["slug"] for h in d["hits"]]')" "['good', 'needsdep']"
check_has "  Modrinth is asked for Paper's loaders and the version" "$(<$HOME/fake.log)" 'versions%3A1.21.4'
check_has "  and told who asks" "$(<$HOME/fake.log)" "homebrew-lotus/9.9.9 (lotus minecraft web panel)"
added=$(api -X POST -d '{"action":"add","id":"needsdep"}' $B/api/servers/survival/plugins)
check_eq "add one: it waits, with what it needs" "$(print -r -- $added | jq_ '[p["title"] for p in d["pending"]]')" "['Needs Dep', 'The Dep']"
check "  downloaded and checked already" test -s $S/.lotus/pending/needsdep.jar
check "  but not in plugins/ while the server could run" test ! -e $S/plugins/needsdep.jar
check_has "a wrong checksum: nothing is kept" "$(api -X POST -d '{"action":"add","id":"broken"}' $B/api/servers/survival/plugins | jq_ 'd["detail"]')" "checksum mismatch"
check "  no file left behind" eval '[[ -z $(ls -a $S/.lotus/pending | grep broken) ]]'
check_eq "a .jar of your own waits too" "$(curl -s -H "X-Lotus-Key: $KEY" -X PUT --data-binary @$LOTUS_ROOT/tests/mcweb/fake-apis.py "$B/api/servers/survival/upload?name=notajar.jar" | jq_ 'd["error"]')" notjar
python3 -c 'import zipfile,sys; z=zipfile.ZipFile(sys.argv[1],"w"); z.writestr("plugin.yml","name: Mine\nversion: 2.0\nmain: a.B\n"); z.close()' $HOME/mine.jar
check_eq "  a real one" "$(curl -s -H "X-Lotus-Key: $KEY" -X PUT --data-binary @$HOME/mine.jar "$B/api/servers/survival/upload?name=mine.jar" | jq_ 'd["name"]')" Mine
python3 -c 'import zipfile,sys; z=zipfile.ZipFile(sys.argv[1],"w"); z.writestr("fabric.mod.json","{\"id\":\"m\"}"); z.close()' $HOME/mod.jar
check_eq "  a Fabric mod is no plugin" "$(curl -s -H "X-Lotus-Key: $KEY" -X PUT --data-binary @$HOME/mod.jar "$B/api/servers/survival/upload?name=mod.jar" | jq_ 'd["error"]')" "wrongkind:mod"
check_eq "install while stopped: right away" "$(api -X POST -d '{"action":"install"}' $B/api/servers/survival/plugins | jq_ 'sorted(d["installed"])')" "['Mine 2.0', 'Needs Dep 1.0', 'The Dep 1.0']"
check "  in plugins/" eval '[[ -f $S/plugins/needsdep.jar && -f $S/plugins/dep.jar && -f $S/plugins/mine.jar ]]'
check_has "  noted in .lotus/plugins.tsv, the file the terminal uses" "$(<$S/.lotus/plugins.tsv)" $'AAneedsdep\tneedsdep\tNeeds Dep\t1.0\tneedsdep.jar'
check_eq "  the list says where each came from" "$(api $B/api/servers/survival/plugins | jq_ 'sorted((p["name"], p["from"]) for p in d["installed"])')" "[('Mine', 'own'), ('Needs Dep', 'modrinth'), ('The Dep', 'modrinth')]"
check_eq "remove one" "$(api -X POST -d '{"action":"remove","file":"mine.jar"}' $B/api/servers/survival/plugins | jq_ 'len(d["installed"])')" 2
check_eq "  not with a path in its name" "$(api -X POST -d '{"action":"remove","file":"../start.command"}' $B/api/servers/survival/plugins | jq_ 'd["error"]')" remove
check "  start.command is still there" test -x $S/start.command

# ── Bedrock players: Geyser and Floodgate from GeyserMC ──
gey=$(api -X POST -d '{"action":"add","id":"geyser"}' $B/api/servers/survival/plugins)
check_eq "Geyser brings Floodgate along, from GeyserMC" "$(print -r -- $gey | jq_ 'd["added"]')" "['Geyser 2.9.0-b77', 'Floodgate 2.9.0-b77']"
check_has "  checked and waiting" "$(api $B/api/servers/survival/plugins | jq_ '[(r["id"], r["file"]) for r in d["pending"]]')" "('geyser:floodgate', 'floodgate-spigot.jar')"
check_eq "  the Bedrock card knows it waits" "$(api $B/api/servers/survival/plugins | jq_ '(d["bedrock"]["waiting"], d["bedrock"]["geyser"])')" "(True, False)"
check_has "  GeyserMC is asked for the newest build" "$(<$HOME/fake.log)" '/geyser/projects/floodgate/versions/latest/builds/latest'
api -X POST -d '{"action":"install"}' $B/api/servers/survival/plugins >/dev/null
check "  installed while stopped" eval '[[ -f $S/plugins/Geyser-Spigot.jar && -f $S/plugins/floodgate-spigot.jar ]]'
check_has "  noted, so an update replaces the file" "$(<$S/.lotus/plugins.tsv)" $'geyser:geyser\tgeyser\tGeyser\t2.9.0-b77\tGeyser-Spigot.jar'
mkdir -p $S/plugins/Geyser-Spigot; print -r -- $'bedrock:\n  address: 0.0.0.0\n  port: 19133\nremote:\n  port: 25565' > $S/plugins/Geyser-Spigot/config.yml
check_eq "  Bedrock players' port, from Geyser's config" "$(api $B/api/servers/survival | jq_ 'd["address"]["bedrock"]["port"]')" 19133
check_eq "  the list says where they came from" "$(api $B/api/servers/survival/plugins | jq_ 'sorted(p["from"] for p in d["installed"] if p["name"] in ("Geyser", "Floodgate"))')" "['geysermc', 'geysermc']"

# ── the plugin's instructions (a Paper server with a plugins folder) ──
mkdir -p $S/plugins/LotusBridge
api -X POST -d '{"show":true}' $B/api/servers/survival/board >/dev/null
check "panel.json for the Lotus plugin" wait_for 4 test -f $S/plugins/LotusBridge/panel.json
pj=$S/plugins/LotusBridge/panel.json
check_eq "  the description with every color" "$(jq_ 'd["motd"][0]' < $pj)" "$(t '<gradient:#ff8ab4:#ffd27a><b>Lotus</b> server</gradient>')"
check_eq "  the board, on" "$(jq_ 'd["board"]["on"]' < $pj)" True
board=$(api -X POST -d '{"bricks":[{"kind":"top","stat":"kills","stats":["kills","playtime"],"count":2},{"kind":"mine","stat":"kills","label":"My kills"},{"kind":"text","text":"&7{player} %server_online%"}]}' $B/api/servers/survival/board)
check_eq "top lists that take turns, and labels of their own: in lotus.txt" "$(grep '^line = ' $S/lotus.txt | tr '\n' '|')" "line = top kills,playtime 2|line = mine kills | My kills|line = text &7{player} %server_online%|"
check_eq "  one block of pages for the plugin" "$(print -r -- $board | jq_ '(len(d["lines"][0]["rotate"]), d["lines"][0]["every"], [len(p) for p in d["lines"][0]["rotate"]])')" "(2, 8, [3, 3])"
check_has "  the label" "$(print -r -- $board | jq_ 'd["lines"][1]')" "My kills"
check_eq "  placeholders stay for the plugin to fill in" "$(print -r -- $board | jq_ 'd["lines"][2]')" "§7{player} %server_online%"
tops_ok() { [[ $(jq_ 'd["board"]["tops"]["kills"][0]' < $pj) == "['Alex', '9']" ]] }
check "  every number for PlaceholderAPI (%lotus_stat_kills% …)" wait_for 4 tops_ok

# ── the economy ──
check_eq "the economy is off until it is turned on" "$(api $B/api/servers/survival/economy | jq_ '(d["values"]["on"], d["values"]["daily-limit"], d["plugin"])')" "('off', '5000', True)"
check_eq "  turned on" "$(api -X POST -d '{"on":true,"start":"250","daily-limit":"4000","symbol":"$"}' $B/api/servers/survival/economy | jq_ 'd["bad"]')" "{}"
check_has "  in lotus.txt" "$(<$S/lotus.txt)" $'[economy]'
check_eq "  for the plugin: in cents" "$(jq_ '(d["economy"]["on"], d["economy"]["start"], d["economy"]["dailyLimit"], d["economy"]["dupeLimit"])' < $pj)" "(True, 25000, 400000, 150000)"
check_eq "  a value that does not fit is refused" "$(api -X POST -d '{"sell-ratio":"300%"}' $B/api/servers/survival/economy | jq_ 'd["bad"]')" "{'sell-ratio': 'value'}"
check_eq "prices before the plugin listed the server's items: Lotus' raw prices" "$(api $B/api/servers/survival/prices | jq_ '(d["fromServer"], len(d["rows"]) > 250)')" "(False, True)"
mkdir -p $S/plugins/LotusBridge/economy
python3 - $S/plugins/LotusBridge/economy/items.json <<'PY'
import json, sys
items = ["OAK_LOG", "OAK_PLANKS", "OAK_SLAB", "STICK", "LAPIS_ORE", "LAPIS_LAZULI", "EMERALD", "ELYTRA", "NAME_TAG",
         "PAPER", "SUGAR_CANE", "IRON_INGOT", "IRON_NUGGET", "TNT", "GUNPOWDER", "SAND", "GLASS"]
c = lambda r, n, t, *ins: {"result": r, "count": n, "type": t, "inputs": [[i] for i in ins]}
recipes = [c("OAK_PLANKS", 4, "craft", "OAK_LOG"), c("STICK", 4, "craft", "OAK_PLANKS", "OAK_PLANKS"),
           c("OAK_SLAB", 6, "craft", "OAK_PLANKS", "OAK_PLANKS", "OAK_PLANKS"), c("PAPER", 3, "craft", *["SUGAR_CANE"] * 3),
           {"result": "NAME_TAG", "count": 1, "type": "craft", "inputs": [["IRON_NUGGET"], ["PAPER"]]},
           c("IRON_NUGGET", 9, "craft", "IRON_INGOT"), c("TNT", 1, "craft", *(["GUNPOWDER"] * 5 + ["SAND"] * 4)),
           c("GLASS", 1, "smelt", "SAND")]
ench = [{"key": "minecraft:sharpness", "max": 5, "treasure": False, "curse": False, "weight": 10},
        {"key": "minecraft:mending", "max": 1, "treasure": True, "curse": False, "weight": 2},
        {"key": "minecraft:binding_curse", "max": 1, "treasure": True, "curse": True, "weight": 1}]
json.dump({"version": "1.21.4", "items": [{"id": i} for i in items], "recipes": recipes, "enchantments": ench}, open(sys.argv[1], "w"))
PY
prices=$(api $B/api/servers/survival/prices)
pr() { print -r -- $prices | jq_ "{r['item']: r for r in d['rows']}$1" }
check_eq "the server's items: prices from recipes (logs → planks: a quarter, plus 5 %)" "$(pr '["OAK_PLANKS"]["buy"]')" 53
check_eq "  selling: 30 % of the price" "$(pr '["OAK_PLANKS"]["sell"]')" 15
check_eq "  really rare things are not for sale" "$(pr '.get("ELYTRA")')" None
check_eq "  a price of Lotus gives way to a recipe far cheaper (name tags from paper and a nugget)" "$(pr '["NAME_TAG"]["buy"] < 500')" True
check_eq "  emeralds do not sell (villagers hand them out)" "$(pr '["EMERALD"]["sell"]')" 0
check_eq "  an ore costs more than Fortune III gets out of it" "$(print -r -- $prices | jq_ '[(f["item"], f["price"], f["now"]) for f in d["fixes"] if f["item"] == "LAPIS_ORE"]')" "[('LAPIS_ORE', 'buy', 3411)]"
check_eq "  without dupes allowed, TNT and sand are no duped things" "$(pr '["TNT"]["dupe"]')" False
check_has "  prices.tsv for the plugin" "$(<$S/plugins/LotusBridge/economy/prices.tsv)" $'OAK_PLANKS\tbuilding\t53\t15\t'
check_eq "  enchanted books: every level, no curses, the shop does not buy them back" "$(print -r -- $prices | jq_ '[(r["item"], r["name"], r["buy"], r["sell"]) for r in d["rows"] if r["cat"] == "books"][::2]')" "[('ENCHANTED_BOOK@mending:1', 'Mending book', 40000, 0), ('ENCHANTED_BOOK@sharpness:2', 'Sharpness II book', 12000, 0), ('ENCHANTED_BOOK@sharpness:4', 'Sharpness IV book', 24000, 0)]"
check_eq "  a book's own price" "$(api -X POST -d '{"item":"ENCHANTED_BOOK@sharpness:5","buy":"99"}' $B/api/servers/survival/prices | jq_ '[r["buy"] for r in d["rows"] if r["item"] == "ENCHANTED_BOOK@sharpness:5"]')" "[9900]"
api -X POST -d '{"item":"ENCHANTED_BOOK@sharpness:5","reset":true}' $B/api/servers/survival/prices >/dev/null
own=$(api -X POST -d '{"item":"OAK_LOG","buy":"0.10"}' $B/api/servers/survival/prices)
check_eq "a price of your own: what is made from it follows" "$(print -r -- $own | jq_ '[r["buy"] for r in d["rows"] if r["item"] in ("OAK_LOG", "OAK_PLANKS")]')" "[10, 3]"
own=$(api -X POST -d '{"item":"OAK_SLAB","sell":"5"}' $B/api/servers/survival/prices)
check_eq "  a sell price that would make money from nothing is lowered again" "$(print -r -- $own | jq_ '[(f["item"], f["price"], f["now"] <= 2) for f in d["fixes"] if f["item"] == "OAK_SLAB"]')" "[('OAK_SLAB', 'sell', True)]"
check_has "  kept in .lotus/prices-own.tsv" "$(<$S/.lotus/prices-own.tsv)" $'OAK_LOG\t10\t-\t'
check_eq "  and taken back" "$(api -X POST -d '{"item":"OAK_LOG","reset":true}' $B/api/servers/survival/prices | jq_ '[r["buy"] for r in d["rows"] if r["item"] == "OAK_LOG"]')" "[200]"
mkdir -p $S/config; print -r -- $'_version: 29\nunsupported-settings:\n  allow-headless-pistons: false\n  allow-piston-duplication: false\n  allow-unsafe-end-portal-teleportation: false\n  skip-tripwire-hook-placement-validation: false\nwatchdog:\n  early-warning-delay: 10000' > $S/config/paper-global.yml
api -X POST -d '{"allow-dupes":true}' $B/api/servers/survival/economy >/dev/null
check_eq "dupes allowed: Paper's three settings, nothing else" "$(grep -c ': true$' $S/config/paper-global.yml) $(grep -c 'allow-headless-pistons: false' $S/config/paper-global.yml)" "3 1"
check_eq "  TNT and sand now sell as duped things, and so does glass from sand" "$(api $B/api/servers/survival/prices | jq_ '[r["dupe"] for r in d["rows"] if r["item"] in ("TNT", "SAND", "GLASS")]')" "[True, True, True]"
check_eq "money of a player while the server is stopped: into balances.json" "$(api -X POST -d '{"name":"Notch","action":"give","amount":"50"}' $B/api/servers/survival/money | jq_ 'd["cents"]')" 30000
check_eq "  the richest, with names" "$(api $B/api/servers/survival/economy | jq_ '[(p["name"], p["cents"]) for p in d["richest"]]')" "[('Notch', 30000)]"
check_eq "  nobody who never played" "$(api -X POST -d '{"name":"Nobody","action":"give","amount":"5"}' $B/api/servers/survival/money | jq_ 'd["error"]')" player
check_eq "the board shows money in the server's currency" "$(pyw 'import board; print(board.money(1234.5, ("$", True, "Coins")))')" "1’234.50 \$"

# ── the spawn island ──
isl=$(api $B/api/servers/survival/island)
check_eq "the island: off, Lotus' designs to pick from" "$(print -r -- $isl | jq_ '(d["values"]["on"], [x["id"] for x in d["designs"]])')" "('off', ['lotus-pond', 'sky-garden', 'cherry-hill', 'cozy-camp', 'crystal-isle', 'platform'])"
check_eq "  each with its picture" "$(curl -s -H "X-Lotus-Key: $KEY" $B/api/servers/survival/island/designs/sky-garden.png | head -c 4 | od -An -c | tr -d ' ')" "211PNG"
check_eq "  the setup gets them too" "$(api $B/api/islands | jq_ 'len(d["designs"])')" 6
check_eq "  on, with a design" "$(api -X POST -d '{"on":true,"design":"cozy-camp","height":"180"}' $B/api/servers/survival/island | jq_ 'd["bad"]')" "{}"
check_eq "  a design that is not there is refused" "$(api -X POST -d '{"design":"nope"}' $B/api/servers/survival/island | jq_ 'd["bad"]')" "{'design': 'value'}"
check_eq "  for the plugin: the file, copied into its folder" "$(jq_ '(d["island"]["on"], d["island"]["file"], d["island"]["height"])' < $pj) $(test -s $S/plugins/LotusBridge/islands/cozy-camp.litematic && print copied)" "(True, 'cozy-camp.litematic', 180) copied"
gen=$(jq_ 'd["island"]["generation"]' < $pj)
api -X POST -d '{"rebuild":true}' $B/api/servers/survival/island >/dev/null
check "  build it again: a new generation" eval '[[ $(jq_ "d[\"island\"][\"generation\"]" < $pj) != $gen ]]'
check_eq "  a file that is no schematic is refused" "$(curl -s -H "X-Lotus-Key: $KEY" -X PUT --data-binary @$LOTUS_ROOT/tests/mcweb/fake-apis.py "$B/api/servers/survival/island/upload?name=x.litematic" | jq_ 'd["error"]')" litematic
pyw 'import litematic, sys; open(sys.argv[1], "wb").write(litematic.write({(x, 0, z): "minecraft:stone" for x in range(5) for z in range(5)}, "My rock"))' $HOME/rock.litematic
check_eq "  a .litematic of your own" "$(curl -s -H "X-Lotus-Key: $KEY" -X PUT --data-binary @$HOME/rock.litematic "$B/api/servers/survival/island/upload?name=My%20Rock.litematic" | jq_ 'd["id"]')" own-my-rock
check_eq "  read back block by block" "$(api $B/api/servers/survival/island | jq_ '[(x["name"], x["blocks"], x["size"]) for x in d["designs"] if x["own"]]')" "[('My rock', 25, [5, 1, 5])]"
check_eq "  and taken away again" "$(api -X DELETE $B/api/servers/survival/island/designs/own-my-rock | jq_ 'len(d["designs"])')" 6
check_eq "Litematica's format both ways: every block where it was" "$(pyw '
import litematic, random
r = random.Random(3)
b = {(r.randrange(40), r.randrange(30), r.randrange(40)): r.choice(["minecraft:stone", "minecraft:oak_log[axis=y]", "minecraft:water[level=0]", "minecraft:pink_petals[facing=east,flower_amount=3]"]) for _ in range(3000)}
mx, my, mz = (min(k[i] for k in b) for i in range(3))
back = litematic.read(litematic.write(b, "t"))["blocks"]
print(back == {(x - mx, y - my, z - mz): s for (x, y, z), s in b.items()})')" True

# ── world events ──
check_eq "an event line: name | kind | how long | when | options" "$(pyw 'import conf; e = conf.event_line("Mountains | amplified | 10m | daily 20:00 | height=1.4"); print(e["kind"], e["seconds"], e["when"], e["options"], "|", conf.event_text(e))')" "amplified 600 daily 20:00 {'height': '1.4'} | Mountains | amplified | 10m | daily 20:00 | height=1.4"
check_eq "  a kind or a plan it does not know is no event" "$(pyw 'import conf; print(conf.event_line("x | nope | 10m"), conf.event_line("x | flood | 10m | weekly"))')" "None None"
evs=$(api $B/api/servers/survival/events)
check_eq "events: off, nothing planned, six kinds" "$(print -r -- $evs | jq_ '(d["values"]["on"], d["events"], sorted(d["kinds"]), d["generator"]["set"])')" "('off', [], ['amplified', 'biome', 'flood', 'islands', 'superflat', 'void'], False)"
print -r -- $'settings:\n  allow-end: true\nworlds:\n  lobby:\n    generator: VoidGen\naliases: now-in-commands.yml' > $S/bukkit.yml
check_eq "  on: the Lotus plugin makes the overworld's new land (bukkit.yml, from the next start)" "$(api -X POST -d '{"action":"settings","on":true}' $B/api/servers/survival/events | jq_ '(d["values"]["on"], d["generator"]["set"], d["generator"]["active"])')" "('on', True, False)"
check_eq "  bukkit.yml keeps the rest" "$(sed -n '/^worlds:/,/^aliases/p' $S/bukkit.yml | tr '\n' '|')" "worlds:|  world:|    generator: LotusBridge:events|  lobby:|    generator: VoidGen|aliases: now-in-commands.yml|"
api -X POST -d '{"action":"settings","on":false}' $B/api/servers/survival/events >/dev/null
check "  off: Lotus' generator line is gone again" eval '! grep -q LotusBridge $S/bukkit.yml && grep -q VoidGen $S/bukkit.yml'
print -r -- $'worlds:\n  world:\n    generator: Terra:OVERWORLD' > $S/bukkit.yml
check_eq "  another plugin's generator is not taken over" "$(api -X POST -d '{"action":"settings","on":true}' $B/api/servers/survival/events | jq_ '(d["error"], d["detail"])')" "('generator', 'Terra:OVERWORLD')"
check "  and stays" grep -q "generator: Terra:OVERWORLD" $S/bukkit.yml
rm -f $S/bukkit.yml
saved=$(api -X POST -d '{"action":"save","events":[{"name":"Mountain madness","kind":"amplified","seconds":600,"when":"daily 20:00","options":{"height":"9"}},{"name":"Flat | land","kind":"superflat","seconds":300,"when":"manual","options":{"top":"sand","nope":"x"}}]}' $B/api/servers/survival/events)
check_eq "  events saved into lotus.txt, settings within their range" "$(grep '^event = ' $S/lotus.txt | tr '\n' '|')" "event = Mountain madness | amplified | 10m | daily 20:00 | height=2|event = Flat / land | superflat | 5m | manual | top=sand|"
check "  a planned one knows when it starts next" eval '[[ $(print -r -- $saved | jq_ "d[\"events\"][0][\"next\"] > 0") == True ]]'
check_eq "  starting one needs a running server" "$(api -X POST -d '{"action":"start","id":"mountain-madness-1"}' $B/api/servers/survival/events | jq_ 'd["error"]')" offline
check_eq "  daily at a time: due once that day, from that time on" "$(pyw '
import events, time
e = {"when": "daily 20:00"}
lt = time.localtime(); at = time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday, 20, 0, 0, 0, 0, -1))
print(events.due(e, None, at + 60), events.due(e, at + 30, at + 60), events.due(e, None, at - 60), events.due({"when": "every 3h"}, at, at + 3 * 3600 + 1))')" "True False False True"

# ── the welcome, and messages of plugins ──
api -X POST -d '{"welcome":{"title":"<gradient:#ff0000:#0000ff>Hi {player}!</gradient>","chat":"&7{player} is here"}}' $B/api/servers/survival/look >/dev/null
check_has "a welcome for who joins: in lotus.txt" "$(<$S/lotus.txt)" "title = <gradient:#ff0000:#0000ff>Hi {player}!</gradient>"
check "  for the plugin: {player} stays whole in a gradient, for it to fill in" wait_for 4 eval '[[ $(jq_ "d[\"welcome\"][\"title\"]" < $pj) == *"{player}"* && $(jq_ "d[\"welcome\"][\"on\"]" < $pj) == True ]]'
check_eq "  messages of other plugins: only admins see them" "$(jq_ 'd["chat"]["pluginMessages"]' < $pj)" admins
check_eq "  or everyone (Settings)" "$(api -X POST -d '{"plugin-messages":"everyone"}' $B/api/servers/survival/settings | jq_ 'd["bad"]') $(grep '^plugin-messages' $S/lotus.txt)" "{} plugin-messages = everyone"

# ── a new server, from the setup ──
preset=$(<$LOTUS_ROOT/data/minecraft/presets/pvp.txt)
check_eq "the versions of Paper, newest first" "$(api "$B/api/versions?type=paper" | jq_ 'd["versions"]')" "['1.21.4', '1.21.3', '1.0.0']"
check_eq "the Java a version needs, and the one found" "$(api "$B/api/java?version=1.21.4" | jq_ '(d["major"], d["label"])')" "(21, 'Java 21.0.4')"
body="{\"name\":\"Arena 1\",\"eula\":true,\"start\":false,\"text\":$(jstr "${preset/\[server\]/[server]
version = 1.21.4}")}"
job=$(api -X POST -d "$body" $B/api/create | jq_ 'd["job"]')
done_job() { [[ $(api $B/api/jobs/$job | jq_ 'd["done"]') == True ]] }
check "make a server from the PvP preset" wait_for 15 done_job
check_eq "  without an error" "$(api $B/api/jobs/$job | jq_ '(d["error"], d["data"]["server"])')" "(None, 'Arena-1')"
A=$MC/Arena-1
check_eq "  the server from PaperMC, checked" "$(<$A/server.jar)" "paper server jar"
check_eq "  start.command as the control center reads it" "$(tail -1 $A/start.command)" "exec \"$HOME/jdk/bin/java\" -Xms4G -Xmx4G -jar server.jar nogui"
check "  the EULA, as you accepted it" grep -q "^eula=true$" $A/eula.txt
check_eq "  its kind and version" "$(<$A/.lotus/server.conf)" $'type=paper\nversion=1.21.4'
check "  server.properties from the preset" eval 'grep -q "^pvp=true$" $A/server.properties && grep -q "^max-players=30$" $A/server.properties && grep -q "^spawn-protection=0$" $A/server.properties'
check_has "  lotus.txt with the rest: the board" "$(<$A/lotus.txt)" "line = mine kd"
check_has "  and the announcements" "$(<$A/lotus.txt)" "every = 20m"
check "  but not the preset's own section" eval '! grep -q "^\[preset\]" $A/lotus.txt'
job=$(api -X POST -d "$body" $B/api/create | jq_ 'd["job"]')
check "the same name again" wait_for 10 done_job
check_eq "  is refused" "$(api $B/api/jobs/$job | jq_ 'd["error"]')" exists
job=$(api -X POST -d "{\"name\":\"Broken\",\"eula\":false,\"text\":$(jstr $'[server]\ntype = paper\nversion = 1.0.0')}" $B/api/create | jq_ 'd["job"]')
check "a download with a wrong checksum" wait_for 10 done_job
check_eq "  is named" "$(api $B/api/jobs/$job | jq_ 'd["error"]')" checksum
check "  and leaves no folder behind" test ! -e $MC/Broken
check_eq "the setup's own marketplace, before there is a server" "$(api "$B/api/market?type=paper&version=1.21.4" | jq_ 'len(d["hits"])')" 2

# ── MCP ──
mcp() { curl -s -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" -d "$1" $B/mcp }
check_eq "MCP: initialize" "$(mcp '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}' | jq_ '(d["result"]["protocolVersion"], d["result"]["serverInfo"]["name"])')" "('2025-06-18', 'lotus-minecraft')"
check_eq "  a notification gets no answer (202)" "$(code -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" -d '{"jsonrpc":"2.0","method":"notifications/initialized"}' $B/mcp)" 202
tools=$(mcp '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')
check_eq "  its tools" "$(print -r -- $tools | jq_ 'len(d["result"]["tools"])')" 29
check_eq "  each with a schema" "$(print -r -- $tools | jq_ 'all(t["inputSchema"]["type"] == "object" for t in d["result"]["tools"])')" True
check_has "  a tool call" "$(mcp '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_servers","arguments":{}}}' | jq_ 'd["result"]["content"][0]["text"]')" '"id": "Arena-1"'
check_eq "  a server that is not there is a tool error, not a crash" "$(mcp '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"power","arguments":{"server":"nope","action":"start"}}}' | jq_ 'd["result"]["isError"]')" True
print eula=false > $MC/Arena-1/eula.txt
check_eq "  the EULA stays with the person: an AI cannot start a server that lacks it" "$(mcp '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"power","arguments":{"server":"Arena-1","action":"start"}}}' | jq_ '(d["result"]["isError"], "EULA" in d["result"]["content"][0]["text"])')" "(True, True)"
check_eq "  an unknown method" "$(mcp '{"jsonrpc":"2.0","id":7,"method":"nope"}' | jq_ 'd["error"]["code"]')" -32601
check_eq "  without the key: 401" "$(code -H 'Content-Type: application/json' -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' $B/mcp)" 401
check_has "MCP over stdio (lotus mc mcp)" "$(print -r -- '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_settings","arguments":{"server":"survival"}}}' | LOTUS_STATE=$STATE python3 -B $W/panel.py --mcp-stdio)" 'pvp'

# ── the page's scripts ──
if (( $+commands[node] )); then
  tmp=$HOME/js; mkdir -p $tmp
  local js bad=
  for js in $W/static/js/*.js $W/static/js/pages/*.js; do
    cp $js $tmp/x.mjs
    node --check $tmp/x.mjs >/dev/null 2>&1 || bad+=" ${js:t}"
  done
  check_eq "every script of the page is valid JavaScript" "$bad" ""
  cp $W/static/js/text.js $tmp/text.mjs
  samples='["&aHello &lWorld","<gradient:#ff8ab4:#ffd27a><b>Lotus</b> server</gradient> &7v1","<rainbow>Rainbow!</rainbow>","a \\<b> \\& c","&l&aNot bold","<red>red</red> after","§x§f§f§8§a§b§4hex"]'
  jsout=$(cd $tmp && node --input-type=module -e "import { parse } from './text.mjs'; const s = $samples; console.log(JSON.stringify(s.map((t) => parse(t).map((c) => [c.c, c.color, [...c.st].sort().join('')]))))")
  pyout=$(pyw "import json, mctext; s = json.loads(r'''$samples'''); print(json.dumps([[[c.c, c.color, ''.join(sorted(c.st))] for c in mctext.parse(t)] for t in s], separators=(',', ':'), ensure_ascii=False))")
  check_eq "the page draws the markup the way the server writes it (Python = JavaScript)" "$jsout" "$pyout"
else
  print -r -- "  · no node: the scripts' checks are skipped"
fi

# ── /mc web ──
kill $PANEL 2>/dev/null; sleep 0.5
free_port; export LOTUS_MC_WEB_PORT=$REPLY LOTUS_MC_HOME=$MC
lotus() { $LOTUS_ROOT/bin/lotus "$@" }
check_has "/mc web status: not running" "$(lotus mc web status 2>&1 | plain)" "not running"
url=$(lotus mc web url 2>/dev/null)
check_eq "lotus mc web url starts it and prints the link" "$url" "http://127.0.0.1:$LOTUS_MC_WEB_PORT/?key=$(<$STATE/mc-web/key)"
check_has "  it runs" "$(lotus mc web status 2>&1 | plain)" "The web panel runs"
check_eq "  in the background, on its own" "$(curl -s -o /dev/null -w '%{http_code}' -b lotus_mc=$(<$STATE/mc-web/key) http://127.0.0.1:$LOTUS_MC_WEB_PORT/api/info)" 200
check_has "/mc web stop" "$(lotus mc web stop 2>&1 | plain)" "The web panel is stopped"
check "  it is gone" wait_for 5 eval '! curl -s -o /dev/null http://127.0.0.1:$LOTUS_MC_WEB_PORT/favicon.svg'
check_has "the cheatsheet lists /mc web" "$(grep -c $'^Developer tools\t-\tmc web\t' $LOTUS_ROOT/data/commands.tsv)" 1
check_has "the AI has the panel's tools" "$(grep -c '^minecraft_\(status\|command\|announce\|restart\|panel\)	' $LOTUS_ROOT/data/ai-tools.tsv)" 5
kill $FAKEPID 2>/dev/null
[[ -r $S/.lotus/wrapper ]] && kill -TERM -- -$(<$S/.lotus/wrapper) 2>/dev/null
true
