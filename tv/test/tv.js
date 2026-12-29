// The player on a pretend television, and how light the pages are with a big source on a slow processor.
// node test/tv.js <built app> <film>
const pretend = require('./pretend'), { chromium } = require('playwright'), fs = require('fs'), path = require('path');
const [app, film] = process.argv.slice(2);
(async () => {
  const S = await pretend({ app, film, many: 45000 }).start();
  const b = await chromium.launch({ executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--no-sandbox'] });
  const p = await b.newPage({ viewport: { width: 1920, height: 1080 } }), faults = [];
  p.on('pageerror', (e) => faults.push(e.message + (e.stack || '').split('\n')[1]));
  await p.addInitScript({ path: path.join(__dirname, 'fake-tv.js') });
  await p.route('https://image.tmdb.org/**', (r) => r.fulfill({ status: 302, headers: { location: r.request().url().replace('https://image.tmdb.org', `http://127.0.0.1:${S.port}`) } }).catch(() => {}));
  await p.addInitScript((base) => {
    const open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (m, u, ...r) { return open.call(this, m, u.replace(/^https:\/\/\w+\.supabase\.co\/(?!storage)/, base + '/cloud/').replace(/^https:\/\/\w+\.supabase\.co\/storage/, base + '/none').replace('https://api.themoviedb.org/3', base + '/tmdb').replace(/^https:\/\/datasets.*/, base + '/imdb'), ...r); };
    window.LONG = [];
    new PerformanceObserver((l) => { for (const e of l.getEntries()) window.LONG.push(Math.round(e.duration)); }).observe({ entryTypes: ['longtask'] });
  }, `http://127.0.0.1:${S.port}`);
  const ok = (v, what) => { console.log((v ? 'ok   ' : 'BAD  ') + what); if (!v) process.exitCode = 1; }, ev = (f, a) => p.evaluate(f, a), wait = (n) => p.waitForTimeout(n), press = async (k, n = 1) => { for (let i = 0; i < n; i++) { await p.keyboard.press(k); await wait(80); } };
  S.linked = true;
  S.mark('progress', 'movie|1000', { grp: 'movie/قطار الجنوب/1990', title: '1000', season: 0, episode: 0, pos: 200, dur: 600, done: 0, at: Date.now() * 1000 });
  const slow = await p.context().newCDPSession(p);
  await slow.send('Emulation.setCPUThrottlingRate', { rate: 6 });
  try {
    const t0 = Date.now();
    await p.goto(`http://127.0.0.1:${S.port}/`);
    await p.waitForFunction(() => window.Pages && Pages.top && Pages.top.constructor.name === 'Shell', null, { timeout: 120000 });
    console.log('first opening, 45,000 films:', ((Date.now() - t0) / 1000).toFixed(1), 's; longest stops', await ev(() => LONG.sort((a, c) => c - a).slice(0, 5).join(' ')), 'ms');
    await wait(3000);
    const t1 = Date.now();
    await p.reload();
    await p.waitForFunction(() => window.Pages && Pages.top && Pages.top.constructor.name === 'Shell', null, { timeout: 60000 });
    console.log('opening after that:', ((Date.now() - t1) / 1000).toFixed(1), 's');
    await wait(3000);
    const moves = async (what, k, n) => {
      const r = await ev(async ([k2, n2]) => {
        const code = { left: 37, right: 39, down: 40, up: 38 }[k2], took = [];
        for (let i = 0; i < n2; i++) { const t = performance.now(); document.dispatchEvent(Object.assign(new Event('keydown'), { keyCode: code, preventDefault() {} })); await new Promise((d) => requestAnimationFrame(() => setTimeout(d, 0))); took.push(performance.now() - t); await new Promise((d) => setTimeout(d, 60)); }
        took.sort((a, c) => a - c);
        return [took[n2 >> 1], took[Math.floor(n2 * 0.9)], took[n2 - 1]].map(Math.round);
      }, [k, n]);
      console.log(what, 'key to picture, middle/slow/slowest:', r.join('/'), 'ms');
      return r;
    };
    await moves('first page across', 'left', 1); await moves('first page down', 'down', 3);
    ok((await moves('films across', 'left', 30))[1] < 120, 'moving stays quick on a processor six times slower');
    await ev(() => Pages.top.toNav()); await press('ArrowLeft'); await press('Enter'); await wait(900);
    await moves('film rows down', 'down', 3); await press('ArrowRight'); await moves('categories down', 'down', 7); await wait(900); await press('ArrowLeft'); await moves('a big category down', 'down', 12);
    await slow.send('Emulation.setCPUThrottlingRate', { rate: 1 });

    // The player
    await ev(() => { while (Pages.top.tab !== 0) Pages.top.go(0); Pages.top.page.shelves.r = 0; Pages.top.page.moved(Pages.top.page.shelves.item, Pages.top.page.shelves.row); Pages.top.page.shelves.draw(); });
    await press('Enter'); await wait(3500);
    ok(await ev(() => webapis.avplay.state === 'PLAYING' && webapis.avplay.pos > 197000), 'starts from the place');
    ok(await ev(() => AVPICK.includes('AUDIO2') && AVPICK.includes('TEXT3') && AVSILENT === false), 'sound without DTS, Arabic words: ' + (await ev(() => AVPICK.join())));
    const a = await ev(() => webapis.avplay.pos);
    await press('ArrowRight', 4); await wait(700); await press('ArrowRight', 2); await wait(600); await press('ArrowLeft', 1); await wait(3500);
    const d = (await ev(() => webapis.avplay.pos)) - a; ok(d > 50000 && d < 60000, `quick moves add up: ${d / 1000} s`);
    await press('Enter'); await wait(200); ok(await ev(() => webapis.avplay.state === 'PAUSED'), 'pauses'); await press('ArrowRight', 1); await wait(1800);
    ok(await ev(() => webapis.avplay.state === 'PAUSED' && Engine.paused), 'moving while paused stays paused'); await press('Enter'); await wait(200); ok(await ev(() => webapis.avplay.state === 'PLAYING'), 'plays');
    await ev(() => { Object.defineProperty(document, 'hidden', { value: true, configurable: true }); document.dispatchEvent(new Event('visibilitychange')); }); await wait(300);
    await ev(() => { Object.defineProperty(document, 'hidden', { value: false, configurable: true }); document.dispatchEvent(new Event('visibilitychange')); }); await wait(600);
    ok(await ev(() => webapis.avplay.state === 'PLAYING'), 'comes back from another app');
    await press('Escape', 2); await wait(300); if (await ev(() => Pages.top.constructor.name === 'FilmPage')) await press('Escape');
    ok(await ev(() => webapis.avplay.state === 'NONE'), 'leaving closes the player');
    await ev(() => { window.AVBAD = () => true; }); await press('Enter'); await wait(4200);
    ok(await ev(() => /صيغة/.test(Pages.top.note.textContent)), 'an unknown format is said in words: ' + (await ev(() => Pages.top.note.textContent)));
    await press('Escape'); await ev(() => { window.AVBAD = null; });
    await ev(() => Pages.top.go(3)); await wait(1700);
    ok(await ev(() => AVRECT === '96,160,684,385' && Tuner.playing), 'channel in the small picture');
    await press('ArrowDown'); await wait(1700); await press('Enter'); await wait(500);
    ok(await ev(() => AVRECT === '0,0,1920,1080'), 'and over the whole screen: ' + (await ev(() => AVRECT)));
    await press('Escape'); await wait(400);
    ok(await ev(() => Pages.top.constructor.name === 'Shell' && AVRECT === '96,160,684,385'), 'and small again');
    ok(await ev(() => AVWRONG.length === 0), 'no call the television would refuse: ' + (await ev(() => [...new Set(AVWRONG)].join(', '))));
    ok(await ev(() => KEYS.includes('ChannelUp') && KEYS.includes('MediaPlayPause')), 'remote keys asked for');
  } catch (e) { console.log('BAD  stopped:', e.message.split('\n')[0]); process.exitCode = 1; await p.screenshot({ path: '/tmp/tv-stopped.png' }); }
  if (faults.length) { console.log('FAULTS', faults.slice(0, 5)); process.exitCode = 1; }
  await b.close(); S.stop();
})();
