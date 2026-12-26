"""Prototipo VYRO web: sirve la PWA, busca en YouTube Music y baja el audio.

Pensado para un PC en casa. `VYRO_DEMO=1` usa tonos generados con ffmpeg
en lugar de YouTube, para probar la interfaz sin conexion a YouTube.
"""
import hmac
import json
import os
import re
import secrets
import subprocess
import threading
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

ROOT = Path(__file__).resolve().parent
CACHE = ROOT / "cache"
DEMO = os.environ.get("VYRO_DEMO") == "1"
PORT = int(os.environ.get("PORT", "8787"))
VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}")
LOCKS: dict[str, threading.Lock] = {}


def load_key() -> str:
    env = os.environ.get("VYRO_KEY")
    if env:
        return env
    path = ROOT / "key.txt"
    if not path.exists():
        path.write_text(secrets.token_urlsafe(9))
    return path.read_text().strip()


KEY = load_key()


def track(item: dict) -> dict:
    thumbs = item.get("thumbnails") or item.get("thumbnail") or []
    return {
        "id": item.get("videoId"),
        "title": item.get("title", ""),
        "artist": ", ".join(a["name"] for a in item.get("artists") or []),
        "art": thumbs[-1]["url"] if thumbs else "",
    }


def demo_tracks() -> list[dict]:
    return [
        {"id": f"demo000000{i}", "title": f"Tono {i}", "artist": "Demo", "art": ""}
        for i in range(1, 6)
    ]


def search(query: str) -> list[dict]:
    if DEMO:
        return demo_tracks()
    from ytmusicapi import YTMusic

    results = YTMusic().search(query, filter="songs", limit=20)
    return [track(r) for r in results if r.get("videoId")]


def radio(video_id: str) -> list[dict]:
    if DEMO:
        return [t for t in demo_tracks() if t["id"] != video_id]
    from ytmusicapi import YTMusic

    data = YTMusic().get_watch_playlist(videoId=video_id, limit=25)
    return [
        track(r)
        for r in data.get("tracks", [])
        if r.get("videoId") and r["videoId"] != video_id
    ]


def fetch_audio(video_id: str) -> Path:
    CACHE.mkdir(exist_ok=True)
    ext = "mp3" if DEMO else "m4a"
    target = CACHE / f"{video_id}.{ext}"
    with LOCKS.setdefault(video_id, threading.Lock()):
        if target.exists():
            return target
        if DEMO:
            freq = 300 + int(video_id[-1]) * 80
            subprocess.run(
                ["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                 f"sine=frequency={freq}:duration=4", str(target)],
                check=True,
            )
        else:
            import yt_dlp

            options = {
                # AAC: el unico formato de YouTube que Safari reproduce bien.
                "format": "bestaudio[ext=m4a]",
                "outtmpl": str(CACHE / "%(id)s.%(ext)s"),
                "quiet": True,
                "noplaylist": True,
            }
            with yt_dlp.YoutubeDL(options) as ydl:
                ydl.download([f"https://www.youtube.com/watch?v={video_id}"])
        return target


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT / "public"), **kwargs)

    def do_GET(self):
        url = urlparse(self.path)
        if not url.path.startswith("/api/"):
            return super().do_GET()
        sent = self.headers.get("X-Vyro-Key", "")
        if not hmac.compare_digest(sent.encode(), KEY.encode()):
            return self.send_json({"error": "Clave incorrecta"}, 401)
        params = parse_qs(url.query)
        value = (params.get("q") or params.get("id") or [""])[0]
        try:
            if url.path == "/api/search" and value:
                return self.send_json(search(value))
            if url.path in ("/api/radio", "/api/audio") and VIDEO_ID.fullmatch(value):
                if url.path == "/api/radio":
                    return self.send_json(radio(value))
                return self.send_audio(fetch_audio(value))
        except Exception as error:  # el mensaje se muestra en la app
            return self.send_json({"error": str(error)[:300]}, 502)
        return self.send_json({"error": "No encontrado"}, 404)

    def send_json(self, data, status=200):
        self.send_body(json.dumps(data).encode(), "application/json", status)

    def send_audio(self, path: Path):
        kind = "audio/mpeg" if path.suffix == ".mp3" else "audio/mp4"
        self.send_body(path.read_bytes(), kind, 200)

    def send_body(self, body: bytes, kind: str, status: int):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    print(f"VYRO web en http://localhost:{PORT}  ·  clave: {KEY}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
