// Leaderboard: the scoreboard at the side of every player's screen, built from bricks – drag them in, put them in
// order, pick what each counts. Top lists come from Minecraft's own statistics, also for players who are offline.
import { h, clear, icon, head, toast, toggle, debounce, empty } from '../ui.js';
import { sidebar } from '../text.js';

const KINDS = {
  top: { label: 'Top list', icon: 'trophy', make: () => ({ kind: 'top', stat: 'kills', count: 3 }) },
  mine: { label: 'Own number', icon: 'star', make: () => ({ kind: 'mine', stat: 'playtime' }) },
  text: { label: 'Text', icon: 'text', make: () => ({ kind: 'text', text: '&7Have fun!' }) },
  space: { label: 'Space', icon: 'space', make: () => ({ kind: 'space' }) },
  online: { label: 'Players online', icon: 'users', make: () => ({ kind: 'online' }) },
  countdown: { label: 'Restart countdown', icon: 'hourglass', make: () => ({ kind: 'countdown' }) },
  address: { label: 'Address', icon: 'globe', make: () => ({ kind: 'address' }) },
};
const STAT_ICON = { kills: 'sword', deaths: 'skull', mobkills: 'mob', playtime: 'clock', money: 'coin', mined: 'pickaxe', jumps: 'jump',
  walked: 'walk', fish: 'fish', damage: 'bolt', kd: 'scale', level: 'level', trades: 'trade', diamonds: 'diamond' };

export async function mount(root, ctx) {
  let d = null, bricks = [], dragFrom = null;
  const list = h('div.board-list', { 'aria-label': 'The lines of the board, top to bottom' });
  const pal = h('div.palette-list');
  const canvas = h('canvas');
  const leaders = h('div.cols');
  const titleIn = h('input.input', { placeholder: 'Title – empty for the server’s name', maxLength: 120, 'aria-label': 'Title' });
  const c1 = h('input', { type: 'color', 'aria-label': 'First color', style: { width: '42px', height: '34px', border: '0', background: 'none' } });
  const c2 = h('input', { type: 'color', 'aria-label': 'Second color', style: { width: '42px', height: '34px', border: '0', background: 'none' } });
  const showBox = h('span');
  const note = h('div');
  root.append(h('div.page-head', h('h1', icon('trophy', 26), 'Leaderboard'), h('div.grow'), h('span.muted', { text: 'Show in the game' }), showBox),
    note,
    h('div.builder',
      h('div.card.stack', h('div.card-head', icon('layers', 17), 'Bricks'), pal, h('p.faint', { style: { fontSize: '12.5px' }, text: 'Drag a brick onto the board, or click it.' })),
      h('div.card.stack', h('div.card-head', icon('edit', 17), 'The board, top to bottom'),
        h('div.row', { style: { flexWrap: 'nowrap' } }, titleIn, c1, c2), list),
      h('div.stack', h('div.mc-preview', canvas), h('p.faint', { style: { fontSize: '12.5px', textAlign: 'center' }, text: 'What a player sees' }))),
    h('div.page-head', { style: { marginTop: '28px' } }, h('h2', { style: { display: 'flex', gap: '10px', alignItems: 'center' } }, icon('star', 22), 'Leaders')), leaders);

  for (const [k, v] of Object.entries(KINDS)) {
    const b = h('div.brick.k-' + k, { draggable: true, role: 'button', tabIndex: 0, 'aria-label': 'Add ' + v.label },
      icon(v.icon, 18), h('span', { text: v.label }));
    b.addEventListener('dragstart', (e) => { e.dataTransfer.setData('text/plain', 'new:' + k); dragFrom = null; });
    const add = () => { bricks.push(KINDS[k].make()); drawList(); save(); };
    b.addEventListener('click', add);
    b.addEventListener('keydown', (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); add(); } });
    pal.append(b);
  }

  // dropping: the line shows where it goes
  const marker = h('div.drop-line');
  const at = (y) => {
    const rows = [...list.querySelectorAll('.brick')];
    for (let i = 0; i < rows.length; i++) { const r = rows[i].getBoundingClientRect(); if (y < r.top + r.height / 2) return i; }
    return rows.length;
  };
  list.addEventListener('dragover', (e) => {
    e.preventDefault(); list.classList.add('over');
    const i = at(e.clientY); const rows = list.querySelectorAll('.brick');
    if (i < rows.length) list.insertBefore(marker, rows[i]); else list.append(marker);
  });
  list.addEventListener('dragleave', (e) => { if (!list.contains(e.relatedTarget)) { list.classList.remove('over'); marker.remove(); } });
  list.addEventListener('drop', (e) => {
    e.preventDefault(); list.classList.remove('over');
    const i = at(e.clientY); marker.remove();
    const what = e.dataTransfer.getData('text/plain');
    if (what.startsWith('new:')) bricks.splice(i, 0, KINDS[what.slice(4)].make());
    else if (dragFrom != null) {
      const [b] = bricks.splice(dragFrom, 1);
      bricks.splice(i > dragFrom ? i - 1 : i, 0, b);
    }
    dragFrom = null;
    drawList(); save();
  });

  function statSelect(b) {
    const s = h('select', { 'aria-label': 'What it counts', on: { change: () => { b.stat = s.value; if (b.stats) b.stats[0] = s.value; save(); drawList(); } } },
      d.stats.map((st) => h('option', { value: st.id, selected: st.id === b.stat, text: st.label })));
    return s;
  }
  // a top list can take turns with more numbers (every 8 seconds)
  function turns(b) {
    const more = (b.stats || [b.stat]).slice(1);
    const box = h('span.turns');
    more.forEach((st, k) => box.append(h('button.chip.small', { type: 'button', title: 'Remove', on: { click: () => { b.stats.splice(k + 1, 1); if (b.stats.length < 2) delete b.stats; drawList(); save(); } } },
      icon(STAT_ICON[st] || 'star', 13), d.stats.find((x) => x.id === st)?.label || st, icon('x', 12))));
    if (more.length < 5) {
      const add = h('select.add-turn', { 'aria-label': 'Take turns with', on: { change: () => { if (!add.value) return; b.stats = [...(b.stats || [b.stat]), add.value]; delete b.label; drawList(); save(); } } },
        h('option', { value: '', text: more.length ? '+ more' : '+ take turns with' }),
        d.stats.filter((st) => !(b.stats || [b.stat]).includes(st.id)).map((st) => h('option', { value: st.id, text: st.label })));
      box.append(add);
    }
    return box;
  }
  function labelIn(b, ph) {
    const t = h('input.txt.label-in', { value: b.label || '', maxLength: 40, placeholder: ph, 'aria-label': 'Its own label', on: { input: () => { b.label = t.value.replace(/\|/g, '/'); if (!b.label) delete b.label; save(); } } });
    return t;
  }

  function drawList() {
    clear(list);
    if (bricks.length > 15) bricks.length = 15;
    bricks.forEach((b, i) => {
      const k = KINDS[b.kind];
      const ctl = h('span.grow');
      if (b.kind === 'top') {
        const n = h('select', { 'aria-label': 'How many', on: { change: () => { b.count = +n.value; save(); } } },
          [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((x) => h('option', { value: x, selected: x === b.count, text: `Top ${x}` })));
        ctl.append(...[n, statSelect(b), b.stats ? null : labelIn(b, 'Heading'), turns(b)].filter(Boolean));
      } else if (b.kind === 'mine') ctl.append(statSelect(b), labelIn(b, 'Label'));
      else if (b.kind === 'text') {
        const t = h('input.txt', { value: b.text, maxLength: 120, 'aria-label': 'Text', placeholder: '&a green, {player}, {money}, %placeholder% …', on: { input: () => { b.text = t.value; save(); } } });
        ctl.append(t);
      } else ctl.append(h('span', { text: k.label }));
      const row = h('div.brick.k-' + b.kind, { draggable: true },
        h('span.handle', { 'aria-hidden': 'true' }, icon('drag', 16)), icon(b.kind === 'top' || b.kind === 'mine' ? STAT_ICON[b.stat] || k.icon : k.icon, 18), ctl,
        h('button.icon-btn', { type: 'button', 'aria-label': 'Up', disabled: i === 0, on: { click: () => { [bricks[i - 1], bricks[i]] = [bricks[i], bricks[i - 1]]; drawList(); save(); } } }, icon('down', 16, 'flip')),
        h('button.icon-btn', { type: 'button', 'aria-label': 'Remove', on: { click: () => { bricks.splice(i, 1); drawList(); save(); } } }, icon('x', 16)));
      row.querySelector('.flip').style.transform = 'rotate(180deg)';
      row.addEventListener('dragstart', (e) => { if (e.target.closest('input,select')) { e.preventDefault(); return; } dragFrom = i; e.dataTransfer.setData('text/plain', 'row'); });
      list.append(row);
    });
    if (!bricks.length) list.append(h('p.faint', { style: { padding: '20px', textAlign: 'center' }, text: 'Drag bricks here' }));
  }

  function preview() {
    const st = ctx.status || {};
    const sample = Object.keys(d.mine || {})[0];
    sidebar(canvas, { title: d.titleLegacy, lines: d.lines, scale: 2, page: Math.floor(Date.now() / 8000),
      fill: { online: st.players ?? 3, max: st.max ?? 20, mine: (d.mine || {})[sample] || {}, money: d.money || '1’250 ⛃', countdown: '§x§f§5§d§3§9§b⌛ §7Restart in §f4:59' } });
  }

  function drawLeaders() {
    clear(leaders);
    const shown = Object.entries(d.tops).filter(([, rows]) => rows.length);
    if (!shown.length) { leaders.append(h('div.card', empty('trophy', 'No numbers yet', 'Minecraft counts kills, deaths, playtime and more for every player. They show here once people have played.'))); return; }
    for (const [stat, rows] of shown) {
      const label = d.stats.find((s) => s.id === stat)?.label || stat;
      leaders.append(h('div.card', h('div.card-head', icon(STAT_ICON[stat] || 'star', 17), label),
        h('div.list', rows.slice(0, 5).map((r, i) => h('div.list-row', h('b', { text: String(i + 1), style: { width: '16px' } }), head(r.uuid, 26), h('span.grow', { text: r.name }), h('b', { text: r.text }))))));
    }
  }

  const save = debounce(async () => {
    try {
      d = await ctx.api('/board', { method: 'POST', body: { bricks, title: titleIn.value, colors: [c1.value, c2.value] } });
      preview();
    } catch { toast('The board was not saved', 'err'); }
  }, 350);
  titleIn.addEventListener('input', save);
  c1.addEventListener('input', save);
  c2.addEventListener('input', save);

  try { d = await ctx.api('/board'); } catch { root.append(empty('x', 'The leaderboard could not be loaded', '')); return; }
  bricks = d.bricks.map((b) => ({ ...b }));
  titleIn.value = d.title || '';
  c1.value = d.colors[0]; c2.value = d.colors[1];
  showBox.append(toggle(d.show, async (v) => {
    try { d = await ctx.api('/board', { method: 'POST', body: { show: v } }); toast(v ? 'The board shows in the game' : 'The board is hidden'); } catch { toast('That did not work', 'err'); }
  }, 'Show the board in the game'));
  if (!d.plugin) note.append(h('div.card', { style: { marginBottom: '16px' } }, h('div.row', icon('puzzle', 20), h('span.muted', { text: 'The board shows in the game on Paper servers – the Lotus plugin draws it. The numbers below work on every server.' }))));
  drawList(); preview(); drawLeaders();
  root.append(h('div.card.stack.board-help', { style: { marginTop: '16px' } }, h('div.card-head', icon('text', 17), 'In a text line'),
    h('p.muted', { text: '{player} {online} {max} {ping} {world} {money} are filled in for each player. With PlaceholderAPI on the server, its %placeholders% work too – and other plugins can show Lotus’ numbers:' }),
    h('div.code', '%lotus_balance%  %lotus_stat_kills%  %lotus_top_playtime_1_name%  %lotus_top_playtime_1_value%  %lotus_rank_kills%  %lotus_countdown%')));
  const iv = setInterval(() => { if (d.lines.some((l) => typeof l === 'object')) preview(); }, 8000);
  return () => clearInterval(iv);
}
