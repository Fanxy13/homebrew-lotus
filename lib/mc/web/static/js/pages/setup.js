// Setup: a new server, step by step – or straight from a preset, or quickly with the rest left for later.
// What you pick becomes the server's lotus.txt; presets are files in that same format (data/minecraft/README.md).
import { h, clear, icon, mark, head, toast, toggle, slider, api, copy, debounce } from '../ui.js';
import { serverEntry, loadFont, mix } from '../text.js';

const STEPS = ['start', 'server', 'world', 'players', 'look', 'sky', 'extras', 'finish'];
const FINISH = STEPS.indexOf('finish');
const TYPES = [
  { value: 'paper', label: 'Paper', icon: 'bolt', about: 'Fast, runs plugins – the map, the board and titles of Lotus need it' },
  { value: 'vanilla', label: 'Vanilla', icon: 'cube', about: 'Mojang’s own server, nothing added' },
  { value: 'fabric', label: 'Fabric', icon: 'layers', about: 'Runs mods – friends need the same mods' },
];
const MODES = [
  { value: 'survival', label: 'Survival', icon: 'heart', about: 'Gather, build, survive' }, { value: 'creative', label: 'Creative', icon: 'cube', about: 'Every block, no danger' },
  { value: 'adventure', label: 'Adventure', icon: 'compass', about: 'Play maps others built' }, { value: 'spectator', label: 'Spectator', icon: 'eye', about: 'Fly through and watch' },
];
const DIFF = [
  { value: 'peaceful', label: 'Peaceful', icon: 'leaf', about: 'No monsters' }, { value: 'easy', label: 'Easy', icon: 'smile', about: 'A gentle start' },
  { value: 'normal', label: 'Normal', icon: 'sword', about: 'How it is meant' }, { value: 'hard', label: 'Hard', icon: 'skull', about: 'For the brave' },
];
const PRESET_ICON = { grass: 'leaf', creative: 'cube', hardcore: 'skull', pvp: 'sword', friends: 'users', skyblock: 'cloud', minigames: 'star', peaceful: 'leaf', build: 'cube' };

// lotus.txt → {section: [[key, value]…]}
export function parseTxt(t) {
  const out = {}; let cur = null;
  for (const raw of String(t || '').split('\n')) {
    const l = raw.trim();
    if (!l || l.startsWith('#')) continue;
    const m = /^\[([A-Za-z0-9_-]+)\]$/.exec(l);
    if (m) { cur = m[1].toLowerCase(); out[cur] ||= []; continue; }
    if (!cur || !l.includes('=')) continue;
    const i = l.indexOf('=');
    out[cur].push([l.slice(0, i).trim().toLowerCase(), l.slice(i + 1).replace(/\s+#(?![0-9a-fA-F]{6}\b).*$/, '').trim()]);
  }
  return out;
}
const get = (p, s, k, d) => { const r = (p[s] || []).filter((x) => x[0] === k); return r.length ? r[r.length - 1][1] : d; };
const yes = (v) => /^(on|yes|true|1)$/i.test(String(v || ''));

export function open({ first, done, cancel }) {
  const W = {
    preset: null, extra: {}, name: '', type: 'paper', version: '', memory: 4, gamemode: 'survival', difficulty: 'easy',
    worldType: 'normal', seed: '', hardcore: false, pvp: true, maxPlayers: 10, whitelist: false, wl: [], ops: [],
    motd: '<gradient:#ff8ab4:#ffd27a>A Lotus server</gradient>', motd2: '&7Come and play', icon: null, plugins: [],
    board: true, daily: false, dailyTime: '04:00', eula: false, start: true,
    island: true, design: 'lotus-pond', elytra: true, eco: true, dupes: true,
  };
  let step = 0, quick = false, presets = [], versions = {}, info = null, job = null, java = null;
  const root = h('div.setup', { role: 'dialog', 'aria-modal': 'true', 'aria-label': 'New server' });
  const dots = h('div.steps', { 'aria-hidden': 'true' });
  const body = h('div.setup-body');
  const back = h('button.btn.ghost', { type: 'button', on: { click: () => go(quick && step === FINISH ? 0 : step - 1) } }, icon('left', 18), 'Back');
  const next = h('button.btn.primary.big', { type: 'button' });
  const foot = h('div.setup-foot', back, next);
  root.append(h('div.setup-top', mark(30), h('span.s-title', { text: 'New server' }), h('span.grow'), dots,
    first ? null : h('button.icon-btn', { type: 'button', 'aria-label': 'Close', on: { click: () => cancel() } }, icon('x', 20))), body, foot);
  document.body.append(root);
  const theme = () => { const c = getComputedStyle(document.documentElement); const x = (v) => '#' + c.getPropertyValue(v).trim().split(/\s+/).map((n) => (+n).toString(16).padStart(2, '0')).join(''); return [x('--logo'), x('--salute'), x('--key')]; };

  api('/api/info').then((i) => { info = i; });
  api('/api/presets').then((d) => { presets = d.presets; if (step === 0) draw(); }).catch(() => {});

  function applyPreset(p) {
    W.preset = p ? p.id : null;
    const t = parseTxt(p ? p.text : '');
    W.extra = t;
    W.type = get(t, 'server', 'type', W.type);
    W.memory = parseInt(get(t, 'server', 'memory', W.memory + 'G'), 10) || W.memory;
    W.gamemode = get(t, 'world', 'gamemode', W.gamemode);
    W.difficulty = get(t, 'world', 'difficulty', W.difficulty);
    W.worldType = get(t, 'world', 'world-type', W.worldType);
    W.hardcore = yes(get(t, 'world', 'hardcore', W.hardcore ? 'on' : 'off'));
    W.pvp = yes(get(t, 'world', 'pvp', W.pvp ? 'on' : 'off'));
    W.maxPlayers = +get(t, 'world', 'max-players', W.maxPlayers);
    W.whitelist = yes(get(t, 'world', 'whitelist', W.whitelist ? 'on' : 'off'));
    W.motd = get(t, 'look', 'motd', W.motd);
    W.motd2 = get(t, 'look', 'motd2', W.motd2);
    W.plugins = (get(t, 'plugins', 'install', '') || '').split(/[,\s]+/).filter(Boolean);
    W.board = yes(get(t, 'leaderboard', 'show', 'on'));
    const r = get(t, 'schedule', 'restart', 'off');
    W.daily = /^\d{1,2}:\d{2}$/.test(r); if (W.daily) W.dailyTime = r;
    W.island = yes(get(t, 'island', 'on', W.island ? 'on' : 'off'));
    W.design = get(t, 'island', 'design', W.design);
    W.elytra = yes(get(t, 'island', 'elytra', W.elytra ? 'on' : 'off'));
    W.eco = yes(get(t, 'economy', 'on', W.eco ? 'on' : 'off'));
    W.dupes = yes(get(t, 'economy', 'allow-dupes', W.dupes ? 'on' : 'off'));
  }

  function text() {
    const L = [];
    const sec = (name, rows) => { const r = rows.filter((x) => x && x[1] !== '' && x[1] != null); if (r.length) L.push(`[${name}]`, ...r.map(([k, v]) => `${k} = ${v}`), ''); };
    const extra = (s, skip) => (W.extra[s] || []).filter(([k]) => !skip.includes(k));
    sec('server', [['name', W.name], ['type', W.type], ['version', W.version], ['memory', W.memory + 'G'], ...extra('server', ['name', 'type', 'version', 'memory'])]);
    sec('world', [['gamemode', W.gamemode], ['difficulty', W.difficulty], ['hardcore', W.hardcore ? 'on' : 'off'], ['pvp', W.pvp ? 'on' : 'off'],
      ['max-players', W.maxPlayers], ['whitelist', W.whitelist ? 'on' : 'off'], ['world-type', W.worldType], ['seed', W.seed],
      ...extra('world', ['gamemode', 'difficulty', 'hardcore', 'pvp', 'max-players', 'whitelist', 'world-type', 'seed'])]);
    sec('look', [['motd', W.motd], ['motd2', W.motd2]]);
    sec('players', [['whitelist', W.wl.join(', ')], ['ops', W.ops.join(', ')]]);
    if (W.type !== 'vanilla') sec('plugins', [['install', W.plugins.join(', ')]]);
    const lb = extra('leaderboard', ['show']);
    sec('leaderboard', [['show', W.board ? 'on' : 'off'], ...lb]);
    sec('schedule', [['restart', W.daily ? W.dailyTime : 'off'], ...extra('schedule', ['restart'])]);
    if (W.type === 'paper' && !quick) {
      sec('economy', [['on', W.eco ? 'on' : 'off'], ['allow-dupes', W.dupes ? 'on' : 'off'], ...extra('economy', ['on', 'allow-dupes'])]);
      sec('island', [['on', W.island ? 'on' : 'off'], ['design', W.design], ['elytra', W.elytra ? 'on' : 'off'], ...extra('island', ['on', 'design', 'elytra'])]);
    } else {
      for (const s of ['economy', 'island']) sec(s, extra(s, []));
    }
    for (const s of ['announcements', 'dashboard', 'panel']) sec(s, extra(s, []));
    return '# Made by the setup of the Lotus web panel\n\n' + L.join('\n');
  }

  function go(n) {
    if (job && !job.done) return;
    if (n > step && !check()) return;
    if (STEPS[n] === 'sky' && W.type !== 'paper') n += n > step ? 1 : -1;
    if (n >= STEPS.length) return create();
    step = Math.max(0, n);
    draw();
    body.scrollIntoView({ block: 'start' });
  }

  function check() {
    if (STEPS[step] === 'server') {
      if (!W.name.trim()) { toast('Give the server a name', 'err'); return false; }
      if (info?.servers?.some((s) => s.id.toLowerCase() === folder(W.name).toLowerCase())) { toast('A server with that name exists already', 'err'); return false; }
      if (!W.version) { toast('Pick a version', 'err'); return false; }
    }
    if (STEPS[step] === 'finish' && !W.eula) { toast('The server can only start with the EULA accepted', 'err'); return false; }
    return true;
  }
  const folder = (n) => n.trim().replace(/[^A-Za-z0-9._-]+/g, '-').replace(/^[-.]+|[-.]+$/g, '').slice(0, 48);

  function draw() {
    clear(dots);
    STEPS.forEach((_, i) => dots.append(h('i' + (i < step ? '.done' : i === step ? '.now' : ''))));
    clear(body);
    back.hidden = step === 0;
    next.hidden = false;
    const last = step === STEPS.length - 1;
    clear(next).append(...(last ? [icon('check', 20), 'Create the server'] : ['Next', icon('right', 20)]));
    next.onclick = () => go(step + 1);
    ({ start, server, world, players, look, sky, extras, finish })[STEPS[step]]();
  }

  const title = (t, lead) => body.append(h('div', h('h1', { text: t }), lead ? h('p.lead', { text: lead }) : null));
  const choices = (opts, cur, set) => h('div.choices', opts.map((o) => h('button.choice', { type: 'button', 'aria-pressed': String(o.value === cur), on: { click: (e) => {
    set(o.value); e.currentTarget.parentElement.querySelectorAll('.choice').forEach((c) => c.setAttribute('aria-pressed', String(c === e.currentTarget)));
  } } }, h('span.c-ico', icon(o.icon, 22)), h('b', { text: o.label }), o.about ? h('span', { text: o.about }) : null)));

  function start() {
    next.hidden = true;
    title(first ? 'Your own Minecraft server' : 'A new server', 'Pick how it should start – you can change everything later.');
    const pick = (p) => { applyPreset(p); quick = false; go(1); };
    const cards = [h('button.choice', { type: 'button', on: { click: () => pick(null) } }, h('span.c-ico', icon('wand', 22)), h('b', { text: 'Step by step' }), h('span', { text: 'A few questions, one at a time' }))];
    for (const p of presets) cards.push(h('button.choice', { type: 'button', on: { click: () => pick(p) } }, h('span.c-ico', icon(PRESET_ICON[p.icon] || 'box', 22)), h('b', { text: p.name }), h('span', { text: p.about })));
    body.append(h('div.choices', cards));
    const file = h('input', { type: 'file', accept: '.txt,text/plain', hidden: true, on: { change: async () => {
      const f = file.files[0]; if (!f) return;
      const t = await f.text();
      const c = await api('/api/presets/check', { method: 'POST', body: { text: t } });
      if (c.problems.length) toast(`${c.problems.length} line(s) of ${f.name} were not understood`, 'info');
      pick({ id: 'file', name: f.name, text: t });
    } } });
    body.append(h('div.row', h('button.btn', { type: 'button', on: { click: () => file.click() } }, icon('upload', 18), 'Load a preset file'), file,
      h('button.btn.ghost', { type: 'button', on: { click: () => { applyPreset(null); quick = true; step = 1; draw(); toast('Only the server itself – everything else has its own page later', 'info'); } } }, icon('right', 18), 'Skip – I’ll set it up myself')));
  }

  function server() {
    title('The server', 'Its name, what it runs and how much memory it gets.');
    const name = h('input.input', { value: W.name, placeholder: 'Survival with friends', maxLength: 40, 'aria-label': 'Name', on: { input: () => { W.name = name.value; } } });
    const ver = h('select.select', { 'aria-label': 'Minecraft version', on: { change: () => { W.version = ver.value; java = null; } } });
    const loadVersions = async () => {
      clear(ver).append(h('option', { text: 'Loading …', value: '' }));
      try {
        versions[W.type] ||= (await api('/api/versions?type=' + W.type)).versions;
        clear(ver);
        for (const v of versions[W.type]) ver.append(h('option', { value: v, text: v, selected: v === W.version }));
        if (!versions[W.type].includes(W.version)) W.version = versions[W.type][0] || '';
        ver.value = W.version;
      } catch { clear(ver).append(h('option', { text: 'No connection – check the internet', value: '' })); W.version = ''; }
    };
    const ram = Math.max(2, Math.floor((info?.ramGb || 8) / 2));
    body.append(h('div.field', h('label', { text: 'Name' }), name),
      h('div.field', h('label', { text: 'Kind' }), choices(TYPES, W.type, (v) => { W.type = v; loadVersions(); })),
      h('div.row', { style: { alignItems: 'flex-end' } }, h('div.field', { style: { flex: '1', minWidth: '200px' } }, h('label', { text: 'Minecraft version – the one your friends play' }), ver),
        h('div.field', { style: { flex: '1.4', minWidth: '260px' } }, h('label', { text: 'Memory' }), slider({ min: 1, max: Math.max(ram, W.memory), value: W.memory, format: (n) => `${n} GB`, label: 'Memory', onInput: (n) => { W.memory = n; } }))));
    if (quick) {
      body.append(h('div.row', h('span', { text: 'Start it right away' }), toggle(W.start, (v) => { W.start = v; }, 'Start right away')));
      next.onclick = () => { if (check()) { step = FINISH; draw(); } };
    }
    loadVersions();
    setTimeout(() => name.focus(), 30);
  }

  function world() {
    title('The world', 'How the game plays.');
    body.append(h('div.field', h('label', { text: 'Game mode' }), choices(MODES, W.gamemode, (v) => { W.gamemode = v; })),
      h('div.field', h('label', { text: 'Difficulty' }), choices(DIFF, W.difficulty, (v) => { W.difficulty = v; })));
    const wt = h('select.select', { 'aria-label': 'World type', on: { change: () => { W.worldType = wt.value; } } },
      [['normal', 'Normal'], ['flat', 'Flat'], ['large_biomes', 'Large biomes'], ['amplified', 'Amplified']].map(([k, l]) => h('option', { value: k, text: l, selected: k === W.worldType })));
    const seed = h('input.input', { value: W.seed, placeholder: 'random', maxLength: 64, 'aria-label': 'Seed', on: { input: () => { W.seed = seed.value.trim(); } } });
    body.append(h('div.cols', h('div.field', h('label', { text: 'World type' }), wt), h('div.field', h('label', { text: 'Seed' }), seed)),
      h('div.card.stack',
        h('div.row.between', h('span', icon('sword', 18), ' Players can fight each other'), toggle(W.pvp, (v) => { W.pvp = v; }, 'PvP')),
        h('div.row.between', h('span', icon('skull', 18), ' Hardcore – one life'), toggle(W.hardcore, (v) => { W.hardcore = v; }, 'Hardcore'))));
  }

  function players() {
    title('Players', 'Who may come in.');
    const names = (list, label, ph) => {
      const wrap = h('div.heads');
      const draw2 = () => { clear(wrap); for (const n of list) wrap.append(h('span.head-chip', head(n, 22), n, h('button.icon-btn', { type: 'button', style: { width: '24px', height: '24px' }, 'aria-label': 'Remove ' + n, on: { click: () => { list.splice(list.indexOf(n), 1); draw2(); } } }, icon('x', 14)))); };
      const inp = h('input.input', { placeholder: ph, maxLength: 16, 'aria-label': label, spellcheck: false });
      const add = () => { const n = inp.value.trim(); if (!/^[A-Za-z0-9_]{1,16}$/.test(n)) return toast('That is not a Minecraft name', 'err'); if (!list.includes(n)) list.push(n); inp.value = ''; draw2(); };
      inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); add(); } });
      draw2();
      return h('div.field', h('label', { text: label }), h('div.add-row', inp, h('button.btn', { type: 'button', on: { click: add } }, icon('plus', 18), 'Add')), wrap);
    };
    body.append(h('div.field', h('label', { text: 'Players at once' }), slider({ min: 1, max: 100, value: W.maxPlayers, label: 'Players at once', onInput: (n) => { W.maxPlayers = n; } })),
      h('div.card.stack', h('div.row.between', h('div', h('b', { text: 'Only friends on a list' }), h('div.muted', { text: 'A whitelist turns everyone else away' })), toggle(W.whitelist, (v) => { W.whitelist = v; }, 'Whitelist')),
        names(W.wl, 'The whitelist', 'Their Minecraft name')),
      names(W.ops, 'Operators – they may use every command', 'Your Minecraft name'));
  }

  function look() {
    title('In the server list', 'Two lines under the name, in colors.');
    const cv = h('canvas');
    const l1 = h('input.input.motd-input', { value: W.motd, maxLength: 200, 'aria-label': 'First line' });
    const l2 = h('input.input.motd-input', { value: W.motd2, maxLength: 200, 'aria-label': 'Second line' });
    const paint = debounce(async () => { await loadFont(); serverEntry(cv, { name: W.name || 'Minecraft Server', motd1: W.motd, motd2: W.motd2, online: 0, max: W.maxPlayers }); }, 60);
    l1.addEventListener('input', () => { W.motd = l1.value; paint(); });
    l2.addEventListener('input', () => { W.motd2 = l2.value; paint(); });
    const [a, b] = theme();
    const grads = [[a, b], ['#ff6b6b', '#ffd27a'], ['#4facfe', '#00f2fe'], ['#43e97b', '#38f9d7'], ['#ff8ab4', '#a18cd1'], ['#f83600', '#f9d423']];
    const plain = (t) => t.replace(/<\/?[a-zA-Z_#][a-zA-Z0-9_#:]*>/g, '').replace(/[&§](#[0-9a-fA-F]{6}|[0-9a-fk-or])/gi, '');
    body.append(h('div.entry-box', cv), l1, l2,
      h('div.toolbar', h('span.muted', { style: { fontSize: '13px' }, text: 'First line in a gradient:' }), grads.map((g) => h('button.grad-btn', { type: 'button', 'aria-label': 'Gradient', style: { background: `linear-gradient(90deg, ${g.join(',')})` }, on: { click: () => {
        W.motd = `<gradient:${g.join(':')}>${plain(W.motd)}</gradient>`; l1.value = W.motd; paint();
      } } })), h('button.grad-btn', { type: 'button', 'aria-label': 'Rainbow', style: { background: 'linear-gradient(90deg,#f00,#fc0,#0f6,#0cf,#60f,#f0c)' }, on: { click: () => { W.motd = `<rainbow>${plain(W.motd)}</rainbow>`; l1.value = W.motd; paint(); } } })),
      h('p.faint', { style: { fontSize: '13px' }, text: 'The Look page has every color, style and font – and the server icon.' }));
    paint();
  }

  function sky() {
    title('Spawn and money', 'Where everyone starts, and a shop for nearly everything.');
    const grid = h('div.designs.small');
    const pick = (id) => { W.design = id; grid.querySelectorAll('.design').forEach((b) => { b.classList.toggle('on', b.dataset.id === id); b.setAttribute('aria-pressed', String(b.dataset.id === id)); }); };
    api('/api/islands').then((d) => {
      for (const ds of d.designs) {
        grid.append(h('div.design-wrap', h('button.design' + (ds.id === W.design ? '.on' : ''), { type: 'button', 'data-id': ds.id, 'aria-pressed': String(ds.id === W.design), on: { click: () => pick(ds.id) } },
          h('div.d-pic', h('img', { src: `/api/islands/${ds.id}.png`, alt: '', loading: 'lazy' })),
          h('div.d-txt', h('b', { text: ds.name }), h('span.faint', { text: ds.description })))));
      }
    }).catch(() => grid.append(h('p.muted', { text: 'The designs can be picked later on the Island page.' })));
    const islandBox = h('div.stack', { hidden: !W.island }, grid,
      h('div.row.between', h('div', h('b', { text: 'Spawn elytra' }), h('div.muted', { text: 'Jump off the island, press space and glide to your base – like CraftAttack' })), toggle(W.elytra, (v) => { W.elytra = v; }, 'Spawn elytra')));
    const dupeRow = h('div.row.between', { hidden: !W.eco }, h('div', h('b', { text: 'Dupe farms' }), h('div.muted', { text: 'TNT, carpet, rail and string dupers work – what they make sells for less, so they still pay' })), toggle(W.dupes, (v) => { W.dupes = v; }, 'Dupe farms'));
    body.append(
      h('div.card.stack',
        h('div.row.between', h('div', h('b', { text: 'A spawn island in the sky' }), h('div.muted', { text: 'Everyone starts on it; only creative mode can change it; who falls off comes back up' })),
          toggle(W.island, (v) => { W.island = v; islandBox.hidden = !v; }, 'Spawn island')),
        islandBox),
      h('div.card.stack',
        h('div.row.between', h('div', h('b', { text: 'Money and a shop' }), h('div.muted', { text: '/shop for nearly every item, /sell, /pay, /baltop – checked for money glitches' })),
          toggle(W.eco, (v) => { W.eco = v; dupeRow.hidden = !v; }, 'Money and a shop')),
        dupeRow));
  }

  function extras() {
    title('Extras', W.type === 'vanilla' ? 'A daily restart keeps the server fresh.' : 'Plugins to start with, the leaderboard and a daily restart.');
    if (W.type !== 'vanilla') {
      const grid = h('div.market');
      body.append(h('div.field', h('label', { text: W.type === 'fabric' ? 'Popular mods for ' + W.version : 'Popular plugins for ' + W.version }), grid));
      api(`/api/market?type=${W.type}&version=${encodeURIComponent(W.version)}`).then((d) => {
        for (const r of d.hits.slice(0, 9)) {
          const on = () => W.plugins.includes(r.slug) || W.plugins.includes(r.id);
          const b = h('button.chip', { type: 'button', 'aria-pressed': String(on()), on: { click: () => {
            if (on()) W.plugins = W.plugins.filter((x) => x !== r.slug && x !== r.id); else W.plugins.push(r.slug);
            b.setAttribute('aria-pressed', String(on()));
          } } }, icon(on() ? 'check' : 'plus', 15), on() ? 'Added' : 'Add');
          grid.append(h('div.mitem', h('div.top-line', r.icon ? h('img', { src: r.icon, alt: '', width: 40, height: 40, style: { borderRadius: '10px' } }) : icon('puzzle', 26), h('b', { text: r.title })), h('p', { text: r.about }), h('div.foot', h('span.grow'), b)));
        }
      }).catch(() => grid.append(h('p.muted', { text: 'Modrinth did not answer – plugins can be added later on the Plugins page.' })));
    }
    const dt = h('input.input', { type: 'time', value: W.dailyTime, style: { maxWidth: '140px' }, on: { change: () => { W.dailyTime = dt.value; } } });
    body.append(h('div.card.stack',
      W.type === 'paper' ? h('div.row.between', h('div', h('b', { text: 'Leaderboard' }), h('div.muted', { text: 'Kills, playtime and more at the side of the screen' })), toggle(W.board, (v) => { W.board = v; }, 'Leaderboard')) : null,
      W.type === 'paper' ? h('div.row.between', h('div', h('b', { text: 'Bedrock players too' }), h('div.muted', { text: 'Phones, tablets, consoles and Windows join with Geyser – no Java account needed' })),
        toggle(W.plugins.includes('geyser'), (v) => { W.plugins = W.plugins.filter((x) => x !== 'geyser'); if (v) W.plugins.push('geyser'); }, 'Bedrock players')) : null,
      h('div.row.between', h('div', h('b', { text: 'Restart every day' }), h('div.muted', { text: 'With a countdown for the players' })), h('div.row', dt, toggle(W.daily, (v) => { W.daily = v; }, 'Daily restart')))));
  }

  async function finish() {
    title('Ready to make it', null);
    const sum = h('div.card.stack',
      h('div.row', icon(TYPES.find((t) => t.value === W.type).icon, 20), h('b', { text: `${W.name || 'Your server'}` }), h('span.muted', { text: `${TYPES.find((t) => t.value === W.type).label} ${W.version} · ${W.memory} GB` })),
      quick ? null : h('div.row', icon('heart', 18), h('span.muted', { text: `${cap(W.gamemode)} · ${cap(W.difficulty)}${W.hardcore ? ' · Hardcore' : ''} · up to ${W.maxPlayers} players${W.whitelist ? ' · whitelist' : ''}` })),
      W.plugins.length && W.type !== 'vanilla' ? h('div.row', icon('puzzle', 18), h('span.muted', { text: W.plugins.join(', ') })) : null);
    const javaBox = h('div');
    const eulaBox = h('label.card.row', { style: { cursor: 'pointer', alignItems: 'flex-start' } },
      h('input', { type: 'checkbox', checked: W.eula, style: { width: '22px', height: '22px', marginTop: '2px', accentColor: 'rgb(var(--key))' }, on: { change: (e) => { W.eula = e.target.checked; } } }),
      h('span', 'I accept the ', h('a', { href: 'https://aka.ms/MinecraftEULA', target: '_blank', rel: 'noopener', text: 'Minecraft End User License Agreement' }), h('span.muted', { text: ' – a server can only run with it.' })));
    body.append(sum, javaBox, eulaBox, h('div.row.between', h('span', { text: 'Start it right away' }), toggle(W.start, (v) => { W.start = v; }, 'Start right away')));
    // Java: the version decides which one
    try {
      java = java || await api('/api/java?version=' + encodeURIComponent(W.version));
      clear(javaBox).append(java.home
        ? h('div.row.muted', icon('check', 18), java.label)
        : h('div.card.stack', { style: { borderColor: 'rgb(var(--salute) / 0.5)' } }, h('b', { text: `Minecraft ${W.version} needs Java ${java.major}` }),
          h('p.muted', { text: 'It is not on this computer yet. Lotus installs it for you – in the terminal:' }),
          h('div.code', `lotus mc java ${java.major}`, h('button.icon-btn.copy-btn', { type: 'button', 'aria-label': 'Copy', on: { click: () => copy(`lotus mc java ${java.major}`) } }, icon('copy', 17))),
          h('button.btn.small', { type: 'button', on: { click: () => { java = null; finish2(); } } }, icon('refresh', 16), 'Check again')));
    } catch { clear(javaBox).append(h('p.muted', { text: 'Java is checked while the server is made.' })); }
  }
  function finish2() { clear(body); finish(); }

  // ── Making it ──
  const LABELS = { version: 'Finding the version', java: 'Finding Java', download: 'Downloading the server (checked)', fabric: 'Installing Fabric', files: 'Writing its files', plugins: 'Getting the plugins', start: 'Starting it', done: 'Ready' };
  async function create() {
    if (java && !java.home) return toast(`Java ${java.major} is missing – see above`, 'err');
    clear(body); back.hidden = true; next.hidden = true;
    const bloom = h('canvas', { width: 16, height: 12, style: { width: '192px', height: '144px' } });
    const list = h('div.progress-steps');
    const bar = h('div.progress', { style: { maxWidth: '420px', width: '100%' } }, h('div', { style: { width: '0%' } }));
    body.append(h('div.bloom', bloom), h('h1', { style: { textAlign: 'center' }, text: `Making ${W.name}` }), h('div.row.center', bar), h('div.row.center', list));
    let r;
    try {
      r = await api('/api/create', { method: 'POST', body: { name: W.name, text: text(), eula: W.eula, start: W.start, icon: W.icon } });
    } catch (e) { return fail(e.message); }
    const order = Object.keys(LABELS);
    let frac = 0;
    const tick = setInterval(() => drawBloom(bloom, frac), 60);
    for (;;) {
      await new Promise((res) => setTimeout(res, 500));
      try { job = await api('/api/jobs/' + r.job); } catch { continue; }
      const at = order.indexOf(job.step);
      frac = Math.min(1, (at + (job.frac || 0)) / (order.length - 1));
      bar.firstChild.style.width = Math.round(frac * 100) + '%';
      clear(list).append(h('div.stack', order.filter((s) => s !== 'fabric' || W.type === 'fabric').filter((s) => s !== 'plugins' || W.plugins.length).filter((s) => s !== 'start' || W.start).map((s) => {
        const i = order.indexOf(s);
        const cls = job.error && i === at ? '' : i < at || job.step === 'done' ? '.done' : i === at ? '.now' : '';
        return h('div.pstep' + cls, icon(i < at || job.step === 'done' ? 'check' : i === at ? 'hourglass' : 'box', 18), LABELS[s],
          i === at && job.frac != null && s === 'download' ? h('span.faint', { text: ` ${Math.round(job.frac * 100)}%` }) : null);
      })));
      if (job.done) break;
    }
    clearInterval(tick);
    if (job.error) return fail(job.error, job.data);
    drawBloom(bloom, 1);
    clear(list).append(h('div.stack', { style: { alignItems: 'center' } },
      h('p.lead', { text: W.start && W.eula ? 'It is starting – this takes a minute the first time.' : 'Start it on its page whenever you like.' }),
      h('button.btn.primary.big', { type: 'button', on: { click: () => done(job.data.server) } }, icon('grid', 20), 'Open it')));
    job.notes?.forEach((n) => toast(n, 'info'));
  }

  function fail(why, data = {}) {
    const text2 = {
      java: `Java ${data.java} is missing. In the terminal: lotus mc java ${data.java} – then make the server again.`,
      exists: 'A server with that name exists already.', name: 'That name cannot be a folder name.', version: 'Mojang does not know that version.',
      versions: 'The versions could not be loaded – check the internet.', noserver: `There is no ${W.type} server for ${W.version} yet – try another version.`,
      checksum: 'The download was damaged or changed – nothing was kept. Try again.', fabric: 'Fabric’s installer did not finish.',
    }[why] || `That did not work (${data.detail || why}).`;
    clear(body).append(h('div.empty', icon('x', 34), h('h3', { text: 'The server was not made' }), h('p.muted', { text: text2 }),
      h('button.btn', { type: 'button', on: { click: () => { job = null; step = 6; draw(); } } }, icon('left', 18), 'Back')));
  }

  draw();
  return { close: () => root.remove() };
}

const ART = [
  '.......pp.......', '......pPPp......', '..p...pPPp...p..', '..pp..pPPp..pp..', '..pPp.pPPp.pPp..', '...pPPpPPpPPp...',
  '.p..pPPPPPPp..p.', '.pPp.pPYYPp.pPp.', '..pPPpPYYPpPPp..', '...pPPPPPPPPp...', '.gGGGGGGGGGGGGg.', '..gggggggggggg..',
];
const ORDER = (() => {
  const px = [];
  ART.forEach((row, y) => [...row].forEach((c, x) => { if (c !== '.') px.push([x, y, c, Math.hypot(x - 7.5, (y - 11) * 1.2)]); }));
  return px.sort((a, b) => a[3] - b[3]);
})();
function drawBloom(cv, f) {
  const g = cv.getContext('2d');
  const css = getComputedStyle(document.documentElement);
  const rgb = (v) => `rgb(${css.getPropertyValue(v).trim().split(/\s+/).join(',')})`;
  const col = { P: rgb('--logo'), p: mix(['#f8b8d0', '#8a4b66'], 0.35), Y: rgb('--salute'), G: rgb('--key'), g: mix(['#b5d371', '#3f5a22'], 0.5) };
  g.clearRect(0, 0, 16, 12);
  const n = Math.round(ORDER.length * Math.max(0.04, f));
  for (let i = 0; i < n; i++) { const [x, y, c] = ORDER[i]; g.fillStyle = col[c]; g.fillRect(x, y, 1, 1); }
}
function cap(s) { return s ? s[0].toUpperCase() + s.slice(1) : ''; }
