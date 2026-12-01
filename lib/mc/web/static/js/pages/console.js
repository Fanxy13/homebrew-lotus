// Console: what the server writes, live and colored, and a line to type commands into (↑ brings earlier ones).
import { h, clear, icon, toast } from '../ui.js';

const QUICK = [
  ['sun', 'Day', 'time set day'], ['moon', 'Night', 'time set night'], ['sun', 'Clear sky', 'weather clear'],
  ['rain', 'Rain', 'weather rain'], ['check', 'Save', 'save-all'], ['users', 'Who is on', 'list'],
];
const COMMANDS = ['gamemode survival ', 'gamemode creative ', 'give ', 'tp ', 'time set day', 'time set night', 'weather clear',
  'whitelist add ', 'whitelist remove ', 'op ', 'deop ', 'kick ', 'ban ', 'pardon ', 'say ', 'difficulty ', 'gamerule ',
  'effect give ', 'xp add ', 'kill ', 'spawnpoint ', 'setworldspawn', 'list', 'save-all', 'tps', 'plugins'];

export async function mount(root, ctx) {
  let since = 0, filter = 'all', follow = true, hist = [], hi = -1, asChat = false;
  const log = h('div.log', { role: 'log', 'aria-live': 'off' });
  const inp = h('input', { placeholder: 'Type a command, like time set day', 'aria-label': 'Command', autocomplete: 'off', spellcheck: false, list: 'mc-commands' });
  const prompt = h('span.prompt', { text: '/' });
  const chatBtn = h('button.icon-btn', { type: 'button', title: 'Chat as the server', 'aria-label': 'Chat as the server', 'aria-pressed': 'false', on: { click: () => {
    asChat = !asChat; chatBtn.classList.toggle('on', asChat); chatBtn.setAttribute('aria-pressed', String(asChat));
    prompt.textContent = asChat ? '>' : '/'; inp.placeholder = asChat ? 'Say something to everyone' : 'Type a command, like time set day'; inp.focus();
  } } }, icon('send', 18));
  const form = h('form.cmdline', { on: { submit: send } }, prompt, inp, h('datalist#mc-commands', COMMANDS.map((c) => h('option', { value: c }))), chatBtn,
    h('button.btn.primary.small', { type: 'submit' }, 'Send'));
  const off = h('div.cmdline', { hidden: true }, icon('terminal', 18), h('span.muted', { text: '' }));
  const followBtn = h('button.chip', { type: 'button', 'aria-pressed': 'true', on: { click: () => { follow = !follow; followBtn.setAttribute('aria-pressed', String(follow)); if (follow) log.scrollTop = log.scrollHeight; } } }, icon('down', 15), 'Follow');
  const chips = h('div.chips', [['all', 'Everything'], ['chat', 'Chat and players'], ['problems', 'Problems']].map(([v, l]) => h('button.chip', { type: 'button', 'aria-pressed': String(v === filter), on: { click: (e) => {
    filter = v; chips.querySelectorAll('.chip').forEach((c) => c.setAttribute('aria-pressed', String(c === e.currentTarget))); apply();
  } } }, l)));
  const quick = h('div.chips', QUICK.map(([ic, l, c]) => h('button.chip', { type: 'button', title: '/' + c, on: { click: () => run(c) } }, icon(ic, 15), l)));
  root.append(h('div.page-head', h('h1', icon('terminal', 26), 'Console'), h('div.grow'), chips, followBtn),
    h('div.console', log, form, off), h('div', { style: { marginTop: '12px' } }, quick));

  log.addEventListener('scroll', () => {
    const atEnd = log.scrollHeight - log.scrollTop - log.clientHeight < 30;
    if (atEnd !== follow) { follow = atEnd; followBtn.setAttribute('aria-pressed', String(follow)); }
  });

  const show = (k) => filter === 'all' || (filter === 'chat' && ['chat', 'join', 'leave', 'death', 'goal', 'cmd'].includes(k)) || (filter === 'problems' && ['warn', 'error'].includes(k));
  function apply() { for (const el of log.children) el.hidden = !show(el.dataset.k); if (follow) log.scrollTop = log.scrollHeight; }

  async function run(cmd) {
    try { await ctx.api('/console', { method: 'POST', body: { command: cmd } }); load(); return true; }
    catch (e) { toast(e.code === 'external' ? 'Started outside Lotus – stop it and start it here to type commands' : 'The server is not running', 'err'); return false; }
  }
  async function send(e) {
    e.preventDefault();
    let c = inp.value.trim();
    if (!c) return;
    if (asChat) c = 'say ' + c;
    else if (c.startsWith('/')) c = c.slice(1);
    if (await run(c)) { hist = hist.filter((x) => x !== c); hist.push(c); hi = -1; inp.value = ''; }
  }
  inp.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowUp' && hist.length) { e.preventDefault(); hi = hi < 0 ? hist.length - 1 : Math.max(0, hi - 1); inp.value = hist[hi]; }
    if (e.key === 'ArrowDown' && hi >= 0) { e.preventDefault(); hi += 1; inp.value = hi >= hist.length ? '' : hist[hi]; if (hi >= hist.length) hi = -1; }
  });

  async function load() {
    try {
      const d = await ctx.api('/console?since=' + since);
      if (d.history) hist = d.history;
      if (d.last < since) { since = 0; clear(log); return load(); }
      const frag = document.createDocumentFragment();
      if (d.lines.length) log.querySelector('.placeholder')?.remove();
      for (const l of d.lines) {
        const el = h('div.l.' + l.k, { text: l.t, 'data-k': l.k });
        el.hidden = !show(l.k);
        frag.append(el);
      }
      log.append(frag);
      while (log.childElementCount > 3000) log.firstChild.remove();
      since = d.last;
      if (!log.childElementCount) log.append(h('div.l.faint.placeholder', { text: 'Nothing yet – the server writes here as soon as it starts.', 'data-k': 'info' }));
      if (follow) log.scrollTop = log.scrollHeight;
      form.hidden = !d.canSend;
      off.hidden = d.canSend;
      off.lastChild.textContent = ['stopped', 'crashed'].includes(d.state) ? 'Start the server to type commands.' : 'Started outside Lotus – commands work for a server started here.';
    } catch { /* next time */ }
  }
  await load();
  const iv = setInterval(load, 1000);
  setTimeout(() => inp.focus(), 50);
  return () => clearInterval(iv);
}
