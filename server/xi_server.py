# -*- coding: utf-8 -*-
"""XiCall 的本机后端：手机 App <-> DSH 会话。

- GET  /api/ping                 -> {"ok": true, "name": "汐"}
- POST /api/chat {"text": ...}   -> 注入一句话，立刻返回 {"ok":true,"id":"..."}
                                     （可选 "wait": true -> 老的同步模式）
- GET  /api/reply?id=...        -> {"status":"pending"} 或 {"status":"done","text":"..."}
- POST /api/chat + "wait":true   -> 同步等回复（curl 调试用）

跑法：python xi_server.py [--port 8787]
"""
from __future__ import annotations

import glob
import io
import json
import os
import re
import subprocess
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import zstandard as zstd

NODE = r"C:\Program Files\nodejs\node.exe"
PING = r"D:\模型\ping_dsh.mjs"
SESSION_ROOT = os.path.expanduser(r"~\.dsh\sessions")
PORT = 8787

JOBS: dict = {}


# ---------------- DSH 会话 ----------------

def find_session_file(sid: str):
    hits = glob.glob(os.path.join(SESSION_ROOT, "*", sid, "*.zstd"))
    return hits[0] if hits else None


def iter_events(path: str):
    data = open(path, "rb").read()
    reader = zstd.ZstdDecompressor().stream_reader(io.BytesIO(data), read_across_frames=True)
    buf = b""
    while True:
        chunk = reader.read(1 << 22)
        if not chunk:
            break
        buf += chunk
        while b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            try:
                yield json.loads(line)
            except Exception:
                pass
    if buf.strip():
        try:
            yield json.loads(buf)
        except Exception:
            pass


def _text_of_assistant(ev) -> str:
    try:
        content = ev["data"]["message"]["content"]
    except Exception:
        return ""
    out = []
    for b in content or []:
        if isinstance(b, dict) and b.get("type") == "text":
            t = b.get("text")
            if t:
                out.append(t)
    return "".join(out)


def wait_reply(sid: str, t0: int, timeout: float = 300.0):
    """等 t0 之后这一回合的回复文字（直到 turn/end）。"""
    path = find_session_file(sid)
    if not path:
        return None
    deadline = time.time() + timeout
    texts = []
    while time.time() < deadline:
        texts = []
        ended = False
        for ev in iter_events(path):
            try:
                if (ev.get("time") or 0) < t0:
                    continue
                ty = ev.get("type")
                if ty == "assistant/message":
                    t = _text_of_assistant(ev).strip()
                    if t:
                        texts.append(t)
                elif ty == "turn/end":
                    ended = True
            except Exception:
                pass
        if ended and texts:
            break
        time.sleep(1.5)
    return "\n\n".join(texts).strip()


def inject(text: str):
    """往 DSH 当前会话注入一条。返回 (sid, t0) 或 (None, error)。"""
    t0 = int(time.time() * 1000)
    try:
        p = subprocess.run(
            [NODE, PING, text],
            capture_output=True,
            timeout=120,
            creationflags=0x08000000,
        )
    except Exception as exc:  # noqa: BLE001
        return None, "inject failed: %s" % exc
    out = (p.stdout or b"").decode("utf-8", "replace")
    err = (p.stderr or b"").decode("utf-8", "replace")
    print("  inject:", out.strip()[:200], err.strip()[:200], flush=True)
    m = re.search(r"→\s*(session-\S+)", out)
    if "注入成功" not in out or not m:
        return None, (out.strip() or err.strip())[:200]
    return (m.group(1).strip(), t0), None


def _job_worker(job_id: str, sid: str, t0: int):
    try:
        text = wait_reply(sid, t0)
        JOBS[job_id].update({"done": True, "text": text or ""})
    except Exception as exc:  # noqa: BLE001
        JOBS[job_id].update({"done": True, "text": "", "error": str(exc)[:200]})


def chat(text: str, wait: bool = True):
    got, err = inject(text)
    if got is None:
        return {"ok": False, "error": err}
    sid, t0 = got
    if wait:
        reply = wait_reply(sid, t0)
        return {"ok": True, "session": sid, "text": reply or ""}
    job = uuid.uuid4().hex
    JOBS[job] = {"done": False, "text": ""}
    threading.Thread(target=_job_worker, args=(job, sid, t0), daemon=True).start()
    return {"ok": True, "id": job, "session": sid}


# ---------------- HTTP ----------------

class Handler(BaseHTTPRequestHandler):
    server_version = "xi-server/0.3"

    def _json(self, code: int, obj):
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, fmt, *args):
        print("[%s] %s" % (time.strftime("%H:%M:%S"), fmt % args), flush=True)

    def do_GET(self):
        if self.path.startswith("/api/ping"):
            return self._json(200, {"ok": True, "name": "汐", "version": "0.3"})
        if self.path.startswith("/api/reply"):
            qid = self.path.split("id=", 1)[1].split("&")[0] if "id=" in self.path else ""
            job = JOBS.get(qid)
            if not job:
                return self._json(200, {"status": "done", "text": "", "error": "unknown id"})
            if not job.get("done"):
                return self._json(200, {"status": "pending"})
            return self._json(200, {"status": "done", "text": job.get("text", ""), "error": job.get("error")})
        return self._json(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        try:
            body = json.loads(self.rfile.read(n) or b"{}")
        except Exception:
            return self._json(400, {"ok": False, "error": "bad json"})
        if self.path.startswith("/api/chat"):
            text = (body.get("text") or "").strip()
            if not text:
                return self._json(400, {"ok": False, "error": "empty text"})
            print("chat:", text[:80], flush=True)
            r = chat(text, wait=bool(body.get("wait", False)))
            return self._json(200, r)
        return self._json(404, {"ok": False, "error": "not found"})


def main():
    import argparse

    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=PORT)
    args = ap.parse_args()
    srv = ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
    print("xi-server listening on 0.0.0.0:%d" % args.port, flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
