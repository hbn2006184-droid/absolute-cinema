// Reading the source's lists. Runs in a worker so the pages stay smooth, and has to stand alone for that.
// The names and keys must come out exactly as in lib/data/grouping.dart, since marks are shared by them;
// test/names.sh compares the two.
const makeWork = function () {
  const tokens = /(?<![a-z0-9])(4k|uhd|2160p|fhd|1080p|hd|720p|sd|576p|480p|hevc|h\.?26[45])(?![a-z0-9])/gi;
  const noise = /[\s|\[\](){}:_\-.,/\\]+/g;
  const styled = [['ᵁᴴᴰ', ' UHD'], ['ᶠᴴᴰ', ' FHD'], ['ᴴᴰ', ' HD'], ['ˢᴰ', ' SD'], ['⁴ᴷ', ' 4K']];
  // Dart lowers these two letters one for one; a browser does not.
  const lower = (s) => s.replace(/İ/g, 'i').replace(/Σ/g, 'σ').toLowerCase();
  const plain = (s) => {
    for (const [k, v] of styled) if (s.includes(k)) s = s.split(k).join(v);
    return s;
  };
  // 0 SD, 1 plain, 2 HD, 3 FHD, 4 4K
  const qualityOf = (name) => {
    let best = -1;
    for (const m of plain(name).match(tokens) || []) {
      const t = m.toLowerCase();
      const q = t === '4k' || t === 'uhd' || t === '2160p' ? 4 : t === 'fhd' || t === '1080p' ? 3 : t === 'hd' || t === '720p' ? 2
        : t === 'sd' || t === '576p' || t === '480p' ? 0 : -1;
      if (q > best) best = q;
    }
    return best < 0 ? 1 : best;
  };
  const displayName = (name) => {
    const s = plain(name).replace(tokens, ' ').replace(/\(\s*\)|\[\s*\]/g, ' ').replace(/\s+/g, ' ').replace(/^[\s|:\-]+|[\s|:\-]+$/g, '');
    return s === '' ? name.trim() : s;
  };
  const normalize = (s) => lower(displayName(s)).replace(noise, ' ').trim();
  const yearIn = /[\(\[]?\b(19[2-9]\d|20[0-4]\d)\b[\)\]]?/g;
  const prefix = /^[A-Z]{2,4}\s*[-|:]\s*/;
  const versionWords = /مترجمة|مترجم|مدبلجة|مدبلج|\b(multi|dubbed|subbed|dual audio|bluray|web-?dl|webrip|x26[45])\b/gi;
  const cleanTitle = (raw) => {
    let s = displayName(raw.trim().replace(prefix, '')).replace(versionWords, ' '), year = null, last = null;
    for (const m of s.matchAll(yearIn)) last = m;
    if (last) {
      const cut = (by) => s.slice(0, last.index) + by + s.slice(last.index + last[0].length);
      if (cut('').replace(noise, '') !== '') {
        year = +last[1];
        s = cut(' ');
      }
    }
    s = s.replace(/\(\s*\)|\[\s*\]/g, ' ').replace(/\s+/g, ' ').replace(/^[\s|:\-]+|[\s|:\-]+$/g, '');
    return [s === '' ? raw.trim() : s, year];
  };
  const titleKey = (kind, name, year) => `${kind}/${normalize(name)}/${year == null ? '' : year}`;
  const loose = (s) => lower(s).replace(/[\u064B-\u0652\u0640]/g, '').replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه')
    .replace(/ى/g, 'ي').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي').replace(/گ/g, 'ك').replace(/چ/g, 'ج').replace(/پ/g, 'ب');

  const str = (v) => (v == null ? '' : String(v).trim());
  const int = (v) => (/^[+-]?\d+$/.test(str(v)) ? parseInt(str(v), 10) : null);
  const num = (v) => { const n = parseFloat(str(v)); return isFinite(n) ? n : 0; };
  const url = (v) => (str(v).startsWith('http') ? str(v) : '');
  const rows = (text) => {
    const j = JSON.parse(text);
    return (Array.isArray(j) ? j : j && typeof j === 'object' ? Object.values(j) : []).filter((r) => r && typeof r === 'object' && !Array.isArray(r));
  };
  const categories = (text) => rows(text).filter((r) => str(r.category_id) !== '').map((r) => ({ id: str(r.category_id), name: str(r.category_name) }));

  /** A film or series: k key, i id, n name, w raw name when different, p poster, r rating, y year, c category, a added, t TMDB, e ending. */
  const title = (kind, r) => {
    const movie = kind === 'movie', raw = str(r.name) || str(r.title);
    const [name, inName] = cleanTitle(raw);
    const date = str(r.releaseDate) || str(r.release_date);
    const year = inName != null ? inName : int(r.year) != null ? int(r.year) : date.length >= 4 ? int(date.slice(0, 4)) : null;
    const tmdb = int(r.tmdb) != null ? int(r.tmdb) : int(r.tmdb_id);
    const t = { k: titleKey(kind, name, year), i: str(movie ? r.stream_id : r.series_id), n: name, p: url(movie ? r.stream_icon : r.cover),
      r: num(r.rating), y: year, c: str(r.category_id), a: int(movie ? r.added : r.last_modified) || 0 };
    if (raw !== name) t.w = raw;
    if (tmdb) t.t = tmdb;
    const ext = str(r.container_extension);
    if (movie && ext && ext !== 'mp4') t.e = ext;
    return t;
  };
  const titles = (kind, text) => rows(text).map((r) => title(kind, r)).filter((t) => t.i !== '' && t.n !== '');

  /** Channels joined by name, best quality first: k key, n name, l logo, v variants. */
  const channels = (text, cats, clean, merge) => {
    const catKeys = new Map(cats.map((c) => [c.id, normalize(c.name)])), map = new Map();
    for (const r of rows(text)) {
      const id = str(r.stream_id), name = str(r.name), cat = str(r.category_id);
      if (!id || !name) continue;
      const key = `${catKeys.has(cat) ? catKeys.get(cat) : cat}/${normalize(name)}${merge ? '' : '#' + id}`;
      const v = { i: id, c: cat, q: qualityOf(name), n: name, l: url(r.stream_icon) };
      map.has(key) ? map.get(key).push(v) : map.set(key, [v]);
    }
    const out = [];
    for (const [k, v] of map) {
      const raw = v[0].n, logo = (v.find((x) => x.l) || { l: '' }).l;
      const short = displayName(raw).replace(prefix, '').trim();
      out.push({ k, n: !clean ? raw.trim() : short || displayName(raw), l: logo,
        v: v.map((x, at) => [x, at]).sort((a, b) => b[0].q - a[0].q || a[1] - b[1]).map(([x]) => ({ i: x.i, c: x.c, q: x.q })) });
    }
    return out;
  };

  const read = (job) => {
    const decode = (b) => (typeof b === 'string' ? b : new TextDecoder().decode(b));
    const cats = categories(decode(job.cats));
    const list = job.kind === 'live' ? channels(decode(job.list), cats, job.clean, job.merge) : titles(job.kind, decode(job.list));
    return { cats, list };
  };
  return { qualityOf, displayName, normalize, cleanTitle, titleKey, loose, channels, titles, categories, read, str, int, num, url };
};
const Work = makeWork();

/** Reads a list away from the page. Falls back to doing it here where a worker can't start. */
const readAway = (job) => new Promise((done, fail) => {
  let w;
  try {
    const code = `const W=(${makeWork})();onmessage=(e)=>{try{const r=W.read(e.data);postMessage({cats:r.cats});
for(let i=0;i<r.list.length;i+=3000)postMessage({part:r.list.slice(i,i+3000)});postMessage({end:1})}catch(x){postMessage({bad:1})}}`;
    w = new Worker(URL.createObjectURL(new Blob([code], { type: 'text/javascript' })));
  } catch (_) {
    try { return done(Work.read(job)); } catch (e) { return fail(new Problem('badReply')); }
  }
  let cats = [];
  const list = [];
  w.onmessage = ({ data }) => {
    if (data.cats) cats = data.cats;
    else if (data.part) for (const x of data.part) list.push(x);
    else { w.terminate(); data.end ? done({ cats, list }) : fail(new Problem('badReply')); }
  };
  w.onerror = () => { w.terminate(); try { done(Work.read(job)); } catch (_) { fail(new Problem('badReply')); } };
  w.postMessage(job);
});
