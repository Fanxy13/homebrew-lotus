// Charts for the panel: one measure per chart (never two scales), a 2px line with a light wash under it,
// hairline grid, a crosshair that finds the nearest time and a tooltip with the value first. And ring gauges.
import { h } from './ui.js';

const NS = 'http://www.w3.org/2000/svg';
const el = (t, a = {}) => { const e = document.createElementNS(NS, t); for (const [k, v] of Object.entries(a)) e.setAttribute(k, v); return e; };

function nice(max) {
  if (max <= 0) return 1;
  const p = 10 ** Math.floor(Math.log10(max));
  for (const m of [1, 2, 2.5, 5, 10]) if (max <= m * p) return m * p;
  return 10 * p;
}

// line(box, {t: [epoch…], v: [number|null…]}, {color, unit, max, format, label})
export function line(box, data, opt = {}) {
  box.replaceChildren();
  box.classList.add('chart');
  const pts = data.t.map((t, i) => [t, data.v[i]]).filter((p) => p[1] != null);
  if (pts.length < 2) {
    box.append(h('div.chart-empty', { text: opt.empty || 'Numbers come in while the server runs' }));
    return;
  }
  const W = Math.max(120, box.clientWidth || 300), H = Math.max(80, box.clientHeight || 140);
  const pad = { l: 34, r: 8, t: 8, b: 20 };
  const t0 = pts[0][0], t1 = pts[pts.length - 1][0];
  const top = Math.max(...pts.map((p) => p[1]));
  // whole numbers (players): a top that halves into a whole number
  const vmax = opt.max ?? (opt.whole ? Math.max(2, Math.ceil((top * 1.2) / 2) * 2) : nice(top * 1.1));
  const x = (t) => pad.l + ((t - t0) / Math.max(1, t1 - t0)) * (W - pad.l - pad.r);
  const y = (v) => pad.t + (1 - v / vmax) * (H - pad.t - pad.b);
  const fmt = opt.format || ((v) => `${Math.round(v * 10) / 10}${opt.unit || ''}`);
  const svg = el('svg', { viewBox: `0 0 ${W} ${H}`, role: 'img', 'aria-label': opt.label || 'Chart' });
  const grid = el('g', { class: 'grid' }), axis = el('g', { class: 'axis' });
  for (let i = 0; i <= 2; i++) {
    const v = (vmax * i) / 2, yy = y(v);
    grid.append(el('line', { x1: pad.l, x2: W - pad.r, y1: yy, y2: yy }));
    const tx = el('text', { x: pad.l - 6, y: yy + 4, 'text-anchor': 'end' });
    tx.textContent = fmt(v).replace(/\.0(?=\D|$)/, '');
    axis.append(tx);
  }
  const span = t1 - t0;
  const tick = (t) => {
    const d = new Date(t * 1000);
    return span > 2 * 86400 ? d.toLocaleDateString([], { weekday: 'short' }) : d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  };
  for (const f of [0, 0.5, 1]) {
    const t = t0 + span * f;
    const tx = el('text', { x: x(t), y: H - 4, 'text-anchor': f === 0 ? 'start' : f === 1 ? 'end' : 'middle' });
    tx.textContent = tick(t);
    axis.append(tx);
  }
  // the line, broken where the server did not run
  let d = '', wash = '', open = false, start = 0;
  data.t.forEach((t, i) => {
    const v = data.v[i];
    if (v == null) { if (open) wash += `L${x(data.t[i - 1])},${y(0)}L${start},${y(0)}Z`; open = false; return; }
    d += `${open ? 'L' : 'M'}${x(t).toFixed(1)},${y(v).toFixed(1)}`;
    if (!open) { start = x(t); wash += `M${x(t).toFixed(1)},${y(v).toFixed(1)}`; } else wash += `L${x(t).toFixed(1)},${y(v).toFixed(1)}`;
    open = true;
  });
  if (open) wash += `L${x(pts[pts.length - 1][0])},${y(0)}L${start},${y(0)}Z`;
  const color = opt.color || 'rgb(var(--key))';
  svg.append(grid, el('path', { d: wash, class: 'wash', fill: color }), el('path', { d, class: 'series', stroke: color }), axis);
  const last = pts[pts.length - 1];
  svg.append(el('circle', { cx: x(last[0]), cy: y(last[1]), r: 4, class: 'dot', fill: color }));
  const cross = el('line', { class: 'cross', y1: pad.t, y2: H - pad.b, visibility: 'hidden' });
  const hov = el('circle', { r: 4.5, class: 'dot', fill: color, visibility: 'hidden' });
  svg.append(cross, hov);
  const tip = h('div.tip', { hidden: true });
  box.append(svg, tip);
  const show = (px) => {
    const t = t0 + ((px - pad.l) / (W - pad.l - pad.r)) * span;
    let best = pts[0];
    for (const p of pts) if (Math.abs(p[0] - t) < Math.abs(best[0] - t)) best = p;
    const cx = x(best[0]), cy = y(best[1]);
    cross.setAttribute('x1', cx); cross.setAttribute('x2', cx); cross.setAttribute('visibility', 'visible');
    hov.setAttribute('cx', cx); hov.setAttribute('cy', cy); hov.setAttribute('visibility', 'visible');
    tip.replaceChildren(h('b', { text: fmt(best[1]) }), h('span', { text: new Date(best[0] * 1000).toLocaleString([], { weekday: span > 86400 ? 'short' : undefined, hour: '2-digit', minute: '2-digit' }) }));
    tip.hidden = false;
    const r = box.getBoundingClientRect();
    const sx = (cx / W) * r.width, sy = (cy / H) * r.height;
    tip.style.left = Math.min(r.width - tip.offsetWidth, Math.max(0, sx - tip.offsetWidth / 2)) + 'px';
    tip.style.top = Math.max(0, sy - tip.offsetHeight - 12) + 'px';
  };
  svg.addEventListener('pointermove', (e) => { const r = svg.getBoundingClientRect(); show(((e.clientX - r.left) / r.width) * W); });
  svg.addEventListener('pointerleave', () => { tip.hidden = true; cross.setAttribute('visibility', 'hidden'); hov.setAttribute('visibility', 'hidden'); });
  svg.tabIndex = 0;
  svg.addEventListener('focus', () => show(W - pad.r));
  svg.addEventListener('blur', () => { tip.hidden = true; });
}

// ring(value, max, {label, sub, color}) → element: a gauge whose fill says how full it is
export function ring(value, max, { label, sub, color } = {}) {
  const r = 46, c = 2 * Math.PI * r;
  const f = value == null ? 0 : Math.max(0, Math.min(1, value / max));
  const svg = el('svg', { viewBox: '0 0 112 112', role: 'img', 'aria-label': `${label} ${sub || ''}` });
  svg.append(el('circle', { cx: 56, cy: 56, r, fill: 'none', stroke: 'var(--panel-3)', 'stroke-width': 9 }));
  const arc = el('circle', { cx: 56, cy: 56, r, fill: 'none', stroke: color || 'rgb(var(--key))', 'stroke-width': 9,
    'stroke-linecap': 'round', 'stroke-dasharray': `${c * f} ${c}`, transform: 'rotate(-90 56 56)' });
  arc.style.transition = 'stroke-dasharray 0.5s';
  if (f > 0) svg.append(arc);
  return h('div.ring-wrap', svg, h('div.ring-label', h('b', { text: label }), sub ? h('span', { text: sub }) : null));
}

// The color a fill should have: good, so-so, bad
export function level(v, good, bad, higherIsBetter = true) {
  if (v == null) return 'var(--faint)';
  const ok = higherIsBetter ? v >= good : v <= good;
  const poor = higherIsBetter ? v < bad : v > bad;
  return ok ? 'rgb(var(--key))' : poor ? 'rgb(var(--bad))' : 'rgb(var(--salute))';
}
