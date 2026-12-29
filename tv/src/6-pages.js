// The pages.

const seriesOrFilm = (t) => Library.kindOf(t.k);
/** What a poster says about a title. */
const posterOf = (t) => {
  const r = t.r > 0 && t.r <= 10 ? t.r.toFixed(1) : '', small2 = el('small');
  if (r) small2.append(el('span', 'gold', '★ '), r + '   ');
  if (t.y) small2.append(String(t.y));
  return { img: t.p && sized(t.p, 'w342'), name: t.n, cap: t.n, small: small2, seen: Marks.watched(seriesOrFilm(t), t.k) };
};
const tileOf = (c) => ({ img: c.l, name: c.n, cap: c.n });
const openTitle = (t) => { const kind = seriesOrFilm(t); Pages.push(kind === 'movie' ? new MoviePage(t) : new SeriesPage(t)); };
const heart = (t) => Toast(Marks.toggleList(t.k) ? 'انضاف للمفضلة' : 'انشال من المفضلة');

/** Stars, year, length and kinds, in one line. */
const metaLine = (d, extra = []) => {
  const m = el('div', 'meta');
  if (d.rating > 0) m.append(el('span', 'star', [at(icon('star'), { color: '#E3BA45' }), d.rating.toFixed(1)]));
  for (const x of [d.year && String(d.year), d.minutes > 0 && span(d.minutes), ...extra, (d.genres || []).slice(0, 3).join('، ')]) if (x) m.append(el('span', 'cut', x));
  return m;
};

/** The wide picture behind a page. */
class Backdrop {
  constructor() { this.el = el('div', 'fill'); this.veil = el('div', 'veil'); this.el.className = 'hero'; this.el.append(this.veil); }
  set(url) {
    if (url === this.url) return;
    this.url = url;
    const old = this.img;
    if (old) { old.classList.remove('in'); setTimeout(() => old.remove(), 450); }
    this.img = null;
    if (!url) return;
    const i = this.img = el('img', 'back');
    i.decoding = 'async';
    i.onload = () => i.classList.add('in');
    i.src = sized(url, 'w1280');
    this.el.insertBefore(i, this.veil);
  }
}

// First page

class Home {
  constructor() {
    this.el = el('div', 'fill');
    this.back = new Backdrop();
    this.say = at(el('div', 'say'), { top: '148px', height: '330px' });
    this.back.el.append(this.say);
    this.shelves = new Shelves({ top: 480, height: 600, first: 0,
      show: (x, r) => (r.type === 'card' ? this.card(x) : r.type === 'tile' ? tileOf(x) : posterOf(x)),
      ok: (x, r) => (r.type === 'card' ? this.go(x) : r.type === 'tile' ? openChannel(r.items, r.at, 'قنواتك') : openTitle(x)),
      hold: (x, r) => this.held(x, r), moved: (x, r) => this.moved(x, r) });
    this.el.append(this.back.el, this.shelves.el);
  }
  card(m) {
    const t = m.x, v = m.v, next = Marks.upNext(m), left = Math.max(1, Math.ceil((v.dur - v.pos) / 60)), at2 = v.season || v.episode ? `م${v.season} ح${v.episode}` : '';
    const wide = Home.wide.get(t.k);
    return { img: wide ? sized(wide, 'w780') : t.p && sized(t.p, 'w500'), other: t.p, name: t.n, cap: t.n, stay: true, part: next ? null : v.pos / v.dur, small: next ? `${at2}، الحلقة الجاية` : `${at2 ? at2 + '، ' : ''}باقي ${span(left)}` };
  }
  update() {
    const rows = [], goOn = Marks.resume().map((m) => ({ ...m, x: Library.byKey(m.v.grp), k: m.v.grp })).filter((m) => m.x).slice(0, 25);
    if (goOn.length) rows.push({ id: 'resume', title: 'إكمال المشاهدة', type: 'card', items: goOn });
    const { movie, series, live } = Library.kinds;
    if (movie.newest.length) rows.push({ id: 'movies', title: 'أفلام مضافة حديثاً', type: 'poster', items: movie.newest });
    if (series.newest.length) rows.push({ id: 'series', title: 'مسلسلات مضافة حديثاً', type: 'poster', items: series.newest });
    const fav = Marks.fav.map((k) => live.byKey.get(k)).filter(Boolean);
    if (fav.length) rows.push({ id: 'fav', title: 'قنواتك المفضلة', type: 'tile', items: fav });
    this.shelves.set(rows);
    this.wides(goOn);
    if (this.shelves.item) this.moved(this.shelves.item, this.shelves.row);
  }
  /** The first row has wide pictures; they are fetched one after another and kept. */
  async wides(list) {
    const run = this.run = (this.run || 0) + 1;
    let got = false;
    for (const m of list) {
      if (Home.wide.has(m.k)) continue;
      const d = await Info.of(seriesOrFilm(m.x), m.x, false).catch(() => null);
      if (run !== this.run) return;
      Home.wide.set(m.k, (d && d.backdrop) || '');
      got = got || !!(d && d.backdrop);
    }
    if (got) this.shelves.again();
  }
  moved(x, r) {
    if (!x) return;
    clearTimeout(this.later);
    this.later = setTimeout(() => this.tellAbout(x, r), Date.now() - hurry < 200 ? 500 : 220);
  }
  async tellAbout(x, r) {
    const t = r.type === 'card' ? x.x : x;
    if (this.told === t) return;
    this.told = t;
    this.say.textContent = '';
    this.say.append(el('h1', '', t.n));
    if (r.type === 'tile') return this.back.set('');
    const kind = seriesOrFilm(t);
    const say = (d) => {
      this.say.textContent = '';
      const p = at(el('div', 'plot', d.plot), { webkitLineClamp: t.n.length > 26 ? 1 : 2 });
      this.say.append(el('h1', '', t.n), metaLine(d), p);
    };
    say({ rating: t.r <= 10 ? t.r : 0, year: t.y, plot: '' });
    const d = await Info.of(kind, t, false).catch(() => null);
    if (this.told !== t) return;
    if (d) say(d);
    this.back.set(d ? d.backdrop : '');
  }
  async go(m) {
    const kind = seriesOrFilm(m.x);
    if (kind === 'movie') { const t = Library.versions(m.x).find((v) => v.i === m.v.title) || Library.best(m.x); return Pages.push(new FilmPage('movie', t)); }
    const all = await episodesOf(m.x);
    if (!all) return;
    const e = all.find((o) => `series|${o.i}` === m.i) || all.find((o) => o.s === m.v.season && o.n === m.v.episode);
    e ? Pages.push(new FilmPage('series', m.x, { e, all })) : openTitle(m.x);
  }
  async held(x, r) {
    if (r.type === 'tile') return Toast(Marks.toggleFav(x.k) ? 'انضافت لقنواتك المفضلة' : 'انشالت من قنواتك المفضلة');
    const t = r.type === 'card' ? x.x : x, fav = Marks.inList.has(t.k);
    const o = [{ t: 'افتح صفحته', act: () => openTitle(t) }, { t: fav ? 'شيله من المفضلة' : 'ضيفه للمفضلة', act: () => heart(t) }];
    if (r.type === 'card') o.push({ t: 'شيله من إكمال المشاهدة', act: () => Marks.forgetPlace(t.k) });
    const i = await choose(t.n, o);
    if (i != null) o[i].act();
  }
  can() { return this.shelves.can(); }
  focus(on) { this.shelves.focus(on); }
  key(k, run) { return this.shelves.key(k, run); }
  toStart() { return this.shelves.toStart(); }
}
Home.wide = new Map();

const episodesOf = async (t) => {
  try { return (await Info.of('series', t)).episodes; } catch (e) { Toast(e.message); return null; }
};
const openChannel = (list, i, name, left) => { const p = new ChannelPage(list, i, name); p.left = left; if (!left) p.left = () => Tuner.close(); Pages.push(p); };

// Films, series: every category a row

class Shelf {
  constructor(kind) {
    this.kind = kind;
    this.el = el('div', 'fill');
    this.top = new Buttons({ left: '96px', top: '160px' });
    this.top.set([{ id: 'all', text: 'كل الكاتيجوري', icon: 'list', ok: () => this.choose() }]);
    this.shelves = new Shelves({ top: 176, height: 904, first: 0, show: posterOf,
      ok: (x, r) => (x.whole ? Pages.push(new CategoryPage(this.kind, r.cat, r.title)) : openTitle(x)), hold: (x) => { if (!x.whole) heart(x); } });
    const show = this.shelves.show;
    this.shelves.show = (x) => (x.whole ? { name: `شوف الكل، ${x.whole}`, cap: ' ' } : show(x));
    this.el.append(this.shelves.el, this.top.el);
    this.col = new Column([this.top, this.shelves], 1);
  }
  update() {
    const s = Library.kinds[this.kind], one = this.kind === 'movie' ? ['فلم', 'أفلام'] : ['مسلسل', 'مسلسلات'], rows = [], kind = this.kind;
    if (s.newest.length) rows.push({ id: 'new', cat: 'all', title: 'المضافة حديثاً', type: 'poster', items: s.newest });
    for (const c of s.cats) {
      const all = s.byCat.get(c.id).length;
      // Sorted only when the row comes near, since there can be a hundred of them.
      let items = null;
      rows.push({ id: c.id, cat: c.id, title: c.name, sub: count(all, ...one), type: 'poster',
        get items() { if (!items) { const l = Library.sorted(kind, c.id, 'new'); items = l.length > 60 ? [...l.slice(0, 60), { k: '', whole: count(all, ...one) }] : l; } return items; } });
    }
    this.shelves.set(rows);
  }
  async choose() {
    const s = Library.kinds[this.kind], o = [{ id: 'all', t: 'الكل', n: s.byKey.size }, ...s.cats.map((c) => ({ id: c.id, t: c.name, n: s.byCat.get(c.id).length }))];
    const i = await choose('الكاتيجوري', o.map((x) => ({ t: x.t, sub: String(x.n) })), { now: this.last || 0 });
    if (i == null) return;
    this.last = i;
    Pages.push(new CategoryPage(this.kind, o[i].id, o[i].id === 'all' ? (this.kind === 'movie' ? 'كل الأفلام' : 'كل المسلسلات') : o[i].t));
  }
  can() { return this.shelves.can(); }
  focus(on) { this.col.focus(on); }
  enter() { this.col.i = 1; }
  key(k, run) { return this.col.key(k, run); }
  toStart() { if (this.col.i === 0) { this.col.to(this.shelves); return true; } return this.shelves.toStart(); }
}

class CategoryPage {
  constructor(kind, cat, name) {
    Object.assign(this, { kind, cat, how: 'new' });
    this.el = el('div', 'page');
    const n = cat === 'all' ? Library.kinds[kind].byKey.size : Library.kinds[kind].byCat.get(cat).length;
    this.grid = new Grid({ top: 160, height: 920, show: posterOf, ok: openTitle, hold: heart });
    this.sort = new Buttons({ left: '96px', top: '52px' });
    this.el.append(this.grid.el, at(el('div', 'title', [name, el('span', '', count(n, kind === 'movie' ? 'فلم' : 'مسلسل', kind === 'movie' ? 'أفلام' : 'مسلسلات'))]), { top: '56px' }), this.sort.el);
    this.col = new Column([this.sort, this.grid], 1);
    this.lay();
    this.col.focus(true);
  }
  lay() {
    const names = { new: 'الأحدث أول', rate: 'الأعلى تقييم', name: 'حسب الاسم' };
    this.sort.set([{ id: 'sort', icon: 'sort', text: names[this.how], ok: async () => {
      const all = Object.keys(names), i = await choose('الترتيب', all.map((h) => ({ t: names[h], on: h === this.how })), { now: all.indexOf(this.how) });
      if (i != null) { this.how = all[i]; this.lay(); this.col.to(this.grid); }
    } }]);
    this.grid.set(Library.sorted(this.kind, this.cat, this.how));
  }
  holds() { return this.col.part === this.grid; }
  key(k, run) { if (k === 'back') { if (!this.grid.toStart() || this.col.part === this.sort) Pages.pop(this); return; } this.col.key(k, run); }
  back() { const i = this.grid.i; this.grid.set(this.grid.items); this.grid.i = i; this.grid.draw(true); }
}

// Favourites

class Favourites {
  constructor() {
    this.el = el('div', 'fill');
    this.none = el('div', 'mid', 'اضغط مطوّل على أي فلم أو مسلسل، وراح تلكاه هنا');
    this.shelves = new Shelves({ top: 176, height: 904, show: (x, r) => (r.type === 'tile' ? tileOf(x) : posterOf(x)),
      ok: (x, r) => (r.type === 'tile' ? openChannel(r.items, r.at, 'قنواتك') : openTitle(x)),
      hold: (x, r) => (r.type === 'tile' ? Marks.toggleFav(x.k) : heart(x)) });
    this.el.append(this.none, this.shelves.el);
  }
  update() {
    const of = (kind) => Marks.list.filter((k) => Library.kindOf(k) === kind).map((k) => Library.byKey(k)).filter(Boolean), rows = [];
    const movies = of('movie'), series = of('series'), live = Marks.fav.map((k) => Library.kinds.live.byKey.get(k)).filter(Boolean);
    if (movies.length) rows.push({ id: 'm', title: 'أفلامك', sub: count(movies.length, 'فلم', 'أفلام'), type: 'poster', items: movies });
    if (series.length) rows.push({ id: 's', title: 'مسلسلاتك', sub: count(series.length, 'مسلسل', 'مسلسلات'), type: 'poster', items: series });
    if (live.length) rows.push({ id: 'l', title: 'قنواتك', type: 'tile', items: live });
    this.none.classList.toggle('gone', rows.length > 0);
    this.shelves.set(rows);
  }
  can() { return this.shelves.can(); }
  focus(on) { this.shelves.focus(on); }
  key(k, run) { return this.shelves.key(k, run); }
  toStart() { return this.shelves.toStart(); }
}

// Channels

class LivePage {
  constructor() {
    this.el = el('div', 'fill');
    this.hole = el('div', 'hole'); this.msg = el('div', 'msg'); this.hole.append(this.msg);
    this.about = at(el('div'), { position: 'absolute', left: '96px', top: '796px', width: '1040px' });
    this.head = new Buttons({ right: '96px', top: '168px', width: '640px' });
    this.lines = new Lines({ x: 1184, top: 280, width: 640, rows: 7, step: 104,
      make: (c) => {
        const img = el('img', 'lg');
        img.onerror = () => { img.style.visibility = 'hidden'; };
        c.l ? (img.src = c.l) : (img.style.visibility = 'hidden');
        return el('div', 'item', [img, el('span', 'cut', c.n), Marks.inFav.has(c.k) ? at(icon('full'), { color: '#D3303B' }) : null]);
      },
      moved: () => this.look(), ok: (_, i) => this.full(i),
      hold: (c) => { Toast(Marks.toggleFav(c.k) ? 'انضافت لقنواتك المفضلة' : 'انشالت من قنواتك المفضلة'); this.lines.again(); } });
    this.el.append(this.hole, this.about, this.head.el, this.lines.el);
    this.col = new Column([this.head, this.lines], 1);
    this.group = small.get('group');
  }
  groups() {
    const s = Library.kinds.live, find = (l) => l.map((k) => s.byKey.get(k)).filter(Boolean), out = [];
    const fav = find(Marks.fav), recent = find(Marks.recent);
    if (fav.length) out.push({ id: '*fav', name: 'المفضلة', list: fav });
    if (recent.length) out.push({ id: '*recent', name: 'آخر ما شفت', list: recent });
    for (const c of s.cats) out.push({ id: c.id, name: c.name, list: s.byCat.get(c.id) });
    return out;
  }
  update() {
    this.all = this.groups();
    if (!this.all.length) { this.lines.set([]); return; }
    let g = this.all.findIndex((x) => x.id === this.group);
    if (g < 0) g = 0;
    this.show(g, true);
  }
  show(g, keep) {
    const now = this.lines.item, group = this.all[g], old = this.g;
    this.g = g;
    this.group = group.id;
    small.set('group', group.id);
    this.head.set([{ id: 'g', text: group.name.length > 24 ? group.name.slice(0, 23) + '…' : group.name, ok: () => this.choose() }]);
    // Arrows on both sides say that left and right change the group.
    const b = at(this.head.all[0].el, { width: '640px', justifyContent: 'space-between' });
    b.prepend(at(icon('go'), { transform: 'scaleX(-1)' })); b.append(icon('go'));
    if (keep && old === g && now && this.lines.items.length === group.list.length) { this.lines.items = group.list; return this.lines.again(); }
    const k = now && keep ? group.list.indexOf(now) : -1;
    this.lines.set(group.list, k >= 0 ? k : 0);
    if (this.lines.lit || this.head.lit) this.look();
  }
  async choose() {
    const i = await choose('مجموعات القنوات', this.all.map((x) => ({ t: x.name, sub: String(x.list.length), on: x.id === this.group })), { now: this.g });
    if (i != null) { this.show(i); this.col.to(this.lines); }
  }
  get rect() { return [96, 176, 1040, 585]; }
  /** The small picture follows the light, a moment after it stops. */
  look() {
    const c = this.lines.item;
    clearTimeout(this.wait);
    this.about.textContent = '';
    if (!c) return;
    this.about.append(at(el('div', 'cut', c.n), { fontSize: '46px', fontWeight: '700' }));
    if (Tuner.channel && Tuner.channel !== c) Tuner.close();
    this.heard('wait');
    this.wait = setTimeout(async () => {
      if (!this.inside) return;
      Tuner.listener = (s) => this.heard(s);
      Tuner.open(c, this.rect);
      this.heard(Tuner.state);
      const g = (await Source.guide(c.v[0].i)).filter((p) => p.to * 1000 > Date.now());
      if (this.lines.item !== c || !g.length) return;
      this.about.append(at(el('div', 'soft cut', `هسة: ${g[0].n}، لحد ${hour(new Date(g[0].to * 1000))}`), { marginTop: '10px' }));
      if (g[1]) this.about.append(el('div', 'mute cut', `بعدها: ${g[1].n}`));
    }, 600);
  }
  heard(s) {
    this.msg.textContent = '';
    if (s === 'wait') this.msg.append(el('div', 'spin'));
    if (s === 'bad') this.msg.append('هاي القناة ما تشتغل هسة');
  }
  full(i) {
    clearTimeout(this.wait);
    openChannel(this.lines.items, i, this.all[this.g].name, (c) => {
      Tuner.setBox(this.rect);
      const k = this.lines.items.indexOf(c);
      if (k >= 0) { this.lines.i = k; this.lines.draw(true); }
    });
  }
  enter() { this.inside = true; this.col.i = 1; }
  leave() { this.inside = false; clearTimeout(this.wait); Tuner.listener = null; Tuner.close(); }
  returned() { if (this.inside) { this.update(); this.look(); } }
  can() { return this.lines.can(); }
  focus(on) { this.col.focus(on); if (on) this.look(); }
  key(k, run) {
    if (k === 'chup' || k === 'chdown') { const n = this.all.length; this.show((this.g + (k === 'chup' ? 1 : n - 1)) % n); this.look(); return true; }
    if ((k === 'left' || k === 'right') && this.col.part === this.lines) {
      if (run) return true;
      const n = this.all.length;
      this.show((this.g + (k === 'left' ? 1 : n - 1)) % n);
      this.look();
      return true;
    }
    return this.col.key(k, run);
  }
  toStart() { if (this.col.part === this.lines && this.lines.i > 0) { this.lines.i = 0; this.lines.draw(true); this.look(); return true; } return false; }
}

// Search

class SearchPage {
  constructor() {
    this.el = el('div', 'fill');
    this.text = '';
    this.field = at(el('div', 'field'), { right: '96px', top: '176px', width: '800px' });
    this.keys = new Keyboard({ x: 1024, top: 306, width: 800, kind: 'ar', typed: (c) => this.type(this.text + c),
      last: (kind) => [['مسافة', () => this.type(this.text + ' ')], ['مسح', () => this.type([...this.text].slice(0, -1).join(''))], [kind === 'ar' ? 'ABC' : 'ا ب ت', () => this.keys.lay(kind === 'ar' ? 'en' : 'ar')]] });
    this.grid = new Grid({ top: 136, height: 944, cols: 3, right: 1000, show: (f) => (f.kind === 'live' ? { ...tileOf(f.x), small: 'قناة' } : posterOf(f.x)),
      ok: (f) => (f.kind === 'live' ? openChannel([f.x], 0, f.x.n) : openTitle(f.x)), hold: (f) => (f.kind === 'live' ? Toast(Marks.toggleFav(f.x.k) ? 'انضافت لقنواتك المفضلة' : 'انشالت') : heart(f.x)) });
    this.none = at(el('div', 'mid'), { right: 'auto', width: '980px' });
    this.el.append(this.grid.el, this.none, this.field, this.keys.el);
    this.now = this.keys;
    this.type('');
  }
  type(t) {
    this.text = t.replace(/^ +/, '');
    this.field.textContent = '';
    this.field.append(icon('search'), el('span', '', this.text), el('i'));
    clearTimeout(this.later);
    this.later = setTimeout(() => {
      const f = Library.search(this.text).map((x) => ({ ...x, k: x.x.k }));
      this.grid.set(f);
      this.none.textContent = f.length ? '' : this.text ? 'ماكو شي بهذا الاسم' : 'اكتب اسم فلم أو مسلسل أو قناة';
    }, 250);
  }
  update() {}
  can() { return true; }
  focus(on) { this.keys.focus(on && this.now === this.keys); this.grid.focus(on && this.now === this.grid); }
  key(k, run) {
    if (this.now.key(k, run)) return true;
    if (k === 'left' && this.now === this.keys && this.grid.can()) { this.now = this.grid; this.focus(true); return true; }
    if (k === 'right' && this.now === this.grid) { this.now = this.keys; this.focus(true); return true; }
    return k !== 'up';
  }
  toStart() { if (this.now === this.grid) { this.now = this.keys; this.focus(true); return true; } return false; }
}

// Account

class AccountTab {
  constructor() {
    this.el = el('div', 'fill');
    this.i = 0; this.subs = [];
    this.side = at(el('div', 'soft'), { position: 'absolute', left: '96px', width: '740px', top: '196px', fontSize: '31px', lineHeight: '2' });
    this.list = at(el('div'), { position: 'absolute', left: '0', top: '0' });
    this.el.append(at(el('div', 'title', 'اشتراكك'), { top: '176px' }), this.list, this.side);
  }
  enter() { this.load(); }
  async load() {
    try { this.subs = await Cloud.subscriptions(); } catch (_) {}
    if (Source.login && !Source.info) await Source.signIn().catch(() => {});
    this.update();
  }
  update() {
    const until = Source.info && Source.info.until, all = [];
    const now = { key: Source.key, login: Source.login }, others = this.subs.filter((s) => s.key !== Source.key);
    [now, ...others].forEach((s, i) => all.push({ t: `اشتراك ${i + 1}`, sub: i === 0 ? (until ? `شغال هسة، يخلص ${new Date(until * 1000).toLocaleDateString('en-GB')}` : 'شغال هسة') : 'دوس OK حتى تنتقل عليه', ok: () => { if (i) App.use(s); } }));
    all.push({ t: 'حدّث القوائم', sub: Library.loading ? 'دا يتحدث...' : Library.problem || (Library.kinds.movie.at ? `آخر تحديث ${hour(new Date(Library.kinds.movie.at))}` : ''), ok: () => { Library.refresh(); this.update(); } });
    all.push({ t: 'اطلع من الحساب', sub: Cloud.session ? Cloud.session.email : '', ok: async () => {
      if ((await choose('تطلع من حسابك على هاي الشاشة؟', [{ t: 'لا، ابقى' }, { t: 'اي، اطلع' }])) === 1) { await Cloud.signOut(); App.leave(); }
    } });
    this.all = all;
    this.i = Math.min(this.i, all.length - 1);
    this.list.textContent = '';
    all.forEach((x, n) => { x.el = at(el('div', 'card', el('div', '', [el('b', '', x.t), el('div', 'soft', x.sub)])), { top: 280 + n * 156 + 'px', right: 'auto', left: '964px' }); this.list.append(x.el); });
    this.side.textContent = '';
    this.side.append(at(el('b', '', 'من تبدّل الاشتراك'), { fontSize: '38px', color: '#EFEAE3' }), el('div', '', 'عدّله من الحاسبة أو التلفون ويوصل هنا وحده. شنو شايف، والمفضلة، ووين واصل كلها تبقى.'),
      at(el('div', 'mute', `نسخة الشاشة ${AC_VERSION}. المعلومات والصور من TMDB.`), { fontSize: '25px', marginTop: '40px' }));
    this.draw();
  }
  draw() { (this.all || []).forEach((x, i) => x.el.classList.toggle('on', this.lit && i === this.i)); }
  can() { return true; }
  focus(on) { this.lit = on; this.draw(); }
  key(k) {
    if (k === 'down') { this.i = Math.min(this.i + 1, this.all.length - 1); this.draw(); return true; }
    if (k === 'up') { if (this.i === 0) return false; this.i--; this.draw(); return true; }
    if (k === 'ok' && this.all[this.i]) { this.all[this.i].ok(); return true; }
    return k === 'left' || k === 'right';
  }
}

// One film

class MoviePage {
  constructor(t) {
    this.t = t;
    this.el = el('div', 'page');
    this.pic = new Backdrop();
    this.say = at(el('div', 'say'), { top: '96px' });
    this.pic.el.append(this.say);
    this.row = new Buttons({ right: '96px', top: '560px' });
    this.more = new Shelves({ top: 700, height: 380, first: 0, show: posterOf, ok: openTitle, hold: heart });
    this.el.append(this.pic.el, this.more.el, this.row.el);
    this.col = new Column([this.row, this.more]);
    this.words({ rating: t.r <= 10 ? t.r : 0, year: t.y, plot: '', cast: [] });
    this.lay();
    this.col.focus(true);
    this.load();
  }
  async load() {
    const d = await Info.of('movie', this.t).catch(() => null);
    if (!d) return;
    this.words(d);
    this.pic.set(d.backdrop || (this.t.p && sized(this.t.p, 'w780')));
    const like = Library.similar('movie', this.t, d);
    if (like.length) this.more.set([{ id: 'like', title: 'يشبهه', type: 'poster', items: like }]);
  }
  words(d) {
    this.say.textContent = '';
    this.say.append(el('h1', '', this.t.n), metaLine(d), at(el('div', 'plot', d.plot), { webkitLineClamp: 4 }));
    const who = [d.director && `إخراج ${d.director}`, d.cast && d.cast.length && `تمثيل ${d.cast.slice(0, 3).join('، ')}`].filter(Boolean).join('.  ');
    if (who) this.say.append(at(el('div', 'mute cut', who), { fontSize: '27px', marginTop: '14px' }));
  }
  lay() {
    const t = Library.best(this.t), p = Marks.place('movie', this.t, null), go = p && Marks.resumable(p.v), seen = Marks.watched('movie', this.t.k), n = Library.versions(this.t).length, b = [];
    const chosen = this.copy || (go && Library.versions(this.t).find((v) => v.i === p.v.title)) || t;
    b.push({ id: 'play', icon: 'play', text: go ? `كمّل من ${clock(p.v.pos)}` : 'شغّل', ok: () => Pages.push(new FilmPage('movie', chosen)) });
    if (go) b.push({ id: 'zero', icon: 'back', text: 'من البداية', ok: () => Pages.push(new FilmPage('movie', chosen, { from: 0 })) });
    b.push({ id: 'fav', icon: Marks.inList.has(this.t.k) ? 'full' : 'heart', text: 'المفضلة', ok: () => { heart(this.t); this.lay(); } });
    b.push({ id: 'seen', icon: 'check', text: seen ? 'شفته' : 'ما شايفه', ok: () => { Marks.setSeen(this.t, [[0, 0]], !seen); this.lay(); } });
    if (n > 1) b.push({ id: 'copy', text: `النسخ ${n}`, ok: async () => {
      const v = Library.versions(this.t), cats = Library.kinds.movie.cats;
      const i = await choose('النسخة', v.map((x) => ({ t: x.w || x.n, sub: (cats.find((c) => c.id === x.c) || { name: '' }).name.slice(0, 18), on: x === chosen })), { now: v.indexOf(chosen) });
      if (i != null) { this.copy = v[i]; this.lay(); Pages.push(new FilmPage('movie', v[i])); }
    } });
    this.row.set(b);
  }
  holds() { return this.col.part === this.more; }
  key(k, run) {
    if (k === 'back') return Pages.pop(this);
    if (k === 'play' || k === 'toggle') return this.row.all[0].ok();
    this.col.key(k, run);
    this.slide();
  }
  /** Going down to the row of films lifts the page, so their posters show whole. */
  slide() {
    const up = this.col.part === this.more;
    at(this.more.el, { top: up ? '456px' : '700px', height: up ? '624px' : '380px', background: up ? '#0D0C0F' : '' });
    this.row.el.classList.toggle('gone', up);
  }
  back() { this.lay(); this.more.again(); }
}

// One series

class SeriesPage {
  constructor(t) {
    this.t = t;
    this.el = el('div', 'page');
    this.pic = new Backdrop();
    this.say = at(el('div', 'say'), { top: '76px' });
    this.pic.el.append(this.say);
    this.row = new Buttons({ right: '96px', top: '384px' });
    this.tabs = new Buttons({ right: '96px', top: '496px' });
    this.tabs.moved = (b) => { this.season = b.s; this.episodes(); };
    this.eps = new Shelves({ top: 600, height: 480, first: -40, show: (e) => this.cell(e), ok: (e) => this.play(e), hold: (e) => this.held(e) });
    this.wait = at(el('div', 'mid', el('div', 'spin')), { top: '640px' });
    this.el.append(this.pic.el, this.eps.el, this.row.el, this.tabs.el, this.wait);
    this.col = new Column([this.row, this.tabs, this.eps]);
    this.d = { episodes: [] };
    this.words({ rating: t.r <= 10 ? t.r : 0, year: t.y, plot: '' });
    this.lay();
    this.col.focus(true);
    this.load();
  }
  async load() {
    try { this.d = await Info.of('series', this.t); } catch (e) { this.wait.textContent = e.message; return; }
    const all = this.d.episodes;
    this.wait.classList.toggle('gone', all.length > 0);
    if (!all.length) this.wait.textContent = 'ماكو حلقات بهذا المسلسل بعد';
    this.words(this.d);
    this.pic.set(this.d.backdrop || (this.t.p && sized(this.t.p, 'w780')));
    this.lay();
    const e = this.now();
    if (!e) return;
    this.season = e.s;
    this.seasons();
    this.episodes(e);
    this.col.to(this.eps);
  }
  /** The episode to go on with: the one stopped in, or the one after the last seen. */
  now() {
    const all = this.d.episodes, m = Marks.rows(this.t.k)[0];
    if (m && !m.v.done) { const e = all.find((o) => `series|${o.i}` === m.i) || all.find((o) => o.s === m.v.season && o.n === m.v.episode); if (e) return e; }
    let last = -1;
    all.forEach((e, i) => { if (Marks.episodeSeen(this.t.k, e)) last = i; });
    return all[last + 1] || all.find((e) => e.s > 0) || all[0];
  }
  words(d) {
    const n = new Set((d.episodes || []).map((e) => e.s).filter((s) => s > 0)).size;
    this.say.textContent = '';
    this.say.append(at(el('h1', '', this.t.n), { webkitLineClamp: 1 }), metaLine({ ...d, minutes: 0 }, [n > 1 ? count(n, 'موسم', 'مواسم').replace(/^2 موسم$/, 'موسمين') : '']), at(el('div', 'plot', d.plot), { webkitLineClamp: 2 }));
  }
  seasons() {
    const all = [...new Set(this.d.episodes.map((e) => e.s))];
    this.tabs.set(all.length > 1 ? all.map((s) => ({ id: 's' + s, s, now: s === this.season, text: s === 0 ? 'خاصة' : `الموسم ${s}`, ok: () => this.col.to(this.eps) })) : []);
    this.tabs.i = Math.max(0, all.indexOf(this.season));
    this.tabs.draw();
    this.tabs.el.style.transform = `translateX(${Math.max(0, this.tabs.i - 4) * 235}px)`;
  }
  episodes(at2) {
    if (this.tabs.all.length) { this.tabs.all.forEach((b) => { b.now = b.s === this.season; }); this.tabs.draw(); this.tabs.el.style.transform = `translateX(${Math.max(0, this.tabs.i - 4) * 235}px)`; }
    const items = this.d.episodes.filter((e) => e.s === this.season).map((e) => { e.k = e.i; return e; });
    this.eps.set([{ id: 's' + this.season, title: '', type: 'card', items }]);
    const first = at2 || items.find((e) => !Marks.episodeSeen(this.t.k, e));
    this.eps.rows[0].at = Math.max(0, items.indexOf(first));
    this.eps.again();
  }
  cell(e) {
    const p = Marks.place('series', this.t, e), on = p && Marks.resumable(p.v), left = on ? `باقي ${span(Math.max(1, Math.ceil((p.v.dur - p.v.pos) / 60)))}` : e.d ? span(Math.round(e.d / 60)) : '';
    // Sources often name an episode "Name S01 E04"; the number alone says it better.
    const plain = e.t.replace(/^.*?s\d+\s*e\d+[\s:\-–]*/i, '').trim(), name = !plain || plain === e.t && /\d/.test(plain) && Work.normalize(plain).includes(Work.normalize(this.t.n)) ? `الحلقة ${e.n}` : `${e.n}. ${plain}`;
    const back = this.d.backdrop && sized(this.d.backdrop, 'w500');
    return { img: e.p ? sized(e.p, 'w500') : back, other: back, name: `الحلقة ${e.n}`, cap: name, stay: true, small: left || ' ', part: on ? p.v.pos / p.v.dur : null, seen: Marks.episodeSeen(this.t.k, e) };
  }
  play(e) { Pages.push(new FilmPage('series', this.t, { e, all: this.d.episodes })); }
  async held(e) {
    const seen = Marks.episodeSeen(this.t.k, e), all = this.d.episodes, i = all.indexOf(e);
    const o = [{ t: seen ? 'ما شايفها' : 'شفتها', act: () => Marks.setSeen(this.t, [[e.s, e.n]], !seen, all) }, { t: 'شفت كل اللي قبلها', act: () => Marks.setSeen(this.t, all.slice(0, i).map((x) => [x.s, x.n]), true, all) },
      { t: 'شغّلها من البداية', act: () => Pages.push(new FilmPage('series', this.t, { e, all, from: 0 })) }];
    const k = await choose(`الحلقة ${e.n}`, o);
    if (k != null) { o[k].act(); this.eps.again(); this.lay(); }
  }
  lay() {
    const all = this.d.episodes, seen = Marks.watched('series', this.t.k), b = [];
    if (all.length) { const e = this.now(), p = Marks.place('series', this.t, e); b.push({ id: 'play', icon: 'play', text: `${p && Marks.resumable(p.v) ? 'كمّل' : 'شغّل'} م${e.s} ح${e.n}`, ok: () => this.play(e) }); }
    b.push({ id: 'fav', icon: Marks.inList.has(this.t.k) ? 'full' : 'heart', text: 'المفضلة', ok: () => { heart(this.t); this.lay(); } });
    if (all.length) b.push({ id: 'seen', icon: 'check', text: seen ? 'شايفه كله' : 'شفته كله', ok: () => { Marks.setSeen(this.t, seen ? all.map((e) => [e.s, e.n]) : all.map((e) => [e.s, e.n]), !seen, all); this.lay(); this.eps.again(); } });
    this.row.set(b);
  }
  holds() { return this.col.part === this.eps; }
  key(k, run) {
    if (k === 'back') return Pages.pop(this);
    if ((k === 'play' || k === 'toggle') && this.d.episodes.length) return this.play(this.now());
    this.col.key(k, run);
  }
  back() {
    this.lay();
    const e = this.now();
    if (e && this.d.episodes.length) { this.season = e.s; this.seasons(); this.episodes(e); }
  }
}
