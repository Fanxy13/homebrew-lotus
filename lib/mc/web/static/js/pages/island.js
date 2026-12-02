// Island: the spawn island in the sky – pick a design (or upload a .litematic, or start from a 3×3 and build it
// yourself), its height and place; the plugin builds it, keeps it as it is (only creative mode changes it), puts
// everyone's spawn on it, brings back up who falls off, and gives the spawn elytra: jump off, press space, glide.
import { h, clear, icon, toast, toggle, slider, empty, ask } from '../ui.js';

export async function mount(root, ctx) {
  let d = await ctx.api('/island');
  root.append(h('div.page-head', h('h1', icon('island', 26), 'Island')));
  if (!d.plugin) {
    root.append(h('div.card', empty('island', 'The island needs a Paper server', 'The Lotus plugin builds it and keeps it safe – it runs on Paper. Vanilla and Fabric servers have no plugins.')));
    return;
  }
  const v = d.values;
  const hero = h('div.eco-hero.card');
  const gallery = h('div.designs');
  const rows = h('div.settings');
  root.append(hero, h('div.card-head.section-title', icon('image', 17), 'Designs', h('span.grow'), uploadBtn()), gallery, rows);

  async function set(body, quiet) {
    try {
      const r = await ctx.api('/island', { method: 'POST', body });
      const bad = Object.keys(r.bad || {});
      if (bad.length) return toast('That value does not fit', 'err');
      Object.assign(v, Object.fromEntries(Object.entries(body).filter(([k]) => k !== 'rebuild').map(([k, x]) => [k, typeof x === 'boolean' ? (x ? 'on' : 'off') : String(x)])));
      if (!quiet) toast(d.running ? 'Saved – the server takes it over in a few seconds' : 'Saved – it is built when the server starts');
      reload();
    } catch { toast('It was not saved', 'err'); }
  }

  function drawHero() {
    const on = v.on === 'on';
    const live = d.live;
    const want = d.want;
    let state = 'Off';
    if (on) {
      if (!d.running) state = 'Built when the server starts';
      else if (!live) state = 'Waiting for the plugin …';
      else if (live.building) state = 'Building …';
      else if (want && live.built === want && live.spawn) state = `Ready – the spawn is at ${live.spawn.join(' ')}`;
      else state = 'Building in a moment …';
    }
    clear(hero).append(
      h('div.eco-coin', icon('island', 30)),
      h('div.grow',
        h('h2', { text: 'A spawn island in the sky' }),
        h('p.muted', { text: 'Everyone starts on it, and comes back to it. Only creative mode can change it; who falls off without flying is brought back up; /spawn leads home. With the spawn elytra, players jump off and glide to their base.' }),
        h('div.row.eco-status', h('span.tag' + (on && live?.spawn && live.built === want ? '.live' : ''), { text: state }))),
      toggle(on, (x) => set({ on: x }), 'Spawn island'));
  }

  function drawDesigns() {
    clear(gallery);
    for (const ds of d.designs) {
      const chosen = ds.id === v.design;
      const card = h('button.design' + (chosen ? '.on' : ''), { type: 'button', 'aria-pressed': String(chosen), disabled: !ds.ok, on: { click: () => { if (!chosen) set({ design: ds.id }); } } },
        h('div.d-pic', ds.ok ? h('img', { src: `/api/servers/${encodeURIComponent(ctx.sid)}/island/designs/${ds.id}.png`, alt: '', loading: 'lazy' }) : icon('x', 30)),
        h('div.d-txt', h('b', { text: ds.name }), h('span.faint', { text: ds.ok ? `${ds.size[0]} × ${ds.size[2]} · ${ds.blocks.toLocaleString()} blocks` : ds.why || 'It cannot be read' }),
          ds.description ? h('span.muted.d-about', { text: ds.description }) : null),
        chosen ? h('span.d-check', icon('check', 16)) : null);
      const wrap = h('div.design-wrap', card);
      if (ds.own) {
        wrap.append(h('button.icon-btn.d-del', { type: 'button', 'aria-label': `Remove ${ds.name}`, on: { click: async () => {
          if (!await ask(`Remove ${ds.name}?`, { ok: 'Remove', danger: true, detail: 'The file goes – an island built from it stays where it is.' })) return;
          try { await ctx.api(`/island/designs/${ds.id}`, { method: 'DELETE' }); reload(); }
          catch (e) { toast(e.code === 'chosen' ? 'It is the chosen one – pick another first' : 'It was not removed', 'err'); }
        } } }, icon('trash', 15)));
      }
      gallery.append(wrap);
    }
  }

  function uploadBtn() {
    const file = h('input', { type: 'file', accept: '.litematic', hidden: true, on: { change: () => { if (file.files[0]) upload(file.files[0]); file.value = ''; } } });
    return h('label.btn.small.ghost', { style: { cursor: 'pointer' } }, icon('upload', 15), 'Upload a .litematic', file);
  }
  async function upload(f) {
    if (!/\.litematic$/i.test(f.name)) return toast('Only Litematica files (.litematic)', 'err');
    try {
      const r = await ctx.api(`/island/upload?name=${encodeURIComponent(f.name)}`, { method: 'PUT', body: await f.arrayBuffer(), raw: true });
      d.designs = r.designs;
      toast(`${f.name} is there – click it to use it`);
      drawDesigns();
    } catch (e) { toast(e.data?.detail ? `It cannot be used: ${e.data.detail}` : 'It was not uploaded', 'err'); }
  }

  function drawRows() {
    const row = (ico, name, sub, ctl, wide) => h('div.set-row' + (wide ? '.wide' : ''), h('div.s-ico', icon(ico, 19)),
      h('div.s-txt', h('div.s-name', name), sub ? h('div.s-sub', { text: sub }) : null),
      wide ? h('div.s-val', ctl.querySelector('output')) : h('div.s-ctl', ctl), wide ? h('div.s-wide', ctl) : null);
    const section = (ico, title, ...r) => h('section.set-section', h('h2', icon(ico, 16), title), h('div.set-list', r));
    const sw = (key, label) => toggle(v[key] === 'on', (x) => set({ [key]: x }), label);
    const num = (key, ph) => h('input.input.set-input', { type: 'number', step: 1, value: v[key] ?? '', placeholder: ph, style: { width: '110px' }, 'aria-label': key, on: { change: (e) => set({ [key]: e.target.value }) } });
    const own = v.design === 'platform';
    clear(rows).append(
      own ? h('div.card.note', icon('wand', 18), h('span', { text: 'Your own island: the 3×3 is where it starts. Build around it in creative mode – everything within 48 blocks of it is protected like the island.' })) : null,
      section('island', 'Where',
        row('layers', 'Height', 'The lowest block of the island – clouds are at 192', slider({ min: 80, max: 300, step: 5, value: +v.height, label: 'Height', format: (n) => `y ${n}`, onChange: (n) => set({ height: n }) }), true),
        row('target', 'Over the point', 'Empty: over the world’s spawn', h('div.row', num('x', 'x'), num('z', 'z'))),
        row('refresh', 'Build it again', 'The island as it was – what was changed on it goes', h('button.btn.small', { type: 'button', on: { click: async () => {
          if (!await ask('Build the island again?', { ok: 'Build again', detail: 'Everything built on it or changed since goes back to the design.' })) return;
          set({ rebuild: true }, true); toast('It is built again in a few seconds');
        } } }, icon('refresh', 15), 'Build again'))),
      section('wings', 'The spawn elytra',
        row('wings', 'Glide from the island', 'Jump off and press space – flying without an elytra, until they land', sw('elytra', 'Spawn elytra')),
        row('bolt', 'Boost', 'F once while gliding', slider({ min: 10, max: 30, step: 1, value: Math.round(parseFloat(v.boost) * 10), label: 'Boost', format: (n) => `× ${(n / 10).toFixed(1)}`, onChange: (n) => set({ boost: (n / 10).toFixed(1) }) }), true)),
      section('shield', 'Safe',
        row('jump', 'Back up when falling off', 'Who falls without flying lands on the island again', sw('rescue', 'Back up')),
        row('heart', 'Always respawn on the island', 'Also players with a bed or a respawn anchor', sw('always', 'Always respawn'))));
  }

  async function reload() {
    try { d = await ctx.api('/island'); Object.assign(v, d.values); } catch { return; }
    drawHero(); drawDesigns(); drawRows();
  }
  drawHero(); drawDesigns(); drawRows();
  const iv = setInterval(async () => { try { d = await ctx.api('/island'); drawHero(); } catch { /* next time */ } }, 5000);
  return () => clearInterval(iv);
}
