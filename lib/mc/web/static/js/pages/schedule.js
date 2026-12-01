// Timer: restarts and updates at a time, with a countdown for the players (in the leaderboard, in the chat, and
// the last five seconds as big numbers) – and announcements: big text in the middle of every screen.
import { h, clear, icon, toast, segmented, toggle, slider, clockText, debounce } from '../ui.js';
import { titleScreen } from '../text.js';

const WHAT = [{ value: 'restart', label: 'Restart', icon: 'restart' }, { value: 'update', label: 'Update', icon: 'download' }, { value: 'stop', label: 'Stop', icon: 'stop' }];

export async function mount(root, ctx) {
  let d = await ctx.api('/schedule');
  let what = 'restart';
  const cdBox = h('div');
  const upcoming = h('div.list');
  root.append(h('div.page-head', h('h1', icon('clock', 26), 'Timer')), cdBox);

  // ── Plan one ──
  const at = h('input.input', { type: 'time', style: { maxWidth: '140px' }, 'aria-label': 'At' });
  const plan = async (body) => {
    try {
      await ctx.api('/schedule', { method: 'POST', body: { action: 'plan', what, ...body } });
      toast(`${WHAT.find((w) => w.value === what).label} planned – the players see a countdown`);
      reload();
    } catch (e) { toast(e.code === 'past' ? 'That time has passed' : 'It was not planned', 'err'); }
  };
  const quick = h('div.chips', [1, 5, 15, 30, 60, 120].map((m) => h('button.chip', { type: 'button', on: { click: () => plan({ minutes: m }) } }, icon('hourglass', 14), m < 60 ? `${m} min` : `${m / 60} h`)));
  const atBtn = h('button.btn.small', { type: 'button', on: { click: () => {
    if (!at.value) return toast('Pick a time first', 'err');
    const [hh, mm] = at.value.split(':').map(Number);
    const t = new Date(); t.setHours(hh, mm, 0, 0);
    if (t < new Date()) t.setDate(t.getDate() + 1);
    plan({ at: Math.floor(t / 1000) });
  } } }, icon('check', 16), 'Plan');

  // ── Every day ──
  const dailyTime = h('input.input', { type: 'time', value: d.daily !== 'off' ? d.daily : '04:00', style: { maxWidth: '140px' }, 'aria-label': 'Every day at' });
  let dailyOn = d.daily !== 'off', dailyUpd = d.dailyUpdate;
  const saveDaily = async () => {
    await ctx.api('/schedule', { method: 'POST', body: { action: 'daily', time: dailyOn ? dailyTime.value : 'off', update: dailyUpd } });
    toast(dailyOn ? `Every day at ${dailyTime.value}` : 'No daily restart'); reload();
  };
  dailyTime.addEventListener('change', () => { if (dailyOn) saveDaily(); });

  // ── Warnings ──
  const WARN = [[1800, '30 min'], [600, '10 min'], [300, '5 min'], [120, '2 min'], [60, '1 min'], [30, '30 s'], [10, '10 s']];
  let warn = new Set(d.warn);
  const warnChips = h('div.chips', WARN.map(([s, l]) => h('button.chip', { type: 'button', 'aria-pressed': String(warn.has(s)), on: { click: async (e) => {
    warn.has(s) ? warn.delete(s) : warn.add(s);
    e.currentTarget.setAttribute('aria-pressed', String(warn.has(s)));
    await ctx.api('/schedule', { method: 'POST', body: { action: 'warn', warn: [...warn].map((x) => x + 's') } });
  } } }, l)));

  // ── Announce ──
  const tIn = h('input.input', { placeholder: 'Title – big', maxLength: 80, value: '<gradient:#ff8ab4:#ffd27a>Welcome!</gradient>', 'aria-label': 'Title' });
  const sIn = h('input.input', { placeholder: 'Subtitle – smaller, optional', maxLength: 120, value: '&7Have fun on the server', 'aria-label': 'Subtitle' });
  const scr = h('canvas');
  const drawTitle = debounce(() => titleScreen(scr, { title: tIn.value, subtitle: sIn.value, width: Math.min(640, scr.parentElement?.clientWidth || 560), height: 250 }), 80);
  tIn.addEventListener('input', drawTitle); sIn.addEventListener('input', drawTitle);
  const send = async () => {
    try { await ctx.api('/announce', { method: 'POST', body: { title: tIn.value, subtitle: sIn.value } }); toast('Everyone sees it now'); }
    catch (e) { toast(e.code === 'offline' ? 'The server is not running' : e.code === 'external' ? 'Started outside Lotus – it cannot be sent' : 'It could not be sent', 'err'); }
  };

  // ── Again and again ──
  let msgs = d.messages.slice();
  let every = parseInt(d.every, 10) || 0;
  const msgList = h('div.list');
  const saveMsgs = debounce(async () => {
    await ctx.api('/schedule', { method: 'POST', body: { action: 'announcements', every: every ? every + 'm' : 'off', messages: msgs } });
  }, 400);
  function drawMsgs() {
    clear(msgList);
    msgs.forEach((m, i) => {
      const inp = h('input.input', { value: m, maxLength: 300, 'aria-label': 'Message', on: { input: () => { msgs[i] = inp.value; saveMsgs(); } } });
      msgList.append(h('div.list-row', icon('megaphone', 17), inp, h('button.icon-btn', { type: 'button', 'aria-label': 'Remove', on: { click: () => { msgs.splice(i, 1); drawMsgs(); saveMsgs(); } } }, icon('x', 16))));
    });
    if (!msgs.length) msgList.append(h('p.faint', { text: 'No messages yet. Title | subtitle, one per line.' }));
  }

  root.append(h('div.cols',
    h('div.card.stack', h('div.card-head', icon('restart', 17), 'Plan a restart'),
      segmented(WHAT, what, (v) => { what = v; }, { label: 'What' }),
      h('p.faint', { style: { fontSize: '13px' }, text: 'An update gets the newest build of the server and puts in the plugins that wait.' }),
      h('div.label', { text: 'In' }), quick,
      h('div.label', { text: 'Or at' }), h('div.row', at, atBtn),
      h('div.card-head', { style: { marginTop: '10px' } }, icon('calendar', 17), 'Coming up'), upcoming),
    h('div.card.stack', h('div.card-head', icon('calendar', 17), 'Every day'),
      h('div.row.between', h('span', { text: 'Restart every day' }), toggle(dailyOn, (v) => { dailyOn = v; saveDaily(); }, 'Restart every day')),
      h('div.row.between', h('span', { text: 'At' }), dailyTime),
      h('div.row.between', h('span', { text: 'Update at the same time' }), toggle(dailyUpd, (v) => { dailyUpd = v; if (dailyOn) saveDaily(); }, 'Update too')),
      h('div.card-head', { style: { marginTop: '10px' } }, icon('bell', 17), 'Warn the players before'), warnChips,
      h('p.faint', { style: { fontSize: '13px' }, text: 'They read these in the chat; the last five seconds come as big numbers in the middle of the screen.' }))),
  h('div.page-head', { style: { marginTop: '28px' } }, h('h2', { style: { display: 'flex', gap: '10px', alignItems: 'center' } }, icon('megaphone', 22), 'Announce')),
  h('div.cols-2',
    h('div.card.stack', tIn, sIn, h('div.row', h('button.btn.primary', { type: 'button', on: { click: send } }, icon('send', 18), 'Show it to everyone')),
      h('p.faint', { style: { fontSize: '13px' }, text: 'Colors: &a green, &6 gold, &l bold, <gradient:#ff8ab4:#ffd27a>…</gradient>, <rainbow>…</rainbow>' })),
    h('div.title-box', scr)),
  h('div.card.stack', { style: { marginTop: '16px' } }, h('div.card-head', icon('refresh', 17), 'Again and again', h('span.grow'),
    h('button.btn.small', { type: 'button', on: { click: () => { msgs.push(`${tIn.value} | ${sIn.value}`); drawMsgs(); saveMsgs(); } } }, icon('plus', 15), 'Add the one above')),
  h('div.row', h('span', { style: { minWidth: '120px' }, text: 'Every' }), h('div', { style: { flex: '1' } }, slider({ min: 0, max: 120, step: 5, value: every, label: 'Every', format: (n) => (n ? `${n} min` : 'off'), onChange: (n) => { every = n; saveMsgs(); } }))),
  msgList));

  function drawUpcoming() {
    clear(upcoming);
    if (!d.upcoming.length) upcoming.append(h('p.faint', { text: 'Nothing planned' }));
    for (const p of d.upcoming) {
      const w = WHAT.find((x) => x.value === p.what);
      upcoming.append(h('div.list-row', icon(w.icon, 18), h('span.grow', h('b', { text: w.label }), h('span.faint', { text: ' · ' + new Date(p.at * 1000).toLocaleString([], { weekday: 'short', hour: '2-digit', minute: '2-digit' }) + (p.by === 'daily' ? ' · every day' : p.by === 'ai' ? ' · by an AI' : '') })),
        h('button.btn.small.ghost', { type: 'button', on: { click: async () => { await ctx.api('/schedule', { method: 'POST', body: { action: 'cancel', id: p.id } }); toast('Cancelled'); reload(); } } }, icon('x', 15), 'Cancel')));
    }
  }
  function drawCountdown(st) {
    const cd = st?.countdown;
    clear(cdBox);
    if (!cd) return;
    const left = (cd.until - Date.now()) / 1000;
    cdBox.append(h('div.card.countdown-card', { style: { marginBottom: '16px' } }, h('div.cd', { text: clockText(left) }),
      h('div', { style: { flex: '1' } }, h('b', { text: `${cd.label} soon` }), h('div.muted', { text: 'The players see this countdown now.' })),
      h('button.btn.danger', { type: 'button', on: { click: async () => { await ctx.api('/schedule', { method: 'POST', body: { action: 'cancel', id: cd.id } }); toast('Cancelled – the players are told'); reload(); ctx.refresh(); } } }, icon('x', 17), 'Cancel')));
  }
  async function reload() { d = await ctx.api('/schedule'); drawUpcoming(); }

  drawUpcoming(); drawMsgs();
  requestAnimationFrame(drawTitle);
  const off = ctx.onStatus(drawCountdown);
  const iv = setInterval(() => drawCountdown(ctx.status), 1000);
  return () => { off(); clearInterval(iv); };
}
