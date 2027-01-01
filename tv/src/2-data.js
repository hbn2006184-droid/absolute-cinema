// Talking to the source, the account and TMDB, and keeping marks. No page is touched from here.
const PROBLEMS = {
  badLogin: 'اليوزر أو الباسورد مال الاشتراك غلط', expired: 'الاشتراك منتهي أو موقوف',
  unreachable: 'ما كدرنا نوصل لسيرفر الاشتراك، تأكد من النت', badReply: 'سيرفر الاشتراك رد بشي غير متوقع، جرب بعد شوية',
  offline: 'ما كدرنا نوصل للسيرفر، تأكد من النت', badEmail: 'الإيميل مو صحيح، تأكد منه',
  badCode: 'الكود غلط أو خلص وقته، اطلب كود جديد', tooSoon: 'طلبت كود قبل شوية، انتظر دقيقة وجرب مرة ثانية',
  notSent: 'السيرفر ما كدر يدز الكود لهذا الإيميل', signedOut: 'طلعت من حسابك على هاي الشاشة، ادخل مرة ثانية',
  linkOver: 'الباركود خلص وقته', badAddress: 'الرابط مو صحيح، تأكد منه', tooMany: 'وصلت لأكثر عدد اشتراكات بالحساب، امسح واحد', server: 'صار خطأ بالسيرفر، جرب بعد شوية',
};
/** Never carries an address, since that can hold the login. */
class Problem extends Error {
  constructor(name) { super(PROBLEMS[name] || PROBLEMS.server); this.problem = name; }
}

const ask = (method, address, { headers = {}, body, kind = 'text', wait = 25000 } = {}) => new Promise((done, fail) => {
  const x = new XMLHttpRequest();
  x.open(method, address, true);
  x.responseType = kind;
  x.timeout = wait;
  for (const k in headers) x.setRequestHeader(k, headers[k]);
  x.onload = () => done({ code: x.status, body: x.response });
  x.onerror = x.ontimeout = x.onabort = () => fail(new Problem('offline'));
  x.send(body === undefined ? null : body);
});

const small = {
  get(k, or = null) { try { const v = localStorage.getItem(k); return v == null ? or : JSON.parse(v); } catch (_) { return or; } },
  set(k, v) { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, JSON.stringify(v)); } catch (_) {} },
};

// The television's own database

const Db = {
  open() {
    return this.ready = this.ready || new Promise((done) => {
      try {
        const r = indexedDB.open('cinema', 1);
        r.onupgradeneeded = () => { for (const s of ['lists', 'marks', 'web', 'code']) r.result.createObjectStore(s); };
        r.onsuccess = () => done(r.result);
        r.onerror = () => done(null);
      } catch (_) { done(null); }
    });
  },
  async run(store, mode, work) {
    const db = await this.open();
    if (!db) return undefined;
    return new Promise((done) => {
      try {
        const t = db.transaction(store, mode), r = work(t.objectStore(store));
        t.oncomplete = () => done(r && r.result);
        t.onerror = t.onabort = () => done(undefined);
      } catch (_) { done(undefined); }
    });
  },
  get(store, k) { return this.run(store, 'readonly', (s) => s.get(k)); },
  all(store) { return this.run(store, 'readonly', (s) => s.getAll()); },
  put(store, pairs) { return this.run(store, 'readwrite', (s) => { for (const [k, v] of pairs) v === undefined ? s.delete(k) : s.put(v, k); }); },
  clear(store) { return this.run(store, 'readwrite', (s) => { s.clear(); }); },
  dropFrom(store, start) { return this.run(store, 'readwrite', (s) => { s.delete(IDBKeyRange.bound(start, start + '\uffff')); }); },
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// The source

/** What was typed, as the computer and the phone keep it: the same key means the same subscription everywhere. */
const readLogin = (address, user, pass) => {
  let u;
  const text = address.trim();
  try { u = new URL(text.includes('://') ? text : 'http://' + text); } catch (_) { throw new Problem('badAddress'); }
  if (!text || !u.hostname || !/^https?:$/.test(u.protocol)) throw new Problem('badAddress');
  const path = u.pathname.split('/').filter((s) => s && !s.endsWith('.php')).join('/');
  const server = `${u.protocol}//${u.host}${path ? '/' + path : ''}`, username = user.trim() || u.searchParams.get('username') || '', password = pass || u.searchParams.get('password') || '';
  if (!username || !password) throw new Problem('badLogin');
  return { key: sha256(`${server}|${username}`).slice(0, 32), login: { server, username, password } };
};

const Source = {
  login: null, key: '', info: null,
  address(path, query) {
    const l = this.login, base = l.server.replace(/\/+$/, '');
    return `${base}/${path.map(encodeURIComponent).join('/')}${query ? '?' + new URLSearchParams(query) : ''}`;
  },
  async get(action, extra = {}, kind = 'text') {
    const l = this.login;
    let r;
    try {
      r = await ask('GET', this.address(['player_api.php'], { username: l.username, password: l.password, ...(action ? { action } : {}), ...extra }),
        { kind, wait: 90000 });
    } catch (_) { throw new Problem('unreachable'); }
    if (r.code === 401 || r.code === 403) throw new Problem('badLogin');
    if (r.code !== 200) throw new Problem('badReply');
    return r.body;
  },
  async json(action, extra) {
    try { return JSON.parse(await this.get(action, extra)); } catch (e) { throw e instanceof Problem ? e : new Problem('badReply'); }
  },
  async signIn() {
    const u = ((await this.json()) || {}).user_info;
    if (!u) throw new Problem('badReply');
    if (Work.str(u.auth) !== '1') throw new Problem('badLogin');
    const s = Work.str(u.status).toLowerCase();
    if (s && s !== 'active') throw new Problem('expired');
    return this.info = { until: Work.int(u.exp_date) || 0, most: Work.int(u.max_connections) || 0, now: Work.int(u.active_cons) || 0 };
  },
  live(id, ext) { return this.address(['live', this.login.username, this.login.password, `${id}.${ext}`]); },
  movie(t) { return this.address(['movie', this.login.username, this.login.password, `${t.i}.${t.e || 'mp4'}`]); },
  episode(e) { return this.address(['series', this.login.username, this.login.password, `${e.i}.${e.e || 'mp4'}`]); },
  async guide(id) {
    try {
      const j = await this.json('get_short_epg', { stream_id: id, limit: '4' });
      const read = (v) => { try { return new TextDecoder().decode(Uint8Array.from(atob(Work.str(v)), (c) => c.charCodeAt(0))).trim(); } catch (_) { return Work.str(v); } };
      return (Array.isArray(j.epg_listings) ? j.epg_listings : []).map((r) => ({ n: read(r.title), from: Work.int(r.start_timestamp), to: Work.int(r.stop_timestamp) })).filter((p) => p.from && p.to);
    } catch (_) { return []; }
  },
  async details(kind, t) {
    const j = (await this.json(kind === 'movie' ? 'get_vod_info' : 'get_series_info', kind === 'movie' ? { vod_id: t.i } : { series_id: t.i })) || {};
    const { str, int, num, url } = Work, info = j.info && !Array.isArray(j.info) ? j.info : {};
    const back = Array.isArray(info.backdrop_path) ? info.backdrop_path[0] : info.backdrop_path;
    const names = (v) => str(v).split(/[,،/|]/).map((e) => e.trim()).filter(Boolean);
    const lists = Array.isArray(j.episodes) ? j.episodes : j.episodes && typeof j.episodes === 'object' ? Object.values(j.episodes) : [];
    const episodes = [];
    for (const l of lists) {
      if (!Array.isArray(l)) continue;
      for (const e of l) {
        if (!e || !str(e.id)) continue;
        const about = e.info && !Array.isArray(e.info) ? e.info : {};
        episodes.push({ i: str(e.id), s: int(e.season) == null ? 1 : int(e.season), n: int(e.episode_num) || 0, t: str(e.title), e: str(e.container_extension) || 'mp4',
          p: url(about.movie_image), o: str(about.plot), d: int(about.duration_secs) || 0 });
      }
    }
    episodes.sort((a, b) => a.s - b.s || a.n - b.n);
    const date = [info.releasedate, info.releaseDate, info.release_date].map(str).find((d) => d.length >= 4) || '';
    return { plot: str(info.plot) || str(info.description), genres: names(info.genre), director: str(info.director),
      cast: names(info.cast || info.actors).slice(0, 12).map((n) => ({ n, role: '', p: '' })), backdrop: url(back), minutes: Math.floor((int(info.duration_secs) || 0) / 60),
      year: date ? int(date.slice(0, 4)) : null, rating: num(info.rating), tmdb: int(info.tmdb_id) || int(info.tmdb) || null, episodes, similar: [] };
  },
};

// Marks: what was watched, where it stopped, favourites. The same ones the computer and phone keep.

const Marks = {
  all: new Map(), waiting: new Map(), listeners: [],
  name: (s, k, i) => `${s}\n${k}\n${i}`,
  async load() { for (const m of (await Db.all('marks')) || []) this.all.set(this.name(m.s, m.k, m.i), m); this.index(); },
  get(kind, item, source = Source.key) { const m = this.all.get(this.name(source, kind, item)); return m && !m.d ? m : null; },
  put(kind, item, data, gone = false, source = Source.key) {
    const id = this.name(source, kind, item), old = this.all.get(id);
    if (gone && (!old || old.d)) return;
    const m = { s: source, k: kind, i: item, at: Math.max(Date.now(), old ? old.at + 1 : 0), d: gone, v: gone ? {} : data, u: 1 };
    this.all.set(id, m);
    this.save([[id, m]]);
  },
  drop(kind, item) { this.put(kind, item, null, true); },
  save(pairs) {
    for (const [k, v] of pairs) this.waiting.set(k, v);
    clearTimeout(this.timer);
    this.timer = setTimeout(() => { const p = [...this.waiting]; this.waiting.clear(); Db.put('marks', p); }, 300);
  },
  /** Puts what came from the account in place where it is newer. */
  takeIn(rows) {
    const pairs = [];
    for (const r of rows) {
      const id = this.name(r.source_key, r.kind, r.item), old = this.all.get(id);
      if (old && old.at >= r.at) continue;
      const m = { s: r.source_key, k: r.kind, i: r.item, at: r.at, d: r.deleted === true, v: r.data || {}, u: 0 };
      this.all.set(id, m);
      pairs.push([id, m]);
    }
    if (pairs.length) this.save(pairs);
    return pairs.length;
  },
  unsent(most = 400) {
    const out = [];
    for (const m of this.all.values()) if (m.u && out.push(m) >= most) break;
    return out;
  },
  setting(k) { const m = this.get('setting', k, 'all'); return m ? m.v.v : null; },
  flag(k, start) { const v = this.setting('pref:' + k); return v == null ? start : v === '1'; },

  /** Works out the lists the pages show for the source in use. */
  index() {
    const list = [], fav = [], recent = [], progress = [];
    this.seen = new Map();
    for (const m of this.all.values()) {
      if (m.d || m.s !== Source.key) continue;
      if (m.k === 'list') list.push(m);
      else if (m.k === 'fav') fav.push(m);
      else if (m.k === 'recent') recent.push(m);
      else if (m.k === 'progress') progress.push(m);
      else if (m.k === 'seen') {
        const p = m.i.split('|'), e = p.pop(), s = p.pop(), g = p.join('|');
        if (!this.seen.has(g)) this.seen.set(g, new Map());
        this.seen.get(g).set(`${s}|${e}`, m.v.at || 0);
      }
    }
    const newest = (a, b) => (b.v.at || 0) - (a.v.at || 0), keys = (l) => l.sort(newest).map((m) => m.i);
    this.list = keys(list); this.fav = keys(fav); this.recent = keys(recent).slice(0, 40);
    this.progress = progress.sort(newest);
    this.inList = new Set(this.list); this.inFav = new Set(this.fav);
  },
  changed() { this.index(); for (const f of this.listeners) f(); },

  toggleList(key) { this.inList.has(key) ? this.drop('list', key) : this.put('list', key, { at: Date.now() * 1000 }); this.changed(); return this.inList.has(key); },
  toggleFav(key) { this.inFav.has(key) ? this.drop('fav', key) : this.put('fav', key, { at: Date.now() * 1000 }); this.changed(); return this.inFav.has(key); },
  addRecent(key) { this.put('recent', key, { at: Date.now() * 1000 }); this.index(); },

  episodeSeen(key, e) { const s = this.seen.get(key); return !!s && s.has(`${e.s}|${e.n}`); },
  /** Whether a title was watched to its end, when that is known here. */
  watched(kind, key) {
    const s = this.seen.get(key);
    if (!s || !s.size) return false;
    if (kind === 'movie') return true;
    const done = s.size - (s.has('0|0') ? 1 : 0), total = small.get('count:' + key, 0);
    return (total > 0 && done >= total) || (s.has('0|0') && done === 0);
  },
  rows(key) { return this.progress.filter((m) => m.v.grp === key); },
  resumable: (v) => !v.done && v.pos > 30,
  upNext: (m) => !m.v.done && m.i.startsWith('series|') && m.v.pos === 0 && m.v.dur === 0,
  /** What to go on with, newest first, one for each title. */
  resume() {
    const seen = new Set(), out = [];
    for (const m of this.progress) {
      if (seen.has(m.v.grp)) continue;
      seen.add(m.v.grp);
      if (this.resumable(m.v) || this.upNext(m)) out.push(m);
    }
    return out;
  },
  place(kind, t, e) {
    const id = e ? e.i : t.i, s = e ? e.s : 0, n = e ? e.n : 0;
    return this.progress.find((m) => m.v.grp === t.k && m.i.startsWith(kind + '|') &&
      (m.i === `${kind}|${id}` || (m.v.season === s && m.v.episode === n))) || null;
  },
  dropMoved(key, s, n) { for (const m of this.rows(key)) if (m.v.season === s && m.v.episode === n && m.i.includes('|moved:')) this.drop('progress', m.i); },
  savePlace(kind, t, e, pos, dur, all) {
    if (this.flag('pauseHistory', false) || !(dur > 0)) return;
    const s = e ? e.s : 0, n = e ? e.n : 0, done = pos >= dur * 0.9;
    this.dropMoved(t.k, s, n);
    Library.keep(t);
    this.put('progress', `${kind}|${e ? e.i : t.i}`, { grp: t.k, title: t.i, season: s, episode: n, pos: Math.round(pos), dur: Math.round(dur), done: done ? 1 : 0, at: Date.now() * 1000 });
    if (done) this.put('seen', `${t.k}|${s}|${n}`, { at: Date.now() * 1000 });
    this.index();
    if (done && all) this.queueNext(t, all);
  },
  /** Puts the episode after the last finished one in the first row. */
  queueNext(t, all) {
    const rows = this.rows(t.k);
    for (const m of rows) if (this.upNext(m)) this.drop('progress', m.i);
    this.index();
    const seen = this.seen.get(t.k);
    if (!seen || !seen.size || rows.some((m) => this.resumable(m.v) && !seen.has(`${m.v.season}|${m.v.episode}`))) return;
    let last = -1;
    all.forEach((e, i) => { if (this.episodeSeen(t.k, e)) last = i; });
    const next = all.slice(last + 1).find((e) => !this.episodeSeen(t.k, e));
    if (last < 0 || !next) return;
    this.put('progress', `series|${next.i}`, { grp: t.k, title: t.i, season: next.s, episode: next.n, pos: 0, dur: 0, done: 0, at: Date.now() * 1000 });
    this.index();
  },
  setSeen(t, which, on, all) {
    for (const [s, n] of on ? which : [...which, [0, 0]]) on ? this.put('seen', `${t.k}|${s}|${n}`, { at: Date.now() * 1000 }) : this.drop('seen', `${t.k}|${s}|${n}`);
    this.index();
    if (all) this.queueNext(t, all);
    this.changed();
  },
  forgetPlace(key) { for (const m of this.rows(key)) this.drop('progress', m.i); this.changed(); },
};

// The account

const Cloud = {
  base: 'https://xieiyjhwaojchxbamhgd.supabase.co',
  /** Made to be public: it only says which project is asked. */
  key: 'sb_publishable_XHjnecjm0lb7IYofs_CSog_Lip01lAU',
  session: small.get('session'), busy: false, tried: 0,

  async post(path, body, signed) {
    const headers = { apikey: this.key, 'Content-Type': 'application/json' };
    if (signed) headers.Authorization = 'Bearer ' + this.session.access;
    const r = await ask('POST', this.base + path, { headers, body: JSON.stringify(body) });
    let j = null;
    try { j = r.body ? JSON.parse(r.body) : null; } catch (_) {}
    if (r.code >= 200 && r.code < 300) return j;
    const code = j ? String(j.error_code || j.code || '') : '', said = j ? String(j.message || j.msg || '') : '';
    const at = (p) => path.startsWith(p);
    throw Object.assign(new Problem(
      at('/auth/v1/token') && r.code >= 400 && r.code < 404 ? 'signedOut' : r.code === 410 ? 'linkOver' : code === 'otp_expired' ? 'badCode'
        : code === 'validation_failed' || code === 'email_address_invalid' ? 'badEmail' : code === 'email_address_not_authorized' ? 'notSent'
        : r.code === 429 ? 'tooSoon' : said === 'session_over' || said === 'not_signed_in' || r.code === 401 || /^(refresh_token|session|user)_(not_found|expired|already_used)$/.test(code) ? 'signedOut'
        : at('/auth/v1/otp') && r.code >= 500 ? 'notSent' : 'server'), { said });
  },
  keep(j) {
    this.session = { access: j.access_token, refresh: j.refresh_token, until: Date.now() + (j.expires_in || 3600) * 1000, user: j.user.id, email: j.user.email || '' };
    small.set('session', this.session);
  },
  renew() {
    return this.renewing = this.renewing || (async () => {
      try { this.keep(await this.post('/auth/v1/token?grant_type=refresh_token', { refresh_token: this.session.refresh })); } finally { this.renewing = null; }
    })();
  },
  /** Asks in the viewer's name, with a fresh pass. */
  async call(name, args = {}, path = '/rest/v1/rpc/') {
    if (!this.session) throw new Problem('signedOut');
    try {
      if (Date.now() > this.session.until - 120000) await this.renew();
      try { return await this.post(path + name, args, true); } catch (e) {
        if (e.problem !== 'signedOut') throw e;
        await this.renew();
        return await this.post(path + name, args, true);
      }
    } catch (e) {
      if (e.problem === 'signedOut' && this.session) { this.forget(); if (this.onSignedOut) this.onSignedOut(); }
      throw e;
    }
  },
  forget() { this.session = null; small.set('session', null); },

  sendCode(email) { return this.post('/auth/v1/otp', { email, create_user: true }); },
  async enter(email, token) { return this.arrive(await this.post('/auth/v1/verify', { type: 'email', email, token })); },

  /** A code for a signed-in phone to scan. What the picture holds is not enough to come in. */
  async linkStart() {
    const secret = [...crypto.getRandomValues(new Uint8Array(32))].map((b) => b.toString(16).padStart(2, '0')).join('');
    const r = await this.post('/functions/v1/device-link', { action: 'start', secret_hash: sha256(secret), device_name: 'شاشة سامسونج', platform: 'tizen' });
    return { id: r.id, secret, number: r.match_code, text: 'absolute-cinema:enter/' + r.id };
  },
  async linkClaim(c) {
    const r = await this.post('/functions/v1/device-link', { action: 'claim', id: c.id, secret: c.secret });
    if (r.status === 'approved') await this.arrive(await this.post('/auth/v1/verify', { type: 'email', token_hash: r.token_hash }));
    return r.status;
  },
  async arrive(j) {
    // Another viewer's marks never mix with this one's.
    if (small.get('user') && small.get('user') !== j.user.id) await this.clear();
    this.keep(j);
    small.set('user', j.user.id);
    this.call('device_seen', { device_name: 'شاشة سامسونج', device_platform: 'tizen' }).catch(() => {});
  },
  async clear() {
    Marks.all.clear(); Marks.waiting.clear();
    await Db.clear('marks'); await Db.clear('lists');
    small.set('cursor', null); small.set('source', null);
  },

  async sync() {
    if (this.busy || !this.session) return;
    this.busy = true;
    this.tried = Date.now();
    try {
      let got = 0;
      for (let more = true; more;) {
        const since = small.get('cursor', 0), rows = await this.call('sync_pull', { since, most: 1000 });
        got += Marks.takeIn(rows);
        if (rows.length) small.set('cursor', rows[rows.length - 1].rev);
        more = rows.length === 1000;
      }
      if (got) Marks.changed();
      for (let i = 0; i < 100; i++) {
        const items = Marks.unsent();
        if (!items.length) break;
        const fits = items.filter((m) => m.i.length <= 600);
        if (fits.length) await this.call('sync_push', { items: fits.map((m) => ({ source_key: m.s, kind: m.k, item: m.i, at: m.at, deleted: m.d, data: m.v })) });
        const pairs = [];
        for (const m of items) {
          const id = Marks.name(m.s, m.k, m.i);
          // A change made on the way stays waiting.
          if (Marks.all.get(id) === m) { m.u = 0; pairs.push([id, m]); }
        }
        Marks.save(pairs);
      }
    } catch (_) { /* Tried again soon; nothing is lost. */ } finally { this.busy = false; }
  },
  /** What is watched here goes up within seconds; what other devices did is asked for now and then. */
  watch() {
    clearInterval(this.timer);
    this.timer = setInterval(() => {
      const since = Date.now() - this.tried;
      if (since > 90000 || (since > 20000 && Marks.unsent(1).length)) this.sync();
    }, 5000);
  },
  async saveSubscription(s) {
    try { await this.call('subscription_save', { source_key: s.key, login: s.login }); } catch (e) { throw e.said === 'too_many' ? new Problem('tooMany') : e; }
  },
  removeSubscription(key) { return this.call('subscription_remove', { source_key: key }); },
  async subscriptions() { return (await this.call('subscription_list')).map((r) => ({ key: r.source_key, login: r.login })); },
  async signOut() {
    await this.sync();
    try { await this.call('logout?scope=local', {}, '/auth/v1/'); } catch (_) {}
    this.forget();
  },
};

// TMDB: names, plots and pictures

const LANGUAGES = { ar: 'العربية', en: 'الإنكليزية', tr: 'التركية', ko: 'الكورية', ja: 'اليابانية', hi: 'الهندية', fr: 'الفرنسية', es: 'الإسبانية', de: 'الألمانية', it: 'الإيطالية', fa: 'الفارسية', zh: 'الصينية', ru: 'الروسية', ku: 'الكردية', pt: 'البرتغالية' };
const STATUSES = { 'Returning Series': 'مستمر', Ended: 'منتهي', Canceled: 'ملغي', 'In Production': 'قيد الإنتاج' };

const Tmdb = {
  key: typeof AC_TMDB === 'string' ? AC_TMDB : '',
  img: (p, size) => (p ? `https://image.tmdb.org/t/p/${size}${p}` : ''),
  async get(path, query) {
    const short = /^[0-9a-f]{32}$/i.test(this.key), q = new URLSearchParams(short ? { ...query, api_key: this.key } : query);
    try {
      const r = await ask('GET', `https://api.themoviedb.org/3${path}?${q}`, { headers: short ? {} : { Authorization: 'Bearer ' + this.key } });
      return r.code === 200 ? JSON.parse(r.body) : null;
    } catch (_) { return null; }
  },
  yearOf(r) { const d = String(r.release_date || r.first_air_date || ''); return d.length >= 4 ? Work.int(d.slice(0, 4)) : null; },
  async find(kind, t, year) {
    const want = Work.normalize(t.n);
    for (const language of ['en', 'ar']) {
      const j = await this.get(`/search/${kind === 'movie' ? 'movie' : 'tv'}`, { query: t.n, language });
      const same = ((j && j.results) || []).filter((r) => [r.title, r.name, r.original_title, r.original_name].some((n) => typeof n === 'string' && Work.normalize(n) === want));
      if (year == null) { if (same.length === 1) return same[0].id; continue; }
      const hit = same.find((r) => { const y = this.yearOf(r); return y != null && Math.abs(y - year) <= 1; });
      if (hit) return hit.id;
    }
    return null;
  },
  async details(kind, id) {
    const j = await this.get(`/${kind === 'movie' ? 'movie' : 'tv'}/${id}`, { language: 'ar', append_to_response: `credits,translations,recommendations,external_ids,images,${kind === 'movie' ? 'release_dates' : 'content_ratings'}`, include_image_language: 'ar,en,null' });
    if (!j) return null;
    let plot = j.overview || '';
    if (!plot) {
      const en = ((j.translations || {}).translations || []).find((t) => t.iso_639_1 === 'en');
      plot = en && en.data ? en.data.overview || '' : '';
    }
    const logos = ((j.images || {}).logos || []).filter((l) => /\.png$/.test(l.file_path)), logo = logos.find((l) => l.iso_639_1 === 'ar') || logos[0];
    const ages = kind === 'movie' ? ((j.release_dates || {}).results || []).filter((r) => r.iso_3166_1 === 'US').flatMap((r) => r.release_dates.map((x) => x.certification)) : ((j.content_ratings || {}).results || []).filter((r) => r.iso_3166_1 === 'US').map((r) => r.rating);
    const made = kind === 'movie' ? ((j.credits || {}).crew || []).filter((c) => c.job === 'Director') : j.created_by || [];
    return { plot, genres: (j.genres || []).map((g) => g.name), director: made.slice(0, 2).map((c) => c.name).join('، '),
      crew: made.slice(0, 2).map((c) => ({ id: c.id, n: c.name, role: kind === 'movie' ? 'المخرج' : 'صانع المسلسل', p: this.img(c.profile_path, 'w185') })),
      cast: ((j.credits || {}).cast || []).slice(0, 16).map((c) => ({ id: c.id, n: c.name, role: c.character || '', p: this.img(c.profile_path, 'w185') })),
      logo: this.img(logo && logo.file_path, 'w500'), age: ages.find(Boolean) || '', imdb: Work.int(String((j.external_ids || {}).imdb_id || '').replace('tt', '')) || 0,
      language: LANGUAGES[j.original_language] || '', released: String(j.release_date || j.first_air_date || '').split('-').map(Number).reverse().join('/'), status: STATUSES[j.status] || '', original: j.original_title || j.original_name || '', backdrop: this.img(j.backdrop_path, 'w1280'), minutes: j.runtime || 0,
      year: this.yearOf(j), rating: j.vote_average || 0, tmdb: j.id, similar: ((j.recommendations || {}).results || []).map((r) => ({ id: r.id, names: [r.title || r.name, r.original_title || r.original_name], year: this.yearOf(r) })) };
  },
  /** What many are watching this week, of what the source has. */
  async trending(kind) {
    const id = 'trend:' + kind, old = await Db.get('web', id);
    let all = old && Date.now() - old.at < 12 * 36e5 ? old.v : null;
    if (!all && this.key) {
      const j = await this.get(`/trending/${kind === 'movie' ? 'movie' : 'tv'}/week`, { language: 'en' });
      const k = await this.get(`/trending/${kind === 'movie' ? 'movie' : 'tv'}/week`, { language: 'en', page: '2' });
      all = [j, k].flatMap((x) => (x && x.results) || []).map((r) => ({ id: r.id, names: [r.title || r.name, r.original_title || r.original_name], year: this.yearOf(r) }));
      if (all.length) Db.put('web', [[id, { at: Date.now(), v: all }]]);
    }
    return (all || (old && old.v) || []).map((r) => Library.match(kind, r)).filter(Boolean);
  },
  async person(id) {
    const j = await this.get('/person/' + id, { language: 'ar', append_to_response: 'combined_credits,translations' });
    if (!j) return null;
    let about = j.biography || '';
    if (!about) { const en = ((j.translations || {}).translations || []).find((t) => t.iso_639_1 === 'en'); about = en && en.data ? en.data.biography || '' : ''; }
    const works = new Map(), c = j.combined_credits || {};
    for (const r of [...(c.cast || []).filter((r) => !(r.genre_ids || []).some((g) => g === 10767 || g === 10763)), ...(c.crew || []).filter((r) => r.job === 'Director' || r.job === 'Creator')]) {
      const kind = r.media_type === 'tv' ? 'series' : 'movie';
      if (!works.has(kind + r.id)) works.set(kind + r.id, { kind, id: r.id, names: [r.title || r.name, r.original_title || r.original_name], year: this.yearOf(r), votes: r.vote_count || 0 });
    }
    return { id: j.id, name: j.name, photo: this.img(j.profile_path, 'h632'), about, born: j.birthday, died: j.deathday, place: j.place_of_birth || '', works: [...works.values()].sort((a, b) => b.votes - a.votes) };
  },
};

/** Everything known about a title. The source gives the episodes, TMDB the rest where it knows better. */
const Info = {
  kept: new Map(),
  of(kind, t, whole = true) {
    const id = `${kind}/${t.i}/${whole}`;
    if (!this.kept.has(id)) {
      const p = this.fetch(kind, t, whole).catch((e) => { this.kept.delete(id); throw e; });
      this.kept.set(id, p);
      if (this.kept.size > 60) this.kept.delete(this.kept.keys().next().value);
    }
    return this.kept.get(id);
  },
  async fetch(kind, t, whole) {
    let base = { plot: '', genres: [], director: '', cast: [], backdrop: '', minutes: 0, year: t.y, rating: t.r, tmdb: null, episodes: [], similar: [] };
    const match = Marks.get('match', t.k), id = 'info2:' + t.k;
    let more = null, known = (match && match.v.tmdb) || t.t || null;
    const old = await Db.get('web', id);
    if (old && Date.now() - old.at < 14 * 864e5 && (!known || old.v.tmdb === known)) more = old.v;
    if (whole || (!more && !known && !Tmdb.key)) {
      try { base = { ...base, ...(await Source.details(kind, t)) }; } catch (e) { if (kind === 'series') throw e; }
      if (base.episodes.length) small.set('count:' + t.k, base.episodes.length);
    }
    if (!more && Tmdb.key) {
      known = known || base.tmdb || (await Tmdb.find(kind, t, t.y == null ? base.year : t.y));
      more = known ? await Tmdb.details(kind, known) : null;
      if (more) Db.put('web', [[id, { at: Date.now(), v: more }]]);
    }
    if (!more) return base;
    const out = { ...base };
    for (const k of ['plot', 'genres', 'director', 'cast', 'backdrop', 'minutes', 'year', 'rating', 'similar', 'tmdb', 'crew', 'logo', 'age', 'imdb', 'language', 'released', 'status', 'original']) {
      const v = more[k];
      if (Array.isArray(v) ? v.length : v) out[k] = v;
    }
    return out;
  },
};

// IMDb's own numbers, from the file it gives for personal use. Fetched once a week, read away from the page, kept small.

const Imdb = {
  all: null,
  async load() { const k = await Db.get('web', 'imdb'); if (k) { this.all = k.v; this.at = k.at; } },
  of(n) {
    const a = this.all;
    if (!a || !n) return 0;
    let lo = 0, hi = a.length - 1;
    while (lo <= hi) { const m = (lo + hi) >> 1, id = Math.floor(a[m] / 256); if (id === n) return (a[m] % 256) / 10; id < n ? (lo = m + 1) : (hi = m - 1); }
    return 0;
  },
  async refresh() {
    if (this.busy || (this.at && Date.now() - this.at < 7 * 864e5) || typeof DecompressionStream === 'undefined') return;
    this.busy = true;
    try {
      const r = await ask('GET', 'https://datasets.imdbws.com/title.ratings.tsv.gz', { kind: 'arraybuffer', wait: 180000 });
      if (r.code !== 200) return;
      const work = async (e) => {
        const reader = new Blob([e.data]).stream().pipeThrough(new DecompressionStream('gzip')).getReader(), text = new TextDecoder(), out = [];
        for (let rest = '', first = true; ;) {
          const { done, value } = await reader.read(), lines = (rest + (value ? text.decode(value, { stream: true }) : '')).split('\n');
          rest = done ? '' : lines.pop();
          for (const l of lines) { if (first) { first = false; continue; } const [id, rate, votes] = l.split('\t'); if (+votes >= 100) out.push(+id.slice(2) * 256 + Math.round(+rate * 10)); }
          if (done) break;
        }
        const all = Float64Array.from(out).sort();
        postMessage(all, [all.buffer]);
      };
      const w = new Worker(URL.createObjectURL(new Blob([`onmessage=${work}`], { type: 'text/javascript' })));
      const all = await new Promise((done) => { w.onmessage = (e) => done(e.data); w.onerror = () => done(null); w.postMessage(r.body, [r.body]); });
      w.terminate();
      if (all && all.length > 1000) { this.all = all; this.at = Date.now(); Db.put('web', [['imdb', { at: this.at, v: all }]]); }
    } catch (_) {} finally { this.busy = false; }
  },
};

// The lists of films, series and channels

const Library = {
  kinds: { live: null, movie: null, series: null }, loading: false, problem: '', listeners: [],
  empty() { return { list: [], cats: [], byCat: new Map(), byKey: new Map(), byTmdb: new Map(), newest: [], top: [], at: 0 }; },
  reset() { for (const k in this.kinds) this.kinds[k] = this.empty(); },
  tell() { for (const f of this.listeners) f(); },
  get any() { return Object.values(this.kinds).some((k) => k && k.list.length); },

  async build(kind, cats, list, at) {
    const s = { ...this.empty(), list, at }, hide = this.ids('cats_hidden', kind), order = this.ids('cats_order', kind);
    const hidden = new Set(hide), place = new Map(order.map((id, i) => [id, i]));
    const rank = (c, i) => (place.has(c.id) ? place.get(c.id) : 1e6 + i);
    s.cats = cats.map((c, i) => [c, rank(c, i)]).sort((a, b) => a[1] - b[1]).map(([c]) => c).filter((c) => !hidden.has(c.id));
    const add = (cat, x) => { const l = s.byCat.get(cat); l ? l.push(x) : s.byCat.set(cat, [x]); };
    // In slices, so a big list never holds a key press up.
    for (let i = 0; i < list.length; i++) {
      if (i % 4000 === 3999) await sleep(0);
      const x = list[i];
      if (kind === 'live') {
        s.byKey.set(x.k, x);
        const seen = [];
        for (const v of x.v) if (!seen.includes(v.c) && !hidden.has(v.c)) { seen.push(v.c); add(v.c, x); }
        continue;
      }
      if (hidden.has(x.c)) continue;
      const same = s.byKey.get(x.k);
      if (same) same.push(x); else s.byKey.set(x.k, [x]);
      if (!same || !same.some((o) => o !== x && o.c === x.c)) add(x.c, x);
      if (x.t && !s.byTmdb.has(x.t)) s.byTmdb.set(x.t, x);
    }
    if (kind !== 'live') {
      const firsts = [...s.byKey.values()].map((v) => v[0]);
      s.newest = [...firsts].sort((a, b) => b.a - a.a).slice(0, 60);
      s.top = firsts.filter((t) => t.r >= 5 && t.r < 9.9 && t.p).sort((a, b) => b.r - a.r).slice(0, 60);
      s.cats = s.cats.filter((c) => s.byCat.has(c.id));
    } else s.cats = s.cats.filter((c) => s.byCat.has(c.id));
    this.kinds[kind] = s;
  },
  ids(what, kind) { try { return JSON.parse(Marks.setting(`${what}:${Source.key}:${kind}`) || '[]').map(String); } catch (_) { return []; } },

  async fromDisk() {
    await Promise.all(Object.keys(this.kinds).map(async (kind) => {
      const head = await Db.get('lists', `${Source.key}/${kind}`);
      if (!head) return;
      const list = [];
      for (let i = 0; i < head.parts; i++) for (const x of (await Db.get('lists', `${Source.key}/${kind}/${i}`)) || []) list.push(x);
      await this.build(kind, head.cats, list, head.at);
    }));
    this.tell();
  },
  /** Fetches the lists again. One part failing leaves the others alone. */
  async refresh() {
    if (this.loading) return;
    this.loading = true; this.problem = ''; this.tell();
    const src = Source.key, part = 3000;
    const calls = { live: ['get_live_categories', 'get_live_streams'], movie: ['get_vod_categories', 'get_vod_streams'], series: ['get_series_categories', 'get_series'] };
    for (const kind in calls) {
      if (Source.key !== src) break;
      try {
        const cats = await Source.get(calls[kind][0]), body = await Source.get(calls[kind][1], {}, 'arraybuffer');
        const r = await readAway({ kind, cats, list: body, clean: Marks.flag('cleanNames', true), merge: Marks.flag('mergeChannels', true) });
        if (Source.key !== src) break;
        if (r.list.length || !this.kinds[kind].list.length) {
          await this.build(kind, r.cats, r.list, Date.now());
          this.tell();
          await Db.dropFrom('lists', `${src}/${kind}`);
          const parts = Math.ceil(r.list.length / part);
          for (let i = 0; i < parts; i++) { await Db.put('lists', [[`${src}/${kind}/${i}`, r.list.slice(i * part, (i + 1) * part)]]); await sleep(0); }
          await Db.put('lists', [[`${src}/${kind}`, { cats: r.cats, parts, at: Date.now() }]]);
        }
      } catch (e) { this.problem = this.problem || (e instanceof Problem ? e.message : PROBLEMS.badReply); }
    }
    this.loading = false;
    this.tell();
  },

  /** The source's copy of a TMDB title, or null. */
  match(kind, r) {
    const s = this.kinds[kind], hit = s.byTmdb.get(r.id);
    if (hit) return hit;
    for (const n of new Set(r.names)) {
      if (!n) continue;
      for (const y of r.year == null ? [null] : [r.year, r.year - 1, r.year + 1]) { const v = s.byKey.get(Work.titleKey(kind, n, y)); if (v) return v[0]; }
    }
    return null;
  },
  /** Titles of a category that pass the filters. */
  filtered(kind, cat, f) {
    let l = this.sorted(kind, cat, f.sort);
    if (f.year) l = l.filter((t) => t.y >= f.year[0] && t.y <= f.year[1]);
    if (f.rate) l = l.filter((t) => t.r >= f.rate && t.r <= 10);
    if (f.fresh) l = l.filter((t) => !Marks.watched(kind, t.k));
    return l;
  },
  kindOf: (key) => (key.startsWith('series/') ? 'series' : 'movie'),
  byKey(key) { const v = this.kinds[this.kindOf(key)].byKey.get(key); return v ? this.best(v[0]) : null; },
  /** Remembers the copy the viewer chose, such as the subtitled one, so the title comes back as that copy on every device. */
  keep(t) {
    const old = Marks.get('quality', t.k);
    if (this.versions(t).length > 1 && !(old && String(old.v.channel) === t.i)) Marks.put('quality', t.k, { channel: t.i });
  },
  versions(t) { return this.kinds[this.kindOf(t.k)].byKey.get(t.k) || [t]; },
  /** The copy the viewer chose, or the one the settings prefer: language first, then quality. */
  best(t) {
    const list = this.versions(t);
    if (list.length < 2) return t;
    const old = Marks.get('quality', t.k), kept = old && list.find((v) => v.i === String(old.v.channel));
    if (kept) return kept;
    const kind = this.kindOf(t.k), want = Marks.setting('pref:version') === 'dub' ? /مدبلج|\bdub/i : /مترجم|\bsub/i;
    const most = { hd: 2, uhd: 4 }[Marks.setting('pref:quality')] || 3;
    const names = new Map(this.kinds[kind].cats.map((c) => [c.id, c.name]));
    const score = (v) => { const q = Work.qualityOf(v.w || v.n); return (want.test(`${v.w || v.n} ${names.get(v.c) || ''}`) ? 100 : 0) + (q > most ? 20 - q : 40 + q); };
    return list.reduce((a, b) => (score(b) > score(a) ? b : a));
  },
  sorted(kind, cat, how) {
    const s = this.kinds[kind], id = `${cat}/${how}`;
    s.sorts = s.sorts || new Map();
    if (!s.sorts.has(id)) {
      const by = { new: (a, b) => b.a - a.a, rate: (a, b) => (b.r > 9.9 ? 0 : b.r) - (a.r > 9.9 ? 0 : a.r), name: (a, b) => (a.n < b.n ? -1 : a.n > b.n ? 1 : 0) }[how];
      s.sorts.set(id, [...(cat === 'all' ? [...s.byKey.values()].map((v) => v[0]) : s.byCat.get(cat) || [])].sort(by));
    }
    return s.sorts.get(id);
  },
  similar(kind, t, d) {
    const out = new Map();
    for (const r of d.similar || []) { const x = this.match(kind, r); if (x && x.k !== t.k) out.set(x.k, x); }
    if (out.size < 6) for (const x of this.sorted(kind, t.c, 'rate').slice(0, 24)) if (x.k !== t.k && x.p) out.set(x.k, x);
    return [...out.values()].slice(0, 20);
  },
  search(text) {
    const want = Work.loose(text).trim(), found = [];
    if (!want) return found;
    for (const kind of ['movie', 'series', 'live']) {
      const s = this.kinds[kind];
      for (const v of s.byKey.values()) {
        const x = kind === 'live' ? v : v[0], n = x.z || (x.z = Work.loose(x.n)), at = n.indexOf(want);
        if (at < 0) continue;
        found.push({ kind, x, score: (at === 0 ? 0 : n[at - 1] === ' ' ? 1 : 2) + (n.length === want.length ? -1 : 0) + (kind === 'live' ? 0.5 : 0) - Math.min(x.r || 0, 10) / 100 });
      }
    }
    return found.sort((a, b) => a.score - b.score).slice(0, 90);
  },
};
