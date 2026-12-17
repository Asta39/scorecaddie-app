"""Cut cards and screens out of full-resolution app captures for the website.

Usage: python3 crop_cards.py <shots.json> <raw_dir> <out_dir>

shots.json entries: {"role", "name", "route", "screen"?, "cards": [{"name", "box": [x0, y0, x1, y1],
"radius"?, "page"?: [r, g, b], "snap"?: false}]}. "screen": false skips the whole-screen PNG
(for scrolled captures used only for their cards).
Raw captures are <raw_dir>/<role>-<name>.png (1206 x 2622, iPhone 17 at 3x).
Writes <out_dir>/<role>/<name>.png (whole screen, rounded like the device) and
<out_dir>/<role>/cards/<card>.png (each card snapped to its real edges, rounded).
A picture over 400 KB as PNG is written as .webp instead (see save_small).
"""
import json
import os
import sys

from PIL import Image, ImageChops, ImageDraw

PAGE = (242, 242, 247)  # Folio page grey, #F2F2F7
SNAP = 14  # how far (px) a box edge may be from the card's real edge
CARD_RADIUS = 66  # Folio cards: 22pt at 3x
SCREEN_RADIUS = 165  # iPhone 17 display corners: about 55pt at 3x


def _is_card_line(im, line, horizontal, lo, hi, page):
    """True when most pixels on this row/column (between lo and hi) differ from the page."""
    hits = total = 0
    for t in range(lo, hi, 3):
        px = im.getpixel((t, line) if horizontal else (line, t))
        total += 1
        if sum(abs(a - b) for a, b in zip(px[:3], page)) > 6:
            hits += 1
    return total and hits / total > 0.6


def _snap(im, box, page):
    x0, y0, x1, y1 = box
    w, h = im.size
    # Inner span to sample along, away from rounded corners.
    ix0, ix1 = x0 + (x1 - x0) // 4, x1 - (x1 - x0) // 4
    iy0, iy1 = y0 + (y1 - y0) // 4, y1 - (y1 - y0) // 4

    def first(rng, horizontal, lo, hi):
        for line in rng:
            if _is_card_line(im, line, horizontal, lo, hi, page):
                return line
        return None

    top = first(range(max(0, y0 - SNAP), min(h, y0 + SNAP)), True, ix0, ix1)
    bottom = first(range(min(h - 1, y1 + SNAP), max(0, y1 - SNAP), -1), True, ix0, ix1)
    left = first(range(max(0, x0 - SNAP), min(w, x0 + SNAP)), False, iy0, iy1)
    right = first(range(min(w - 1, x1 + SNAP), max(0, x1 - SNAP), -1), False, iy0, iy1)
    return (
        left if left is not None else x0,
        top if top is not None else y0,
        right + 1 if right is not None else x1,
        bottom + 1 if bottom is not None else y1,
    )


def round_corners(im, radius):
    """Return an RGBA copy with transparent rounded corners."""
    im = im.convert('RGBA')
    scale = 4  # draw the mask large and shrink it for smooth edges
    mask = Image.new('L', (im.width * scale, im.height * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, mask.width - 1, mask.height - 1), radius * scale, fill=255)
    mask = mask.resize(im.size, Image.LANCZOS)
    im.putalpha(ImageChops.multiply(im.getchannel('A'), mask))
    return im


def crop_card(im, box, radius=CARD_RADIUS, page=PAGE, snap=True):
    """Crop a card whose box is roughly right, snapping each edge to the card itself.

    page: the colour around the card (the page grey unless it sits on a photo).
    snap=False crops the box exactly, for regions that aren't a single card.
    """
    im = im.convert('RGB')
    box = tuple(box)
    return round_corners(im.crop(_snap(im, box, tuple(page)) if snap else box), radius)


def save_small(im, path, limit=400_000):
    """Save as PNG, or, when that is over limit bytes, as WebP next to it (same name, .webp).

    WebP is tried lossless first, then at quality 95 down to 80, alpha kept. (A palette PNG
    merged the white cards into the #F2F2F7 page.) Returns the path written.
    """
    import io

    def encode(fmt, **kw):
        buf = io.BytesIO()
        im.save(buf, fmt, **kw)
        return buf.getvalue()

    data = encode('PNG', optimize=True)
    out = path
    if len(data) > limit:
        out = os.path.splitext(path)[0] + '.webp'
        for kw in ({'lossless': True, 'quality': 80, 'method': 4}, *({'quality': q, 'method': 6, 'alpha_quality': 100} for q in (95, 92, 90, 85, 80))):
            data = encode('WEBP', **kw)
            if len(data) <= limit:
                break
    with open(out, 'wb') as f:
        f.write(data)
    return out


def main(manifest, raw_dir, out_dir):
    shots = json.load(open(manifest))
    for s in shots:
        raw = os.path.join(raw_dir, f"{s['role']}-{s['name']}.png")
        if not os.path.exists(raw):
            print('missing capture:', raw)
            continue
        im = Image.open(raw).convert('RGB')
        role_dir = os.path.join(out_dir, s['role'])
        os.makedirs(os.path.join(role_dir, 'cards'), exist_ok=True)
        if s.get('screen', True):
            written = save_small(round_corners(im, SCREEN_RADIUS), os.path.join(role_dir, f"{s['name']}.png"))
            print(os.path.relpath(written, out_dir))
        for c in s.get('cards', []):
            out = crop_card(im, c['box'], c.get('radius', CARD_RADIUS), c.get('page', PAGE), c.get('snap', True))
            written = save_small(out, os.path.join(role_dir, 'cards', f"{c['name']}.png"))
            print(f"{os.path.relpath(written, out_dir)}: {out.size[0]}x{out.size[1]}")


if __name__ == '__main__':
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
