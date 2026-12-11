# /qr: the encoder (the tables of ISO/IEC 18004, the same codes as the Live Server's, codes that a camera read),
# the pictures (PNG with the modules where they belong, JPEG, SVG), the command without a terminal, the settings that are
# checked, the texts in every language, and Windows saying that it is for macOS only
source $LOTUS_ROOT/lib/core.zsh
source $LOTUS_ROOT/lib/ui.zsh
lotus_load
source $LOTUS_ROOT/lib/cmd/qr.zsh
lotus_lang_group qr
plain() { sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g' }

# --- the Python part: each line "name<TAB>what it got" ---
typeset -A py=()
local line
for line in "${(@f)$(env PYTHONDONTWRITEBYTECODE=1 python3 -B - $LOTUS_ROOT $HOME <<'EOF'
import ast, glob, hashlib, os, random, struct, sys, xml.etree.ElementTree as ET, zlib
root, home = sys.argv[1], sys.argv[2]
sys.dont_write_bytecode = True
sys.path[:0] = [os.path.join(root, "lib/qr"), os.path.join(root, "lib/live")]
import qrcode, draw, jpeg, qr, qrart

def out(name, value):
    print(f"{name}\t{value}")

# Python 3.9 is what a Mac may have: no newer syntax
bad = []
for f in sorted(glob.glob(os.path.join(root, "lib/qr/*.py"))):
    try:
        ast.parse(open(f, encoding="utf-8").read(), feature_version=(3, 9))
    except SyntaxError:
        bad.append(os.path.basename(f))
out("syntax", " ".join(bad) or "ok")

# the tables: capacities and where the alignment patterns go
out("capacity", " ".join(str(qrcode.capacity(l)) for l in "LMQH"))
out("capacity_modes", f"{qrcode.capacity('L', 'numeric')} {qrcode.capacity('L', 'alphanumeric')}")
out("align", f"{qrcode.alignment_positions(2)} {qrcode.alignment_positions(7)} {qrcode.alignment_positions(32)}")
out("modes", " ".join(qrcode.mode_of(t) for t in ("0123", "HELLO WORLD", "hello", "Grüße")))

# the same codes as lib/live/qrart.py (the Live Server's, versions 1–10) – a second encoder written on its own
random.seed(7)
same = differ = 0
for _ in range(120):
    text = "http://" + "".join(random.choice("abcdefghijklmnopqrstuvwxyz0123456789/:.-_?=&") for _ in range(random.randint(1, 140)))
    for level in "LM":
        try:
            a = qrart.encode(text, level)
        except ValueError:
            continue
        if a == qrcode.encode(text, level, boost=False).modules:
            same += 1
        else:
            differ += 1
out("qrart", f"{differ} of {same + differ}")

# codes that OpenCV read when they were made (every mode, up to version 40): they stay as they were
def digest(c):
    return hashlib.sha256("".join("".join("1" if v else "0" for v in r) for r in c.modules).encode()).hexdigest()[:16]
cases = [("https://fanxy13.github.io/homebrew-lotus/", "M"), ("01234567890123456789" * 20, "Q"),
         ("HELLO WORLD 123 $%*+-./:", "H"), ("Grüße aus Zürich – 日本 🌸" * 30, "L"), ("x" * 1273, "H"), ("9" * 7089, "L")]
out("known", " ".join(f"{c.version}{c.level}:{digest(c)}" for c in (qrcode.encode(t, l) for t, l in cases)))
try:
    qrcode.encode("x" * 1274, "H")
    out("toolong", "no")
except qrcode.TooLong:
    out("toolong", "yes")
out("boost", qrcode.encode("hello", "L").level + qrcode.encode("hello", "L", boost=False).level)
# version information (7 and up): the block at the bottom left is the one at the top right, turned
c = qrcode.encode("x" * 300, "M")
n = len(c.modules)
bl = [[c.modules[n - 11 + j][i] for j in range(3)] for i in range(6)]
tr = [[c.modules[i][n - 11 + j] for j in range(3)] for i in range(6)]
out("versioninfo", f"{c.version} {'same' if bl == tr else 'differ'}")

# Wi-Fi: \ ; , : " are escaped
out("wifi1", qrcode.wifi("Home; Net", "s3cr:t"))
out("wifi2", qrcode.wifi("Café", "", "nopass", True))
out("wifi3", qrcode.wifi('a"b\\c,d', "p,w", "WEP"))

# file names
out("slug", " | ".join(qr.slug(t) for t in ("https://www.example.com/a?b=1&c=2/", "WIFI:T:WPA;S:Home\\; Net;P:x;;", "a/b:c*d")))
out("slug_long", qr.slug("y" * 80))
d = os.path.join(home, "names")
os.makedirs(d)
p = os.path.join(d, "QR a.png")
names = []
for _ in range(3):
    q = qr.free_name(p)
    names.append(os.path.basename(q))
    open(q, "w").close()
out("free", " | ".join(names))

# colors
out("colors", " ".join(str(draw.parse_color(t)) for t in ("navy", "#abc", "transparent", "10;20;30")).replace(" ", ""))
try:
    draw.parse_color("bogus")
    out("badcolor", "accepted")
except ValueError:
    out("badcolor", "refused")
out("contrast", " ".join(draw.contrast(draw.parse_color(a), draw.parse_color(b))[0]
                         for a, b in (("black", "white"), ("#ffff00", "white"), ("white", "black"))))

# the PNG: read back, each module is where the code has it (square, two colors, a margin of 4)
code = qrcode.encode("https://example.com/?q=lotus", "Q")
look = draw.Look(draw.parse_color("navy"), draw.parse_color("cream"), "square", 4)
data = draw.png(code, look, 400)
ok = data[:8] == b"\x89PNG\r\n\x1a\n"
w, h = struct.unpack(">II", data[16:24])
pos, idat, plte = 8, b"", b""
while pos < len(data):
    ln = struct.unpack(">I", data[pos:pos + 4])[0]
    kind, body = data[pos + 4:pos + 8], data[pos + 8:pos + 8 + ln]
    ok = ok and zlib.crc32(kind + body) & 0xFFFFFFFF == struct.unpack(">I", data[pos + 8 + ln:pos + 12 + ln])[0]
    if kind == b"IDAT":
        idat += body
    if kind == b"PLTE":
        plte = body
    pos += 12 + ln
raw = zlib.decompress(idat)
rows = [raw[y * (w + 1) + 1:(y + 1) * (w + 1)] for y in range(h)]
total = len(code.modules) + 8
s = w // total
lead = (w - s * len(code.modules)) // 2
wrong = 0
for y, row in enumerate(code.modules):
    for x, dark in enumerate(row):
        v = rows[lead + y * s + s // 2][lead + x * s + s // 2]
        wrong += (plte[v * 3:v * 3 + 3] == bytes((20, 33, 61))) != dark
corner = plte[rows[0][0] * 3:rows[0][0] * 3 + 3]
out("png", f"{'ok' if ok else 'broken'} {w}x{h} wrong={wrong} corner={corner.hex()}")
out("png_transparent", "tRNS" if b"tRNS" in draw.png(code, draw.Look(draw.parse_color("black"), draw.parse_color("transparent"), "dots", 2), 200) else "none")

# the JPEG: its markers and its size
j = draw.jpeg_bytes(code, draw.Look(draw.parse_color("black"), draw.parse_color("white"), "rounded", 4), 300)
sof = j.find(b"\xff\xc0")
jh, jw = struct.unpack(">HH", j[sof + 5:sof + 9])
tables = "dqt" if b"\xff\xdb" in j else "no-dqt"
out("jpeg", f"{j[:2].hex()} {j[-2:].hex()} {jw}x{jh} {tables}")

# the SVG: well-formed, one path, its size
for style in ("square", "rounded", "dots"):
    svg = draw.svg(code, draw.Look(draw.parse_color("black"), draw.parse_color("transparent"), style, 4), 512)
    tree = ET.fromstring(svg)
    out(f"svg_{style}", f"{tree.get('width')}x{tree.get('height')} {len(tree.findall('{http://www.w3.org/2000/svg}path'))}")

# the terminal: as wide as it says, ▀ half blocks or two columns a module
small = draw.terminal(code, look, truecolor=True, large=False, indent="", color=False)
large = draw.terminal(code, look, truecolor=True, large=True, indent="", color=False)
n = len(code.modules) + 8
out("term", " ".join([
    "width" if len(small[0]) == draw.terminal_width(code, look, False) and len(large[0]) == draw.terminal_width(code, look, True) else "wrong-width",
    "small" if len(small[0]) == n and len(small) == (n + 1) // 2 else f"small={len(small[0])}x{len(small)}",
    "large" if len(large[0]) == 2 * n and len(large) == n else f"large={len(large[0])}x{len(large)}"]))
EOF
)}"; do py[${line%%$'\t'*}]=${line#*$'\t'}; done

check_eq "python: every file is Python 3.9" "$py[syntax]" ok
check_eq "capacity in bytes at L M Q H (version 40)" "$py[capacity]" "2953 2331 1663 1273"
check_eq "capacity in digits and in letters" "$py[capacity_modes]" "7089 4296"
check_eq "alignment patterns of versions 2, 7 and 32" "$py[align]" "[6, 18] [6, 22, 38] [6, 34, 60, 86, 112, 138]"
check_eq "numeric, alphanumeric, bytes" "$py[modes]" "numeric alphanumeric byte byte"
check_eq "the same codes as the Live Server's encoder" "${py[qrart]%% *}" 0
check "… and enough of them compared" eval '(( ${${py[qrart]##* }:-0} > 150 ))'
check_eq "codes a camera read stay the same" "$py[known]" \
  "3M:67aa45ab133b3cc1 11Q:6f4cba79b97da4f3 3H:2686ec8530f529c0 23L:4ddb81b2dfe96bf1 40H:6efb86a17cc0bb6f 40L:dc4e40c915e7f6eb"
check_eq "one byte too many is refused" "$py[toolong]" yes
check_eq "more error correction when it costs no size" "$py[boost]" HL
check_eq "version information twice, the same" "$py[versioninfo]" "13 same"
check_eq "Wi-Fi: ; and : escaped" "$py[wifi1]" 'WIFI:T:WPA;S:Home\; Net;P:s3cr\:t;;'
check_eq "Wi-Fi: open and hidden" "$py[wifi2]" 'WIFI:T:nopass;S:Café;H:true;;'
check_eq "Wi-Fi: \" \\ and , escaped" "$py[wifi3]" 'WIFI:T:WEP;S:a\"b\\c\,d;P:p\,w;;'
check_eq "file names from the text" "$py[slug]" "QR example.com-a-b=1&c=2 | QR Wi-Fi Home; Net | QR a-b-c-d"
check_eq "a long text is cut" "$py[slug_long]" "QR ${(l:48::y:)}…"
check_eq "a file is never written over" "$py[free]" "QR a.png | QR a (2).png | QR a (3).png"
check_eq "colors: names, #rgb, transparent, r;g;b" "$py[colors]" "(20,33,61,255)(170,187,204,255)(255,255,255,0)(10,20,30,255)"
check_eq "a color that is none is refused" "$py[badcolor]" refused
check_eq "contrast: fine, too low, light on dark" "$py[contrast]" "ok low inverted"
check_eq "PNG: valid, its size, every module where it belongs, the ground cream" "$py[png]" "ok 400x400 wrong=0 corner=fffbeb"
check_eq "PNG: a transparent ground" "$py[png_transparent]" tRNS
check_eq "JPEG: start, end, size, tables" "$py[jpeg]" "ffd8 ffd9 300x300 dqt"
check_eq "SVG square" "$py[svg_square]" "512x512 1"
check_eq "SVG rounded" "$py[svg_rounded]" "512x512 1"
check_eq "SVG dots" "$py[svg_dots]" "512x512 1"
check_eq "terminal: as wide as it says; half blocks, or two columns a module" "$py[term]" "width small large"

# --- what the command says and does, without a terminal ---
typeset -gi rc
run() { out=$("$@" < /dev/null 2>&1); rc=$?; out=$(print -r -- "$out" | plain) }
QR=$LOTUS_ROOT/lib/qr/qr.py
out=$(python3 -B $QR --plain -- hello)
check_has "the code as text: dark modules are spaces, light ones blocks" "$out" "█"
check "… no colors when they are not wanted" eval '[[ $out != *$'\''\e'\''* ]]'
python3 -B $QR --plain >/dev/null 2>&1; check_eq "no text: status 2" $? 2
python3 -B $QR --level H --meta $HOME/m -- ${(l:1300::x:)} >/dev/null 2>&1; check_eq "too long: status 3" $? 3
check_has "… and how much would fit" "$(<$HOME/m)" "max=1273"
python3 -B $QR --columns 20 --lines 50 --meta $HOME/m -- "https://example.com/something/long" >/dev/null 2>&1
check_eq "too wide for the window: status 4" $? 4
check_has "… and how wide it would be" "$(<$HOME/m)" "width="
python3 -B $QR --fg nothing -- x >/dev/null 2>&1; check_eq "a color that is none: status 2" $? 2
mkdir -p $HOME/ro && chmod 500 $HOME/ro
if [[ ! -w $HOME/ro ]]; then
  python3 -B $QR --out $HOME/ro/x.png -- x >/dev/null 2>&1; check_eq "a folder it cannot write to: status 5" $? 5
fi
chmod 700 $HOME/ro
check "nothing written into Lotus (no bytecode)" eval '[[ -z $(print -l $LOTUS_ROOT/lib/qr/__pycache__(N)) ]]'

out=$(lotus_cmd_qr qr hello < /dev/null | plain)
check_has "/qr hello without a terminal: the code" "$out" "█"
check_has "… what it says" "$out" "hello"
check_has "… how big it is" "$out" "21 × 21"

run lotus_cmd_qr qr "https://example.com/a?b=1" --png --no-open
local dir="$HOME/Pictures/Lotus/QR codes"
check "--png: saved in the QR folder, named after the text" test -s "$dir/QR example.com-a-b=1.png"
check_has "… and it says where" "$out" "QR example.com-a-b=1.png"
lotus_cmd_qr qr "https://example.com/a?b=1" --png < /dev/null >/dev/null 2>&1
check "the same again: a second file, the first stays" test -s "$dir/QR example.com-a-b=1 (2).png"
lotus_cmd_qr qr hi --fg navy --bg transparent --dots -o $HOME/out/hi.svg < /dev/null >/dev/null 2>&1
check_has "-o file.svg: that file, an SVG" "$(<$HOME/out/hi.svg)" "<svg"
lotus_cmd_qr qr hi -o $HOME/out < /dev/null >/dev/null 2>&1
check "-o folder: into that folder, the format of the settings (jpg)" test -s "$HOME/out/QR hi.jpg"
check_eq "a JPEG it is" "$(head -c 3 "$HOME/out/QR hi.jpg" | od -An -tx1 | tr -d ' \n')" ffd8ff

run lotus_cmd_qr qr hello --frobnicate; check_eq "an unknown option: status 2" $rc 2
check_has "… and it says which" "$out" "--frobnicate"
run lotus_cmd_qr qr hello -o; check_eq "-o without a value: status 2" $rc 2
check "… no shell error" eval '[[ $out != *shift* ]]'
run lotus_cmd_qr qr hello --fg pink; check_eq "a color that is none: status 2" $rc 2
check_has "… and which colors there are" "$out" "navy"
run lotus_cmd_qr qr hello --bg cream --fg white
check_has "white on cream: a warning about the contrast" "$out" "too alike"
run lotus_cmd_qr qr ${(l:3000::x:)} --level H; check_eq "too long: status 3" $rc 3
check_has "… how many would fit" "$out" "1273"
run lotus_cmd_qr qr; check_eq "no text and no terminal: status 2" $rc 2
run lotus_cmd_qr qr wifi "Home Net" "pa;ss" --png --no-open
check "a Wi-Fi code, named after the network" test -s "$dir/QR Wi-Fi Home Net.png"
out=$(lotus_cmd_qr qr help < /dev/null | plain)
check_has "/qr help: the options" "$out" "--fg"
check "nothing left in the cache" eval '[[ -z $(print -l $LOTUS_CACHE/qr/(meta|err).*(N)) ]]'

# --- the settings: what is not possible falls back to the default ---
LOTUS_QR_FG=transparent LOTUS_QR_BG=nothing LOTUS_QR_STYLE=wavy LOTUS_QR_LEVEL=Z LOTUS_QR_MARGIN=40 LOTUS_QR_SIZE=99999
LOTUS_QR_FORMAT=gif LOTUS_QR_TERM=huge LOTUS_QR_AFTER=dance LOTUS_QR_OUTPUT=' '
qr_settings
check_eq "settings that are not possible: the defaults" "$QR_S[fg] $QR_S[bg] $QR_S[style] $QR_S[level] $QR_S[margin] $QR_S[size] $QR_S[format] $QR_S[term] $QR_S[after] $QR_S[output]" \
  "black white square M 4 1024 jpg auto open ~/Pictures/Lotus/QR codes"
LOTUS_QR_FG='#ABC' LOTUS_QR_BG=transparent LOTUS_QR_STYLE=dots LOTUS_QR_LEVEL=H LOTUS_QR_MARGIN=0 LOTUS_QR_SIZE=2048
qr_settings
check_eq "settings that are: kept" "$QR_S[fg] $QR_S[bg] $QR_S[style] $QR_S[level] $QR_S[margin] $QR_S[size]" "#ABC transparent dots H 0 2048"
qr_color '#ABC'; check_eq "#abc is #aabbcc" "$REPLY" "#aabbcc"
qr_color theme; check "the theme color is r;g;b" eval '[[ $REPLY == <0-255>\;<0-255>\;<0-255> ]]'
check "a color that is none is refused" eval '! qr_color "#12345"'
lotus_defaults
check_eq "the defaults" "$LOTUS_QR_FG $LOTUS_QR_BG $LOTUS_QR_STYLE $LOTUS_QR_LEVEL $LOTUS_QR_FORMAT $LOTUS_QR_SIZE" "black white square M jpg 1024"
check "the QR settings are saved" eval '(( ${LOTUS_KEYS[(Ie)LOTUS_QR_FG]} && ${LOTUS_KEYS[(Ie)LOTUS_QR_OUTPUT]} && ${LOTUS_KEYS[(Ie)LOTUS_QR_TERM]} ))'
local -a fgs=(${(f)"$(awk -F'\t' '$3 == "fg" { print $1 }' $LOTUS_ROOT/data/qr-colors.tsv)"})
# (in zsh: mawk, Debian's awk, knows no {6})
local -a qcols=(${(f)"$(grep -v '^#' $LOTUS_ROOT/data/qr-colors.tsv | cut -f2)"})
check "every color of data/qr-colors.tsv is a #rrggbb" eval '(( ${#qcols} > 10 )) && [[ -z ${(M)qcols:#^(\#[0-9a-f](#c6))} ]]'
check "the default color is one of them" eval '(( ${fgs[(Ie)black]} ))'

# --- the texts: every key in every language, the colors named ---
LOTUS_L=(); source $LOTUS_ROOT/lib/lang/qr.en.zsh; local -a want=(${(k)LOTUS_L})
local qid lang
local -a unnamed=()
for qid in $(awk -F'\t' '!/^#/ { print $1 }' $LOTUS_ROOT/data/qr-colors.tsv); do
  (( ${want[(Ie)qr_c_$qid]} )) || unnamed+=($qid)
done
check_eq "every color has a name" "$unnamed" ""
for lang in de fr es; do
  LOTUS_L=(); source $LOTUS_ROOT/lib/lang/qr.$lang.zsh
  local -a have=(${(k)LOTUS_L}) missing=() extra=()
  missing=(${want:|have}) extra=(${have:|want})
  check_eq "$lang: every QR text" "${(oj: :)missing}" ""
  check_eq "$lang: no QR text that English does not have" "${(oj: :)extra}" ""
done
lotus_lang; lotus_lang_group qr

# --- the table of commands, and Windows ---
check "/qr is in the table of commands (category QR codes)" eval 'grep -q "^QR codes	/qr	qr	" $LOTUS_ROOT/data/commands.tsv'
check "qr belongs to the core feature" eval 'grep -q "^core	.* qr " $LOTUS_ROOT/data/features.tsv'
check "Windows knows the command" eval 'grep -q "'\''qr qr'\''" $LOTUS_ROOT/win/Public/lotus.ps1'
check "… and says it is for macOS only" eval 'grep -q "qr  *= @('\''QR codes (/qr) are for macOS only" $LOTUS_ROOT/win/Public/lotus.ps1'
check "… without a module of its own" test ! -e $LOTUS_ROOT/win/Public/qr.ps1
check "the clipboard takes a picture on both systems" eval '(( ${LOTUS_OS_CONTRACT[(Ie)lotus_os_clip_put_image]} ))'
