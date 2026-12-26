#!/usr/bin/env python3
"""Update the Layout 12 media card for the lifetime of the lock screen."""

import base64
import mimetypes
import shutil
import subprocess
import sys
import tempfile
import time
import unicodedata
from pathlib import Path
from urllib.parse import unquote, urlsplit
from xml.sax.saxutils import escape


ASSETS = Path(__file__).resolve().parents[1] / "assets"
MAX_ART_SIZE = 2 * 1024 * 1024


def metadata():
    fields = "\x1f".join(("{{status}}", "{{playerName}}", "{{title}}", "{{artist}}", "{{mpris:artUrl}}"))
    try:
        output = subprocess.check_output(
            ["playerctl", "-a", "metadata", "--format", "\x1e" + fields],
            stderr=subprocess.DEVNULL, text=True, timeout=1,
        )
    except (OSError, subprocess.SubprocessError):
        return None

    for record in output.split("\x1e")[1:]:
        parts = record.rstrip("\r\n").split("\x1f")
        if len(parts) != 5:
            continue
        status, player, title, artist, uri = parts
        if status.strip() == "Playing" and title.strip():
            return player, title, artist, uri
    return None


def album_art(uri, cache):
    try:
        url = urlsplit(uri)
        if url.scheme == "file" and url.netloc in ("", "localhost"):
            art = Path(unquote(url.path))
            mime = mimetypes.guess_type(art.name)[0]
            if mime in {"image/jpeg", "image/png", "image/webp"} and art.is_file():
                with art.open("rb") as stream:
                    data = stream.read(MAX_ART_SIZE + 1)
                if 0 < len(data) <= MAX_ART_SIZE:
                    return mime, data

        # 只从 Spotify 的封面 CDN 下载；不访问播放器提供的任意远程地址。
        if url.scheme == "https" and url.netloc == "i.scdn.co" and url.path.startswith("/image/"):
            with tempfile.TemporaryFile(dir=cache) as art:
                subprocess.run(
                    ["curl", "-qfs", "--proto", "=https", "--max-time", "2",
                     "--max-filesize", str(MAX_ART_SIZE), "--", uri],
                    stdout=art, stderr=subprocess.DEVNULL, check=True, timeout=3,
                )
                art.seek(0)
                data = art.read(MAX_ART_SIZE + 1)
            if data.startswith(b"\xff\xd8\xff") and len(data) <= MAX_ART_SIZE:
                return "image/jpeg", data
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    return None


def shorten(text, limit):
    clean = " ".join("".join(c for c in text if c.isprintable() or c.isspace()).split())
    columns = [2 if unicodedata.east_asian_width(c) in ("F", "W") else 1 for c in clean]
    if sum(columns) > limit:
        width = 0
        for i, count in enumerate(columns):
            width += count
            if width >= limit:
                clean = clean[:i] + "…"
                break
    return escape(clean)


def render_card(template, track, art):
    card, _ = template.split("  <!-- track -->\n", 1)
    player, title, artist, _ = track
    if art:
        mime, data = art
        encoded = base64.b64encode(data).decode("ascii")
        card += f'''  <defs><clipPath id="cover"><rect x="15" y="12" width="86" height="86" rx="5"/></clipPath></defs>
  <rect x="12" y="9" width="92" height="92" rx="8" fill="#ffffff" fill-opacity="0.8"/>
  <image x="15" y="12" width="86" height="86" clip-path="url(#cover)" preserveAspectRatio="xMidYMid slice"
         xmlns:xlink="http://www.w3.org/1999/xlink" xlink:href="data:{mime};base64,{encoded}"/>
'''

    source = player.capitalize()
    return card + f'''  <g font-family="JetBrainsMono Nerd Font, Noto Sans CJK SC, monospace" fill="#bac2de">
    <text x="115" y="32" font-size="16">{shorten(source, 22)}</text>
    <text x="115" y="62" font-size="19" font-weight="bold" fill="#cdd6f4">{shorten(title, 19)}</text>
    <text x="115" y="86" font-size="16" font-weight="bold">{shorten(artist, 22)}</text>
  </g>
</svg>
'''


def update_card(card):
    template = (ASSETS / "media-card.svg").read_text(encoding="utf-8")
    previous = None
    previous_uri, art = None, None
    staged = card.with_suffix(".tmp")
    while True:
        track = metadata()
        if track != previous:
            if track:
                uri = track[3]
                if uri != previous_uri:
                    art = album_art(uri, card.parent)
                    previous_uri = uri
                # Hyprlock 0.9.7 不会按 SVG 原始尺寸栅格化，需先转换为 PNG。
                try:
                    subprocess.run(
                        ["rsvg-convert", "--output", str(staged)],
                        input=render_card(template, track, art), text=True,
                        encoding="utf-8", stderr=subprocess.DEVNULL, check=True, timeout=2,
                    )
                except subprocess.SubprocessError:
                    shutil.copyfile(ASSETS / "media-empty.png", staged)
            else:
                shutil.copyfile(ASSETS / "media-empty.png", staged)
            # 在同一目录原子替换，避免 Hyprlock 读到尚未写完的图像。
            staged.replace(card)
            previous = track
        time.sleep(2)


if __name__ == "__main__":
    update_card(Path(sys.argv[1]))
