"""QR codes in Python's standard library (3.9 and newer) – the whole of ISO/IEC 18004 model 2 that a phone needs: every
version (1–40), every error correction level (L, M, Q, H), numeric, alphanumeric and byte mode, the best of the 8 masks.

    code = encode("https://example.com")       →  QR(version, level, mode, modules)
    code.modules                               →  rows of booleans, True for a dark module (no quiet zone)

The text is one segment in the mode that makes it smallest: digits only → numeric, A–Z 0–9 and " $%*+-./:" → alphanumeric,
everything else → bytes (UTF-8, as phones read it; no ECI, which some readers stumble over). The smallest version that holds
it at the level asked for is taken, then the level is raised as far as that version allows – a code never grows for it.

The same scheme as lib/live/qrart.py (finder, timing and alignment patterns, format and version information with their BCH
codes, Reed–Solomon over GF(256), blocks interleaved), for all versions and levels.
"""

from collections import namedtuple

QR = namedtuple("QR", "version level mode modules")

LEVELS = ("L", "M", "Q", "H")
# the two bits of the format information, and the share of the code that can be damaged
LEVEL_BITS = {"L": 1, "M": 0, "Q": 3, "H": 2}
LEVEL_PERCENT = {"L": 7, "M": 15, "Q": 25, "H": 30}

# error correction codewords per block, and the number of blocks – [level][version], index 0 unused
ECC_WORDS = {
    "L": (0, 7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30),
    "M": (0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28),
    "Q": (0, 13, 22, 18, 26, 18, 24, 18, 22, 20, 24, 28, 26, 24, 20, 30, 24, 28, 28, 26, 30, 28, 30, 30, 30, 30, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30),
    "H": (0, 17, 28, 22, 16, 22, 28, 26, 26, 24, 28, 24, 28, 22, 24, 24, 30, 28, 28, 26, 28, 30, 24, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30),
}
ECC_BLOCKS = {
    "L": (0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25),
    "M": (0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49),
    "Q": (0, 1, 1, 2, 2, 4, 4, 6, 6, 8, 8, 8, 10, 12, 16, 12, 17, 16, 18, 21, 20, 23, 23, 25, 27, 29, 34, 34, 35, 38, 40, 43, 45, 48, 51, 53, 56, 59, 62, 65, 68),
    "H": (0, 1, 1, 2, 4, 4, 4, 5, 6, 8, 8, 11, 11, 16, 16, 18, 16, 19, 21, 25, 25, 25, 34, 30, 32, 35, 37, 40, 42, 45, 48, 51, 54, 57, 60, 63, 66, 70, 74, 77, 81),
}

ALNUM = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:"
# mode indicator, and the bits of the character count for versions 1–9, 10–26, 27–40
MODES = {"numeric": (0b0001, (10, 12, 14)), "alphanumeric": (0b0010, (9, 11, 13)), "byte": (0b0100, (8, 16, 16))}


class TooLong(ValueError):
    """The text does not fit into a QR code at this level (version 40 is the largest)."""


def size_of(version):
    return version * 4 + 17


def _count_bits(mode, version):
    return MODES[mode][1][0 if version < 10 else 1 if version < 27 else 2]


def _raw_modules(version):
    """Modules that hold data and error correction: all but the patterns, the format and the version information."""
    n = (16 * version + 128) * version + 64
    if version >= 2:
        a = version // 7 + 2
        n -= (25 * a - 10) * a - 55
        if version >= 7:
            n -= 36
    return n


def data_codewords(version, level):
    return _raw_modules(version) // 8 - ECC_WORDS[level][version] * ECC_BLOCKS[level][version]


def alignment_positions(version):
    if version == 1:
        return []
    count = version // 7 + 2
    step = (version * 8 + count * 3 + 5) // (count * 4 - 4) * 2
    last = size_of(version) - 7
    return [6] + [last - i * step for i in range(count - 2, -1, -1)]


# ── The data ──────────────────────────────────────────────────

def mode_of(text):
    if text and all("0" <= c <= "9" for c in text):
        return "numeric"
    if text and all(c in ALNUM for c in text):
        return "alphanumeric"
    return "byte"


class _Bits(list):
    def put(self, value, count):
        for i in range(count - 1, -1, -1):
            self.append((value >> i) & 1)


def _payload(text, mode):
    """The data bits of the text in its mode, without mode indicator and count → (bits, characters to count)."""
    bits = _Bits()
    if mode == "numeric":
        for i in range(0, len(text), 3):
            chunk = text[i:i + 3]
            bits.put(int(chunk), len(chunk) * 3 + 1)
        return bits, len(text)
    if mode == "alphanumeric":
        for i in range(0, len(text) - 1, 2):
            bits.put(ALNUM.index(text[i]) * 45 + ALNUM.index(text[i + 1]), 11)
        if len(text) % 2:
            bits.put(ALNUM.index(text[-1]), 6)
        return bits, len(text)
    data = text.encode("utf-8")
    for b in data:
        bits.put(b, 8)
    return bits, len(data)


def _segment_bits(payload, count, mode, version):
    """Bits the segment needs in this version, or None when its count does not fit the count field."""
    width = _count_bits(mode, version)
    if count >= 1 << width:
        return None
    return 4 + width + len(payload)


def choose(text, level="M", boost=True):
    """The version and level a text gets → (version, level, mode). TooLong when version 40 cannot hold it."""
    if level not in LEVELS:
        raise ValueError("level is one of L, M, Q, H")
    mode = mode_of(text)
    payload, count = _payload(text, mode)
    for version in range(1, 41):
        need = _segment_bits(payload, count, mode, version)
        if need is not None and need <= data_codewords(version, level) * 8:
            break
    else:
        raise TooLong(f"{count} characters do not fit into a QR code at level {level}")
    if boost:
        for better in LEVELS[LEVELS.index(level) + 1:]:
            if need <= data_codewords(version, better) * 8:
                level = better
    return version, level, mode


# ── Reed–Solomon over GF(256), x^8 + x^4 + x^3 + x^2 + 1 ─────

_EXP, _LOG = [0] * 512, [0] * 256
_x = 1
for _i in range(255):
    _EXP[_i] = _x
    _LOG[_x] = _i
    _x <<= 1
    if _x & 0x100:
        _x ^= 0x11D
for _i in range(255, 512):
    _EXP[_i] = _EXP[_i - 255]


def _mul(a, b):
    return 0 if a == 0 or b == 0 else _EXP[_LOG[a] + _LOG[b]]


_GENERATORS = {}


def _generator(degree):
    if degree not in _GENERATORS:
        g = [1]
        for i in range(degree):
            nxt = [0] * (len(g) + 1)
            for j, c in enumerate(g):
                nxt[j] ^= c
                nxt[j + 1] ^= _mul(c, _EXP[i])
            g = nxt
        _GENERATORS[degree] = g[1:]
    return _GENERATORS[degree]


def _remainder(data, degree):
    gen = _generator(degree)
    rem = [0] * degree
    for b in data:
        factor = b ^ rem.pop(0)
        rem.append(0)
        if factor:
            for i, c in enumerate(gen):
                rem[i] ^= _mul(c, factor)
    return rem


def _codewords(text, version, level, mode):
    """The data as codewords with their error correction, blocks interleaved."""
    payload, count = _payload(text, mode)
    cap = data_codewords(version, level) * 8
    bits = _Bits()
    bits.put(MODES[mode][0], 4)
    bits.put(count, _count_bits(mode, version))
    bits.extend(payload)
    bits.put(0, min(4, cap - len(bits)))                 # the terminator
    bits.put(0, -len(bits) % 8)
    data = [int("".join(map(str, bits[i:i + 8])), 2) for i in range(0, len(bits), 8)]
    pad = 0xEC
    while len(data) < cap // 8:
        data.append(pad)
        pad ^= 0xEC ^ 0x11
    nblocks, words = ECC_BLOCKS[level][version], ECC_WORDS[level][version]
    raw = _raw_modules(version) // 8
    short = nblocks - raw % nblocks                       # blocks one codeword shorter come first
    blocks, ecc, pos = [], [], 0
    for i in range(nblocks):
        size = raw // nblocks - words + (0 if i < short else 1)
        block = data[pos:pos + size]
        pos += size
        blocks.append(block)
        ecc.append(_remainder(block, words))
    out = []
    for i in range(max(len(b) for b in blocks)):
        out += [b[i] for b in blocks if i < len(b)]
    for i in range(words):
        out += [e[i] for e in ecc]
    return out


# ── The matrix ────────────────────────────────────────────────

class _Matrix:
    def __init__(self, version):
        self.version, self.size = version, size_of(version)
        n = self.size
        self.m = [[False] * n for _ in range(n)]
        self.fn = [[False] * n for _ in range(n)]          # function modules: no data there
        self._patterns()

    def _set(self, x, y, dark):
        self.m[y][x] = dark
        self.fn[y][x] = True

    def _patterns(self):
        n = self.size
        for i in range(n):                                  # timing patterns
            self._set(6, i, i % 2 == 0)
            self._set(i, 6, i % 2 == 0)
        for cx, cy in ((3, 3), (n - 4, 3), (3, n - 4)):    # finder patterns with their separators
            for dy in range(-4, 5):
                for dx in range(-4, 5):
                    x, y = cx + dx, cy + dy
                    if 0 <= x < n and 0 <= y < n:
                        self._set(x, y, max(abs(dx), abs(dy)) not in (2, 4))
        pos = alignment_positions(self.version)
        last = len(pos) - 1
        for i, cy in enumerate(pos):
            for j, cx in enumerate(pos):
                if (i == 0 and j == 0) or (i == 0 and j == last) or (i == last and j == 0):
                    continue                                # where the finders are
                for dy in range(-2, 3):
                    for dx in range(-2, 3):
                        self._set(cx + dx, cy + dy, max(abs(dx), abs(dy)) != 1)
        self.format_info("L", 0)                            # reserves its modules
        self._set(8, n - 8, True)                           # the one that is always dark
        if self.version >= 7:
            rem = self.version
            for _ in range(12):
                rem = (rem << 1) ^ ((rem >> 11) * 0x1F25)
            bits = self.version << 12 | rem
            for i in range(18):
                dark = (bits >> i) & 1 == 1
                a, b = n - 11 + i % 3, i // 3
                self._set(a, b, dark)
                self._set(b, a, dark)

    def format_info(self, level, mask):
        data = LEVEL_BITS[level] << 3 | mask
        rem = data
        for _ in range(10):
            rem = (rem << 1) ^ ((rem >> 9) * 0x537)
        bits = (data << 10 | rem) ^ 0x5412
        n = self.size

        def bit(i):
            return (bits >> i) & 1 == 1

        for i in range(6):
            self._set(8, i, bit(i))
        self._set(8, 7, bit(6))
        self._set(8, 8, bit(7))
        self._set(7, 8, bit(8))
        for i in range(9, 15):
            self._set(14 - i, 8, bit(i))
        for i in range(8):
            self._set(n - 1 - i, 8, bit(i))
        for i in range(8, 15):
            self._set(8, n - 15 + i, bit(i))

    def place(self, words):
        """The codewords in the free modules, in pairs of columns from the right, up and down."""
        n, i, total = self.size, 0, len(words) * 8
        right = n - 1
        while right >= 1:
            if right == 6:                                  # the timing column is no column for data
                right = 5
            upward = (right + 1) & 2 == 0
            for vert in range(n):
                y = n - 1 - vert if upward else vert
                for j in range(2):
                    x = right - j
                    if not self.fn[y][x] and i < total:
                        self.m[y][x] = (words[i >> 3] >> (7 - (i & 7))) & 1 == 1
                        i += 1
            right -= 2

    def masked(self, k):
        test = (lambda x, y: (x + y) % 2 == 0, lambda x, y: y % 2 == 0, lambda x, y: x % 3 == 0,
                lambda x, y: (x + y) % 3 == 0, lambda x, y: (x // 3 + y // 2) % 2 == 0,
                lambda x, y: x * y % 2 + x * y % 3 == 0, lambda x, y: (x * y % 2 + x * y % 3) % 2 == 0,
                lambda x, y: ((x + y) % 2 + x * y % 3) % 2 == 0)[k]
        out = [row[:] for row in self.m]
        for y in range(self.size):
            row, fn = out[y], self.fn[y]
            for x in range(self.size):
                if not fn[x] and test(x, y):
                    row[x] = not row[x]
        return out


def _penalty(m):
    """The score of ISO/IEC 18004 §7.8.3: runs, 2×2 blocks, finder-like patterns, the balance of dark and light."""
    n = len(m)
    score = 0
    for grid in (m, [list(col) for col in zip(*m)]):
        for line in grid:
            run, prev = 1, line[0]
            for c in line[1:]:
                if c == prev:
                    run += 1
                else:
                    if run >= 5:
                        score += run - 2
                    run, prev = 1, c
            if run >= 5:
                score += run - 2
            s = "".join("1" if c else "0" for c in line)
            for pat in ("10111010000", "00001011101"):
                i = s.find(pat)
                while i >= 0:
                    score += 40
                    i = s.find(pat, i + 1)
    for y in range(n - 1):
        a, b = m[y], m[y + 1]
        for x in range(n - 1):
            if a[x] == a[x + 1] == b[x] == b[x + 1]:
                score += 3
    dark = sum(sum(row) for row in m)
    k = (abs(dark * 20 - n * n * 10) + n * n - 1) // (n * n) - 1    # steps of 5 % away from half dark
    return score + max(k, 0) * 10


def encode(text, level="M", boost=True, mask=None):
    """The QR code of a text → QR(version, level, mode, modules). TooLong when it does not fit."""
    if not isinstance(text, str) or text == "":
        raise ValueError("a QR code needs a text")
    version, level, mode = choose(text, level, boost)
    mat = _Matrix(version)
    mat.place(_codewords(text, version, level, mode))
    best = None
    for k in (range(8) if mask is None else (mask,)):
        probe = _Matrix.__new__(_Matrix)
        probe.version, probe.size, probe.fn = version, mat.size, mat.fn
        probe.m = mat.masked(k)
        probe.format_info(level, k)
        score = _penalty(probe.m) if mask is None else 0
        if best is None or score < best[0]:
            best = (score, probe.m)
    return QR(version, level, mode, best[1])


def capacity(level, mode="byte", version=40):
    """How many characters of a mode fit into a version at a level (for the messages)."""
    bits = data_codewords(version, level) * 8 - 4 - _count_bits(mode, version)
    if mode == "numeric":
        return bits // 10 * 3 + (2 if bits % 10 >= 7 else 1 if bits % 10 >= 4 else 0)
    if mode == "alphanumeric":
        return bits // 11 * 2 + (1 if bits % 11 >= 6 else 0)
    return bits // 8


# ── Wi-Fi ─────────────────────────────────────────────────────

def wifi(ssid, password="", security="WPA", hidden=False):
    """The text a phone's camera joins a Wi-Fi with: WIFI:T:WPA;S:name;P:password;; (\\ ; , : " escaped)."""
    def esc(s):
        return "".join("\\" + c if c in '\\;,:"' else c for c in s)
    security = (security or "nopass").upper()
    if security in ("", "NONE", "OPEN", "NOPASS"):
        security, password = "nopass", ""
    out = f"WIFI:T:{security};S:{esc(ssid)};"
    if password:
        out += f"P:{esc(password)};"
    if hidden:
        out += "H:true;"
    return out + ";"
