// A newer copy fetched from the server takes over at the next opening, and one that breaks is dropped.
const { chromium } = require('playwright'), http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const app = process.argv[2];
(async () => {
  let give = null;
  const s = http.createServer((q, r) => { const f = path.join(app, q.url === '/' ? 'index.html' : q.url.split('?')[0]); fs.existsSync(f) ? (r.writeHead(200, { 'Content-Type': f.endsWith('.js') ? 'text/javascript' : 'text/html' }), r.end(fs.readFileSync(f))) : (r.writeHead(404), r.end()); });
  await new Promise((d) => s.listen(0, d));
  const b = await chromium.launch({ executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--no-sandbox'] }), c = await b.newContext(), p = await c.newPage();
  await c.route(/supabase\.co/, (r) => { const u = r.request().url(), h = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' };
    if (!give || !u.includes('/storage/')) return r.fulfill({ status: 404, headers: h, body: '{}' });
    return r.fulfill({ headers: h, body: u.includes('latest-tv') ? JSON.stringify({ version: give.v, file: 'x.js', sha256: give.sha || crypto.createHash('sha256').update(give.code).digest('hex') }) : give.code }); });
  const code = fs.readFileSync(path.join(app, 'app.js'), 'utf8'), url = `http://127.0.0.1:${s.address().port}/`;
  const which = () => p.evaluate(() => window.NEW || 'shipped'), ok = (v, w) => { console.log((v ? 'ok   ' : 'BAD  ') + w); if (!v) process.exitCode = 1; };
  give = { v: '90.0.9', code: 'window.NEW="altered";' + code, sha: '0'.repeat(64) };
  await p.goto(url); await p.waitForTimeout(17000); await p.reload(); await p.waitForTimeout(1500); ok(await which() === 'shipped', 'an altered file is not used');
  give = { v: '90.0.9', code: 'window.NEW="90.0.9 عربي";' + code };
  await p.waitForTimeout(16500); await p.reload(); await p.waitForTimeout(1500); ok(await which() === '90.0.9 عربي' && (await p.evaluate(() => !!document.querySelector('canvas') || !!document.querySelector('.page'))), 'a newer one opens next time');
  give = { v: '90.1.0', code: 'window.NEW="broken";throw 1' };
  await p.waitForTimeout(21000); await p.reload(); await p.waitForTimeout(1500); ok(await which() === 'broken', 'a broken one got in (for the trial)');
  await p.reload(); await p.waitForTimeout(1500); ok(await which() === 'shipped', 'and the next opening goes back to the installed copy');
  await b.close(); s.close();
})();
