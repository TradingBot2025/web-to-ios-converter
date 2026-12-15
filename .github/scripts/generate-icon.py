#!/usr/bin/env python3
"""Generate AppIcon (1024x1024) + LaunchLogo (512x512) PNGs for WebToiOS builds.

Logo sources, in order:
 1. LOGO_DATA_URL env (uploaded logo from the web form: data:image/...;base64,...)
 2. LOGO_URL env (explicit logo link from the form, or a data: URL)
 3. Auto-detect from APP_URL: apple-touch-icon > manifest icons > <link rel=icon>
    > /apple-touch-icon.png > /favicon.ico
 4. Fallback: theme-colour square with the app's initial letter.

Outputs (referenced by Assets.xcassets Contents.json files):
 ios-app/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png  (opaque)
 ios-app/Sources/Assets.xcassets/LaunchLogo.imageset/LaunchLogo.png  (transparent bg)
Requires Pillow (the workflows install it). macOS only helpers (qlmanage) are
guarded so the script still runs elsewhere with Pillow alone.
"""
import base64
import io
import json
import os
import re
import urllib.parse
import urllib.request
from PIL import Image, ImageDraw, ImageFont

APP_NAME = (os.environ.get("APP_NAME") or "WebToiOS").strip() or "WebToiOS"
APP_URL = (os.environ.get("APP_URL") or "").strip()
THEME = (os.environ.get("THEME_COLOR") or "#0b7a6e").strip()
if not re.fullmatch(r"#[0-9a-fA-F]{6}", THEME):
    THEME = "#0b7a6e"
ICON_OUT = "ios-app/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
LAUNCH_OUT = "ios-app/Sources/Assets.xcassets/LaunchLogo.imageset/LaunchLogo.png"
UA = {"User-Agent": "Mozilla/5.0 (WebToiOS-IconBot)"}


def theme_rgb():
    return tuple(int(THEME[i:i + 2], 16) for i in (1, 3, 5))


def fetch(url, limit=5000000):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=10) as r:
        data = r.read(limit + 1)
    if len(data) > limit:
        raise ValueError("download too large")
    return data


def open_image(data):
    try:
        im = Image.open(io.BytesIO(data))
        im.load()
        return im
    except Exception:
        if b"<svg" in data[:300].lower():
            # Rasterise SVG with macOS QuickLook thumbnails.
            import subprocess
            import tempfile
            with tempfile.TemporaryDirectory() as td:
                p = os.path.join(td, "logo.svg")
                with open(p, "wb") as f:
                    f.write(data)
                subprocess.run(["qlmanage", "-t", "-s", "1024", "-o", td, p],
                               check=True, capture_output=True, timeout=60)
                im = Image.open(os.path.join(td, "logo.svg.png"))
                im.load()
                return im.copy()
        raise


def decode_data_url(s):
    m = re.match(r"^data:image/[^;]+;base64,(.*)$", s.strip(), re.S)
    if not m:
        raise ValueError("bad data URL")
    return base64.b64decode(m.group(1))


def auto_candidates():
    out = []
    if not APP_URL:
        return out
    base = urllib.parse.urlparse(APP_URL)
    origin = base.scheme + "://" + base.netloc

    def add(href, score):
        if href:
            out.append((score, urllib.parse.urljoin(APP_URL, href)))

    html = ""
    try:
        html = fetch(APP_URL, 2000000).decode("utf-8", "ignore")
    except Exception as e:
        print("ICON: could not fetch site to auto-detect logo (%s)" % e)
    for m in re.finditer(r"<link[^>]+>", html, re.I):
        tag = m.group(0)
        attrs = dict((k.lower(), v) for k, v in
                     re.findall(r"([\w-]+)\s*=\s*[\"']([^\"']*)[\"']", tag))
        rel = attrs.get("rel", "").lower()
        href = attrs.get("href", "")
        if "apple-touch-icon" in rel:
            add(href, 100)
        elif rel == "manifest":
            try:
                man = json.loads(fetch(urllib.parse.urljoin(APP_URL, href), 500000))
                for ic in man.get("icons", []) or []:
                    sizes = [int(x) for x in re.findall(r"\d+", str(ic.get("sizes", "")))]
                    add(ic.get("src", ""), min(90, max(sizes) if sizes else 10))
            except Exception:
                pass
        elif rel in ("icon", "shortcut icon"):
            add(href, 60)
    add(origin + "/apple-touch-icon.png", 30)
    add(origin + "/favicon.ico", 10)
    out.sort(key=lambda t: -t[0])
    seen = set()
    uniq = []
    for _s, u in out:
        if u not in seen:
            seen.add(u)
            uniq.append(u)
    return uniq


def source_image():
    data_url = (os.environ.get("LOGO_DATA_URL") or "").strip()
    if data_url:
        try:
            return open_image(decode_data_url(data_url)), "uploaded logo"
        except Exception as e:
            print("ICON: uploaded logo unusable (%s), falling back" % e)
    logo_url = (os.environ.get("LOGO_URL") or "").strip()
    if logo_url:
        try:
            if logo_url.startswith("data:"):
                return open_image(decode_data_url(logo_url)), "logo data URL"
            return open_image(fetch(logo_url)), logo_url
        except Exception as e:
            print("ICON: logo URL failed (%s), trying website icons" % e)
    for cand in auto_candidates():
        try:
            im = open_image(fetch(cand))
            if max(im.size) < 48:
                continue
            print("ICON: auto-detected logo %s (%sx%s)" % (cand, im.width, im.height))
            return im, cand
        except Exception:
            continue
    return None, ""


def fit_square(im, size, bg=None):
    """Pad (never crop) the image to a square of `size` px, centred."""
    im = im.convert("RGBA")
    canvas = Image.new("RGBA", (size, size), bg if bg else (0, 0, 0, 0))
    scale = size / float(max(im.size))
    nw = max(1, int(round(im.width * scale)))
    nh = max(1, int(round(im.height * scale)))
    resized = im.resize((nw, nh), Image.LANCZOS)
    canvas.alpha_composite(resized, ((size - nw) // 2, (size - nh) // 2))
    return canvas


def letter_image(size):
    im = Image.new("RGBA", (size, size), theme_rgb() + (255,))
    letter = APP_NAME.strip()[0].upper() if APP_NAME.strip() else "W"
    font = None
    for path in ("/System/Library/Fonts/Supplemental/Arial Bold.ttf",
                 "/System/Library/Fonts/Supplemental/Arial.ttf",
                 "/System/Library/Fonts/Helvetica.ttc",
                 "/Library/Fonts/Arial.ttf"):
        if os.path.exists(path):
            try:
                font = ImageFont.truetype(path, int(size * 0.55))
                break
            except Exception:
                pass
    if font is None:
        try:
            font = ImageFont.load_default(size=int(size * 0.55))
        except Exception:
            font = ImageFont.load_default()
    d = ImageDraw.Draw(im)
    d.text((size / 2, size / 2), letter, font=font,
           fill=(255, 255, 255, 255), anchor="mm")
    return im


def main():
    for p in (ICON_OUT, LAUNCH_OUT):
        d = os.path.dirname(p)
        if d:
            os.makedirs(d, exist_ok=True)
    im, src = source_image()
    if im is not None:
        print("ICON: using logo from %s" % src)
        icon = fit_square(im, 1024, theme_rgb() + (255,))  # opaque: iOS requirement
        launch = fit_square(im, 512, None)
    else:
        print("ICON: no logo found - generating icon from app initial + theme colour")
        icon = letter_image(1024)
        launch = letter_image(512)
    icon.convert("RGB").save(ICON_OUT, "PNG")
    launch.save(LAUNCH_OUT, "PNG")
    print("ICON: wrote %s and %s" % (ICON_OUT, LAUNCH_OUT))


if __name__ == "__main__":
    main()
