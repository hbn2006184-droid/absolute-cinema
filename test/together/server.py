"""A pretend source with two copies of one film, each with a single connection, and a pretend street for two viewers."""
import http.server, json, os, re, sys, threading, time

here = sys.argv[1]
open_now, lock = {'a': 0, 'c': 0}, threading.Lock()
most = {'a': 0, 'c': 0}
show, prints, seats = {}, {}, {}


def sitting():
    return [{'id': 'guest', 'name': 'حسين', 'avatar': 'monkey', 'ready': seats['ready']}] if seats and time.time() - seats['seen'] < 15 else []


def answer(what, b):
    now = time.time()
    if what == 'show_beat':
        if not b['show_item']:
            show.clear(); seats.clear(); prints.clear()
            return {'now': now, 'seats': [], 'ask': False}
        if show.get('item') != b['show_item']: prints.clear()
        show.update(item=b['show_item'], about=b['show_about'], pos=b['show_pos'], at=b['show_at'] if abs(b['show_at'] - now) < 5 else now, playing=b['show_playing'])
        return {'now': time.time(), 'seats': sitting(), 'ask': bool(sitting()) and seats['wants'] and not prints}
    if what == 'show_print':
        prints.update(start=b['print_start'], codes=b['print_codes'])
        return {}
    if what == 'seat_beat':
        if not show: return {'now': now, 'closed': True}
        seats.update(ready=b['seat_ready'], wants=b['seat_wants'], seen=now)
        return {'now': time.time(), 'host': {'id': 'host', 'name': 'علي', 'avatar': 'fox'}, 'show': dict(show), 'seats': sitting(),
                'print': dict(prints) if prints and b['seat_wants'] else None}
    if what == 'street_me': return {'code': 'ABCD2345', 'open': True}
    if what == 'street_look': return {'now': now, 'friends': []}
    if what == 'seat_leave':
        seats.clear()
    return {}


class Source(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.0'

    def log_message(self, *a):
        pass

    def say(self, body):
        body = json.dumps(body).encode()
        self.send_response(200); self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body)

    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers['Content-Length'])) or b'{}')
        with lock: r = answer(self.path.rsplit('/', 1)[-1], b)
        self.say(r)

    def do_GET(self):
        if self.path == '/most': return self.say(most)
        if 'player_api' in self.path:
            who = 'a' if 'username=a' in self.path else 'c'
            return self.say({'user_info': {'auth': 1, 'max_connections': '1', 'active_cons': str(open_now[who])}})
        who = 'a' if '/a/' in self.path else 'c'
        path = os.path.join(here, 'host.mkv' if who == 'a' else 'guest.mkv')
        size = os.path.getsize(path)
        part = re.match(r'bytes=(\d+)-', self.headers.get('Range', ''))
        first = int(part[1]) if part else 0
        with lock:
            open_now[who] += 1; most[who] = max(most[who], open_now[who])
        try:
            self.send_response(206 if part else 200)
            self.send_header('Accept-Ranges', 'bytes'); self.send_header('Content-Length', str(size - first))
            if part: self.send_header('Content-Range', f'bytes {first}-{size - 1}/{size}')
            self.end_headers()
            with open(path, 'rb') as f:
                f.seek(first)
                while data := f.read(1 << 16): self.wfile.write(data)
        except OSError:
            pass
        finally:
            with lock: open_now[who] -= 1


http.server.ThreadingHTTPServer(('127.0.0.1', 8097), Source).serve_forever()
