// Settings: the game, the players, the world and the server, as switches and sliders. Each change is saved at
// once – into server.properties and lotus.txt; most count from the next restart, difficulty and whitelist at once.
import { h, icon, toast, segmented, toggle, slider } from '../ui.js';

const LIVE = new Set(['difficulty', 'whitelist', 'name', 'address']);

export async function mount(root, ctx) {
  const d = await ctx.api('/settings');
  const v = d.values;
  const maxRam = Math.max(2, Math.min(64, Math.floor((d.ramGb || 8) * 0.75)));

  async function set(key, value) {
    try {
      const r = await ctx.api('/settings', { method: 'POST', body: { [key]: value } });
      if (r.bad?.[key]) return toast('That value does not fit', 'err');
      v[key] = value;
      if (r.restart && !LIVE.has(key)) toast('Saved – it counts from the next restart', 'info', { label: 'Restart now', run: () => ctx.power('restart') });
      else toast('Saved');
    } catch { toast('It was not saved', 'err'); }
  }

  const row = (ico, name, sub, ctl, key) => h('div.set-row', h('div.s-ico', icon(ico, 20)),
    h('div.s-txt', h('div.s-name', name, key && !LIVE.has(key) ? null : key ? h('span.tag.live', { text: 'at once' }) : null), sub ? h('div.s-sub', { text: sub }) : null),
    h('div.s-ctl', ctl));
  const sw = (key) => toggle(v[key] === 'on', (on) => set(key, on ? 'on' : 'off'), key);
  const sl = (key, min, max, unit, fmt) => slider({ min, max, value: +(v[key] ?? min), unit, format: fmt, label: key, onChange: (n) => set(key, String(n)) });
  const group = (ico, title, ...rows) => h('div.card', h('div.card-head', icon(ico, 17), title), h('div.set-group', rows));

  const mem = parseInt(v.memory || '4', 10) / (/M$/i.test(v.memory || '') ? 1024 : 1);
  const port = h('input.input', { type: 'number', min: 1, max: 65535, value: v.port || 25565, style: { maxWidth: '130px' }, 'aria-label': 'Port', on: { change: (e) => set('port', e.target.value) } });
  const text = (key, ph) => h('input.input', { value: v[key] || '', placeholder: ph, maxLength: 64, style: { maxWidth: '280px' }, 'aria-label': key, on: { change: (e) => set(key, e.target.value.trim()) } });
  const seed = h('input.input', { value: v.seed || '', placeholder: 'random', maxLength: 64, style: { maxWidth: '220px' }, 'aria-label': 'Seed', on: { change: (e) => set('seed', e.target.value.trim()) } });
  const wtype = h('select.select', { style: { maxWidth: '200px' }, 'aria-label': 'World type', on: { change: (e) => set('world-type', e.target.value) } },
    [['normal', 'Normal'], ['flat', 'Flat'], ['large_biomes', 'Large biomes'], ['amplified', 'Amplified']].map(([k, l]) => h('option', { value: k, selected: k === (v['world-type'] || 'normal'), text: l })));

  root.append(h('div.page-head', h('h1', icon('sliders', 26), 'Settings'), h('div.grow'),
    d.running ? h('span.muted', { style: { fontSize: '14px' }, text: 'Most changes count from the next restart' }) : null),
  h('div.cols',
    group('heart', 'Game',
      row('skull', 'Difficulty', null, segmented([
        { value: 'peaceful', label: 'Peaceful', icon: 'leaf' }, { value: 'easy', label: 'Easy', icon: 'smile' },
        { value: 'normal', label: 'Normal', icon: 'sword' }, { value: 'hard', label: 'Hard', icon: 'skull' }], v.difficulty, (x) => set('difficulty', x), { label: 'Difficulty', iconsOnly: true }), 'difficulty'),
      row('cube', 'Game mode', 'For new players', segmented([
        { value: 'survival', label: 'Survival', icon: 'heart' }, { value: 'creative', label: 'Creative', icon: 'cube' },
        { value: 'adventure', label: 'Adventure', icon: 'compass' }, { value: 'spectator', label: 'Spectator', icon: 'eye' }], v.gamemode, (x) => set('gamemode', x), { label: 'Game mode', iconsOnly: true }), 'gamemode'),
      row('sword', 'Players can fight each other', null, sw('pvp'), 'pvp'),
      row('skull', 'Hardcore', 'One life – for a new world', sw('hardcore'), 'hardcore'),
      row('star', 'Same game mode for everyone', 'Back to the game mode above on every join', sw('force-gamemode'), 'force-gamemode')),
    group('users', 'Players',
      row('users', 'Players at once', null, sl('max-players', 1, 100, ''), 'max-players'),
      row('shield', 'Whitelist only', 'Only listed players may join', sw('whitelist'), 'whitelist'),
      row('key', 'Check accounts with Mojang', 'Off lets anyone join with any name – only for a LAN', sw('online-mode'), 'online-mode'),
      row('walk', 'Flying allowed', 'Otherwise flying in survival gets players kicked', sw('allow-flight'), 'allow-flight'),
      row('clock', 'Kick when away', null, sl('idle-kick', 0, 60, ' min', (n) => (n ? `${n} min` : 'never')), 'idle-kick')),
    group('map', 'World',
      row('eye', 'View distance', 'How far players see, in chunks', sl('view-distance', 3, 32, ''), 'view-distance'),
      row('gauge', 'Simulation distance', 'How far the world keeps moving', sl('simulation-distance', 3, 32, ''), 'simulation-distance'),
      row('shield', 'Spawn protection', 'Blocks around the spawn only operators can change', sl('spawn-protection', 0, 64, ''), 'spawn-protection'),
      row('bolt', 'The Nether', null, sw('nether'), 'nether'),
      row('box', 'Villages and other structures', 'For new parts of the world', sw('structures'), 'structures'),
      row('chip', 'Command blocks', null, sw('command-blocks'), 'command-blocks'),
      row('hash', 'Seed', 'For a new world', seed, 'seed'),
      row('layers', 'World type', 'For a new world', wtype, 'world-type')),
    group('cube', 'Server',
      row('memory', 'Memory', `This computer has ${d.ramGb || '?'} GB`, slider({ min: 1, max: maxRam, value: Math.max(1, Math.round(mem)), label: 'Memory', format: (n) => `${n} GB`, onChange: (n) => set('memory', n + 'G') }), 'memory'),
      row('wifi', 'Port', 'Minecraft’s own is 25565', port, 'port'),
      row('edit', 'Name in the panel', null, text('name', ctx.sid), 'name'),
      row('globe', 'Address for friends', 'Your domain or public address, if you have one', text('address', 'play.example.com'), 'address'))));
}
