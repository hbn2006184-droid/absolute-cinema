// Matches, scores and tables for the app, and which channels carry them.
// Every answer is made once and shared, so ten viewers cost the same as one.
import { createClient } from "npm:@supabase/supabase-js@2";
import { initWasm, Resvg } from "npm:@resvg/resvg-wasm@2.6.2";
import { aliases, flags, leagues, names } from "./names.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const KEY = Deno.env.get("SPORTS_KEY")?.trim() ?? "";
const API = "https://sportapi.ai/api";
const GUIDES = "https://raw.githubusercontent.com/Saudi23723/Unified-MENA-EPG/main/";
const MIN = 60_000, HOUR = 60 * MIN;
type J = Record<string, any>;

// ---- keeping

const busy = new Map<string, Promise<J | null>>();

/** The kept answer while it is young enough, or a new one. An old answer is better than none. */
async function kept(k: string, age: (old: J) => number, make: () => Promise<J | null>): Promise<{ v: J; at: number } | null> {
  const { data } = await db.from("sports_cache").select("v,at").eq("k", k).maybeSingle();
  const at = data ? Date.parse(data.at) : 0;
  if (data && Date.now() - at < age(data.v)) return { v: data.v, at };
  let job = busy.get(k);
  if (!job) {
    job = make().catch((e) => (console.error(k, (e as Error).name), null)).finally(() => busy.delete(k));
    busy.set(k, job);
  }
  const v = await job;
  if (!v) return data ? { v: data.v, at } : null;
  await db.from("sports_cache").upsert({ k, v, at: new Date().toISOString() });
  return { v, at: Date.now() };
}

// ---- the score source: 1000 a day and 7000 a month are free

let spent: { n: number; month: number } | null = null;
async function ask(path: string): Promise<J | null> {
  if (!KEY) return null;
  const { data } = await db.rpc("sports_spend");
  const n = (data as J | null) ?? { day: 0, month: 0 };
  spent = { n: n.day, month: n.month };
  if (n.day > 950 || n.month > 6900) return null;
  const r = await fetch(API + path, { headers: { "X-Api-Key": KEY }, signal: AbortSignal.timeout(15_000) });
  if (!r.ok) { await r.body?.cancel(); return null; }
  return await r.json();
}
/** Reads the count once, when this copy of the server has just started. */
async function count() {
  if (spent) return;
  const today = dayOf(Date.now());
  const { data } = await db.from("sports_spent").select("day,n").gte("day", today.slice(0, 8) + "01");
  const rows = (data ?? []) as { day: string; n: number }[];
  spent = { n: rows.find((r) => r.day === today)?.n ?? 0, month: rows.reduce((a, r) => a + r.n, 0) };
}
/** How long a live score stays good. What is left of the month is shared by its remaining days, and a busy evening may take more than its share. */
export function pace(n: number, month: number, now: Date): number {
  const last = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 0)).getUTCDate();
  const share = (6800 - (month - n)) / (last - now.getUTCDate() + 1);
  const today = Math.min(share * 1.3, 900);
  if (n < today - 400) return 27_000;
  if (n < today) return 55_000;
  return n < today * 1.4 && n < 900 ? 2 * MIN : 10 * MIN;
}
const livePace = () => spent ? pace(spent.n, spent.month, new Date()) : 55_000;

/** How long one day's list stays good, by what is being played in it. */
export function dayAge(list: J[], start: number, now: number, live: number): number {
  const open = list.filter((m) => m.state !== "done" && m.state !== "off");
  if (!open.length) return now > start + 30 * HOUR ? 40 * 24 * HOUR : 6 * HOUR;
  const since = (m: J) => now - Date.parse(m.start);
  const begun = open.filter((m) => m.state !== "soon" || since(m) >= 0);
  // A match the source forgot about, never started or never ended there, is no reason to keep asking.
  const real = begun.filter((m) => since(m) < (m.state === "soon" ? 45 * MIN : 4 * HOUR));
  const next = Math.min(...open.filter((m) => !begun.includes(m)).map((m) => -since(m)), 6 * HOUR);
  if (!real.length) return begun.length ? Math.max(Math.min(next, now > start + 48 * HOUR ? 6 * HOUR : 30 * MIN), 20_000) : Math.max(next, 20_000);
  // Nothing happens in a break.
  if (real.every((m) => m.state === "half")) return Math.max(Math.min(next, 2 * MIN), live);
  return live;
}

// ---- names

export const plain = (s: string) =>
  s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f\u064b-\u065f\u0640]/g, "")
    .replace(/ø/g, "o").replace(/ł/g, "l").replace(/ı/g, "i").replace(/ß/g, "ss").replace(/æ/g, "ae")
    .replace(/[أإآٱ]/g, "ا").replace(/ة/g, "ه").replace(/ى/g, "ي")
    .replace(/[^a-z0-9\u0621-\u064a]+/g, " ").trim();
const dull = new Set(["fc", "cf", "sc", "ac", "afc", "ssc", "sv", "club", "al", "de", "the", "and", "city", "united", "town", "ksa", "uae", "qat", "irn", "fk", "as", "us", "rc", "sk"]);
const words = (s: string) => plain(s).split(" ").filter((w) => w.length > 1 && !dull.has(w));

const exact = new Set([...names.keys()].map(plain));

/** How well a name in the guide fits a team: 0 to 1. */
export function fit(team: string, seen: string): number {
  const p = plain(seen);
  if (plain(team) === p || aliases[p] === team) return 1;
  // The guide wrote another team's name in full.
  if (exact.has(p) || aliases[p]) return 0;
  const ar = names.get(team)?.ar;
  if (ar && /[\u0621-\u064a]/.test(p)) {
    const a = plain(ar), b = p.replace(/^نادي /, "");
    return a === b || a.replace(/^ال/, "") === b.replace(/^ال/, "") ? 1 : 0;
  }
  const a = words(team), b = words(seen);
  if (!a.length || !b.length) return 0;
  const same = a.filter((w) => b.some((x) => x === w || (w.length > 5 && x.length > 5 && (x.startsWith(w) || w.startsWith(x)))));
  if (!same.length) return 0;
  // "Manchester City" is not "Manchester United", though one word is the same.
  const extra = (s: string) => ["city", "united", "town"].find((w) => plain(s).split(" ").includes(w));
  if (extra(team) && extra(seen) && extra(team) !== extra(seen)) return 0;
  return same.length / Math.min(a.length, b.length) * (same.length === Math.max(a.length, b.length) ? 1 : .8);
}

// ---- the channels' guides

interface Show { c: string; from: number; to: number; a: string; b: string; t: string; about: string }
const time = (s: string) => {
  const m = s.match(/^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)\s*([+-]\d{4})?/);
  if (!m) return 0;
  const z = m[7] ?? "+0000";
  return Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]) - (z[0] === "-" ? -1 : 1) * (+z.slice(1, 3) * 60 + +z.slice(3)) * MIN;
};
const clean = (s: string) => s.replace(/<!\[CDATA\[|\]\]>/g, "").replace(/&amp;/g, "&").replace(/&#39;|&apos;/g, "'").replace(/&quot;/g, '"')
  .replace(/[\u200e\u200f\u2066-\u2069]/g, "").replace(/\s+/g, " ").trim();

const beinChannel = (id: string) => {
  if (id === "beIN4K.qa") return "bein:4k";
  const m = id.match(/^beINSports(En|Max|Xtra)?(\d)\.qa$/);
  return m ? `bein:${(m[1] ?? "").toLowerCase()}${m[2]}` : null;
};

export function readGuide(xml: string, channel: (id: string) => string | null): Show[] {
  const out: Show[] = [];
  let at = 0;
  // By hand, a piece at a time: the file is several megabytes.
  while ((at = xml.indexOf("<programme", at)) >= 0) {
    const end = xml.indexOf("</programme>", at);
    if (end < 0) break;
    const live = xml.indexOf("• Live", at);
    if (live < 0) break;
    if (live > end) { at = xml.lastIndexOf("<programme", live); continue; }
    const p = xml.slice(at, end);
    at = end;
    const c = channel(p.match(/channel="([^"]+)"/)?.[1] ?? "");
    if (!c) continue;
    const t = clean(p.match(/<title[^>]*>([\s\S]*?)<\/title>/)?.[1] ?? "").replace(/\s*•\s*Live.*$/, "");
    const from = time(p.match(/start="([^"]+)"/)?.[1] ?? ""), to = time(p.match(/stop="([^"]+)"/)?.[1] ?? "");
    // "الجندل - العلا + الطائي - الجيل" are two matches on one channel.
    const parts = c.startsWith("thmanyah") ? t.split(" + ") : [t];
    for (const one of parts) {
      const m = c.startsWith("thmanyah") ? one.match(/^(.+?)\s+-\s+(.+)$/) : one.match(/^(.+?)\s+(?:vs?\.?|at|@)\s+(.+?)(?:\s+-\s+(.*))?$/i);
      if (m) out.push({ c, from, to, a: m[1].trim(), b: m[2].trim(), t: one, about: m[3] ?? "" });
    }
  }
  return out;
}

async function guide(): Promise<Show[]> {
  const got = await kept("guide", () => 2 * HOUR, async () => {
    const get = async (f: string) => {
      const r = await fetch(GUIDES + f, { signal: AbortSignal.timeout(25_000) });
      if (!r.ok) throw new Error(f);
      return await r.text();
    };
    const [bein, thm] = await Promise.allSettled([get("bein_sports_qatar_epg.xml"), get("thmanyah_epg.xml")]);
    if (bein.status !== "fulfilled") return null;
    const shows = [
      ...readGuide(bein.value, beinChannel),
      ...(thm.status === "fulfilled"
        ? readGuide(thm.value, (id) => id === "ThmanyahGuide" ? "thmanyah:any" : id.match(/^Thmanyah(\d)\.sa$/)?.[1]?.replace(/^/, "thmanyah:") ?? null)
        : []),
    ];
    return shows.length ? { shows } : null;
  });
  return got?.v.shows ?? [];
}

const rank = (c: string) => c === "bein:4k" ? 1 : /^bein:\d/.test(c) ? 0 : /^bein:max/.test(c) ? 0 : /^thmanyah:\d/.test(c) ? 0 : /^bein:xtra/.test(c) ? 2 : c === "thmanyah:any" ? 3 : 4;
export function channelsFor(home: string, away: string, start: number, shows: Show[]): string[] {
  const found = new Set<string>();
  for (const s of shows) {
    // On the air around kick-off, with some room for the studio before it.
    if (s.from > start + 20 * MIN || s.to < start + 20 * MIN || s.from < start - 3 * HOUR) continue;
    const straight = Math.min(fit(home, s.a), fit(away, s.b)), turned = Math.min(fit(home, s.b), fit(away, s.a));
    if (Math.max(straight, turned) >= .5) found.add(s.c);
  }
  if ([...found].some((c) => /^thmanyah:\d/.test(c))) found.delete("thmanyah:any");
  return [...found].sort((a, b) => rank(a) - rank(b) || a.localeCompare(b));
}

// ---- days

const side = (name: string, id: string, logo: boolean) => {
  const n = names.get(name);
  return { id, name: n?.ar ?? name, en: name, color: n?.color, logo: logo || !!flags[name] };
};
const iso = (t: number) => new Date(t).toISOString();
const dayOf = (t: number) => iso(t).slice(0, 10);

function football(x: J): J | null {
  const l = leagues[`s${x.league_id}`];
  if (!l) return null;
  // Friendlies hold clubs too; only countries we know belong here.
  if (l.nation && !(names.has(x.home_team) || names.has(x.away_team))) return null;
  const s = String(x.status ?? "");
  const state = /^(FT|AET|PENS?|AP|Finished|Awarded)$/i.test(s) ? "done"
    : /postpon|cancel|abandon|suspend/i.test(s) ? "off"
    : /^HT$/i.test(s) ? "half"
    : /sched|^NS$|TBD|not started/i.test(s) ? "soon" : "live";
  return {
    id: `s${x.id}`, sport: "football", league: `s${x.league_id}`, start: x.kickoff_utc, state,
    minute: x.minute == null ? null : String(x.minute), extra: /AET|PENS?|AP/i.test(s) ? s : undefined,
    home: side(x.home_team, `s${x.home_id}`, !!x.home_logo), away: side(x.away_team, `s${x.away_id}`, !!x.away_logo),
    hs: x.home_score, as: x.away_score, ph: x.penalty_home ?? undefined, pa: x.penalty_away ?? undefined,
  };
}

function basketball(x: J): J | null {
  if (x.league?.slug !== "nba") return null;
  const s = String(x.status ?? "");
  const state = x.live ? "live" : /^(FT|Final|AOT|OT)/i.test(s) ? "done" : /postpon|cancel/i.test(s) ? "off" : x.home?.score != null && x.period > 0 ? "live" : "soon";
  return {
    id: `b${x.id}`, sport: "basketball", league: "bnba", start: x.start, state,
    minute: state === "live" ? x.clock ?? null : null, period: x.period ?? null,
    home: side(x.home.name, `b${x.home.id}`, true), away: side(x.away.name, `b${x.away.id}`, true),
    hs: x.home.score, as: x.away.score, periods: x.home.periods?.length ? [x.home.periods, x.away.periods] : undefined,
  };
}

/** Tennis has no free live score, so it comes from the guide alone: who plays, when, and on which channel. */
const cups: [RegExp, string][] = [
  [/australian open/i, "أستراليا المفتوحة"], [/roland|french open/i, "رولان غاروس"], [/wimbledon/i, "ويمبلدون"], [/us open/i, "أمريكا المفتوحة"],
  [/atp finals/i, "نهائيات ATP"], [/wta finals/i, "نهائيات WTA"], [/davis cup/i, "كأس ديفيز"], [/united cup/i, "كأس الأمم للتنس"],
  [/masters 1000|wta 1000|indian wells|miami open|monte.?carlo|madrid open|italian open|rome|cincinnati|canad|shanghai|paris masters/i, "ماسترز 1000"],
];
function tennis(shows: Show[]): J[] {
  const out = new Map<string, J>();
  for (const s of shows) {
    if (!s.c.startsWith("bein") || /soccer|football|premier league|la ?liga|nba|nfl|padel|fip|mma|golf|handball|volley/i.test(s.t)) continue;
    const cup = cups.find(([r]) => r.test(s.t));
    if (!cup || !/tennis|singles|round|final|day|atp|wta|open|cup/i.test(s.t)) continue;
    const who = (n: string) => n.replace(/\s*\([^)]*\)/g, "").trim();
    if (/[/]|double/i.test(s.a + s.b + s.about)) continue;
    const k = [who(s.a), who(s.b)].map(plain).sort().join("/") + dayOf(s.from);
    const old = out.get(k);
    if (old) { if (!old.channels.includes(s.c)) old.channels.push(s.c); continue; }
    const now = Date.now();
    const flag = (n: string) => n.match(/\(([A-Z]{3})\)/)?.[1];
    out.set(k, {
      id: `t${plain(s.a + s.b).replaceAll(" ", "")}${s.from / MIN}`, sport: "tennis", league: "tennis", cup: cup[1], start: iso(s.from), end: iso(s.to),
      state: now < s.from ? "soon" : now < s.to ? "live" : "done", minute: null,
      home: { id: `t${plain(who(s.a))}`, name: who(s.a), en: who(s.a), logo: false, country: flag(s.a) },
      away: { id: `t${plain(who(s.b))}`, name: who(s.b), en: who(s.b), logo: false, country: flag(s.b) },
      hs: null, as: null, channels: [s.c],
    });
  }
  return [...out.values()];
}

/** One day of the source, by its own clock. Asked again only as often as something can change. */
async function sourceDay(kind: "s" | "b", day: string): Promise<{ list: J[]; at: number }> {
  const start = Date.parse(`${day}T00:00:00Z`);
  await count();
  const got = await kept(`day:${kind}:${day}`, (old) => dayAge(old.list, start, Date.now(), livePace()), async () => {
    const j = await ask(kind === "s" ? `/fixtures/date/${day}` : `/basketball/games/date/${day}`);
    if (!Array.isArray(j?.data)) return null;
    return { list: j.data.map(kind === "s" ? football : basketball).filter(Boolean) };
  });
  return { list: got?.v.list ?? [], at: got?.at ?? 0 };
}

async function day(date: string, offset: number) {
  const from = Date.parse(`${date}T00:00:00Z`) - offset * MIN, to = from + 24 * HOUR;
  const days = [...new Set([dayOf(from), dayOf(to - 1)])];
  const shows = await guide().catch(() => [] as Show[]);
  const parts = await Promise.all(days.flatMap((d) => [sourceDay("s", d), sourceDay("b", d)]));
  const all = new Map<string, J>();
  for (const m of parts.flatMap((p) => p.list)) {
    const t = Date.parse(m.start);
    if (t >= from && t < to) all.set(m.id, { ...m, channels: channelsFor(m.home.en, m.away.en, t, shows) });
  }
  for (const m of tennis(shows)) {
    const t = Date.parse(m.start);
    if (t >= from && t < to) all.set(m.id, m);
  }
  const list = [...all.values()].sort((a, b) =>
    Date.parse(a.start) - Date.parse(b.start) || (leagues[a.league]?.order ?? 30) - (leagues[b.league]?.order ?? 30) || a.id.localeCompare(b.id));
  const used = new Set(list.map((m) => m.league));
  const live = parts.filter((p) => p.list.some((m) => m.state === "live" || m.state === "half"));
  return {
    ready: true, day: date, now: iso(Date.now()), checked: live.length ? iso(Math.min(...live.map((p) => p.at))) : null,
    leagues: Object.fromEntries([...used].map((l) => [l, l === "tennis" ? { name: "التنس", order: 21 } : { name: leagues[l].ar, order: leagues[l].order, table: !!leagues[l].table }])),
    matches: list,
  };
}

// ---- one match, one table

/** The score and state of a match in the kept lists, as one word. */
async function scoreOf(id: string): Promise<string | null> {
  const days = [0, -1].map((d) => `day:s:${dayOf(Date.now() + d * 24 * HOUR)}`);
  const { data } = await db.from("sports_cache").select("v").in("k", days);
  const m = (data ?? []).flatMap((r) => r.v.list as J[]).find((x) => x.id === id);
  return m ? `${m.state === "half" ? "live" : m.state} ${m.hs}-${m.as} ${m.ph ?? ""}-${m.pa ?? ""}` : null;
}

async function match(id: string) {
  const n = id.slice(1);
  if (id[0] !== "s") return { id, events: [] };
  await count();
  // The day's list already knows the score, so the details are asked for again when it changes, and now and then for the cards.
  const said = await scoreOf(id);
  const got = await kept(`match:${id}`, (old) => old.done ? 30 * 24 * HOUR
    : said && old.score !== said ? 20_000 : said ? Math.max(5 * MIN, livePace()) : livePace(), async () => {
    const f = (await ask(`/fixtures/${n}`))?.fixture;
    if (!f) return null;
    const kinds: Record<string, string> = { goal: "goal", own_goal: "own", penalty: "pen", penalty_goal: "pen", missed_penalty: "miss", yellow_card: "yellow", red_card: "red", second_yellow: "red", yellow_red_card: "red", substitution: "sub" };
    const all = (f.events ?? []) as J[];
    return {
      id, score: said, done: football(f)?.state === "done", stadium: f.home_stadium ?? null,
      events: all.filter((e) => kinds[e.event_type]).map((e) => ({
        kind: /own/i.test(e.extra_info ?? "") ? "own" : /penalt/i.test(e.extra_info ?? "") && e.event_type === "goal" ? "pen" : kinds[e.event_type],
        minute: String(e.minute ?? "").replace("'", ""), side: e.team_side, player: e.player_name ?? "", other: e.event_type === "substitution" ? e.extra_info ?? "" : undefined,
      })),
    };
  });
  return got?.v ?? { id, events: [] };
}

async function table(id: string) {
  const l = leagues[id];
  if (!l?.table) return null;
  const got = await kept(`table:${id}`, () => 3 * HOUR, async () => {
    if (id === "bnba") {
      const j = await ask("/basketball/standings/nba");
      if (!Array.isArray(j?.data)) return null;
      const conf: Record<string, string> = { "Eastern Conference": "المنطقة الشرقية", "Western Conference": "المنطقة الغربية" };
      return { groups: j.data.map((g: J) => ({ name: conf[g.group] ?? g.group, rows: g.table.map((r: J) => ({ pos: r.position, team: side(r.team.name, `b${r.team.id}`, true), played: r.played, won: r.won, lost: r.lost, points: Math.round((r.win_pct ?? 0) * 1000) / 10 })) })) };
    }
    const j = await ask(`/standings/${id.slice(1)}`);
    if (!Array.isArray(j?.data)) return null;
    const groups = new Map<string, J[]>();
    for (const r of j.data) {
      const g = String(r.group ?? "").replace("League ", "المستوى ").replace(/,? ?Group /, " المجموعة ").trim();
      groups.set(g, [...(groups.get(g) ?? []), { pos: r.position, team: side(r.team.name, `s${r.team.id}`, !!r.team.logo), played: r.played, won: r.won, draw: r.draw, lost: r.lost, diff: r.goal_difference, points: r.points }]);
    }
    return { season: j.season ?? null, groups: [...groups].map(([name, rows]) => ({ name, rows })) };
  });
  return got ? { id, name: l.ar, ...got.v } : null;
}

// ---- crests: fetched once, then served from our own store

/** Many crests are drawings, which the app can't show, so they are turned into pictures here. */
let pen: Promise<void> | null = null;
async function drawn(svg: Uint8Array): Promise<Uint8Array | null> {
  pen ??= fetch("https://cdn.jsdelivr.net/npm/@resvg/resvg-wasm@2.6.2/index_bg.wasm").then((r) => initWasm(r)).catch((e) => { pen = null; throw e; });
  await pen;
  const text = new TextDecoder().decode(svg);
  const wide = Number(text.match(/<svg[^>]*\swidth="([\d.]+)/)?.[1] ?? 1), high = Number(text.match(/<svg[^>]*\sheight="([\d.]+)/)?.[1] ?? 1);
  const r = new Resvg(text, { fitTo: { mode: high > wide ? "height" : "width", value: 320 }, font: { loadSystemFonts: false } });
  const png = r.render().asPng();
  r.free();
  return png;
}

/** The name of a team seen in a list or a table. */
async function nameOf(id: string): Promise<string | null> {
  const { data } = await db.rpc("sports_name", { team: id });
  return typeof data === "string" ? data : null;
}

async function logo(id: string): Promise<Response> {
  if (!/^[sb]\d{1,9}$/.test(id)) return new Response(null, { status: 404 });
  const file = `${id}.img`;
  const open = db.storage.from("crests").getPublicUrl(file).data.publicUrl;
  const go = () => new Response(null, { status: 302, headers: { Location: open, "Cache-Control": "public, max-age=604800" } });
  const { data } = await db.from("sports_cache").select("v").eq("k", `logo:${id}`).maybeSingle();
  if (data) return data.v.ok ? go() : new Response(null, { status: 404, headers: { "Cache-Control": "public, max-age=86400" } });
  if (!KEY) return new Response(null, { status: 404 });
  // Only teams seen in a list or a table may be asked for, so nobody can use up the share with made-up numbers.
  const known = await nameOf(id);
  if (!known) return new Response(null, { status: 404 });
  // Countries have their flags.
  const flag = flags[known];
  if (!flag) await db.rpc("sports_spend");
  const r = await fetch(flag ? `https://flagcdn.com/w320/${flag}.png` : `${API}${id[0] === "b" ? "/basketball" : ""}/teams/${id.slice(1)}/logo`,
    { headers: flag ? {} : { "X-Api-Key": KEY }, signal: AbortSignal.timeout(15_000) });
  let type = r.headers.get("content-type") ?? "";
  let body = r.ok && /^image\/(png|jpe?g|webp|svg)/.test(type) ? new Uint8Array(await r.arrayBuffer()) : null;
  if (body && type.startsWith("image/svg")) {
    body = await drawn(body).catch((e) => (console.error("drawing", id, String(e).slice(0, 80)), null));
    type = "image/png";
  }
  const ok = !!body && body.length < 600_000 && !(await db.storage.from("crests").upload(file, body, { contentType: type, upsert: true, cacheControl: "604800" })).error;
  if (r.ok || r.status === 404) await db.from("sports_cache").upsert({ k: `logo:${id}`, v: { ok, type } });
  return ok ? go() : new Response(null, { status: 404 });
}

// ---- the door

const json = (v: unknown, secs = 20) =>
  Response.json(v ?? { ready: false }, { status: v ? 200 : 404, headers: { "Cache-Control": `public, max-age=${secs}` } });

if (import.meta.main) {
  Deno.serve(async (req) => {
    const q = new URL(req.url).searchParams;
    try {
      if (q.has("logo")) return await logo(q.get("logo")!);
      if (q.has("table")) return json(await table(q.get("table")!), 600);
      if (q.has("match")) {
        const id = q.get("match")!;
        if (!/^[sbt][a-z0-9]{1,80}$/.test(id)) return json(null);
        if (id[0] === "s" && !(await db.rpc("sports_knows", { team: id })).data) return json(null);
        return json(await match(id));
      }
      const date = q.get("day") ?? dayOf(Date.now() + 3 * HOUR);
      const offset = Math.max(-720, Math.min(840, Number(q.get("offset") ?? 180) || 0));
      const far = Math.abs(Date.parse(`${date}T12:00:00Z`) - Date.now());
      if (!/^\d{4}-\d\d-\d\d$/.test(date) || !(far < 15 * 24 * HOUR)) return json(null);
      return json(await day(date, offset));
    } catch (e) {
      console.error((e as Error).name, (e as Error).message?.replaceAll(KEY || "\0", ""));
      return Response.json({ ready: false }, { status: 500 });
    }
  });
}
