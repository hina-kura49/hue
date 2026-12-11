#!/usr/bin/env python3
"""Builds the README/site GIF of the first-run guide from the page screenshots.

    HUE_GUIDE_SHOT=/tmp/guide/en build/Hue.app/Contents/MacOS/Hue -AppleLanguages '(en)'
    python3 scripts/guide-gif.py /tmp/guide/en en docs/guide-en.gif     # needs Pillow

Each screenshot has a .json next to it with the frames of the guide's buttons, so the pointer goes to the real
button. The pointer is a red dot; before a click the button gets a red outline for 0.8 s, the click shows a ripple,
and each result is held for 1.5 s with the part to look at outlined. A caption under the window says what happens
next.
"""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

WIDTH = 560          # output width in pixels
CAPTION_H = 64
RED = (230, 40, 40)
FRAME = 40           # ms per animation frame

CAPTIONS = {
    "ja": [
        "① 「次へ」を押します",
        "② 「アプリケーションに移す」を押すと、Hue が自分で移って開き直します",
        "✓ が出たら「次へ」",
        "③ 「システム設定を開く」を押し、Hue のスイッチをオンにして戻ります",
        "✓ が出ると、自分で次のページへ進みます",
        "④ しなくてもよい手順です。押すと Mac のパスワードを 1 回だけ聞かれます",
        "✓ が出たら「次へ」",
        "⑤ 「はじめる」を押して、テーマを選びます",
    ],
    "en": [
        "1. Press Next",
        "2. Press “Move to Applications”: Hue moves itself and opens again",
        "A check mark appears. Press Next",
        "3. Press “Open System Settings”, turn Hue on, and come back",
        "With the check mark, the guide goes on by itself",
        "4. Optional: your Mac asks for your password once",
        "A check mark appears. Press Next",
        "5. Press Start, then pick a theme",
    ],
}

# (screenshot, button to press or None to wait, screenshot after, part to outline in the result)
STEPS = [
    ("1-welcome", "next", "2-install-before", None),
    ("2-install-before", "move", "2-install-after", "status"),
    ("2-install-after", "next", "3-permission-before", None),
    ("3-permission-before", "open-settings", "3-permission-after", "status"),
    ("3-permission-after", None, "4-helper-before", None),
    ("4-helper-before", "helper", "4-helper-after", "status"),
    ("4-helper-after", "next", "5-use", None),
    ("5-use", "next", None, None),
]


def font(size):
    for path in ["/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc", "/System/Library/Fonts/Hiragino Sans GB.ttc",
                 "/System/Library/Fonts/Helvetica.ttc"]:
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


class Page:
    def __init__(self, folder, name):
        meta = json.loads((folder / f"{name}.json").read_text())
        img = Image.open(folder / f"{name}.png").convert("RGB")
        w_pt, h_pt = meta["size"]
        self.scale = WIDTH / w_pt
        self.image = img.resize((WIDTH, round(h_pt * self.scale)), Image.LANCZOS)
        # The frames are measured below the hidden title bar; the screenshot includes it.
        top = h_pt - 720
        self.targets = {k: (x * self.scale, (y + top) * self.scale, w * self.scale, h * self.scale)
                        for k, (x, y, w, h) in meta["targets"].items()}

    def center(self, name):
        x, y, w, h = self.targets[name]
        return x + w / 2, y + h / 2


def wrap(draw, text, fnt, width):
    lines, line = [], ""
    for ch in text:
        trial = line + ch
        if draw.textlength(trial, font=fnt) > width and line:
            # Break English at a space when possible.
            if " " in line and ch != " " and line.isascii():
                head, tail = line.rsplit(" ", 1)
                lines.append(head)
                line = tail + ch
            else:
                lines.append(line)
                line = ch.lstrip()
        else:
            line = trial
    lines.append(line)
    return lines


def render(page, caption, pointer, outline=None, ripple=None):
    canvas = Image.new("RGB", (WIDTH, page.image.height + CAPTION_H), (255, 255, 255))
    canvas.paste(page.image, (0, 0))
    d = ImageDraw.Draw(canvas, "RGBA")
    if outline:
        x, y, w, h = page.targets[outline]
        d.rounded_rectangle([x - 4, y - 4, x + w + 4, y + h + 4], radius=10, outline=RED, width=2)
    if ripple is not None:
        (rx, ry), t = ripple
        r = 40 * t
        d.ellipse([rx - r, ry - r, rx + r, ry + r], outline=RED + (int(255 * (1 - t)),), width=3)
    if pointer:
        px, py = pointer
        d.ellipse([px - 12, py - 12, px + 12, py + 12], fill=RED + (215,), outline=(255, 255, 255, 255), width=2)
    # Caption strip
    d.rectangle([0, page.image.height, WIDTH, page.image.height + CAPTION_H], fill=(24, 18, 48))
    fnt = font(17)
    lines = wrap(d, caption, fnt, WIDTH - 32)[:2]
    y = page.image.height + (CAPTION_H - 24 * len(lines)) / 2
    for line in lines:
        d.text((16, y), line, font=fnt, fill=(255, 255, 255))
        y += 24
    return canvas


def build(folder, lang, out):
    folder = Path(folder)
    captions = CAPTIONS[lang]
    frames, durations = [], []

    def add(img, ms):
        frames.append(img)
        durations.append(ms)

    pages = {}

    def page(name):
        if name not in pages:
            pages[name] = Page(folder, name)
        return pages[name]

    pointer = (WIDTH / 2, page("1-welcome").image.height / 2)
    for (shot, target, after, look), caption in zip(STEPS, captions):
        p = page(shot)
        add(render(p, caption, pointer), 900)
        if target is None:
            add(render(p, caption, pointer), 1400)
        else:
            goal = p.center(target)
            sx, sy = pointer
            for i in range(1, 26):
                t = i / 25
                e = t * t * (3 - 2 * t)
                add(render(p, caption, (sx + (goal[0] - sx) * e, sy + (goal[1] - sy) * e)), FRAME)
            pointer = goal
            add(render(p, caption, pointer), 600)
            add(render(p, caption, pointer, outline=target), 800)
            for i in range(1, 7):
                t = i / 6
                shown = p if (after is None or t < 0.5) else page(after)
                add(render(shown, caption, pointer, ripple=(pointer, t)), 500 // 6)
        if after:
            q = page(after)
            add(render(q, caption, pointer, outline=look), 1500)
    # Hold the end a little longer before the loop starts again.
    durations[-1] = 2500
    write_gif(frames, durations, out)
    print(out, len(frames), "frames")


def write_gif(frames, durations, out):
    """With ffmpeg: one palette for the whole GIF, so the violet gradient doesn't band. Otherwise Pillow."""
    if not shutil.which("ffmpeg"):
        frames[0].save(out, save_all=True, append_images=frames[1:], duration=durations, loop=0, optimize=True)
        return
    with tempfile.TemporaryDirectory() as tmp:
        lines = []
        for i, (img, ms) in enumerate(zip(frames, durations)):
            name = f"{tmp}/f{i:04d}.png"
            img.save(name)
            lines += [f"file '{name}'", f"duration {ms / 1000:.3f}"]
        lines.append(f"file '{tmp}/f{len(frames) - 1:04d}.png'")
        Path(f"{tmp}/list.txt").write_text("\n".join(lines) + "\n")
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", f"{tmp}/list.txt",
                        "-vf", "split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];"
                               "[b][p]paletteuse=dither=sierra2_4a",
                        "-loop", "0", str(out)], check=True)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    build(sys.argv[1], sys.argv[2], sys.argv[3])
