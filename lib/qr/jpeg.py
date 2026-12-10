"""A baseline JPEG writer in Python's standard library – enough for pictures of few colors such as QR codes.

    write_jpeg(path, width, height, planes, quality=95)

planes: the Y, Cb and Cr planes, each a list of `height` byte strings of `width` bytes (JFIF's full-range YCbCr).
No chroma subsampling (4:4:4), so the colored edges of a QR code stay sharp; the standard tables of ITU-T T.81 Annex K,
scaled for the quality as libjpeg does. A QR code is made of few different 8×8 blocks: each one is transformed and coded
once and remembered, which keeps a picture of 2048 × 2048 pixels to about a second.
"""

import math
import struct

_ZIGZAG = (0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21,
           28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61,
           54, 47, 55, 62, 63)

_LUMA_Q = (16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51,
           87, 80, 62, 18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101,
           72, 92, 95, 98, 112, 100, 103, 99)
_CHROMA_Q = (17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, 99,
             99, 99, 99) + (99,) * 32

# Huffman tables (Annex K.3): counts of codes of each length 1–16, then the symbols
_DC_LUMA = ((0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0), tuple(range(12)))
_DC_CHROMA = ((0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0), tuple(range(12)))
_AC_LUMA = ((0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7D), (
    0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32,
    0x81, 0x91, 0xA1, 0x08, 0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0, 0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0A, 0x16,
    0x17, 0x18, 0x19, 0x1A, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x43, 0x44, 0x45,
    0x46, 0x47, 0x48, 0x49, 0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
    0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8A, 0x92, 0x93, 0x94,
    0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6,
    0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8,
    0xD9, 0xDA, 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8,
    0xF9, 0xFA))
_AC_CHROMA = ((0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77), (
    0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71, 0x13, 0x22, 0x32, 0x81,
    0x08, 0x14, 0x42, 0x91, 0xA1, 0xB1, 0xC1, 0x09, 0x23, 0x33, 0x52, 0xF0, 0x15, 0x62, 0x72, 0xD1, 0x0A, 0x16, 0x24, 0x34,
    0xE1, 0x25, 0xF1, 0x17, 0x18, 0x19, 0x1A, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x43, 0x44,
    0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68,
    0x69, 0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8A, 0x92,
    0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4,
    0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6,
    0xD7, 0xD8, 0xD9, 0xDA, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8,
    0xF9, 0xFA))

# the cosines of the 8-point DCT, with the factor of the first row: C[u][x]
_COS = [[(math.sqrt(0.125) if u == 0 else 0.5) * math.cos((2 * x + 1) * u * math.pi / 16) for x in range(8)] for u in range(8)]


def _codes(table):
    """A Huffman table → {symbol: (code, length)}."""
    counts, symbols = table
    out, code, k = {}, 0, 0
    for length in range(1, 17):
        for _ in range(counts[length - 1]):
            out[symbols[k]] = (code, length)
            code += 1
            k += 1
        code <<= 1
    return out


def _quant(base, quality):
    quality = max(1, min(100, int(quality)))
    scale = 5000 // quality if quality < 50 else 200 - quality * 2
    return [max(1, min(255, (q * scale + 50) // 100)) for q in base]


def _magnitude(v):
    """A value as JPEG writes it → (size in bits, the bits)."""
    if v == 0:
        return 0, 0
    a = -v if v < 0 else v
    size = a.bit_length()
    return size, v if v > 0 else v + (1 << size) - 1


class _Component:
    def __init__(self, quant, dc, ac):
        self.quant = quant
        self.dc, self.ac = _codes(dc), _codes(ac)
        self.cache = {}

    def block(self, data):
        """64 samples (bytes, row by row) → (DC value, the coded AC part as (bits, length))."""
        hit = self.cache.get(data)
        if hit is not None:
            return hit
        s = [b - 128 for b in data]
        rows = [s[i:i + 8] for i in range(0, 64, 8)]
        # rows first, then columns
        tmp = [[sum(c[x] * r[x] for x in range(8)) for c in _COS] for r in rows]
        coef = [0.0] * 64
        for u in range(8):
            cu = _COS[u]
            for v in range(8):
                coef[u * 8 + v] = sum(cu[y] * tmp[y][v] for y in range(8))
        q = [int(round(coef[z] / self.quant[z])) for z in _ZIGZAG]          # in zigzag order
        bits, length, run = 0, 0, 0
        for v in q[1:]:
            if v == 0:
                run += 1
                continue
            while run > 15:                                 # ZRL: sixteen zeros
                c, n = self.ac[0xF0]
                bits, length, run = (bits << n) | c, length + n, run - 16
            size, val = _magnitude(v)
            c, n = self.ac[(run << 4) | size]
            bits, length = (((bits << n) | c) << size) | val, length + n + size
            run = 0
        if run:
            c, n = self.ac[0x00]                            # EOB
            bits, length = (bits << n) | c, length + n
        hit = (q[0], bits, length)
        self.cache[data] = hit
        return hit


class _BitWriter:
    def __init__(self):
        self.out = bytearray()
        self.acc, self.n = 0, 0

    def put(self, bits, length):
        self.acc = (self.acc << length) | bits
        self.n += length
        while self.n >= 8:
            self.n -= 8
            byte = (self.acc >> self.n) & 0xFF
            self.out.append(byte)
            if byte == 0xFF:
                self.out.append(0)                          # byte stuffing
        self.acc &= (1 << self.n) - 1

    def flush(self):
        if self.n:
            self.put((1 << (8 - self.n)) - 1, 8 - self.n)   # pad with ones


def _segment(marker, payload):
    return struct.pack(">HH", marker, len(payload) + 2) + payload


def encode(width, height, planes, quality=95):
    """The JPEG file of three planes (Y, Cb, Cr) → bytes."""
    lq, cq = _quant(_LUMA_Q, quality), _quant(_CHROMA_Q, quality)
    comps = (_Component(lq, _DC_LUMA, _AC_LUMA), _Component(cq, _DC_CHROMA, _AC_CHROMA), _Component(cq, _DC_CHROMA, _AC_CHROMA))
    # the planes padded to whole blocks with their last pixels
    pw, ph = -(-width // 8) * 8, -(-height // 8) * 8
    padded = []
    for plane in planes:
        rows = [r + r[-1:] * (pw - width) for r in plane]
        rows += [rows[-1]] * (ph - height)
        padded.append(rows)
    w = _BitWriter()
    last = [0, 0, 0]
    for by in range(0, ph, 8):
        bands = [rows[by:by + 8] for rows in padded]
        for bx in range(0, pw, 8):
            for i in range(3):
                band = bands[i]
                data = b"".join(r[bx:bx + 8] for r in band)
                comp = comps[i]
                dc, bits, length = comp.block(data)
                size, val = _magnitude(dc - last[i])
                last[i] = dc
                c, n = comp.dc[size]
                w.put((c << size) | val, n + size)
                if length:
                    w.put(bits, length)
    w.flush()

    head = bytearray(b"\xFF\xD8")
    head += _segment(0xFFE0, b"JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00")
    head += _segment(0xFFDB, bytes([0]) + bytes(lq[z] for z in _ZIGZAG) + bytes([1]) + bytes(cq[z] for z in _ZIGZAG))
    head += _segment(0xFFC0, struct.pack(">BHHB", 8, height, width, 3) + bytes([1, 0x11, 0, 2, 0x11, 1, 3, 0x11, 1]))
    for cls_id, (counts, symbols) in ((0x00, _DC_LUMA), (0x10, _AC_LUMA), (0x01, _DC_CHROMA), (0x11, _AC_CHROMA)):
        head += _segment(0xFFC4, bytes([cls_id]) + bytes(counts) + bytes(symbols))
    head += _segment(0xFFDA, bytes([3, 1, 0x00, 2, 0x11, 3, 0x11, 0, 63, 0]))
    return bytes(head) + bytes(w.out) + b"\xFF\xD9"
