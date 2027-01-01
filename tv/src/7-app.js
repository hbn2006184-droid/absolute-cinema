// Signing in, the first loading, and the page that holds the others.

/** Signing in by a phone's camera, or by a code sent to the email. */
class LoginPage {
  constructor() {
    this.el = el('div', 'page');
    const say = at(el('div'), { position: 'absolute', right: '150px', top: '250px', width: '820px' });
    say.innerHTML = LOGO;
    at(say.firstChild, { width: '140px', height: '125px', display: 'block' });
    say.append(at(el('div', '', 'ادخل بحسابك'), { fontSize: '72px', fontWeight: '800', margin: '30px 0 16px' }));
    for (const s of ['بالأندرويد: الإعدادات، الحساب، امسح باركود', 'وصوّر المربع. اشتراكك والمفضلة يوصلون وحدهم']) say.append(at(el('div', 'soft', s), { fontSize: '34px', lineHeight: '1.9' }));
    this.code = at(el('div'), { position: 'absolute', left: '170px', top: '210px', width: '560px', height: '560px', background: '#fff', borderRadius: '40px' });
    this.under = at(el('div', 'soft'), { position: 'absolute', left: '170px', top: '800px', width: '560px', textAlign: 'center', fontSize: '32px' });
    this.row = new Buttons({ right: '150px', top: '760px' });
    this.row.set([{ id: 'mail', text: 'ادخل بالإيميل', ok: () => Pages.push(new MailPage()) }]);
    this.row.focus(true);
    this.el.append(say, this.code, this.under, this.row.el);
    this.make();
  }
  async make() {
    const run = this.run = (this.run || 0) + 1;
    for (;;) {
      let c;
      try { c = await Cloud.linkStart(); } catch (e) { this.under.textContent = e.message; await sleep(8000); if (run !== this.run) return; continue; }
      if (run !== this.run) return;
      this.draw(c.text);
      this.under.textContent = `الرقم بالتلفون لازم يطلع ${c.number}`;
      for (;;) {
        await sleep(2500);
        if (run !== this.run) return;
        let s = 'pending';
        try { s = await Cloud.linkClaim(c); } catch (_) {}
        if (run !== this.run) return;
        if (s === 'approved') return App.signedIn();
        if (s === 'denied') { this.under.textContent = 'ما انقبل الدخول من التلفون'; await sleep(3000); }
        if (s !== 'pending') break;
      }
    }
  }
  draw(text) {
    const g = qrSquares(text), n = g.length, s = 12, off = Math.floor((560 - n * s) / 2), c = el('canvas');
    c.width = c.height = 560;
    const x = c.getContext('2d');
    x.fillStyle = '#0D0C0F';
    g.forEach((r, j) => r.forEach((v, i) => { if (v) x.fillRect(off + i * s, off + j * s, s, s); }));
    this.code.textContent = '';
    this.code.append(c);
  }
  closed() { this.run++; }
  key(k, run) { if (k === 'back') return App.ask(); this.row.key(k, run); }
}

class MailPage {
  constructor() {
    this.el = el('div', 'page');
    this.text = ''; this.email = '';
    this.head = at(el('div', 'title'), { top: '110px', right: '360px' });
    this.field = at(el('div', 'field'), { left: '360px', top: '214px', width: '1200px', direction: 'ltr' });
    this.note = at(el('div', 'soft'), { position: 'absolute', right: '360px', top: '330px', fontSize: '30px' });
    this.keys = new Keyboard({ x: 360, top: 400, width: 1200, kind: 'mail', typed: (c) => this.type(this.text + c),
      last: (kind) => (kind === 'num' ? [['تم', () => this.done()], ['مسح', () => this.wipe()]] : [['دز الكود', () => this.done()], ['مسح', () => this.wipe()], ['hotmail.com@', () => this.end('@hotmail.com')], ['gmail.com@', () => this.end('@gmail.com')]]) });
    this.keys.focus(true);
    this.boxes = at(el('div', 'six'), { left: '360px', top: '204px', width: '1200px' });
    for (let i = 0; i < 6; i++) this.boxes.append(el('div'));
    this.el.append(this.head, this.field, this.boxes, this.note, this.keys.el);
    this.step('mail');
  }
  step(s) {
    this.now = s;
    this.born = performance.now(); this.wrong = false;
    this.field.style.display = s === 'mail' ? '' : 'none';
    this.boxes.style.display = s === 'mail' ? 'none' : '';
    this.head.textContent = s === 'mail' ? 'اكتب إيميلك' : 'اكتب الكود';
    this.note.textContent = s === 'mail' ? 'نفس إيميل حسابك بالحاسبة والتلفون' : `دزينا كود من 6 أرقام على ${this.email}، اكتبه ودوس تم`;
    this.keys.lay(s === 'mail' ? 'mail' : 'num');
    this.type('');
  }
  type(t) {
    if (this.now === 'num') return this.digits(t);
    this.text = t;
    this.field.textContent = '';
    this.field.append(el('span', '', this.text), el('i'));
  }
  /** Every digit in a box of its own, so one too many is seen. Nothing is sent before the viewer says so. */
  digits(t) {
    const now = performance.now();
    if (t.length > this.text.length) {
      // A press left over from the page before, or from the wait, is no digit.
      if (this.busy || now - this.born < 700) return;
      if (this.wrong) t = t.slice(-1);
      else if (this.text.length === 6) return;
    }
    this.wrong = false;
    this.text = t;
    [...this.boxes.children].forEach((b, i) => { b.textContent = t[i] || ''; b.className = i === t.length ? 'now' : t[i] ? 'full' : ''; });
    if (t.length === 6) this.keys.light('تم');
  }
  wipe() { if (!this.busy) this.type(this.text.slice(0, -1)); }
  end(s) { this.type(this.text.split('@')[0] + s); }
  async done() {
    if (this.busy) return;
    const mail = this.now === 'mail';
    if (mail ? !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(this.text) : this.text.length !== 6) { this.note.textContent = mail ? 'الإيميل ناقص' : 'الكود 6 أرقام'; return; }
    this.busy = true;
    this.note.textContent = 'لحظة...';
    try {
      if (mail) { this.email = this.text; await Cloud.sendCode(this.email); this.step('num'); } else { await Cloud.enter(this.email, this.text); App.signedIn(); }
    } catch (e) {
      this.note.textContent = e.message;
      // The digits stay, to be compared with the letter. The next one begins anew, or the last ones are wiped.
      if (!mail) { this.wrong = e.problem === 'badCode'; this.born = performance.now(); for (const b of this.boxes.children) b.className = 'bad'; }
    }
    this.busy = false;
  }
  key(k, run) { if (k === 'back') { this.now === 'num' ? this.step('mail') : Pages.pop(this); return; } this.keys.key(k, run); }
}

/** Waiting for the subscription, or for the lists the first time. */
class WaitPage {
  constructor(title, text) {
    this.el = el('div', 'page');
    this.t = at(el('div', '', title), { fontSize: '54px', fontWeight: '700', color: '#EFEAE3', marginBottom: '20px' });
    this.s = el('div', '', text);
    this.el.append(el('div', 'mid2', at(el('div', '', [at(el('div', 'spin'), { margin: '0 auto 50px' }), this.t, this.s]), { fontSize: '34px', lineHeight: '1.8' })));
  }
  key(k) { if (k === 'back') App.ask(); else if (k === 'ok' && this.add) Pages.push(new SourcePage()); }
}

const TABS = [['home', 'الرئيسية'], ['movie', 'أفلام'], ['series', 'مسلسلات'], ['live', 'مباشر'], ['fav', 'المفضلة'], ['search', 'search'], ['account', 'user']];

/** The page with the names at the top. */
class Shell {
  constructor() {
    this.el = el('div', 'page');
    this.nav = el('nav');
    const brand = el('div', 'brand'), mid = el('div', 'tabs'), side = el('div', 'side');
    brand.innerHTML = '<span>Absolute Cinema</span>' + LOGO;
    this.names = TABS.map(([, t], i) => { const e = el('div', 't', i < 5 ? t : icon(t)); (i < 5 ? mid : side).append(e); return e; });
    this.nav.append(brand, mid, side);
    this.el.append(this.nav);
    this.made = {}; this.tab = 0; this.light = 0; this.up = false;
    this.go(0, true);
    if (!this.page.can()) { this.up = true; this.draw(); }
  }
  get page() { return this.made[TABS[this.tab][0]]; }
  /** Shows a page. [stay] leaves the light on the names, for passing over them. */
  go(i, first, stay) {
    const id = TABS[i][0];
    if (!first) { if (this.page.leave) this.page.leave(); this.page.focus(false); this.page.el.classList.add('gone'); }
    this.tab = this.light = i;
    if (!this.made[id]) {
      this.made[id] = { home: () => new Home(), movie: () => new Browse('movie'), series: () => new Browse('series'), live: () => new LivePage(), fav: () => new Favourites(), search: () => new SearchPage(), account: () => new AccountTab() }[id]();
      this.el.insertBefore(this.page.el, this.nav);
    }
    this.page.el.classList.remove('gone');
    // The small picture is seen through the page.
    this.el.classList.toggle('clear', id === 'live');
    if (this.page.enter) this.page.enter();
    this.page.update();
    this.up = !!stay;
    if (!stay) this.page.focus(true);
    this.draw();
  }
  draw() { this.names.forEach((e, i) => { e.classList.toggle('now', i === this.tab); e.classList.toggle('on', this.up && i === this.light); }); }
  toNav() { this.up = true; this.light = this.tab; this.page.focus(false); this.draw(); }
  /** Marks or lists changed underneath. */
  update() { if (Pages.top === this) this.page.update(); else this.stale = true; }
  back() { if (this.page.returned) this.page.returned(); else this.page.update(); this.stale = false; }
  holds() { return !this.up && (this.page.holds ? this.page.holds() : !(TABS[this.tab][0] === 'account' || (this.page.now && this.page.now === this.page.keys) || (this.page.col && this.page.col.i === 0))); }
  key(k, run) {
    if (this.up) {
      if (k === 'left' || k === 'right') { this.light = Math.max(0, Math.min(TABS.length - 1, this.light + (k === 'left' ? 1 : -1))); this.draw(); clearTimeout(this.pass); this.pass = setTimeout(() => { if (this.up && this.light !== this.tab && Pages.top === this) this.go(this.light, false, true); }, 350); return; }
      if (k === 'ok' || k === 'down') {
        clearTimeout(this.pass);
        if (this.light !== this.tab) { this.go(this.light); if (!this.page.can()) this.toNav(); return; }
        if (this.page.can()) { this.up = false; this.page.focus(true); this.draw(); }
        return;
      }
      if (k === 'back') { clearTimeout(this.pass); return this.tab === 0 ? App.ask() : this.go(0, false, true); }
      return;
    }
    if (k === 'back') { if (this.page.toStart && this.page.toStart()) return; return this.toNav(); }
    if (!this.page.key(k, run) && k === 'up') this.toNav();
  }
  closed() { if (this.page.leave) this.page.leave(); }
}

const App = {
  shell: null,
  async start() {
    at(document.getElementById('app'), {});
    Keys.start();
    try { ['MediaPlay', 'MediaPause', 'MediaPlayPause', 'MediaStop', 'MediaFastForward', 'MediaRewind', 'ChannelUp', 'ChannelDown'].forEach((k) => { try { tizen.tvinputdevice.registerKey(k); } catch (_) {} }); } catch (_) {}
    Engine.shape = small.get('fit', 'whole');
    Library.reset();
    Library.listeners.push(() => this.listsChanged());
    Marks.listeners.push(() => { if (this.shell) this.shell.update(); });
    Cloud.onSignedOut = () => { Toast(PROBLEMS.signedOut); this.leave(); };
    document.addEventListener('visibilitychange', () => {
      if (document.hidden) { if (Pages.top && Pages.top.save) Pages.top.save(); Engine.away(); Cloud.sync(); } else { Engine.home(); Cloud.sync(); this.checkSource(); }
    });
    const kept = small.get('source');
    if (kept) { Source.key = kept.key; Source.login = kept.login; }
    await Marks.load();
    if (!Cloud.session) return Pages.push(new LoginPage());
    if (Source.login) {
      await Library.fromDisk();
      if (Library.any) this.open();
    }
    this.signedIn();
    Imdb.load();
    // Once a week, a while after opening and never beside a film.
    setInterval(() => { if (App.shell && Pages.top === App.shell && Engine.state === 'none') Imdb.refresh(); }, 45000);
  },
  /** Everything after there is an account: its marks, its subscription, the lists. */
  async signedIn() {
    if (!this.shell) { Pages.clear(); this.wait = Pages.push(new WaitPage('لحظة', 'دا نجيب اشتراكك ومفضلتك')); }
    Cloud.watch();
    await Cloud.sync();
    Marks.index();
    for (;;) {
      const ok = await this.checkSource();
      if (ok || !Cloud.session) break;
      if (this.wait) { this.wait.t.textContent = this.reached ? 'ماكو اشتراك بحسابك' : 'ماكو نت'; this.wait.s.textContent = this.reached ? 'دوس OK حتى تضيفه من هنا، أو ضيفه من الحاسبة واحفظه بحسابك' : 'تأكد من نت الشاشة'; this.wait.add = this.reached; }
      await sleep(8000);
    }
  },
  /** Follows the account's subscription: a changed one takes the old one's place by itself. */
  async checkSource() {
    if (!Cloud.session) return false;
    let subs;
    try { subs = await Cloud.subscriptions(); this.reached = true; } catch (_) { this.reached = false; if (Source.login && this.shell) { this.fresh(); return true; } return false; }
    if (!subs.length) return !!this.shell;
    const same = subs.find((s) => s.key === Source.key);
    if (!same) { this.use(subs[0]); return true; }
    if (JSON.stringify(same.login) !== JSON.stringify(Source.login)) { Source.login = same.login; small.set('source', same); Library.refresh(); } else this.fresh();
    if (!this.shell) this.use(same);
    return true;
  },
  /** The subscription in use was removed: another one takes its place, or the viewer is asked for one. */
  without(rest) {
    if (rest.length) return this.use(rest[0]);
    Tuner.close();
    this.shell = null;
    Source.key = ''; Source.login = null; Source.info = null;
    small.set('source', null);
    Info.kept.clear(); Library.reset();
    return this.signedIn();
  },
  fresh() { if (Date.now() - Library.kinds.movie.at > 6 * 36e5) Library.refresh(); },
  async use(s) {
    Tuner.close();
    this.shell = null;
    Pages.clear();
    this.wait = Pages.push(new WaitPage('دا نجيب قنواتك وأفلامك', 'أول مرة بس تطول شوية'));
    Source.key = s.key; Source.login = s.login; Source.info = null;
    small.set('source', s);
    Info.kept.clear(); Library.reset(); Marks.index();
    await Library.fromDisk();
    if (Library.any) { this.open(); return this.fresh(); }
    while (!Library.any && Source.key === s.key) {
      await Library.refresh();
      if (Library.any) break;
      if (this.wait) { this.wait.t.textContent = 'ما كدرنا نجيب القوائم'; this.wait.s.textContent = Library.problem || PROBLEMS.badReply; }
      await sleep(8000);
    }
  },
  open() { if (this.shell) return; Pages.clear(); this.wait = null; this.shell = Pages.push(new Shell()); if (typeof AC_READY === 'function') AC_READY(); },
  listsChanged() {
    if (!this.shell) { if (Library.any && !Library.loading) this.open(); else if (this.wait && Library.loading) { const k = Library.kinds; this.wait.s.textContent = ['live', 'movie', 'series'].map((x, i) => (k[x].list.length ? `${k[x].list.length} ${['قناة', 'فلم', 'مسلسل'][i]}` : '')).filter(Boolean).join('، ') || 'أول مرة بس تطول شوية'; } return; }
    this.shell.update();
  },
  leave() { Tuner.close(); this.shell = null; Cloud.forget(); clearInterval(Cloud.timer); Pages.clear(); Pages.push(new LoginPage()); },
  async ask() {
    if ((await choose('تطلع من Absolute Cinema؟', [{ t: 'لا، ابقى' }, { t: 'اي، اطلع' }])) !== 1) return;
    await Promise.race([Cloud.sync(), sleep(2500)]);
    try { tizen.application.getCurrentApplication().exit(); } catch (_) {}
  },
};
