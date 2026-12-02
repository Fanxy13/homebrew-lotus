// Map: the world from above, drawn by the Lotus plugin as players explore (256 × 256 blocks a picture),
// with every player online at their place. Drag to move, scroll or +/− to zoom, a name to follow someone.
import { h, clear, icon, head, empty } from '../ui.js';

export class MapView {
  constructor(box, ctx, { mini = false } = {}) {
    this.box = box; this.ctx = ctx; this.mini = mini;
    this.canvas = h('canvas', { 'aria-label': 'Map of the world' });
    box.append(this.canvas);
    this.g = this.canvas.getContext('2d');
    this.tiles = new Map();
    this.heads = new Map();
    this.world = null; this.data = null; this.follow = null;
    this.cx = 0; this.cz = 0; this.scale = mini ? 0.75 : 1; this.placed = false;
    this.onchange = null;
    this.ro = new ResizeObserver(() => this.draw());
    this.ro.observe(box);
    if (!mini) this.input();
    this.load();
    this.iv = setInterval(() => this.load(), mini ? 4000 : 2000);
  }

  stop() { clearInterval(this.iv); this.ro.disconnect(); }

  async load() {
    try {
      const d = await this.ctx.api('/map');
      this.data = d;
      if (!this.world || !d.worlds.some((w) => w.name === this.world)) {
        const ps = d.players.find((p) => p.world && d.worlds.some((w) => w.name === p.world));
        this.world = ps?.world || d.worlds.find((w) => !/nether|end/.test(w.name))?.name || d.worlds[0]?.name || null;
      }
      if (!this.placed) {
        const p = d.players.find((q) => q.world === this.world && q.x != null);
        const info = d.info.find((w) => w.name === this.world);
        if (p) { this.cx = p.x; this.cz = p.z; this.placed = true; }
        else if (info?.spawn) { this.cx = info.spawn[0]; this.cz = info.spawn[2]; this.placed = true; }
        else {
          const w = d.worlds.find((x) => x.name === this.world);
          if (w?.tiles.length) { this.cx = w.tiles[0][0] * 256 + 128; this.cz = w.tiles[0][1] * 256 + 128; this.placed = true; }
        }
      }
      if (this.follow) {
        const p = d.players.find((q) => q.name === this.follow);
        if (p && p.x != null) { this.cx = p.x; this.cz = p.z; if (p.world && p.world !== this.world) this.world = p.world; }
      }
      if (this.mini) this.fit(d);
      this.onchange?.(d);
      this.draw();
    } catch { /* next time */ }
  }

  // The little map on the home screen: everyone online in view (or what has been explored), crisp, never empty space
  fit(d) {
    const W = this.box.clientWidth || 300, H = this.box.clientHeight || 120;
    const ps = d.players.filter((p) => p.world === this.world && p.x != null);
    let x0, x1, z0, z1;
    if (ps.length) {
      x0 = Math.min(...ps.map((p) => p.x)) - 48; x1 = Math.max(...ps.map((p) => p.x)) + 48;
      z0 = Math.min(...ps.map((p) => p.z)) - 48; z1 = Math.max(...ps.map((p) => p.z)) + 48;
    } else {
      const w = d.worlds.find((x) => x.name === this.world);
      if (!w?.tiles.length) return;
      x0 = Math.min(...w.tiles.map((t) => t[0])) * 256; x1 = (Math.max(...w.tiles.map((t) => t[0])) + 1) * 256;
      z0 = Math.min(...w.tiles.map((t) => t[1])) * 256; z1 = (Math.max(...w.tiles.map((t) => t[1])) + 1) * 256;
    }
    this.cx = (x0 + x1) / 2; this.cz = (z0 + z1) / 2;
    const f = Math.min(W / (x1 - x0), H / (z1 - z0));
    // whole pixels per block when it is near one or more, so the blocks stay sharp
    this.scale = f >= 1 ? Math.min(3, Math.floor(f)) : Math.max(0.25, f);
  }

  tile(x, z, mtime) {
    const k = `${this.world}/${x}_${z}`;
    let t = this.tiles.get(k);
    if (!t || t.mtime !== mtime) {
      const img = new Image();
      t = { img, ok: false, mtime };
      img.onload = () => { t.ok = true; this.draw(); };
      img.src = `/api/servers/${encodeURIComponent(this.ctx.sid)}/map/${encodeURIComponent(this.world)}/${x}_${z}.png?m=${mtime}`;
      this.tiles.set(k, t);
    }
    return t;
  }

  face(name) {
    if (!this.heads.has(name)) {
      const c = head(name, 8);
      this.heads.set(name, c);
      setTimeout(() => this.draw(), 800);
    }
    return this.heads.get(name);
  }

  draw() {
    const W = this.box.clientWidth, H = this.box.clientHeight;
    if (!W || !H) return;
    const dpr = window.devicePixelRatio || 1;
    if (this.canvas.width !== Math.round(W * dpr) || this.canvas.height !== Math.round(H * dpr)) {
      this.canvas.width = Math.round(W * dpr); this.canvas.height = Math.round(H * dpr);
    }
    // drawn in device pixels, shown at the box's size (without this a canvas shows at its pixel size – doubled)
    this.canvas.style.width = W + 'px';
    this.canvas.style.height = H + 'px';
    const g = this.g;
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    g.imageSmoothingEnabled = this.scale < 1;
    const d = this.data;
    const w = d?.worlds.find((x) => x.name === this.world);
    const s = this.scale;
    const sx = (bx) => W / 2 + (bx - this.cx) * s, sz = (bz) => H / 2 + (bz - this.cz) * s;
    // ground nobody has seen yet: a quiet checkerboard of chunks, like fog over the world
    g.fillStyle = '#0d1517';
    g.fillRect(0, 0, W, H);
    const ck = 16 * s;
    if (ck >= 6) {
      g.fillStyle = '#101a1d';
      const ox = ((sx(0) % (2 * ck)) + 2 * ck) % (2 * ck), oz = ((sz(0) % (2 * ck)) + 2 * ck) % (2 * ck);
      for (let y = oz - 2 * ck; y < H; y += ck) {
        for (let x = ox - 2 * ck + (Math.round((y - oz) / ck) % 2 ? ck : 0); x < W; x += 2 * ck) g.fillRect(Math.round(x), Math.round(y), Math.ceil(ck), Math.ceil(ck));
      }
    }
    if (w) {
      for (const [x, z, mt] of w.tiles) {
        const px = sx(x * 256), pz = sz(z * 256), size = 256 * s;
        if (px > W || pz > H || px + size < 0 || pz + size < 0) continue;
        const t = this.tile(x, z, mt);
        if (t.ok) g.drawImage(t.img, Math.floor(px), Math.floor(pz), Math.ceil(size) + 1, Math.ceil(size) + 1);
      }
    }
    // players: their head, with a ring, and the name under it
    for (const p of d?.players || []) {
      if (p.x == null || (p.world && p.world !== this.world)) continue;
      const x = sx(p.x), y = sz(p.z), r = this.mini ? 7 : 13;
      g.fillStyle = 'rgba(0,0,0,0.45)';
      g.beginPath(); g.arc(x, y + 2, r + 3, 0, Math.PI * 2); g.fill();
      g.save();
      g.beginPath(); g.roundRect ? g.roundRect(x - r, y - r, r * 2, r * 2, 4) : g.rect(x - r, y - r, r * 2, r * 2); g.clip();
      g.imageSmoothingEnabled = false;
      g.drawImage(this.face(p.name), x - r, y - r, r * 2, r * 2);
      g.restore();
      g.strokeStyle = p.name === this.follow ? 'rgb(181,211,113)' : '#ffffff';
      g.lineWidth = 2;
      g.strokeRect(x - r - 1, y - r - 1, r * 2 + 2, r * 2 + 2);
      if (!this.mini) {
        g.font = '600 12px -apple-system, system-ui, sans-serif';
        const tw = g.measureText(p.name).width;
        g.fillStyle = 'rgba(10,16,18,0.8)';
        g.fillRect(x - tw / 2 - 6, y + r + 5, tw + 12, 19);
        g.fillStyle = '#e6eee9';
        g.fillText(p.name, x - tw / 2, y + r + 18);
      }
    }
  }

  input() {
    let drag = null;
    const c = this.canvas;
    c.addEventListener('pointerdown', (e) => { drag = { x: e.clientX, y: e.clientY, cx: this.cx, cz: this.cz }; c.setPointerCapture(e.pointerId); c.classList.add('grabbing'); this.follow = null; this.onfollow?.(null); });
    c.addEventListener('pointermove', (e) => {
      const r = c.getBoundingClientRect();
      const bx = Math.floor(this.cx + (e.clientX - r.left - r.width / 2) / this.scale), bz = Math.floor(this.cz + (e.clientY - r.top - r.height / 2) / this.scale);
      this.oncoords?.(bx, bz);
      if (!drag) return;
      this.cx = drag.cx - (e.clientX - drag.x) / this.scale;
      this.cz = drag.cz - (e.clientY - drag.y) / this.scale;
      this.draw();
    });
    const end = () => { drag = null; c.classList.remove('grabbing'); };
    c.addEventListener('pointerup', end);
    c.addEventListener('pointercancel', end);
    c.addEventListener('wheel', (e) => {
      e.preventDefault();
      const r = c.getBoundingClientRect();
      const mx = e.clientX - r.left - r.width / 2, my = e.clientY - r.top - r.height / 2;
      const bx = this.cx + mx / this.scale, bz = this.cz + my / this.scale;
      this.zoom(e.deltaY < 0 ? 1.25 : 0.8, false);
      this.cx = bx - mx / this.scale; this.cz = bz - my / this.scale;
      this.draw();
    }, { passive: false });
    c.tabIndex = 0;
    c.addEventListener('keydown', (e) => {
      const k = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key];
      if (k) { e.preventDefault(); this.cx += (k[0] * 64) / this.scale; this.cz += (k[1] * 64) / this.scale; this.draw(); }
      if (e.key === '+' || e.key === '=') this.zoom(1.25);
      if (e.key === '-') this.zoom(0.8);
    });
  }

  zoom(f, redraw = true) {
    this.scale = Math.max(0.0625, Math.min(8, this.scale * f));
    if (redraw) this.draw();
  }
}

export async function mount(root, ctx) {
  const box = h('div.mapbox');
  const worlds = h('div.map-float');
  const people = h('div.map-people');
  const coords = h('div.map-coords', { text: 'x –  z –' });
  const note = h('div.map-empty');
  const view = new MapView(box, ctx);
  const tools = h('div.map-tools', worlds, h('div', { style: { flex: '1' } }),
    h('div.map-float',
      h('button.icon-btn', { type: 'button', 'aria-label': 'Zoom in', on: { click: () => view.zoom(1.5) } }, icon('zoomin', 19)),
      h('button.icon-btn', { type: 'button', 'aria-label': 'Zoom out', on: { click: () => view.zoom(1 / 1.5) } }, icon('zoomout', 19)),
      h('button.icon-btn', { type: 'button', 'aria-label': 'Back to the spawn', title: 'Spawn', on: { click: () => {
        const info = view.data?.info.find((w) => w.name === view.world);
        view.follow = null; view.cx = info?.spawn?.[0] ?? 0; view.cz = info?.spawn?.[2] ?? 0; view.draw(); drawPeople(view.data);
      } } }, icon('target', 19))));
  box.append(tools, coords, people, note);
  root.append(h('div.page-head', h('h1', icon('map', 26), 'Map')), box);
  view.oncoords = (x, z) => { coords.textContent = `x ${x}  z ${z}`; };
  view.onfollow = () => drawPeople(view.data);

  function drawPeople(d) {
    clear(people);
    for (const p of d?.players || []) {
      people.append(h('button' + (view.follow === p.name ? '.on' : ''), { type: 'button', title: p.x != null ? `${Math.round(p.x)}, ${Math.round(p.y)}, ${Math.round(p.z)} in ${p.world}` : '', on: { click: () => {
        view.follow = view.follow === p.name ? null : p.name;
        if (p.x != null) { view.cx = p.x; view.cz = p.z; if (p.world) view.world = p.world; }
        view.scale = Math.max(view.scale, 2);
        view.draw(); drawPeople(view.data); drawWorlds(view.data);
      } } }, head(p.name, 22), p.name));
    }
  }
  function drawWorlds(d) {
    clear(worlds);
    for (const w of d?.worlds || []) {
      const label = /nether/.test(w.name) ? 'Nether' : /the_end|_end$/.test(w.name) ? 'The End' : 'Overworld';
      const ico = /nether/.test(w.name) ? 'bolt' : /end/.test(w.name) ? 'moon' : 'sun';
      worlds.append(h('button.seg-btn', { type: 'button', role: 'radio', 'aria-checked': String(w.name === view.world), title: w.name, on: { click: () => {
        view.world = w.name; view.placed = false; view.follow = null; view.load(); drawWorlds(d);
      } } }, icon(ico, 17), label));
    }
  }
  view.onchange = (d) => {
    drawPeople(d); drawWorlds(d);
    clear(note);
    const tilesThere = d.worlds.some((w) => w.tiles.length);
    if (!tilesThere) {
      note.append(d.plugin ? empty('map', 'The map draws itself', 'As soon as the server runs with the Lotus plugin, the world around the players appears here – and grows as they explore.')
        : empty('map', 'A map needs Paper', 'The map comes from the Lotus plugin, which runs on Paper servers.'));
    }
  };
  return () => view.stop();
}
