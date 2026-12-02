// Look: how the server shows in everyone's multiplayer list – its icon and two lines of description, with
// colors, gradients, styles and fonts, previewed the way Minecraft draws them.
import { h, clear, icon, toast, debounce, toggle, segmented } from '../ui.js';
import { serverEntry, parse, measure, loadFont, COLORS, FONTS, mix, pixelText, lotusIcon, titleScreen } from '../text.js';

const GRADS = [
  ['Lotus', null], ['Sunset', ['#ff6b6b', '#ffd27a']], ['Ocean', ['#4facfe', '#00f2fe']], ['Mint', ['#43e97b', '#38f9d7']],
  ['Candy', ['#ff8ab4', '#a18cd1']], ['Fire', ['#f83600', '#f9d423']], ['Ice', ['#e0f7ff', '#7fb8ff']], ['Night', ['#6a11cb', '#2575fc']],
];
const WIDTH = 268;   // the room for the description in the server list, in Minecraft pixels

export async function mount(root, ctx) {
  await loadFont();
  const d = await ctx.api('/look');
  const css = getComputedStyle(document.documentElement);
  const theme = (v) => '#' + css.getPropertyValue(v).trim().split(/\s+/).map((x) => (+x).toString(16).padStart(2, '0')).join('');
  GRADS[0][1] = [theme('--logo'), theme('--salute')];

  let iconImg = null, active = null, dirty = false;
  const canvas = h('canvas', { 'aria-label': 'How the server looks in the multiplayer list' });
  const l1 = h('input.input.motd-input', { value: d.motd, maxLength: 400, 'aria-label': 'First line', spellcheck: false });
  const l2 = h('input.input.motd-input', { value: d.motd2, maxLength: 400, 'aria-label': 'Second line', spellcheck: false });
  active = l1;
  const w1 = h('span.faint'), w2 = h('span.faint');
  const saveBtn = h('button.btn.primary', { type: 'button', on: { click: save } }, icon('check', 18), 'Save');

  const draw = debounce(async () => {
    await serverEntry(canvas, { icon: iconImg, name: d.name, motd1: l1.value, motd2: l2.value, online: ctx.status?.players ?? 0, max: ctx.status?.max ?? d.max });
    for (const [inp, out] of [[l1, w1], [l2, w2]]) {
      const w = measure(parse(inp.value));
      out.textContent = w > WIDTH ? `${w - WIDTH} px too wide – Minecraft cuts it` : '';
      out.style.color = w > WIDTH ? 'rgb(var(--salute))' : '';
    }
  }, 60);
  for (const i of [l1, l2]) {
    i.addEventListener('focus', () => { active = i; });
    i.addEventListener('input', () => { dirty = true; draw(); });
  }

  // ── Changing the text: the selection, or the whole line ──
  function edit(fn) {
    const i = active, s = i.selectionStart, e = i.selectionEnd;
    const all = s === e;
    const a = all ? 0 : s, b = all ? i.value.length : e;
    const mid = fn(i.value.slice(a, b));
    i.value = i.value.slice(0, a) + mid + i.value.slice(b);
    i.focus();
    i.setSelectionRange(a, a + mid.length);
    dirty = true; draw();
  }
  const strip = (t) => t.replace(/<\/?[a-zA-Z_#][a-zA-Z0-9_#:]*>/g, '').replace(/[&§]#[0-9a-fA-F]{6}/g, '').replace(/[&§][0-9a-fk-orA-FK-OR]/g, '');
  const wrap = (open, close) => (t) => `${open}${t}${close}`;
  // a font changes the letters only – not the codes and tags around them
  const font = (f) => (t) => t.replace(/(<[^>]*>|[&§]#[0-9a-fA-F]{6}|[&§][0-9a-fk-orA-FK-OR]|\\.)|([^<&§\\]+)/g, (m, keep, txt) => keep || FONTS[f].map(txt));
  function center() {
    const i = active;
    const raw = i.value.replace(/^\s+/, '');
    const w = measure(parse(raw));
    const pad = Math.max(0, Math.round((WIDTH - w) / 2 / 4));
    i.value = ' '.repeat(pad) + raw;
    dirty = true; draw();
  }

  const swatches = Object.values(COLORS).map((c) => h('button.swatch', { type: 'button', title: c, 'aria-label': 'Color ' + c, style: { background: c }, on: { click: () => edit(wrap(`<${c}>`, `</${c}>`)) } }));
  const custom = h('input', { type: 'color', value: '#ff8ab4', 'aria-label': 'Any color', title: 'Any color', style: { width: '34px', height: '30px', border: '0', background: 'none', padding: '0' }, on: { change: () => edit(wrap(`<${custom.value}>`, `</${custom.value}>`)) } });
  const grads = GRADS.map(([name, stops]) => h('button.grad-btn', { type: 'button', title: name, 'aria-label': name + ' gradient', style: { background: `linear-gradient(90deg, ${stops.join(', ')})` },
    on: { click: () => edit((t) => `<gradient:${stops.join(':')}>${strip(t)}</gradient>`) } }));
  grads.push(h('button.grad-btn', { type: 'button', title: 'Rainbow', 'aria-label': 'Rainbow', style: { background: 'linear-gradient(90deg,#f00,#fc0,#0f6,#0cf,#60f,#f0c)' }, on: { click: () => edit((t) => `<rainbow>${strip(t)}</rainbow>`) } }));
  const tb = (ic, label, fn) => h('button.icon-btn', { type: 'button', title: label, 'aria-label': label, on: { click: fn } }, icon(ic, 18));
  const fonts = Object.entries(FONTS).map(([k, f]) => h('button.btn.small.ghost', { type: 'button', title: { normal: 'Normal letters', small: 'Small capitals', wide: 'Wide letters', bubble: 'Letters in circles' }[k], text: f.label,
    on: { click: () => edit(k === 'normal' ? (t) => t : font(k)) } }));

  const toolbar = h('div.stack',
    h('div.toolbar', swatches, custom),
    h('div.toolbar', grads, h('span.sep'),
      tb('bold', 'Bold', () => edit(wrap('<b>', '</b>'))), tb('italic', 'Italic', () => edit(wrap('<i>', '</i>'))),
      tb('underline', 'Underlined', () => edit(wrap('<u>', '</u>'))), tb('strike', 'Struck through', () => edit(wrap('<s>', '</s>'))),
      tb('shuffle', 'Changing letters (obfuscated)', () => edit(wrap('<obf>', '</obf>'))), h('span.sep'),
      tb('align', 'Center the line', center), tb('x', 'Plain text again', () => edit(strip))),
    h('div.toolbar', h('span.muted', { style: { fontSize: '13px', marginRight: '4px' }, text: 'Letters' }), fonts));

  // ── The icon: any picture, its middle square, 64 × 64 ──
  const iconBox = h('div.icon-drop', { role: 'button', tabIndex: 0, title: 'Drop a picture, or click to pick one', 'aria-label': 'Server icon' });
  const pick = h('input', { type: 'file', accept: 'image/*', hidden: true, on: { change: () => pick.files[0] && takeImage(pick.files[0]) } });
  iconBox.addEventListener('click', () => pick.click());
  iconBox.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); pick.click(); } });
  iconBox.addEventListener('dragover', (e) => e.preventDefault());
  iconBox.addEventListener('drop', (e) => { e.preventDefault(); const f = e.dataTransfer.files[0]; if (f) takeImage(f); });

  function showIcon() {
    clear(iconBox);
    const c = h('canvas', { width: 64, height: 64 });
    const g = c.getContext('2d');
    g.imageSmoothingEnabled = false;
    if (iconImg) g.drawImage(iconImg, 0, 0, 64, 64); else lotusIcon(g, 0, 0, 64);
    iconBox.append(c);
  }
  async function takeImage(f) {
    const url = URL.createObjectURL(f);
    const img = new Image();
    img.onload = async () => {
      const s = Math.min(img.width, img.height);
      const c = document.createElement('canvas');
      c.width = c.height = 64;
      const g = c.getContext('2d');
      g.imageSmoothingQuality = 'high';
      g.drawImage(img, (img.width - s) / 2, (img.height - s) / 2, s, s, 0, 0, 64, 64);
      URL.revokeObjectURL(url);
      await putIcon(c);
    };
    img.onerror = () => toast('That picture could not be read', 'err');
    img.src = url;
  }
  async function putIcon(c) {
    const blob = await new Promise((r) => c.toBlob(r, 'image/png'));
    try {
      const r = await ctx.api('/icon', { method: 'PUT', body: blob, raw: true });
      iconImg = await loadImg(c.toDataURL());
      showIcon(); draw(); ctx.iconChanged?.();
      toast(r.live ? 'Icon saved – the server list shows it now' : 'Icon saved – it shows after a restart');
    } catch { toast('The icon was not saved', 'err'); }
  }
  async function madeIcon() {
    // a letter of the dot font on the theme's gradient
    const c = document.createElement('canvas');
    c.width = c.height = 64;
    const g = c.getContext('2d');
    const [a, b] = GRADS[0][1];
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) { g.fillStyle = mix([a, b], (x + y) / 30); g.fillRect(x * 4, y * 4, 4, 4); }
    const t = document.createElement('canvas');
    await pixelText(t, (d.name || 'L').replace(/[^A-Za-z0-9]/g, '').slice(0, 1).toUpperCase() || 'L', { scale: 6, color: '#ffffff', shadow: true });
    g.imageSmoothingEnabled = false;
    g.drawImage(t, 0, 0, t.width, t.height, (64 - t.width / devicePixelRatio) / 2 + 3, 9, t.width / devicePixelRatio, t.height / devicePixelRatio);
    await putIcon(c);
  }

  async function save() {
    try {
      const r = await ctx.api('/look', { method: 'POST', body: { motd: l1.value, motd2: l2.value } });
      dirty = false;
      toast(r.live ? 'Saved – the server list shows it now' : 'Saved – it shows after the next restart');
    } catch { toast('It was not saved', 'err'); }
  }

  root.append(h('div.page-head', h('h1', icon('palette', 26), 'Look'), h('div.grow'), saveBtn),
    h('div.stack',
      h('div.entry-box', canvas),
      h('div.cols-2',
        h('div.card.stack', h('div.card-head', icon('text', 17), 'Description'),
          h('div.field', l1, w1), h('div.field', l2, w2), toolbar,
          !d.plugin ? h('p.faint', { style: { fontSize: '13px' }, text: 'Vanilla shows only Minecraft’s 16 colors here – gradients come out as the nearest of them. Paper with the Lotus plugin shows every color.' }) : null),
        h('div.card.stack', h('div.card-head', icon('image', 17), 'Icon'),
          h('div.row', { style: { alignItems: 'flex-start', gap: '18px' } }, iconBox, pick,
            h('div.stack', h('p.muted', { text: 'Drop any picture – its middle square becomes the 64 × 64 icon.' }),
              h('div.row', h('button.btn.small', { type: 'button', on: { click: madeIcon } }, icon('wand', 16), 'Make one'),
                h('button.btn.small.ghost', { type: 'button', on: { click: async () => {
                  await ctx.api('/icon', { method: 'DELETE' }); iconImg = null; showIcon(); draw(); ctx.iconChanged?.(); toast('Icon removed');
                } } }, icon('trash', 16), 'Remove'))))))));

  // ── The welcome: what a player sees when joining ──
  const W = d.welcome || {};
  let who = 'back';
  const wScr = h('canvas');
  const wIn = (key, ph) => h('input.input', { value: W[key] || '', maxLength: 200, placeholder: ph, 'aria-label': key, spellcheck: false,
    on: { input: (e) => { W[key] = e.target.value; drawWelcome(); saveWelcome(); } } });
  const wTitle = wIn('title', 'Welcome, {player}!'), wSub = wIn('subtitle', 'Have fun on {server}');
  const wFirstTitle = wIn('first-title', 'Welcome to {server}!'), wFirstSub = wIn('first-subtitle', 'Nice to have you here');
  const wChat = wIn('chat', 'A line in the chat');
  const fillIn = (t) => String(t || '').replace(/\{player\}/g, 'Steve').replace(/\{server\}/g, d.name || 'the server').replace(/\{online\}/g, '3').replace(/\{max\}/g, d.max || '20').replace(/\{money\}/g, '1’250 ⛃').replace(/\{world\}/g, 'world');
  const drawWelcome = debounce(() => {
    const first = who === 'first';
    titleScreen(wScr, { title: fillIn(first ? W['first-title'] : W.title), subtitle: fillIn(first ? W['first-subtitle'] : W.subtitle), width: Math.min(620, wScr.parentElement?.clientWidth || 520), height: 230 });
  }, 80);
  const saveWelcome = debounce(async () => {
    try { await ctx.api('/look', { method: 'POST', body: { welcome: W } }); } catch { toast('The welcome was not saved', 'err'); }
  }, 600);
  let backBox = null, firstBox = null;
  const welcome = h('div.card.stack', { style: { marginTop: '16px' } },
    h('div.card-head', icon('smile', 17), 'Welcome', h('span.grow'), h('span.muted', { text: 'When someone joins' }),
      toggle(W.on !== 'off', (x) => { W.on = x ? 'on' : 'off'; saveWelcome(); toast(x ? 'Players are greeted' : 'No welcome'); }, 'Welcome')),
    h('div.cols-2',
      h('div.stack',
        segmented([{ value: 'back', label: 'Someone who was here before', icon: 'users' }, { value: 'first', label: 'Someone new', icon: 'star' }], who,
          (v) => { who = v; firstBox.hidden = v !== 'first'; backBox.hidden = v === 'first'; drawWelcome(); }, { label: 'Who' }),
        h('div.stack', { ref: (el) => { backBox = el; } }, h('div.field', h('label', { text: 'Big text' }), wTitle), h('div.field', h('label', { text: 'Under it' }), wSub)),
        h('div.stack', { hidden: true, ref: (el) => { firstBox = el; } }, h('div.field', h('label', { text: 'Big text, the first time' }), wFirstTitle), h('div.field', h('label', { text: 'Under it' }), wFirstSub)),
        h('div.field', h('label', { text: 'A line in the chat – for everyone who joins' }), wChat),
        h('div.row.between', h('span', { text: 'A sound' }), toggle(W.sound !== 'off', (x) => { W.sound = x ? 'on' : 'off'; saveWelcome(); }, 'Sound')),
        h('p.faint', { style: { fontSize: '13px' }, text: '{player}, {server}, {online} and {money} are filled in. Colors like above: &a, <gradient:#ff8ab4:#ffd27a>…</gradient>' + (d.plugin ? '' : ' – the Lotus plugin shows it, on Paper servers.') })),
      h('div.title-box', wScr)));
  root.append(welcome);
  requestAnimationFrame(drawWelcome);

  if (d.icon) { try { iconImg = await loadImg(`/api/servers/${encodeURIComponent(ctx.sid)}/icon?t=${Date.now()}`); } catch { iconImg = null; } }
  showIcon(); draw();
  const warn = (e) => { if (dirty) { e.preventDefault(); e.returnValue = ''; } };
  window.addEventListener('beforeunload', warn);
  return () => { window.removeEventListener('beforeunload', warn); if (dirty) save(); };
}

function loadImg(src) {
  return new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = src; });
}
