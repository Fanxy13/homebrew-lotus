// Home: tiles you arrange like the widgets of a phone – move them, give them a size, add and remove them.
// Edit (or a long press) makes them wiggle; the order and sizes are saved in lotus.txt ([dashboard] widgets).
import { h, clear, icon, head, toast, sheet, ask, dur, mb, copy, clockText } from '../ui.js';
import { line, ring, level } from '../chart.js';
import { sidebar } from '../text.js';
import { MapView } from './map.js';

const W = {
  status: { name: 'Server', icon: 'power', sizes: ['s', 'm'] },
  players: { name: 'Players', icon: 'users', sizes: ['s', 'm', 'l'], link: 'players' },
  tps: { name: 'Ticks', icon: 'gauge', sizes: ['s'] },
  memory: { name: 'Memory', icon: 'memory', sizes: ['s'] },
  cpu: { name: 'CPU', icon: 'chip', sizes: ['s'] },
  chart: { name: 'Over time', icon: 'level', sizes: ['m', 'l'] },
  map: { name: 'Map', icon: 'map', sizes: ['m', 'l'], link: 'map' },
  console: { name: 'Console', icon: 'terminal', sizes: ['m', 'l'] },
  address: { name: 'Join', icon: 'globe', sizes: ['s', 'm'] },
  board: { name: 'Leaderboard', icon: 'trophy', sizes: ['m', 'l'], link: 'board' },
  schedule: { name: 'Restart', icon: 'clock', sizes: ['s', 'm'] },
  announce: { name: 'Announce', icon: 'megaphone', sizes: ['m'] },
  plugins: { name: 'Plugins', icon: 'puzzle', sizes: ['s', 'm'], link: 'plugins' },
  events: { name: 'Latest', icon: 'bell', sizes: ['m', 'l'] },
  world: { name: 'World', icon: 'sun', sizes: ['s', 'm'] },
};

export async function mount(root, ctx) {
  let layout = [];
  let editing = false;
  const tiles = new Map();
  const grid = h('div.widgets');
  const editBtn = h('button.btn.small.ghost', { type: 'button', on: { click: () => setEditing(!editing) } });
  root.append(h('div.page-head', h('h1', icon('grid', 26), 'Home'), h('div.grow'), editBtn), grid);

  try { layout = (await ctx.api('/dashboard')).widgets; } catch { layout = []; }

  function setEditing(on) {
    editing = on;
    grid.classList.toggle('editing', on);
    clear(editBtn).append(icon(on ? 'check' : 'edit', 16), on ? 'Done' : 'Edit');
    build();
    if (!on) save();
  }

  async function save() {
    try { await ctx.api('/dashboard', { method: 'POST', body: { widgets: layout } }); }
    catch { toast('The layout was not saved', 'err'); }
  }

  function build() {
    for (const t of tiles.values()) t.stop?.();
    tiles.clear();
    clear(grid);
    for (const w of layout) {
      const def = W[w.id];
      if (!def) continue;
      if (!def.sizes.includes(w.size)) w.size = def.sizes[0];
      const body = h('div.w-body');
      const frame = h(`div.w.${w.size}` + (def.link && !editing ? '.link' : ''), { 'data-id': w.id },
        h('div.w-head', icon(def.icon, 16), h('span', { text: def.name }), h('span.grow')), body);
      if (def.link) frame.addEventListener('click', (e) => { if (!editing && !e.target.closest('button,input,a,select')) ctx.go(def.link); });
      if (editing) tools(frame, w);
      const t = { w, def, body, frame, data: {} };
      t.stop = WIDGETS[w.id]?.mount?.(t, ctx);
      tiles.set(w.id, t);
      grid.append(frame);
    }
    if (editing) grid.append(h('button.w.s.w-add', { type: 'button', 'aria-label': 'Add a tile', on: { click: gallery } }, icon('plus', 30)));
    if (ctx.status) update(ctx.status);
  }

  function tools(frame, w) {
    frame.draggable = true;
    const def = W[w.id];
    frame.append(h('div.w-tools',
      h('button', { type: 'button', 'aria-label': 'Remove ' + def.name, on: { click: () => { layout = layout.filter((x) => x !== w); build(); } } }, icon('x', 14)),
      def.sizes.length > 1 ? h('button.w-size', { type: 'button', 'aria-label': 'Size', text: w.size.toUpperCase(), on: { click: () => {
        w.size = def.sizes[(def.sizes.indexOf(w.size) + 1) % def.sizes.length]; build();
      } } }) : h('span')));
    frame.addEventListener('dragstart', (e) => { frame.classList.add('dragging'); e.dataTransfer.setData('text/plain', w.id); e.dataTransfer.effectAllowed = 'move'; });
    frame.addEventListener('dragend', () => frame.classList.remove('dragging'));
    frame.addEventListener('dragover', (e) => { e.preventDefault(); });
    frame.addEventListener('drop', (e) => {
      e.preventDefault();
      const from = layout.findIndex((x) => x.id === e.dataTransfer.getData('text/plain'));
      const to = layout.indexOf(w);
      if (from < 0 || to < 0 || from === to) return;
      const [moved] = layout.splice(from, 1);
      layout.splice(to, 0, moved);
      build();
    });
  }

  function gallery() {
    const have = new Set(layout.map((w) => w.id));
    const free = Object.entries(W).filter(([id]) => !have.has(id));
    const s = sheet('Add a tile', free.length ? h('div.gallery', free.map(([id, d]) => h('button', { type: 'button', on: { click: () => {
      layout.push({ id, size: d.sizes.includes('m') ? 'm' : d.sizes[0] }); s.close(); build();
    } } }, icon(d.icon, 24), h('b', { text: d.name })))) : h('p.muted', { text: 'Every tile is on your home screen already.' }));
  }

  function update(st) {
    for (const t of tiles.values()) {
      try { WIDGETS[t.w.id]?.update?.(t, st, ctx); } catch (e) { console.error(e); }
    }
  }

  setEditing(false);
  const off = ctx.onStatus(update);
  return () => { off(); for (const t of tiles.values()) t.stop?.(); };
}

// ── The tiles ──
const WIDGETS = {
  status: {
    update(t, st, ctx) {
      const busy = ['starting', 'preparing', 'stopping'].includes(st.state);
      const key = [st.state, st.uptime > 0 && Math.floor(st.uptime / 60), st.progress, st.eula, st.applying].join('|');
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      const pw = h('button.power' + (st.state === 'running' ? '.running' : busy ? '.busy' : ''), {
        type: 'button', 'aria-label': st.state === 'running' ? 'Stop the server' : 'Start the server', disabled: st.state === 'stopping',
        on: { click: async () => {
          if (st.state === 'running' || st.state === 'starting') {
            if (st.players && !(await ask(`Stop the server? ${st.players} player${st.players === 1 ? ' is' : 's are'} online.`, { ok: 'Stop', danger: true }))) return;
            ctx.power('stop');
          } else ctx.power('start');
        } } }, icon('power', 34));
      const words = { running: 'Running', starting: 'Starting', preparing: 'Preparing', stopping: 'Stopping', stopped: 'Stopped', crashed: 'Stopped with an error' };
      let sub = `${cap(st.type)} ${st.version}`;
      if (st.state === 'running') sub = `Up ${dur(st.uptime)} · ` + sub;
      if (st.applying === 'update') sub = 'Updating, then starting again';
      if (st.state === 'preparing' && st.type === 'paper') sub = 'Getting Paper and the Lotus plugin ready';
      const txt = h('div', h('div.state-text', { text: words[st.state] || st.state }), h('div.muted', { text: sub }));
      if (t.w.size === 's') b.append(h('div.power-wrap', { style: { flexDirection: 'column', justifyContent: 'center', gap: '10px' } }, pw, h('b', { text: words[st.state] })));
      else b.append(h('div.power-wrap', pw, txt));
      if (st.state === 'starting' && st.progress) b.append(h('div.progress', h('div', { style: { width: st.progress + '%' } })));
      if (!st.eula && t.w.size !== 's') b.append(h('div.w-foot', icon('file', 14), 'The Minecraft EULA is not accepted yet – Start asks for it'));
    },
  },
  players: {
    update(t, st) {
      const on = st.online || [];
      const key = on.map((p) => p.name + (p.ping ?? '')).join(',') + '|' + st.max + st.state + t.w.size;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      b.append(h('div.big-num', String(on.length), h('small', { text: `/ ${st.max}` })));
      if (!on.length) {
        b.append(h('div.w-foot', { text: st.state === 'running' ? `Nobody online · join with ${st.address.custom || st.address.lan || st.address.here}` : 'The server is not running' }));
        return;
      }
      if (t.w.size === 'l') {
        const list = h('div.list', { style: { marginTop: '8px', overflow: 'hidden' } });
        for (const p of on.slice(0, 9)) list.append(h('div.list-row', head(p.name, 28), h('span.grow', { text: p.name }), pingBars(p.ping)));
        b.append(list);
      } else {
        const row = h('div.heads', { style: { marginTop: '10px' } });
        for (const p of on.slice(0, t.w.size === 's' ? 6 : 14)) row.append(t.w.size === 's' ? head(p.name, 26) : h('span.head-chip', head(p.name, 22), p.name));
        b.append(row);
      }
    },
  },
  tps: {
    update(t, st) {
      const v = st.tps;
      const key = `${v}|${st.mspt}|${st.state}`;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      b.append(ring(v ?? 0, 20, { label: v == null ? '–' : v.toFixed(1), sub: 'ticks/s', color: level(v, 19, 15) }));
      b.append(h('div.w-foot', { style: { justifyContent: 'center' }, text: v == null ? (st.state === 'running' ? (st.type === 'paper' ? 'after a restart' : 'Paper servers tell') : 'stopped') : `${(st.mspt ?? 0).toFixed(1)} ms a tick` }));
    },
  },
  memory: {
    update(t, st) {
      const heap = st.heap && st.heap[1] ? st.heap : null;
      const used = heap ? heap[0] : st.ram, max = heap ? heap[1] : st.xmx || 1;
      const key = `${used}|${max}|${st.state}`;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      b.append(ring(st.state === 'stopped' ? 0 : used, max, { label: st.state === 'stopped' ? '–' : mb(used), sub: `of ${mb(max)}`, color: level(used / max, 0.75, 0.92, false) }));
      b.append(h('div.w-foot', { style: { justifyContent: 'center' }, text: heap ? 'used by Java' : st.ram ? `${mb(st.ram)} in all` : 'stopped' }));
    },
  },
  cpu: {
    update(t, st, ctx) {
      const cores = ctx.info?.cores || 1;
      const v = st.state === 'stopped' ? null : st.cpu / cores;
      const key = `${Math.round(v ?? -1)}`;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      b.append(ring(v ?? 0, 100, { label: v == null ? '–' : Math.round(v) + '%', sub: `of ${cores} cores`, color: level(v, 60, 90, false) }));
      b.append(h('div.w-foot', { style: { justifyContent: 'center' }, text: v == null ? 'stopped' : `${Math.round(st.cpu)}% of one core` }));
    },
  },
  chart: {
    mount(t, ctx) {
      t.metric = 'players'; t.range = '1h';
      const box = h('div.chart');
      const seg = (opts, cur, set) => h('div.seg', opts.map(([v, l]) => h('button.seg-btn', { type: 'button', role: 'radio', 'aria-checked': String(v === cur()), on: { click: (e) => {
        set(v); e.currentTarget.parentElement.querySelectorAll('.seg-btn').forEach((x) => x.setAttribute('aria-checked', String(x === e.currentTarget))); load();
      } } }, l)));
      t.body.append(h('div.row', { style: { marginBottom: '8px', gap: '6px' } },
        seg([['players', 'Players'], ['tps', 'TPS'], ['ram', 'Memory'], ['cpu', 'CPU']], () => t.metric, (v) => { t.metric = v; }),
        seg([['1h', '1h'], ['24h', '24h'], ['7d', '7d']], () => t.range, (v) => { t.range = v; })), box);
      const units = { players: ['', 'Players online'], tps: ['', 'Ticks per second'], ram: [' MB', 'Memory'], cpu: ['%', 'CPU'] };
      const load = async () => {
        try {
          const d = await ctx.api('/stats?range=' + t.range);
          const [unit, label] = units[t.metric];
          line(box, { t: d.t, v: d[t.metric] }, {
            unit, label, max: t.metric === 'tps' ? 20 : undefined, whole: t.metric === 'players',
            format: t.metric === 'ram' ? (v) => mb(v) : t.metric === 'players' ? (v) => String(Math.round(v)) : undefined,
            color: t.metric === 'tps' ? 'rgb(var(--key))' : t.metric === 'players' ? 'rgb(var(--logo))' : t.metric === 'ram' ? 'rgb(var(--accent))' : 'rgb(var(--salute))',
          });
        } catch { /* next time */ }
      };
      load();
      const iv = setInterval(load, 15000);
      return () => clearInterval(iv);
    },
  },
  map: {
    mount(t, ctx) {
      const box = h('div.mini-map');
      const note = h('div.mini-note', { hidden: true });
      box.append(note);
      t.body.append(box);
      t.view = new MapView(box, ctx, { mini: true });
      t.view.onchange = (d) => {
        const any = d.worlds.some((w) => w.tiles.length) || d.players.some((p) => p.x != null);
        note.hidden = any;
        note.textContent = d.plugin ? 'The map grows as players explore' : 'A map needs a Paper server';
      };
      return () => t.view.stop();
    },
  },
  console: {
    mount(t, ctx) {
      // the newest lines at the bottom, older ones fading out at the top – never cut in half
      const log = h('div.mini-log');
      const inp = h('input', { placeholder: 'A command …', 'aria-label': 'Command', autocomplete: 'off', spellcheck: false });
      const form = h('form.mini-cmd', { on: { submit: async (e) => {
        e.preventDefault();
        const c = inp.value.trim();
        if (!c) return;
        try { await ctx.api('/console', { method: 'POST', body: { command: c } }); inp.value = ''; load(); }
        catch (err) { toast(err.code === 'external' ? 'Started outside Lotus – no console' : 'The server is not running', 'err'); }
      } } }, h('span.prompt', { text: '/' }), inp, h('button.icon-btn', { type: 'submit', 'aria-label': 'Send', style: { width: '30px', height: '30px' } }, icon('send', 16)));
      t.body.append(log, form);
      let since = 0;
      const load = async () => {
        try {
          const d = await ctx.api('/console?since=' + since);
          if (d.last < since) { since = 0; clear(log); }
          for (const l of d.lines) log.append(h('div.l.' + l.k, { text: l.t.replace(/^\[(\d\d:\d\d):\d\d [A-Z]+\]: /, '$1  '), title: l.t }));
          since = d.last;
          while (log.childElementCount > 40) log.firstChild.remove();
          form.hidden = !d.canSend;
        } catch { /* next time */ }
      };
      load();
      const iv = setInterval(load, 2000);
      return () => clearInterval(iv);
    },
  },
  address: {
    update(t, st) {
      const a = st.address;
      const key = JSON.stringify(a) + t.w.size;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      const rowOf = (ico, label, val) => h('div.list-row', { style: { padding: '6px 0' } }, icon(ico, 18), h('span.grow', h('div.faint', { style: { fontSize: '12px' }, text: label }), h('b', { text: val })),
        h('button.icon-btn', { type: 'button', 'aria-label': 'Copy ' + val, on: { click: () => copy(val, 'Address copied') } }, icon('copy', 17)));
      if (a.custom) b.append(rowOf('globe', 'Your address', a.custom));
      if (a.lan) b.append(rowOf('wifi', 'Same Wi-Fi', a.lan));
      if (t.w.size === 'm' || !a.lan) b.append(rowOf('cube', 'This computer', a.here));
      if (a.bedrock) b.append(rowOf('phone', `Bedrock · port ${a.bedrock.port}`, a.bedrock.ip));
    },
  },
  board: {
    mount(t, ctx) {
      const load = async () => {
        try {
          const d = await ctx.api('/board');
          const b = clear(t.body);
          if (t.w.size === 'l') {
            const c = h('canvas');
            b.append(h('div.mc-preview', { style: { flex: '1', padding: '10px' } }, c));
            sidebar(c, { title: d.titleLegacy, lines: d.lines, fill: { max: ctx.status?.max, online: ctx.status?.players ?? 0 } });
          } else {
            const top = d.tops.kills?.length ? ['kills', d.tops.kills] : d.tops.playtime?.length ? ['playtime', d.tops.playtime] : null;
            if (!top) { b.append(h('div.w-foot', { text: 'Fills up as people play' })); return; }
            b.append(h('div.muted', { style: { fontSize: '12px', marginBottom: '4px' }, text: top[0] === 'kills' ? 'Most kills' : 'Most playtime' }));
            const list = h('div.list');
            top[1].slice(0, 3).forEach((r, i) => list.append(h('div.list-row', { style: { padding: '4px 0' } }, h('b', { text: String(i + 1), style: { width: '14px' } }), head(r.uuid, 22), h('span.grow', { text: r.name }), h('b', { text: r.text }))));
            b.append(list);
          }
        } catch { /* next time */ }
      };
      load();
      const iv = setInterval(load, 20000);
      return () => clearInterval(iv);
    },
  },
  schedule: {
    update(t, st, ctx) {
      const cd = st.countdown, nx = st.next;
      const left = cd ? (cd.until - Date.now()) / 1000 : nx ? nx.at - Date.now() / 1000 : null;
      const key = [cd?.until, nx?.at, nx?.what, Math.ceil(left ?? 0), t.w.size].join('|');
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      if (nx || cd) {
        const what = { restart: 'Restart', update: 'Update', stop: 'Stop' }[(cd || nx).what] || 'Restart';
        b.append(h('div.big-num', { style: { fontSize: left < 3600 ? '38px' : '26px', fontVariantNumeric: 'tabular-nums' }, text: left < 3600 ? clockText(left) : new Date(nx.at * 1000).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) }));
        b.append(h('div.w-foot', icon('restart', 14), `${what}${nx?.by === 'daily' ? ' · every day' : ''}`,
          h('button.btn.small.ghost', { type: 'button', text: 'Cancel', on: { click: async () => {
            await ctx.api('/schedule', { method: 'POST', body: { action: 'cancel', id: (cd || nx).id } }); toast('Cancelled'); ctx.refresh();
          } } })));
      } else {
        b.append(h('div.muted', { text: 'Nothing planned' }));
        const quick = h('div.row', { style: { marginTop: 'auto', gap: '6px' } });
        for (const m of t.w.size === 'm' ? [5, 15, 60] : [5]) quick.append(h('button.btn.small', { type: 'button', text: m < 60 ? `${m} min` : '1 h', on: { click: async () => {
          if (st.state !== 'running') return toast('The server is not running', 'err');
          await ctx.api('/schedule', { method: 'POST', body: { action: 'plan', what: 'restart', minutes: m } });
          toast(`Restart in ${m < 60 ? m + ' minutes' : 'an hour'} – the players see a countdown`); ctx.refresh();
        } } }));
        b.append(quick);
      }
    },
  },
  announce: {
    mount(t, ctx) {
      const inp = h('input.input', { placeholder: 'Big text for everyone …', 'aria-label': 'Announcement', maxLength: 120 });
      const send = async (e) => {
        e.preventDefault();
        if (!inp.value.trim()) return;
        try {
          await ctx.api('/announce', { method: 'POST', body: { title: inp.value.trim() } });
          toast('Everyone sees it now'); inp.value = '';
        } catch (err) { toast(err.code === 'offline' ? 'The server is not running' : 'It could not be sent', 'err'); }
      };
      t.body.append(h('form.row', { style: { marginTop: 'auto', flexWrap: 'nowrap' }, on: { submit: send } }, inp,
        h('button.btn.primary', { type: 'submit', 'aria-label': 'Send' }, icon('send', 18))),
        h('div.w-foot', { style: { marginTop: '8px' } }, h('a', { href: '#', text: 'More styles', on: { click: (e) => { e.preventDefault(); ctx.go('schedule'); } } })));
    },
  },
  plugins: {
    update(t, st) {
      const key = `${st.pending}|${st.kind}`;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      if (!st.kind) { b.append(h('div.muted', { text: 'Vanilla runs no plugins' })); return; }
      b.append(h('div.big-num', { style: { fontSize: '30px' } }, icon('puzzle', 28)));
      b.append(h('div.w-foot', st.pending ? h('span', { style: { color: 'rgb(var(--salute))' }, text: `${st.pending} waiting for a restart` }) : h('span', { text: st.kind === 'mods' ? 'Find mods' : 'Find plugins' })));
    },
  },
  events: {
    update(t, st) {
      const ev = (st.events || []).slice().reverse();
      const key = ev.map((e) => e.t + e.kind + e.who).join(',') + t.w.size;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      if (!ev.length) { b.append(h('div.muted', { text: 'Joins, chat and goals show here' })); return; }
      const list = h('div.events');
      const ic = { join: 'door', leave: 'door', chat: 'send', goal: 'star', death: 'skull', ready: 'check', stop: 'stop' };
      for (const e of ev.slice(0, t.w.size === 'l' ? 14 : 5)) {
        const text = { join: `${e.who} joined`, leave: `${e.who} left`, chat: `${e.who}: ${e.text}`, goal: `${e.who} reached ${e.text}`, death: `${e.who} ${e.text}`, ready: 'The server is ready', stop: 'The server is stopping' }[e.kind] || e.text;
        list.append(h('div.event.' + e.kind, h('span.t', { text: e.t }), icon(ic[e.kind] || 'bell', 16), h('span.txt', { text })));
      }
      b.append(list);
    },
  },
  world: {
    update(t, st) {
      const w = (st.worlds || [])[0];
      const key = `${w?.time && Math.floor(w.time / 1000)}|${w?.storm}|${w?.thunder}|${st.worldKb}|${st.difficulty}|${t.w.size}`;
      if (t.key === key) return;
      t.key = key;
      const b = clear(t.body);
      const day = w ? w.time % 24000 < 12300 || w.time % 24000 > 23850 : null;
      const sky = w ? (w.thunder ? ['bolt', 'Thunder'] : w.storm ? ['rain', 'Rain'] : day ? ['sun', 'Day'] : ['moon', 'Night']) : ['cube', 'World'];
      b.append(h('div.row', { style: { gap: '12px' } }, h('span', { style: { color: 'rgb(var(--key2))' } }, icon(sky[0], 40)),
        h('div', h('div.state-text', { text: w ? sky[1] : cap(st.difficulty) }), h('div.muted', { text: st.worldKb > 0 ? mb(st.worldKb / 1024) + ' world' : '' }))));
      if (t.w.size === 'm' && w) b.append(h('div.w-foot', `${cap(st.difficulty)} · ${cap(st.gamemode)} · ${w.players ?? 0} in ${w.name}`));
    },
  },
};

function cap(s) { return s ? s[0].toUpperCase() + s.slice(1) : ''; }

export function pingBars(ms) {
  const n = ms == null || ms < 0 ? 0 : ms < 60 ? 5 : ms < 120 ? 4 : ms < 200 ? 3 : ms < 400 ? 2 : 1;
  const cls = n >= 4 ? 'good' : n >= 2 ? 'mid' : 'bad';
  return h('span.ping.' + cls, { title: ms == null ? 'ping unknown' : `${ms} ms` }, [3, 5, 7, 9, 12].map((hh, i) => h('i' + (i < n ? '.on' : ''), { style: { height: hh + 'px' } })));
}
