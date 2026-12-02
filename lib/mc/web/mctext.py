"""Minecraft text for the Lotus web panel: one small markup for colors, gradients and styles, turned into what
Minecraft reads – the legacy § codes (with §x hex colors, which Paper and Spigot understand), the JSON text of
/tellraw and /title, or plain text. The same rules are in static/js/text.js for the live previews.

    &a &c …            the 16 Minecraft colors        &l &o &n &m &k   bold, italic, underlined, struck, obfuscated
    &#ff8ab4           any color                      &r               back to normal
    <#ff8ab4>…</#ff8ab4>  <color:#ff8ab4>…</color>  <red>…</red>     a color for a part
    <gradient:#ff8ab4:#ffd27a>…</gradient>             a gradient over a part (two or more colors)
    <rainbow>…</rainbow>                               all colors
    <b> <i> <u> <s> <obf> … </b> …                     the styles for a part
    \\< \\& \\\\                                       the characters themselves

§ works wherever & does. A color code ends the styles before it, as in Minecraft (&l&a is green, not bold).
"""
import json
import math
import re

LEGACY = "0123456789abcdef"
COLORS = {
    "0": "#000000", "1": "#0000aa", "2": "#00aa00", "3": "#00aaaa", "4": "#aa0000", "5": "#aa00aa",
    "6": "#ffaa00", "7": "#aaaaaa", "8": "#555555", "9": "#5555ff", "a": "#55ff55", "b": "#55ffff",
    "c": "#ff5555", "d": "#ff55ff", "e": "#ffff55", "f": "#ffffff",
}
NAMES = {
    "black": "0", "dark_blue": "1", "dark_green": "2", "dark_aqua": "3", "dark_red": "4", "dark_purple": "5",
    "gold": "6", "gray": "7", "grey": "7", "dark_gray": "8", "dark_grey": "8", "blue": "9", "green": "a",
    "aqua": "b", "red": "c", "light_purple": "d", "pink": "d", "yellow": "e", "white": "f",
}
BY_HEX = {v: k for k, v in COLORS.items()}
STYLES = {"l": "b", "o": "i", "n": "u", "m": "s", "k": "k"}
STYLE_TAGS = {
    "b": "b", "bold": "b", "i": "i", "italic": "i", "em": "i", "u": "u", "underlined": "u", "underline": "u",
    "s": "s", "st": "s", "strikethrough": "s", "strike": "s", "obf": "k", "obfuscated": "k", "magic": "k",
}
STYLE_CODE = {"b": "l", "i": "o", "u": "n", "s": "m", "k": "k"}
STYLE_JSON = {"b": "bold", "i": "italic", "u": "underlined", "s": "strikethrough", "k": "obfuscated"}
HEX6 = re.compile(r"[0-9a-fA-F]{6}")
TAG = re.compile(r"<(/?)([a-zA-Z_#][a-zA-Z0-9_#:]*)>")
MAX = 2000


class Ch:
    __slots__ = ("c", "color", "st", "grad")

    def __init__(self, c, color, st, grad):
        self.c, self.color, self.st, self.grad = c, color, st, grad


def _hex(s):
    s = s.strip().lower()
    if s.startswith("#") and HEX6.fullmatch(s[1:]):
        return s
    if s in NAMES:
        return COLORS[NAMES[s]]
    return None


def parse(text):
    """The markup → a list of characters, each with its color (#rrggbb or None) and styles (a frozenset)."""
    text = str(text or "")[:MAX]
    out = []
    color = None
    st = set()
    stack = []          # open tags: (kind, saved value)
    grads = []          # (id, stops or "rainbow")
    grad = None         # the innermost open gradient
    grad_free = False   # no color was set since that gradient opened
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "\\" and i + 1 < n:
            out.append(Ch(text[i + 1], color, frozenset(st), grad if grad_free else None))
            i += 2
            continue
        if c in "&§" and i + 1 < n:
            k = text[i + 1].lower()
            if k == "#" and HEX6.fullmatch(text[i + 2:i + 8] or ""):
                color, st, grad_free = "#" + text[i + 2:i + 8].lower(), set(), False
                i += 8
                continue
            if k == "x" and c == "§" and re.fullmatch(r"(§[0-9a-fA-F]){6}", text[i + 2:i + 14] or ""):
                color, st, grad_free = "#" + text[i + 3:i + 14:2].lower(), set(), False
                i += 14
                continue
            if k in COLORS:
                color, st, grad_free = COLORS[k], set(), False
                i += 2
                continue
            if k in STYLES:
                st.add(STYLES[k])
                i += 2
                continue
            if k == "r":
                color, st, grad_free = None, set(), False
                i += 2
                continue
            if c == "&" and k == "&":
                out.append(Ch("&", color, frozenset(st), grad if grad_free else None))
                i += 2
                continue
        if c == "<":
            m = TAG.match(text, i)
            if m:
                close, name = m.group(1) == "/", m.group(2).lower()
                done = _tag(close, name, stack, st, color)
                if done is not None:
                    kind, val = done
                    if kind == "color":
                        color, grad_free = val, False
                    elif kind == "uncolor":
                        color = val
                    elif kind == "grad":
                        gid = len(grads)
                        grads.append((gid, val))
                        stack.append(("grad", (grad, grad_free, color)))
                        grad, grad_free = gid, True
                    elif kind == "ungrad":
                        grad, grad_free, color = val
                    elif kind == "reset":
                        color, st, grad, grad_free = None, set(), None, False
                        stack.clear()
                    i = m.end()
                    continue
        out.append(Ch(c, color, frozenset(st), grad if grad_free else None))
        i += 1
    for gid, stops in grads:
        _paint(out, gid, stops)
    return out


def _tag(close, name, stack, st, color):
    """One tag: changes the styles in place, returns (kind, value) for the parser, or None for a tag it does not know."""
    if name in STYLE_TAGS:
        s = STYLE_TAGS[name]
        if close:
            for j in range(len(stack) - 1, -1, -1):
                if stack[j][0] == "style" and stack[j][1][0] == s:
                    had = stack.pop(j)[1][1]
                    if not had:
                        st.discard(s)
                    return ("style", None)
            st.discard(s)
            return ("style", None)
        stack.append(("style", (s, s in st)))
        st.add(s)
        return ("style", None)
    if name in ("reset", "r"):
        return ("reset", None)
    if name.startswith("gradient") or name == "rainbow":
        if close:
            for j in range(len(stack) - 1, -1, -1):
                if stack[j][0] == "grad":
                    saved = stack.pop(j)[1]
                    del stack[j:]
                    return ("ungrad", saved)
            return ("style", None)
        if name == "rainbow":
            return ("grad", "rainbow")
        stops = [h for h in (_hex(p) for p in name.split(":")[1:]) if h]
        if len(stops) < 2:
            return None
        return ("grad", stops)
    # a color: <#hex>, <color:#hex>, <c:red>, <red>
    col = None
    if name.startswith("#"):
        col = _hex(name)
    elif name.startswith(("color:", "colour:", "c:")):
        col = _hex(name.split(":", 1)[1])
    elif name in ("color", "colour", "c") and close:
        col = "close"
    elif name in NAMES:
        col = COLORS[NAMES[name]]
    if col is None:
        return None
    if close:
        for j in range(len(stack) - 1, -1, -1):
            if stack[j][0] == "color":
                saved = stack.pop(j)[1]
                return ("uncolor", saved)
        return ("style", None)
    # the color it had before comes back at the closing tag
    stack.append(("color", color))
    return ("color", col)


# ── Colors ───────────────────────────────────────────────────

def _to_lin(c):
    c /= 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _from_lin(c):
    c = c * 12.92 if c <= 0.0031308 else 1.055 * (c ** (1 / 2.4)) - 0.055
    return max(0, min(255, int(math.floor(c * 255 + 0.5))))   # half up, as JavaScript's Math.round


def _oklab(h):
    r, g, b = (_to_lin(int(h[i:i + 2], 16)) for i in (1, 3, 5))
    l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ** (1 / 3)
    m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ** (1 / 3)
    s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ** (1 / 3)
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def _hexof(lab):
    L, a, b = lab
    l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3
    r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
    g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
    bb = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    return "#%02x%02x%02x" % (_from_lin(r), _from_lin(g), _from_lin(bb))


def mix(stops, t):
    """A color between the stops (OKLab, like Lotus' logo gradients): t from 0 to 1."""
    if len(stops) == 1:
        return stops[0]
    t = max(0.0, min(1.0, t))
    seg = t * (len(stops) - 1)
    k = min(int(seg), len(stops) - 2)
    f = seg - k
    a, b = _oklab(stops[k]), _oklab(stops[k + 1])
    return _hexof(tuple(a[i] + (b[i] - a[i]) * f for i in range(3)))


def rainbow(t):
    """All colors, as the hue goes round (HSV, full and bright)."""
    h = (t * 330.0) % 360.0
    x = 1 - abs((h / 60.0) % 2 - 1)
    r, g, b = [(1, x, 0), (x, 1, 0), (0, 1, x), (0, x, 1), (x, 0, 1), (1, 0, x)][int(h // 60) % 6]
    return "#%02x%02x%02x" % (int(r * 255), int(g * 255), int(b * 255))


def _paint(chars, gid, stops):
    mine = [ch for ch in chars if ch.grad == gid]
    idx = [ch for ch in mine if not ch.c.isspace()]
    n = len(idx)
    for j, ch in enumerate(idx):
        t = j / (n - 1) if n > 1 else 0.0
        ch.color = rainbow(t) if stops == "rainbow" else mix(stops, t)
    # a space takes the color of the letter before it, so the codes do not change for it
    last = idx[0].color if idx else None
    for ch in mine:
        if ch.c.isspace():
            ch.color = last
        else:
            last = ch.color


def nearest(h):
    """The Minecraft color closest to a hex color (for what cannot show hex colors)."""
    if h in BY_HEX:
        return BY_HEX[h]
    L, a, b = _oklab(h)
    best, code = 9.0, "f"
    for k, v in COLORS.items():
        L2, a2, b2 = _oklab(v)
        d = (L - L2) ** 2 + (a - a2) ** 2 + (b - b2) ** 2
        if d < best:
            best, code = d, k
    return code


# ── What Minecraft reads ─────────────────────────────────────

def _code(color, hexes):
    if color is None:
        return "§r"
    if color in BY_HEX:
        return "§" + BY_HEX[color]
    if hexes:
        return "§x" + "".join("§" + c for c in color[1:])
    return "§" + nearest(color)


PLACEHOLDER = re.compile(r"\{(player|server|online|max|money|world|ping)\}")


def legacy_keep(text, hexes=True):
    """legacy(), with {player} and the like kept whole: a gradient gives each one color, the plugin fills it in"""
    found = []

    def hold(m):
        found.append(m.group(0))
        return chr(0xE000 + len(found) - 1)
    out = legacy(PLACEHOLDER.sub(hold, str(text or "")), hexes)
    for i, ph in enumerate(found):
        out = out.replace(chr(0xE000 + i), ph)
    return out


def legacy(text, hexes=True):
    """The markup as § codes: §x§f§f§8§a§b§4 for hex colors (Paper, Spigot), or the nearest of the 16 colors."""
    chars = parse(text) if isinstance(text, str) else text
    out = []
    code, st = None, frozenset()
    first = True
    for ch in chars:
        c = None if ch.color is None else _code(ch.color, hexes)
        if first or c != code or not st <= ch.st:
            if not first or c is not None:
                out.append(c or "§r")
            out.extend("§" + STYLE_CODE[s] for s in sorted(ch.st))
        elif ch.st != st:
            out.extend("§" + STYLE_CODE[s] for s in sorted(ch.st - st))
        code, st, first = c, ch.st, False
        out.append(ch.c)
    return "".join(out)


def plain(text):
    chars = parse(text) if isinstance(text, str) else text
    return "".join(ch.c for ch in chars)


def runs(text):
    """Characters of the same look together: [(text, color, styles)]."""
    chars = parse(text) if isinstance(text, str) else text
    out = []
    for ch in chars:
        if out and out[-1][1] == ch.color and out[-1][2] == ch.st:
            out[-1][0] += ch.c
        else:
            out.append([ch.c, ch.color, ch.st])
    return [(t, c, s) for t, c, s in out]


def component(text, default=None):
    """The JSON text of /tellraw and /title: {"text":"","extra":[…]}."""
    parts = []
    for t, c, s in runs(text):
        p = {"text": t}
        col = c or default
        if col:
            p["color"] = _jsoncolor(col)
        for k in s:
            p[STYLE_JSON[k]] = True
        parts.append(p)
    if not parts:
        return {"text": ""}
    return {"text": "", "extra": parts}


def _jsoncolor(h):
    if h in BY_HEX:
        for name, code in NAMES.items():
            if code == BY_HEX[h] and name not in ("grey", "dark_grey", "pink"):
                return name
    return h


def tojson(text, default=None):
    return json.dumps(component(text, default), ensure_ascii=False, separators=(",", ":"))


def from_legacy(s):
    """§ codes (as in server.properties) → the markup: § becomes &, §x§r§r… becomes &#rrggbb; a & or < of the text
    itself is written \\& and \\<, so it stays what it was."""
    s = str(s or "").replace("\\", "\\\\").replace("&", "\\&").replace("<", "\\<")
    s = re.sub(r"§x((?:§[0-9a-fA-F]){6})", lambda m: "&#" + m.group(1).replace("§", "").lower(), s)
    return re.sub(r"§([0-9a-fk-orA-FK-OR])", lambda m: "&" + m.group(1).lower(), s)


def same_look(a, b):
    """Do two texts look the same in Minecraft? (Paper writes the § codes of a description back in its own way.)"""
    def norm(t):
        return [(ch.c, ch.color or "#aaaaaa", ch.st) for ch in parse(t)]
    return norm(a) == norm(b)


def width(text):
    """About how many pixels Minecraft's font needs for the text (6 per letter, less for narrow ones, bold +1)."""
    narrow = {"i": 2, "l": 3, "!": 2, ".": 2, ",": 2, ":": 2, ";": 2, "'": 2, "|": 2, "t": 4, "I": 4, " ": 4,
              "f": 5, "k": 5, "<": 5, ">": 5, "(": 5, ")": 5, "[": 4, "]": 4, "*": 5, '"': 4}
    w = 0
    for ch in parse(text) if isinstance(text, str) else text:
        w += narrow.get(ch.c, 6) + (1 if "b" in ch.st else 0)
    return w


if __name__ == "__main__":
    import sys
    for arg in sys.argv[1:]:
        print(legacy(arg).replace("§", "&"))
