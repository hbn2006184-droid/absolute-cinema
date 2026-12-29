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
  await p.addInitScript((base) => {
    window.AC_PRETEND_TRACKS = [{ id: 1, kind: 'sound', lang: 'eng', code: 'DTS', now: true }, { id: 2, kind: 'sound', lang: 'eng', code: 'AC3' }, { id: 3, kind: 'text', lang: 'eng', code: '' }, { id: 4, kind: 'text', lang: 'ara', code: '' }];
    const open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (m, u, ...r) { return open.call(this, m, u.replace(/^https:\/\/\w+\.supabase\.co\/(?!storage)/, base + '/cloud/').replace(/^https:\/\/\w+\.supabase\.co\/storage/, base + '/none'), ...r); };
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
    await shot('03-home', 1500);
    ok((await ev(() => Pages.top.page.shelves.rows.map((r) => r.id).join())) === 'resume,movies,series,fav', 'four rows on the first page, going on first');
    ok(/قطار الجنوب/.test(await lit()), 'opens on the last thing watched');
    await press('down'); await shot('04-home-movies', 900);
    await press('left*4'); await press('down*2'); await shot('05-home-fav', 900);
    await press('up*3', 'ok');
    await p.waitForFunction(() => Engine.ready, null, { timeout: 8000 });
    await p.waitForTimeout(400);
    let t = await ev(() => Engine.place);
    ok(t > 195 && t < 203, 'one press goes on from the place: ' + t.toFixed(1));
    ok(await ev(() => Pages.top.sound === 2), 'left the DTS sound for one the television plays');
    ok(await ev(() => Pages.top.text === 4 && !Engine.silent), 'Arabic words chosen');
    await ev(() => Engine.on('text', { ms: 60000, text: 'هاي المحطة <i>ما موجودة</i><br>بالخريطة.' }));
    await shot('06-player', 200);
    await p.waitForTimeout(3800); await shot('07-player-quiet', 0);
    t = await ev(() => Engine.place); await press('right*3'); await shot('08-player-jump', 100); await p.waitForTimeout(1200);
    const t2 = await ev(() => Engine.place);
    ok(Math.abs(t2 - t - 31) < 2.5, `three presses moved ${(t2 - t).toFixed(1)} s`);
    await hold('right', 12); await p.waitForTimeout(1200);
    const t3 = await ev(() => Engine.place); ok(t3 - t2 > 200, `holding moved ${(t3 - t2).toFixed(0)} s`);
    await press('ok'); await p.waitForTimeout(300); ok(await ev(() => Engine.paused && document.querySelector('video').paused), 'OK pauses'); await shot('09-player-paused', 200);
    await press('ok'); await p.waitForTimeout(300); ok(await ev(() => !document.querySelector('video').paused), 'OK plays');
    await press('up'); await shot('10-player-buttons', 300);
    await press('ok'); await shot('11-player-words', 300); await press('back');
    ok(await top() === 'FilmPage', 'back closes the list only');
    const at4 = await ev(() => Engine.place);
    await press('back'); ok(await top() === 'FilmPage' && !(await ev(() => Pages.top.up)), 'back hides the controls first');
    await press('back'); await p.waitForTimeout(500); ok(await top() === 'Shell', 'back again leaves');
    await p.waitForTimeout(800);
    const m = S.marks.find((x) => x.kind === 'progress' && x.item === 'movie|1000');
    ok(m && Math.abs(m.data.pos - at4) < 3, 'the place reached the account: ' + (m && m.data.pos));
    // The next episode
    await press('left', 'ok'); await p.waitForFunction(() => Engine.ready, null, { timeout: 8000 });
    ok(await ev(() => Pages.top.e && Pages.top.e.n === 4), 'the waiting episode plays');
    await ev(() => Engine.seek(599)); await p.waitForTimeout(3500);
    ok(await ev(() => Pages.top.e && Pages.top.e.n === 5), 'the one after it follows by itself');
    ok(S.marks.length && (await ev(() => Marks.episodeSeen('series/الجنوب سوق/2024', { s: 1, n: 4 }))), 'the finished one is marked');
    await press('back'); if (await top() === 'FilmPage') await press('back');
    // Films
    await press('back'); if (!(await ev(() => Pages.top.up))) await press('back');
    await press('left', 'ok'); await shot('12-films', 900);
    await press('down*2', 'left*3'); await shot('13-films-row', 900);
    await hold('left', 25); await shot('14-films-held', 900);
    await press('back'); await press('up', 'ok'); await shot('15-categories', 400);
    await press('down*2', 'ok'); await shot('16-category', 900);
    await press('down*2', 'left*2'); await shot('17-category-down', 700);
    await press('up*3', 'ok'); await shot('18-sort', 300); await press('down', 'ok'); await p.waitForTimeout(300);
    ok(await ev(() => { const g = Pages.top.grid.items; return g[0].r >= g[1].r && g[1].r >= g[5].r; }), 'sorted by rating');
    await press('ok'); await shot('19-film', 1200);
    await press('left', 'ok'); await shot('20-film-fav', 300); await press('down'); await shot('21-film-like', 600);
    await press('back*2'); if (await top() === 'CategoryPage') await press('back');
    ok(await top() === 'Shell', 'back at the films');
    // Series
    await ev(() => { while (!Pages.top.up) Pages.top.toNav(); }); await press('left', 'ok'); await p.waitForTimeout(300); await press('ok'); await shot('22-series', 1300);
    ok(await ev(() => Pages.top.eps.item.n === 5 || Pages.top.eps.item.n === 1), 'lit on the episode to go on with');
    await press('up', 'left'); await shot('23-season', 500); await press('back');
    // Channels
    await ev(() => Pages.top.toNav()); await press('left', 'ok'); await shot('24-live', 2500);
    ok(await ev(() => Tuner.playing && !!Tuner.box), 'the channel plays small');
    await press('left*2'); await shot('25-live-group', 2000);
    await press('down*3'); await p.waitForTimeout(1500);
    const before = JSON.stringify(S.hits);
    await press('ok'); await shot('26-channel', 900);
    ok(JSON.stringify(S.hits) === before && (await ev(() => !Tuner.box)), 'full screen without starting again');
    await press('chup'); await p.waitForTimeout(1200); ok(await ev(() => Pages.top.i === 4), 'channel up'); await press('ok'); await shot('27-channel-list', 400); await press('back');
    S.dead.add((await ev(() => Pages.top.list[5].v[0].i)) + '.ts');
    await press('chup'); await p.waitForTimeout(1300); S.dead.clear(); await p.waitForTimeout(5000); ok(Object.keys(S.hits).some((h) => h.endsWith('m3u8')) && (await ev(() => Tuner.playing)), 'a refusal tries the other way, and comes back by itself');
    await press('back'); await p.waitForTimeout(1500); ok(await top() === 'Shell' && (await ev(() => Tuner.playing && !!Tuner.box && Pages.top.page.lines.i === 5)), 'back to the list, still playing');
    // Favourites, search, account
    await ev(() => Pages.top.toNav()); await press('left', 'ok'); await shot('28-favourites', 700);
    ok(await ev(() => Engine.state === 'none'), 'leaving the channels stops them');
    await ev(() => Pages.top.toNav()); await press('left', 'ok'); await press('ok'); await ev(() => Pages.top.page.type('رمل')); await shot('29-search', 900);
    await press('left*7'); await shot('30-search-lit', 400);
    await ev(() => Pages.top.toNav()); await press('left', 'ok'); await shot('31-account', 900);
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
    await press('back'); await press('back'); await shot('32-leave', 400);
  } catch (e) { console.log('BAD  stopped:', e.message.split('\n')[0]); process.exitCode = 1; await p.screenshot({ path: `${out}/99-stopped.png` }); }
  if (faults.length) { console.log('FAULTS', faults.slice(0, 5)); process.exitCode = 1; }
  await b.close(); S.stop();
})();
