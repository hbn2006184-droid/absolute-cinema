// A pretend source and account, to use the television app in a browser. No real names, addresses or logins.
const http = require('http'), fs = require('fs'), path = require('path');
module.exports = function pretend({ app, film, many = 400 }) {
  const cats = (n, names) => names.map((x, i) => ({ category_id: String(n + i), category_name: x }));
  const vod = cats(10, ['أفلام أجنبية', 'أفلام عربية', 'أفلام تركية', 'أفلام هندية', 'أطفال وعائلة', 'أنمي', 'وثائقي', 'أفلام 4K']), ser = cats(50, ['مسلسلات أجنبية', 'مسلسلات عربية', 'مسلسلات تركية']), live = cats(90, ['beIN Sports', 'أخبار', 'أفلام ومسلسلات', 'أطفال']);
  const A = ['قطار', 'حارس', 'رمل', 'سوق', 'صوت', 'ظل', 'ساعة', 'مفتاح', 'طريق', 'باب', 'بحر', 'ليل'], B = ['الجنوب', 'المنارة', 'أحمر', 'الليل', 'البحر', 'النخيل', 'الصفر', 'قديم', 'الرمل', 'الأخير', 'الغريب', 'الشتاء'];
  const now = Math.floor(Date.now() / 1000), name = (i) => `${A[i % 12]} ${B[Math.floor(i / 12) % 12]}${i >= 144 ? ' ' + (Math.floor(i / 144) + 1) : ''}`;
  const port = () => S.port, pic = (i, w) => `http://127.0.0.1:${port()}/pic/${w}/${i}.svg`;
  const S = {
    user: 'viewer', port: 0, marks: [], rev: 0, asked: [], linked: false, hits: {}, dead: new Set(),
    subs: [{ source_key: 'a'.repeat(32), login: { server: '', username: 'u', password: 'p' } }],
  };
  const movies = () => Array.from({ length: many }, (_, i) => ({ name: `${name(i)} (${1990 + (i % 36)})`, stream_id: 1000 + i, stream_icon: i % 17 === 5 ? '' : pic(i, 'p'), rating: ((i * 7) % 60) / 10 + 4, added: String(now - i * 3600), category_id: String(10 + (i % 8)), container_extension: 'mkv' }))
    .concat([{ name: 'قطار الجنوب 4K مترجم (1990)', stream_id: 999001, stream_icon: pic(0, 'p'), rating: 8, added: String(now - 9e6), category_id: '17', container_extension: 'mkv' }]);
  const series = () => Array.from({ length: 60 }, (_, i) => ({ name: `${B[i % 12]} ${A[(i + 3) % 12]}${i > 11 ? ' ' + i : ''}`, series_id: 5000 + i, cover: pic(i + 40, 'p'), rating: 7 + (i % 20) / 10, last_modified: String(now - i * 7200), category_id: String(50 + (i % 3)), releaseDate: '2024-01-01' }));
  const channels = () => Array.from({ length: 80 }, (_, i) => ({ name: i < 40 ? `beIN Sports ${(i >> 1) + 1} ${i % 2 ? 'HD' : 'FHD'}` : `قناة ${i}`, stream_id: 7000 + i, stream_icon: pic(i, 'l'), category_id: String(i < 40 ? 90 : 91 + (i % 3)), added: '1' }));
  const info = (id) => ({ info: { plot: 'سائق قطار برحلته الأخيرة يلكه راكب ما موجود اسمه بالقائمة، ولازم يعرف منو هو قبل ما يوصل للمحطة اللي ما موجودة بالخريطة.', genre: 'غموض, دراما', director: 'سامر كريم', cast: 'علي حسن, نور سعد, كرار جبار', duration_secs: 6480, releasedate: '1990-05-05', rating: 7.8, backdrop_path: [pic(id, 'b')] } });
  const api = (q) => {
    if (q.username !== 'u') return { user_info: { auth: 0 } };
    switch (q.action) {
      case undefined: return { user_info: { auth: 1, status: 'Active', exp_date: String(now + 9e6), max_connections: '1', active_cons: '0' } };
      case 'get_live_categories': return live; case 'get_vod_categories': return vod; case 'get_series_categories': return ser;
      case 'get_live_streams': return channels(); case 'get_vod_streams': return movies(); case 'get_series': return series();
      case 'get_vod_info': return info(+q.vod_id);
      case 'get_series_info': { const ep = {}; for (let s = 1; s <= 3; s++) ep[s] = Array.from({ length: 10 }, (_, i) => ({ id: String(+q.series_id * 100 + s * 20 + i), season: s, episode_num: i + 1, title: `X S0${s} E${i + 1}`, container_extension: 'mkv', info: { duration_secs: 2940, movie_image: pic(i + s * 7, 'b') } })); return { ...info(+q.series_id), episodes: ep }; }
      case 'get_short_epg': return { epg_listings: [{ title: Buffer.from('مباراة مسجلة').toString('base64'), start_timestamp: now - 1800, stop_timestamp: now + 1800 }, { title: Buffer.from('الاستوديو').toString('base64'), start_timestamp: now + 1800, stop_timestamp: now + 5400 }] };
    }
    return [];
  };
  const C = ['#7D4726,#271410,#E3B96F', '#23615F,#0E262C,#AFD8CB', '#473474,#19132E,#CFB8E2', '#53642D,#1A200F,#D6D19B', '#6E2F45,#260F1C,#DFA99B', '#254B6E,#0D1B2A,#BCD0DF'];
  const svg = (kind, i) => { const [a, d, e] = C[i % 6].split(','), [w, h] = kind === 'p' ? [342, 513] : kind === 'l' ? [240, 140] : [1280, 720]; return `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><rect width="100%" height="100%" fill="${kind === 'l' ? 'none' : a}"/><circle cx="${w * .6}" cy="${h * .35}" r="${h * .18}" fill="${e}"/><path d="M0 ${h * .75}Q${w / 2} ${h * .6} ${w} ${h * .75}V${h}H0z" fill="${kind === 'l' ? a : d}"/></svg>`; };
  const session = () => ({ access_token: 'x', refresh_token: 'y', expires_in: 3600, user: { id: S.user, email: 'viewer@example.com' } });
  const server = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://x'), head = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*' };
    const say = (o, code = 200, type = 'application/json') => { res.writeHead(code, { ...head, 'Content-Type': type }); res.end(typeof o === 'string' || Buffer.isBuffer(o) ? o : JSON.stringify(o)); };
    if (req.method === 'OPTIONS') return say('');
    if (u.pathname === '/player_api.php') { const q = Object.fromEntries(u.searchParams); S.asked.push(q.action || 'login'); return say(api(q)); }
    if (u.pathname.startsWith('/pic/')) { const [, , k, i] = u.pathname.split('/'); return say(svg(k, parseInt(i)), 200, 'image/svg+xml'); }
    if (/^\/(movie|series|live)\//.test(u.pathname)) {
      const id = u.pathname.split('/').pop();
      S.hits[id] = (S.hits[id] || 0) + 1;
      if (S.dead.has(id)) return say('', 404);
      const size = fs.statSync(film).size, m = /bytes=(\d+)-(\d*)/.exec(req.headers.range || ''), from = m ? +m[1] : 0, to = m && m[2] ? +m[2] : size - 1;
      res.writeHead(m ? 206 : 200, { ...head, 'Content-Type': 'video/webm', 'Accept-Ranges': 'bytes', 'Content-Length': to - from + 1, ...(m ? { 'Content-Range': `bytes ${from}-${to}/${size}` } : {}) });
      return fs.createReadStream(film, { start: from, end: to }).on('error', () => res.end()).pipe(res);
    }
    if (u.pathname.startsWith('/cloud/')) {
      let body = '';
      req.on('data', (d) => { body += d; }).on('end', () => {
        const b = body ? JSON.parse(body) : {}, p = u.pathname.slice(6);
        if (p.endsWith('/device-link')) return b.action === 'start' ? say({ id: '11111111-2222-4333-8444-555555555555', match_code: '47' }) : say(S.linked ? { status: 'approved', token_hash: 'h' } : { status: 'pending' });
        if (p === '/auth/v1/otp') return say({});
        if (p === '/auth/v1/verify') return b.token && b.token !== '123456' ? say({ error_code: 'otp_expired' }, 403) : say(session());
        if (p === '/auth/v1/token') return say(session());
        if (p.endsWith('/sync_pull')) return say(S.marks.filter((m) => m.rev > b.since).slice(0, b.most));
        if (p.endsWith('/sync_push')) { for (const m of b.items) { const o = S.marks.find((x) => x.source_key === m.source_key && x.kind === m.kind && x.item === m.item); if (o && o.at >= m.at) continue; if (o) S.marks.splice(S.marks.indexOf(o), 1); S.marks.push({ ...m, rev: ++S.rev }); } return say(S.rev); }
        if (p.endsWith('/subscription_list')) return say(S.subs);
        return say(null);
      });
      return;
    }
    const f = path.join(app, u.pathname === '/' ? 'index.html' : u.pathname);
    fs.existsSync(f) ? say(fs.readFileSync(f), 200, { '.html': 'text/html', '.js': 'text/javascript', '.png': 'image/png', '.ttf': 'font/ttf' }[path.extname(f)]) : say('', 404);
  });
  S.mark = (kind, item, data, source = S.subs[0].source_key, at = Date.now() - 1000) => S.marks.push({ source_key: source, kind, item, data, at, deleted: false, rev: ++S.rev });
  S.start = () => new Promise((d) => server.listen(0, '127.0.0.1', () => { S.port = server.address().port; for (const s of S.subs) s.login.server = `http://127.0.0.1:${S.port}`; d(S); }));
  S.stop = () => server.close();
  return S;
};
