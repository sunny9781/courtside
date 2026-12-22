#!/usr/bin/env python3
"""Makes the invented live channels the live TV check plays (android/live-test.sh): a test picture with a running clock.

  two.ts      two audio languages (English stereo, Spanish mono) and French subtitles (DVB pictures, like European channels)
  captions.ts one audio language, closed captions hidden in the picture (North American style), not announced
  plain.ts    one audio language, nothing else: the picker must not be offered

Usage: make_streams.py outdir [seconds]. Needs ffmpeg.
"""
import os
import struct
import subprocess
import sys

OUT = sys.argv[1]
SECONDS = int(sys.argv[2]) if len(sys.argv) > 2 else 900
FPS = 25
os.makedirs(OUT, exist_ok=True)


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *args], check=True, timeout=600)


def path(name):
    return os.path.join(OUT, name)


# The clock counts seconds since the start of the file, so a screenshot shows which moment is playing.
ffmpeg("-f", "lavfi", "-i", f"testsrc=size=640x360:rate={FPS}:duration={SECONDS}", "-vf",
       "drawtext=text='%{eif\\:t\\:d}':fontsize=110:fontcolor=white:box=1:boxcolor=black:x=(w-tw)/2:y=60",
       "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency", "-pix_fmt", "yuv420p", "-g", "25", "-bf", "0",
       "-x264-params", "aud=1:repeat-headers=1:sliced-threads=0", "-b:v", "600k", "-maxrate", "600k", "-bufsize", "600k",
       "-f", "h264", path("video.h264"))


# --- closed captions (CEA-608) as SEI messages, one pair of characters per picture ---
def parity(b):
    return b | 0x80 if bin(b).count("1") % 2 == 0 else b


def caption_pairs():
    n = 0
    while True:
        n += 1
        text = f"CAPTION LINE {n:03d}"
        yield from [(0x14, 0x25), (0x14, 0x25), (0x14, 0x2D), (0x14, 0x2D), (0x14, 0x70), (0x14, 0x70)]
        text += " " * (len(text) % 2)
        yield from [(ord(text[i]), ord(text[i + 1])) for i in range(0, len(text), 2)]
        yield from [(0, 0)] * 30


def sei(pair):
    cc = bytes([0xFC, parity(pair[0]), parity(pair[1])])
    payload = b"\xb5\x00\x31GA94\x03" + bytes([0xC1, 0xFF]) + cc + b"\xff"
    body = bytes([4, len(payload)]) + payload + b"\x80"
    out = bytearray()
    zeros = 0
    for b in body:   # emulation prevention
        if zeros >= 2 and b <= 3:
            out.append(3)
            zeros = 0
        out.append(b)
        zeros = zeros + 1 if b == 0 else 0
    return b"\x00\x00\x00\x01\x06" + bytes(out)


data = open(path("video.h264"), "rb").read()
AUD = b"\x00\x00\x00\x01\x09"
parts = data.split(AUD)
pairs = caption_pairs()
with open(path("captions.h264"), "wb") as f:
    f.write(parts[0])
    for unit in parts[1:]:
        # Right after the picture's start marker (one byte and its end): before the headers and the picture.
        f.write(AUD + unit[:1] + sei(next(pairs)) + unit[1:])


# --- French subtitles as pictures: a small PGS file, turned into DVB subtitles by ffmpeg ---
def segment(kind, pts, body):
    return b"PG" + struct.pack(">IIBH", int(pts * 90000), 0, kind, len(body)) + body


def picture(w, h, stripe):
    out = bytearray()
    for y in range(h):
        colour = 1 if (y // stripe) % 2 == 0 else 2
        run = w
        while run:
            n = min(run, 0x3FFF)
            out += bytes([0, 0xC0 | (n >> 8), n & 0xFF, colour]) if n > 63 else bytes([0, 0x80 | n, colour])
            run -= n
        out += b"\x00\x00"
    return bytes(out)


W, H = 720, 576
PW, PH = 320, 48
rle = picture(PW, PH, 8)
sup = bytearray()
window = struct.pack(">BBHHHH", 1, 0, 200, 480, PW, PH)
sup += segment(0x16, 2, struct.pack(">HHBHBBBB", W, H, 0x10, 0, 0x80, 0, 0, 1) + struct.pack(">HBBHH", 0, 0, 0, 200, 480))
sup += segment(0x17, 2, window)
sup += segment(0x14, 2, bytes([0, 0]) + bytes([1, 235, 128, 128, 255, 2, 81, 240, 90, 255]))
sup += segment(0x15, 2, struct.pack(">HBB", 0, 0, 0xC0) + (len(rle) + 4).to_bytes(3, "big") + struct.pack(">HH", PW, PH) + rle)
sup += segment(0x80, 2, b"")
open(path("fr.sup"), "wb").write(sup)

# The sound is made first, on its own: newer ffmpeg otherwise runs ahead with the picture and leaves the sound far behind.
for name, hz, channels in (("one.m4a", 440, "2"), ("other.m4a", 880, "1")):
    ffmpeg("-f", "lavfi", "-i", f"sine=frequency={hz}:sample_rate=48000:duration={SECONDS}", "-c:a", "aac", "-b:a", "96k", "-ac", channels, path(name))
AUDIO = ["-i", path("one.m4a")]
MUX = ["-t", str(SECONDS), "-mpegts_flags", "+pat_pmt_at_frames", "-pcr_period", "40", "-max_interleave_delta", "0", "-f", "mpegts"]
VIDEO = lambda name: ["-r", str(FPS), "-f", "h264", "-i", path(name)]
ffmpeg(*VIDEO("video.h264"), *AUDIO, "-i", path("other.m4a"),
       "-i", path("fr.sup"), "-map", "0:v", "-map", "1:a", "-map", "2:a", "-map", "3:s", "-c:v", "copy", "-c:a", "copy",
       "-c:s", "dvbsub", "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=spa",
       "-metadata:s:s:0", "language=fre", *MUX, path("two.ts"))


def place_subtitles(name):
    """ffmpeg writes the one subtitle and its "clear" at the wrong times: take them out and put them in every 20 seconds,
    shown for 4. Rare on purpose: long gaps between subtitles are where turning them on can go wrong."""
    ts = open(path(name), "rb").read()
    packets = [ts[i:i + 188] for i in range(0, len(ts), 188)]
    pid = lambda p: (p[1] & 0x1F) << 8 | p[2]
    body = lambda p: p[4 + (1 + p[4] if p[3] & 0x20 else 0):]
    messages = {}
    sub = None
    for p in packets:   # the subtitles' packets start with a private data header (0xBD) and hold 0x20 0x00
        if p[1] & 0x40 and body(p)[:4] == b"\x00\x00\x01\xbd" and body(p)[9 + body(p)[8]:][:2] == b"\x20\x00":
            sub = pid(p)
    for p in packets:
        if pid(p) != sub:
            continue
        if p[1] & 0x40:
            messages[len(messages)] = b""
        messages[len(messages) - 1] += body(p)
    contents = [m[9 + m[8]:6 + int.from_bytes(m[4:6], "big")] for m in messages.values()]
    show, clear = max(contents, key=len), min(contents, key=len)
    counter = 0

    def pes(content, pts):
        nonlocal counter
        stamp = bytes([0x21 | (pts >> 29) & 0x0E]) + ((pts >> 14) & 0xFFFE | 1).to_bytes(2, "big") + ((pts << 1) & 0xFFFE | 1).to_bytes(2, "big")
        rest = b"\x00\x00\x01\xbd" + (len(content) + 8).to_bytes(2, "big") + b"\x84\x80\x05" + stamp + content
        out, first = b"", True
        while rest:
            part, rest = rest[:184], rest[184:]
            stuffing = 184 - len(part)
            head = bytes([0x47, (0x40 if first else 0) | sub >> 8, sub & 0xFF, (0x30 if stuffing else 0x10) | counter])
            if stuffing:
                part = bytes([stuffing - 1]) + (b"\x00" + b"\xff" * (stuffing - 2) if stuffing > 1 else b"") + part
            out += head + part
            counter = (counter + 1) % 16
            first = False
        return out

    out, start, due = bytearray(), None, [(t + d, c) for t in range(5, SECONDS, 20) for d, c in ((0, show), (4, clear))]
    for p in packets:
        if pid(p) == sub:
            continue
        if p[3] & 0x20 and p[4] >= 7 and p[5] & 0x10:
            pcr = int.from_bytes(p[6:11], "big") >> 7
            start = pcr if start is None else start
            while due and pcr - start >= due[0][0] * 90000:
                out += pes(due.pop(0)[1], pcr + 45000)
        out += p
    open(path(name), "wb").write(out)


place_subtitles("two.ts")
for name, video in (("captions.ts", "captions.h264"), ("plain.ts", "video.h264")):
    ffmpeg(*VIDEO(video), *AUDIO, "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-c:a", "copy",
           "-metadata:s:a:0", "language=eng", *MUX, path(name))
for name in ("video.h264", "captions.h264", "fr.sup", "one.m4a", "other.m4a"):
    os.remove(path(name))


def check(name):
    """The sound must travel within 2 seconds of the picture it belongs to, or no player could play the channel."""
    data = open(path(name), "rb").read()
    newest = {}
    for i in range(0, len(data) - 187, 188):
        p = data[i:i + 188]
        body = p[4 + (1 + p[4] if p[3] & 0x20 else 0):]
        if p[1] & 0x40 and body[:3] == b"\0\0\1" and body[7] & 0x80 and body[3] >> 4 in (0xC, 0xD, 0xE):
            t = body[9:14]
            pts = (t[0] >> 1 & 7) << 30 | t[1] << 22 | (t[2] >> 1) << 15 | t[3] << 7 | t[4] >> 1
            newest[body[3] >> 4 == 0xE] = pts / 90000
            if i > 188 * 2000 and (len(newest) < 2 or abs(newest[True] - newest[False]) > 2):
                sys.exit(f"{name}: sound and picture are apart at byte {i}: {newest}")


for name in ("two.ts", "captions.ts", "plain.ts"):
    check(name)
