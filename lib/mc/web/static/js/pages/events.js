// Events: for a while, the overworld's new land is made differently – amplified mountains, a flat world, floating
// islands, one biome, a flood or nothing at all. Make events, start one now or plan it (every day at a time, or
// every few hours); the players see a bar with the time left. Only new chunks change – what is there stays.
import { h, clear, icon, toast, toggle, slider, segmented, sheet, ask, empty, clockText } from '../ui.js';

const ICON = { amplified: 'mountain', superflat: 'layers', islands: 'cloud', biome: 'flower', flood: 'drop', void: 'circle' };
const IDEAS = [
  { name: 'Mountain madness', kind: 'amplified', seconds: 600, when: 'manual', options: {} },
  { name: 'Flatland', kind: 'superflat', seconds: 600, when: 'manual', options: {} },
  { name: 'Sky islands', kind: 'islands', seconds: 900, when: 'manual', options: {} },
  { name: 'Cherry blossom', kind: 'biome', seconds: 600, when: 'manual', options: { biome: 'cherry_grove' } },
  { name: 'The flood', kind: 'flood', seconds: 600, when: 'manual', options: {} },
];
const nice = (id) => String(id).replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase());
const mins = (s) => (s % 3600 === 0 ? `${s / 3600} h` : s >= 60 ? `${Math.round(s / 60)} min` : `${s} s`);

export async function mount(root, ctx) {
  let d = await ctx.api('/events');
  root.append(h('div.page-head', h('h1', icon('mountain', 26), 'Events')));
  if (!d.plugin) {
    root.append(h('div.card', empty('mountain', 'Events need a Paper server', 'The Lotus plugin makes the new land of an event – it runs on Paper. Vanilla and Fabric servers have no plugins.')));
    return;
  }
  const hero = h('div.eco-hero.card');
  const run = h('div');
  const list = h('div.event-list');
  const foot = h('div.settings');
  root.append(hero, run, h('div.card-head.section-title', icon('calendar', 17), 'Your events', h('span.grow'),
    h('button.btn.small', { type: 'button', on: { click: () => edit(null) } }, icon('plus', 15), 'New event')), list, foot);

  async function post(body, ok) {
    try { d = await ctx.api('/events', { method: 'POST', body }); if (ok) toast(ok); draw(); return true; }
    catch (e) {
      toast(e.code === 'offline' ? 'The server is not running' : e.code === 'generator' ? `${e.data?.detail || 'Another plugin'} makes this world's land – Lotus leaves it to it` : 'That did not work', 'err');
      return false;
    }
  }

  function drawHero() {
    const on = d.values.on === 'on';
    const g = d.generator;
    let state, live = false, act = null;
    if (!on) state = 'Off';
    else if (!d.running_server) state = 'Ready from the next start';
    else if (!g.active) { state = 'Needs one restart – then the Lotus plugin makes the new land'; act = h('button.btn.small', { type: 'button', on: { click: () => ctx.power('restart') } }, icon('restart', 15), 'Restart'); }
    else { state = 'Ready'; live = true; }
    clear(hero).append(
      h('div.eco-coin', icon('mountain', 30)),
      h('div.grow',
        h('h2', { text: 'World events' }),
        h('p.muted', { text: 'For a while, every new chunk is made differently – towering mountains, flat land, islands in the sky, one biome, a flood. Land that is there already stays as it is.' }),
        h('div.row.eco-status', h('span.tag' + (live ? '.live' : ''), { text: state }), act)),
      toggle(on, (x) => post({ action: 'settings', on: x }, x ? 'Events are on – they work after the next start' : 'Events are off'), 'World events'));
  }

  function drawRun() {
    clear(run);
    const r = d.running;
    if (!r) return;
    const left = Math.max(0, r.until - Date.now() / 1000);
    const k = d.kinds[r.kind] || {};
    run.append(h('div.card.countdown-card.event-run',
      h('div.event-ico.big', icon(ICON[r.kind] || 'mountain', 28)),
      h('div', { style: { flex: '1' } }, h('b', { text: r.name }),
        h('div.muted', { text: `${k.label} – ${k.line}` + (d.chunks != null ? ` · ${d.chunks.toLocaleString()} new chunks so far` : '') })),
      h('div.cd', { text: clockText(left) }),
      h('button.btn.danger', { type: 'button', on: { click: () => post({ action: 'stop' }, 'The event ended – the players are told') } }, icon('stop', 16), 'End it')));
  }

  function whenText(e) {
    if (e.when === 'manual') return 'by hand';
    const next = e.next ? new Date(e.next * 1000).toLocaleString([], { weekday: 'short', hour: '2-digit', minute: '2-digit' }) : null;
    if (e.when.startsWith('daily ')) return `every day at ${e.when.slice(6)}` + (next ? ` · next ${next}` : '');
    return e.when.replace('every ', 'every ') + (next ? ` · next ${next}` : '');
  }

  function drawList() {
    clear(list);
    if (!d.events.length) {
      list.append(h('div.card.stack', h('p.muted', { text: 'No events yet. Start with one of these, or make your own:' }),
        h('div.event-ideas', IDEAS.map((idea) => h('button.event-idea', { type: 'button', on: { click: () => save([...d.events, idea], `${idea.name} is there`) } },
          h('div.event-ico', icon(ICON[idea.kind], 20)), h('b', { text: idea.name }), h('span.faint', { text: `${d.kinds[idea.kind].label} · ${mins(idea.seconds)}` }))))));
      return;
    }
    d.events.forEach((e, i) => {
      const k = d.kinds[e.kind] || {};
      const opts = Object.entries(e.options || {}).map(([a, b]) => `${a} ${nice(b)}`).join(' · ');
      const running = d.running && d.running.id === e.id;
      list.append(h('div.card.event-row' + (running ? '.on' : ''),
        h('div.event-ico', icon(ICON[e.kind] || 'mountain', 22)),
        h('div.grow', h('b', { text: e.name }), h('div.muted', { text: `${k.label} · ${mins(e.seconds)} · ${whenText(e)}` + (opts ? ` · ${opts}` : '') })),
        h('button.btn.small' + (running ? '' : '.soft'), { type: 'button', disabled: running || d.values.on !== 'on' || !d.running_server,
          title: d.values.on !== 'on' ? 'Turn world events on first' : !d.running_server ? 'The server is not running' : '',
          on: { click: () => post({ action: 'start', id: e.id }, `${e.name} has begun`) } }, icon('play', 15), running ? 'Running' : 'Start now'),
        h('button.icon-btn', { type: 'button', 'aria-label': `Change ${e.name}`, on: { click: () => edit(i) } }, icon('edit', 17)),
        h('button.icon-btn', { type: 'button', 'aria-label': `Remove ${e.name}`, on: { click: async () => {
          if (!await ask(`Remove ${e.name}?`, { ok: 'Remove', danger: true })) return;
          save(d.events.filter((_, j) => j !== i), 'Removed');
        } } }, icon('trash', 16))));
    });
  }

  function save(evs, ok) {
    return post({ action: 'save', events: evs.map(({ name, kind, seconds, when, options }) => ({ name, kind, seconds, when, options })) }, ok);
  }

  // ── Make or change an event ──
  function edit(i) {
    const e = i == null ? { name: '', kind: 'amplified', seconds: 600, when: 'manual', options: {} } : JSON.parse(JSON.stringify(d.events[i]));
    const name = h('input.input', { value: e.name, maxLength: 40, placeholder: 'Mountain madness', 'aria-label': 'Name' });
    const kinds = h('div.choices.event-kinds');
    const opts = h('div.stack');
    const whenBox = h('div.stack');
    const drawKinds = () => {
      clear(kinds);
      for (const [id, k] of Object.entries(d.kinds)) {
        kinds.append(h('button.choice', { type: 'button', 'aria-pressed': String(e.kind === id), on: { click: () => { e.kind = id; e.options = {}; drawKinds(); drawOpts(); } } },
          h('span.c-ico', icon(ICON[id], 22)), h('b', { text: k.label }), h('span', { text: k.about })));
      }
    };
    const drawOpts = () => {
      clear(opts);
      const o = d.options[e.kind] || {};
      for (const [key, t] of Object.entries(o)) {
        const cur = e.options[key] ?? t.default;
        let ctl;
        if (t.type === 'number' || t.type === 'int') {
          const step = t.type === 'int' ? 1 : 0.1;
          const fmt = key === 'height' && t.type === 'number' ? (n) => `× ${(+n).toFixed(1)}` : key === 'size' ? (n) => `${Math.round(n * 100)} % of the sky` : (n) => `y ${n}`;
          ctl = slider({ min: t.min, max: t.max, step, value: +cur, label: key, format: fmt, onChange: (n) => { e.options[key] = String(n); } });
        } else if (t.type === 'bool') {
          ctl = toggle(String(cur) === 'on', (x) => { e.options[key] = x ? 'on' : 'off'; }, key);
        } else {
          const items = t.type === 'biome' ? d.biomes : d.blocks;
          ctl = h('select.select', { 'aria-label': key, on: { change: (ev) => { e.options[key] = ev.target.value; } } }, items.map((b) => h('option', { value: b, selected: b === cur, text: nice(b) })));
        }
        const label = { height: e.kind === 'amplified' ? 'How high the mountains are' : e.kind === 'islands' ? 'How high the islands float' : 'Height of the land', top: 'On top', trees: 'Trees and ores', size: 'How many islands', biome: 'Biome', level: 'Water up to' }[key] || key;
        opts.append(h('div.field', h('label', { text: label }), ctl));
      }
      if (!Object.keys(o).length) opts.append(h('p.faint', { text: 'Nothing to set – whoever walks into new land falls.' }));
    };
    const drawWhen = () => {
      clear(whenBox);
      const mode = e.when.startsWith('daily') ? 'daily' : e.when.startsWith('every') ? 'every' : 'manual';
      whenBox.append(segmented([{ value: 'manual', label: 'By hand', icon: 'play' }, { value: 'daily', label: 'Every day', icon: 'calendar' }, { value: 'every', label: 'Every few hours', icon: 'refresh' }], mode,
        (v) => { e.when = v === 'daily' ? 'daily 20:00' : v === 'every' ? 'every 3h' : 'manual'; drawWhen(); }, { label: 'When' }));
      if (mode === 'daily') {
        const t = h('input.input', { type: 'time', value: e.when.slice(6), style: { maxWidth: '140px' }, 'aria-label': 'At', on: { change: () => { e.when = 'daily ' + t.value; } } });
        whenBox.append(h('div.row', h('span.muted', { text: 'At' }), t));
      } else if (mode === 'every') {
        const hrs = parseFloat(e.when.slice(6)) || 3;
        whenBox.append(slider({ min: 1, max: 24, step: 1, value: hrs, label: 'Every', format: (n) => `every ${n} h`, onChange: (n) => { e.when = `every ${n}h`; } }));
      }
    };
    drawKinds(); drawOpts(); drawWhen();
    const s = sheet(i == null ? 'New event' : `Change ${e.name}`, [
      h('div.field', h('label', { text: 'Name – the players see it' }), name),
      h('div.field', h('label', { text: 'New land is' }), kinds),
      opts,
      h('div.field', h('label', { text: 'How long' }), slider({ min: 1, max: 60, step: 1, value: Math.max(1, Math.round(e.seconds / 60)), label: 'How long', format: (n) => `${n} min`, onChange: (n) => { e.seconds = n * 60; } })),
      h('div.field', h('label', { text: 'When' }), whenBox),
      h('div.row.end', h('button.btn.primary', { type: 'button', on: { click: async () => {
        e.name = name.value.trim() || d.kinds[e.kind].label;
        const evs = d.events.slice();
        if (i == null) evs.push(e); else evs[i] = e;
        if (await save(evs, i == null ? `${e.name} is there` : 'Saved')) s.close();
      } } }, icon('check', 16), 'Save')),
    ], { wide: true });
  }

  function drawFoot() {
    const row = (ico, nm, sub, ctl) => h('div.set-row', h('div.s-ico', icon(ico, 19)), h('div.s-txt', h('div.s-name', nm), sub ? h('div.s-sub', { text: sub }) : null), h('div.s-ctl', ctl));
    const hist = (d.history || []).slice(0, 6);
    clear(foot).append(
      h('section.set-section', h('h2', icon('megaphone', 16), 'For the players'), h('div.set-list',
        row('megaphone', 'Announce it', 'Big text when an event begins and ends', toggle(d.values.announce === 'on', (x) => post({ action: 'settings', announce: x }), 'Announce')),
        row('hourglass', 'A bar with the time left', 'At the top of the screen while it runs', toggle(d.values.bar === 'on', (x) => post({ action: 'settings', bar: x }), 'Bar')))),
      hist.length ? h('section.set-section', h('h2', icon('clock', 16), 'Lately'), h('div.set-list', hist.map((x) => h('div.set-row',
        h('div.s-ico', icon(ICON[x.kind] || 'mountain', 19)),
        h('div.s-txt', h('div.s-name', x.name), h('div.s-sub', { text: `${new Date(x.started * 1000).toLocaleString([], { weekday: 'short', hour: '2-digit', minute: '2-digit' })} · ${mins(x.seconds)}${x.by === 'plan' ? ' · planned' : ''}${x.why === 'stopped' ? ' · ended early' : ''}` })),
        h('div.s-ctl'))))) : null);
  }

  function draw() { drawHero(); drawRun(); drawList(); drawFoot(); }
  draw();
  const iv = setInterval(async () => {
    try { d = await ctx.api('/events'); drawHero(); drawRun(); if (!document.querySelector('.scrim')) { drawList(); } } catch { /* next time */ }
  }, 3000);
  const tick = setInterval(() => { const cd = run.querySelector('.cd'); if (cd && d.running) cd.textContent = clockText(Math.max(0, d.running.until - Date.now() / 1000)); }, 1000);
  return () => { clearInterval(iv); clearInterval(tick); };
}
