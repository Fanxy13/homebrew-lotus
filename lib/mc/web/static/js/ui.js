// Small things every page uses: making elements, icons, player heads, toasts, sheets, the API.

const KEY = document.querySelector('meta[name="lotus-key"]')?.content || '';

export async function api(path, { method = 'GET', body, raw, signal } = {}) {
  const opt = { method, headers: { 'X-Lotus-Key': KEY }, signal };
  if (body !== undefined) {
    if (raw) { opt.body = body; opt.headers['Content-Type'] = 'application/octet-stream'; }
    else { opt.body = JSON.stringify(body); opt.headers['Content-Type'] = 'application/json'; }
  }
  const r = await fetch(path, opt);
  let d = null;
  try { d = await r.json(); } catch { /* an empty answer */ }
  if (!r.ok) {
    const e = new Error((d && (d.detail || d.error)) || String(r.status));
    e.status = r.status; e.code = d?.error; e.data = d;
    throw e;
  }
  return d;
}

const PROPS = new Set(['value', 'checked', 'disabled', 'selected', 'hidden', 'draggable', 'title', 'placeholder',
  'type', 'min', 'max', 'step', 'name', 'id', 'href', 'target', 'rel', 'src', 'alt', 'tabIndex', 'htmlFor', 'rows',
  'spellcheck', 'autocomplete', 'maxLength', 'accept', 'multiple', 'role', 'width', 'height', 'download']);

export function h(tag, props, ...kids) {
  // tag, tag.class.class, tag#id.class
  const [head, ...cls] = tag.split('.');
  const [t, id] = head.split('#');
  const el = document.createElement(t || 'div');
  if (id) el.id = id;
  if (cls.length) el.className = cls.join(' ');
  if (props && (typeof props !== 'object' || props instanceof Node || Array.isArray(props))) { kids.unshift(props); props = null; }
  if (props) {
    for (const [k, v] of Object.entries(props)) {
      if (v == null || v === false) continue;
      if (k === 'on') for (const [e, f] of Object.entries(v)) el.addEventListener(e, f);
      else if (k === 'style' && typeof v === 'object') Object.assign(el.style, v);
      else if (k === 'class') el.className = (el.className + ' ' + v).trim();
      else if (k === 'text') el.textContent = v;
      else if (k === 'ref') v(el);
      else if (PROPS.has(k) && !(t === 'svg')) el[k] = v;
      else el.setAttribute(k, v === true ? '' : v);
    }
  }
  for (const k of kids.flat(Infinity)) if (k != null && k !== false) el.append(k instanceof Node ? k : String(k));
  return el;
}

export function clear(el) { while (el.firstChild) el.firstChild.remove(); return el; }

// ── Icons: 24 × 24, drawn with a 1.8 line ──
const I = {
  grid: '<rect x="3.5" y="3.5" width="7" height="7" rx="2"/><rect x="13.5" y="3.5" width="7" height="7" rx="2"/><rect x="3.5" y="13.5" width="7" height="7" rx="2"/><rect x="13.5" y="13.5" width="7" height="7" rx="2"/>',
  users: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.6-3.6 3.2-5.5 6.5-5.5s5.9 1.9 6.5 5.5"/><path d="M15.5 4.8a3.4 3.4 0 0 1 0 6.4M18 14.8c2 .7 3.2 2.4 3.5 5.2"/>',
  map: '<path d="M3 6.5 9 4l6 2.5L21 4v13.5L15 20l-6-2.5L3 20z"/><path d="M9 4v13.5M15 6.5V20"/>',
  terminal: '<rect x="3" y="4" width="18" height="16" rx="3"/><path d="m7.5 9.5 3 2.5-3 2.5M12.5 15h4"/>',
  puzzle: '<path d="M9 4.5h3.2a1.8 1.8 0 1 1 3.6 0H19v3.7a1.8 1.8 0 1 1 0 3.6V15h-3.2a1.8 1.8 0 1 0-3.6 0H9v-3.2a1.8 1.8 0 1 0 0-3.6z" transform="translate(-2.5 2.5)"/>',
  trophy: '<path d="M8 4h8v5a4 4 0 0 1-8 0zM8 6H5a3 3 0 0 0 3 4M16 6h3a3 3 0 0 1-3 4M12 13v4M8.5 20h7M10 17h4"/>',
  palette: '<path d="M12 3.5a8.5 8.5 0 1 0 0 17c1.3 0 1.9-.9 1.4-2l-.4-.8c-.5-1.1.3-2.2 1.5-2.2h1.8c2.4 0 4.2-1.8 4.2-4.2C20.5 7 16.7 3.5 12 3.5z"/><circle cx="7.8" cy="11" r="1.2"/><circle cx="10.5" cy="7.3" r="1.2"/><circle cx="15" cy="7.6" r="1.2"/>',
  sliders: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2.2"/><circle cx="9" cy="17" r="2.2"/>',
  clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
  spark: '<path d="M12 3.5c.6 4.2 2.3 6.3 6.5 7-4.2.7-5.9 2.8-6.5 7-.6-4.2-2.3-6.3-6.5-7 4.2-.7 5.9-2.8 6.5-7z"/><path d="M18.5 3.5v3M17 5h3"/>',
  file: '<path d="M6 3.5h8l4 4v13H6z"/><path d="M14 3.5v4h4M9 12h6M9 15.5h6"/>',
  power: '<path d="M12 3.5v8"/><path d="M7.2 6.3a7.5 7.5 0 1 0 9.6 0"/>',
  play: '<path d="M8 5.5v13l10.5-6.5z"/>',
  stop: '<rect x="6.5" y="6.5" width="11" height="11" rx="2"/>',
  restart: '<path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3"/><path d="M19.5 4v4.5H15"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  x: '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>',
  check: '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
  trash: '<path d="M4.5 7h15M9.5 7V4.5h5V7M7 7l.8 12.5h8.4L17 7"/>',
  search: '<circle cx="10.5" cy="10.5" r="6"/><path d="m15 15 5 5"/>',
  upload: '<path d="M12 15.5v-11M7.5 9 12 4.5 16.5 9M4.5 15v4.5h15V15"/>',
  download: '<path d="M12 4.5v11M7.5 11l4.5 4.5 4.5-4.5M4.5 15v4.5h15V15"/>',
  copy: '<rect x="8.5" y="8.5" width="11" height="11" rx="2.5"/><path d="M15.5 8.5V6A1.5 1.5 0 0 0 14 4.5H6A1.5 1.5 0 0 0 4.5 6v8A1.5 1.5 0 0 0 6 15.5h2.5"/>',
  eye: '<path d="M2.5 12s3.5-6.5 9.5-6.5 9.5 6.5 9.5 6.5-3.5 6.5-9.5 6.5S2.5 12 2.5 12z"/><circle cx="12" cy="12" r="2.8"/>',
  edit: '<path d="M14.5 5.5l4 4L8 20H4v-4z"/><path d="M12.5 7.5l4 4"/>',
  send: '<path d="M20.5 3.5 10 14M20.5 3.5 14 20.5l-4-6.5-6.5-4z"/>',
  megaphone: '<path d="M4 10v4h3l7 4.5v-13L7 10z"/><path d="M17.5 9a4 4 0 0 1 0 6M7.5 14l1 5h2.5l-1-4.5"/>',
  down: '<path d="m6.5 9.5 5.5 5.5 5.5-5.5"/>',
  right: '<path d="m9.5 6.5 5.5 5.5-5.5 5.5"/>',
  left: '<path d="m14.5 6.5-5.5 5.5 5.5 5.5"/>',
  more: '<circle cx="6" cy="12" r="1.3"/><circle cx="12" cy="12" r="1.3"/><circle cx="18" cy="12" r="1.3"/>',
  heart: '<path d="M12 19.5s-7.5-4.5-7.5-10A4.3 4.3 0 0 1 12 7a4.3 4.3 0 0 1 7.5 2.5c0 5.5-7.5 10-7.5 10z"/>',
  sword: '<path d="M14.5 4.5h5v5l-9 9-5-5z"/><path d="m4 15.5 4.5 4.5M3.5 20.5l2-2"/>',
  skull: '<path d="M5 11a7 7 0 1 1 14 0c0 2.3-1 3.6-2.5 4.4V19h-9v-3.6C6 14.6 5 13.3 5 11z"/><circle cx="9.3" cy="11.3" r="1.5"/><circle cx="14.7" cy="11.3" r="1.5"/><path d="M10.5 19v-2M13.5 19v-2"/>',
  crown: '<path d="M4 8.5 8 12l4-6 4 6 4-3.5-1.5 10h-13z"/>',
  ban: '<circle cx="12" cy="12" r="8.5"/><path d="M6 6l12 12"/>',
  door: '<path d="M14 4.5H6.5v15H14M10.5 12h10M17 8.5l3.5 3.5-3.5 3.5"/>',
  globe: '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.4 2.4 3.5 5.3 3.5 8.5S14.4 18.1 12 20.5C9.6 18.1 8.5 15.2 8.5 12S9.6 5.9 12 3.5z"/>',
  wifi: '<path d="M3.5 9.5a12 12 0 0 1 17 0M6.5 12.7a7.6 7.6 0 0 1 11 0M9.5 15.8a3.3 3.3 0 0 1 5 0"/><circle cx="12" cy="18.8" r=".8"/>',
  chip: '<rect x="6.5" y="6.5" width="11" height="11" rx="2"/><path d="M9.5 3.5v3M14.5 3.5v3M9.5 17.5v3M14.5 17.5v3M3.5 9.5h3M3.5 14.5h3M17.5 9.5h3M17.5 14.5h3"/>',
  memory: '<rect x="3.5" y="7" width="17" height="9" rx="1.5"/><path d="M7 10v3M10.5 10v3M14 10v3M17.5 10v3M6 16v2.5M18 16v2.5"/>',
  gauge: '<path d="M4.5 16.5a8 8 0 1 1 15 0"/><path d="m12 13 3.5-4.5"/><circle cx="12" cy="13.5" r="1.3"/>',
  sun: '<circle cx="12" cy="12" r="3.8"/><path d="M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6 7 7M17 17l1.4 1.4M5.6 18.4 7 17M17 7l1.4-1.4"/>',
  moon: '<path d="M19.5 14.5A7.5 7.5 0 0 1 9.5 4.5a7.5 7.5 0 1 0 10 10z"/>',
  rain: '<path d="M7 15.5a4 4 0 0 1-.3-8A5.5 5.5 0 0 1 17.3 8 3.8 3.8 0 0 1 17 15.5z"/><path d="M8.5 18.5 8 20M12.5 18.5 12 20M16.5 18.5 16 20"/>',
  bolt: '<path d="M13 3.5 6 13.5h5l-1 7 7-10h-5z"/>',
  leaf: '<path d="M5 19c0-8 5-13.5 14.5-14.5C19 14 13 19 5 19z"/><path d="M5 19 13 11"/>',
  smile: '<circle cx="12" cy="12" r="8.5"/><path d="M8.5 14a4.2 4.2 0 0 0 7 0"/><circle cx="9.3" cy="10" r=".9"/><circle cx="14.7" cy="10" r=".9"/>',
  cube: '<path d="M12 3.5 19.5 7.5v9L12 20.5 4.5 16.5v-9z"/><path d="M4.5 7.5 12 11.5l7.5-4M12 11.5v9"/>',
  compass: '<circle cx="12" cy="12" r="8.5"/><path d="m15.5 8.5-2 5-5 2 2-5z"/>',
  calendar: '<rect x="4" y="5.5" width="16" height="14" rx="2.5"/><path d="M4 10h16M8.5 3.5v4M15.5 3.5v4"/>',
  refresh: '<path d="M4.5 12a7.5 7.5 0 0 1 12.8-5.3M19.5 4v4.5H15M19.5 12a7.5 7.5 0 0 1-12.8 5.3M4.5 20v-4.5H9"/>',
  star: '<path d="m12 4 2.4 5 5.4.6-4 3.7 1.1 5.4-4.9-2.8-4.9 2.8 1.1-5.4-4-3.7 5.4-.6z"/>',
  bell: '<path d="M6.5 16.5V11a5.5 5.5 0 0 1 11 0v5.5l1.5 2H5z"/><path d="M10 20.5h4"/>',
  shield: '<path d="M12 3.5 19 6v5.5c0 4.3-3 7.6-7 9-4-1.4-7-4.7-7-9V6z"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="m11 12 8.5-8.5M16 7l2.5 2.5M14 9l2 2"/>',
  layers: '<path d="m12 4 8.5 4.5L12 13 3.5 8.5z"/><path d="m3.5 12.5 8.5 4.5 8.5-4.5M3.5 16.5 12 21l8.5-4.5"/>',
  wand: '<path d="m4 20 11-11M14 4v3M12.5 5.5h3M19 9v3M17.5 10.5h3"/><path d="m13.5 7.5 3 3"/>',
  box: '<path d="M4 8 12 4l8 4v8l-8 4-8-4z"/><path d="m4 8 8 4 8-4M12 12v8"/>',
  hourglass: '<path d="M7 3.5h10M7 20.5h10M8 3.5c0 4 4 5 4 8.5s-4 4.5-4 8.5M16 3.5c0 4-4 5-4 8.5s4 4.5 4 8.5"/>',
  link: '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/>',
  drag: '<circle cx="9" cy="6.5" r="1.2"/><circle cx="15" cy="6.5" r="1.2"/><circle cx="9" cy="12" r="1.2"/><circle cx="15" cy="12" r="1.2"/><circle cx="9" cy="17.5" r="1.2"/><circle cx="15" cy="17.5" r="1.2"/>',
  text: '<path d="M5 6.5V5h14v1.5M12 5v14M9.5 19h5"/>',
  space: '<path d="M4 10v4h16v-4"/>',
  hash: '<path d="M9 4 7.5 20M16.5 4 15 20M4.5 9h16M3.5 15h16"/>',
  folder: '<path d="M3.5 7.5a2 2 0 0 1 2-2H10l2 2h6.5a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z"/>',
  lotus: '<g transform="scale(.75)"><path d="M16 4c3.6 4.4 4 12 0 19.5C12 16 12.4 8.4 16 4z"/><path d="M16 23.5c-5.6-1.2-8.8-6.6-8.4-12.8 4.2 1.8 7.4 6.6 8.4 12.8z"/><path d="M16 23.5c5.6-1.2 8.8-6.6 8.4-12.8-4.2 1.8-7.4 6.6-8.4 12.8z"/><path d="M16 25c-6.4.6-11.4-2.6-13.6-7.6 5.4-.4 10.4 2.6 13.6 7.6z"/><path d="M16 25c6.4.6 11.4-2.6 13.6-7.6-5.4-.4-10.4 2.6-13.6 7.6z"/></g>',
  bold: '<path d="M7 5h6a3.5 3.5 0 0 1 0 7H7zM7 12h7a3.5 3.5 0 0 1 0 7H7z"/>',
  italic: '<path d="M10 5h8M6 19h8M14 5l-4 14"/>',
  underline: '<path d="M7 4.5v6a5 5 0 0 0 10 0v-6M5.5 20h13"/>',
  strike: '<path d="M4.5 12h15M16 7.5c-.6-1.8-2.2-3-4.3-3-2.5 0-4.2 1.4-4.2 3.3 0 1.4.9 2.5 3 3.2M8 16.5c.6 1.8 2.3 3 4.4 3 2.6 0 4.3-1.4 4.3-3.4"/>',
  shuffle: '<path d="M4 7h3.5c4.5 0 4.5 10 9 10H20M4 17h3.5c1.6 0 2.6-1.3 3.4-3M16.5 7c-1.6 0-2.6 1.3-3.4 3M20 7h-3.5M17.5 4.5 20 7l-2.5 2.5M17.5 14.5 20 17l-2.5 2.5"/>',
  align: '<path d="M5 6h14M8 10h8M5 14h14M8 18h8"/>',
  rainbowi: '<path d="M3.5 17a8.5 8.5 0 0 1 17 0M7 17a5 5 0 0 1 10 0M10.3 17a1.7 1.7 0 0 1 3.4 0"/>',
  image: '<rect x="3.5" y="4.5" width="17" height="15" rx="2.5"/><circle cx="9" cy="9.5" r="1.8"/><path d="m4.5 18 5-5 3.5 3.5 2.5-2.5 4 4"/>',
  target: '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="4"/><circle cx="12" cy="12" r=".8"/>',
  zoomin: '<circle cx="10.5" cy="10.5" r="6"/><path d="m15 15 5 5M8 10.5h5M10.5 8v5"/>',
  zoomout: '<circle cx="10.5" cy="10.5" r="6"/><path d="m15 15 5 5M8 10.5h5"/>',
  pin: '<path d="M12 21s6.5-6 6.5-11a6.5 6.5 0 0 0-13 0c0 5 6.5 11 6.5 11z"/><circle cx="12" cy="10" r="2.3"/>',
  coin: '<ellipse cx="12" cy="7" rx="7" ry="3"/><path d="M5 7v5c0 1.7 3.1 3 7 3s7-1.3 7-3V7M5 12v5c0 1.7 3.1 3 7 3s7-1.3 7-3v-5"/>',
  pickaxe: '<path d="M4.5 9C7.5 5 13 3.5 18.5 5.5 14 6.2 10.5 7.5 7.8 10.2M14 9.5l-9.5 9.5"/>',
  fish: '<path d="M3.5 12s3-5 9-5c3.5 0 6 2.5 7 5-1 2.5-3.5 5-7 5-6 0-9-5-9-5zM19.5 12l1.5-3.5M19.5 12l1.5 3.5"/><circle cx="15" cy="11" r=".8"/>',
  jump: '<path d="M12 20V8M7.5 12.5 12 8l4.5 4.5M5 4.5h14"/>',
  walk: '<circle cx="13" cy="4.8" r="1.8"/><path d="m9 21 2.5-6 2.5 2v4M10 10.5l2-2.5 3 2.5 2.5 1M11.5 15l1-6.5L8 10l-1 3"/>',
  scale: '<path d="M12 4v16M7 20h10M4.5 8.5h15M7 8.5 4.5 14h5zM17 8.5 14.5 14h5z"/>',
  diamond: '<path d="M7 4.5h10l3.5 5L12 20 3.5 9.5z"/><path d="M3.5 9.5h17M9.5 4.5 8 9.5l4 10.5 4-10.5-1.5-5"/>',
  trade: '<path d="M5 8.5h12l-3-3M19 15.5H7l3 3"/>',
  level: '<path d="M4.5 19.5h15M7 16v-4M12 16V8M17 16V5"/>',
  food: '<path d="M14.5 4.5c3.2 0 5 1.8 5 5 0 4.4-5 6-8 6l-3.5 3.5a1.8 1.8 0 1 1-2.5-2.5L9 13c0-3 1.6-8.5 5.5-8.5z"/>',
  mob: '<rect x="5" y="4.5" width="14" height="15" rx="1.5"/><path d="M8.5 9h2v2h-2zM13.5 9h2v2h-2zM10.5 13h3v4h-3zM9 14.5h1.5M13.5 14.5H15"/>',
  book: '<path d="M5 4.5h10.5a3 3 0 0 1 3 3v12H8a3 3 0 0 1-3-3z"/><path d="M5 16.5a3 3 0 0 1 3-3h10.5M9 8h6"/>',
  mountain: '<path d="M2.5 19.5 9 8l3.5 6 2.5-4 6.5 9.5z"/><path d="m7.4 10.8 1.6 1.4 1.6-1.4"/>',
  cloud: '<path d="M7 18.5a4.5 4.5 0 0 1-.6-9A6 6 0 0 1 17.8 8a4.3 4.3 0 0 1-.3 8.6"/><path d="M7 18.5h10.5"/>',
  drop: '<path d="M12 3.5s6 6.4 6 10.6a6 6 0 0 1-12 0c0-4.2 6-10.6 6-10.6z"/>',
  flower: '<circle cx="12" cy="9" r="2.2"/><path d="M12 6.8c-.6-2.6 1.6-4 3-2.6 1.4 1.4 0 3.6-2.6 3M14.2 9c2.6-.6 4 1.6 2.6 3s-3.6 0-3-2.6M12 11.2c.6 2.6-1.6 4-3 2.6s0-3.6 2.6-3M9.8 9C7.2 9.6 5.8 7.4 7.2 6s3.6 0 3 2.6M12 11.2V20.5M12 17c-2.5-.2-4-1.5-4.5-3.5 2.5 0 4 1.3 4.5 3.5z"/>',
  circle: '<circle cx="12" cy="12" r="8"/>',
  phone: '<rect x="6.5" y="2.5" width="11" height="19" rx="2.5"/><path d="M10.5 18.5h3"/>',
  tag: '<path d="M3.5 12.2V4.5a1 1 0 0 1 1-1h7.7l8.3 8.3a1.4 1.4 0 0 1 0 2l-6.6 6.6a1.4 1.4 0 0 1-2 0z"/><circle cx="8" cy="8" r="1.4"/>',
  island: '<path d="M3 11.5h18l-3.2 3.3-2.3.5-1.5 2.7-2 2.5-2-2.5-1.5-2.7-2.3-.5z"/><path d="M12 11.5V6.5M12 6.5c-1-2.2-3.5-2.6-5-1.7M12 6.5c1-2.2 3.5-2.6 5-1.7M12 6.5c-2.2.2-3.4 1.6-3.6 3.2M12 6.5c2.2.2 3.4 1.6 3.6 3.2"/>',
  wings: '<path d="M12 7.5c-2.5-3-6.8-3.6-9-2.5 1 5.5 4.5 9 9 9.5M12 7.5c2.5-3 6.8-3.6 9-2.5-1 5.5-4.5 9-9 9.5M12 7.5v12"/>',
};
export const ICONS = I;

// The Lotus mark, as the website draws it: five petals, filled lightly and outlined in the theme's logo color
export function mark(size = 28) {
  const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  s.setAttribute('viewBox', '0 0 32 32');
  s.setAttribute('width', size);
  s.setAttribute('height', size);
  s.setAttribute('aria-hidden', 'true');
  s.setAttribute('class', 'mark');
  s.innerHTML = '<path d="M16 4c3.6 4.4 4 12 0 19.5C12 16 12.4 8.4 16 4z"/><path d="M16 23.5c-5.6-1.2-8.8-6.6-8.4-12.8 4.2 1.8 7.4 6.6 8.4 12.8z"/>'
    + '<path d="M16 23.5c5.6-1.2 8.8-6.6 8.4-12.8-4.2 1.8-7.4 6.6-8.4 12.8z"/><path d="M16 25c-6.4.6-11.4-2.6-13.6-7.6 5.4-.4 10.4 2.6 13.6 7.6z"/>'
    + '<path d="M16 25c6.4.6 11.4-2.6 13.6-7.6-5.4-.4-10.4 2.6-13.6 7.6z"/>';
  return s;
}

export function icon(name, size = 20, cls = '') {
  const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  s.setAttribute('viewBox', '0 0 24 24');
  s.setAttribute('width', size);
  s.setAttribute('height', size);
  s.setAttribute('aria-hidden', 'true');
  s.setAttribute('class', 'ico ' + cls);
  s.innerHTML = I[name] || I.box;
  return s;
}

// ── Player heads: the face and hat of the skin, or a little pixel face made from the name ──
const skins = new Map();
function skinFor(who) {
  if (!skins.has(who)) {
    skins.set(who, new Promise((resolve) => {
      const img = new Image();
      img.onload = () => resolve(img);
      img.onerror = () => resolve(null);
      img.src = '/api/skin/' + encodeURIComponent(who);
    }));
  }
  return skins.get(who);
}

function hash(s) { let x = 2166136261; for (const c of String(s)) { x ^= c.charCodeAt(0); x = Math.imul(x, 16777619); } return x >>> 0; }

function madeFace(ctx, name) {
  const css = getComputedStyle(document.documentElement);
  const pick = (v, f) => { const t = css.getPropertyValue(v).trim(); return t ? `rgb(${t.split(/\s+/).join(',')})` : f; };
  const x = hash(name);
  const skin = ['#f2c7a5', '#e0ac85', '#c68863', '#8d5a3b', '#f6d3c0'][x % 5];
  const hair = [pick('--logo', '#f8b8d0'), pick('--key', '#b5d371'), pick('--accent', '#a6c47a'), pick('--key2', '#ecec8c'), '#3b2a20', '#2d3436'][(x >> 3) % 6];
  ctx.fillStyle = skin; ctx.fillRect(0, 0, 8, 8);
  ctx.fillStyle = hair; ctx.fillRect(0, 0, 8, 2); ctx.fillRect(0, 2, 1, 2); ctx.fillRect(7, 2, 1, 2);
  if (x & 64) ctx.fillRect(1, 2, 2, 1);
  ctx.fillStyle = '#ffffff'; ctx.fillRect(1, 4, 2, 1); ctx.fillRect(5, 4, 2, 1);
  ctx.fillStyle = ['#3b5bdb', '#2b8a3e', '#5f3dc4', '#6b4423'][(x >> 6) % 4]; ctx.fillRect(2, 4, 1, 1); ctx.fillRect(5, 4, 1, 1);
  ctx.fillStyle = '#9a5a46'; ctx.fillRect(3, 6, 2, 1);
}

export function head(who, size = 32, cls = '') {
  const c = h('canvas.head' + (cls ? '.' + cls : ''), { width: 8, height: 8, title: who || '' });
  c.style.width = c.style.height = size + 'px';
  const ctx = c.getContext('2d');
  ctx.imageSmoothingEnabled = false;
  madeFace(ctx, who || '?');
  if (who) skinFor(who).then((img) => {
    if (!img) return;
    ctx.clearRect(0, 0, 8, 8);
    ctx.drawImage(img, 8, 8, 8, 8, 0, 0, 8, 8);
    ctx.drawImage(img, 40, 8, 8, 8, 0, 0, 8, 8);
  });
  return c;
}

// ── Toasts, sheets, questions ──
let toastBox;
export function toast(text, kind = 'ok', action) {
  toastBox ||= document.body.appendChild(h('div.toasts', { role: 'status', 'aria-live': 'polite' }));
  const t = h('div.toast.' + kind, icon(kind === 'err' ? 'x' : kind === 'info' ? 'bell' : 'check', 18), h('span', { text }));
  if (action) t.append(h('button.toast-act', { type: 'button', text: action.label, on: { click: () => { action.run(); t.remove(); } } }));
  toastBox.append(t);
  setTimeout(() => t.classList.add('out'), action ? 7000 : 3600);
  setTimeout(() => t.remove(), action ? 7400 : 4000);
}

export function sheet(title, body, { wide = false, onClose } = {}) {
  const close = () => { wrap.remove(); document.removeEventListener('keydown', esc); onClose?.(); };
  const esc = (e) => { if (e.key === 'Escape') close(); };
  const box = h('div.sheet' + (wide ? '.wide' : ''), { role: 'dialog', 'aria-modal': 'true', 'aria-label': title },
    h('header.sheet-head', h('h2', { text: title }), h('button.icon-btn', { type: 'button', 'aria-label': 'Close', on: { click: close } }, icon('x', 18))),
    h('div.sheet-body', body));
  const wrap = h('div.scrim', { on: { mousedown: (e) => { if (e.target === wrap) close(); } } }, box);
  document.body.append(wrap);
  document.addEventListener('keydown', esc);
  setTimeout(() => box.querySelector('input,button:not(.icon-btn),select,textarea')?.focus(), 30);
  return { close, box };
}

export function ask(text, { ok = 'OK', danger = false, detail } = {}) {
  return new Promise((resolve) => {
    let done = false;
    const s = sheet(text, [
      detail ? h('p.muted', { text: detail }) : null,
      h('div.row.end',
        h('button.btn.ghost', { type: 'button', text: 'Cancel', on: { click: () => { done = true; s.close(); resolve(false); } } }),
        h('button.btn' + (danger ? '.danger' : '.primary'), { type: 'button', text: ok, on: { click: () => { done = true; s.close(); resolve(true); } } })),
    ], { onClose: () => { if (!done) resolve(false); } });
  });
}

// ── Numbers for people ──
export function dur(sec) {
  sec = Math.max(0, Math.floor(sec || 0));
  const d = Math.floor(sec / 86400), hh = Math.floor((sec % 86400) / 3600), m = Math.floor((sec % 3600) / 60);
  if (d) return `${d}d ${hh}h`;
  if (hh) return `${hh}h ${m}m`;
  if (m) return `${m}m`;
  return `${sec}s`;
}
export function clockText(sec) {
  sec = Math.max(0, Math.ceil(sec));
  const hh = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60;
  return hh ? `${hh}:${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}` : `${m}:${String(s).padStart(2, '0')}`;
}
export function mb(n) { return n >= 1024 ? (n / 1024).toFixed(n >= 10240 ? 0 : 1) + ' GB' : Math.round(n) + ' MB'; }
export function count(n) { return n >= 1e6 ? (n / 1e6).toFixed(1).replace(/\.0$/, '') + 'M' : n >= 1e3 ? (n / 1e3).toFixed(1).replace(/\.0$/, '') + 'K' : String(n); }

export async function copy(text, what = 'Copied') {
  try { await navigator.clipboard.writeText(text); toast(what); }
  catch { toast('Could not copy – select it and press ⌘C', 'err'); }
}

// A switch (role=switch) → element; onChange(bool)
export function toggle(on, onChange, label) {
  const b = h('button.switch', { type: 'button', role: 'switch', 'aria-checked': String(!!on), 'aria-label': label || '' });
  b.addEventListener('click', () => {
    const v = b.getAttribute('aria-checked') !== 'true';
    b.setAttribute('aria-checked', String(v));
    onChange(v);
  });
  return b;
}

// A row of choices, one picked → element; onChange(value)
export function segmented(options, value, onChange, { label, iconsOnly = false } = {}) {
  const box = h('div.seg', { role: 'radiogroup', 'aria-label': label || '' });
  for (const o of options) {
    const b = h('button.seg-btn', { type: 'button', role: 'radio', 'aria-checked': String(o.value === value), title: o.label },
      o.icon ? icon(o.icon, 18) : null, iconsOnly && o.icon ? null : h('span', { text: o.label }));
    b.addEventListener('click', () => {
      box.querySelectorAll('.seg-btn').forEach((x) => x.setAttribute('aria-checked', 'false'));
      b.setAttribute('aria-checked', 'true');
      onChange(o.value);
    });
    box.append(b);
  }
  return box;
}

// A slider with its value beside it → element; onChange(number) when let go, onInput while moving
export function slider({ min, max, step = 1, value, unit = '', onChange, onInput, label, format }) {
  const out = h('output.slider-val');
  const show = (v) => { out.textContent = format ? format(+v) : `${v}${unit}`; };
  const r = h('input.slider', { type: 'range', min, max, step, value, 'aria-label': label || '' });
  const paint = () => r.style.setProperty('--p', ((r.value - min) / (max - min)) * 100 + '%');
  r.addEventListener('input', () => { show(r.value); paint(); onInput?.(+r.value); });
  r.addEventListener('change', () => onChange?.(+r.value));
  show(value); paint();
  return h('div.slider-row', r, out);
}

export function empty(ico, title, text, ...actions) {
  return h('div.empty', icon(ico, 34), h('h3', { text: title }), text ? h('p.muted', { text }) : null,
    actions.length ? h('div.row.center', actions) : null);
}

export function debounce(fn, ms = 400) {
  let t;
  return (...a) => { clearTimeout(t); t = setTimeout(() => fn(...a), ms); };
}
