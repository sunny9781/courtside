"""Turns the emulator screenshots into captioned Google Play images (run by .github/workflows/screenshots.yml).

Usage: python3 store_images.py <shots folder> <mockups folder> <output folder>
Phone images are 1080x1920, TV images 1920x1080. Mockups (store/graphics/mockups) already have their captions.
"""
import os, shutil, sys
from PIL import Image, ImageDraw, ImageFont

shots, mockups, out = sys.argv[1:4]
BG = (14, 17, 22)
WHITE = (242, 244, 247)
FONT = "/usr/share/fonts/opentype/inter/Inter-Bold.otf"

# (file in shots/<device>/, caption); None = a mockup from store/graphics/mockups.
PLAN = {
    "phone": [
        ("1-home.png", "Today's games with live scores"),
        ("2-game.png", "Every stream for a game, in one place"),
        ("phone-autogroup.png", None),
        ("3-epg.png", "A TV guide coloured by sport"),
        ("4-settings.png", "Your provider, your login, on your device"),
    ],
    "tv": [
        ("1-home.png", "Live scores, right on your TV"),
        ("2-game.png", "Pick a stream: 4K first"),
        ("tv-autogroup.png", None),
        ("tv-multiview.png", None),
        ("3-epg.png", "A TV guide coloured by sport"),
        ("0-signin.png", "Set up from your phone with a QR code"),
    ],
}


def font(size):
    try:
        return ImageFont.truetype(FONT, size)
    except OSError:
        return ImageFont.load_default()


def rounded(im, radius):
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.size[0] - 1, im.size[1] - 1], radius, fill=255)
    im.putalpha(mask)
    return im


def framed(path, caption, size, caption_h, title_size, shot_box):
    canvas = Image.new("RGB", size, BG)
    d = ImageDraw.Draw(canvas)
    f = font(title_size)
    lines, line = [], ""
    for word in caption.split():
        test = (line + " " + word).strip()
        if d.textlength(test, font=f) > size[0] * 0.86 and line:
            lines.append(line); line = word
        else:
            line = test
    lines.append(line)
    y = (caption_h - len(lines) * title_size * 1.2) / 2
    for l in lines:
        d.text(((size[0] - d.textlength(l, font=f)) / 2, y), l, font=f, fill=WHITE)
        y += title_size * 1.2
    shot = Image.open(path).convert("RGBA")
    scale = min(shot_box[0] / shot.width, shot_box[1] / shot.height)
    shot = rounded(shot.resize((int(shot.width * scale), int(shot.height * scale)), Image.LANCZOS), 36)
    x = (size[0] - shot.width) // 2
    canvas.paste(shot, (x, caption_h), shot)
    return canvas


for device, plan in PLAN.items():
    dest = os.path.join(out, device)
    os.makedirs(dest, exist_ok=True)
    for n, (name, caption) in enumerate(plan, 1):
        target = os.path.join(dest, f"{n:02d}-{os.path.splitext(name)[0].split('-', 1)[-1]}.png")
        if caption is None:
            shutil.copy(os.path.join(mockups, name), target)
        else:
            src = os.path.join(shots, device, name)
            if not os.path.exists(src):
                print("missing", src); continue
            if device == "phone":
                img = framed(src, caption, (1080, 1920), 300, 64, (1080 - 160, 1920 - 300 - 60))
            else:
                img = framed(src, caption, (1920, 1080), 200, 64, (1920 - 240, 1080 - 200 - 50))
            img.save(target)
        print(target)
