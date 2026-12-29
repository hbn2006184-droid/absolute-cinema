// Uses the television app with the remote's keys against a pretend source, checks what happens, and keeps pictures.
// node test/use.js <built app> <film> <pictures>
const pretend = require('./pretend'), { chromium } = require('playwright'), fs = require('fs'), assert = require('assert');
const [app, film, out] = process.argv.slice(2);
(async () => {
  fs.mkdirSync(out, { recursive: true });
  const S = await pretend({ app, film }).start(), src = S.subs[0].source_key;
  const b = await chromium.launch({ executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--autoplay-policy=no-user-gesture-required', '--no-sandbox'] });
  const p = await b.newPage({ viewport: { width: 1920, height: 1080 } }), faults = [];
  p.on('pageerror', (e) => { faults.push(e.message + '\n' + (e.stack || '').split('\n').slice(1, 4).join('\n')); });
  await p.route('https://image.tmdb.org/**', (r) => r.fulfill({ status: 302, headers: { location: r.request().url().replace('https://image.tmdb.org', `http://127.0.0.1:${S.port}`) } }).catch(() => {}));
  await p.addInitScript((base) => {
    window.AC_PRETEND_TRACKS = [{ id: 1, kind: 'sound', lang: 'eng', code: 'DTS', now: true }, { id: 2, kind: 'sound', lang: 'eng', code: 'AC3' }, { id: 3, kind: 'text', lang: 'eng', code: '' }, { id: 4, kind: 'text', lang: 'ara', code: '' }];
    const open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (m, u, ...r) { return open.call(this, m, u.replace(/^https:\/\/\w+\.supabase\.co\/(?!storage)/, base + '/cloud/').replace(/^https:\/\/\w+\.supabase\.co\/storage/, base + '/none').replace('https://api.themoviedb.org/3', base + '/tmdb').replace(/^https:\/\/datasets.*/, base + '/imdb'), ...r); };
  }, `http://127.0.0.1:${S.port}`);
  const key = { ok: 'Enter', back: 'Escape', left: 'ArrowLeft', right: 'ArrowRight', up: 'ArrowUp', down: 'ArrowDown', chup: 'PageUp', chdown: 'PageDown' };
  const press = async (...ks) => { for (const k of ks) { const [n, t] = k.split('*'); for (let i = 0; i < (+t || 1); i++) { await p.keyboard.press(key[n]); await p.waitForTimeout(60); } } };
  const hold = async (k, times) => { await p.keyboard.down(key[k]); for (let i = 0; i < times; i++) { await p.waitForTimeout(85); await p.keyboard.down(key[k]); } await p.keyboard.up(key[k]); };
  const shot = async (n, wait = 700) => { await p.waitForTimeout(wait); await p.screenshot({ path: `${out}/${n}.png` }); };
  const ev = (f, a) => p.evaluate(f, a);
  const lit = () => ev(() => { const e = document.querySelector('.cell.lit .cap') || document.querySelector('.cell.lit .name') || [...document.querySelectorAll('.on')].pop(); return e ? e.textContent : null; });
  const top = () => ev(() => Pages.top.constructor.name);
  const ok = (v, what) => { console.log((v ? 'ok   ' : 'BAD  ') + what); if (!v) { process.exitCode = 1; } };
  try {
    await p.goto(`http://127.0.0.1:${S.port}/`);
    await p.waitForFunction(() => window.Pages && Pages.top && document.querySelector('canvas'));
    await shot('01-login');
    await press('ok'); await shot('02-mail', 300);
    await press('back');
    S.mark('progress', 'movie|1000', { grp: 'movie/قطار الجنوب/1990', title: '1000', season: 0, episode: 0, pos: 200, dur: 600, done: 0, at: Date.now() * 1000 });
    S.mark('progress', 'series|500123', { grp: 'series/الجنوب سوق/2024', title: '5000', season: 1, episode: 4, pos: 0, dur: 0, done: 0, at: Date.now() * 1000 - 5e9 });
    for (const n of [1, 2, 3]) S.mark('seen', `series/الجنوب سوق/2024|1|${n}`, { at: 1 });
    S.mark('list', 'movie/حارس الجنوب/1991', { at: 5 }); S.mark('list', 'series/الجنوب سوق/2024', { at: 6 });
    S.mark('fav', 'bein sports/bein sports 3', { at: 5 });
    S.linked = true;
    await p.waitForFunction(() => Pages.top && Pages.top.constructor.name === 'Shell', null, { timeout: 20000 });
    await shot('03-home', 2500);
    ok((await ev(() => Pages.top.page.shelves.rows.map((r) => r.id).join())) === 'x' || (await ev(() => Pages.top.page.shelves.rows[0].id === 'resume')), 'going on is the first row');
    ok(await ev(() => /قطار الجنوب/.test(document.querySelector('.cell.lit').textContent)), 'opens on the last thing watched');
    await p.waitForFunction(() => Pages.top.page.shelves.rows.some((r) => r.id === 'tmovie'), null, { timeout: 8000 });
    ok(true, 'what many watch this week joins');
    await press('up'); await shot('04-home-buttons', 300); await press('down');
    await press('down'); await shot('05-home-films', 700); await press('down*2'); await shot('06-home-ranks', 700); await press('up*3', 'ok');
    await p.waitForFunction(() => Engine.ready, null, { timeout: 8000 });
    await p.waitForTimeout(400);
    let t = await ev(() => Engine.place);
    ok(t > 195 && t < 203, 'one press goes on from the place: ' + t.toFixed(1));
    ok(await ev(() => Pages.top.sound === 2), 'left the DTS sound for one the television plays');
    ok(await ev(() => Pages.top.text === 4 && !Engine.silent), 'Arabic words chosen');
    await ev(() => Engine.on('text', { ms: 60000, text: 'هاي المحطة <i>ما موجودة</i><br>بالخريطة.' }));
    await shot('07-player', 200);
    await p.waitForTimeout(3800); await shot('08-player-quiet', 0);
    t = await ev(() => Engine.place); await press('right*3'); await shot('09-player-jump', 100); await p.waitForTimeout(1200);
    const t2 = await ev(() => Engine.place);
    ok(Math.abs(t2 - t - 31) < 2.5, `three presses moved ${(t2 - t).toFixed(1)} s`);
    await hold('right', 12); await p.waitForTimeout(1200);
    const t3 = await ev(() => Engine.place); ok(t3 - t2 > 200, `holding moved ${(t3 - t2).toFixed(0)} s`);
    await press('ok'); await p.waitForTimeout(300); ok(await ev(() => Engine.paused && document.querySelector('video').paused), 'OK pauses'); await shot('10-player-paused', 200);
    await press('ok'); await p.waitForTimeout(300); ok(await ev(() => !document.querySelector('video').paused), 'OK plays');
    await press('up'); await shot('11-player-tools', 300); ok(await ev(() => Pages.top.zone === 'tools'), 'up goes to words, sound and size');
    await press('ok'); await shot('12-player-words', 300); await press('back');
    ok(await top() === 'FilmPage', 'back closes the list only');
    await press('down*2'); await shot('13-player-info', 500); await press('left'); await shot('14-player-people', 500); await press('left'); await shot('15-player-like', 500);
    await press('down', 'left*2'); ok(await ev(() => Pages.top.zone === 'shelf' && Pages.top.shelf.row.at === 2), 'down goes into what the tab holds');
    await press('up'); ok(await ev(() => Pages.top.zone === 'tabs'), 'and up comes back');
    const at4 = await ev(() => Engine.place);
    await press('back'); ok(await ev(() => Pages.top.zone === 'line' && !Pages.top.shown2), 'back closes the tabs');
    await press('back'); ok(await top() === 'FilmPage' && !(await ev(() => Pages.top.up)), 'back hides the controls');
    await press('back'); await p.waitForTimeout(500); ok(await top() === 'Shell', 'back again leaves');
    await p.waitForTimeout(800);
    const m = S.marks.find((x) => x.kind === 'progress' && x.item === 'movie|1000');
    ok(m && Math.abs(m.data.pos - at4) < 3, 'the place reached the account: ' + (m && m.data.pos));
    await press('left', 'ok'); await p.waitForFunction(() => Engine.ready, null, { timeout: 8000 });
    ok(await ev(() => Pages.top.e && Pages.top.e.n === 4), 'the waiting episode plays');
    await press('down', 'left'); await shot('16-player-episodes', 700); await press('back*2');
    await ev(() => Engine.seek(599)); await p.waitForTimeout(3500);
    ok(await ev(() => Pages.top.e && Pages.top.e.n === 5), 'the one after it follows by itself');
    ok(await ev(() => Marks.episodeSeen('series/الجنوب سوق/2024', { s: 1, n: 4 })), 'the finished one is marked');
    for (let i = 0; i < 3 && (await top()) === 'FilmPage'; i++) await press('back');
    // Films
    await ev(() => Pages.top.toNav()); await press('left'); await p.waitForTimeout(700); await shot('17-films-passing', 300);
    ok(await ev(() => Pages.top.tab === 1 && Pages.top.up), 'passing over a name shows its page');
    await press('ok'); await press('down*2'); await shot('18-films', 700);
    await press('right'); ok(await ev(() => Pages.top.page.side.lit), 'right goes to the categories'); await press('down*2'); await shot('19-category', 700);
    await press('left'); ok(await ev(() => Pages.top.page.grid.lit && Pages.top.page.cat === '11'), 'left goes into the category');
    await press('left*4', 'down*2'); await shot('20-category-down', 700);
    ok(await ev(() => Pages.top.page.grid.i === 14), 'the grid moves by rows');
    await press('back'); ok(await ev(() => Pages.top.page.grid.i === 0), 'back goes to the first'); await press('up', 'ok'); await shot('21-sort', 300); await press('down', 'ok'); await p.waitForTimeout(300);
    ok(await ev(() => { const g = Pages.top.page.grid.items; return g[0].r >= g[1].r && g[1].r >= g[5].r; }), 'sorted by rating'); await shot('22-sorted', 300);
    await press('down', 'ok'); await ev(() => Imdb.refresh()); await shot('23-film', 1500);
    ok(await ev(() => Imdb.all && Imdb.of(100) === 5 && Imdb.of(144) === 9.4 && Imdb.of(99) === 0), 'IMDb numbers read');
    await press('left', 'ok'); await shot('24-film-fav', 300); await press('down'); await shot('25-film-people', 700); await press('down'); await shot('26-film-like', 700); await press('up', 'left', 'ok'); await shot('27-person', 1200);
    ok(await top() === 'PersonPage', 'a person has a page'); await press('back');
    await press('back'); ok(await top() === 'MoviePage' && (await ev(() => Pages.top.col.i === 0)), 'back comes up first'); await press('back'); ok(await top() === 'Shell', 'then leaves');
    // Series
    await ev(() => Pages.top.toNav()); await press('left'); await p.waitForTimeout(500); await press('ok'); await p.waitForTimeout(300); await ev(() => openTitle2()); await shot('28-series', 1500);
    ok(await ev(() => Pages.top.more.item.n === 5 && Pages.top.more.lit), 'lit on the episode to go on with');
    await press('up', 'left'); await shot('29-season', 500); await press('down*2'); await shot('30-series-people', 600); await press('back*2');
    // Two copies of one series: the one put in the favourites is the one that comes back.
    await ev(() => { const p = Pages.top.page; p.side.i = p.side.items.findIndex((c) => c.name === 'تركي مترجم'); p.side.draw(); p.fill(); p.split.enter(); p.split.to(p.col); });
    await press('ok'); await p.waitForTimeout(900); ok(await ev(() => Pages.top.t.i === '6002'), 'the subtitled category opens the subtitled copy'); await shot('30b-series-copies', 200);
    await ev(() => { const b = Pages.top.row.all.find((x) => x.id === 'fav'); b.ok(); }); await press('back');
    ok(await ev(() => Library.byKey(Marks.list[0]).i === '6002'), 'and it stays the subtitled one in the favourites'); await p.waitForTimeout(300);
    await ev(() => { const p = Pages.top.page; p.side.i = p.side.items.findIndex((c) => c.name === 'تركي مدبلج'); p.side.draw(); p.fill(); p.split.enter(); p.split.to(p.col); }); await press('ok'); await p.waitForTimeout(600);
    ok(await ev(() => Pages.top.t.i === '6001' && Library.byKey(Marks.list[0]).i === '6002'), 'looking at the dubbed one changes nothing'); await press('back');
    // Channels
    await ev(() => Pages.top.toNav()); await press('left'); await p.waitForTimeout(700); ok(await ev(() => Engine.state === 'none'), 'passing over the channels starts none'); await press('ok'); await shot('31-live', 2500);
    ok(await ev(() => Tuner.playing && !!Tuner.box), 'the channel plays small');
    await press('right', 'down*3'); await shot('32-live-groups', 900); await press('left'); await p.waitForTimeout(1500);
    await press('down*3'); await p.waitForTimeout(1500);
    const before = JSON.stringify(S.hits);
    await press('ok'); await shot('33-channel', 1200);
    ok(JSON.stringify(S.hits) === before && (await ev(() => !Tuner.box)), 'full screen without starting again');
    await press('chup'); await p.waitForTimeout(1200); ok(await ev(() => Pages.top.i === 4), 'channel up'); await press('ok'); await shot('34-channel-list', 400); await press('back');
    S.dead.add((await ev(() => Pages.top.list[5].v[0].i)) + '.ts');
    await press('chup'); await p.waitForTimeout(1300); S.dead.clear(); await p.waitForTimeout(5000); ok(Object.keys(S.hits).some((h) => h.endsWith('m3u8')) && (await ev(() => Tuner.playing)), 'a refusal tries the other way, and comes back by itself');
    await press('back'); await p.waitForTimeout(1500); ok(await top() === 'Shell' && (await ev(() => Tuner.playing && !!Tuner.box && Pages.top.page.lines.i === 5)), 'back to the list, still playing');
    // Favourites, search, account
    await ev(() => Pages.top.toNav()); await press('left', 'ok'); await shot('35-favourites', 700);
    ok(await ev(() => Engine.state === 'none'), 'leaving the channels stops them');
    await ev(() => Pages.top.toNav()); await press('left', 'ok'); await ev(() => Pages.top.page.type('رمل')); await shot('36-search', 900);
    await press('left*7'); await shot('37-search-lit', 400);
    await ev(() => Pages.top.toNav()); await press('left', 'ok'); await shot('38-account', 900);
    // The subscription changes on the computer; the marks came under the new one.
    const next = 'b'.repeat(32);
    for (const x of [...S.marks]) if (x.source_key === src) S.mark(x.kind, x.item, x.data, next);
    S.subs = [{ source_key: next, login: { ...S.subs[0].login } }];
    await ev(async () => { await Cloud.sync(); await App.checkSource(); });
    await p.waitForFunction(() => Pages.top.constructor.name === 'Shell' && Source.key[0] === 'b', null, { timeout: 15000 });
    await p.waitForTimeout(600);
    ok(await ev(() => Pages.top.page.shelves.rows[0].id === 'resume' && Marks.inList.has('movie/حارس الجنوب/1991')), 'a changed subscription arrives alone, with everything kept');
    await p.reload(); await p.waitForFunction(() => window.Pages && Pages.top && Pages.top.constructor.name === 'Shell', null, { timeout: 8000 });
    ok(true, 'opens again from its own memory');
    await press('back*2'); await shot('39-leave', 400);
  } catch (e) { console.log('BAD  stopped:', e.message.split('\n')[0], await ev(async () => JSON.stringify([Trend.at, Trend.movie.length, await Tmdb.trending('movie').then((x) => x.length, (x) => String(x.stack))]))); process.exitCode = 1; await p.screenshot({ path: `${out}/99-stopped.png` }); }
  if (faults.length) { console.log('FAULTS', faults.slice(0, 5)); process.exitCode = 1; }
  await b.close(); S.stop();
})();
