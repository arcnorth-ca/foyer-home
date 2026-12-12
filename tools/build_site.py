#!/usr/bin/env python3
"""Builds Foyer Home's website (foyerhome.arcnorth.ca, on GitHub Pages) into site/.

  python3 tools/build_site.py          (needs: pip install pillow fonttools brotli)

The page is site-src/index.html, Foyer TV's site's sister. This fills in the version and "What's
new" (from VERSION and CHANGELOG.md, so the site never goes stale), makes web-sized pictures of
the screenshots (docs/screenshots) and scenes, and trims the font to what a web page needs. The
"Website" workflow runs it on every push to dev that touches any of those, and publishes it.
"""
import html
import json
import re
import shutil
from pathlib import Path

from fontTools import subset
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "site"

# The scenes and where the tablet puts the clock on a 16:10 screen, as placeClock() in
# lib/scenes.dart works it out: the bottom of the digits (baseline), the clock's size, the
# cut-out strip in front (front, or None), and the hours each one stands for on the page.
SCENES = [
    ("meadow", "Misty meadow", "Sunrise", 490, 400, 310, 5, 8),
    ("mistforest", "Misty forest", "Morning", 490, 400, None, 8, 11),
    ("matterhorn", "Matterhorn", "Midday", 490, 400, None, 11, 13),
    ("lakeland", "Mountain lake", "Afternoon", 487, 400, 150, 13, 16),
    ("beach", "Palm beach", "Golden hour", 490, 400, 280, 16, 18),
    ("volcano", "Volcano at dusk", "Dusk", 585, 400, 400, 18, 20),
    ("starlake", "Starry lake", "Night", 490, 400, None, 20, 24),
    ("badlands", "Starry badlands", "Late night", 460, 372, 300, 0, 5),
]

SHOTS = ["main-floor", "clock", "clock-rain", "panel-lock", "panel-new-schedule", "pin-unlock", "setup-scan"]


def web_picture(src: Path, dst: Path, width: int, quality: int = 80):
    im = Image.open(src)
    alpha = "A" in im.getbands() or "transparency" in im.info
    im = im.convert("RGBA" if alpha else "RGB")
    if im.width > width:
        im = im.resize((width, round(im.height * width / im.width)), Image.LANCZOS)
    dst.parent.mkdir(parents=True, exist_ok=True)
    im.save(dst, "WEBP", quality=quality, method=6)


def fonts():
    (OUT / "fonts").mkdir(parents=True, exist_ok=True)
    for weight, name in [(200, "ExtraLight"), (400, "Regular"), (500, "Medium"), (600, "SemiBold"), (700, "Bold"), (800, "ExtraBold")]:
        opts = subset.Options()
        opts.flavor = "woff2"
        opts.layout_features = ["kern", "liga", "tnum"]
        opts.name_IDs = []
        opts.notdef_outline = True
        font = subset.load_font(str(ROOT / "fonts" / f"PlusJakartaSans-{name}.ttf"), opts)
        s = subset.Subsetter(opts)
        # Latin, French accents, punctuation, arrows
        s.populate(unicodes=list(range(0x20, 0x7F)) + list(range(0xA0, 0x180)) + [0x2013, 0x2014, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2026, 0x2192, 0x00B0])
        s.subset(font)
        subset.save_font(font, str(OUT / "fonts" / f"jakarta-{weight}.woff2"), opts)


def inline_md(t: str) -> str:
    t = html.escape(t, quote=False)
    t = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", t)
    t = re.sub(r"`(.+?)`", r"<code>\1</code>", t)
    return re.sub(r"\[(.+?)\]\((https?://[^)]+)\)", r'<a href="\2">\1</a>', t)


def whats_new(n: int = 3) -> str:
    """The newest n versions in CHANGELOG.md (sections like "## 1.5.0"; "## Next" is skipped)."""
    text = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    # versions with a list of changes (a version that only fixed a release has none)
    parts = [p for p in re.split(r"^## ", text, flags=re.M)[1:] if re.match(r"\d", p) and re.search(r"^- ", p, flags=re.M)][:n]
    out = []
    for p in parts:
        lines = p.strip().splitlines()
        ver = lines[0].strip()
        body, in_list, para = [], False, []

        def end_para():
            if para:
                body.append(f"<p>{inline_md(' '.join(para))}</p>")
                para.clear()

        for ln in lines[1:]:
            ln = ln.rstrip()
            m = re.match(r"^\*\*(.+?)\*\*\s*$", ln)
            if m:
                end_para()
                if in_list:
                    body.append("</ul>")
                    in_list = False
                body.append(f"<h4>{html.escape(m.group(1))}</h4>")
            elif ln.startswith("- "):
                end_para()
                if not in_list:
                    body.append("<ul>")
                    in_list = True
                body.append(f"<li>{inline_md(ln[2:])}</li>")
            elif ln.strip() and in_list and body:
                body[-1] = body[-1][:-5] + " " + inline_md(ln.strip()) + "</li>"
            elif ln.strip():
                para.append(ln.strip())
            else:
                end_para()
        end_para()
        if in_list:
            body.append("</ul>")
        out.append(f'<article><h3>{html.escape(ver)}</h3>{"".join(body)}</article>')
    return "\n      ".join(out)


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir()
    version = (ROOT / "VERSION").read_text().strip()

    for name in SHOTS:
        web_picture(ROOT / "docs/screenshots" / f"{name}.jpg", OUT / "img" / f"{name}.webp", 1600)
    for key, *_ in SCENES:
        web_picture(ROOT / "scenes" / f"{key}.jpg", OUT / "scenes" / f"{key}.webp", 1920, 78)
        web_picture(ROOT / "scenes" / f"{key}.jpg", OUT / "scenes" / f"{key}-small.webp", 480, 74)
        front = ROOT / "scenes" / f"{key}-front.webp"
        if front.exists():
            shutil.copy2(front, OUT / "scenes" / front.name)
    Image.open(ROOT / "docs/icon.png").convert("RGBA").resize((192, 192), Image.LANCZOS).save(OUT / "icon.png")
    fonts()

    scenes_json = json.dumps([
        {"key": k, "name": n, "when": w, "baseline": b, "size": size, "front": front, "from": a, "to": z}
        for k, n, w, b, size, front, a, z in SCENES
    ])
    buttons = "".join(
        f'<button class="scene" type="button" data-key="{k}" aria-pressed="false">'
        f'<img src="scenes/{k}-small.webp" width="480" height="270" loading="lazy" alt="">'
        f"<span>{html.escape(n)}<small>{html.escape(w)}</small></span></button>"
        for k, n, w, *_ in SCENES
    )
    page = (ROOT / "site-src/index.html").read_text(encoding="utf-8")
    page = (page.replace("{{VERSION}}", html.escape(version))
                .replace("{{WHATSNEW}}", whats_new())
                .replace("{{SCENES_JSON}}", scenes_json)
                .replace("{{SCENE_BUTTONS}}", buttons))
    left = re.search(r"\{\{[A-Z_]+\}\}", page)
    if left:
        raise SystemExit("unfilled placeholder " + left.group(0))
    (OUT / "index.html").write_text(page, encoding="utf-8")
    (OUT / ".nojekyll").write_text("")
    size = sum(f.stat().st_size for f in OUT.rglob("*") if f.is_file())
    print(f"site/ built for Foyer Home {version}: {size // 1024} KB")


if __name__ == "__main__":
    main()
