#!/usr/bin/env python3
import html
import mimetypes
import os
import pathlib
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BIND = os.environ.get('FORENSICS_BROWSE_BIND', '0.0.0.0')
PORT = int(os.environ.get('FORENSICS_BROWSE_PORT', '8089'))
ROOT = pathlib.Path(os.environ.get('FORENSICS_BROWSE_ROOT', '/mnt/pve/forensics-share/forensics/browse')).resolve()
STATE_DIR = pathlib.Path(os.environ.get('FORENSICS_BROWSE_STATE_DIR', '/var/lib/forensics/browse'))
TEXT_TYPES = ('text/', 'application/json', 'application/xml', 'application/javascript')


def safe_path(url_path: str) -> pathlib.Path:
    rel = urllib.parse.unquote(urllib.parse.urlsplit(url_path).path).lstrip('/')
    target = (ROOT / rel).resolve()
    if ROOT not in target.parents and target != ROOT:
        raise ValueError('path escape')
    return target


def state_cards():
    cards = []
    for p in sorted(STATE_DIR.glob('*.json')):
        try:
            d = __import__('json').loads(p.read_text())
        except Exception:
            continue
        mounts = d.get('mounts', [])
        ok = [m for m in mounts if m.get('status') in ('mounted', 'already-mounted')]
        links = ' '.join(f'<a href="/{html.escape(pathlib.Path(m["mountpoint"]).relative_to(ROOT).as_posix())}/">{html.escape(pathlib.Path(m["mountpoint"]).name)}</a>' for m in ok)
        cards.append(f'<div class="card"><div><b>{html.escape(d.get("case_id","?"))}</b></div><div class="small">{html.escape(d.get("image_path",""))}</div><div>{links or "No mounted filesystems"}</div></div>')
    return ''.join(cards) or '<div class="small">No browse mounts yet.</div>'


def dir_listing(path: pathlib.Path, rel: str) -> str:
    items = []
    rel_parts = list(path.relative_to(ROOT).parts) if path != ROOT else []
    if path != ROOT:
        parent_parts = rel_parts[:-1]
        parent_href = '/' + ('/'.join(urllib.parse.quote(part, safe='') for part in parent_parts) + ('/' if parent_parts else ''))
        items.append(f'<tr><td><a href="{parent_href}">..</a></td><td>dir</td><td></td></tr>')
    for child in sorted(path.iterdir(), key=lambda p: (not p.is_dir(), p.name.lower())):
        name = child.name + ('/' if child.is_dir() else '')
        parts = rel_parts + [child.name]
        href = '/' + '/'.join(urllib.parse.quote(part, safe='') for part in parts)
        if child.is_dir():
            href += '/'
        size = '' if child.is_dir() else str(child.stat().st_size)
        typ = 'dir' if child.is_dir() else (mimetypes.guess_type(child.name)[0] or 'file')
        items.append(f'<tr><td><a href="{href}">{html.escape(name)}</a></td><td>{html.escape(typ)}</td><td>{html.escape(size)}</td></tr>')
    return f'''<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>forensics browse</title>
<style>body{{font-family:system-ui,sans-serif;background:#0b1020;color:#e5e7eb;margin:0;padding:20px}} a{{color:#7dd3fc;text-decoration:none}} a:hover{{text-decoration:underline}} table{{width:100%;border-collapse:collapse;background:#121934;border:1px solid #24304f;border-radius:12px;overflow:hidden}} th,td{{text-align:left;padding:10px;border-bottom:1px solid #24304f}} .small{{opacity:.8;font-size:.92rem}} .row{{display:flex;gap:12px;flex-wrap:wrap;margin:0 0 16px}} .card{{background:#121934;border:1px solid #24304f;border-radius:12px;padding:12px;min-width:280px;max-width:100%}} .mono{{font-family:ui-monospace,monospace}}</style></head><body>
<h1>Read-only forensic image browser</h1><div class="small">Browsing mounted image filesystems only. No write/delete actions.</div>
<div class="row">{state_cards()}</div>
<div class="small mono">Path: /{html.escape(rel.strip('/'))}</div>
<table><thead><tr><th>Name</th><th>Type</th><th>Size</th></tr></thead><tbody>{''.join(items)}</tbody></table></body></html>'''


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        return

    def do_GET(self):
        rel = urllib.parse.urlsplit(self.path).path
        try:
            target = safe_path(rel)
        except Exception:
            self.send_error(403)
            return
        if target.is_dir():
            body = dir_listing(target, rel).encode()
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            self.wfile.write(body)
            return
        if target.is_file():
            ctype = mimetypes.guess_type(str(target))[0] or 'application/octet-stream'
            self.send_response(200)
            self.send_header('Content-Type', ctype)
            self.send_header('Content-Length', str(target.stat().st_size))
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            with target.open('rb') as f:
                while True:
                    chunk = f.read(1024 * 1024)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
            return
        self.send_error(404)


if __name__ == '__main__':
    srv = ThreadingHTTPServer((BIND, PORT), Handler)
    srv.serve_forever()
