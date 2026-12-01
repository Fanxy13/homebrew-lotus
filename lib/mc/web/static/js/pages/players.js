// Players: who is online (with their hearts, place and ping), the whitelist, operators and bans – add and remove
// by name. While the server runs, Lotus types the command for you; while it is stopped, it writes its files.
import { h, clear, icon, head, toast, sheet, ask, segmented, toggle, empty, debounce } from '../ui.js';
import { pingBars } from './dashboard.js';

const TABS = [
  { value: 'online', label: 'Online', icon: 'users' },
  { value: 'whitelist', label: 'Whitelist', icon: 'shield' },
  { value: 'ops', label: 'Operators', icon: 'crown' },
  { value: 'banned', label: 'Banned', icon: 'ban' },
];
const MODES = [
  { value: 'survival', label: 'Survival', icon: 'heart' }, { value: 'creative', label: 'Creative', icon: 'cube' },
  { value: 'adventure', label: 'Adventure', icon: 'compass' }, { value: 'spectator', label: 'Spectator', icon: 'eye' },
];
const WHY = {
  name: 'That is not a Minecraft name (letters, numbers and _, at most 16)', unknown: 'Mojang does not know that name',
  external: 'This server was started outside Lotus – stop it and start it here to do that', offline: 'Only while the server runs',
  send: 'The command could not be sent',
};

export async function mount(root, ctx) {
  let tab = sessionStorage.getItem('lotus-players-tab') || 'online';
  let data = null;
  const body = h('div');
  root.append(h('div.page-head', h('h1', icon('users', 26), 'Players'), h('div.grow'),
    segmented(TABS, tab, (v) => { tab = v; sessionStorage.setItem('lotus-players-tab', v); draw(); }, { label: 'Lists' })), body);

  async function load() {
    try { data = await ctx.api('/players'); draw(); } catch { /* next time */ }
  }

  async function act(action, name, extra = {}) {
    try {
      await ctx.api('/players', { method: 'POST', body: { action, name, ...extra } });
      const done = { 'whitelist-add': `${name} is on the whitelist`, 'whitelist-remove': `${name} is off the whitelist`, op: `${name} is an operator`,
        deop: `${name} is no operator any more`, ban: `${name} is banned`, pardon: `${name} may come back`, kick: `${name} was kicked`,
        gamemode: `${name} plays in ${extra.mode}`, message: 'Sent', 'whitelist-on': 'Only the whitelist may join now', 'whitelist-off': 'Everyone may join now' }[action];
      toast(done || 'Done');
      setTimeout(load, 700);
    } catch (e) { toast(WHY[e.code] || 'That did not work', 'err'); }
  }

  function draw() {
    clear(body);
    if (!data) return;
    if (tab === 'online') return drawOnline();
    if (tab === 'whitelist') return drawList('whitelist', data.whitelist, 'whitelist-add', 'whitelist-remove');
    if (tab === 'ops') return drawList('ops', data.ops, 'op', 'deop');
    return drawList('banned', data.banned, 'ban', 'pardon');
  }

  let lastOnline = '';
  function drawOnline() {
    const on = data.online || [];
    lastOnline = JSON.stringify(on);
    if (!on.length) {
      body.append(empty('users', data.state === 'running' ? 'Nobody is online' : 'The server is not running',
        data.state === 'running' ? `Friends join with ${ctx.status?.address?.custom || ctx.status?.address?.lan || 'localhost'}` : 'Start it, and the players who join show up here.'));
      return;
    }
    const ops = new Set((data.ops || []).map((o) => o.name.toLowerCase()));
    const grid = h('div.players-grid');
    for (const p of on) {
      const meta = h('div.meta-row');
      const mode = MODES.find((m) => m.value === p.mode);
      if (mode) meta.append(h('span', icon(mode.icon, 14), mode.label));
      if (p.world) meta.append(h('span', icon('pin', 14), p.x != null ? `${Math.round(p.x)}, ${Math.round(p.y)}, ${Math.round(p.z)}` : p.world));
      if (p.level != null) meta.append(h('span', icon('level', 14), `Level ${p.level}`));
      if (p.ping != null) meta.append(h('span', pingBars(p.ping), `${p.ping} ms`));
      const hearts = p.health != null ? h('div.hearts', { title: `${Math.round(p.health)} / 20` }, Array.from({ length: 10 }, (_, i) => h('i' + (p.health >= (i + 1) * 2 ? '' : p.health >= i * 2 + 1 ? '.h-half' : '.h-none')))) : null;
      grid.append(h('div.card.pcard', head(p.name, 56),
        h('div.who', h('div.name', p.name, ops.has(p.name.toLowerCase()) ? icon('crown', 16) : null), meta, hearts,
          p.since ? h('div.faint', { style: { fontSize: '12px', marginTop: '6px' }, text: `online since ${p.since}` }) : null),
        h('button.icon-btn', { type: 'button', 'aria-label': 'Actions for ' + p.name, on: { click: () => menu(p.name, ops.has(p.name.toLowerCase())) } }, icon('more', 20))));
    }
    body.append(grid);
  }

  function menu(name, isOp) {
    const wl = (data.whitelist || []).some((w) => w.name.toLowerCase() === name.toLowerCase());
    const s = sheet(name, [
      h('div.row', head(name, 48), h('b', { text: name })),
      h('div.label', { text: 'Game mode' }),
      segmented(MODES, (data.online.find((p) => p.name === name) || {}).mode, (v) => { act('gamemode', name, { mode: v }); }, { label: 'Game mode' }),
      h('div.menu',
        h('button', { type: 'button', on: { click: () => { s.close(); message(name); } } }, icon('send', 19), 'Send a message'),
        h('button', { type: 'button', on: { click: () => { s.close(); act(isOp ? 'deop' : 'op', name); } } }, icon('crown', 19), isOp ? 'Remove operator' : 'Make operator'),
        h('button', { type: 'button', on: { click: () => { s.close(); act(wl ? 'whitelist-remove' : 'whitelist-add', name); } } }, icon('shield', 19), wl ? 'Take off the whitelist' : 'Add to the whitelist'),
        h('button.danger', { type: 'button', on: { click: async () => { s.close(); if (await ask(`Kick ${name}?`, { ok: 'Kick', danger: true, detail: 'They can join again right away.' })) act('kick', name); } } }, icon('door', 19), 'Kick'),
        h('button.danger', { type: 'button', on: { click: () => { s.close(); ban(name); } } }, icon('ban', 19), 'Ban')),
    ]);
  }

  function message(name) {
    const inp = h('input.input', { placeholder: 'Your message', maxLength: 200 });
    const s = sheet('Message to ' + name, [inp, h('div.row.end', h('button.btn.primary', { type: 'button', on: { click: () => { if (inp.value.trim()) act('message', name, { reason: inp.value.trim() }); s.close(); } } }, icon('send', 18), 'Send'))]);
    inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); s.box.querySelector('.btn.primary').click(); } });
  }

  function ban(name) {
    const reason = h('input.input', { placeholder: 'Why (they see it) – optional', maxLength: 200 });
    const s = sheet('Ban ' + name, [reason, h('div.row.end',
      h('button.btn.ghost', { type: 'button', text: 'Cancel', on: { click: () => s.close() } }),
      h('button.btn.danger', { type: 'button', on: { click: () => { act('ban', name, { reason: reason.value.trim() }); s.close(); } } }, icon('ban', 18), 'Ban'))]);
  }

  function drawList(kind, rows, add, rem) {
    const card = h('div.card.stack');
    if (kind === 'whitelist') {
      card.append(h('div.row.between',
        h('div', h('b', { text: 'Only these players may join' }), h('div.muted', { text: data.whitelistOn ? 'On – everyone else is turned away' : 'Off – anyone with the address can join' })),
        toggle(data.whitelistOn, (v) => act(v ? 'whitelist-on' : 'whitelist-off', ''), 'Whitelist')));
    }
    const name = h('input.input', { placeholder: 'Minecraft name', maxLength: 16, autocomplete: 'off', spellcheck: false, 'aria-label': 'Minecraft name', list: 'known-players' });
    const reason = kind === 'banned' ? h('input.input', { placeholder: 'Why – optional', maxLength: 200, style: { maxWidth: '260px' } }) : null;
    const preview = h('span', head('', 40));
    name.addEventListener('input', debounce(() => { preview.replaceChildren(head(name.value.trim() || '', 40)); }, 450));
    const known = h('datalist#known-players', (data.known || []).map((k) => h('option', { value: k.name })));
    const go = (e) => {
      e.preventDefault();
      const n = name.value.trim();
      if (!/^[A-Za-z0-9_]{1,16}$/.test(n)) return toast(WHY.name, 'err');
      act(add, n, reason ? { reason: reason.value.trim() } : {});
      name.value = ''; if (reason) reason.value = '';
      preview.replaceChildren(head('', 40));
    };
    card.append(h('form.add-row', { on: { submit: go } }, preview, name, reason, known,
      h('button.btn.primary', { type: 'submit' }, icon('plus', 18), kind === 'banned' ? 'Ban' : 'Add')));
    if (!rows.length) card.append(h('p.muted', { text: { whitelist: 'Nobody on the whitelist yet.', ops: 'No operators yet – they can use every command.', banned: 'Nobody is banned.' }[kind] }));
    const list = h('div.list');
    for (const r of rows) {
      list.append(h('div.list-row', head(r.uuid || r.name, 32), h('span.grow', h('b', { text: r.name }), r.reason ? h('div.faint', { text: r.reason }) : null),
        h('button.btn.small.ghost', { type: 'button', on: { click: () => act(rem, r.name) } }, icon(kind === 'banned' ? 'check' : 'x', 15), kind === 'banned' ? 'Pardon' : 'Remove')));
    }
    card.append(list);
    if (data.state !== 'stopped' && data.state !== 'crashed' && !data.canSend) card.append(h('p.faint', { text: 'Started outside Lotus: changes wait until it is started from Lotus.' }));
    body.append(card);
  }

  await load();
  const off = ctx.onStatus((st) => {
    if (tab === 'online' && JSON.stringify(st.online || []) !== lastOnline && data) { data.online = st.online || []; data.state = st.state; draw(); }
  });
  const iv = setInterval(() => { if (tab !== 'online') return; load(); }, 10000);
  return () => { off(); clearInterval(iv); };
}
