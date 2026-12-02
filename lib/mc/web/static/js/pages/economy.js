// Economy: money, the shop (/shop, /sell, /money, /pay, /baltop) and its prices – from the server's own recipes,
// with the glitch check that closes every buy → craft → sell loop. The plugin keeps the money; this page sets it up,
// shows who has what, and changes prices one by one.
import { h, clear, icon, head, toast, toggle, slider, sheet, empty, debounce } from '../ui.js';

const CAT = {
  building: ['Building blocks', 'cube'], colored: ['Colored blocks', 'palette'], decoration: ['Decoration', 'star'],
  nature: ['Nature', 'leaf'], redstone: ['Redstone', 'bolt'], transport: ['Transport', 'compass'], food: ['Food', 'food'],
  tools: ['Tools and armor', 'pickaxe'], ores: ['Ores and minerals', 'diamond'], mobs: ['Mob drops', 'mob'],
  nether: ['Nether and End', 'moon'], utility: ['Utility', 'box'], books: ['Enchanted books', 'book'], misc: ['Other things', 'more'],
};

export function money(cents, symbol = '⛃', decimals = true) {
  const whole = Math.floor(Math.abs(cents) / 100), frac = Math.abs(cents) % 100;
  let s = String(whole).replace(/\B(?=(\d{3})+(?!\d))/g, '’');
  if (decimals && frac) s += '.' + String(frac).padStart(2, '0');
  return (cents < 0 ? '−' : '') + s + (symbol ? ' ' + symbol : '');
}

export async function mount(root, ctx) {
  let d = await ctx.api('/economy');
  root.append(h('div.page-head', h('h1', icon('coin', 26), 'Economy')));
  if (!d.plugin) {
    root.append(h('div.card', empty('coin', 'Money needs a Paper server', 'The shop, /sell and /pay come with the Lotus plugin, which runs on Paper. Vanilla and Fabric servers have no plugins.')));
    return;
  }
  const v = d.values;
  const fmt = (c) => money(c, v.symbol, v.decimals === 'on');
  const hero = h('div.eco-hero.card');
  const body = h('div.eco-body');
  root.append(hero, body);

  async function set(key, value, quiet) {
    try {
      const r = await ctx.api('/economy', { method: 'POST', body: { [key]: value } });
      if (r.bad?.[key]) return toast('That value does not fit', 'err');
      v[key] = typeof value === 'boolean' ? (value ? 'on' : 'off') : String(value);
      if (r.restart) toast('Saved – dupes change with the next start', 'info', { label: 'Restart now', run: () => ctx.power('restart') });
      else if (!quiet) toast('Saved');
      if (['sell-ratio', 'dupe-ratio', 'allow-dupes'].includes(key)) loadPrices();
      if (key === 'on' || key === 'symbol' || key === 'decimals') draw();
    } catch { toast('It was not saved', 'err'); }
  }

  function drawHero() {
    const on = v.on === 'on';
    const live = d.running ? (d.liveOn ? `${d.shopItems ?? 0} items in the shop` : on ? 'Starts in a moment …' : 'Off') : 'The server is stopped – it starts with it';
    clear(hero).append(
      h('div.eco-coin', icon('coin', 30)),
      h('div.grow',
        h('h2', { text: 'Money and a shop' }),
        h('p.muted', { text: 'Players buy and sell nearly every item with /shop, sell with /sell, pay each other with /pay and see the richest with /baltop. Really rare things – elytras, netherite, beacons, spawn eggs – are not for sale.' }),
        h('div.row.eco-status', h('span.tag' + (d.liveOn ? '.live' : ''), { text: live }),
          d.otherEconomy ? h('span.tag', { text: 'Another plugin keeps the money now' }) : null,
          d.vault ? h('span.tag', { text: 'Vault: other plugins use it' }) : null)),
      toggle(on, (x) => set('on', x), 'Money and a shop'));
  }

  // ── The settings ──
  const row = (ico, name, sub, ctl, wide) => h('div.set-row' + (wide ? '.wide' : ''), h('div.s-ico', icon(ico, 19)),
    h('div.s-txt', h('div.s-name', name), sub ? h('div.s-sub', { text: sub }) : null),
    wide ? h('div.s-val', ctl.querySelector('output')) : h('div.s-ctl', ctl), wide ? h('div.s-wide', ctl) : null);
  const section = (ico, title, ...rows) => h('section.set-section', h('h2', icon(ico, 16), title), h('div.set-list', rows));
  const text = (key, width, max = 24) => h('input.input.set-input', { value: v[key], maxLength: max, style: { width }, 'aria-label': key, on: { change: (e) => set(key, e.target.value.trim()) } });
  const coins = (key) => h('div.row.coin-in', h('input.input.set-input', { type: 'number', min: 0, step: 1, value: parseFloat(v[key]) || 0, style: { width: '130px' }, 'aria-label': key, on: { change: (e) => set(key, e.target.value) } }), h('span.muted', { text: v.symbol }));
  const pct = (key, min, max) => slider({ min, max, step: 5, value: Math.round(parseFloat(v[key])), label: key, format: (n) => n + ' %', onChange: (n) => set(key, n + '%') });

  // ── The prices ──
  let P = null, cat = 'all', q = '', shown = 60;
  const table = h('div.price-list');
  const search = h('input.input', { placeholder: 'Find an item …', 'aria-label': 'Find an item', on: { input: debounce(() => { q = search.value.trim().toLowerCase(); shown = 60; drawPrices(); }, 150) } });
  const catChips = h('div.chips');
  const glitch = h('div.stack');

  let loaded = false;
  async function loadPrices() {
    try { P = await ctx.api('/prices'); } catch { P = null; }
    loaded = true;
    drawPrices(); drawGlitch();
  }
  function drawPrices() {
    clear(table); clear(catChips);
    if (!P) return table.append(h('p.muted', { text: loaded ? 'The prices could not be read.' : 'Getting the prices …' }));
    const n = {};
    for (const r of P.rows) n[r.cat] = (n[r.cat] || 0) + 1;
    catChips.append(h('button.chip', { type: 'button', 'aria-pressed': String(cat === 'all'), on: { click: () => { cat = 'all'; shown = 60; drawPrices(); } } }, `All ${P.rows.length}`));
    for (const c of P.cats) {
      if (!n[c]) continue;
      catChips.append(h('button.chip', { type: 'button', 'aria-pressed': String(cat === c), on: { click: () => { cat = c; shown = 60; drawPrices(); } } }, icon(CAT[c]?.[1] || 'box', 14), `${CAT[c]?.[0] || c} ${n[c]}`));
    }
    const rows = P.rows.filter((r) => (cat === 'all' || r.cat === cat) && (!q || r.name.toLowerCase().includes(q) || r.item.toLowerCase().includes(q)));
    if (!P.fromServer) table.append(h('p.faint', { text: 'These are Lotus’ prices for raw things only – everything else gets its price from the server’s recipes once it has run with the economy on.' }));
    table.append(h('div.price-row.price-head', h('span', { text: 'Item' }), h('span', { text: 'Buy' }), h('span', { text: 'Sell' }), h('span')));
    for (const r of rows.slice(0, shown)) {
      table.append(h('button.price-row' + (r.off ? '.off' : ''), { type: 'button', on: { click: () => edit(r) } },
        h('span.p-name', h('i.p-dot', { class: 'c-' + r.cat }), h('b', { text: r.name }),
          r.dupe ? h('span.tag.small', { title: 'Dupers make it without end – it sells for less, on the smaller daily amount', text: 'duped' }) : null,
          r.own ? h('span.tag.small.own', { text: 'own price' }) : null, r.off ? h('span.tag.small', { text: 'not in the shop' }) : null),
        h('span.p-buy', { text: r.buy ? fmt(r.buy) : '–' }), h('span.p-sell', { text: r.sell ? fmt(r.sell) : '–' }), icon('edit', 15)));
    }
    if (!rows.length) table.append(h('p.muted', { style: { padding: '12px 4px' }, text: 'No item like that in the shop.' }));
    if (rows.length > shown) table.append(h('div.row.center', h('button.btn.small.ghost', { type: 'button', on: { click: () => { shown += 120; drawPrices(); } } }, icon('down', 15), `${rows.length - shown} more`)));
  }
  function edit(r) {
    const buy = h('input.input', { type: 'number', min: 0, step: 0.01, value: (r.buy / 100).toFixed(2), 'aria-label': 'Buy' });
    const sell = h('input.input', { type: 'number', min: 0, step: 0.01, value: (r.sell / 100).toFixed(2), 'aria-label': 'Sell' });
    let off = r.off;
    const save = async (body) => {
      try {
        P = await ctx.api('/prices', { method: 'POST', body: { item: r.item, ...body } });
        s.close(); drawPrices(); drawGlitch();
        const now = P.rows.find((x) => x.item === r.item);
        const fix = (P.fixes || []).find((f) => f.item === r.item);
        toast(fix ? `Saved – the glitch check changed it: ${fix.why}` : now?.off ? `${r.name} is out of the shop` : 'Saved', fix ? 'info' : 'ok');
      } catch { toast('It was not saved', 'err'); }
    };
    const s = sheet(r.name, [
      h('div.cols-2.price-edit', h('div.field', h('label', { text: `Players buy it for (${v.symbol})` }), buy), h('div.field', h('label', { text: `The shop pays (${v.symbol})` }), sell)),
      h('p.faint', { text: `${CAT[r.cat]?.[0] || r.cat} · ${r.item}${r.dupe ? ' · made by dupers – sells on the smaller daily amount' : ''}${r.share ? ` · ${Math.round(r.share * 100)} % of it is duped things` : ''}${r.cat === 'books' ? ' · the shop sells books, it does not buy them' : ''}` }),
      h('div.row.between', h('span', { text: 'In the shop' }), toggle(!off, (x) => { off = !x; }, 'In the shop')),
      h('p.faint', { text: 'The glitch check still runs over your prices: a price that would make money from nothing is lowered again.' }),
      h('div.row.end',
        r.own ? h('button.btn.ghost', { type: 'button', on: { click: () => save({ reset: true }) } }, icon('refresh', 16), 'Lotus’ price') : null,
        h('button.btn.primary', { type: 'button', on: { click: () => save({ buy: buy.value, sell: sell.value, off }) } }, icon('check', 16), 'Save')),
    ]);
  }
  function drawGlitch() {
    clear(glitch);
    const fixes = P?.fixes || d.report?.fixes || [];
    const ok = (t) => h('div.check-row', icon('check', 16), h('span', { text: t }));
    glitch.append(
      ok('Nothing sells for more than it costs'),
      ok('No recipe turns bought things into more money – crafting, smelting and the stonecutter checked'),
      ok('No ore gives more with Fortune III than it costs'),
      ok('Emeralds do not sell – villagers hand them out for a stick'),
      ok('Only plain items sell: nothing named, enchanted, damaged or with things inside'),
      ok(`Each player sells for ${fmt((parseFloat(v['daily-limit']) || 0) * 100)} a day at most – farms and trading halls pay, but not without end`),
      v['allow-dupes'] === 'on' ? ok(`What dupers make sells for ${v['dupe-ratio']} of the price, up to ${fmt((parseFloat(v['dupe-limit']) || 0) * 100)} a day – and so does what is made from it`) : null);
    if (fixes.length) {
      glitch.append(h('div.card-head', { style: { marginTop: '12px' } }, icon('wand', 16), `Closed in this server’s prices: ${fixes.length}`));
      for (const f of fixes.slice(0, 12)) {
        glitch.append(h('div.fix-row', h('b', { text: niceName(f.item) }), h('span.muted', { text: `${f.price === 'buy' ? 'buy' : 'sell'} ${fmt(f.was)} → ${fmt(f.now)}` }), h('span.faint', { text: f.why })));
      }
    }
    if (P?.missing?.length) glitch.append(h('p.faint', { style: { marginTop: '10px' }, text: `Without a price (not in the shop): ${P.missing.slice(0, 8).map(niceName).join(', ')}${P.missing.length > 8 ? ' …' : ''}` }));
  }

  // ── Who has what ──
  const rich = h('div.list');
  const log = h('div.list.eco-log');
  function drawPeople() {
    clear(rich); clear(log);
    if (!d.richest.length) rich.append(h('p.faint', { text: d.values.on === 'on' ? 'Nobody has money yet – players get their start money when they join.' : 'The economy is off.' }));
    d.richest.forEach((p, i) => rich.append(h('div.list-row', h('span.rank', { text: String(i + 1) }), head(p.name, 26), h('span.grow', { text: p.name }), h('b', { text: fmt(p.cents) }),
      h('button.icon-btn', { type: 'button', 'aria-label': `Money of ${p.name}`, on: { click: () => give(p.name) } }, icon('edit', 16)))));
    const KIND = { buy: ['download', 'bought'], sell: ['upload', 'sold'], pay: ['send', ''], admin: ['crown', 'set by'], vault: ['puzzle', 'a plugin:'] };
    for (const e of d.log.slice(0, 25)) {
      const [ico] = KIND[e.kind] || ['coin'];
      log.append(h('div.list-row', icon(ico, 16), head(e.name, 22), h('span.grow', h('b', { text: e.name }), h('span.muted', { text: ' ' + describe(e) })),
        h('span' + (e.cents < 0 ? '.neg' : '.pos'), { text: (e.cents > 0 ? '+' : '') + fmt(e.cents) })));
    }
    if (!d.log.length) log.append(h('p.faint', { text: 'Nothing bought or sold yet.' }));
  }
  function give(name = '') {
    const who = h('input.input', { value: name, placeholder: 'Player', maxLength: 16, 'aria-label': 'Player' });
    const amt = h('input.input', { type: 'number', min: 0, step: 1, value: 100, 'aria-label': 'Amount' });
    const go = async (action) => {
      try {
        await ctx.api('/money', { method: 'POST', body: { name: who.value.trim(), action, amount: amt.value } });
        s.close(); toast(action === 'give' ? 'Given' : action === 'take' ? 'Taken' : 'Set');
        setTimeout(async () => { d = await ctx.api('/economy'); drawPeople(); }, 1500);
      } catch (e) {
        toast(e.code === 'player' ? 'Nobody with that name played here' : e.code === 'economy' ? 'The economy is not running on the server yet' : 'That did not work', 'err');
      }
    };
    const s = sheet('Money of a player', [h('div.cols-2', h('div.field', h('label', { text: 'Player' }), who), h('div.field', h('label', { text: `Amount (${v.symbol})` }), amt)),
      h('div.row.end', h('button.btn.ghost', { type: 'button', on: { click: () => go('take') } }, icon('x', 16), 'Take'),
        h('button.btn.ghost', { type: 'button', on: { click: () => go('set') } }, icon('edit', 16), 'Set to'),
        h('button.btn.primary', { type: 'button', on: { click: () => go('give') } }, icon('plus', 16), 'Give'))]);
  }

  function draw() {
    drawHero();
    clear(body).append(
      h('div.cols-2',
        h('div.settings',
          section('coin', 'Money',
            row('text', 'Name of the money', 'In the chat and the shop', text('currency', '160px')),
            row('coin', 'Symbol', 'Behind every amount', text('symbol', '80px', 8)),
            row('hash', 'Cents', 'Amounts like 12.50', toggle(v.decimals === 'on', (x) => set('decimals', x), 'Cents')),
            row('star', 'Start money', 'What a new player gets', coins('start'))),
          section('trade', 'Selling',
            row('scale', 'The shop pays', 'Of what an item costs', pct('sell-ratio', 5, 90), true),
            row('level', 'Most a player sells for a day', 'Then the shop buys again the next day', coins('daily-limit'))),
          section('refresh', 'Dupe farms',
            row('copy', 'Dupers work', 'TNT, carpets and rails with pistons, string with tripwire hooks, sand and concrete powder through end portals – Paper stops them otherwise', toggle(v['allow-dupes'] === 'on', (x) => set('allow-dupes', x), 'Dupers work')),
            row('scale', 'What duped things bring', 'Of the normal sell price – farms still pay, just less', pct('dupe-ratio', 5, 100), true),
            row('level', 'Most a day from duped things', 'Part of the daily amount above', coins('dupe-limit')))),
        h('div.stack',
          h('div.card', h('div.card-head', icon('shield', 17), 'Glitch check'), glitch),
          h('div.card', h('div.card-head', icon('crown', 17), 'Richest players', h('span.grow'), h('button.btn.small.ghost', { type: 'button', on: { click: () => give() } }, icon('plus', 15), 'Give or take')), rich,
            d.accounts ? h('p.faint', { style: { marginTop: '8px' }, text: `${d.accounts} players have ${fmt(d.total)} together` }) : null),
          h('div.card', h('div.card-head', icon('trade', 17), 'Lately'), log))),
      h('div.card.stack', { style: { marginTop: '16px' } }, h('div.card-head', icon('tag', 17), 'Prices', h('span.grow'), h('span.faint', { text: 'Click an item to change its price' })),
        h('div.row', search), catChips, table));
    drawPeople(); drawGlitch(); drawPrices();
  }
  draw();
  loadPrices();
  const iv = setInterval(async () => { try { d = await ctx.api('/economy'); drawHero(); drawPeople(); } catch { /* next time */ } }, 15000);
  return () => clearInterval(iv);
}

function niceName(id) { return String(id).toLowerCase().split('_').map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join(' '); }

function describe(e) {
  const b = /^ENCHANTED_BOOK@(?:[a-z0-9_.-]+:)?([a-z0-9_]+):(\d+) x1$/.exec(e.what || '');
  if (b) return `bought a book: ${niceName(b[1])} ${['', 'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X'][+b[2]] || b[2]}`;
  const m = /^([A-Z0-9_]+) x(\d+)$/.exec(e.what || '');
  if (e.kind === 'buy' && m) return `bought ${m[2]} ${niceName(m[1])}`;
  if (e.kind === 'sell' && m) return `sold ${m[2]} ${niceName(m[1])}`;
  if (e.kind === 'pay') return e.what.startsWith('to ') ? `paid ${e.what.slice(3)}` : `got money from ${e.what.slice(5)}`;
  if (e.kind === 'admin') return e.what.replace(' by ', ' – by ');
  if (e.kind === 'vault') return e.what === 'withdrawPlayer' ? 'paid a plugin' : 'got money from a plugin';
  return e.what;
}
