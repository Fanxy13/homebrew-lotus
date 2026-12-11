"""A QR code as a picture (PNG, JPEG, SVG) or as lines for the terminal – Python's standard library only.

    look = Look(fg="#14213d", bg="white", style="rounded", margin=4)
    png(code, look, 1024)  ·  jpeg(code, look, 1024)  ·  svg(code, look, 1024)      → bytes
    terminal(code, look, truecolor=True, large=False)                              → lines

Styles: "square" (the classic), "rounded" (dark modules that touch melt together, the free corners are round) and "dots"
(round dots; the three finder patterns and the alignment patterns stay solid, rounded, so that every camera still finds
them). A picture is drawn with whole pixels per module – sharp edges – and centered on exactly the size asked for.
"""

import os
import struct
import zlib

import jpeg
from qrcode import alignment_positions

# ── Colors ────────────────────────────────────────────────────

# the names /settings offers (data/qr-colors.tsv has them with their labels); "transparent" only as a background
NAMED = {}
COLORS_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "data", "qr-colors.tsv")


def load_names(path=COLORS_FILE):
    """data/qr-colors.tsv → NAMED[id] = "#rrggbb" (read the first time a name is looked up)."""
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                if line.startswith("#") or not line.strip():
                    continue
                cols = line.rstrip("\n").split("\t")
                if len(cols) >= 2:
                    NAMED[cols[0]] = cols[1]
    except OSError:
        pass


def parse_color(text):
    """"#14213d", "#fff", "14213d", "20;33;61" (Lotus' themes), a name of data/qr-colors.tsv or "transparent"
    → (r, g, b, a). ValueError for anything else."""
    t = (text or "").strip().lower()
    if not NAMED:
        load_names()
    if t in NAMED:
        t = NAMED[t].lower()
    if t in ("transparent", "none"):
        return (255, 255, 255, 0)
    if ";" in t:
        parts = t.split(";")
        if len(parts) == 3 and all(p.strip().isdigit() and int(p) <= 255 for p in parts):
            return tuple(int(p) for p in parts) + (255,)
        raise ValueError(text)
    t = t.lstrip("#")
    if len(t) == 3:
        t = "".join(c * 2 for c in t)
    if len(t) == 6 and all(c in "0123456789abcdef" for c in t):
        return (int(t[0:2], 16), int(t[2:4], 16), int(t[4:6], 16), 255)
    raise ValueError(text)


def hex_of(color):
    return "#%02x%02x%02x" % color[:3]


def luminance(color):
    """Relative luminance of WCAG 2 (0 black … 1 white)."""
    def lin(c):
        c /= 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = color[:3]
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)


def contrast(fg, bg):
    """What a camera will think of the colors → ("ok" | "low" | "inverted", contrast ratio)."""
    if bg[3] == 0:
        bg = (255, 255, 255, 255)                           # a transparent ground is mostly white paper or a light page
    lf, lb = luminance(fg), luminance(bg)
    ratio = (max(lf, lb) + 0.05) / (min(lf, lb) + 0.05)
    if ratio < 2.5:
        return "low", ratio
    if lf > lb:
        return "inverted", ratio                            # light dots on a dark ground: many cameras read it, not all
    return "ok", ratio


class Look:
    def __init__(self, fg="#000000", bg="#ffffff", style="square", margin=4):
        self.fg = parse_color(fg) if isinstance(fg, str) else fg
        self.bg = parse_color(bg) if isinstance(bg, str) else bg
        if self.fg[3] == 0:
            raise ValueError("the dots cannot be transparent")
        if style not in ("square", "rounded", "dots"):
            raise ValueError("style is square, rounded or dots")
        self.style = style
        self.margin = max(0, min(int(margin), 16))


# ── The shapes ────────────────────────────────────────────────

def _solid(code):
    """The modules of the finder and alignment patterns – drawn solid in every style."""
    n = len(code.modules)
    solid = [[False] * n for _ in range(n)]
    boxes = [(0, 0, 7), (n - 7, 0, 7), (0, n - 7, 7)]
    pos = alignment_positions(code.version)
    last = len(pos) - 1
    for i, cy in enumerate(pos):
        for j, cx in enumerate(pos):
            if not ((i == 0 and j == 0) or (i == 0 and j == last) or (i == last and j == 0)):
                boxes.append((cx - 2, cy - 2, 5))
    for x0, y0, w in boxes:
        for y in range(y0, y0 + w):
            for x in range(x0, x0 + w):
                solid[y][x] = True
    return solid


def _corners(m, x, y):
    """Which corners of a dark module are round in the rounded style: where both neighbors at that corner are light
    → bits 1 top left, 2 top right, 4 bottom right, 8 bottom left."""
    n = len(m)

    def dark(i, j):
        return 0 <= i < n and 0 <= j < n and m[j][i]

    up, down, left, right = dark(x, y - 1), dark(x, y + 1), dark(x - 1, y), dark(x + 1, y)
    return ((not up and not left) * 1 | (not up and not right) * 2 |
            (not down and not right) * 4 | (not down and not left) * 8)


def shape_of(code, look):
    """For every module: None (light), "square", "dot", or ("round", corner bits)."""
    m = code.modules
    n = len(m)
    solid = _solid(code) if look.style == "dots" else None
    out = []
    for y in range(n):
        row = []
        for x in range(n):
            if not m[y][x]:
                row.append(None)
            elif look.style == "square":
                row.append("square")
            elif look.style == "dots" and not solid[y][x]:
                row.append("dot")
            else:
                row.append(("round", _corners(m, x, y)))
        out.append(row)
    return out


# ── Pixels ────────────────────────────────────────────────────

_SAMPLES = 4          # 4 × 4 points per pixel for the edges of round shapes


def _coverage(size, inside):
    """A tile of size × size pixels: how much of each pixel a shape covers, 0–255."""
    k = _SAMPLES
    rows = []
    for py in range(size):
        row = bytearray(size)
        for px in range(size):
            hits = 0
            for sy in range(k):
                y = py + (sy + 0.5) / k
                for sx in range(k):
                    if inside(px + (sx + 0.5) / k, y):
                        hits += 1
            row[px] = (hits * 255 + k * k // 2) // (k * k)
        rows.append(row)
    return rows


class _Tiles:
    """The pixels of each kind of module, made once per size."""

    def __init__(self, s):
        self.s = s
        self.cache = {}
        r = s / 2
        self.corner = _coverage(int(-(-r // 1)), lambda x, y: x >= r or y >= r or (x - r) ** 2 + (y - r) ** 2 <= r * r)

    def get(self, kind):
        tile = self.cache.get(kind)
        if tile is not None:
            return tile
        s = self.s
        if kind is None:
            tile = [bytes(s)] * s
        elif kind == "square":
            tile = [bytes([255]) * s] * s
        elif kind == "dot":
            c, rad = s / 2, s * 0.42
            tile = [bytes(r) for r in _coverage(s, lambda x, y: (x - c) ** 2 + (y - c) ** 2 <= rad * rad)]
        else:
            bits = kind[1]
            rows = [bytearray([255]) * s for _ in range(s)]
            cp = self.corner
            p = len(cp)
            for bit, flip_x, flip_y in ((1, False, False), (2, True, False), (4, True, True), (8, False, True)):
                if not bits & bit:
                    continue
                for i in range(p):
                    src = cp[p - 1 - i] if flip_y else cp[i]
                    src = src[::-1] if flip_x else src
                    y = s - p + i if flip_y else i
                    x0 = s - p if flip_x else 0
                    row = rows[y]
                    for j in range(p):
                        row[x0 + j] = min(row[x0 + j], src[j])
            tile = [bytes(r) for r in rows]
        self.cache[kind] = tile
        return tile


def raster(code, look, size):
    """The picture as rows of coverage (one byte a pixel: 0 the ground, 255 a dot) → (width, height, rows).
    Whole pixels per module, centered on size × size (a code that needs more pixels than that gets one per module)."""
    shapes = shape_of(code, look)
    n = len(shapes)
    total = n + 2 * look.margin
    s = max(1, size // total)
    side = max(size, s * total)
    lead = (side - s * n) // 2
    tiles = _Tiles(s)
    blank = bytes(side)
    rows = [blank] * lead
    left, right = bytes(lead), bytes(side - lead - s * n)
    for shape_row in shapes:
        parts = [tiles.get(k) for k in shape_row]
        for t in range(s):
            rows.append(left + b"".join(p[t] for p in parts) + right)
    rows += [blank] * (side - len(rows))
    return side, side, rows


def _palette(look, flatten=False):
    """Coverage 0–255 → the color of the pixel: [(r, g, b, a)]. flatten: on white, without transparency (JPEG)."""
    fg, bg = look.fg, look.bg
    if flatten and bg[3] < 255:
        bg = (255, 255, 255, 255)
    out = []
    for c in range(256):
        t = c / 255
        a = fg[3] * t + bg[3] * (1 - t)
        if a == 0:
            out.append((bg[0], bg[1], bg[2], 0))
            continue
        rgb = tuple(int(round((fg[i] * fg[3] * t + bg[i] * bg[3] * (1 - t)) / a)) for i in range(3))
        out.append(rgb + (int(round(a)),))
    return out


def _chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def png(code, look, size):
    """A PNG with a palette (one byte a pixel; transparency through tRNS)."""
    w, h, rows = raster(code, look, size)
    pal = _palette(look)
    out = b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 3, 0, 0, 0))
    out += _chunk(b"PLTE", b"".join(bytes(p[:3]) for p in pal))
    if any(p[3] < 255 for p in pal):
        out += _chunk(b"tRNS", bytes(p[3] for p in pal))
    out += _chunk(b"pHYs", struct.pack(">IIB", 2835, 2835, 1))              # 72 dpi
    out += _chunk(b"IDAT", zlib.compress(b"".join(b"\x00" + r for r in rows), 9))
    return out + _chunk(b"IEND", b"")


def jpeg_bytes(code, look, size, quality=95):
    """A JPEG (no transparency: a transparent ground becomes white)."""
    w, h, rows = raster(code, look, size)
    pal = _palette(look, flatten=True)
    ys, cbs, crs = bytearray(256), bytearray(256), bytearray(256)
    for i, (r, g, b, _) in enumerate(pal):
        ys[i] = max(0, min(255, int(round(0.299 * r + 0.587 * g + 0.114 * b))))
        cbs[i] = max(0, min(255, int(round(128 - 0.168736 * r - 0.331264 * g + 0.5 * b))))
        crs[i] = max(0, min(255, int(round(128 + 0.5 * r - 0.418688 * g - 0.081312 * b))))
    planes = [[r.translate(t) for r in rows] for t in (bytes(ys), bytes(cbs), bytes(crs))]
    return jpeg.encode(w, h, planes, quality)


def _round_path(x, y, bits, r):
    """A module with some corners round, as an SVG path (one module is 1 × 1)."""
    def corner(bit):
        return r if bits & bit else 0
    tl, tr, br, bl = corner(1), corner(2), corner(4), corner(8)
    d = f"M{x + tl:g} {y:g}H{x + 1 - tr:g}"
    if tr:
        d += f"A{r:g} {r:g} 0 0 1 {x + 1:g} {y + tr:g}"
    d += f"V{y + 1 - br:g}"
    if br:
        d += f"A{r:g} {r:g} 0 0 1 {x + 1 - br:g} {y + 1:g}"
    d += f"H{x + bl:g}"
    if bl:
        d += f"A{r:g} {r:g} 0 0 1 {x:g} {y + 1 - bl:g}"
    d += f"V{y + tl:g}"
    if tl:
        d += f"A{r:g} {r:g} 0 0 1 {x + tl:g} {y:g}"
    return d + "Z"


def svg(code, look, size):
    """An SVG: drawn in modules, size × size on the page; it can be made any size without losing its edges."""
    shapes = shape_of(code, look)
    n, mg = len(shapes), look.margin
    total = n + 2 * mg
    parts = []
    for y, row in enumerate(shapes):
        x = 0
        while x < n:
            kind = row[x]
            if kind == "square":
                end = x
                while end < n and row[end] == "square":
                    end += 1
                parts.append(f"M{x + mg} {y + mg}h{end - x}v1h-{end - x}Z")
                x = end
                continue
            if kind == "dot":
                r, cx, cy = 0.42, x + mg + 0.5, y + mg + 0.5
                parts.append(f"M{cx - r:g} {cy:g}a{r} {r} 0 1 0 {2 * r:g} 0a{r} {r} 0 1 0 {-2 * r:g} 0Z")
            elif kind is not None:
                parts.append(_round_path(x + mg, y + mg, kind[1], 0.5))
            x += 1
    fg, bg = look.fg, look.bg
    ground = "" if bg[3] == 0 else f'<rect width="{total}" height="{total}" fill="{hex_of(bg)}"/>'
    crisp = ' shape-rendering="crispEdges"' if look.style == "square" else ""
    return (f'<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {total} {total}"{crisp}>'
            f'{ground}<path fill="{hex_of(fg)}" d="{"".join(parts)}"/></svg>\n').encode("utf-8")


# ── The terminal ──────────────────────────────────────────────

def sgr(color, background, truecolor):
    """An SGR code for a color: 24 bits, or the nearest of the 256 colors (as lotus_sgr in lib/core.zsh)."""
    r, g, b = color[:3]
    base = 48 if background else 38
    if truecolor:
        return f"{base};2;{r};{g};{b}"
    hi, lo = max(r, g, b), min(r, g, b)
    if hi - lo < 12:
        idx = 16 if r < 8 else 231 if r > 238 else 232 + (r - 8) // 10
    else:
        idx = 16 + 36 * ((r * 5 + 127) // 255) + 6 * ((g * 5 + 127) // 255) + (b * 5 + 127) // 255
    return f"{base};5;{idx}"


def terminal_width(code, look, large):
    n = len(code.modules) + 2 * look.margin
    return n * 2 if large else n


def terminal(code, look, truecolor=True, large=False, indent="  ", color=True):
    """Lines for the terminal. Small: ▀ with the upper module as its color and the lower one as its background – two
    rows of modules to a row of text, which makes them square. Large: two spaces in the module's color, one row each.
    A transparent ground is white here (the terminal's own ground is often dark). color=False: no escape codes – █ for
    the light modules, so the dark ones are the terminal's dark ground (for a terminal without colors)."""
    m = code.modules
    n, mg = len(m), look.margin
    total = n + 2 * mg
    bg = look.bg if look.bg[3] else (255, 255, 255, 255)

    def dark(x, y):
        x -= mg
        y -= mg
        return 0 <= x < n and 0 <= y < n and m[y][x]

    lines = []
    if not color:
        if large:
            for y in range(total):
                lines.append(indent + "".join("  " if dark(x, y) else "██" for x in range(total)))
        else:
            glyph = {(False, False): "█", (False, True): "▀", (True, False): "▄", (True, True): " "}
            for y in range(0, total, 2):
                lines.append(indent + "".join(glyph[(dark(x, y), y + 1 >= total or dark(x, y + 1))] for x in range(total)))
        return lines
    fgc, bgc = look.fg, bg
    if large:
        for y in range(total):
            line, last = [], None
            for x in range(total):
                c = fgc if dark(x, y) else bgc
                if c != last:
                    line.append(f"\033[{sgr(c, True, truecolor)}m")
                    last = c
                line.append("  ")
            lines.append(indent + "".join(line) + "\033[0m")
        return lines
    for y in range(0, total, 2):
        line, last = [], None
        for x in range(total):
            top = fgc if dark(x, y) else bgc
            if y + 1 < total:
                low = fgc if dark(x, y + 1) else bgc
                style = f"\033[{sgr(top, False, truecolor)};{sgr(low, True, truecolor)}m"
            else:
                style = f"\033[0;{sgr(top, False, truecolor)}m"      # the last half row: the terminal's own ground below
            if style != last:
                line.append(style)
                last = style
            line.append("▀")
        lines.append(indent + "".join(line) + "\033[0m")
    return lines
