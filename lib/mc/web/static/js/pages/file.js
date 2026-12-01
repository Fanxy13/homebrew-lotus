// lotus.txt: every setting of this server in one text file – read and change it here, load a preset into it, or
// download it to start another server the same way.
import { h, clear, icon, toast, ask } from '../ui.js';

const DOCS = 'https://github.com/Fanxy13/homebrew-lotus/blob/main/data/minecraft/README.md';

export async function mount(root, ctx) {
  let d = await ctx.api('/config');
  let saved = d.text;
  const ed = h('textarea.editor', { spellcheck: false, 'aria-label': 'lotus.txt', value: d.text });
  const probs = h('div.problems');
  const pick = h('input', { type: 'file', accept: '.txt,text/plain', hidden: true, on: { change: async () => {
    const f = pick.files[0];
    if (!f) return;
    const t = await f.text();
    if (!(await ask(`Load ${f.name}?`, { ok: 'Load it', detail: 'Its settings replace the ones in the editor. Nothing changes until you save.' }))) return;
    ed.value = merge(ed.value, t);
    pick.value = '';
  } } });
  const showProblems = (list) => {
    clear(probs);
    for (const p of list) probs.append(h('div.problem', icon('bell', 16), p));
  };
  const save = async () => {
    try {
      const r = await ctx.api('/config', { method: 'POST', body: { text: ed.value } });
      saved = ed.value;
      showProblems(r.problems);
      toast(r.problems.length ? 'Saved – some lines were not understood' : 'Saved – the server uses it now', r.problems.length ? 'info' : 'ok');
      d = await ctx.api('/config');
      if (d.text !== ed.value && document.activeElement !== ed) { ed.value = d.text; saved = d.text; }
    } catch { toast('It was not saved', 'err'); }
  };
  const download = () => {
    const a = h('a', { href: URL.createObjectURL(new Blob([ed.value], { type: 'text/plain' })), download: `${ctx.sid}-lotus.txt` });
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  };
  ed.addEventListener('keydown', (e) => { if ((e.metaKey || e.ctrlKey) && e.key === 's') { e.preventDefault(); save(); } });
  root.append(h('div.page-head', h('h1', icon('file', 26), 'lotus.txt'), h('div.grow'),
    h('a.btn.small.ghost', { href: DOCS, target: '_blank', rel: 'noopener' }, icon('link', 16), 'What each line means'),
    h('button.btn.small', { type: 'button', on: { click: () => pick.click() } }, icon('upload', 16), 'Load a preset'), pick,
    h('button.btn.small', { type: 'button', on: { click: download } }, icon('download', 16), 'Download'),
    h('button.btn.small.primary', { type: 'button', on: { click: save } }, icon('check', 16), 'Save')),
  h('p.faint', { style: { marginBottom: '12px', fontSize: '13px' }, text: d.path }), probs, ed);
  showProblems(d.problems);
  const iv = setInterval(async () => {
    if (ed.value !== saved) return;
    try { const n = await ctx.api('/config'); if (n.text !== saved && ed.value === saved) { ed.value = n.text; saved = n.text; } } catch { /* later */ }
  }, 5000);
  return () => { clearInterval(iv); if (ed.value !== saved) save(); };
}

// A preset over the current file: its sections and keys win, the rest stays
function merge(base, preset) {
  const parse = (t) => {
    const out = new Map(); let cur = null;
    for (const raw of t.split('\n')) {
      const l = raw.trim();
      if (!l || l.startsWith('#')) continue;
      const m = /^\[([A-Za-z0-9_-]+)\]$/.exec(l);
      if (m) { cur = m[1].toLowerCase(); if (!out.has(cur)) out.set(cur, []); continue; }
      if (cur && l.includes('=')) out.get(cur).push(l);
    }
    return out;
  };
  const a = parse(base), b = parse(preset);
  for (const [sec, lines] of b) {
    if (sec === 'preset') continue;
    const keys = new Set(lines.map((l) => l.split('=')[0].trim().toLowerCase()));
    const kept = (a.get(sec) || []).filter((l) => !keys.has(l.split('=')[0].trim().toLowerCase()));
    a.set(sec, kept.concat(lines));
  }
  const head = base.split('\n').filter((l) => l.startsWith('#') && !/^#\s*(The|One|Restarts|Big|Names|Plugins|How|What)/.test(l)).slice(0, 4).join('\n');
  return (head ? head + '\n\n' : '') + [...a].map(([s, lines]) => `[${s}]\n${lines.join('\n')}`).join('\n\n') + '\n';
}
