"""Litematica schematics (.litematic): read, write, and a small picture of one.

A .litematic is gzip-compressed NBT: Metadata (name, author, size) and Regions, each with a position, a size (that
may be negative: it counts back from the position), a palette of block states and the blocks as indices into the
palette, packed into longs – an index may span two longs. The index of a block is y·sizeX·sizeZ + z·sizeX + x.
The Lotus plugin reads the same format (lib/mc/bridge/Litematic.java) to build the spawn island.
"""
import gzip
import io
import struct
import time
import zlib

AIR = ("minecraft:air", "minecraft:cave_air", "minecraft:void_air")
MAX_VOLUME = 4000000         # blocks of one region
MAX_BLOCKS = 2000000         # blocks that are not air, in all regions


class Bad(Exception):
    pass


# ── NBT ──────────────────────────────────────────────────────

class _R:
    def __init__(self, data):
        self.d = data
        self.i = 0

    def take(self, n):
        if self.i + n > len(self.d):
            raise Bad("the file ends too early")
        b = self.d[self.i:self.i + n]
        self.i += n
        return b

    def u(self, fmt):
        n = struct.calcsize(fmt)
        return struct.unpack(fmt, self.take(n))[0]

    def length(self):
        n = self.u(">i")
        if n < 0 or n > 64000000:
            raise Bad("a bad length in the file")
        return n

    def text(self):
        n = self.u(">H")
        return self.take(n).decode("utf-8", "replace")

    def tag(self, t, depth=0):
        if depth > 64:
            raise Bad("too deep")
        if t == 1:
            return self.u(">b")
        if t == 2:
            return self.u(">h")
        if t == 3:
            return self.u(">i")
        if t == 4:
            return self.u(">q")
        if t == 5:
            return self.u(">f")
        if t == 6:
            return self.u(">d")
        if t == 7:
            return self.take(self.length())
        if t == 8:
            return self.text()
        if t == 9:
            it = self.u(">b")
            n = self.length()
            return [self.tag(it, depth + 1) for _ in range(n)]
        if t == 10:
            out = {}
            while True:
                k = self.u(">b")
                if k == 0:
                    return out
                name = self.text()
                out[name] = self.tag(k, depth + 1)
        if t == 11:
            n = self.length()
            return list(struct.unpack(">%di" % n, self.take(4 * n)))
        if t == 12:
            n = self.length()
            return list(struct.unpack(">%dq" % n, self.take(8 * n)))
        raise Bad("unknown NBT tag %d" % t)


class Long(int):
    pass


class Int(int):
    pass


class LongArray(list):
    pass


class IntArray(list):
    pass


def _w_text(out, s):
    b = s.encode("utf-8")
    out.write(struct.pack(">H", len(b)))
    out.write(b)


def _kind(v):
    if isinstance(v, bool):
        return 1
    if isinstance(v, Long):
        return 4
    if isinstance(v, int):
        return 3
    if isinstance(v, float):
        return 6
    if isinstance(v, str):
        return 8
    if isinstance(v, LongArray):
        return 12
    if isinstance(v, IntArray):
        return 11
    if isinstance(v, list):
        return 9
    if isinstance(v, dict):
        return 10
    raise TypeError(type(v))


def _w(out, v, t):
    if t == 1:
        out.write(struct.pack(">b", int(v)))
    elif t == 3:
        out.write(struct.pack(">i", v))
    elif t == 4:
        out.write(struct.pack(">q", v))
    elif t == 6:
        out.write(struct.pack(">d", v))
    elif t == 8:
        _w_text(out, v)
    elif t == 9:
        it = _kind(v[0]) if v else 10
        out.write(struct.pack(">bi", it, len(v)))
        for x in v:
            _w(out, x, it)
    elif t == 10:
        for k, x in v.items():
            kt = _kind(x)
            out.write(struct.pack(">b", kt))
            _w_text(out, k)
            _w(out, x, kt)
        out.write(b"\x00")
    elif t == 11:
        out.write(struct.pack(">i%di" % len(v), len(v), *v))
    elif t == 12:
        out.write(struct.pack(">i%dq" % len(v), len(v), *v))


# ── Reading ──────────────────────────────────────────────────

def state_of(t):
    name = str(t.get("Name", "minecraft:air"))
    props = t.get("Properties")
    if isinstance(props, dict) and props:
        return name + "[" + ",".join("%s=%s" % (k, props[k]) for k in sorted(props)) + "]"
    return name


def read(data):
    """The bytes of a .litematic → {"name", "author", "size": [x, y, z], "blocks": {(x, y, z): state}} with the
    smallest corner at 0 0 0. Raises Bad."""
    try:
        raw = gzip.decompress(data)
    except (OSError, EOFError, zlib.error):
        raise Bad("not a .litematic (it is not gzip-compressed)")
    if len(raw) > 400 * 1024 * 1024:
        raise Bad("too big")
    r = _R(raw)
    if r.u(">b") != 10:
        raise Bad("not an NBT file")
    r.text()
    root = r.tag(10)
    regions = root.get("Regions")
    if not isinstance(regions, dict) or not regions:
        raise Bad("no regions – not a .litematic")
    meta = root.get("Metadata") if isinstance(root.get("Metadata"), dict) else {}
    found = {}
    for reg in regions.values():
        if not isinstance(reg, dict):
            continue
        pos, size = reg.get("Position") or {}, reg.get("Size") or {}
        px, py, pz = (int(pos.get(k, 0)) for k in "xyz")
        sx0, sy0, sz0 = (int(size.get(k, 0)) for k in "xyz")
        sx, sy, sz = abs(sx0), abs(sy0), abs(sz0)
        vol = sx * sy * sz
        if vol == 0:
            continue
        if vol > MAX_VOLUME:
            raise Bad("a region is too big (more than %d blocks)" % MAX_VOLUME)
        ox = px + (sx0 + 1 if sx0 < 0 else 0)
        oy = py + (sy0 + 1 if sy0 < 0 else 0)
        oz = pz + (sz0 + 1 if sz0 < 0 else 0)
        pal = [state_of(t) if isinstance(t, dict) else "minecraft:air" for t in reg.get("BlockStatePalette") or []]
        longs = reg.get("BlockStates") or []
        if not pal or not longs:
            continue
        per = max(2, (len(pal) - 1).bit_length())
        big = 0
        for i, v in enumerate(longs):
            big |= (v & 0xFFFFFFFFFFFFFFFF) << (64 * i)
        mask = (1 << per) - 1
        air = {i for i, st in enumerate(pal) if st.split("[")[0] in AIR}
        for i in range(vol):
            v = (big >> (i * per)) & mask
            if v in air or v >= len(pal):
                continue
            x, z, y = i % sx, (i // sx) % sz, i // (sx * sz)
            found[(ox + x, oy + y, oz + z)] = pal[v]
            if len(found) > MAX_BLOCKS:
                raise Bad("too many blocks (more than %d)" % MAX_BLOCKS)
    if not found:
        raise Bad("the schematic has no blocks")
    mx = min(k[0] for k in found)
    my = min(k[1] for k in found)
    mz = min(k[2] for k in found)
    blocks = {(x - mx, y - my, z - mz): st for (x, y, z), st in found.items()}
    size = [max(k[i] for k in blocks) + 1 for i in range(3)]
    return {"name": str(meta.get("Name") or ""), "author": str(meta.get("Author") or ""), "size": size,
            "blocks": blocks}


# ── Writing ──────────────────────────────────────────────────

def _palette_entry(state):
    name, _, rest = state.partition("[")
    if ":" not in name:
        name = "minecraft:" + name
    t = {"Name": name}
    if rest:
        props = {}
        for kv in rest.rstrip("]").split(","):
            k, _, v = kv.partition("=")
            if k:
                props[k.strip()] = v.strip()
        if props:
            t["Properties"] = props
    return t


def write(blocks, name, author="Lotus", description=""):
    """{(x, y, z): "minecraft:stone" or "stone[facing=north]"} → the bytes of a .litematic (one region)"""
    if not blocks:
        raise Bad("no blocks")
    mx = min(k[0] for k in blocks)
    my = min(k[1] for k in blocks)
    mz = min(k[2] for k in blocks)
    sx = max(k[0] for k in blocks) - mx + 1
    sy = max(k[1] for k in blocks) - my + 1
    sz = max(k[2] for k in blocks) - mz + 1
    pal = ["minecraft:air"]
    index = {"minecraft:air": 0}
    cells = {}
    for (x, y, z), st in blocks.items():
        full = st if st.startswith("minecraft:") or ":" in st.split("[")[0] else "minecraft:" + st
        if full not in index:
            index[full] = len(pal)
            pal.append(full)
        cells[(y - my) * sx * sz + (z - mz) * sx + (x - mx)] = index[full]
    per = max(2, (len(pal) - 1).bit_length())
    vol = sx * sy * sz
    big = 0
    for i, v in cells.items():
        big |= v << (i * per)
    n = (vol * per + 63) // 64
    longs = LongArray()
    for i in range(n):
        v = (big >> (64 * i)) & 0xFFFFFFFFFFFFFFFF
        longs.append(v - (1 << 64) if v >= 1 << 63 else v)
    now = Long(int(time.time() * 1000))
    region = {
        "Position": {"x": 0, "y": 0, "z": 0},
        "Size": {"x": sx, "y": sy, "z": sz},
        "BlockStatePalette": [_palette_entry(p) for p in pal],
        "BlockStates": longs,
        "TileEntities": [],
        "Entities": [],
        "PendingBlockTicks": [],
        "PendingFluidTicks": [],
    }
    root = {
        "Version": 6,
        "SubVersion": 1,
        "MinecraftDataVersion": 3955,
        "Metadata": {
            "Name": name, "Author": author, "Description": description, "RegionCount": 1,
            "TotalBlocks": len(cells), "TotalVolume": vol, "EnclosingSize": {"x": sx, "y": sy, "z": sz},
            "TimeCreated": now, "TimeModified": now,
        },
        "Regions": {name or "island": region},
    }
    out = io.BytesIO()
    out.write(b"\x0a")
    _w_text(out, "")
    _w(out, root, 10)
    return gzip.compress(out.getvalue(), 9, mtime=0)


# ── A picture: the island from above, at an angle ───────────

# The color of a block by its name (first match wins), as #rrggbb
COLORS = [
    ("grass_block", "#6fa43a"), ("moss", "#5d7a2c"), ("pale_moss", "#a9b39a"), ("podzol", "#6b4a26"),
    ("mycelium", "#7a6870"), ("dirt_path", "#9a7f45"), ("coarse_dirt", "#77553a"), ("rooted_dirt", "#8c6447"),
    ("mud", "#3c3837"), ("dirt", "#86603f"), ("farmland", "#5a3d22"), ("clay", "#a0a6b3"), ("red_sand", "#be6621"),
    ("sandstone", "#d8cb9b"), ("sand", "#dbcfa3"), ("gravel", "#837f7e"), ("snow", "#f2fafa"), ("ice", "#8fb4f5"),
    ("water", "#3f76e4"), ("lava", "#d4630e"), ("lily_pad", "#208030"), ("cherry_leaves", "#f2b6d0"),
    ("azalea_leaves", "#5f8c3a"), ("leaves", "#3f7d2a"), ("cherry_log", "#3b1e26"), ("cherry_planks", "#e2b2a7"),
    ("cherry", "#d9a49a"), ("birch_log", "#d8d7d2"), ("birch", "#c5b77b"), ("spruce_log", "#3b2712"),
    ("spruce", "#735531"), ("dark_oak_log", "#3c2e1a"), ("dark_oak", "#4b3219"), ("jungle", "#a17350"),
    ("acacia", "#a85a32"), ("mangrove", "#773934"), ("bamboo", "#c4b14f"), ("crimson", "#7e3a56"),
    ("warped", "#2b6963"), ("oak_log", "#6d5532"), ("log", "#6d5532"), ("stripped", "#b29158"),
    ("planks", "#a2834f"), ("oak", "#a2834f"), ("pink_petals", "#f5a8c8"), ("pink_tulip", "#f0a6c8"),
    ("peony", "#e4a6e0"), ("lilac", "#c79ad8"), ("allium", "#b27ad6"), ("rose", "#c0282c"), ("poppy", "#c0282c"),
    ("red_tulip", "#c0282c"), ("dandelion", "#f5d43a"), ("sunflower", "#f5c518"), ("cornflower", "#4a6ae0"),
    ("blue_orchid", "#2aa7d8"), ("azure_bluet", "#e8eef2"), ("oxeye", "#eeeeea"), ("lily_of", "#f0f0f0"),
    ("wildflowers", "#f2d84a"), ("torchflower", "#e8853a"), ("short_grass", "#6fa43a"), ("tall_grass", "#6fa43a"),
    ("fern", "#5d8f37"), ("bush", "#5d8f37"), ("vine", "#3f7d2a"), ("amethyst", "#9a6fd6"), ("calcite", "#e0e1dd"),
    ("purpur", "#a97ea9"), ("end_rod", "#f5f0e8"), ("sea_lantern", "#c7e0d9"), ("lantern", "#f2b33d"),
    ("torch", "#f5c04a"), ("campfire", "#d8742c"), ("glowstone", "#f5d27a"), ("shroomlight", "#f09a4a"),
    ("prismarine", "#5aa596"), ("glass_pane", "#cfe8f0"), ("glass", "#cfe8f0"), ("quartz", "#ece6df"),
    ("deepslate", "#4d4d52"), ("cobbled", "#5b5b5f"), ("mossy_cobblestone", "#6a7a5a"), ("mossy_stone", "#6a7a5a"),
    ("cobblestone", "#7a7a7a"), ("stone_brick", "#7b7b7b"), ("smooth_stone", "#9e9e9e"), ("andesite", "#888888"),
    ("diorite", "#c8c8c6"), ("granite", "#9a6b58"), ("tuff", "#6c6d66"), ("basalt", "#4f4e52"),
    ("blackstone", "#2e2a30"), ("obsidian", "#1c1530"), ("bricks", "#97604c"), ("brick", "#97604c"),
    ("terracotta", "#985e43"), ("copper", "#c06b4f"), ("iron", "#d8d8d8"), ("gold", "#f5d54a"),
    ("diamond", "#6ae3dd"), ("emerald", "#3ad06c"), ("lapis", "#2a4fa0"), ("redstone", "#b0180e"),
    ("coal", "#2e2e2e"), ("ore", "#8a8a8a"), ("barrel", "#8a6439"), ("chest", "#a8782e"), ("crafting", "#9b6d3e"),
    ("bookshelf", "#8a6a3e"), ("hay", "#c7a52d"), ("pumpkin", "#d88a1c"), ("melon", "#7fa52d"),
    ("white", "#e9ecec"), ("orange", "#f07613"), ("magenta", "#bd44b3"), ("light_blue", "#3aafd9"),
    ("yellow", "#f8c527"), ("lime", "#70b919"), ("pink", "#ed8dac"), ("light_gray", "#8e8e86"), ("gray", "#3e4447"),
    ("cyan", "#158991"), ("purple", "#792aac"), ("blue", "#35399d"), ("brown", "#724728"), ("green", "#546d1b"),
    ("red", "#a12722"), ("black", "#141519"), ("bedrock", "#555555"), ("stone", "#7d7d7d"),
]
# thin things are drawn lower (a flower is no block)
SMALL = ("flower", "tulip", "petals", "grass", "fern", "bush", "sapling", "torch", "lantern", "carpet", "lily_pad",
         "dandelion", "poppy", "rose", "orchid", "allium", "bluet", "daisy", "cornflower", "lily_of", "wildflowers",
         "button", "pressure_plate", "rail", "end_rod", "candle", "vine", "chain", "peony", "lilac", "rose_bush",
         "sunflower", "mushroom", "berry_bush", "amethyst_bud", "amethyst_cluster", "roots")


def color_of(state):
    n = state.split("[")[0].split(":")[-1]
    for key, c in COLORS:
        if key in n:
            return int(c[1:3], 16), int(c[3:5], 16), int(c[5:7], 16)
    return 150, 150, 150


def _png(w, h, rgba):
    rows = b"".join(b"\x00" + bytes(rgba[y * w * 4:(y + 1) * w * 4]) for y in range(h))

    def chunk(t, d):
        c = zlib.crc32(t + d) & 0xFFFFFFFF
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", c)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) +
            chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def picture(blocks, size=None, max_width=360):
    """An isometric picture of the blocks (PNG bytes, transparent around): each visible block a small cube –
    the top light, the two sides darker."""
    if not blocks:
        return _png(1, 1, bytearray(4))
    sx = max(k[0] for k in blocks) + 1
    sy = max(k[1] for k in blocks) + 1
    sz = max(k[2] for k in blocks) + 1
    t = 2
    for cand in (16, 12, 8, 6, 4, 3, 2):
        if (sx + sz) * cand <= max_width:
            t = cand
            break
    tw, th = 2 * t, 2 * t
    # the sprite: which pixel of a cube's box belongs to which face (1 top, 2 left, 3 right)
    sprite = []
    for py in range(th):
        for px in range(tw):
            cx, cy = px + 0.5, py + 0.5
            if abs(cx - t) / t + abs(cy - t / 2.0) / (t / 2.0) <= 1.0:
                sprite.append((px, py, 1))
            elif cx < t and t / 2.0 + cx / 2.0 <= cy <= 1.5 * t + cx / 2.0:
                sprite.append((px, py, 2))
            elif cx >= t and t / 2.0 + (tw - cx) / 2.0 <= cy <= 1.5 * t + (tw - cx) / 2.0:
                sprite.append((px, py, 3))
    W = (sx + sz) * t
    H = (sx + sz) * t // 2 + sy * t + t
    img = bytearray(W * H * 4)
    order = sorted(blocks, key=lambda k: (k[0] + k[2], k[1], k[0]))
    for (x, y, z) in order:
        st = blocks[(x, y, z)]
        name = st.split("[")[0].split(":")[-1]
        if (x, y + 1, z) in blocks and (x + 1, y, z) in blocks and (x, y, z + 1) in blocks:
            continue
        r, g, b = color_of(st)
        small = any(s in name for s in SMALL)
        water = "water" in name
        ox = (x - z + sz - 1) * t
        oy = (x + z) * t // 2 + (sy - 1 - y) * t + (t // 2 if small else 0)
        shade = 0.86 + 0.14 * (y / max(1, sy - 1))
        for px, py, face in sprite:
            if small and face != 1 and py < t:
                continue
            k = shade * (1.0 if face == 1 else 0.78 if face == 2 else 0.62)
            if face == 1 and not small:
                # a soft edge on the top face, so the cubes read as cubes
                edge = abs(px + 0.5 - t) / t + abs(py + 0.5 - t / 2.0) / (t / 2.0)
                if edge > 0.8:
                    k *= 0.92
            X, Y = ox + px, oy + py
            if 0 <= X < W and 0 <= Y < H:
                i = (Y * W + X) * 4
                a = 200 if water else 255
                if water and img[i + 3]:
                    img[i] = (img[i] * 55 + int(min(255, r * k)) * 200) // 255
                    img[i + 1] = (img[i + 1] * 55 + int(min(255, g * k)) * 200) // 255
                    img[i + 2] = (img[i + 2] * 55 + int(min(255, b * k)) * 200) // 255
                    img[i + 3] = 255
                else:
                    img[i:i + 4] = bytes((int(min(255, r * k)), int(min(255, g * k)), int(min(255, b * k)), a))
    # cut the empty rows and columns around it
    xs = [i % W for i in range(0, W * H) if img[i * 4 + 3]]
    if not xs:
        return _png(1, 1, bytearray(4))
    ys = [i // W for i in range(0, W * H) if img[i * 4 + 3]]
    x0, x1, y0, y1 = min(xs), max(xs) + 1, min(ys), max(ys) + 1
    out = bytearray()
    for y in range(y0, y1):
        out += img[(y * W + x0) * 4:(y * W + x1) * 4]
    return _png(x1 - x0, y1 - y0, out)
