#!/usr/bin/env python3
"""Plays make_streams.py's files as live channels: everyone who connects gets "now", at live speed after a short burst,
like an IPTV provider. /count says how many connections each channel has had and has open, so the check can tell a stream
that was reopened from one that just carried on. /drop closes every open stream once (a provider dropping the line).

Usage: server.py dir port
"""
import bisect
import http.server
import json
import os
import sys
import threading
import time

DIR, PORT = sys.argv[1], int(sys.argv[2])
START = time.time()
BURST = 3.0
opened, active, peak = {}, {}, {}
drops = 0
lock = threading.Lock()


def clock(file):
    """(seconds, byte offset) about every 40 ms, from the clock marks (PCR) in the file, and its size and length."""
    data = open(file, "rb").read()
    marks, first = [], None
    for at in range(0, len(data) - 187, 188):
        if data[at + 3] & 0x20 and data[at + 4] >= 7 and data[at + 5] & 0x10:
            pcr = int.from_bytes(data[at + 6:at + 11], "big") >> 7
            first = pcr if first is None else first
            seconds = (pcr - first) / 90000
            if not marks or seconds > marks[-1][0]:
                marks.append((seconds, at))
    return data, [m[0] for m in marks], [m[1] for m in marks]


FILES = {n: clock(os.path.join(DIR, n)) for n in os.listdir(DIR) if n.endswith(".ts")}


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        global drops
        name = os.path.basename(self.path.split("?")[0])
        if name in ("count", "drop"):
            with lock:
                if name == "drop":
                    drops += 1
                body = json.dumps({"opened": opened, "open": active, "peak": peak}).encode()
            self.send_response(200)
            self.end_headers()
            self.wfile.write(body)
            return
        if name not in FILES:
            self.send_error(404)
            return
        with lock:
            opened[name] = opened.get(name, 0) + 1
            active[name] = active.get(name, 0) + 1
            peak[name] = max(peak.get(name, 0), active[name])
            mine = drops
        try:
            self.send_response(200)
            self.send_header("Content-Type", "video/mp2t")
            self.end_headers()
            data, seconds, offsets = FILES[name]
            at = bisect.bisect(seconds, (time.time() - START) % (seconds[-1] - 60))
            begin, base, said = time.time(), seconds[at], 0
            while mine == drops and at + 1 < len(seconds):
                if seconds[at] - base > time.time() - begin + BURST:
                    time.sleep(0.02)
                    continue
                self.wfile.write(data[offsets[at]:offsets[at + 1]])
                at += 1
                if time.time() - said > 2:
                    said = time.time()
                    print(f"{time.strftime('%H:%M:%S')} {name} #{opened[name]}: sent {seconds[at] - base:.1f} s of video in {said - begin:.1f} s", flush=True)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            pass
        finally:
            with lock:
                active[name] -= 1


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True


Server(("0.0.0.0", PORT), Handler).serve_forever()
