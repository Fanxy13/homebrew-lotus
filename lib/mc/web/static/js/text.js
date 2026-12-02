// Minecraft text: the markup of lib/mc/web/mctext.py (the same rules, for the live previews), and a renderer that
// draws it pixel by pixel with Lotus' own dot font (data/dotfont.txt) – the server list, the scoreboard, titles.

export const COLORS = {
  0: '#000000', 1: '#0000aa', 2: '#00aa00', 3: '#00aaaa', 4: '#aa0000', 5: '#aa00aa', 6: '#ffaa00', 7: '#aaaaaa',
  8: '#555555', 9: '#5555ff', a: '#55ff55', b: '#55ffff', c: '#ff5555', d: '#ff55ff', e: '#ffff55', f: '#ffffff',
};
export const NAMES = {
  black: '0', dark_blue: '1', dark_green: '2', dark_aqua: '3', dark_red: '4', dark_purple: '5', gold: '6', gray: '7',
  grey: '7', dark_gray: '8', dark_grey: '8', blue: '9', green: 'a', aqua: 'b', red: 'c', light_purple: 'd',
  pink: 'd', yellow: 'e', white: 'f',
};
const STYLES = { l: 'b', o: 'i', n: 'u', m: 's', k: 'k' };
const STYLE_TAGS = {
  b: 'b', bold: 'b', i: 'i', italic: 'i', em: 'i', u: 'u', underlined: 'u', underline: 'u', s: 's', st: 's',
  strikethrough: 's', strike: 's', obf: 'k', obfuscated: 'k', magic: 'k',
};
const HEX6 = /^[0-9a-fA-F]{6}$/;

function hexOf(s) {
  s = s.trim().toLowerCase();
  if (s.startsWith('#') && HEX6.test(s.slice(1))) return s;
  if (NAMES[s]) return COLORS[NAMES[s]];
  return null;
}

// The markup → characters, each with its color (#rrggbb or null) and styles
export function parse(text) {
  text = String(text ?? '').slice(0, 2000);
  const out = [];
  let color = null, st = new Set(), grad = null, gradFree = false;
  const stack = [], grads = [];
  const push = (c) => out.push({ c, color, st: new Set(st), grad: gradFree ? grad : null });
  let i = 0;
  while (i < text.length) {
    const c = text[i];
    if (c === '\\' && i + 1 < text.length) { push(text[i + 1]); i += 2; continue; }
    if ((c === '&' || c === '§') && i + 1 < text.length) {
      const k = text[i + 1].toLowerCase();
      if (k === '#' && HEX6.test(text.slice(i + 2, i + 8))) {
        color = '#' + text.slice(i + 2, i + 8).toLowerCase(); st = new Set(); gradFree = false; i += 8; continue;
      }
      if (k === 'x' && c === '§' && /^(§[0-9a-fA-F]){6}$/.test(text.slice(i + 2, i + 14))) {
        color = '#' + [3, 5, 7, 9, 11, 13].map((j) => text[i + j]).join('').toLowerCase();
        st = new Set(); gradFree = false; i += 14; continue;
      }
      if (COLORS[k]) { color = COLORS[k]; st = new Set(); gradFree = false; i += 2; continue; }
      if (STYLES[k]) { st.add(STYLES[k]); i += 2; continue; }
      if (k === 'r') { color = null; st = new Set(); gradFree = false; i += 2; continue; }
      if (c === '&' && k === '&') { push('&'); i += 2; continue; }
    }
    if (c === '<') {
      const m = /^<(\/?)([a-zA-Z_#][a-zA-Z0-9_#:]*)>/.exec(text.slice(i));
      if (m) {
        const close = m[1] === '/', name = m[2].toLowerCase();
        let handled = true;
        if (STYLE_TAGS[name]) {
          const s = STYLE_TAGS[name];
          if (close) {
            const j = stack.findLastIndex((e) => e.kind === 'style' && e.s === s);
            if (j >= 0) { const had = stack.splice(j, 1)[0].had; if (!had) st.delete(s); } else st.delete(s);
          } else { stack.push({ kind: 'style', s, had: st.has(s) }); st.add(s); }
        } else if (name === 'reset' || name === 'r') {
          color = null; st = new Set(); grad = null; gradFree = false; stack.length = 0;
        } else if (name.startsWith('gradient') || name === 'rainbow') {
          if (close) {
            const j = stack.findLastIndex((e) => e.kind === 'grad');
            if (j >= 0) { const e = stack[j]; stack.length = j; grad = e.grad; gradFree = e.gradFree; color = e.color; }
          } else {
            let stops = 'rainbow';
            if (name !== 'rainbow') stops = name.split(':').slice(1).map(hexOf).filter(Boolean);
            if (stops !== 'rainbow' && stops.length < 2) handled = false;
            else {
              grads.push(stops);
              stack.push({ kind: 'grad', grad, gradFree, color });
              grad = grads.length - 1; gradFree = true;
            }
          }
        } else {
          let col = null;
          if (name.startsWith('#')) col = hexOf(name);
          else if (/^(color|colour|c):/.test(name)) col = hexOf(name.split(':')[1]);
          else if (['color', 'colour', 'c'].includes(name) && close) col = 'close';
          else if (NAMES[name]) col = COLORS[NAMES[name]];
          if (!col) handled = false;
          else if (close) {
            const j = stack.findLastIndex((e) => e.kind === 'color');
            if (j >= 0) color = stack.splice(j, 1)[0].color;
          } else { stack.push({ kind: 'color', color }); color = col; gradFree = false; }
        }
        if (handled) { i += m[0].length; continue; }
      }
    }
    push(c);
    i += 1;
  }
  grads.forEach((stops, gid) => paint(out, gid, stops));
  return out;
}

function paint(chars, gid, stops) {
  const mine = chars.filter((ch) => ch.grad === gid);
  const idx = mine.filter((ch) => !/\s/.test(ch.c));
  idx.forEach((ch, j) => {
    const t = idx.length > 1 ? j / (idx.length - 1) : 0;
    ch.color = stops === 'rainbow' ? rainbow(t) : mix(stops, t);
  });
  let last = idx.length ? idx[0].color : null;
  for (const ch of mine) { if (/\s/.test(ch.c)) ch.color = last; else last = ch.color; }
}

// ── Colors (OKLab, like lib/mc/web/mctext.py) ──
const toLin = (c) => { c /= 255; return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4; };
const fromLin = (c) => Math.max(0, Math.min(255, Math.round((c <= 0.0031308 ? c * 12.92 : 1.055 * c ** (1 / 2.4) - 0.055) * 255)));
function oklab(h) {
  const [r, g, b] = [1, 3, 5].map((i) => toLin(parseInt(h.slice(i, i + 2), 16)));
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s];
}
function hexFromLab([L, a, b]) {
  const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
  const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
  const s = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3;
  const rgb = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s];
  return '#' + rgb.map((c) => fromLin(c).toString(16).padStart(2, '0')).join('');
}
export function mix(stops, t) {
  if (stops.length === 1) return stops[0];
  t = Math.max(0, Math.min(1, t));
  const seg = t * (stops.length - 1);
  const k = Math.min(Math.floor(seg), stops.length - 2);
  const f = seg - k;
  const a = oklab(stops[k]), b = oklab(stops[k + 1]);
  return hexFromLab(a.map((v, i) => v + (b[i] - v) * f));
}
export function rainbow(t) {
  const h = (t * 330) % 360, x = 1 - Math.abs((h / 60) % 2 - 1);
  const [r, g, b] = [[1, x, 0], [x, 1, 0], [0, 1, x], [0, x, 1], [x, 0, 1], [1, 0, x]][Math.floor(h / 60) % 6];
  return '#' + [r, g, b].map((v) => Math.floor(v * 255).toString(16).padStart(2, '0')).join('');
}
export const plain = (text) => parse(text).map((c) => c.c).join('');
const shade = (hex, f) => '#' + [1, 3, 5].map((i) => Math.floor(parseInt(hex.slice(i, i + 2), 16) * f).toString(16).padStart(2, '0')).join('');

// ── Fonts people like in server names (Minecraft draws these from its Unicode font) ──
const LOWER = 'abcdefghijklmnopqrstuvwxyz';
const SMALL = 'ᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘǫʀꜱᴛᴜᴠᴡxʏᴢ';
export const FONTS = {
  normal: { label: 'Aa', map: (s) => s },
  small: { label: 'ᴀᴀ', map: (s) => [...s].map((c) => { const i = LOWER.indexOf(c.toLowerCase()); return i >= 0 ? [...SMALL][i] : c; }).join('') },
  wide: { label: 'Ａａ', map: (s) => [...s].map((c) => { const o = c.codePointAt(0); return o >= 33 && o <= 126 ? String.fromCodePoint(o + 0xFEE0) : c === ' ' ? '　' : c; }).join('') },
  bubble: { label: 'ⓐⓐ', map: (s) => [...s].map((c) => { const o = c.codePointAt(0); if (o >= 97 && o <= 122) return String.fromCodePoint(0x24D0 + o - 97); if (o >= 65 && o <= 90) return String.fromCodePoint(0x24B6 + o - 65); return c; }).join('') },
};
const SMALL_BACK = Object.fromEntries([...SMALL].map((c, i) => [c, LOWER[i].toUpperCase()]));

// ── The dot font ──
let FONT = null;
const EXTRA = {
  ':': '.....|.....|..#..|.....|.....|..#..|.....|.....', ',': '.....|.....|.....|.....|.....|..#..|..#..|.#...',
  '/': '....#|....#|...#.|..#..|.#...|#....|#....|.....', '?': '.###.|#...#|....#|..##.|..#..|.....|..#..|.....',
  '(': '...#.|..#..|.#...|.#...|.#...|..#..|...#.|.....', ')': '.#...|..#..|...#.|...#.|...#.|..#..|.#...|.....',
  '+': '.....|..#..|..#..|#####|..#..|..#..|.....|.....', '%': '#...#|...#.|..#..|..#..|.#...|#...#|.....|.....',
  '#': '.#.#.|#####|.#.#.|.#.#.|#####|.#.#.|.....|.....', '@': '.###.|#...#|#.###|#.#.#|#.###|#....|.###.|.....',
  '*': '.....|#.#.#|.###.|#####|.###.|#.#.#|.....|.....', '=': '.....|.....|#####|.....|#####|.....|.....|.....',
  '<': '...#.|..#..|.#...|#....|.#...|..#..|...#.|.....', '>': '.#...|..#..|...#.|....#|...#.|..#..|.#...|.....',
  '[': '.###.|.#...|.#...|.#...|.#...|.#...|.###.|.....', ']': '.###.|...#.|...#.|...#.|...#.|...#.|.###.|.....',
  '_': '.....|.....|.....|.....|.....|.....|.....|#####', '"': '.#.#.|.#.#.|.....|.....|.....|.....|.....|.....',
  ';': '.....|.....|..#..|.....|.....|..#..|..#..|.#...', '|': '..#..|..#..|..#..|..#..|..#..|..#..|..#..|.....',
  '·': '.....|.....|.....|..#..|.....|.....|.....|.....', '•': '.....|.....|.###.|.###.|.###.|.....|.....|.....',
  '●': '.....|.###.|#####|#####|#####|.###.|.....|.....', '♥': '.....|.#.#.|#####|#####|.###.|..#..|.....|.....',
  '❤': '.....|.#.#.|#####|#####|.###.|..#..|.....|.....', '★': '..#..|..#..|#####|.###.|.#.#.|#...#|.....|.....',
  '→': '.....|..#..|...#.|#####|...#.|..#..|.....|.....', '⚔': '#...#|.#.#.|..#..|.#.#.|#...#|.....|.....|.....',
  '☠': '.###.|#.#.#|#####|.###.|.#.#.|.....|.....|.....', '⌚': '.###.|#.#.#|#.#.#|#..##|#...#|.###.|.....|.....',
  '⛏': '.###.|#.#.#|..#..|..#..|..#..|..#..|.....|.....', '✦': '..#..|..#..|.###.|#####|.###.|..#..|..#..|.....',
  '✧': '..#..|.#.#.|#...#|.#.#.|..#..|.....|.....|.....', '◆': '..#..|.###.|#####|.###.|..#..|.....|.....|.....',
  '⛃': '.###.|#...#|.###.|#...#|.###.|.....|.....|.....', '≈': '.....|.#..#|#.##.|.....|.#..#|#.##.|.....|.....',
  '$': '..#..|.####|#.#..|.###.|..#.#|####.|..#..|.....', '&': '.##..|#..#.|.##..|.#..#|#.##.|#..#.|.##.#|.....',
  '~': '.....|.....|.#..#|#.##.|.....|.....|.....|.....', '^': '..#..|.#.#.|#...#|.....|.....|.....|.....|.....',
  '✸': '#.#.#|.###.|#####|.###.|#.#.#|.....|.....|.....', '⚖': '..#..|#####|#.#.#|..#..|.###.|.....|.....|.....',
  '⚘': '.#.#.|..#..|..#..|.##..|..#..|.....|.....|.....', '⤴': '..#..|.###.|#.#.#|..#..|###..|.....|.....|.....',
  '➹': '...##|....#|...#.|..#..|.#...|#....|.....|.....',
};

export async function loadFont() {
  if (FONT) return FONT;
  const map = new Map();
  try {
    const text = await (await fetch('/dotfont.txt')).text();
    const lines = text.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const m = /^= (.)$/u.exec(lines[i]);
      if (m) { map.set(m[1], glyph(lines.slice(i + 1, i + 9))); i += 8; }
    }
  } catch { /* the fallback font draws it */ }
  for (const [c, rows] of Object.entries(EXTRA)) if (rows && !map.has(c)) map.set(c, glyph(rows.split('|')));
  FONT = map;
  return map;
}

function glyph(rows) {
  let lo = 5, hi = -1;
  rows.forEach((r) => [...r].forEach((ch, x) => { if (ch === '#') { lo = Math.min(lo, x); hi = Math.max(hi, x); } }));
  if (hi < 0) return { w: 3, px: [] };
  const px = [];
  rows.forEach((r, y) => [...r].forEach((ch, x) => { if (ch === '#') px.push([x - lo, y]); }));
  return { w: hi - lo + 1, px };
}

// How wide a line is, in Minecraft pixels
export function measure(chars) {
  let w = 0;
  for (const ch of chars) w += advance(ch);
  return w;
}
function advance(ch) {
  const g = FONT?.get(ch.c) ?? FONT?.get(SMALL_BACK[ch.c]);
  let w = ch.c === ' ' ? 4 : g ? g.w + 1 : 6;
  if (ch.st.has('b')) w += 1;
  return w;
}

// Draws characters at (x, y) in Minecraft pixels, s screen pixels each; with Minecraft's shadow
export function draw(ctx, chars, x, y, s, { shadow = true, base = '#ffffff' } = {}) {
  const pass = (dark) => {
    let cx = x;
    for (const ch of chars) {
      let col = ch.color || base;
      if (dark) col = shade(col, 0.25);
      const off = dark ? 1 : 0;
      let c = ch.c;
      if (ch.st.has('k') && c !== ' ') { const keys = [...FONT.keys()].filter((k) => /[A-Za-z0-9]/.test(k)); c = keys[Math.floor(Math.random() * keys.length)]; }
      const small = SMALL_BACK[c];
      const g = FONT.get(c) ?? (small ? FONT.get(small) : null);
      ctx.fillStyle = col;
      if (g) {
        const rows = small ? [0, 2, 3, 5, 6] : null;
        for (const [px, py] of g.px) {
          let yy = py;
          if (rows) { const k = rows.indexOf(py); if (k < 0) continue; yy = k + 2; }
          const ital = ch.st.has('i') ? Math.floor((7 - yy) / 4) : 0;
          ctx.fillRect((cx + px + ital + off) * s, (y + yy + off) * s, s, s);
          if (ch.st.has('b')) ctx.fillRect((cx + px + ital + 1 + off) * s, (y + yy + off) * s, s, s);
        }
      } else if (c !== ' ') {
        ctx.font = `${7 * s}px ui-monospace, Menlo, monospace`;
        ctx.textBaseline = 'alphabetic';
        ctx.fillText(c, (cx + off) * s, (y + 7 + off) * s);
      }
      const w = advance(ch);
      if (ch.st.has('u')) ctx.fillRect((cx + off - 1) * s, (y + 8 + off) * s, (w + 1) * s, s);
      if (ch.st.has('s')) ctx.fillRect((cx + off - 1) * s, (y + 3.5 + off) * s, (w + 1) * s, s);
      cx += w;
    }
  };
  if (shadow) pass(true);
  pass(false);
}

function fit(canvas, w, h) {
  const dpr = window.devicePixelRatio || 1;
  canvas.width = Math.round(w * dpr);
  canvas.height = Math.round(h * dpr);
  canvas.style.width = w + 'px';
  canvas.style.height = h + 'px';
  const ctx = canvas.getContext('2d');
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.imageSmoothingEnabled = false;
  return ctx;
}

// ── The server list entry, as the multiplayer screen shows it ──
export async function serverEntry(canvas, { icon, name, motd1, motd2, online = 0, max = 20, scale = 2 }) {
  await loadFont();
  const s = scale, W = 305, H = 36;
  const ctx = fit(canvas, W * s, H * s);
  ctx.fillStyle = 'rgba(0,0,0,0.55)';
  ctx.fillRect(0, 0, W * s, H * s);
  ctx.strokeStyle = 'rgba(160,160,160,0.9)';
  ctx.lineWidth = s;
  ctx.strokeRect(s / 2, s / 2, W * s - s, H * s - s);
  if (icon) ctx.drawImage(icon, 2 * s, 2 * s, 32 * s, 32 * s);
  else lotusIcon(ctx, 2 * s, 2 * s, 32 * s);
  draw(ctx, parse(name), 37, 3, s);
  const l1 = parse(motd1), l2 = parse(motd2);
  draw(ctx, l1, 37, 14, s, { base: '#808080' });
  draw(ctx, l2, 37, 24, s, { base: '#808080' });
  const count = parse(`&7${online}&8/&7${max}`);
  const cw = measure(count);
  draw(ctx, count, W - 16 - cw, 3, s);
  // the ping: five bars, all green
  for (let i = 0; i < 5; i++) {
    const bh = 2 + i * 1.5;
    ctx.fillStyle = '#00aa00';
    ctx.fillRect((W - 12 + i * 2) * s, (10 - bh) * s, s, bh * s);
  }
  return Math.max(measure(l1), measure(l2));
}

// The default server icon: a lotus on a pond, 16 × 16 pixels (Lotus' own, in Minecraft's pixel style)
const ICON = [
  'wwvwwwwwwwwwvwww', 'wwwwwwwwwwwwwwww', 'wwwwwwwppwwwwwww', 'wwwwwwpPPpwwwvww', 'wvwpwwpPPpwwpwww', 'wwwppwpPPpwppwww',
  'wwwpPpPPPPpPpwww', 'wwwwpPPPPPPpwwww', 'wwpwpPPyyPPpwpww', 'wwpPpPPyyPPpPpww', 'wwwpPPPPPPPPpwww', 'wGGGGgGGGGgGGGGw',
  'wwGGGGGGGGGGGGww', 'wvwwgGGGGGGgwwww', 'wwwwwwwwwwwwwvww', 'wwwwvwwwwwwwwwww',
];
const ICON_COLORS = { w: '#123f45', v: '#1d5a5f', p: '#e88aae', P: '#f8b8d0', y: '#f5d39b', G: '#7fae4a', g: '#5b8a32' };
export function lotusIcon(ctx, x, y, size) {
  const p = size / 16;
  ICON.forEach((row, j) => [...row].forEach((c, i) => {
    ctx.fillStyle = ICON_COLORS[c];
    ctx.fillRect(x + Math.floor(i * p), y + Math.floor(j * p), Math.ceil(p), Math.ceil(p));
  }));
}

// ── The scoreboard at the side of the screen ──
export async function sidebar(canvas, { title, lines, fill = {}, scale = 2, page = 0 }) {
  await loadFont();
  const s = scale;
  const sub = (t) => t.replace(/\{online\}/g, fill.online ?? '3').replace(/\{max\}/g, fill.max ?? '20')
    .replace(/\{mine:([a-z]+)\}/g, (_, k) => fill.mine?.[k] ?? '0').replace(/\{player\}/g, fill.player ?? 'Steve')
    .replace(/\{money\}/g, fill.money ?? '1’250').replace(/\{ping\}/g, '24').replace(/\{world\}/g, 'world');
  const rows = [];
  // top lists that take turns: the page of now
  const flat = [];
  for (const l of lines) {
    if (l && typeof l === 'object' && Array.isArray(l.rotate)) flat.push(...(l.rotate[page % l.rotate.length] || []));
    else flat.push(l);
  }
  for (const l of flat) {
    if (l === '{countdown}') { if (fill.countdown) rows.push(parse(fill.countdown)); continue; }
    rows.push(parse(sub(l)));
  }
  const t = parse(title);
  const w = Math.max(measure(t), ...rows.map(measure), 40) + 6;
  const lh = 9, H = (rows.length + 1) * lh + 2;
  const ctx = fit(canvas, w * s, H * s);
  ctx.fillStyle = 'rgba(0,0,0,0.42)';
  ctx.fillRect(0, 0, w * s, (lh + 1) * s);
  ctx.fillStyle = 'rgba(0,0,0,0.3)';
  ctx.fillRect(0, (lh + 1) * s, w * s, (H - lh - 1) * s);
  draw(ctx, t, Math.floor((w - measure(t)) / 2), 1, s);
  rows.forEach((r, i) => draw(ctx, r, 2, (i + 1) * lh + 2, s));
}

// ── A title in the middle of the screen ──
export async function titleScreen(canvas, { title, subtitle, width = 520, height = 260 }) {
  await loadFont();
  const ctx = fit(canvas, width, height);
  const g = ctx.createLinearGradient(0, 0, 0, height);
  g.addColorStop(0, '#79a7ff');
  g.addColorStop(0.62, '#b9d2ff');
  g.addColorStop(0.62, '#6fb446');
  g.addColorStop(0.7, '#5d9c3a');
  g.addColorStop(0.7, '#8b5a2b');
  g.addColorStop(1, '#6d4520');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, width, height);
  ctx.fillStyle = 'rgba(0,0,0,0.25)';
  ctx.fillRect(0, 0, width, height);
  const t = parse(title), st = parse(subtitle || '');
  const big = Math.max(2, Math.min(5, Math.floor((width - 40) / Math.max(1, measure(t)))));
  draw(ctx, t, Math.round((width / big - measure(t)) / 2), Math.round(height * 0.3 / big), big);
  if (subtitle) {
    const sm = Math.max(1, Math.min(3, Math.floor(big / 2) + 1));
    draw(ctx, st, Math.round((width / sm - measure(st)) / 2), Math.round((height * 0.3 + 12 * big) / sm), sm);
  }
}

// ── Little pixel text for anywhere (a label in the dot font) ──
export async function pixelText(canvas, text, { scale = 3, color = '#ffffff', shadow = false } = {}) {
  await loadFont();
  const chars = parse(text).map((c) => ({ ...c, color: c.color || color }));
  const ctx = fit(canvas, (measure(chars) + 1) * scale, 9 * scale);
  draw(ctx, chars, 0, 0, scale, { shadow });
}

// Characters → HTML spans (for lists and inputs' previews), safe: text nodes only
export function spans(text, base) {
  const frag = document.createDocumentFragment();
  let cur = null, key = '';
  for (const ch of parse(text)) {
    const k = (ch.color || '') + [...ch.st].sort().join('');
    if (!cur || k !== key) {
      cur = document.createElement('span');
      if (ch.color || base) cur.style.color = ch.color || base;
      if (ch.st.has('b')) cur.style.fontWeight = '700';
      if (ch.st.has('i')) cur.style.fontStyle = 'italic';
      const deco = [ch.st.has('u') && 'underline', ch.st.has('s') && 'line-through'].filter(Boolean).join(' ');
      if (deco) cur.style.textDecoration = deco;
      frag.append(cur);
      key = k;
    }
    cur.textContent += ch.c;
  }
  return frag;
}

// § codes (what the server sends) → the markup
export function fromLegacy(s) {
  return String(s ?? '').replace(/\\/g, '\\\\').replace(/&/g, '\\&').replace(/</g, '\\<')
    .replace(/§x((?:§[0-9a-fA-F]){6})/g, (_, h) => '&#' + h.replace(/§/g, '').toLowerCase())
    .replace(/§([0-9a-fk-orA-FK-OR])/g, (_, c) => '&' + c.toLowerCase());
}
