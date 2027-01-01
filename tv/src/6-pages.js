// The pages, laid out like the computer's and sized for a sofa.

const seriesOrFilm = (t) => Library.kindOf(t.k);
const rated = (r) => (r > 0 && r <= 10 ? r : 0);
/** What a poster says about a title. */
const posterOf = (t) => {
  const kind = seriesOrFilm(t), all = Marks.watched(kind, t.k), x = { img: t.p && sized(t.p, 'w342'), other: t.p, name: t.n, cap: t.n, small: t.y ? String(t.y) : ' ', rate: rated(t.r), seen: all };
  const s = kind === 'series' && !all && Marks.seen.get(t.k), total = s && small.get('count:' + t.k, 0);
  if (total) { const done = s.size - (s.has('0|0') ? 1 : 0); if (done > 0) { x.part = done / total; x.partText = `${done} من ${total} حلقة`; } }
  return x;
};
const tileOf = (c) => ({ img: c.l, name: c.n, cap: c.n });
const faceCell = (p) => ({ img: p.p, name: p.n.split(' ')[0], cap: p.n, small: p.role || ' ', stay: true });
/** Opens a title as the copy the viewer keeps or prefers. [exact] opens this very copy, as from its own category. */
const openTitle = (t, exact) => { const kind = seriesOrFilm(t), v = exact === true ? t : Library.best(t); Pages.push(kind === 'movie' ? new MoviePage(v) : new SeriesPage(v)); };
const heart = (t, exact) => { const on = !Marks.inList.has(t.k); if (on) Library.keep(exact === true ? t : Library.best(t)); Marks.toggleList(t.k); Toast(on ? 'انضاف للمفضلة' : 'انشال من المفضلة'); };
/** The name of a copy among its brothers: its own name, or its category when the names are the same. */
const copyName = (x, all, kind) => {
  const c = (Library.kinds[kind].cats.find((o) => o.id === x.c) || { name: '' }).name, n = x.w || x.n, same = all.filter((o) => (o.w || o.n) === n).length > 1;
  return same && c ? c : n;
};
const likeChannel = (c) => Toast(Marks.toggleFav(c.k) ? 'انضافت لقنواتك المفضلة' : 'انشالت من قنواتك المفضلة');
/** Sources often name an episode "Name S01 E04"; then the number alone says it better. */
const episodeName = (t, e) => {
  const plain = e.t.replace(/^.*?s\d+\s*e\d+[\s:\-–.]*/i, '').trim();
  return !plain || (plain === e.t && Work.normalize(plain).includes(Work.normalize(t.n))) ? '' : plain;
};
const episodeCell = (t, e, d, now) => {
  const p = Marks.place('series', t, e), on = p && Marks.resumable(p.v), back = d && d.backdrop && sized(d.backdrop, 'w500'), name = episodeName(t, e);
  return { img: e.p ? sized(e.p, 'w500') : back, other: back, name: `الحلقة ${e.n}`, cap: name ? `${e.n}. ${name}` : `الحلقة ${e.n}`, stay: true,
    small: now ? 'شغالة هسة' : on ? `باقي ${brief((p.v.dur - p.v.pos) / 60)}` : e.d ? brief(e.d / 60) : ' ', part: on ? p.v.pos / p.v.dur : null, seen: Marks.episodeSeen(t.k, e) };
};
const brief = (min) => { min = Math.max(1, Math.round(min)); const hh = Math.floor(min / 60); return hh ? `${hh} س${min % 60 ? ` و${min % 60} د` : ''}` : `${min} د`; };
const peopleOf = (d) => [...(d.crew || []), ...(d.cast || [])].map((p, i) => ({ ...p, k: 'p' + i }));
const factsOf = (d) => [d.director && `إخراج: ${d.director}`, d.language && `اللغة: ${d.language}`, d.released && `نزل: ${d.released}`, d.status, d.original && `الاسم الأصلي: \u2068${d.original}\u2069`].filter(Boolean).join('     ');

/** Rating, kinds, year, length and age, in one line. */
const metaLine = (d, extra = []) => {
  const m = el('div', 'meta'), imdb = Imdb.of(d.imdb), r = imdb || rated(d.rating);
  if (r) m.append(el('span', 'star', [icon('star'), r.toFixed(1), imdb ? el('em', '', 'IMDb') : null]));
  for (const x of [(d.genres || []).slice(0, 3).join('، '), d.year && String(d.year), d.minutes > 0 && brief(d.minutes), ...extra]) if (x) m.append(el('span', 'cut', x));
  if (d.age) m.append(el('span', 'age num', d.age));
  return m;
};
/** The title's own lettering where there is one, or its name. */
const heading = (t, d) => { if (!d || !d.logo) return el('h1', '', t.n); const e = el('div', 'mark'); paint(e, d.logo, null, () => e.replaceWith(el('h1', '', t.n))); return e; };

/** The wide picture behind a page. */
class Backdrop {
  constructor() { this.el = el('div', 'hero'); this.el.append(this.veil = el('div', 'veil')); }
  set(url) {
    if (url === this.url) return;
    this.url = url;
    const old = this.img;
    if (old) { old.classList.remove('in2'); setTimeout(() => old.remove(), 450); }
    this.img = null;
    if (!url) return;
    const i = this.img = el('div', 'back');
    this.el.insertBefore(i, this.veil);
    paint(i, sized(url, 'w1280'), () => i.classList.add('in2'));
  }
}

const cardOf = (m) => {
  const t = m.x, v = m.v, next = Marks.upNext(m), ep = v.season || v.episode ? `م${v.season} ح${v.episode}` : '', wide = Home.wide.get(t.k);
  return { img: wide ? sized(wide, 'w780') : t.p && sized(t.p, 'w500'), other: t.p, name: '', foot: [t.n, next ? `${ep}، الجاية` : `${ep ? ep + '، ' : ''}باقي ${brief((v.dur - v.pos) / 60)}`], part: next ? 0 : v.pos / v.dur };
};
const goingOn = (kind) => Marks.resume().map((m) => ({ ...m, x: Library.byKey(m.v.grp), k: m.v.grp })).filter((m) => m.x && (!kind || seriesOrFilm(m.x) === kind)).slice(0, 25);
/** Plays what was stopped in, from where it was. */
const goOn = async (m) => {
  if (seriesOrFilm(m.x) === 'movie') return Pages.push(new FilmPage('movie', Library.versions(m.x).find((v) => v.i === m.v.title) || m.x));
  const t = Library.versions(m.x).find((v) => v.i === m.v.title) || m.x, all = await episodesOf(t);
  if (!all) return;
  const e = all.find((o) => `series|${o.i}` === m.i) || all.find((o) => o.s === m.v.season && o.n === m.v.episode);
  e ? Pages.push(new FilmPage('series', t, { e, all })) : openTitle(t, true);
};
const holdCard = async (m) => {
  const t = m.x, o = [{ t: 'التفاصيل', act: () => openTitle(t) }, { t: Marks.inList.has(t.k) ? 'شيله من المفضلة' : 'ضيفه للمفضلة', act: () => heart(t) }, { t: 'شيله من إكمال المشاهدة', act: () => Marks.forgetPlace(t.k) }];
  const i = await choose(t.n, o);
  if (i != null) o[i].act();
};
/** The first row has wide pictures; they are fetched one after another and kept. */
const fetchWides = async (list, shelves) => {
  const run = shelves.widesRun = (shelves.widesRun || 0) + 1;
  let got = false;
  for (const m of list) {
    if (Home.wide.has(m.k)) continue;
    const d = await Info.of(seriesOrFilm(m.x), m.x, false).catch(() => null);
    if (run !== shelves.widesRun) return;
    Home.wide.set(m.k, (d && d.backdrop) || '');
    got = got || !!(d && d.backdrop);
  }
  if (got) shelves.again();
};
/** Rows of the kinds the first page and the film pages share. */
const showIn = (x, r) => (r.type === 'card' ? cardOf(x) : r.type === 'tile' ? tileOf(x) : r.type === 'rank' ? { ...posterOf(x), nth: r.items.indexOf(x) + 1 } : posterOf(x));
const okIn = (x, r) => (r.type === 'card' ? goOn(x) : r.type === 'tile' ? openChannel(r.items, r.at, 'قنواتك') : openTitle(x));
const holdIn = (x, r) => (r.type === 'card' ? holdCard(x) : r.type === 'tile' ? likeChannel(x) : heart(x));
const Trend = { movie: [], series: [], at: 0,
  async load(then) { if (Date.now() - this.at < 36e5 || !Tmdb.key) return; this.at = Date.now(); const [m, s] = await Promise.all([Tmdb.trending('movie'), Tmdb.trending('series')].map((p) => p.catch(() => []))); if (m.length || s.length) { this.movie = m; this.series = s; then(); } else this.at = 0; } };

// First page

class Home {
  constructor() {
    this.el = el('div', 'fill');
    this.back = new Backdrop();
    this.say = at(el('div', 'say'), { bottom: '518px' });
    this.back.el.append(this.say);
    this.row = new Buttons({ right: '96px', top: '588px' });
    this.move = at(el('div', 'fill'), { transition: 'transform .24s cubic-bezier(.2,.7,.2,1)', transform: 'translate3d(0,556px,0)' });
    this.shelves = new Shelves({ top: 150, height: 930, first: 0, show: showIn, ok: okIn, hold: holdIn, moved: (x, r) => this.moved(x, r) });
    this.move.append(this.shelves.el);
    this.el.append(this.back.el, this.row.el, this.move);
    this.col = new Column([this.row, this.shelves], 1);
  }
  update() {
    const rows = [], card = goingOn(), { movie, series, live } = Library.kinds, add = (id, title, type, items) => { if (items.length) rows.push({ id, title, type, items }); };
    add('resume', 'إكمال المشاهدة', 'card', card);
    add('movies', 'أفلام مضافة حديثاً', 'poster', movie.newest);
    add('series', 'مسلسلات مضافة حديثاً', 'poster', series.newest);
    add('tmovie', 'الأفلام الرائجة', 'rank', Trend.movie);
    add('tseries', 'المسلسلات الرائجة', 'rank', Trend.series);
    add('fav', 'قنواتك المفضلة', 'tile', Marks.fav.map((k) => live.byKey.get(k)).filter(Boolean));
    this.shelves.set(rows);
    fetchWides(card, this.shelves);
    if (this.shelves.item) { this.moved(this.shelves.item, this.shelves.row); this.slide(); }
    if (!this.trended) { this.trended = true; setTimeout(() => Trend.load(() => { if (App.shell) App.shell.update(); }), 2500); }
  }
  /** The first row stands under the big picture; the others have the whole page. */
  slide() {
    const low = this.shelves.r === 0;
    this.move.style.transform = low ? 'translate3d(0,556px,0)' : 'translate3d(0,0,0)';
    this.back.el.classList.toggle('off', !low); this.row.el.classList.toggle('gone', !low);
  }
  moved(x, r) {
    this.slide();
    if (!x || this.shelves.r > 0) return;
    clearTimeout(this.later);
    this.later = setTimeout(() => this.tellAbout(x, r), Date.now() - hurry < 200 ? 500 : 200);
  }
  async tellAbout(x, r) {
    const t = r.type === 'card' ? x.x : x;
    if (r.type === 'tile') return;
    this.x = x; this.r = r; this.buttons();
    if (this.told === t) return;
    this.told = t;
    const say = (d) => { this.say.textContent = ''; this.say.append(heading(t, d), metaLine(d), at(el('div', 'plot', d.plot), { webkitLineClamp: 2 })); };
    say({ rating: t.r, year: t.y, plot: '' });
    const d = await Info.of(seriesOrFilm(t), t, false).catch(() => null);
    if (this.told !== t) return;
    if (d) say(d);
    this.back.set(d ? d.backdrop : '');
  }
  buttons() {
    const { x, r } = this, t = r.type === 'card' ? x.x : x, on = r.type === 'card';
    this.row.set([{ id: 'play', main: true, icon: 'play', text: on ? 'كمّل' : 'شوف هسه', ok: () => (on ? goOn(x) : seriesOrFilm(t) === 'movie' ? Pages.push(new FilmPage('movie', Library.best(t))) : openTitle(t)) },
      { id: 'more', text: 'التفاصيل', ok: () => openTitle(t) }, { id: 'fav', round: true, icon: Marks.inList.has(t.k) ? 'check' : 'plus', text: 'المفضلة', ok: () => { heart(t); this.buttons(); } }]);
  }
  can() { return this.shelves.can(); }
  focus(on) { this.col.focus(on); }
  enter() { this.col.i = 1; }
  key(k, run) { return this.col.key(k, run); }
  toStart() { if (this.col.i === 0) return false; const r = this.shelves.toStart(); if (r) this.moved(this.shelves.item, this.shelves.row); return r; }
}
Home.wide = new Map();

const episodesOf = async (t) => {
  try { return (await Info.of('series', t)).episodes; } catch (e) { Toast(e.message); return null; }
};
const openChannel = (list, i, name, left) => { const p = new ChannelPage(list, i, name); p.left = left; if (!left) p.left = () => Tuner.close(); Pages.push(p); };

// Films and series: the categories on the right, what is in one on the left

const YEARS = [['الكل', null], ['2026', [2026, 2030]], ['2025', [2025, 2025]], ['2024', [2024, 2024]], ['2020 لحد 2023', [2020, 2023]], ['2010 لحد 2019', [2010, 2019]], ['2000 لحد 2009', [2000, 2009]], ['قبل 2000', [1900, 1999]]];
const RATES = [['الكل', 0], ['فوق 8', 8], ['فوق 7', 7], ['فوق 6', 6]], SORTS = [['المضاف حديثاً', 'new'], ['الأعلى تقييماً', 'rate'], ['حسب الاسم', 'name']];

class Browse {
  constructor(kind) {
    this.kind = kind;
    this.el = el('div', 'fill');
    this.f = { sort: 'new', year: null, rate: 0, fresh: false };
    const right = 504;
    this.side = new Lines({ x: 1464, top: 236, width: 360, rows: 9, step: 88, mark: true, ok: () => this.split.key('left', 0),
      make: (c) => el('div', 'item group', [el('span', 'cut', c.name)]), moved: () => { clearTimeout(this.later); this.later = setTimeout(() => this.fill(), 260); } });
    const ok = this.side.key.bind(this.side);
    this.side.key = (k, run) => (k === 'ok' ? false : ok(k, run));
    this.bar = new Buttons({ right: right + 'px', top: '148px' }, 'chips');
    this.shelves = new Shelves({ top: 236, height: 844, first: 0, right, show: showIn, ok: okIn, hold: holdIn });
    this.grid = new Grid({ top: 222, height: 858, cols: 5, right, type: 'thumb', gap: 462, show: posterOf, ok: (t) => openTitle(t, this.cat !== 'all'), hold: (t) => heart(t, this.cat !== 'all') });
    this.none = at(el('div', 'mid2 gone', 'ماكو شي بهاي الاختيارات'), { right: '504px' });
    this.what = { can: () => this.now.can(), focus: (on) => { this.shelves.focus(on && this.now === this.shelves); this.grid.focus(on && this.now === this.grid); }, key: (k, run) => this.now.key(k, run) };
    this.now = this.shelves;
    this.el.append(at(el('div', 'title', kind === 'movie' ? 'أفلام' : 'مسلسلات'), { top: '148px' }), this.side.el, this.bar.el, this.shelves.el, this.grid.el, this.none);
    this.col = new Column([this.bar, this.what], 1);
    this.split = new Split(this.side, this.col);
    // Going in shows the category at once, from its first title.
    this.split.enter = () => { clearTimeout(this.later); this.fill(); this.col.i = 1; };
    this.chips();
  }
  get cat() { return this.side.item ? this.side.item.id : 'all'; }
  update() {
    const s = Library.kinds[this.kind], cats = [{ id: 'all', name: this.kind === 'movie' ? 'كل الأفلام' : 'كل المسلسلات' }, ...s.cats], id = this.cat;
    const fresh = this.known !== s;
    this.known = s;
    if (fresh || !this.side.items.length) this.side.set(cats, Math.max(0, cats.findIndex((c) => c.id === id)));
    if (fresh || this.now === this.shelves) this.fill(true); else this.grid.set2();
    if (!this.trended) { this.trended = true; Trend.load(() => { if (App.shell) App.shell.update(); }); }
  }
  chips() {
    const f = this.f, name = (all, v) => all.find((x) => x[1] === v)[0], ask = (title, all, get, set) => async () => {
      const i = await choose(title, all.map((x) => ({ t: x[0], on: x[1] === get() })), { now: Math.max(0, all.findIndex((x) => x[1] === get())) });
      if (i != null) { set(all[i][1]); this.chips(); this.fill(); }
    };
    this.bar.set([{ id: 'sort', now: f.sort !== 'new', text: 'الترتيب: ' + name(SORTS, f.sort), ok: ask('الترتيب', SORTS, () => f.sort, (v) => { f.sort = v; }) },
      { id: 'year', now: !!f.year, text: 'السنة: ' + name(YEARS, f.year), ok: ask('السنة', YEARS, () => f.year, (v) => { f.year = v; }) },
      { id: 'rate', now: !!f.rate, text: 'التقييم: ' + name(RATES, f.rate), ok: ask('التقييم', RATES, () => f.rate, (v) => { f.rate = v; }) },
      { id: 'fresh', now: f.fresh, text: 'ما شفته بس', ok: () => { f.fresh = !f.fresh; this.chips(); this.fill(); } }]);
  }
  fill(keep) {
    const f = this.f, s = Library.kinds[this.kind], plain = f.sort === 'new' && !f.year && !f.rate && !f.fresh, rows = this.cat === 'all' && plain, id = rows ? 'rows' : JSON.stringify([this.cat, f]);
    if (!keep && id === this.shown) return;
    const lit = this.shelves.lit || this.grid.lit;
    this.shown = id;
    this.now = rows ? this.shelves : this.grid;
    this.shelves.el.classList.toggle('gone', !rows); this.grid.el.classList.toggle('gone', rows);
    if (rows) {
      const r = [], add = (i, title, type, items) => { if (items.length) r.push({ id: i, title, type, items }); }, card = goingOn(this.kind);
      add('resume', 'إكمال المشاهدة', 'card', card); add('new', 'مضاف حديثاً', 'poster', s.newest); add('trend', 'الرائج هذا الأسبوع', 'rank', Trend[this.kind]); add('top', 'الأعلى تقييماً', 'poster', s.top);
      this.shelves.set(r);
      fetchWides(card, this.shelves);
    } else this.grid.set(Library.filtered(this.kind, this.cat, f));
    this.none.classList.toggle('gone', this.now.can());
    if (lit) this.what.focus(true);
  }
  can() { return true; }
  enter() { this.split.on = this.col; this.col.i = 1; }
  leave() { clearTimeout(this.later); }
  focus(on) { this.split.focus(on); }
  key(k, run) { return this.split.key(k, run); }
  holds() { return this.split.on === this.col && this.col.i === 1; }
  /** Back goes one step at a time: the first title, the categories, the top. */
  toStart() { if (this.split.on === this.side) return false; if (this.col.i === 1 && this.now.toStart()) return true; this.split.to(this.side); return true; }
}

// Favourites

class Favourites {
  constructor() {
    this.el = el('div', 'fill');
    this.none = el('div', 'mid2', 'اضغط مطوّل على أي فلم أو مسلسل، وراح تلكاه هنا');
    this.shelves = new Shelves({ top: 160, height: 920, show: (x, r) => showIn(x, r),
      ok: (x, r) => okIn(x, r),
      hold: (x, r) => holdIn(x, r) });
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
    this.about = at(el('div'), { position: 'absolute', left: '96px', top: '574px', width: '684px' });
    this.side = new Lines({ x: 1464, top: 236, width: 360, rows: 9, step: 88, mark: true, ok: () => {}, make: (g) => el('div', 'item group', [el('span', 'cut', g.name), el('small', '', String(g.list.length))]),
      moved: () => { clearTimeout(this.later); this.later = setTimeout(() => this.show(this.side.i), 260); } });
    const key = this.side.key.bind(this.side);
    this.side.key = (k, run) => (k === 'ok' ? false : key(k, run));
    this.lines = new Lines({ x: 820, top: 160, width: 612, rows: 9, step: 102,
      make: (c) => {
        const img = el('div', 'lg');
        paint(img, c.l);
        return el('div', 'item box2', [img, el('span', 'cut', c.n), el('small', 'num', [...new Set(c.v.map((v) => ['SD', '', 'HD', 'FHD', '4K'][v.q]))].filter(Boolean).slice(0, 2).join(' ')), Marks.inFav.has(c.k) ? at(icon('full'), { color: '#D3303B' }) : null]);
      },
      moved: () => this.look(), ok: (_, i) => this.full(i), hold: (c) => { likeChannel(c); this.lines.again(); } });
    this.el.append(this.hole, at(el('div', 'title', 'مباشر'), { top: '148px' }), this.about, this.side.el, this.lines.el);
    this.split = new Split(this.side, this.lines);
    this.split.enter = () => { clearTimeout(this.later); this.show(this.side.i); };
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
    if (!this.all.length) { this.lines.set([]); this.side.set([]); return; }
    const g = Math.max(0, this.all.findIndex((x) => x.id === this.group));
    this.side.set(this.all, g);
    this.show(g, true);
  }
  show(g, keep) {
    const now = this.lines.item, group = this.all[g], same = this.group === group.id && this.lines.items.length;
    if (same && !keep) return;
    this.g = g; this.group = group.id;
    small.set('group', group.id);
    if (same && now && this.lines.items.length === group.list.length) { this.lines.items = group.list; return this.lines.again(); }
    const k = now && keep ? group.list.indexOf(now) : -1;
    this.lines.set(group.list, k >= 0 ? k : 0);
    if (this.lines.lit) this.look();
  }
  get rect() { return [96, 160, 684, 385]; }
  /** The small picture follows the light, a moment after it stops. */
  look() {
    const c = this.lines.item;
    clearTimeout(this.wait);
    this.about.textContent = '';
    if (!c) return;
    this.about.append(at(el('div', 'cut', c.n), { fontSize: '40px', fontWeight: '700' }));
    if (Tuner.channel && Tuner.channel !== c) Tuner.close();
    this.heard('wait');
    this.wait = setTimeout(async () => {
      if (!this.inside) return;
      Tuner.listener = (s) => this.heard(s);
      Tuner.open(c, this.rect);
      this.heard(Tuner.state);
      const g = (await Source.guide(c.v[0].i)).filter((p) => p.to * 1000 > Date.now());
      if (this.lines.item !== c || !g.length) return;
      const bar = at(el('div', 'bar', el('i')), { margin: '16px 0' });
      bar.firstChild.style.width = Math.min(100, Math.max(0, (Date.now() / 1000 - g[0].from) / (g[0].to - g[0].from) * 100)) + '%';
      this.about.append(at(el('div', 'soft cut', g[0].n), { marginTop: '8px' }), bar);
      for (const p of g.slice(1, 4)) this.about.append(at(el('div', 'mute cut', `${hour(new Date(p.from * 1000))}   ${p.n}`), { fontSize: '26px', marginTop: '8px' }));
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
  enter() { this.inside = true; this.split.on = this.lines; }
  leave() { this.inside = false; clearTimeout(this.wait); clearTimeout(this.later); Tuner.listener = null; Tuner.close(); }
  returned() { if (this.inside) { this.update(); this.look(); } }
  can() { return this.lines.can(); }
  focus(on) { this.split.focus(on); if (on) { this.inside = true; if (this.split.on === this.lines) this.look(); } }
  holds() { return this.split.on === this.lines; }
  key(k, run) {
    if (k === 'chup' || k === 'chdown') { const n = this.all.length; this.side.i = (this.side.i + (k === 'chup' ? 1 : n - 1)) % n; this.side.draw(); this.show(this.side.i); return true; }
    return this.split.key(k, run);
  }
  toStart() { if (this.split.on === this.side) return false; this.split.to(this.side); return true; }
}

// Search

class SearchPage {
  constructor() {
    this.el = el('div', 'fill');
    this.text = '';
    this.field = at(el('div', 'field'), { right: '96px', top: '160px', width: '740px' });
    this.keys = new Keyboard({ x: 1084, top: 290, width: 740, kind: 'ar', typed: (c) => this.type(this.text + c),
      last: (kind) => [['مسافة', () => this.type(this.text + ' ')], ['مسح', () => this.type([...this.text].slice(0, -1).join(''))], [kind === 'ar' ? 'ABC' : 'ا ب ت', () => this.keys.lay(kind === 'ar' ? 'en' : 'ar')]] });
    this.grid = new Grid({ top: 136, height: 944, cols: 3, right: 1044, type: 'thumb', gap: 466, show: (f) => (f.kind === 'live' ? { ...tileOf(f.x), small: 'قناة' } : posterOf(f.x)),
      ok: (f) => (f.kind === 'live' ? openChannel([f.x], 0, f.x.n) : openTitle(f.x)), hold: (f) => (f.kind === 'live' ? Toast(Marks.toggleFav(f.x.k) ? 'انضافت لقنواتك المفضلة' : 'انشالت') : heart(f.x)) });
    this.none = at(el('div', 'mid2'), { right: 'auto', width: '980px' });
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

const ltr = (v) => `\u2066${v}\u2069`;
/** Where a subscription is, without anything that may stand before or behind the address. */
const hostOf = (l) => { const h = String((l && l.server) || '').trim().replace(/^\w+:\/\//, '').replace(/[/?#].*$/, '').replace(/^.*@/, ''); return h && ltr(h); };

/** Adding a subscription with the remote: address, name, password. */
class SourcePage {
  constructor() {
    this.el = el('div', 'page');
    this.now = 0; this.words = ['', '', ''];
    this.fields = ['الرابط', 'اليوزر', 'الباسورد'].map((t, i) => {
      const f = at(el('div', 'field'), { left: '360px', top: 128 + i * 106 + 'px', width: '1200px', direction: 'ltr' });
      this.el.append(at(el('div', 'soft', t), { position: 'absolute', left: '1590px', width: '250px', top: 150 + i * 106 + 'px', fontSize: '32px' }), f);
      return f;
    });
    this.note = at(el('div', 'soft'), { position: 'absolute', right: '360px', top: '446px', fontSize: '28px' });
    this.keys = new Keyboard({ x: 360, top: 508, width: 1200, kind: 'url', typed: (c) => this.type(this.words[this.now] + c),
      last: (kind) => [[this.now === 2 ? 'ضيف' : 'التالي', () => this.next()], ['مسح', () => this.type(this.words[this.now].slice(0, -1))], ...(kind === 'url' ? [['.com', () => this.type(this.words[0] + '.com')], ['http://', () => this.type('http://' + this.words[0].replace(/^\w+:\/\//, ''))]] : [[kind === 'up' ? 'abc' : 'ABC', () => this.keys.lay(kind === 'up' ? 'low' : 'up', true)]])] });
    this.keys.focus(true);
    this.el.append(at(el('div', 'title', 'ضيف اشتراك'), { top: '36px', right: '360px' }), this.note, this.keys.el);
    this.go(0);
  }
  go(i) {
    this.now = i;
    this.keys.lay(i ? 'low' : 'url');
    this.note.textContent = ['مثل http://example.com:8080', 'انتبه للحروف الجبيرة والصغيرة', 'انتبه للحروف الجبيرة والصغيرة'][i];
    this.draw();
  }
  type(t) { if (this.busy) return; this.words[this.now] = t.slice(0, 300); this.draw(); }
  draw() {
    this.fields.forEach((f, i) => {
      // The end of a long address is what is being typed.
      f.textContent = '';
      f.append(el('span', '', this.words[i].slice(-52)));
      if (i === this.now) f.append(el('i'));
      f.style.borderColor = i === this.now ? '#EFEAE3' : '#3A3A40';
    });
  }
  async next() {
    if (this.busy) return;
    if (this.now < 2) { if (this.words[this.now].trim()) this.go(this.now + 1); else this.note.textContent = 'اكتبه أول'; return; }
    this.busy = true;
    this.note.textContent = 'دا نتأكد من الاشتراك...';
    try {
      const s = readLogin(...this.words), probe = Object.create(Source);
      probe.login = s.login;
      await probe.signIn();
      await Cloud.saveSubscription(s);
      if (!this.gone) { Toast('انضاف لحسابك'); App.use(s); }
    } catch (e) {
      if (!this.gone) { if (e.problem === 'badAddress') this.go(0); this.note.textContent = e.message; }
    }
    this.busy = false;
  }
  closed() { this.gone = true; }
  key(k, run) {
    if (k === 'back') { if (this.busy || !this.now) return Pages.pop(this); return this.go(this.now - 1); }
    if (!this.keys.key(k, run) && k === 'up' && this.now && !this.busy) this.go(this.now - 1);
  }
}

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
    [now, ...others].filter((s) => s.login).forEach((s, i) => all.push({ t: hostOf(s.login) || `اشتراك ${i + 1}`,
      sub: `اليوزر ${ltr(s.login.username || '؟')}، ` + (s.key === Source.key ? (until ? `يخلص ${new Date(until * 1000).toLocaleDateString('en-GB')}` : 'شغال هسة') : 'مو شغال'), on: s.key === Source.key, ok: () => this.ask(s) }));
    all.push({ t: 'ضيف اشتراك', sub: 'الرابط واليوزر والباسورد', ok: () => Pages.push(new SourcePage()) });
    all.push({ t: 'حدّث القوائم', sub: Library.loading ? 'دا يتحدث...' : Library.problem || (Library.kinds.movie.at ? `آخر تحديث ${hour(new Date(Library.kinds.movie.at))}` : ''), ok: () => { Library.refresh(); this.update(); } });
    all.push({ t: 'اطلع من الحساب', sub: Cloud.session ? Cloud.session.email : '', ok: async () => {
      if ((await choose('تطلع من حسابك على هاي الشاشة؟', [{ t: 'لا، ابقى' }, { t: 'اي، اطلع' }])) === 1) { await Cloud.signOut(); App.leave(); }
    } });
    this.all = all;
    this.i = Math.min(this.i, all.length - 1);
    this.list.textContent = '';
    all.forEach((x, n) => { x.el = at(el('div', 'card', [x.on ? icon('check') : null, el('div', 'words', [el('b', 'cut', x.t), el('div', 'soft cut', x.sub)])]), { top: 280 + n * 156 + 'px', right: 'auto', left: '964px' }); this.list.append(x.el); });
    this.side.textContent = '';
    this.side.append(at(el('b', '', 'من تبدّل الاشتراك'), { fontSize: '38px', color: '#EFEAE3' }), el('div', '', 'دوس OK على اشتراك حتى تنتقل عليه أو تمسحه. شنو شايف، والمفضلة، ووين واصل كلها تبقى.'),
      at(el('div', 'mute', `نسخة الشاشة ${AC_VERSION}. المعلومات والصور من TMDB.`), { fontSize: '25px', marginTop: '40px' }), at(el('div', 'mute num', 'Information courtesy of IMDb (https://www.imdb.com). Used with permission.'), { fontSize: '21px' }));
    this.draw();
  }
  async ask(s) {
    const mine = s.key === Source.key, name = hostOf(s.login) || 'الاشتراك';
    const what = await choose(name, [...(mine ? [] : [{ t: 'انتقل عليه' }]), { t: 'امسحه من حسابك' }, { t: 'رجوع' }]);
    if (what === null || what === (mine ? 1 : 2)) return;
    if (!mine && what === 0) return App.use(s);
    if ((await choose('تمسح هذا الاشتراك؟', [{ t: 'لا، خليه' }, { t: 'اي، امسحه' }])) !== 1) return;
    try { await Cloud.removeSubscription(s.key); } catch (e) { return Toast(e.message); }
    Toast('انمسح من حسابك');
    this.i = 0;
    if (mine) return App.without(this.subs.filter((x) => x.key !== s.key));
    await this.load();
  }
  draw() {
    const all = this.all || [], from = Math.max(0, this.i - 4);
    this.list.style.transform = `translateY(${-from * 156}px)`;
    all.forEach((x, i) => { x.el.classList.toggle('on', this.lit && i === this.i); x.el.style.opacity = i < from ? 0 : 1; });
  }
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

/** A page about one title: the picture and words above, rows below that come up when the light goes down to them. */
class TitlePage {
  constructor(kind, t) {
    this.kind = kind; this.t = t;
    this.el = el('div', 'page');
    this.pic = new Backdrop();
    this.move = at(el('div', 'fill'), { height: '2100px', overflow: 'visible', transition: 'transform .24s cubic-bezier(.2,.7,.2,1)' });
    this.say = el('div', 'say');
    this.el.append(this.pic.el, this.move);
    this.move.append(this.say);
    this.quick = { rating: t.r, year: t.y, plot: '' };
  }
  words(d, lines, extra) {
    this.say.textContent = '';
    this.say.append(heading(this.t, d), metaLine(d, extra), at(el('div', 'plot', d.plot), { webkitLineClamp: lines }));
    const f = factsOf(d);
    if (f) this.say.append(el('div', 'facts cut', f));
  }
  /** Rows below: the people, then what is like it. */
  rows(d) {
    const out = [], people = peopleOf(d), like = Library.similar(this.kind, this.t, d);
    if (people.length) out.push({ id: 'people', title: 'طاقم العمل', type: 'face', items: people });
    if (like.length) out.push({ id: 'like', title: 'مشابه', type: 'poster', items: like });
    return out;
  }
  show(x, r) { return r.type === 'face' ? faceCell(x) : posterOf(x); }
  ok(x, r) { if (r.type !== 'face') openTitle(x); else if (x.id) Pages.push(new PersonPage(x)); else Toast('ماكو معلومات عن هذا الشخص'); }
  hold(x, r) { if (r.type === 'poster') heart(x); }
  slide(y) { this.move.style.transform = `translate3d(0,${-y}px,0)`; this.pic.el.classList.toggle('off', y > 400); for (const x of [this.copies, this.tabs]) if (x) x.el.style.visibility = y > 400 ? 'hidden' : ''; }
}

class MoviePage extends TitlePage {
  constructor(t) {
    super('movie', t);
    at(this.say, { bottom: 'auto', top: '0', height: '690px', display: 'flex', flexDirection: 'column', justifyContent: 'flex-end' });
    this.row = new Buttons({ right: '96px', top: '720px' });
    this.copies = new Buttons({ right: '96px', top: '846px' }, 'chips');
    this.copies.open = true;
    this.more = new Shelves({ top: 950, height: 1080, show: this.show, ok: this.ok, hold: this.hold, moved: () => {} });
    this.move.append(this.row.el, this.copies.el, this.more.el);
    this.col = new Column([this.row, this.copies, this.more]);
    this.words(this.quick, 3);
    this.lay();
    this.col.focus(true);
    this.load();
  }
  async load() {
    const d = await Info.of('movie', this.t).catch(() => null);
    if (!d) return;
    this.words(d, 3);
    this.pic.set(d.backdrop || (this.t.p && sized(this.t.p, 'w780')));
    this.more.set(this.rows(d));
  }
  lay() {
    const v = Library.versions(this.t), p = Marks.place('movie', this.t, null), go = p && Marks.resumable(p.v), seen = Marks.watched('movie', this.t.k), b = [];
    const chosen = this.copy || (go && v.find((x) => x.i === p.v.title)) || this.t;
    b.push({ id: 'play', main: true, icon: 'play', text: go ? `كمّل، باقي ${brief((p.v.dur - p.v.pos) / 60)}` : 'شوف هسه', ok: () => Pages.push(new FilmPage('movie', chosen)) });
    if (go) b.push({ id: 'zero', text: 'من البداية', ok: () => Pages.push(new FilmPage('movie', chosen, { from: 0 })) });
    b.push({ id: 'fav', round: true, icon: Marks.inList.has(this.t.k) ? 'full' : 'heart', text: 'المفضلة', ok: () => { heart(this.copy || this.t, true); this.lay(); } });
    b.push({ id: 'seen', round: true, now: seen, icon: 'check', text: seen ? 'شفته' : 'ما شايفه', ok: () => { Marks.setSeen(this.t, [[0, 0]], !seen); this.lay(); } });
    this.row.set(b);
    const name = (x) => copyName(x, v, 'movie');
    this.copies.set(v.length > 1 ? v.slice(0, 5).map((x) => ({ id: x.i, now: x === chosen, text: name(x).length > 26 ? name(x).slice(0, 25) + '…' : name(x), ok: () => { this.copy = x; Library.keep(x); this.lay(); Pages.push(new FilmPage('movie', x)); } })) : []);
  }
  holds() { return this.col.part === this.more; }
  key(k, run) {
    if (k === 'back') { if (this.col.part === this.more) { this.col.to(this.row); return this.slide(0); } return Pages.pop(this); }
    if (k === 'play' || k === 'toggle') return this.row.all[0].ok();
    this.col.key(k, run);
    this.slide(this.col.part === this.more ? 880 : 0);
  }
  back() { this.lay(); this.more.again(); }
}

// One series

class SeriesPage extends TitlePage {
  constructor(t) {
    super('series', t);
    at(this.say, { bottom: 'auto', top: '0', height: '450px', display: 'flex', flexDirection: 'column', justifyContent: 'flex-end' });
    this.row = new Buttons({ right: '96px', top: '478px' });
    this.tabs = new Buttons({ right: '96px', top: '596px' }, 'chips');
    this.tabs.moved = (b) => { this.season = b.s; this.episodes(); };
    this.more = new Shelves({ top: 680, height: 1080, show: (x, r) => (r.type === 'epi' ? episodeCell(this.t, x, this.d) : this.show(x, r)), ok: (x, r) => (r.type === 'epi' ? this.play(x) : this.ok(x, r)), hold: (x, r) => (r.type === 'epi' ? this.held(x) : this.hold(x, r)) });
    this.wait = at(el('div', 'mid2', el('div', 'spin')), { top: '680px', height: '400px' });
    this.move.append(this.row.el, this.tabs.el, this.more.el, this.wait);
    this.col = new Column([this.row, this.tabs, this.more]);
    this.d = { episodes: [] };
    this.words(this.quick, 2);
    this.lay();
    this.col.focus(true);
    this.load();
  }
  async load() {
    try { this.d = await Info.of('series', this.t); } catch (e) { this.wait.textContent = e.message; return; }
    const all = this.d.episodes, n = new Set(all.map((e) => e.s).filter((s) => s > 0)).size;
    this.wait.classList.toggle('gone', all.length > 0);
    if (!all.length) this.wait.textContent = 'ماكو حلقات بهذا المسلسل بعد';
    this.words({ ...this.d, minutes: 0, logo: '' }, 2, [n > 1 ? (n === 2 ? 'موسمين' : count(n, 'موسم', 'مواسم')) : '']);
    this.pic.set(this.d.backdrop || (this.t.p && sized(this.t.p, 'w780')));
    this.lay();
    const e = this.now();
    if (!e) return this.more.set(this.rows(this.d));
    this.season = e.s;
    this.seasons();
    this.episodes(e);
    this.col.to(this.more);
  }
  /** The episode to go on with: the one stopped in, or the one after the last seen. */
  now() {
    const all = this.d.episodes, m = Marks.rows(this.t.k)[0];
    if (m && !m.v.done) { const e = all.find((o) => `series|${o.i}` === m.i) || all.find((o) => o.s === m.v.season && o.n === m.v.episode); if (e) return e; }
    let last = -1;
    all.forEach((e, i) => { if (Marks.episodeSeen(this.t.k, e)) last = i; });
    return all[last + 1] || all.find((e) => e.s > 0) || all[0];
  }
  seasons() {
    const all = [...new Set(this.d.episodes.map((e) => e.s))];
    this.tabs.set(all.length > 1 ? all.map((s) => ({ id: 's' + s, s, now: s === this.season, text: s === 0 ? 'خاصة' : `الموسم ${s}`, ok: () => this.col.to(this.more) })) : []);
    this.tabs.i = Math.max(0, all.indexOf(this.season));
    this.tabs.draw();
  }
  episodes(first) {
    for (const b of this.tabs.all) b.now = b.s === this.season;
    this.tabs.draw();
    this.tabs.el.style.transform = `translateX(${Math.max(0, this.tabs.i - 5) * 200}px)`;
    const items = this.d.episodes.filter((e) => e.s === this.season).map((e) => { e.k = e.i; return e; });
    this.more.set([{ id: 's' + this.season, title: '', type: 'epi', items }, ...this.rows(this.d)]);
    const e = first || items.find((x) => !Marks.episodeSeen(this.t.k, x));
    this.more.rows[0].at = Math.max(0, items.indexOf(e));
    if (first || this.more.r === 0) this.more.again();
  }
  play(e) { Pages.push(new FilmPage('series', this.t, { e, all: this.d.episodes })); }
  async held(e) {
    const seen = Marks.episodeSeen(this.t.k, e), all = this.d.episodes, i = all.indexOf(e);
    const o = [{ t: seen ? 'ما شايفها' : 'شفتها', act: () => Marks.setSeen(this.t, [[e.s, e.n]], !seen, all) }, { t: 'شفت كل اللي قبلها', act: () => Marks.setSeen(this.t, all.slice(0, i).map((x) => [x.s, x.n]), true, all) },
      { t: 'شغّلها من البداية', act: () => Pages.push(new FilmPage('series', this.t, { e, all, from: 0 })) }];
    const k = await choose(`الحلقة ${e.n}`, o);
    if (k != null) { o[k].act(); this.more.again(); this.lay(); }
  }
  lay() {
    const all = this.d.episodes, seen = Marks.watched('series', this.t.k), b = [];
    if (all.length) { const e = this.now(), p = Marks.place('series', this.t, e), on = p && Marks.resumable(p.v); b.push({ id: 'play', main: true, icon: 'play', text: `${on ? 'كمّل' : 'شوف'} م${e.s} ح${e.n}${on ? `، باقي ${brief((p.v.dur - p.v.pos) / 60)}` : ''}`, ok: () => this.play(e) }); }
    b.push({ id: 'fav', round: true, icon: Marks.inList.has(this.t.k) ? 'full' : 'heart', text: 'المفضلة', ok: () => { heart(this.copy || this.t, true); this.lay(); } });
    if (all.length) b.push({ id: 'seen', round: true, now: seen, icon: 'check', text: seen ? 'شايفه كله' : 'شفته كله', ok: () => { Marks.setSeen(this.t, all.map((e) => [e.s, e.n]), !seen, all); this.lay(); this.more.again(); } });
    const v = Library.versions(this.t);
    if (v.length > 1) b.push({ id: 'copy', text: `النسخة: ${copyName(this.t, v, 'series')}`.slice(0, 34), ok: async () => {
      const i = await choose('النسخة', v.map((x) => ({ t: copyName(x, v, 'series'), on: x === this.t })), { now: Math.max(0, v.indexOf(this.t)) });
      if (i == null || v[i] === this.t) return;
      Library.keep(v[i]);
      Pages.pop(this);
      openTitle(v[i], true);
    } });
    this.row.set(b);
  }
  holds() { return this.col.part === this.more; }
  place() { this.slide(this.col.part === this.more && this.more.r > 0 ? 630 : 0); }
  key(k, run) {
    if (k === 'back') { if (this.col.part === this.more && this.more.r > 0) { this.more.r = 0; this.more.draw(); return this.place(); } return Pages.pop(this); }
    if ((k === 'play' || k === 'toggle') && this.d.episodes.length) return this.play(this.now());
    this.col.key(k, run);
    this.place();
  }
  back() {
    this.lay();
    const e = this.now();
    if (e && this.d.episodes.length && this.more.r === 0) { this.season = e.s; this.seasons(); this.episodes(e); } else this.more.again();
  }
}

// One person

class PersonPage {
  constructor(p) {
    this.p = p;
    this.el = el('div', 'page');
    this.move = at(el('div', 'fill'), { height: '1800px', overflow: 'visible', transition: 'transform .24s cubic-bezier(.2,.7,.2,1)' });
    this.photo = at(el('div', 'pic'), { position: 'absolute', right: '96px', top: '72px', width: '330px', height: '480px' });
    paint(this.photo, p.p);
    this.say = at(el('div', 'say'), { right: '474px', top: '84px', width: '1200px' });
    this.say.append(at(el('h1', '', p.n), { fontSize: '64px' }));
    this.row = new Buttons({ right: '474px', top: '472px' });
    this.head = at(el('div', 'title', 'لحظة...'), { top: '590px', fontSize: '38px' });
    this.grid = new Grid({ top: 650, height: 1080, show: posterOf, ok: openTitle, hold: heart });
    this.move.append(this.photo, this.say, this.row.el, this.head, this.grid.el);
    this.el.append(this.move);
    this.col = new Column([this.row, this.grid]);
    this.lay();
    this.col.focus(true);
    this.load();
  }
  lay() {
    const on = Marks.get('follow', String(this.p.id), 'all');
    this.row.set([{ id: 'follow', main: !on, icon: on ? 'check' : 'plus', text: on ? 'تتابعه' : 'متابعة', ok: () => { Marks.put('follow', String(this.p.id), { name: this.p.n, photo: this.p.p || '', at: Date.now() * 1000 }, !!on, 'all'); this.lay(); } }]);
  }
  async load() {
    const d = await Tmdb.person(this.p.id).catch(() => null);
    if (!d) { this.head.textContent = 'ما كدرنا نجيب معلوماته'; return; }
    if (d.photo) paint(this.photo, d.photo);
    const age = d.born ? Math.floor(((d.died ? new Date(d.died) : new Date()) - new Date(d.born)) / 31557600000) : 0;
    this.say.append(el('div', 'soft', [age ? `عمره ${age} سنة` : '', d.place].filter(Boolean).join('، ')), at(el('div', 'plot', d.about), { webkitLineClamp: 5, fontSize: '27px' }));
    const seen = new Set(), items = d.works.map((w) => Library.match(w.kind, w)).filter((t) => t && !seen.has(t.k) && seen.add(t.k));
    this.head.textContent = items.length ? `موجود عندك (${items.length})` : 'ماكو شي من أعماله باشتراكك';
    this.grid.set(items);
  }
  holds() { return this.col.part === this.grid; }
  key(k, run) {
    if (k === 'back') { if (this.col.part === this.grid && this.grid.toStart()) return; return Pages.pop(this); }
    this.col.key(k, run);
    this.move.style.transform = this.col.part === this.grid ? 'translate3d(0,-540px,0)' : '';
  }
  back() { this.grid.again(); }
}
