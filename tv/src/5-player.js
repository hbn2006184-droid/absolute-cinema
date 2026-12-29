// Playing. The television's own player does the work; a plain video element stands in for it in a browser, for trying things out.

const Engine = {
  run: 0, on: () => {}, state: 'none',
  get av() { return typeof webapis !== 'undefined' && webapis.avplay ? webapis.avplay : null; },
  tell(run, what, about) { if (run === this.run) this.on(what, about); },

  /** opt: at (seconds), live, sharp (4K), box, on(what, about). */
  open(url, opt) {
    this.close();
    const run = ++this.run;
    Object.assign(this, { on: opt.on, live: !!opt.live, box: opt.box || null, paused: false, ready: false, place: opt.at || 0, length: 0, silent: false, moving: false, wish: null, state: 'opening' });
    document.documentElement.classList.add('film');
    this.av ? this.openTv(url, opt, run) : this.openWeb(url, opt, run);
  },
  close() {
    this.run++;
    this.state = 'none';
    const av = this.av;
    if (av) { try { av.stop(); } catch (_) {} try { av.close(); } catch (_) {} }
    if (this.video) { this.video.removeAttribute('src'); this.video.load(); this.video.remove(); this.video = null; }
    document.documentElement.classList.remove('film');
  },

  openTv(url, opt, run) {
    const av = this.av, bad = (e) => this.tell(run, 'bad', String((e && (e.name || e.message)) || e || ''));
    try {
      av.open(url);
      av.setListener({
        onbufferingstart: () => this.tell(run, 'wait', true),
        onbufferingcomplete: () => this.tell(run, 'wait', false),
        oncurrentplaytime: (ms) => { if (run === this.run && !this.moving) { this.place = ms / 1000; this.on('time', this.place); } },
        onstreamcompleted: () => this.tell(run, 'end'),
        onsubtitlechange: (ms, text) => { if (!this.silent) this.tell(run, 'text', { ms: +ms || 0, text: String(text || '') }); },
        onerror: bad, onerrormsg: () => {}, onevent: () => {}, ondrmevent: () => {},
      });
      const soft = (f) => { try { f(); } catch (_) {} };
      soft(() => av.setStreamingProperty('USER_AGENT', 'AbsoluteCinema/0.1'));
      if (opt.sharp) soft(() => av.setStreamingProperty('SET_MODE_4K', 'TRUE'));
      soft(() => av.setTimeoutForBuffering(12));
      if (!this.live) {
        soft(() => av.setBufferingParam('PLAYER_BUFFER_FOR_PLAY', 'PLAYER_BUFFER_SIZE_IN_SECOND', 4));
        soft(() => av.setBufferingParam('PLAYER_BUFFER_FOR_RESUME', 'PLAYER_BUFFER_SIZE_IN_SECOND', 6));
      }
      this.place0(av);
      const begin = () => {
        if (run !== this.run) return;
        soft(() => { this.length = av.getDuration() / 1000 || 0; });
        try { av.play(); } catch (e) { return bad(e); }
        this.state = 'playing'; this.ready = true;
        soft(() => webapis.appcommon.setScreenSaver(webapis.appcommon.AppCommonScreenSaverState.SCREEN_SAVER_OFF));
        this.tell(run, 'ready');
      };
      av.prepareAsync(() => {
        if (run !== this.run) return;
        if (!opt.at) return begin();
        try { av.seekTo(Math.round(opt.at * 1000), begin, begin); } catch (_) { begin(); }
      }, bad);
    } catch (e) { setTimeout(() => bad(e), 0); }
  },
  place0(av) {
    const b = this.box || [0, 0, 1920, 1080];
    try { av.setDisplayRect(b[0], b[1], b[2], b[3]); } catch (_) {}
    this.fit(this.shape || 'whole');
  },
  setBox(b) {
    this.box = b;
    if (this.av) this.place0(this.av);
    else if (this.video) { const [x, y, w, hh] = b || [0, 0, 1920, 1080]; at(this.video, { left: x + 'px', top: y + 'px', width: w + 'px', height: hh + 'px' }); }
  },
  /** whole: as it was made; fill: stretched over the screen. */
  fit(how) {
    this.shape = how;
    if (this.av) { try { this.av.setDisplayMethod(how === 'fill' && !this.box ? 'PLAYER_DISPLAY_MODE_FULL_SCREEN' : 'PLAYER_DISPLAY_MODE_LETTER_BOX'); } catch (_) {} }
    if (this.video) this.video.style.objectFit = how === 'fill' && !this.box ? 'fill' : 'contain';
  },
  pause() { this.paused = true; try { this.av ? this.av.pause() : this.video.pause(); } catch (_) {} },
  play() { this.paused = false; try { this.av ? this.av.play() : this.video.play().catch(() => {}); } catch (_) {} },
  /** Goes to a place. While one move is under way the next waits, since the player takes one at a time. */
  seek(s) {
    this.place = s;
    if (!this.av) { if (this.video) this.video.currentTime = s; return; }
    if (this.moving) { this.wish = s; return; }
    this.moving = true;
    const run = this.run, over = () => {
      if (run !== this.run) return;
      this.moving = false;
      if (this.wish != null) { const w = this.wish; this.wish = null; this.seek(w); } else if (!this.paused) { try { this.av.play(); } catch (_) {} }
    };
    try { this.av.seekTo(Math.round(s * 1000), over, over); } catch (_) { over(); }
  },
  /** Sound and written tracks: {id, kind: sound|text, lang, code, now}. */
  tracks() {
    if (!this.av) return this.video && this.video.pretend ? this.video.pretend : [];
    let all = [], now = [];
    try { all = this.av.getTotalTrackInfo() || []; } catch (_) {}
    try { now = (this.av.getCurrentStreamInfo() || []).map((t) => `${t.type}/${t.index}`); } catch (_) {}
    return all.filter((t) => t.type === 'AUDIO' || t.type === 'TEXT').map((t) => {
      let x = {};
      try { x = JSON.parse(t.extra_info) || {}; } catch (_) {}
      return { id: +t.index, kind: t.type === 'AUDIO' ? 'sound' : 'text', lang: String(x.language || x.track_lang || '').trim().toLowerCase(), code: String(x.fourCC || x.codec || x.codec_type || '').trim(), now: now.includes(`${t.type}/${t.index}`) };
    });
  },
  pick(kind, id) {
    if (!this.av) { if (this.video) { this.video.picked = [kind, id]; } return true; }
    try { this.av.setSelectTrack(kind === 'sound' ? 'AUDIO' : 'TEXT', id); return true; } catch (_) { return false; }
  },
  hush(on) { this.silent = on; if (this.av) { try { this.av.setSilentSubtitle(on); } catch (_) {} } },
  /** The television is going to another app, or came back from one. */
  away() { if (this.av && this.state === 'playing') { try { this.av.suspend(); } catch (_) {} } else if (this.video) this.video.pause(); },
  home() {
    if (this.av && this.state === 'playing') { try { this.av.restore(); this.place0(this.av); if (this.paused) this.av.pause(); } catch (e) { this.on('bad', 'restore'); } } else if (this.video && !this.paused) this.play();
  },

  openWeb(url, opt, run) {
    const v = this.video = el('video');
    v.id = 'video';
    document.getElementById('plane').appendChild(v);
    this.setBox(this.box);
    v.onloadedmetadata = () => {
      if (run !== this.run) return;
      this.length = isFinite(v.duration) ? v.duration : 0;
      if (opt.at) v.currentTime = opt.at;
      v.play().catch(() => {});
      this.state = 'playing'; this.ready = true;
      if (typeof AC_PRETEND_TRACKS !== 'undefined') v.pretend = AC_PRETEND_TRACKS;
      this.tell(run, 'ready');
    };
    v.ontimeupdate = () => { if (run === this.run) { this.place = v.currentTime; this.on('time', v.currentTime); } };
    v.onwaiting = () => this.tell(run, 'wait', true);
    v.onplaying = () => this.tell(run, 'wait', false);
    v.onended = () => this.tell(run, 'end');
    v.onerror = () => this.tell(run, 'bad', 'web');
    v.src = url;
  },
};

const LANGS = { ar: 'عربي', ara: 'عربي', en: 'إنكليزي', eng: 'إنكليزي', tr: 'تركي', tur: 'تركي', fr: 'فرنسي', fre: 'فرنسي', fra: 'فرنسي', de: 'ألماني', ger: 'ألماني', deu: 'ألماني', es: 'إسباني', spa: 'إسباني', it: 'إيطالي', ita: 'إيطالي', hi: 'هندي', hin: 'هندي', ko: 'كوري', kor: 'كوري', ja: 'ياباني', jpn: 'ياباني', ru: 'روسي', rus: 'روسي', fa: 'فارسي', per: 'فارسي', fas: 'فارسي', ku: 'كردي', kur: 'كردي', pt: 'برتغالي', por: 'برتغالي', zh: 'صيني', chi: 'صيني', zho: 'صيني', nl: 'هولندي', dut: 'هولندي', nld: 'هولندي', pl: 'بولندي', pol: 'بولندي', sv: 'سويدي', swe: 'سويدي' };
const isArabic = (t) => /^ar/.test(t.lang);
/** This year's Samsung televisions have no DTS sound at all. */
const isDts = (t) => /dts|dca/i.test(t.code);
const langName = (t, i) => LANGS[t.lang.split(/[-_]/)[0]] || (t.lang && t.lang !== 'und' ? t.lang : `رقم ${i + 1}`);

/** What went wrong, for the viewer. The player's own word is added small, since it helps in finding the reason and holds no address. */
const whyBad = (code) => (/NOT_SUPPORTED|FORMAT|CODEC/i.test(code) ? 'الشاشة ما تكدر تشغل صيغة هاي النسخة' : /CONNECTION|NETWORK|TIMEOUT|NO_SUCH|INVALID_URI|web/i.test(code) ? 'السيرفر ما رد على هذا الملف' : 'ما اشتغل');

/** The page a film or an episode plays on. */
class FilmPage {
  constructor(kind, t, { e = null, all = [], from = null } = {}) {
    Object.assign(this, { kind, t, e, all });
    this.el = el('div', 'page clear');
    this.sub = el('div', 'sub');
    this.spin = el('div', 'mid', el('div', 'spin'));
    this.note = el('div', 'mid gone');
    this.big = el('div', 'big gone');
    this.jump = el('div', 'jump gone');
    this.ctl = el('div', 'ctl off');
    this.name = el('b', 'cut'); this.left = el('span', 'soft');
    this.line = el('div', 'line'); this.fill = el('i'); this.dot = el('u');
    this.line.append(this.fill, this.dot);
    this.row = new Buttons({ left: '0', width: '1920px', bottom: '74px', justifyContent: 'center' });
    this.ctl.append(el('div', 'top', [this.name, this.left]), this.line, this.row.el);
    this.el.append(this.spin, this.note, this.sub, this.big, this.jump, this.ctl);
    this.zone = 'line'; this.up = false; this.aim = null; this.start(from);
  }
  get title() { return this.e ? `${this.t.n}، م${this.e.s} ح${this.e.n}` : this.t.n; }

  start(from) {
    const p = from == null ? Marks.place(this.kind, this.t, this.e) : null;
    const place = from != null ? from : p && Marks.resumable(p.v) ? Math.max(0, p.v.pos - 3) : 0;
    this.name.textContent = this.title;
    this.tries = 0; this.saved = Date.now(); this.over = false; this.chosen = false;
    this.play(place);
    this.show();
  }
  play(place) {
    this.spin.classList.remove('gone'); this.note.classList.add('gone'); this.sub.textContent = '';
    this.failed = false; this.ready = false;
    const url = this.e ? Source.episode(this.e) : Source.movie(this.t);
    Engine.open(url, { at: place, sharp: Work.qualityOf(this.t.w || this.t.n) === 4, on: (what, x) => this.heard(what, x) });
    clearTimeout(this.slow);
    this.slow = setTimeout(() => { if (!this.ready && !this.failed) this.heard('bad', 'TIMEOUT'); }, 45000);
    this.draw();
  }
  heard(what, x) {
    if (what === 'ready') {
      this.ready = true;
      clearTimeout(this.slow);
      this.spin.classList.add('gone');
      this.buttons();
      // The tracks are known a moment after the first picture.
      this.settle(); setTimeout(() => this.settle(), 1500);
      this.rest();
    } else if (what === 'wait') this.spin.classList.toggle('gone', !x);
    else if (what === 'time') {
      if (x > 0) this.spin.classList.add('gone');
      if (this.up) this.draw();
      if (Date.now() - this.saved > 10000) this.save();
    } else if (what === 'text') this.words(x);
    else if (what === 'end') this.finished();
    else if (what === 'bad') this.bad(x);
  }
  bad(code) {
    if (this.failed) return;
    clearTimeout(this.slow);
    const place = Engine.place;
    // One more try from the same place: the source may still count the last thing watched as open.
    if (this.tries++ < 1) { this.failed = true; Engine.close(); this.spin.classList.remove('gone'); this.retry = setTimeout(() => this.play(place), 2500); return; }
    this.failed = true;
    Engine.close();
    this.spin.classList.add('gone');
    this.note.classList.remove('gone');
    const other = Library.versions(this.t).length > 1 && !this.e;
    this.note.textContent = '';
    this.note.append(at(el('div', '', [at(el('div', '', whyBad(code)), { fontSize: '44px', fontWeight: '700', color: '#EFEAE3' }),
      el('div', '', other ? 'دوس OK واختار نسخة ثانية' : 'دوس OK حتى نجرب مرة ثانية'), at(el('div', 'mute num', code), { fontSize: '22px', marginTop: '26px' })]), { lineHeight: '1.9' }));
    this.hide();
  }
  /** Arabic words by themselves, and a sound the television can play. */
  settle() {
    if (!this.ready || this.chosen) return;
    const all = Engine.tracks(), text = all.filter((t) => t.kind === 'text'), sound = all.filter((t) => t.kind === 'sound');
    if (!all.length) return;
    const want = small.get('words', 'ar');
    if (want === 'off') Engine.hush(true);
    else {
      const a = text.find(isArabic);
      if (a) { if (this.text !== a.id && Engine.pick('text', a.id)) this.text = a.id; } else if (!text.length) this.text = null;
      // Words in another language stay off: most films here have the Arabic in the picture already.
      Engine.hush(!a && !(text[0] && /^(und)?$/.test(text[0].lang)));
    }
    const now = sound.find((t) => t.now) || sound[0];
    if (now && isDts(now)) {
      const other = sound.find((t) => !isDts(t) && t.lang === now.lang) || sound.find((t) => !isDts(t));
      if (other) { if (this.sound !== other.id && Engine.pick('sound', other.id)) this.sound = other.id; } else if (!this.told) { this.told = true; Toast('صوت هاي النسخة DTS والشاشة ما تشغله، جرّب نسخة ثانية'); }
    }
    this.buttons();
  }
  words({ ms, text }) {
    clearTimeout(this.wordsOver);
    const plain = text.replace(/<br\s*\/?>|\\N|\r\n?/gi, '\n').replace(/<[^>]*>|\{\\[^}]*\}/g, '').replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'").replace(/&amp;/g, '&').trim();
    this.sub.textContent = plain;
    this.sub.style.fontSize = { s: '46px', m: '58px', l: '72px' }[small.get('size', 'm')];
    if (plain && ms > 0) this.wordsOver = setTimeout(() => { this.sub.textContent = ''; }, ms);
  }
  save() {
    this.saved = Date.now();
    if (this.ready && !this.over && Engine.length > 0 && Engine.place > 5) Marks.savePlace(this.kind, this.t, this.e, Engine.place, Engine.length, this.all);
  }
  get next() { const i = this.e ? this.all.findIndex((x) => x.i === this.e.i) : -1; return i >= 0 ? this.all[i + 1] : null; }
  finished() {
    // A cut connection also reads as an end; only the real one counts.
    if (Engine.length > 0 && Engine.place < Engine.length * 0.9) return this.bad('CONNECTION');
    if (Engine.length > 0) Marks.savePlace(this.kind, this.t, this.e, Engine.length, Engine.length, this.all);
    this.over = true;
    this.next ? this.goNext() : Pages.pop(this);
  }
  goNext() {
    const n = this.next;
    if (!n) return;
    if (!this.over) this.save();
    this.e = n; this.text = this.sound = undefined;
    this.zone = 'line'; this.row.focus(false);
    this.start(null);
  }

  buttons() {
    const all = Engine.tracks(), text = all.filter((t) => t.kind === 'text'), sound = all.filter((t) => t.kind === 'sound'), b = [];
    if (this.next) b.push({ id: 'next', text: 'الحلقة الجاية', icon: 'next', ok: () => this.goNext() });
    b.push({ id: 'text', text: 'الترجمة', ok: () => this.askText(text) });
    if (sound.length > 1) b.push({ id: 'sound', text: 'الصوت', ok: () => this.askSound(sound) });
    if (!this.e && Library.versions(this.t).length > 1) b.push({ id: 'copy', text: 'النسخة', ok: () => this.askCopy() });
    b.push({ id: 'fit', text: 'حجم الصورة', ok: () => this.askFit() }, { id: 'start', text: 'من البداية', icon: 'back', ok: () => { this.zone = 'line'; this.row.focus(false); Engine.seek(0); this.show(); } });
    if (b.map((x) => x.id).join() !== this.row.all.map((x) => x.id).join()) this.row.set(b);
  }
  async askText(list) {
    const size = small.get('size', 'm'), opts = [{ t: 'بدون ترجمة', on: Engine.silent, act: () => { Engine.hush(true); this.sub.textContent = ''; small.set('words', 'off'); } }];
    list.forEach((t, i) => opts.push({ t: langName(t, i), on: !Engine.silent && (this.text === t.id || (this.text == null && t.now)), act: () => { Engine.hush(false); Engine.pick('text', t.id); this.text = t.id; this.sub.textContent = ''; small.set('words', 'ar'); } }));
    for (const [k, n] of [['s', 'خط صغير'], ['m', 'خط وسط'], ['l', 'خط جبير']]) opts.push({ t: n, on: size === k, act: () => { small.set('size', k); this.sub.style.fontSize = ''; } });
    if (!list.length) opts.splice(0, 1, { t: 'هذا الملف ما بيه ترجمة', act: () => {} });
    await this.ask('الترجمة', opts, Math.max(0, opts.findIndex((o) => o.on)));
  }
  askSound(list) {
    const cur = this.sound != null ? this.sound : (list.find((t) => t.now) || list[0]).id;
    return this.ask('الصوت', list.map((t, i) => ({ t: langName(t, i), sub: isDts(t) ? 'DTS، ما يشتغل' : t.code, on: t.id === cur, act: () => { if (Engine.pick('sound', t.id)) this.sound = t.id; } })), list.findIndex((t) => t.id === cur));
  }
  askCopy() {
    const v = Library.versions(this.t), cats = Library.kinds.movie.cats;
    return this.ask('النسخة', v.map((x) => ({ t: x.w || x.n, sub: (cats.find((c) => c.id === x.c) || { name: '' }).name, on: x.i === this.t.i, act: () => { if (x.i !== this.t.i) { const p = Engine.place; this.save(); this.t = x; this.text = this.sound = undefined; this.tries = 0; this.play(p); } } })), v.findIndex((x) => x.i === this.t.i));
  }
  askFit() {
    return this.ask('حجم الصورة', [['whole', 'مثل ما هو'], ['fill', 'يملي الشاشة']].map(([k, n]) => ({ t: n, on: (Engine.shape || 'whole') === k, act: () => { Engine.fit(k); small.set('fit', k); } })), 0);
  }
  async ask(title, opts, now) {
    clearTimeout(this.timer);
    const i = await choose(title, opts, { now: Math.max(0, now), clear: true });
    if (i != null) { this.chosen = this.chosen || title !== 'حجم الصورة'; opts[i].act(); }
    if (Pages.open.includes(this)) this.show();
  }

  show() { this.up = true; this.ctl.classList.remove('off'); this.sub.classList.add('up'); this.draw(); this.rest(); }
  hide() { this.up = false; this.ctl.classList.add('off'); this.sub.classList.remove('up'); this.zone = 'line'; this.row.focus(false); clearTimeout(this.timer); }
  rest() { clearTimeout(this.timer); this.timer = setTimeout(() => { if (!Engine.paused && this.ready && this.aim == null) this.hide(); }, this.zone === 'line' ? 3500 : 7000); }
  draw() {
    const len = Engine.length, now = this.aim != null ? this.aim : Engine.place, part = len ? Math.min(1, now / len) : 0;
    this.fill.style.width = this.dot.style.left = part * 100 + '%';
    this.line.classList.toggle('on', this.zone === 'line');
    this.left.textContent = len ? `باقي ${span(Math.max(1, Math.round((len - now) / 60)))}، يخلص ${hour(new Date(Date.now() + (len - now) * 1000))}` : '';
  }
  toggle(want) {
    if (!this.ready) return;
    const stop = want == null ? !Engine.paused : want;
    if (stop === Engine.paused) return;
    stop ? Engine.pause() : Engine.play();
    if (stop) this.save();
    this.big.textContent = '';
    this.big.append(icon(stop ? 'pause' : 'play'));
    this.big.classList.remove('gone');
    clearTimeout(this.bigOver);
    if (!stop) this.bigOver = setTimeout(() => this.big.classList.add('gone'), 600);
    this.show();
  }
  /** One press is ten seconds. Held, it goes faster and faster, and the film moves once when the key is let go. */
  step(dir, run) {
    if (!this.ready || !(Engine.length > 0)) return;
    const by = run < 6 ? 10 : run < 18 ? 30 : run < 40 ? 60 : 180;
    const from = this.aim != null ? this.aim : Engine.place;
    if (this.aim == null) this.was = from;
    this.aim = Math.max(0, Math.min(Engine.length - 5, from + dir * by));
    this.jump.classList.remove('gone');
    this.jump.textContent = '';
    const d = Math.round(this.aim - this.was);
    this.jump.append(el('span', 'num', clock(this.aim)), el('small', '', `${d < 0 ? 'رجوع' : 'تقديم'} ${Math.abs(d) < 60 ? Math.abs(d) + ' ثانية' : clock(Math.abs(d))}`));
    this.big.classList.add('gone');
    this.show();
    clearTimeout(this.land);
    this.land = setTimeout(() => {
      Engine.seek(this.aim); this.aim = null; this.sub.textContent = '';
      this.jump.classList.add('gone');
      if (Engine.paused) this.big.classList.remove('gone');
      this.show();
    }, 550);
  }
  key(k, run) {
    if (this.failed) {
      if (k === 'back' || k === 'stop') return Pages.pop(this);
      if (k === 'ok' && !this.note.classList.contains('gone')) { if (Library.versions(this.t).length > 1 && !this.e) return this.askCopy(); this.tries = 0; this.play(Engine.place); }
      return;
    }
    if (k === 'back') { if (this.up && this.ready && !Engine.paused) return this.hide(); return Pages.pop(this); }
    if (k === 'stop') return Pages.pop(this);
    if (k === 'toggle') return this.toggle();
    if (k === 'pause') return this.toggle(true);
    if (k === 'play') return this.toggle(Engine.paused ? false : null);
    if (k === 'fast' || k === 'slow') return this.step(k === 'fast' ? 1 : -1, Math.max(run, 6));
    if (this.zone === 'row') {
      if (k === 'up' || k === 'down') { this.zone = 'line'; this.row.focus(false); } else this.row.key(k, run);
      return this.show();
    }
    if (k === 'ok') return this.toggle();
    if (k === 'left' || k === 'right') return this.step(k === 'right' ? 1 : -1, run);
    if ((k === 'up' || k === 'down') && this.ready) { this.zone = 'row'; this.buttons(); this.row.i = 0; this.row.focus(true); this.show(); }
  }
  closed() {
    if (!this.over) this.save();
    for (const t of ['slow', 'retry', 'timer', 'land', 'wordsOver', 'bigOver']) clearTimeout(this[t]);
    Engine.close();
    Marks.changed();
    Cloud.sync();
  }
}

/** The channel in use. It keeps running between the small picture on the list and the whole screen. */
const Tuner = {
  channel: null, box: null, listener: null,
  open(ch, box, v = null) {
    if (this.channel === ch && v == null && Engine.state !== 'none') { this.setBox(box); return; }
    this.channel = ch; this.box = box; this.tries = 0; this.fixed = v != null;
    const liked = Marks.get('quality', ch.k), k = liked ? ch.v.findIndex((x) => x.i === String(liked.v.channel)) : -1;
    this.at = v != null ? v : k >= 0 ? k : 0;
    this.ext = small.get('ext') || 'ts';
    this.play();
  },
  play() {
    const ch = this.channel;
    this.playing = false;
    this.tell('wait');
    clearTimeout(this.slow); clearTimeout(this.again);
    Engine.open(Source.live(ch.v[this.at].i, this.ext), { live: true, box: this.box, sharp: ch.v[this.at].q === 4, on: (what) => {
      if (what === 'time' || what === 'ready') {
        this.beat = Date.now();
        if (!this.playing && (what === 'time' || !Engine.av)) { this.playing = true; clearTimeout(this.slow); small.set('ext', this.ext); this.good = Date.now(); this.tell('on'); }
      } else if (what === 'bad' || what === 'end') this.trouble();
    } });
    this.slow = setTimeout(() => this.trouble(), 15000);
  },
  /** The other way of sending first, then the next quality, then the same again a few times. */
  trouble() {
    clearTimeout(this.slow);
    if (!this.channel) return;
    if (this.playing && Date.now() - this.good > 30000) this.tries = 0;
    const was = this.playing;
    this.playing = false;
    Engine.close();
    if (++this.tries > 6) return this.tell('bad');
    this.tell('wait');
    if (!was) {
      if (this.tries % 2) this.ext = this.ext === 'ts' ? 'm3u8' : 'ts';
      else if (!this.fixed) this.at = (this.at + 1) % this.channel.v.length;
    }
    this.again = setTimeout(() => this.play(), was ? 400 : 900);
  },
  setBox(b) { this.box = b; Engine.setBox(b); },
  close() { clearTimeout(this.slow); clearTimeout(this.again); if (this.channel) { this.channel = null; Engine.close(); } },
  tell(s) { this.state = s; if (this.listener) this.listener(s); },
};
setInterval(() => { if (Tuner.channel && Tuner.playing && !document.hidden && Date.now() - Tuner.beat > 12000) Tuner.trouble(); }, 3000);

/** A channel over the whole screen. */
class ChannelPage {
  constructor(list, i, name) {
    Object.assign(this, { list, i, name });
    this.el = el('div', 'page clear');
    this.spin = el('div', 'mid', el('div', 'spin'));
    this.bar = el('div', 'chan gone');
    this.el.append(this.spin, this.bar);
    this.tune(false);
  }
  shown() { Tuner.listener = (s) => this.heard(s); this.heard(Tuner.state); }
  heard(s) {
    this.spin.textContent = '';
    if (s === 'wait') this.spin.append(el('div', 'spin'));
    if (s === 'bad') this.spin.append(el('div', '', 'هاي القناة ما تشتغل هسة، بدّل لغيرها'));
    if (s === 'on') Marks.addRecent(this.ch.k);
  }
  get ch() { return this.list[this.i]; }
  tune(delay) {
    this.info();
    clearTimeout(this.wait);
    // Passing quickly over channels opens only the one stopped at.
    const go = () => { Tuner.open(this.ch, null); };
    delay ? (this.wait = setTimeout(go, 350)) : go();
  }
  async info() {
    const ch = this.ch, img = el('img'), now = el('div', 'soft cut'), next = el('div', 'mute cut');
    this.bar.textContent = '';
    if (ch.l) { img.src = ch.l; img.onerror = () => img.remove(); this.bar.append(img); }
    const v = ch.v[Tuner.channel === ch ? Tuner.at : 0], side = at(el('div', 'mute'), { textAlign: 'left', fontSize: '28px', lineHeight: '1.8' });
    side.append(el('div', '', `${this.i + 1} من ${this.list.length}`), el('div', '', ['SD', '', 'HD', 'FHD', '4K'][v.q] + (ch.v.length > 1 ? '، يمين ويسار تبدل النوعية' : '')));
    this.bar.append(at(el('div', '', [el('b', 'cut', ch.n), now, next]), { flex: '1', minWidth: '0' }), side);
    this.bar.classList.remove('gone');
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.bar.classList.add('gone'), 5000);
    await sleep(500);
    if (ch !== this.ch) return;
    const g = (await Source.guide(ch.v[0].i)).filter((p) => p.to * 1000 > Date.now());
    if (ch !== this.ch || !g.length) return;
    now.textContent = `هسة: ${g[0].n}، لحد ${hour(new Date(g[0].to * 1000))}`;
    if (g[1]) next.textContent = `بعدها: ${g[1].n}`;
  }
  move(d) { const n = this.list.length; this.i = (this.i + d + n) % n; this.spin.textContent = ''; this.tune(true); }
  holds() { return false; }
  async key(k, run) {
    if (k === 'back' || k === 'stop') return Pages.pop(this);
    if (k === 'up' || k === 'chup') return this.move(1);
    if (k === 'down' || k === 'chdown') return this.move(-1);
    if ((k === 'left' || k === 'right') && !run) {
      if (this.ch.v.length > 1) { const n = this.ch.v.length, v = (Tuner.at + (k === 'left' ? 1 : -1) + n) % n; Tuner.open(this.ch, null, v); Marks.put('quality', this.ch.k, { channel: this.ch.v[v].i }); }
      return this.info();
    }
    if (k === 'ok') {
      this.bar.classList.add('gone');
      const i = await choose(this.name, this.list.map((c) => ({ t: c.n, on: c === this.ch })), { now: this.i, clear: true, idle: 15000 });
      if (i != null && i !== this.i) { this.i = i; this.tune(false); }
    }
  }
  closed() { clearTimeout(this.timer); clearTimeout(this.wait); Tuner.listener = null; if (this.left) this.left(this.ch); }
}
