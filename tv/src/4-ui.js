// The pieces every page is made of. One key handler, one lit thing at a time, and only transform and opacity ever move.
const el = (tag, cls, inside) => {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (typeof inside === 'string') e.textContent = inside;
  else if (inside) for (const x of [].concat(inside)) if (x) e.appendChild(typeof x === 'string' ? document.createTextNode(x) : x);
  return e;
};
const at = (e, css) => { Object.assign(e.style, css); return e; };
const ICON = {
  search: '<circle cx="11" cy="11" r="7"/><path d="M20.5 20.5L16 16"/>', user: '<circle cx="12" cy="8" r="4.5"/><path d="M3.5 21c.5-5 4-7.500 8.500-7.500s8 2.500 8.500 7.500"/>',
  list: '<path d="M4 6h16M4 12h16M4 18h10"/>', check: '<path d="M4 12.500l5.500 5.500L20 7"/>', plus: '<path d="M12 5v14M5 12h14"/>', sort: '<path d="M7 4v16M3 16l4 4 4-4M17 20V4M13 8l4-4 4 4"/>',
  back: '<path d="M4 12a8 8 0 1 0 2.500-5.800M4 3v5h5"/>', go: '<path d="M15 5l-7 7 7 7"/>', next: '<path d="M9 5l-6 7 6 7M20 12H4"/>', heart: '<path d="M12 20.500C5 15.500 3 12 3 8.700A4.700 4.700 0 0 1 12 7a4.700 4.700 0 0 1 9 1.700c0 3.300-2 6.800-9 11.800z"/>',
};
const SOLID = { play: '<path d="M6 3.500v17L20 12z"/>', pause: '<path d="M6 4h4.500v16H6zM13.500 4H18v16h-4.500z"/>', star: '<path d="M12 2.500l3 6.300 6.800.9-5 4.700 1.300 6.800L12 17.900l-6.100 3.300 1.300-6.800-5-4.700 6.800-.9z"/>', full: ICON.heart };
const icon = (name) => {
  const s = el('span'), solid = SOLID[name];
  s.innerHTML = `<svg viewBox="0 0 24 24" ${solid ? 'fill="currentColor"' : 'fill="none" stroke="currentColor" stroke-width="2.300" stroke-linecap="round" stroke-linejoin="round"'}>${solid || ICON[name]}</svg>`;
  return s.firstChild;
};
const LOGO = '<svg class="logo" viewBox="66 84 386 344"><path d="M312 84L452 428H356L325 350H196L218 300H306L264 194z" fill="#EFEAE3"/><path d="M216 84H312L162 428H66z" fill="#A80F1A"/></svg>';

const two = (n) => String(n).padStart(2, '0');
const clock = (s) => { s = Math.max(0, Math.floor(s)); const hh = Math.floor(s / 3600); return `${hh ? hh + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)}:${two(s % 60)}`; };
const hour = (d) => `${d.getHours() % 12 || 12}:${two(d.getMinutes())} ${d.getHours() < 12 ? 'ص' : 'م'}`;
const span = (min) => {
  const hh = Math.floor(min / 60), m = Math.round(min % 60), H = hh === 1 ? 'ساعة' : hh === 2 ? 'ساعتين' : `${hh} ساعات`;
  return !hh ? `${m} دقيقة` : m ? `${H} و${m} دقيقة` : H;
};
const count = (n, one, many) => (n === 0 ? '' : n >= 3 && n <= 10 ? `${n} ${many}` : `${n} ${one}`);

/** TMDB pictures come in the size shown, not bigger. */
const sized = (url, size) => url.replace(/(image\.tmdb\.org\/t\/p\/)(w\d+(_and_h\d+[a-z_]*)?|original|w\d+_h\d+[a-z_]*)\//, `$1${size}/`);
let hurry = 0;
/** Draws a picture as the ground of a box once it is there. While a key is held the pictures wait, so moving stays quick. */
const paint = (box, url, good, bad) => {
  clearTimeout(box.later);
  const turn = box.turn = (box.turn || 0) + 1;
  if (!url) return bad && bad();
  const go = () => {
    if (Date.now() - hurry < 160) { box.later = setTimeout(go, 180); return; }
    const i = new Image();
    i.onload = () => { if (box.turn !== turn) return; box.style.backgroundImage = `url("${i.src.replace(/["\\]/g, encodeURIComponent)}")`; if (good) good(); };
    i.onerror = () => { if (box.turn === turn && bad) bad(); };
    i.src = url;
  };
  go();
};

const Toast = (text) => {
  clearTimeout(Toast.timer);
  if (Toast.el) Toast.el.remove();
  document.getElementById('app').appendChild(Toast.el = el('div', 'toast', text));
  Toast.timer = setTimeout(() => Toast.el.remove(), 2600);
};

// Pages on top of one another

const Pages = {
  open: [],
  get top() { return this.open[this.open.length - 1]; },
  push(p) {
    const under = this.top;
    this.open.push(p);
    document.getElementById('app').appendChild(p.el);
    // What is covered whole is not drawn at all.
    if (under && !p.over) under.el.classList.add('gone');
    if (p.shown) p.shown();
    return p;
  },
  pop(p = this.top) {
    const i = this.open.indexOf(p);
    if (i < 0) return;
    this.open.splice(i, 1);
    p.el.remove();
    if (p.closed) p.closed();
    const t = this.top;
    if (t && i === this.open.length) { t.el.classList.remove('gone'); if (t.back) t.back(); }
  },
  clear() { while (this.open.length) { const p = this.open.pop(); p.el.remove(); if (p.closed) p.closed(); } },
};

const KEYS = { 37: 'left', 38: 'up', 39: 'right', 40: 'down', 13: 'ok', 10009: 'back', 27: 'back', 8: 'back', 415: 'play', 19: 'pause', 10252: 'toggle', 413: 'stop',
  417: 'fast', 412: 'slow', 427: 'chup', 428: 'chdown', 33: 'chup', 34: 'chdown', 32: 'toggle' };
const Keys = {
  start() {
    let since = 0, timer = 0, held = false, last = 0;
    document.addEventListener('keydown', (e) => {
      const k = KEYS[e.keyCode];
      if (!k) return;
      e.preventDefault();
      const p = Pages.top, now = Date.now(), again = e.repeat || (since && k === 'ok');
      if (!p) return;
      if (k === 'ok') {
        if (again) return;
        since = now; held = false;
        if (p.holds && p.holds()) { timer = setTimeout(() => { held = true; Pages.top.key('hold', 0); }, 650); } else { held = true; p.key('ok', 0); }
        return;
      }
      if (e.repeat) {
        if (now - last < 75) return;
        this.run = (this.run || 0) + 1;
        hurry = now;
      } else this.run = 0;
      last = now;
      p.key(k, this.run);
    });
    document.addEventListener('keyup', (e) => {
      if (KEYS[e.keyCode] !== 'ok' || !since) return;
      since = 0;
      clearTimeout(timer);
      if (!held && Pages.top) Pages.top.key('ok', 0);
    });
  },
};

// Rows of posters, cards or channels, under one another. Only what is near the light exists.

const SIZES = {
  poster: { w: 250, h: 375, step: 296, tall: 585, cap: 34 },
  card: { w: 440, h: 248, step: 490, tall: 470, cap: 26 },
  tile: { w: 300, h: 190, step: 346, tall: 390, cap: 24 },
};
/** One cell. [x] says what to show: img, name, cap, small, part, seen. */
const makeCell = (type, x) => {
  const z = SIZES[type], c = el('div', 'cell'), box = el('div', 'box'), pic = el('div', 'pic' + (type === 'tile' ? ' logo' : '')), name = el('div', 'name', x.name);
  at(c, { width: z.w + 'px', height: z.h + 'px' }); at(pic, { width: z.w + 'px', height: z.h + 'px' });
  pic.append(name);
  // The name only stands in until the picture comes.
  const there = () => name.remove();
  paint(pic, x.img, there, () => { if (x.other && x.other !== x.img) paint(pic, x.other, there); });
  c.img = pic;
  if (x.part != null) { const b = el('div', 'bar', el('i')); b.firstChild.style.width = Math.round(x.part * 100) + '%'; pic.append(b); }
  if (x.seen) pic.append(el('div', 'seen', icon('check')));
  pic.append(el('div', 'dim'));
  box.append(pic, el('div', 'ring'));
  c.append(box);
  if (x.cap) {
    const cap = at(el('div', 'cap' + (x.stay ? ' stay' : '')), { top: z.h + z.cap + 'px' }), t = el('div', 'cut', x.cap);
    cap.append(t);
    if (x.small) cap.append(typeof x.small === 'string' ? el('small', 'cut', x.small) : x.small);
    c.append(cap);
  }
  return c;
};

class Shelves {
  constructor({ top, height, show, ok, hold, moved, first = 0 }) {
    Object.assign(this, { show, ok, hold, moved, first });
    this.el = at(el('div', 'shelves'), { top: top + 'px', height: height + 'px' });
    this.el.append(this.in = el('div', 'in'));
    this.rows = []; this.live = new Map(); this.r = 0; this.lit = false;
  }
  /** rows: {id, title, sub, type, items}. The place is kept when the rows change. */
  set(rows, force) {
    const old = this.rows[this.r], keep = old && rows.findIndex((r) => r.id === old.id), was = new Map(this.rows.map((r) => [r.id, r]));
    let y = this.first;
    for (const r of rows) {
      const o = was.get(r.id);
      r.at = o ? Math.min(o.at, Math.max(0, r.items.length - 1)) : 0;
      if (o && o.items[o.at] && o.at > 0) { const k = r.items.findIndex((x) => x.k === o.items[o.at].k); if (k >= 0) r.at = k; }
      r.y = y; y += SIZES[r.type].tall;
    }
    this.rows = rows;
    this.r = keep != null && keep >= 0 ? keep : Math.min(this.r, Math.max(0, rows.length - 1));
    for (const s of this.live.values()) s.el.remove();
    this.live.clear();
    this.draw(true);
  }
  get row() { return this.rows[this.r]; }
  get item() { return this.row && this.row.items[this.row.at]; }
  focus(on) { this.lit = on; this.draw(); if (on && this.moved) this.moved(this.item, this.row); }
  can() { return this.rows.length > 0; }
  key(k, run) {
    const r = this.row;
    if (!r) return false;
    if (k === 'left' || k === 'right') {
      const to = r.at + (k === 'left' ? 1 : -1);
      if (to < 0 || to >= r.items.length) return true;
      r.at = to;
    } else if (k === 'down' || k === 'up') {
      const to = this.r + (k === 'down' ? 1 : -1);
      if (to >= this.rows.length) return true;
      if (to < 0) return run > 0;
      this.r = to;
    } else if (k === 'ok') { this.ok(this.item, r); return true; } else if (k === 'hold') { if (this.hold) this.hold(this.item, r); return true; } else return false;
    this.draw();
    if (this.moved) this.moved(this.item, this.row);
    return true;
  }
  toStart() {
    const r = this.row;
    if (!r || (this.r === 0 && r.at === 0)) return false;
    this.r = 0; this.rows[0].at = 0; this.draw();
    return true;
  }
  draw(jump) {
    const near = (i) => i >= this.r - 1 && i <= this.r + 2;
    for (const [i, s] of this.live) if (!near(i)) { s.el.remove(); this.live.delete(i); }
    for (let i = Math.max(0, this.r - 1); i <= this.r + 2 && i < this.rows.length; i++) this.drawRow(i, jump);
    const y = this.row ? this.row.y - this.first : 0;
    if (jump) this.in.style.transition = 'none';
    this.in.style.transform = `translate3d(0,${-y}px,0)`;
    if (jump) { void this.in.offsetHeight; this.in.style.transition = ''; }
  }
  drawRow(i) {
    const r = this.rows[i], z = SIZES[r.type];
    let s = this.live.get(i);
    if (!s) {
      const e = at(el('div', 'shelf'), { transform: `translateY(${r.y}px)`, height: z.tall + 'px' });
      const head = el('div', 'head', r.title);
      if (r.sub) head.append(el('span', '', r.sub));
      const track = el('div', 'track');
      e.append(head, track);
      this.in.append(e);
      this.live.set(i, s = { el: e, track, cells: new Map() });
      track.style.transition = 'none';
      track.style.transform = `translate3d(${r.at * z.step}px,0,0)`;
      requestAnimationFrame(() => { track.style.transition = ''; });
    }
    const on = this.lit && i === this.r, many = Math.ceil(1824 / z.step) + 1;
    s.el.classList.toggle('on', i === this.r);
    s.track.style.transform = `translate3d(${r.at * z.step}px,0,0)`;
    for (const [n, c] of s.cells) if (n < r.at - 2 || n > r.at + many) { clearTimeout(c.img.later); c.remove(); s.cells.delete(n); }
    for (let n = Math.max(0, r.at - 2); n <= r.at + many && n < r.items.length; n++) {
      let c = s.cells.get(n);
      if (!c) {
        c = makeCell(r.type, this.show(r.items[n], r));
        c.style.transform = `translateX(${-n * z.step}px)`;
        s.track.append(c);
        s.cells.set(n, c);
      }
      c.className = 'cell' + (n === r.at && on ? ' on lit' : '');
    }
  }
  /** Draws one kind of thing again where it is shown, after a mark on it changed. */
  again() { for (const s of this.live.values()) s.el.remove(); this.live.clear(); this.draw(true); }
}

/** One long list in columns. */
class Grid {
  constructor({ top, height, cols = 6, right = 96, type = 'poster', show, ok, hold, gap = 485 }) {
    Object.assign(this, { cols, right, type, show, ok, hold, gap });
    this.el = at(el('div', 'shelves grid'), { top: top + 'px', height: height + 'px' });
    this.el.append(this.in = el('div', 'in'));
    this.items = []; this.cells = new Map(); this.i = 0; this.lit = false;
  }
  set(items) { this.items = items; this.i = 0; for (const c of this.cells.values()) c.remove(); this.cells.clear(); this.draw(true); }
  get item() { return this.items[this.i]; }
  can() { return this.items.length > 0; }
  focus(on) { this.lit = on; this.draw(); }
  key(k) {
    const n = this.items.length, c = this.i % this.cols;
    if (k === 'left') { if (c === this.cols - 1 || this.i + 1 >= n) return false; this.i++; } else if (k === 'right') { if (c === 0) return false; this.i--; } else if (k === 'down') {
      if (Math.floor(this.i / this.cols) === Math.floor((n - 1) / this.cols)) return true;
      this.i = Math.min(n - 1, this.i + this.cols);
    } else if (k === 'up') { if (this.i < this.cols) return false; this.i -= this.cols; } else if (k === 'ok') { this.ok(this.item); return true; } else if (k === 'hold') { if (this.hold) this.hold(this.item); return true; } else return false;
    this.draw();
    return true;
  }
  toStart() { if (this.i === 0) return false; this.i = 0; this.draw(); return true; }
  draw(jump) {
    const z = SIZES[this.type], row = Math.floor(this.i / this.cols), from = Math.max(0, row - 1) * this.cols, to = Math.min(this.items.length, (row + 3) * this.cols);
    for (const [n, c] of this.cells) if (n < from || n >= to) { clearTimeout(c.img.later); c.remove(); this.cells.delete(n); }
    for (let n = from; n < to; n++) {
      let c = this.cells.get(n);
      if (!c) {
        c = makeCell(this.type, this.show(this.items[n]));
        at(c, { transform: `translate(${-(n % this.cols) * z.step}px,${Math.floor(n / this.cols) * this.gap}px)`, right: this.right + 'px', top: '40px' });
        this.in.append(c);
        this.cells.set(n, c);
      }
      c.className = 'cell' + (n === this.i && this.lit ? ' on lit' : '');
    }
    if (jump) this.in.style.transition = 'none';
    this.in.style.transform = `translate3d(0,${-row * this.gap}px,0)`;
    if (jump) { void this.in.offsetHeight; this.in.style.transition = ''; }
  }
}

/** Lines under one another; the lit one stays near the middle. */
class Lines {
  constructor({ x, top, width, rows, step = 100, make, ok, hold, moved, edge }) {
    Object.assign(this, { n: rows, step, make, ok, hold, moved, edge });
    this.el = at(el('div', 'list'), { left: x + 'px', top: top + 'px', width: width + 'px', height: rows * step + 'px' });
    this.el.append(this.in = el('div', 'in'));
    this.items = []; this.cells = new Map(); this.i = 0; this.lit = false;
  }
  set(items, i = 0) { this.items = items; this.i = Math.max(0, Math.min(i, items.length - 1)); for (const c of this.cells.values()) c.remove(); this.cells.clear(); this.draw(true); }
  get item() { return this.items[this.i]; }
  can() { return this.items.length > 0; }
  focus(on) { this.lit = on; this.draw(); }
  key(k, run) {
    if (k === 'down' || k === 'up') {
      const to = this.i + (k === 'down' ? 1 : -1);
      if (to < 0) return run > 0 && !!this.edge;
      if (to >= this.items.length) return true;
      this.i = to;
      this.draw();
      if (this.moved) this.moved(this.item);
      return true;
    }
    if (k === 'ok') { if (this.item) this.ok(this.item, this.i); return true; }
    if (k === 'hold') { if (this.hold) this.hold(this.item, this.i); return true; }
    return false;
  }
  draw(jump) {
    const top = Math.max(0, Math.min(this.i - Math.floor(this.n / 2), this.items.length - this.n)), from = Math.max(0, top - 2), to = Math.min(this.items.length, top + this.n + 2);
    for (const [n, c] of this.cells) if (n < from || n >= to) { c.remove(); this.cells.delete(n); }
    for (let n = from; n < to; n++) {
      let c = this.cells.get(n);
      if (!c) { c = at(this.make(this.items[n], n), { top: n * this.step + 'px' }); this.in.append(c); this.cells.set(n, c); }
      c.classList.toggle('on', n === this.i && this.lit);
    }
    if (jump) this.in.style.transition = 'none';
    this.in.style.transform = `translate3d(0,${-top * this.step}px,0)`;
    if (jump) { void this.in.offsetHeight; this.in.style.transition = ''; }
  }
  again() { for (const c of this.cells.values()) c.remove(); this.cells.clear(); this.draw(true); }
}

/** Buttons side by side, the first on the right. */
class Buttons {
  constructor(css) { this.el = at(el('div', 'btns'), css); this.all = []; this.i = 0; this.lit = false; }
  /** all: {id, text, icon, ok}. */
  set(all) {
    const id = this.all[this.i] && this.all[this.i].id;
    this.all = all;
    const k = all.findIndex((b) => b.id === id);
    this.i = k >= 0 ? k : 0;
    this.el.textContent = '';
    for (const b of all) this.el.append(b.el = el('div', 'btn', [b.icon ? icon(b.icon) : null, b.text]));
    this.draw();
  }
  can() { return this.all.length > 0; }
  focus(on) { this.lit = on; this.draw(); }
  draw() { this.all.forEach((b, i) => { b.el.classList.toggle('on', this.lit && i === this.i); b.el.classList.toggle('now', !!b.now); }); }
  key(k) {
    if (k === 'left' || k === 'right') {
      const to = this.i + (k === 'left' ? 1 : -1);
      if (to < 0 || to >= this.all.length) return this.closed !== false;
      this.i = to; this.draw();
      if (this.moved) this.moved(this.all[to]);
      return true;
    }
    if (k === 'ok') { this.all[this.i].ok(); return true; }
    return false;
  }
}

/** Parts of a page above one another; up and down go between them. */
class Column {
  constructor(parts, i = 0) { this.parts = parts; this.i = i; }
  get part() { return this.parts[this.i]; }
  focus(on) {
    if (on && !this.part.can()) { const k = this.parts.findIndex((p) => p.can()); if (k >= 0) this.i = k; }
    this.parts.forEach((p, i) => p.focus(on && i === this.i));
  }
  to(p) { this.i = this.parts.indexOf(p); this.focus(true); }
  can() { return this.parts.some((p) => p.can()); }
  key(k, run) {
    if (this.part.key(k, run)) return true;
    if (k !== 'up' && k !== 'down') return false;
    for (let i = this.i + (k === 'down' ? 1 : -1); i >= 0 && i < this.parts.length; i += k === 'down' ? 1 : -1) {
      if (this.parts[i].can()) { this.i = i; this.focus(true); return true; }
    }
    return k === 'down';
  }
}

/** A list over the page to choose one thing from. Answers with its number, or null. */
const choose = (title, options, { now = 0, clear = false, idle = 0 } = {}) => new Promise((done) => {
  const page = { over: true, el: el('div', 'fill') };
  if (!clear) page.el.append(el('div', 'shade'));
  const panel = el('div', 'panel');
  // The panel sits on the right, where reading starts.
  at(panel, { left: '1120px', right: 'auto' });
  let timer = 0;
  const rest = () => { clearTimeout(timer); if (idle) timer = setTimeout(() => end(null), idle); };
  const end = (v) => { clearTimeout(timer); Pages.pop(page); done(v); };
  const list = new Lines({ x: 60, top: 180, width: 680, rows: 8, step: 104, ok: (_, i) => end(i),
    make: (o) => el('div', 'item', [o.on ? icon('check') : null, el('span', 'cut', o.t), o.sub ? el('small', '', o.sub) : null]) });
  panel.append(el('h2', 'cut', title), list.el);
  page.el.append(panel);
  page.key = (k, run) => { rest(); if (k === 'back' || (k === 'left' && !run)) return end(null); list.key(k, run); };
  list.lit = true;
  list.set(options, now);
  rest();
  Pages.push(page);
});

const LETTERS = {
  ar: { rtl: true, rows: ['ابتثجحخ', 'دذرزسشص', 'ضطظعغفق', 'كلمنهوي'] },
  en: { rows: ['1234567890', 'qwertyuiop', 'asdfghjkl', 'zxcvbnm'] },
  mail: { rows: ['1234567890', 'qwertyuiop', 'asdfghjkl.', 'zxcvbnm_-@'] },
  num: { rows: ['123', '456', '789', '0'] },
};
class Keyboard {
  constructor({ x, top, width, kind, last, typed }) {
    Object.assign(this, { width, kind, last, typed });
    this.el = at(el('div'), { position: 'absolute', left: x + 'px', top: top + 'px', width: width + 'px', height: '520px' });
    this.lit = false;
    this.lay(kind);
  }
  lay(kind) {
    this.kind = kind;
    this.el.textContent = '';
    const { rows, rtl } = LETTERS[kind], g = 12, most = Math.max(...rows.map((r) => [...r].length)), w = (this.width - g * (most - 1)) / most;
    this.keys = [];
    const add = (t, row, x, wide, act) => {
      const e = at(el('div', 'key' + (act ? ' wide' : ''), t), { left: x + 'px', top: row * 98 + 'px', width: wide + 'px' });
      this.el.append(e);
      this.keys.push({ e, row, mid: x + wide / 2, t, act });
    };
    rows.forEach((r, i) => [...r].forEach((t, n) => add(t, i, (rtl ? most - 1 - n : n) * (w + g), w)));
    const last = this.last(kind), lw = (this.width - g * (last.length - 1)) / last.length;
    last.forEach(([t, act], n) => add(t, rows.length, (last.length - 1 - n) * (lw + g), lw, act));
    this.at = this.keys[0];
    this.draw();
  }
  can() { return true; }
  focus(on) { this.lit = on; this.draw(); }
  draw() { for (const k of this.keys) k.e.classList.toggle('on', this.lit && k === this.at); }
  key(k) {
    if (k === 'ok') { this.at.act ? this.at.act() : this.typed(this.at.t); return true; }
    const a = this.at;
    let next = null;
    if (k === 'left' || k === 'right') {
      const s = k === 'left' ? -1 : 1;
      next = this.keys.filter((o) => o.row === a.row && (o.mid - a.mid) * s > 1).sort((p, q) => Math.abs(p.mid - a.mid) - Math.abs(q.mid - a.mid))[0];
    } else if (k === 'up' || k === 'down') {
      next = this.keys.filter((o) => o.row === a.row + (k === 'up' ? -1 : 1)).sort((p, q) => Math.abs(p.mid - a.mid) - Math.abs(q.mid - a.mid))[0];
    }
    if (!next) return false;
    this.at = next;
    this.draw();
    return true;
  }
}
