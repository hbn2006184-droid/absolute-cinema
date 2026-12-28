"""Stands beside the emulator: a small source of films and series, and the hands that press what is outside the app."""
import json, os, re, subprocess, sys, time, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse
ME = 'com.hbn.absolute_cinema'
OUT = 'phone'; os.makedirs(OUT, exist_ok=True)
state = {'episodes': 4, 'asked': 0, 'came': False, 'phase': '1', 'bad': False}

def adb(*a, out=False):
    r = subprocess.run(['adb', *a], capture_output=True, timeout=60)
    return r.stdout if out else r.stdout.decode(errors='replace') + r.stderr.decode(errors='replace')
def shell(c): return adb('shell', c)
def shot(name):
    with open(f'{OUT}/{name}.png', 'wb') as f: f.write(adb('exec-out', 'screencap', '-p', out=True))
def press(words, wait=12):
    """Presses something Android itself shows."""
    end = time.time() + wait
    while time.time() < end:
        shell('uiautomator dump /sdcard/w.xml'); x = shell('cat /sdcard/w.xml')
        for w in words:
            m = re.search(r'text="' + re.escape(w) + r'"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x, re.I)
            if m:
                a, b, c, d = map(int, m.groups()); shell(f'input tap {(a+c)//2} {(b+d)//2}'); return True
        time.sleep(1)
    return False
def expect(ok, what):
    print(('::notice::' if ok else '::error::Not so: ') + what, flush=True)
    if not ok: state['bad'] = True

rows = {
    'get_live_categories': [{'category_id': '1', 'category_name': 'عامة'}],
    'get_live_streams': [{'stream_id': i, 'name': f'قناة {i} HD', 'category_id': '1', 'added': '1700000000'} for i in range(1, 9)]
        + [{'stream_id': 20 + i, 'name': f'AR: beIN SPORTS {i} FHD', 'category_id': '1', 'added': '1700000000'} for i in range(1, 10)]
        + [{'stream_id': 40 + i, 'name': f'Thmanyah {i} HD', 'category_id': '1', 'added': '1700000000'} for i in range(1, 4)],
    'get_vod_categories': [{'category_id': '2', 'category_name': 'أفلام تجريبية'}],
    'get_vod_streams': [{'stream_id': 100 + i, 'name': f'فلم تجريبي {i} (2025)', 'category_id': '2', 'added': '1700000000', 'container_extension': 'mp4', 'rating': '7'} for i in range(1, 9)],
    'get_series_categories': [{'category_id': '3', 'category_name': 'مسلسلات تجريبية'}],
    'get_series': [{'series_id': 200 + i, 'name': f'مسلسل تجريبي {i} (2025)', 'category_id': '3', 'last_modified': '1700000000', 'rating': '8'} for i in range(1, 7)],
}
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def say(self, body, kind='application/json', code=200, extra={}):
        self.send_response(code); self.send_header('Content-Type', kind); self.send_header('Content-Length', str(len(body)))
        for k, v in extra.items(): self.send_header(k, v)
        self.end_headers()
        try: self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError): pass
    def file(self, path, kind):
        data = open(path, 'rb').read(); m = re.match(r'bytes=(\d+)-(\d*)', self.headers.get('Range', ''))
        if not m: return self.say(data, kind, extra={'Accept-Ranges': 'bytes'})
        a = int(m[1]); b = int(m[2] or len(data) - 1)
        self.say(data[a:b + 1], kind, 206, {'Accept-Ranges': 'bytes', 'Content-Range': f'bytes {a}-{b}/{len(data)}'})
    def do_GET(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if u.path == '/player_api.php':
            a = q.get('action')
            if a is None: r = {'user_info': {'auth': 1, 'status': 'Active', 'max_connections': '2', 'active_cons': '0', 'exp_date': '1893456000'}}
            elif a == 'get_series_info':
                state['asked'] += 1
                r = {'info': {'plot': 'قصة للفحص'}, 'episodes': {'1': [{'id': str(900 + n), 'season': 1, 'episode_num': n, 'title': f'حلقة {n}', 'container_extension': 'mp4'} for n in range(1, state['episodes'] + 1)]}}
            elif a == 'get_vod_info': r = {'info': {'plot': 'قصة للفحص'}}
            else: r = rows.get(a, [])
            return self.say(json.dumps(r).encode())
        if re.match(r'/(movie|series|live)/', u.path): return self.file('film.ts' if '/live/' in u.path else 'film.mp4', 'video/mp4')
        if u.path == '/app.apk': return self.file(sys.argv[1], 'application/octet-stream')
        if u.path == '/shot': shot(q['name'])
        elif u.path == '/press': return self.say(json.dumps(press(q['any'].split('|'))).encode())
        elif u.path == '/shell': return self.say(shell(q['c']).encode())
        elif u.path == '/expect': expect(q['ok'] == 'true', q['what'])
        elif u.path == '/phase':
            state['came'] = True
            return self.say(state['phase'].encode())
        elif u.path == '/go': state['phase'] = q['to']
        else: return self.say(b'{}', code=404)
        self.say(b'ok')

threading.Thread(target=ThreadingHTTPServer(('0.0.0.0', 8099), H).serve_forever, daemon=True).start()
def until(phase, most):
    end = time.time() + most
    while time.time() < end and state['phase'] != phase: time.sleep(1)
    return state['phase'] == phase

try:
    logs = subprocess.Popen(['adb', 'logcat', '-v', 'time'], stdout=open(f'{OUT}/log.txt', 'wb'))
    shell('settings put global hide_error_dialogs 1')
    shell('settings put secure immersive_mode_confirmations confirmed')
    # A phone that has just started is busy with itself.
    for _ in range(40):
        time.sleep(5); load = float(shell('cat /proc/loadavg').split()[0]); print('load', load, flush=True)
        if load < 5: break
    print(adb('install', '-r', sys.argv[1]).strip(), flush=True)
    for turn in range(3):
        print(shell(f'am start -W -n {ME}/.MainActivity').strip(), flush=True)
        for _ in range(60):
            if state['came']: break
            time.sleep(1)
        if state['came']: break
        shot(f'00-slow-{turn}')
    expect(state['came'], 'The app opened')
    first = until("closed", 660) if state['came'] else False
    expect(first, 'The first round finished')
    if not first: shot('stuck')
    # Leave the app, let Android end it, and add an episode while it is closed.
    shell('input keyevent 3'); time.sleep(3); shell(f'am kill {ME}'); time.sleep(3)
    expect(shell(f'pidof {ME}').strip() == '', 'The app is closed')
    state['episodes'] = 6; asked = state['asked']
    news = ''
    for _ in range(40):
        time.sleep(4); news = shell('dumpsys notification --noredact')
        if 'pkg=' + ME in news: break
    expect(state['asked'] > asked, 'The closed app asked the source')
    expect('pkg=' + ME in news, 'A notification arrived with the app closed')
    shell('cmd statusbar expand-notifications'); time.sleep(3); shot('20-notification')
    state['phase'] = '2'
    expect(press(['مسلسل تجريبي 1']), 'The notification was pressed')
    second = until('done', 240)
    expect(second, 'The second round finished')
    if not second: shot('stuck-2')
finally:
    logs.kill()
bad = [l for l in open(f'{OUT}/log.txt', errors='replace') if ' E/flutter' in l or 'FATAL EXCEPTION' in l]
for l in bad[:15]: print('::warning::' + l.strip()[:300])
sys.exit(1 if state['bad'] else 0)
