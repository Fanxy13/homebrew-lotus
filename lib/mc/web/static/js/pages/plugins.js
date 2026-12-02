// Plugins (Paper) or mods (Fabric): what is installed, what waits for the next restart, and the marketplace –
// Modrinth, only what fits this server. Add a few, then install them all with one restart. Drop a .jar anywhere.
import { h, clear, icon, mark, toast, sheet, ask, count, empty, debounce } from '../ui.js';

const CAT_ICON = {
  management: 'shield', utility: 'wand', economy: 'coin', social: 'users', 'game-mechanics': 'gauge', optimization: 'bolt',
  worldgen: 'map', minigame: 'star', adventure: 'compass', magic: 'spark', mobs: 'mob', technology: 'chip',
  transportation: 'walk', decoration: 'palette', storage: 'box',
};
const WHY = {
  vanilla: 'Vanilla servers cannot load plugins or mods', notjar: 'That is not a .jar file', none: 'That .jar is neither a plugin nor a mod',
  forge: 'That is a Forge mod – Lotus runs Paper plugins and Fabric mods', 'wrongkind:plugin': 'That is a plugin – this server runs mods (Fabric)',
  'wrongkind:mod': 'That is a mod – this server runs plugins (Paper)',
};

export async function mount(root, ctx) {
  let data = null, q = '', cat = '', offset = 0, results = [], total = 0, busy = new Set();
  const tray = h('div');
  const bedrockBox = h('div');
  const inst = h('div');
  const marketBox = h('div.market');
  const more = h('button.btn.ghost', { type: 'button', hidden: true, on: { click: () => search(true) } }, 'Show more');
  const searchIn = h('input.input', { placeholder: 'Search Modrinth', 'aria-label': 'Search plugins', type: 'search' });
  const cats = h('div.chips');
  const file = h('input', { type: 'file', accept: '.jar', multiple: true, hidden: true, on: { change: () => upload([...file.files]) } });
  const title = h('h1', icon('puzzle', 26), 'Plugins');
  root.append(h('div.page-head', title, h('div.grow'),
    h('button.btn.small', { type: 'button', on: { click: checkUpdates } }, icon('refresh', 16), 'Updates'),
    h('button.btn.small', { type: 'button', on: { click: () => file.click() } }, icon('upload', 16), 'Add a .jar'), file),
  tray, bedrockBox, inst,
  h('div.page-head', { style: { marginTop: '30px' } }, h('h2', { style: { display: 'flex', gap: '10px', alignItems: 'center' } }, icon('search', 22), 'Marketplace')),
  h('div.stack', h('div.input-icon', icon('search', 18), searchIn), cats, marketBox, h('div.row.center', more)));

  async function load() {
    try { data = await ctx.api('/plugins'); } catch { return; }
    clear(title).append(icon('puzzle', 26), data.kind === 'mods' ? 'Mods' : 'Plugins');
    searchIn.placeholder = data.kind === 'mods' ? 'Search mods on Modrinth' : 'Search plugins on Modrinth';
    drawTray(); drawBedrock(); drawInstalled();
    if (!cats.childElementCount && data.kind) {
      cats.append(chip('', 'Popular', 'star'));
      for (const c of data.categories) cats.append(chip(c, c.replace('-', ' ').replace(/^./, (m) => m.toUpperCase()), CAT_ICON[c] || 'box'));
    }
  }
  function chip(v, label, ic) {
    return h('button.chip', { type: 'button', 'aria-pressed': String(v === cat), on: { click: (e) => {
      cat = v; cats.querySelectorAll('.chip').forEach((c) => c.setAttribute('aria-pressed', String(c === e.currentTarget))); search();
    } } }, icon(ic, 15), label);
  }

  function drawTray() {
    clear(tray);
    const p = data.pending || [];
    if (!p.length) return;
    const list = h('div.plist');
    for (const r of p) list.append(item(r, h('button.icon-btn', { type: 'button', 'aria-label': 'Do not install ' + r.title, on: { click: async () => {
      await ctx.api('/plugins', { method: 'POST', body: { action: 'unqueue', id: r.id } }); load(); ctx.refresh();
    } } }, icon('x', 18)), r.from === 'upload' ? 'added by you' : `${r.version} · checked`));
    const running = data.running;
    tray.append(h('div.card.tray.stack', { style: { marginBottom: '18px' } },
      h('div.card-head', icon('hourglass', 17), h('span', { text: `${p.length} waiting for the next ${running ? 'restart' : 'start'}` }), h('span.grow'),
        running ? h('button.btn.small', { type: 'button', on: { click: () => install('later') } }, icon('clock', 16), 'In 5 minutes') : null,
        h('button.btn.small.primary', { type: 'button', on: { click: () => install('now') } }, icon(running ? 'restart' : 'download', 16), running ? 'Restart and install' : 'Install')),
      list));
  }

  async function install(when) {
    if (when === 'now' && data.running && ctx.status?.players && !(await ask(`Restart now? ${ctx.status.players} player${ctx.status.players === 1 ? ' is' : 's are'} online.`, { ok: 'Restart', detail: 'Or pick “In 5 minutes” – they see a countdown.' }))) return;
    try {
      const r = await ctx.api('/plugins', { method: 'POST', body: { action: 'install', when, minutes: 5 } });
      toast(r.installed ? `Installed: ${r.installed.join(', ')}` : r.planned ? 'Restart in 5 minutes – the players see a countdown' : 'Restarting – they are installed while it is stopped');
      load(); ctx.refresh();
    } catch { toast('That did not work', 'err'); }
  }

  function item(r, action, sub) {
    const ico = h('div.p-ico', r.icon ? h('img', { src: r.icon, alt: '', loading: 'lazy' }) : r.from === 'lotus' ? mark(26) : icon('puzzle', 22));
    return h('div.pitem', ico, h('div.p-txt', h('div.p-name', { text: r.name || r.title }), h('div.p-sub', { text: sub })), action);
  }

  // Bedrock players (phones, tablets, consoles, Windows): Geyser and Floodgate, with one click
  function drawBedrock() {
    clear(bedrockBox);
    const g = data.bedrock;
    if (!g || data.kind !== 'plugins') return;
    const head = h('div.bedrock-ico', icon('phone', 24));
    if (g.geyser) {
      const addr = `${data.lan || 'localhost'}${g.port === 19132 ? '' : ':' + g.port}`;
      bedrockBox.append(h('div.card.bedrock', head, h('div.grow',
        h('b', { text: 'Bedrock players can join' }),
        h('p.muted', { text: `In Minecraft on a phone, tablet, console or Windows: Servers → Add server → ${data.lan || 'this computer’s address'}, port ${g.port}.` + (g.floodgate ? ' No Java account needed – their names start with a dot (.Steve), also on the whitelist.' : '') }),
        h('p.faint', { text: `From outside your home network, forward UDP port ${g.port} on your router (Java players use TCP).` })),
        h('button.btn.small', { type: 'button', on: { click: () => navigator.clipboard?.writeText(addr).then(() => toast('Address copied')) } }, icon('copy', 15), addr)));
    } else if (g.waiting) {
      bedrockBox.append(h('div.card.bedrock', head, h('div.grow', h('b', { text: 'Geyser waits for the next restart' }),
        h('p.muted', { text: 'Then Bedrock players can join – install it now above, or let the next restart do it.' }))));
    } else {
      const btn = h('button.btn.primary', { type: 'button', on: { click: async () => {
        btn.disabled = true; btn.textContent = 'Getting Geyser and Floodgate …';
        try { await ctx.api('/plugins', { method: 'POST', body: { action: 'add', id: 'geyser' } }); toast('Geyser and Floodgate are ready – they come in with the next restart'); load(); }
        catch (e) { toast(e.data?.detail || 'GeyserMC did not answer – try again later', 'err'); btn.disabled = false; btn.textContent = 'Let Bedrock players join'; }
      } } }, icon('phone', 17), 'Let Bedrock players join');
      bedrockBox.append(h('div.card.bedrock', head, h('div.grow',
        h('b', { text: 'Bedrock players too?' }),
        h('p.muted', { text: 'Friends on a phone, tablet, Xbox, PlayStation, Switch or Windows can play here with Java players: Geyser translates between them, Floodgate lets them in without a Java account. Both come from GeyserMC, checked.' })), btn));
    }
  }

  function drawInstalled() {
    clear(inst);
    if (!data.kind) {
      inst.append(h('div.card', empty('puzzle', 'Vanilla runs no plugins', 'Paper plays the same worlds and runs plugins; Fabric runs mods. Make a new server of that kind to use them.')));
      marketBox.replaceChildren(); return;
    }
    const rows = data.installed || [];
    const card = h('div.card.stack', h('div.card-head', icon('check', 17), h('span', { text: rows.length ? `${rows.length} installed` : 'Installed' })));
    if (!rows.length) card.append(h('p.muted', { text: data.kind === 'mods' ? 'No mods yet – find some below, or drop a .jar here.' : 'No plugins yet – find some below, or drop a .jar here.' }));
    const list = h('div.plist');
    for (const r of rows) {
      const sub = r.from === 'lotus' ? 'Lotus’ own – the map, the board, titles' : `${r.version || ''}${r.from === 'own' ? ' · added by you' : ''}`;
      const del = r.from === 'lotus' ? null : h('button.icon-btn', { type: 'button', 'aria-label': 'Remove ' + r.name, on: { click: async () => {
        if (!(await ask(`Remove ${r.name}?`, { ok: 'Remove', danger: true, detail: 'It is gone after the next restart. Its settings folder stays, in case it comes back.' }))) return;
        try { await ctx.api('/plugins', { method: 'POST', body: { action: 'remove', file: r.file } }); toast(`${r.name} removed – gone after a restart`); load(); }
        catch { toast('It could not be removed', 'err'); }
      } } }, icon('trash', 18));
      list.append(item(r, del, sub));
    }
    card.append(list);
    inst.append(card);
  }

  async function search(next = false) {
    if (!data?.kind) return;
    offset = next ? offset + 24 : 0;
    if (!next) { marketBox.style.opacity = '0.5'; }
    try {
      const d = await ctx.api(`/market?q=${encodeURIComponent(q)}&category=${encodeURIComponent(cat)}&offset=${offset}`);
      results = next ? results.concat(d.hits) : d.hits;
      total = d.total;
      drawMarket();
    } catch (e) {
      marketBox.replaceChildren(h('div.card', empty('globe', 'Modrinth did not answer', 'Check the internet connection, then search again.')));
    }
    marketBox.style.opacity = '';
  }

  function drawMarket() {
    clear(marketBox);
    const have = new Set([...(data.installed || []).map((r) => r.id), ...(data.pending || []).map((r) => r.id)]);
    if (!results.length) marketBox.append(h('div.card', empty('search', 'Nothing found', `Nothing for Minecraft ${data.version} with these words.`)));
    for (const r of results) {
      const got = have.has(r.id);
      const btn = h('button.btn.small' + (got ? '.ghost' : '.soft'), { type: 'button', disabled: got || busy.has(r.id), on: { click: () => add(r, btn) } },
        icon(got ? 'check' : busy.has(r.id) ? 'hourglass' : 'plus', 16), got ? 'Added' : busy.has(r.id) ? 'Adding' : 'Add');
      marketBox.append(h('div.mitem',
        h('div.top-line', h('div.p-ico', { style: { width: '48px', height: '48px', borderRadius: '12px', background: 'var(--panel-3)', overflow: 'hidden', display: 'grid', placeItems: 'center', flex: 'none' } },
          r.icon ? h('img', { src: r.icon, alt: '', loading: 'lazy', style: { width: '100%', height: '100%', objectFit: 'cover' } }) : icon('puzzle', 22)),
        h('div', { style: { minWidth: '0' } }, h('b', { text: r.title }), h('div.faint', { style: { fontSize: '12.5px' }, text: r.author ? 'by ' + r.author : '' }))),
        h('p', { text: r.about }),
        h('div.foot', icon('download', 14), count(r.downloads), h('span.grow'), btn)));
    }
    more.hidden = results.length >= total || !results.length;
  }

  async function add(r, btn) {
    busy.add(r.id); drawMarket();
    try {
      const d = await ctx.api('/plugins', { method: 'POST', body: { action: 'add', id: r.id } });
      const extra = d.added.length > 1 ? ` (with ${d.added.slice(1).filter((x) => !x.startsWith('!')).join(', ')})` : '';
      toast(`${r.title} waits for the next restart${extra}`);
    } catch (e) { toast(e.data?.detail || 'It could not be added', 'err'); }
    busy.delete(r.id);
    await load(); drawMarket(); ctx.refresh();
  }

  async function upload(files) {
    for (const f of files) {
      if (!/\.jar$/i.test(f.name)) { toast(`${f.name} is not a .jar`, 'err'); continue; }
      try {
        const d = await ctx.api(`/upload?name=${encodeURIComponent(f.name)}`, { method: 'PUT', body: f, raw: true });
        toast(`${d.name} waits for the next restart`);
      } catch (e) { toast(WHY[e.code] || `${f.name} could not be added`, 'err'); }
    }
    file.value = '';
    load(); ctx.refresh();
  }

  async function checkUpdates() {
    toast('Asking Modrinth for newer versions …', 'info');
    try {
      const d = await ctx.api('/updates');
      if (!d.updates.length) return toast('Everything from Modrinth is up to date');
      const s = sheet('Updates', [
        h('div.list', d.updates.map((u) => h('div.list-row', icon('puzzle', 18), h('span.grow', h('b', { text: u.title }), h('div.faint', { text: `${u.version} → ${u.newer}` }))))),
        h('div.row.end', h('button.btn.primary', { type: 'button', on: { click: async () => {
          s.close();
          for (const u of d.updates) { try { await ctx.api('/plugins', { method: 'POST', body: { action: 'add', id: u.id } }); } catch { /* the next one */ } }
          toast('The updates wait for the next restart'); load(); ctx.refresh();
        } } }, icon('download', 18), 'Get them all')),
      ]);
    } catch { toast('Modrinth did not answer', 'err'); }
  }

  // drop .jar files anywhere on the page
  let hint = null;
  const over = (e) => { if ([...e.dataTransfer.items].some((i) => i.kind === 'file')) { e.preventDefault(); if (!hint) { hint = h('div.drop-hint', 'Drop the .jar to add it'); document.body.append(hint); } } };
  const leave = (e) => { if (!e.relatedTarget) { hint?.remove(); hint = null; } };
  const drop = (e) => { e.preventDefault(); hint?.remove(); hint = null; upload([...e.dataTransfer.files]); };
  document.addEventListener('dragover', over);
  document.addEventListener('dragleave', leave);
  document.addEventListener('drop', drop);

  searchIn.addEventListener('input', debounce(() => { q = searchIn.value.trim(); search(); }, 350));
  await load();
  search();
  return () => { document.removeEventListener('dragover', over); document.removeEventListener('dragleave', leave); document.removeEventListener('drop', drop); hint?.remove(); };
}
