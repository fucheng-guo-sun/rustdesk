#!/usr/bin/env python3
# cookie.py : a site that remembers its visitor. /login sets a cookie for a year, / says who is there.
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == '/favicon.ico': self.send_response(404); self.end_headers(); return
        c = self.headers.get('Cookie') or 'none'; self.send_response(200)
        if self.path.startswith('/login'): self.send_header('Set-Cookie', 'user=alice; Max-Age=31536000; Path=/')
        self.send_header('Content-Type', 'text/html'); self.send_header('Cache-Control', 'no-store'); self.end_headers()
        who = 'logged in' if 'user=alice' in c else 'NOT logged in'
        self.wfile.write(f'<title>{who}</title><h1>{who}</h1>'.encode()); print(self.path, '->', who, flush=True)
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(('127.0.0.1', 8000), H).serve_forever()
