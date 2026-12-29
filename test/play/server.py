"""A pretend source on this computer: any episode is film.mkv, any channel is live.ts without an end, and the guide has two programmes."""
import base64, http.server, json, os, re, sys, time

here = sys.argv[1]


class Source(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        if 'player_api' in self.path:
            now = int(time.time())
            name = lambda t: base64.b64encode(t.encode()).decode()
            rows = [{'title': name(t), 'start_timestamp': now + a, 'stop_timestamp': now + b}
                    for t, a, b in [('مباراة تجريبية', -1800, 3600), ('الاستوديو', 3600, 7200)]]
            body = json.dumps({'epg_listings': rows} if 'epg' in self.path else {'user_info': {'auth': 1}}).encode()
            self.send_response(200)
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            return self.wfile.write(body)
        film = '/series/' in self.path
        path = os.path.join(here, 'film.mkv' if film else 'live.ts')
        own = os.path.join(here, 'ep' + self.path.rsplit('/', 1)[-1])
        if film and os.path.exists(own): path = own
        size = os.path.getsize(path)
        part = re.match(r'bytes=(\d+)-(\d*)', self.headers.get('Range', ''))
        first = int(part[1]) if part and film else 0
        self.send_response(206 if part and film else 200)
        self.send_header('Content-Type', 'video/x-matroska' if film else 'video/mp2t')
        if film:
            self.send_header('Accept-Ranges', 'bytes')
            self.send_header('Content-Length', str(size - first))
            if part:
                self.send_header('Content-Range', f'bytes {first}-{size - 1}/{size}')
        self.end_headers()
        with open(path, 'rb') as f:
            f.seek(first)
            try:
                while data := f.read(1 << 16):
                    self.wfile.write(data)
            except OSError:
                pass


http.server.ThreadingHTTPServer(('127.0.0.1', 8099), Source).serve_forever()
