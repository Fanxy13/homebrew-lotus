"""lotus qr – a QR code in the terminal or as a picture. The glue is lib/cmd/qr.zsh; this program knows no system.

    qr.py [options] -- <text>                   the code in the terminal
    qr.py --dir <folder> --format jpg -- <text>  saved there under a name made from the text ("QR example.com.jpg")
    qr.py --out <file.png> -- <text>             saved as that file (its ending names the format)
    qr.py --wifi <name> [--password …] [--security WPA|WEP|nopass] [--hidden]    a code that joins a Wi-Fi

Options: --fg, --bg (a color: #rrggbb, #rgb, r;g;b or a name of data/qr-colors.tsv; the ground also "transparent"),
--style square|rounded|dots, --level L|M|Q|H (the least error correction; more when it costs no size), --margin <modules>,
--size <pixels>, --format jpg|png|svg, --quality <1–100> (JPEG), --large auto|0|1, --columns/--lines (the window),
--truecolor 0|1, --plain (no colors), --meta <file> (what was made, as key=value lines – for the glue).
A file is never written over: a name that is taken gets " (2)" and so on.

Exit status: 0 done · 2 what was given is wrong · 3 too long for a QR code · 4 too wide for the window · 5 not written.
"""

import os
import re
import sys

sys.dont_write_bytecode = True          # no __pycache__ in Lotus' folder (a Homebrew install is not for writing)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import draw          # noqa: E402
import qrcode        # noqa: E402

FORMATS = {"jpg": "jpg", "jpeg": "jpg", "png": "png", "svg": "svg"}


def slug(text, limit=48):
    """A file name from the text of a code: a link without https:// and www., a Wi-Fi by its name."""
    t = text.strip()
    m = re.match(r"WIFI:(.*)", t, re.S)
    if m:
        name = re.search(r"(?:^|;)S:((?:\\.|[^;])*)", m.group(1))
        t = "Wi-Fi " + re.sub(r"\\(.)", r"\1", name.group(1)) if name else "Wi-Fi"
    else:
        t = re.sub(r"^[a-z][a-z0-9+.-]*://", "", t, flags=re.I)
        t = re.sub(r"^www\.", "", t, flags=re.I).rstrip("/")
    t = re.sub(r"[\x00-\x1f\x7f/\\:*?\"<>|]+", "-", t)
    t = re.sub(r"\s+", " ", t).strip(" .-")
    if len(t) > limit:
        t = t[:limit].rstrip(" .-") + "…"
    return "QR " + t if t else "QR code"


def free_name(path):
    """path, or "name (2).ext", "name (3).ext" … – the first that is not taken."""
    if not os.path.lexists(path):
        return path
    stem, ext = os.path.splitext(path)
    k = 2
    while os.path.lexists(f"{stem} ({k}){ext}"):
        k += 1
    return f"{stem} ({k}){ext}"


def _args(argv):
    opts = {"fg": "#000000", "bg": "#ffffff", "style": "square", "level": "M", "margin": "4", "size": "1024",
            "format": "", "quality": "95", "large": "auto", "columns": "0", "lines": "0", "truecolor": "1",
            "plain": False, "meta": "", "dir": "", "out": "", "wifi": None, "password": "",
            "security": "WPA", "hidden": False}
    words, i = [], 0
    while i < len(argv):
        a = argv[i]
        if a == "--":
            words += argv[i + 1:]
            break
        if a in ("--plain", "--hidden"):
            opts[a[2:]] = True
        elif a.startswith("--") and a[2:] in opts:
            if i + 1 >= len(argv):
                raise ValueError(f"{a} needs a value")
            opts[a[2:]] = argv[i + 1]
            i += 1
        elif a.startswith("--"):
            raise ValueError(f"unknown option {a}")
        else:
            words.append(a)
        i += 1
    opts["text"] = " ".join(words)
    return opts


def _write_meta(path, facts):
    if path:
        with open(path, "w", encoding="utf-8") as f:
            for k, v in facts.items():
                f.write(f"{k}={v}\n")


def main(argv):
    try:
        o = _args(argv)
        text = o["text"]
        if o["wifi"] is not None:
            if not o["wifi"]:
                raise ValueError("a Wi-Fi needs its name")
            text = qrcode.wifi(o["wifi"], o["password"], o["security"], o["hidden"])
        if not text:
            raise ValueError("what should the QR code say?")
        look = draw.Look(o["fg"], o["bg"], o["style"], int(o["margin"]))
        level = o["level"].upper()
        size = max(64, min(int(o["size"]), 8192))
        quality = int(o["quality"])
    except ValueError as e:
        print(f"qr: {e}", file=sys.stderr)
        return 2
    try:
        code = qrcode.encode(text, level)
    except qrcode.TooLong:
        _write_meta(o["meta"], {"error": "too_long", "chars": len(text), "max": qrcode.capacity(level, qrcode.mode_of(text))})
        print("qr: too long for a QR code", file=sys.stderr)
        return 3
    state, ratio = draw.contrast(look.fg, look.bg)
    facts = {"version": code.version, "level": code.level, "percent": qrcode.LEVEL_PERCENT[code.level], "mode": code.mode,
             "modules": len(code.modules), "chars": len(text), "contrast": state, "ratio": f"{ratio:.1f}",
             "fg": draw.hex_of(look.fg), "bg": "transparent" if look.bg[3] == 0 else draw.hex_of(look.bg)}

    if not o["out"] and not o["dir"]:
        cols, rows = int(o["columns"]), int(o["lines"])
        large = o["large"]
        if large == "auto":
            large = cols > 0 and rows > 0 and draw.terminal_width(code, look, True) + 4 <= cols and \
                len(code.modules) + 2 * look.margin + 4 <= rows
        else:
            large = large == "1"
        if cols and draw.terminal_width(code, look, large) + 2 > cols:
            facts["width"] = draw.terminal_width(code, look, False) + 2
            _write_meta(o["meta"], facts)
            return 4
        lines = draw.terminal(code, look, truecolor=o["truecolor"] == "1", large=large, color=not o["plain"])
        facts["large"] = int(bool(large))
        _write_meta(o["meta"], facts)
        sys.stdout.write("\n" + "\n".join(lines) + "\n")         # a line of room above it
        return 0

    fmt = o["format"].lower()
    if o["out"]:
        path = os.path.expanduser(o["out"])
        if os.path.isdir(path):
            path = os.path.join(path, slug(text))
        else:
            ext = os.path.splitext(path)[1].lstrip(".").lower()
            if ext in FORMATS:
                fmt = FORMATS[ext]
                path = os.path.splitext(path)[0]
    else:
        path = os.path.join(os.path.expanduser(o["dir"]), slug(text))
    fmt = FORMATS.get(fmt, "jpg")
    path = free_name(f"{path}.{fmt}")
    if fmt == "png":
        data = draw.png(code, look, size)
    elif fmt == "svg":
        data = draw.svg(code, look, size)
    else:
        data = draw.jpeg_bytes(code, look, size, quality)
    try:
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        tmp = path + ".part"
        with open(tmp, "wb") as f:
            f.write(data)
        os.replace(tmp, path)
    except OSError as e:
        print(f"qr: {path}: {e.strerror}", file=sys.stderr)
        return 5
    facts.update({"path": path, "format": fmt, "pixels": max(size, len(code.modules) + 2 * look.margin), "bytes": len(data)})
    _write_meta(o["meta"], facts)
    print(path)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
