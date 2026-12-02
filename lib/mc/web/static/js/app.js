// Lotus · Minecraft – the web panel: the rail of pages, the server at the top, a page in the middle.
// #/<server>/<page> is the address of a page; #/new is the setup for a new server.
import { api, h, clear, icon, mark, toast, sheet, ask, dur, clockText } from './ui.js';
import { lotusIcon } from './text.js';

const PAGES = [
  { id: 'dashboard', label: 'Home', icon: 'grid' },
  { id: 'players', label: 'Players', icon: 'users' },
  { id: 'map', label: 'Map', icon: 'map' },
  { id: 'console', label: 'Console', icon: 'terminal' },
  { id: 'plugins', label: 'Plugins', icon: 'puzzle' },
  { id: 'board', label: 'Board', icon: 'trophy' },
  { id: 'economy', label: 'Economy', icon: 'coin' },
  { id: 'island', label: 'Island', icon: 'island' },
  { id: 'events', label: 'Events', icon: 'mountain' },
  { id: 'look', label: 'Look', icon: 'palette' },
  { id: 'schedule', label: 'Timer', icon: 'clock' },
  { id: 'settings', label: 'Settings', icon: 'sliders' },
  { id: 'ai', label: 'AI', icon: 'spark', secondary: true },
  { id: 'file', label: 'lotus.txt', icon: 'file', secondary: true },
];

const S = {
  info: null, sid: null, page: null, status: null, mod: null, unmount: null, listeners: new Set(),
  timer: null, infoAt: 0, setup: null, lastState: null,
};

const view = document.getElementById('view');
const rail = document.getElementById('rail');
const top = document.getElementById('top');

// ── What a page gets ──
export const ctx = {
  get sid() { return S.sid; },
  get status() { return S.status; },
  get info() { return S.info; },
  api: (path = '', opts) => api(`/api/servers/${encodeURIComponent(S.sid)}${path}`, opts),
  go: (page) => { location.hash = `#/${encodeURIComponent(S.sid)}/${page}`; },
  onStatus(fn) { S.listeners.add(fn); return () => S.listeners.delete(fn); },
  refresh: () => poll(),
  power: (a) => power(a),
  newServer: () => { location.hash = '#/new'; },
  iconChanged: () => iconChanged(),
};

// ── Starting, stopping ──
async function power(action) {
  try {
    await ctx.api('/power', { method: 'POST', body: { action } });
    if (action === 'start') toast('Starting the server …', 'info');
    if (action === 'stop') toast('Stopping – the world is saved first', 'info');
    if (action === 'restart') toast('Restarting …', 'info');
  } catch (e) {
    if (e.code === 'eula') return eula();
    if (e.code === 'nostart') return toast('This folder has no start.command – set the server up again', 'err');
    toast(e.message === 'fifo' ? 'Lotus could not make the console pipe' : 'That did not work: ' + e.message, 'err');
  }
  poll();
}

function eula() {
  const s = sheet('The Minecraft EULA', [
    h('p', { text: 'Running a Minecraft server means agreeing to Mojang’s End User License Agreement. Read it, and start the server if you agree.' }),
    h('a.btn.ghost', { href: 'https://aka.ms/MinecraftEULA', target: '_blank', rel: 'noopener' }, icon('link', 18), 'Read the EULA'),
    h('div.row.end',
      h('button.btn.ghost', { type: 'button', text: 'Not now', on: { click: () => s.close() } }),
      h('button.btn.primary', { type: 'button', on: { click: async () => {
        s.close();
        await ctx.api('/power', { method: 'POST', body: { action: 'eula' } });
        power('start');
      } } }, icon('check', 18), 'I agree – start it')),
  ]);
}

// ── The rail ──
function drawRail() {
  clear(rail);
  rail.append(h('a.brand', { href: '#/', title: 'Lotus · Minecraft', 'aria-label': 'Lotus · Minecraft' }, mark(34)));
  const kind = S.status?.kind;
  for (const p of PAGES) {
    if (p.secondary && !rail.querySelector('.nav-sep')) rail.append(h('div.nav-sep'));
    const label = p.id === 'plugins' && kind === 'mods' ? 'Mods' : p.label;
    const a = h('a.nav-btn' + (p.secondary ? '.secondary' : ''), { href: `#/${encodeURIComponent(S.sid || '')}/${p.id}`, title: label },
      icon(p.icon, 22), h('span', { text: label }));
    if (S.page === p.id) a.setAttribute('aria-current', 'page');
    const wrap = h('div.nav-wrap', a);
    if (p.id === 'plugins' && S.status?.pending) wrap.append(h('span.nav-dot', { title: `${S.status.pending} waiting` }));
    rail.append(wrap);
  }
}

// ── The top bar ──
function serverIcon(id, size = 36) {
  const c = h('canvas.s-icon', { width: 64, height: 64 });
  c.style.width = c.style.height = size + 'px';
  const g = c.getContext('2d');
  g.imageSmoothingEnabled = false;
  lotusIcon(g, 0, 0, 64);
  const img = new Image();
  img.onload = () => { g.clearRect(0, 0, 64, 64); g.drawImage(img, 0, 0, 64, 64); };
  img.src = `/api/servers/${encodeURIComponent(id)}/icon?t=${S.iconAt || 0}`;
  return c;
}
export function iconChanged() { S.iconAt = Date.now(); drawTop(true); }

function stateWord(st) {
  return { running: 'Running', starting: 'Starting', preparing: 'Preparing', stopping: 'Stopping', stopped: 'Stopped', crashed: 'Stopped with an error' }[st] || st;
}

let topKey = '';
function drawTop(force) {
  const st = S.status;
  const sum = S.info?.servers?.find((s) => s.id === S.sid);
  const name = st?.name || sum?.name || S.sid || 'Minecraft';
  const state = st?.state || sum?.state || 'stopped';
  const cd = st?.countdown;
  const key = [S.sid, name, state, st?.players, st?.max, cd ? Math.ceil((cd.until - Date.now()) / 1000) : '', st?.stopFor > 20, S.iconAt].join('|');
  if (!force && key === topKey) return;
  topKey = key;
  clear(top);
  const sw = h('button.switcher', { type: 'button', title: 'Your servers', on: { click: pickServer } },
    S.sid ? serverIcon(S.sid) : null, h('span.s-name', { text: name }), icon('down', 18));
  const pill = h('span.pill.' + state, h('span.dot'), stateWord(state),
    state === 'running' && st ? h('span.faint', { text: ` · ${st.players}/${st.max}` }) : null);
  const items = [sw, pill, h('div.top-gap')];
  if (cd) {
    const left = (cd.until - Date.now()) / 1000;
    items.push(h('span.cd-chip', { title: `${cd.label} planned` }, icon('hourglass', 17), `${cd.label} in ${clockText(left)}`));
  }
  if (S.sid) {
    if (state === 'running' || state === 'starting' || state === 'preparing') {
      items.push(h('button.icon-btn', { type: 'button', title: 'Restart', 'aria-label': 'Restart', on: { click: async () => {
        if (st?.players && !(await ask(`Restart now? ${st.players} player${st.players === 1 ? ' is' : 's are'} online.`, { ok: 'Restart' }))) return;
        power('restart');
      } } }, icon('restart', 20)));
      items.push(h('button.icon-btn', { type: 'button', title: 'Stop', 'aria-label': 'Stop', on: { click: async () => {
        if (st?.players && !(await ask(`Stop the server? ${st.players} player${st.players === 1 ? ' is' : 's are'} online.`, { ok: 'Stop', danger: true }))) return;
        power('stop');
      } } }, icon('stop', 20)));
    } else if (state === 'stopping') {
      if (st?.stopFor > 20) items.push(h('button.btn.small.danger', { type: 'button', text: 'End it now', title: 'Java saves the world on this signal too', on: { click: () => power('kill') } }));
    } else {
      items.push(h('button.btn.primary.small', { type: 'button', on: { click: () => power('start') } }, icon('play', 16), 'Start'));
    }
  }
  top.append(...items);
}

function pickServer() {
  const list = h('div.list');
  const s = sheet('Your servers', [list, h('button.btn.soft', { type: 'button', on: { click: () => { s.close(); ctx.newServer(); } } }, icon('plus', 18), 'New server')]);
  for (const sv of S.info?.servers || []) {
    list.append(h('button.list-row', { type: 'button', style: { border: 0, background: 'none', textAlign: 'left', cursor: 'pointer' }, on: { click: () => { s.close(); location.hash = `#/${encodeURIComponent(sv.id)}/${S.page || 'dashboard'}`; } } },
      serverIcon(sv.id, 34), h('span.grow', h('b', { text: sv.name || sv.id }), h('div.faint', { text: `${sv.type} ${sv.version}` })),
      h('span.pill.' + sv.state, h('span.dot'), stateWord(sv.state))));
  }
}

// ── Polling: one request at a time – a poll asked for while one runs follows it ──
let polling = false, pollAgain = false;
async function poll() {
  if (polling) { pollAgain = true; return; }
  polling = true;
  clearTimeout(S.timer);
  try {
    if (S.sid) {
      try {
        const st = await ctx.api('');
        if (S.sid === st.id) {
          const was = S.status;
          S.status = st;
          if (was && was.state !== st.state) {
            if (st.state === 'running' && was.state !== 'running') toast(`${st.name} is running`, 'ok');
            if (st.state === 'crashed') toast('The server stopped with an error – the console shows why', 'err', { label: 'Console', run: () => ctx.go('console') });
            if (st.problem === 'port') toast(`Port ${st.address.port} is taken – is another server running?`, 'err');
          }
          if (!was || was.kind !== st.kind || !!was.pending !== !!st.pending) drawRail();
          drawTop();
          for (const fn of S.listeners) { try { fn(st); } catch (e) { console.error(e); } }
        }
      } catch (e) {
        if (e.status === 401) location.reload();
        if (e.status === 404) { polling = false; await loadInfo(); route(); return; }
      }
    }
    if (Date.now() - S.infoAt > 10000) loadInfo();
  } finally {
    polling = false;
  }
  if (pollAgain) { pollAgain = false; return poll(); }
  S.timer = setTimeout(poll, document.hidden ? 5000 : 1500);
}

async function loadInfo() {
  try {
    S.info = await api('/api/info');
    S.infoAt = Date.now();
  } catch (e) {
    if (e.status === 401) location.reload();
  }
}

// ── Pages ──
async function route() {
  const parts = location.hash.replace(/^#\/?/, '').split('/').map(decodeURIComponent);
  if (!S.info) await loadInfo();
  const servers = S.info?.servers || [];
  if (parts[0] === 'new' || (!servers.length && parts[0] !== 'new')) return openSetup(!servers.length);
  closeSetup();
  let sid = parts[0];
  if (!servers.some((s) => s.id === sid)) {
    sid = localStorage.getItem('lotus-mc-server');
    if (!servers.some((s) => s.id === sid)) sid = (servers.find((s) => s.state === 'running') || servers[0]).id;
    location.replace(`#/${encodeURIComponent(sid)}/${parts[1] || 'dashboard'}`);
    return;
  }
  const page = PAGES.some((p) => p.id === parts[1]) ? parts[1] : 'dashboard';
  const changed = sid !== S.sid;
  if (changed) { S.sid = sid; S.status = null; localStorage.setItem('lotus-mc-server', sid); }
  if (!changed && page === S.page && S.mod) return;
  S.page = page;
  S.unmount?.();
  S.unmount = null;
  S.listeners.clear();
  drawRail();
  drawTop(true);
  clear(view);
  view.scrollTop = 0;
  if (changed || !S.status) await poll();
  try {
    const mod = await import(`./pages/${page}.js`);
    if (S.page !== page) return;
    S.mod = mod;
    S.unmount = await mod.mount(view, ctx) || null;
    if (S.status) for (const fn of S.listeners) fn(S.status);
  } catch (e) {
    console.error(e);
    view.append(h('div.empty', icon('x', 30), h('h3', { text: 'This page could not be loaded' }), h('p.muted', { text: String(e.message || e) })));
  }
  view.focus({ preventScroll: true });
}

async function openSetup(first) {
  if (S.setup) return;
  const mod = await import('./pages/setup.js');
  S.setup = mod.open({
    first,
    done: async (sid) => {
      closeSetup();
      await loadInfo();
      location.hash = sid ? `#/${encodeURIComponent(sid)}/dashboard` : '#/';
    },
    cancel: () => { closeSetup(); history.length > 1 ? history.back() : (location.hash = '#/'); },
  });
}
function closeSetup() { S.setup?.close(); S.setup = null; }

window.addEventListener('hashchange', route);
document.addEventListener('visibilitychange', () => { if (!document.hidden) poll(); });
setInterval(() => { if (S.status?.countdown) drawTop(); }, 1000);
route();
export { power, drawTop, dur };
