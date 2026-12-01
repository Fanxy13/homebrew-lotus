// AI: connect Claude (or any program that speaks MCP) to the panel – it can then do everything the buttons do.
import { h, icon, copy } from '../ui.js';

export async function mount(root, ctx) {
  const d = await (await import('../ui.js')).api('/api/mcp');
  const bin = d.bin || 'lotus';
  const desktop = JSON.stringify({ mcpServers: { 'lotus-minecraft': { command: bin, args: ['mc', 'mcp'] } } }, null, 2);
  const code = (text, label) => h('div.code', text, h('button.icon-btn.copy-btn', { type: 'button', 'aria-label': 'Copy', title: 'Copy', on: { click: () => copy(text, label || 'Copied') } }, icon('copy', 17)));
  const keyBox = h('span', { text: '•'.repeat(24) });
  let shown = false;
  root.append(h('div.page-head', h('h1', icon('spark', 26), 'Connect an AI')),
    h('p.muted', { style: { maxWidth: '70ch', marginBottom: '18px' }, text: 'An AI connected here can start and stop your servers, read the console, manage players, change settings, install plugins, plan restarts and write announcements – the same as the buttons of this panel. Accepting the Minecraft EULA stays with you.' }),
    h('div.cols',
      h('div.card.stack', h('div.card-head', icon('terminal', 17), 'Claude Code'), h('p.muted', { text: 'In a terminal:' }),
        code(`claude mcp add lotus-minecraft -- ${bin} mc mcp`, 'Command copied')),
      h('div.card.stack', h('div.card-head', icon('spark', 17), 'Claude Desktop and other apps'),
        h('p.muted', { text: 'Add this to the app’s MCP settings (for Claude Desktop: Settings → Developer → Edit Config):' }), code(desktop, 'Settings copied')),
      h('div.card.stack', h('div.card-head', icon('link', 17), 'Apps that connect by address'),
        h('p.muted', { text: 'MCP over HTTP, on this computer only:' }), code(d.url, 'Address copied'),
        h('div.row', h('span.muted', { text: 'Key (Bearer token):' }), keyBox,
          h('button.icon-btn', { type: 'button', 'aria-label': 'Show the key', on: { click: () => { shown = !shown; keyBox.textContent = shown ? d.key : '•'.repeat(24); } } }, icon('eye', 17)),
          h('button.icon-btn', { type: 'button', 'aria-label': 'Copy the key', on: { click: () => copy(d.key, 'Key copied') } }, icon('copy', 17))),
        h('p.faint', { style: { fontSize: '13px' }, text: 'Whoever has the key can control your servers – keep it to yourself.' })),
      h('div.card.stack', h('div.card-head', icon('lotus', 17), 'Lotus AI'),
        h('p.muted', { text: 'Lotus’ own AI knows your servers too: in the terminal, /ai “restart my survival server in 10 minutes”.' }))),
    h('div.page-head', { style: { marginTop: '28px' } }, h('h2', { style: { display: 'flex', gap: '10px', alignItems: 'center' } }, icon('wand', 22), `What it can do (${d.tools.length})`)),
    h('div.chips', d.tools.map((t) => h('span.chip', { title: t.description, text: t.name.replace(/_/g, ' ') }))));
}
