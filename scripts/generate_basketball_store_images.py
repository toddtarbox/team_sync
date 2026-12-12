#!/usr/bin/env python3
"""
TeamSync Basketball - App Store & Google Play Store Image Generator

Transforms raw app screenshots from `screenshots/basketball/raw/` into
framed, captioned marketing images for:
  - Apple App Store:
      * Product Page Header        (3840 x 1646, 21:9 — Art Safe Area 1646 x 661)
      * Search Results Asset       (3840 x 2560, 3:2  — Art Safe Area 2168 x 1030)
      * Universal Header & Search  (5244 x 2950, 16:9 — Art Safe Area 1402 x 962)
      * iPhone Duo Outer (Folded)  (1398 x 2034)
      * iPhone Duo Inner (Unfolded)(2007 x 2853)
      * iPhone 6.1"                (1179 x 2556)
      * iPhone 6.3"                (1206 x 2622)
      * iPhone 6.5" / 6.7"         (1290 x 2796)
      * iPhone 6.9"                (1320 x 2868)
      * iPad Pro 13"               (2064 x 2752)
  - Google Play Store:
      * Phone                      (1080 x 1920)
      * 7-inch Tablet              (1200 x 1920)
      * 10-inch Tablet             (1600 x 2560)
      * Feature Graphic            (1024 x 500)
      * High-Res App Icon          (512 x 512)
"""

import math
import os
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

PROJECT_ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = PROJECT_ROOT / "screenshots" / "basketball" / "raw"
OUT_DIR = PROJECT_ROOT / "screenshots" / "basketball" / "store_ready"
ICON_PATH = PROJECT_ROOT / "assets" / "images" / "pngs" / "basketball_icon_no_background.png"

SLIDES = [
    {
        "id": "01_team_home",
        "badge": "TEAMSYNC BASKETBALL",
        "headline": "Complete Basketball\nTeam Hub",
        "subheadline": "Track Records, Analytics, Schedule & Trophies in One Place",
        "accent": (255, 122, 0),
    },
    {
        "id": "02_live_game_box_score",
        "badge": "LIVE COURTSIDE SCORING",
        "headline": "1-Tap Stats & Quarter\nBox Scores",
        "subheadline": "Log 2PT, 3PT, FT, Rebounds, Assists, Steals & Blocks Live",
        "accent": (255, 145, 0),
    },
    {
        "id": "03_season_stats",
        "badge": "DEEP SHOT ANALYTICS",
        "headline": "Season Shooting &\nTeam Analytics",
        "subheadline": "Compare Points, 3PT%, FG%, FT%, Rebounds & Turnovers",
        "accent": (255, 110, 20),
    },
    {
        "id": "04_record_holders",
        "badge": "ALL-TIME RECORD BOOK",
        "headline": "Game, Season &\nCareer Leaders",
        "subheadline": "Automatic Leaderboards for Every Basketball Stat Category",
        "accent": (255, 160, 0),
    },
    {
        "id": "05_season_schedule",
        "badge": "SEASON & TOURNAMENT HUB",
        "headline": "Full Schedule,\nResults & Awards",
        "subheadline": "Review Box Scores, Championships & Season Milestones",
        "accent": (255, 122, 0),
    },
    {
        "id": "06_player_profile",
        "badge": "RECRUITING & FAN SHARING",
        "headline": "Shareable Player\nProfiles & Cards",
        "subheadline": "Career Stats, Highlights, Awards & QR Team Web Sharing",
        "accent": (255, 140, 0),
    },
]

STORE_TARGETS = [
    # (relative_dir, width, height, source_type, is_tablet)
    ("app_store/iphone_6.3", 1206, 2622, "phone", False),
    ("app_store/iphone_6.1", 1179, 2556, "phone", False),
    ("app_store/iphone_6.5", 1290, 2796, "phone", False),
    ("app_store/iphone_6.9", 1320, 2868, "phone", False),
    ("app_store/iphone_duo_outer", 1398, 2034, "duo_outer", False),
    ("app_store/iphone_duo_inner", 2007, 2853, "duo_inner", True),
    ("app_store/ipad_13", 2064, 2752, "tablet", True),
    ("google_play/phone", 1080, 1920, "phone", False),
    ("google_play/tablet_7", 1200, 1920, "tablet", True),
    ("google_play/tablet_10", 1600, 2560, "tablet", True),
]

APP_STORE_CREATIVE_ASSETS = [
    # (filename, width, height, safe_x0, safe_y0, safe_x1, safe_y1, label)
    (
        "product_page_header_3840x1646.png",
        3840,
        1646,
        1097,
        493,
        2743,
        1154,
        "App Store Product Page Header (21:9 • 3840×1646 • Safe Area 1646×661)",
    ),
    (
        "search_results_3840x2560.png",
        3840,
        2560,
        836,
        765,
        3004,
        1795,
        "App Store Search Results Asset (3:2 • 3840×2560 • Safe Area 2168×1030)",
    ),
    (
        "universal_header_search_5244x2950.png",
        5244,
        2950,
        1921,
        660,
        3323,
        1622,
        "App Store Universal Header & Search Asset (16:9 • 5244×2950 • Safe Area 1402×962)",
    ),
]


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    bold_candidates = [
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "/System/Library/Fonts/Supplemental/Arial Black.ttf",
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/HelveticaNeue.ttc",
    ]
    reg_candidates = [
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/Helvetica.ttc",
    ]
    candidates = bold_candidates if bold else reg_candidates
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size=size)
            except Exception:
                continue
    return ImageFont.load_default()


def create_arena_background(width: int, height: int, accent_rgb: tuple[int, int, int]) -> Image.Image:
    """Creates a dark basketball arena gradient background with court lines and orange glow."""
    # Render at 1/4 resolution for fast smooth gradient then upscale
    gw = max(64, width // 4)
    gh = max(64, height // 4)
    grad = Image.new("RGB", (gw, gh))
    pixels = grad.load()

    top_color = (12, 16, 33)      # Deep arena midnight navy
    mid_color = (20, 24, 46)      # Rich dark slate navy
    bot_color = (28, 17, 14)      # Warm hardwood dark umber

    cx, cy = gw * 0.5, gh * 0.42
    max_dist = math.hypot(gw, gh) * 0.58

    for y in range(gh):
        t = y / max(1, gh - 1)
        if t < 0.55:
            lt = t / 0.55
            r = int(top_color[0] * (1 - lt) + mid_color[0] * lt)
            g = int(top_color[1] * (1 - lt) + mid_color[1] * lt)
            b = int(top_color[2] * (1 - lt) + mid_color[2] * lt)
        else:
            lt = (t - 0.55) / 0.45
            r = int(mid_color[0] * (1 - lt) + bot_color[0] * lt)
            g = int(mid_color[1] * (1 - lt) + bot_color[1] * lt)
            b = int(mid_color[2] * (1 - lt) + bot_color[2] * lt)

        for x in range(gw):
            d = math.hypot(x - cx, y - cy)
            glow = max(0.0, 1.0 - (d / max_dist)) ** 2.2
            pr = min(255, int(r + accent_rgb[0] * glow * 0.34))
            pg = min(255, int(g + accent_rgb[1] * glow * 0.24))
            pb = min(255, int(b + accent_rgb[2] * glow * 0.12))
            pixels[x, y] = (pr, pg, pb)

    bg = grad.resize((width, height), Image.Resampling.BICUBIC).convert("RGBA")

    # Draw subtle basketball court lines overlay
    overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    line_color = (accent_rgb[0], accent_rgb[1], accent_rgb[2], 26)
    stroke = max(2, width // 380)

    # Top 3-point arc motif
    arc_r = int(width * 0.68)
    draw.ellipse(
        [width // 2 - arc_r, -int(arc_r * 1.15), width // 2 + arc_r, int(arc_r * 0.55)],
        outline=line_color,
        width=stroke,
    )
    # Center court circle behind device
    cc_r = int(width * 0.36)
    cc_y = int(height * 0.48)
    draw.ellipse(
        [width // 2 - cc_r, cc_y - cc_r, width // 2 + cc_r, cc_y + cc_r],
        outline=(255, 255, 255, 16),
        width=stroke,
    )
    # Bottom court key lines
    key_w = int(width * 0.52)
    draw.rounded_rectangle(
        [width // 2 - key_w // 2, int(height * 0.72), width // 2 + key_w // 2, height + 40],
        radius=24,
        outline=line_color,
        width=stroke,
    )

    return Image.alpha_composite(bg, overlay)


def round_corners(im: Image.Image, radius: int) -> Image.Image:
    mask = Image.new("L", im.size, 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle([0, 0, im.size[0], im.size[1]], radius=radius, fill=255)
    out = im.convert("RGBA")
    out.putalpha(mask)
    return out


def build_device_mockup(
    raw_shot: Image.Image,
    target_screen_w: int,
    target_screen_h: int,
    is_tablet: bool,
    is_foldable_inner: bool = False,
) -> Image.Image:
    """Wraps a raw screenshot in a sleek titanium hardware frame with shadow."""
    # Crop or fit raw screenshot cleanly to target aspect ratio
    src_w, src_h = raw_shot.size
    target_ratio = target_screen_w / target_screen_h
    src_ratio = src_w / src_h

    if abs(src_ratio - target_ratio) > 0.01:
        if src_ratio > target_ratio:
            new_w = int(src_h * target_ratio)
            left = (src_w - new_w) // 2
            cropped = raw_shot.crop((left, 0, left + new_w, src_h))
        else:
            new_h = int(src_w / target_ratio)
            cropped = raw_shot.crop((0, 0, src_w, min(src_h, new_h)))
    else:
        cropped = raw_shot

    screen_img = cropped.resize((target_screen_w, target_screen_h), Image.Resampling.LANCZOS)

    bezel = max(14, int(target_screen_w * (0.024 if is_foldable_inner else (0.028 if is_tablet else 0.034))))
    outer_bezel = max(4, bezel // 4)
    screen_radius = int(target_screen_w * (0.042 if is_foldable_inner else (0.036 if is_tablet else 0.075)))
    frame_radius = screen_radius + bezel

    frame_w = target_screen_w + bezel * 2
    frame_h = target_screen_h + bezel * 2

    shadow_pad = int(frame_w * 0.09)
    canvas_w = frame_w + shadow_pad * 2
    canvas_h = frame_h + shadow_pad * 2

    canvas = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))

    # Drop shadow
    shadow = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(shadow)
    sdraw.rounded_rectangle(
        [
            shadow_pad + 4,
            shadow_pad + int(bezel * 0.9),
            shadow_pad + frame_w - 4,
            shadow_pad + frame_h + int(bezel * 0.9),
        ],
        radius=frame_radius,
        fill=(0, 0, 0, 175),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=max(12, shadow_pad // 3)))
    canvas = Image.alpha_composite(canvas, shadow)

    # Outer metallic titanium rim
    frame_layer = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
    fdraw = ImageDraw.Draw(frame_layer)
    fx0, fy0 = shadow_pad, shadow_pad
    fx1, fy1 = shadow_pad + frame_w, shadow_pad + frame_h

    fdraw.rounded_rectangle(
        [fx0, fy0, fx1, fy1],
        radius=frame_radius,
        fill=(56, 62, 76, 255),
        outline=(255, 165, 70, 160),
        width=max(2, outer_bezel // 2),
    )

    # Inner dark bezel
    fdraw.rounded_rectangle(
        [fx0 + outer_bezel, fy0 + outer_bezel, fx1 - outer_bezel, fy1 - outer_bezel],
        radius=max(8, frame_radius - outer_bezel),
        fill=(14, 16, 22, 255),
    )

    # Paste rounded screen
    rounded_screen = round_corners(screen_img, screen_radius)
    sx0 = fx0 + bezel
    sy0 = fy0 + bezel
    frame_layer.paste(rounded_screen, (sx0, sy0), rounded_screen)

    # Subtle foldable inner-display hinge light reflection & top/bottom hinge caps for iPhone Duo Inner
    if is_foldable_inner:
        hinge_x = sx0 + target_screen_w // 2
        hinge_layer = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
        hdraw = ImageDraw.Draw(hinge_layer)
        hdraw.line([(hinge_x - 2, sy0), (hinge_x - 2, sy0 + target_screen_h)], fill=(0, 0, 0, 26), width=2)
        hdraw.line([(hinge_x + 1, sy0), (hinge_x + 1, sy0 + target_screen_h)], fill=(255, 255, 255, 24), width=2)
        cap_w = max(14, bezel)
        cap_h = max(4, outer_bezel)
        hdraw.rounded_rectangle(
            [hinge_x - cap_w // 2, fy0 + 2, hinge_x + cap_w // 2, fy0 + 2 + cap_h],
            radius=2,
            fill=(95, 104, 124, 220),
        )
        hdraw.rounded_rectangle(
            [hinge_x - cap_w // 2, fy1 - 2 - cap_h, hinge_x + cap_w // 2, fy1 - 2],
            radius=2,
            fill=(95, 104, 124, 220),
        )
        frame_layer = Image.alpha_composite(frame_layer, hinge_layer)
        fdraw = ImageDraw.Draw(frame_layer)

    # Dynamic Island (for phone / iPhone Duo outer)
    if not is_tablet:
        island_w = int(target_screen_w * 0.25)
        island_h = max(18, int(target_screen_h * 0.017))
        ix0 = sx0 + (target_screen_w - island_w) // 2
        iy0 = sy0 + int(target_screen_h * 0.008)
        fdraw.rounded_rectangle(
            [ix0, iy0, ix0 + island_w, iy0 + island_h],
            radius=island_h // 2,
            fill=(12, 13, 18, 255),
        )

    # Home indicator pill at bottom
    pill_w = int(target_screen_w * (0.24 if is_tablet else 0.34))
    pill_h = max(5, int(target_screen_h * 0.0045))
    px0 = sx0 + (target_screen_w - pill_w) // 2
    py0 = sy0 + target_screen_h - pill_h * 3
    fdraw.rounded_rectangle(
        [px0, py0, px0 + pill_w, py0 + pill_h],
        radius=pill_h // 2,
        fill=(30, 30, 38, 160),
    )

    return Image.alpha_composite(canvas, frame_layer)


def render_marketing_slide(
    raw_shot: Image.Image,
    slide: dict,
    out_w: int,
    out_h: int,
    is_tablet: bool,
    icon_img: Image.Image | None,
    source_type: str = "phone",
) -> Image.Image:
    accent = slide["accent"]
    canvas = create_arena_background(out_w, out_h, accent)
    draw = ImageDraw.Draw(canvas)

    # Scale typography against both width and height so compact aspect ratios
    # like iPhone Duo Outer (1398 x 2034) leave generous room for the device frame.
    scale_w = min(out_w, int(out_h * (0.76 if is_tablet else 0.54)))
    badge_font_size = max(18, int(scale_w * (0.022 if is_tablet else 0.026)))
    title_font_size = max(34, int(scale_w * (0.052 if is_tablet else 0.064)))
    sub_font_size = max(20, int(scale_w * (0.025 if is_tablet else 0.031)))

    badge_font = load_font(badge_font_size, bold=True)
    title_font = load_font(title_font_size, bold=True)
    sub_font = load_font(sub_font_size, bold=False)

    top_cursor = int(out_h * (0.038 if source_type == "duo_outer" else (0.042 if is_tablet else 0.052)))

    # 1. Draw Top Pill Badge (with optional basketball icon)
    badge_text = slide["badge"]
    bbox = draw.textbbox((0, 0), badge_text, font=badge_font)
    tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
    icon_size = int(th * 1.45) if icon_img is not None else 0
    pad_x = int(scale_w * 0.028)
    pad_y = int(th * 0.55)
    pill_w = tw + pad_x * 2 + (icon_size + 12 if icon_size else 0)
    pill_h = th + pad_y * 2
    px0 = (out_w - pill_w) // 2
    py0 = top_cursor

    draw.rounded_rectangle(
        [px0, py0, px0 + pill_w, py0 + pill_h],
        radius=pill_h // 2,
        fill=(255, 122, 0, 38),
        outline=(accent[0], accent[1], accent[2], 210),
        width=max(2, out_w // 450),
    )

    text_x = px0 + pad_x
    if icon_img is not None and icon_size > 0:
        small_icon = icon_img.resize((icon_size, icon_size), Image.Resampling.LANCZOS)
        iy = py0 + (pill_h - icon_size) // 2
        canvas.paste(small_icon, (text_x, iy), small_icon)
        text_x += icon_size + 12

    draw.text(
        (text_x, py0 + pad_y - bbox[1]),
        badge_text,
        font=badge_font,
        fill=(255, 196, 112, 255),
    )

    top_cursor = py0 + pill_h + int(out_h * 0.016)

    # 2. Draw Headline (multi-line centered)
    headline_lines = slide["headline"].split("\n")
    line_spacing = int(title_font_size * 0.22)
    for line in headline_lines:
        lb = draw.textbbox((0, 0), line, font=title_font)
        lw, lh = lb[2] - lb[0], lb[3] - lb[1]
        lx = (out_w - lw) // 2
        # Subtle text shadow
        draw.text(
            (lx, top_cursor - lb[1] + 3),
            line,
            font=title_font,
            fill=(0, 0, 0, 140),
        )
        draw.text(
            (lx, top_cursor - lb[1]),
            line,
            font=title_font,
            fill=(255, 255, 255, 255),
        )
        top_cursor += lh + line_spacing

    top_cursor += int(out_h * 0.007)

    # 3. Draw Subheadline
    sub_text = slide["subheadline"]
    sb = draw.textbbox((0, 0), sub_text, font=sub_font)
    sw, sh = sb[2] - sb[0], sb[3] - sb[1]
    draw.text(
        ((out_w - sw) // 2, top_cursor - sb[1]),
        sub_text,
        font=sub_font,
        fill=(205, 214, 235, 235),
    )

    top_cursor += sh + int(out_h * 0.022)

    # 4. Compute device screen area in remaining vertical space
    avail_h = out_h - top_cursor - int(out_h * 0.030)
    avail_w = int(out_w * (0.84 if is_tablet else 0.80))

    raw_aspect = raw_shot.size[0] / raw_shot.size[1]
    # Fit screen inside avail_w x avail_h accounting for bezel (~1.08x)
    max_screen_h = int(avail_h * 0.92)
    max_screen_w = int(avail_w * 0.92)

    if max_screen_h * raw_aspect <= max_screen_w:
        screen_h = max_screen_h
        screen_w = int(screen_h * raw_aspect)
    else:
        screen_w = max_screen_w
        screen_h = int(screen_w / raw_aspect)

    mockup = build_device_mockup(
        raw_shot,
        screen_w,
        screen_h,
        is_tablet=is_tablet,
        is_foldable_inner=(source_type == "duo_inner"),
    )
    mx = (out_w - mockup.size[0]) // 2
    my = top_cursor + (avail_h - mockup.size[1]) // 2

    canvas.alpha_composite(mockup, (mx, max(top_cursor - 10, my)))
    return canvas.convert("RGB")


def generate_app_store_creative_asset(
    width: int,
    height: int,
    safe_x0: int,
    safe_y0: int,
    safe_x1: int,
    safe_y1: int,
    icon_img: Image.Image | None,
    shot_primary: Image.Image,
    shot_secondary: Image.Image,
    shot_duo_inner: Image.Image | None = None,
) -> Image.Image:
    """
    Generates an App Store Connect Creative Asset (Product Page Header, Search Results,
    or Universal 16:9 Asset). All essential branding, copy, and hero device mockups are
    placed strictly inside Apple's Art Safe Area [safe_x0..safe_x1, safe_y0..safe_y1],
    while atmospheric court visuals extend edge-to-edge across the Auxiliary Art Area.
    """
    accent = (255, 122, 0)
    canvas = create_arena_background(width, height, accent)
    draw = ImageDraw.Draw(canvas)

    # Subtle auxiliary court perimeter rings so wide/tall crops have rich depth
    aux_overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    adraw = ImageDraw.Draw(aux_overlay)
    ring_stroke = max(3, width // 640)
    cx, cy = (safe_x0 + safe_x1) // 2, (safe_y0 + safe_y1) // 2
    for radius_mult, alpha in [(0.44, 22), (0.62, 16), (0.82, 12)]:
        rx = int(width * radius_mult)
        ry = int(height * radius_mult)
        adraw.ellipse(
            [cx - rx, cy - ry, cx + rx, cy + ry],
            outline=(255, 145, 40, alpha),
            width=ring_stroke,
        )
    canvas = Image.alpha_composite(canvas, aux_overlay)
    draw = ImageDraw.Draw(canvas)

    safe_w = safe_x1 - safe_x0
    safe_h = safe_y1 - safe_y0

    # Layout inside Art Safe Area: Left 55% = Brand & Headline, Right 45% = Device Showcase
    pad_in = int(min(safe_w, safe_h) * 0.04)
    left_x = safe_x0 + pad_in
    left_w = int(safe_w * 0.54) - pad_in
    right_x0 = safe_x0 + int(safe_w * 0.55)
    right_w = safe_x1 - right_x0 - pad_in

    # Scale typography proportionally to safe area height & left column width
    scale_ref = min(safe_h, int(left_w * 0.85))
    icon_box = max(56, int(scale_ref * 0.145))
    kicker_size = max(18, int(scale_ref * 0.040))
    sub_kicker_size = max(24, int(scale_ref * 0.056))
    hero_size = max(42, int(scale_ref * 0.105))
    tagline_size = max(20, int(scale_ref * 0.044))
    chip_size = max(16, int(scale_ref * 0.034))

    kicker_font = load_font(kicker_size, bold=True)
    sub_kicker_font = load_font(sub_kicker_size, bold=True)
    hero_font = load_font(hero_size, bold=True)
    tagline_font = load_font(tagline_size, bold=False)
    chip_font = load_font(chip_size, bold=True)

    # Calculate total vertical height of left stack to center vertically inside safe area
    hero_lines = ["Live Box Scores,", "Shooting Stats & Records"]
    hero_line_h = draw.textbbox((0, 0), hero_lines[0], font=hero_font)[3]
    total_left_h = (
        icon_box
        + int(scale_ref * 0.05)
        + (hero_line_h * 2 + int(scale_ref * 0.03))
        + int(scale_ref * 0.04)
        + tagline_size
        + int(scale_ref * 0.06)
        + int(chip_size * 2.1)
    )
    cursor_y = safe_y0 + max(pad_in, (safe_h - total_left_h) // 2)

    # 1. App Icon + Brand Header inside Safe Area
    if icon_img is not None:
        ic = icon_img.resize((icon_box, icon_box), Image.Resampling.LANCZOS)
        draw.rounded_rectangle(
            [left_x, cursor_y, left_x + icon_box, cursor_y + icon_box],
            radius=max(14, icon_box // 4),
            fill=(255, 122, 0, 52),
            outline=(255, 155, 30, 220),
            width=max(2, icon_box // 28),
        )
        canvas.paste(ic, (left_x, cursor_y), ic)

    brand_text_x = left_x + icon_box + int(icon_box * 0.24)
    draw.text(
        (brand_text_x, cursor_y + int(icon_box * 0.10)),
        "TEAMSYNC SPORTS ANALYTICS",
        font=kicker_font,
        fill=(255, 184, 96, 255),
    )
    draw.text(
        (brand_text_x, cursor_y + int(icon_box * 0.46)),
        "BASKETBALL EDITION",
        font=sub_kicker_font,
        fill=(255, 255, 255, 255),
    )

    cursor_y += icon_box + int(scale_ref * 0.055)

    # 2. Main Campaign Headline
    for line in hero_lines:
        lb = draw.textbbox((0, 0), line, font=hero_font)
        lh = lb[3] - lb[1]
        draw.text(
            (left_x, cursor_y - lb[1] + 3),
            line,
            font=hero_font,
            fill=(0, 0, 0, 155),
        )
        draw.text(
            (left_x, cursor_y - lb[1]),
            line,
            font=hero_font,
            fill=(255, 255, 255, 255),
        )
        cursor_y += lh + int(scale_ref * 0.026)

    cursor_y += int(scale_ref * 0.025)

    # 3. Subtitle
    tagline = "Courtside Stats, Leaderboards & Team Hub"
    tb = draw.textbbox((0, 0), tagline, font=tagline_font)
    draw.text(
        (left_x, cursor_y - tb[1]),
        tagline,
        font=tagline_font,
        fill=(210, 220, 240, 245),
    )
    cursor_y += (tb[3] - tb[1]) + int(scale_ref * 0.055)

    # 4. Feature Pills (strictly within safe area)
    chips = ["1-Tap Court Scoring", "FG% • 3PT% • FT%", "iPhone Duo Ready"]
    chip_x = left_x
    chip_pad_x = max(14, int(chip_size * 0.8))
    chip_pad_y = max(8, int(chip_size * 0.48))
    for chip in chips:
        cb = draw.textbbox((0, 0), chip, font=chip_font)
        cw = (cb[2] - cb[0]) + chip_pad_x * 2
        ch = (cb[3] - cb[1]) + chip_pad_y * 2
        if chip_x + cw > safe_x0 + int(safe_w * 0.56):
            break
        draw.rounded_rectangle(
            [chip_x, cursor_y, chip_x + cw, cursor_y + ch],
            radius=ch // 2,
            fill=(255, 122, 0, 44),
            outline=(255, 150, 20, 205),
            width=max(2, chip_size // 10),
        )
        draw.text(
            (chip_x + chip_pad_x, cursor_y + chip_pad_y - cb[1]),
            chip,
            font=chip_font,
            fill=(255, 228, 190, 255),
        )
        chip_x += cw + max(10, int(chip_size * 0.55))

    # 5. Right Side Hero Device Showcase (strictly bounded inside Art Safe Area)
    avail_dev_h = int(safe_h * 0.90)
    # Back device: iPhone Duo Inner (unfolded) or secondary phone screen
    back_source = shot_duo_inner if shot_duo_inner is not None else shot_secondary
    back_is_duo = shot_duo_inner is not None
    back_aspect = back_source.size[0] / back_source.size[1]
    back_screen_h = int(avail_dev_h * (0.78 if back_is_duo else 0.76))
    back_screen_w = int(back_screen_h * back_aspect)
    if back_screen_w > int(right_w * 0.68):
        back_screen_w = int(right_w * 0.68)
        back_screen_h = int(back_screen_w / back_aspect)

    back_mock = build_device_mockup(
        back_source,
        back_screen_w,
        back_screen_h,
        is_tablet=back_is_duo,
        is_foldable_inner=back_is_duo,
    )

    # Front device: Live Game Box Score on iPhone
    front_aspect = shot_primary.size[0] / shot_primary.size[1]
    front_screen_h = int(avail_dev_h * 0.84)
    front_screen_w = int(front_screen_h * front_aspect)
    if front_screen_w > int(right_w * 0.52):
        front_screen_w = int(right_w * 0.52)
        front_screen_h = int(front_screen_w / front_aspect)

    front_mock = build_device_mockup(
        shot_primary,
        front_screen_w,
        front_screen_h,
        is_tablet=False,
    )

    back_x = safe_x1 - back_mock.size[0] - max(4, pad_in // 2)
    back_y = safe_y0 + (safe_h - back_mock.size[1]) // 2 + int(safe_h * 0.02)

    front_x = right_x0
    front_y = safe_y0 + (safe_h - front_mock.size[1]) // 2 - int(safe_h * 0.01)

    canvas.alpha_composite(back_mock, (back_x, back_y))
    canvas.alpha_composite(front_mock, (front_x, front_y))

    return canvas.convert("RGB")


def generate_feature_graphic(
    icon_img: Image.Image | None,
    shot_primary: Image.Image,
    shot_secondary: Image.Image,
) -> Image.Image:
    """Generates the required 1024 x 500 Google Play Store Feature Graphic."""
    w, h = 1024, 500
    accent = (255, 122, 0)
    canvas = create_arena_background(w, h, accent)
    draw = ImageDraw.Draw(canvas)

    left_x = 54
    cursor_y = 54

    # Icon + Brand Header Row
    if icon_img is not None:
        ic = icon_img.resize((74, 74), Image.Resampling.LANCZOS)
        # Glowing badge behind icon
        draw.rounded_rectangle(
            [left_x, cursor_y, left_x + 74, cursor_y + 74],
            radius=18,
            fill=(255, 122, 0, 48),
            outline=(255, 145, 0, 210),
            width=2,
        )
        canvas.paste(ic, (left_x, cursor_y), ic)

    badge_font = load_font(18, bold=True)
    draw.text(
        (left_x + 90, cursor_y + 10),
        "TEAMSYNC SPORTS ANALYTICS",
        font=badge_font,
        fill=(255, 178, 92, 255),
    )
    sub_brand_font = load_font(26, bold=True)
    draw.text(
        (left_x + 90, cursor_y + 36),
        "BASKETBALL EDITION",
        font=sub_brand_font,
        fill=(255, 255, 255, 255),
    )

    cursor_y += 102

    # Main Title
    hero_font = load_font(48, bold=True)
    for line in ["Track Live Box Scores,", "Shooting Stats & Records"]:
        lb = draw.textbbox((0, 0), line, font=hero_font)
        draw.text((left_x, cursor_y - lb[1]), line, font=hero_font, fill=(255, 255, 255, 255))
        cursor_y += (lb[3] - lb[1]) + 10

    cursor_y += 12

    # Tagline
    tag_font = load_font(20, bold=False)
    draw.text(
        (left_x, cursor_y),
        "Built for Coaches, Scorekeepers, Players & Parents",
        font=tag_font,
        fill=(205, 215, 235, 240),
    )

    cursor_y += 46

    # Feature chips
    chip_font = load_font(16, bold=True)
    chips = ["1-Tap Court Scoring", "FG% / 3PT% / FT%", "All-Time Leaders"]
    cx = left_x
    for chip in chips:
        cb = draw.textbbox((0, 0), chip, font=chip_font)
        cw = (cb[2] - cb[0]) + 28
        ch = (cb[3] - cb[1]) + 18
        draw.rounded_rectangle(
            [cx, cursor_y, cx + cw, cursor_y + ch],
            radius=ch // 2,
            fill=(255, 122, 0, 42),
            outline=(255, 145, 0, 190),
            width=2,
        )
        draw.text(
            (cx + 14, cursor_y + 9 - cb[1]),
            chip,
            font=chip_font,
            fill=(255, 225, 185, 255),
        )
        cx += cw + 12

    # Right side overlapping phone mockups
    back_mock = build_device_mockup(shot_secondary, 185, 400, is_tablet=False)
    front_mock = build_device_mockup(shot_primary, 205, 444, is_tablet=False)

    canvas.alpha_composite(back_mock, (770, 52))
    canvas.alpha_composite(front_mock, (635, 26))

    return canvas.convert("RGB")


def generate_hi_res_icon(icon_img: Image.Image) -> Image.Image:
    """Generates a 512 x 512 32-bit PNG store icon for Google Play."""
    size = 512
    bg = create_arena_background(size, size, (255, 122, 0))
    fg = icon_img.resize((432, 432), Image.Resampling.LANCZOS)
    bg.paste(fg, ((size - 432) // 2, (size - 432) // 2), fg)
    return bg.convert("RGBA")


def write_html_preview(generated_files: list[str]) -> Path:
    preview_path = OUT_DIR / "preview.html"
    html = [
        "<!DOCTYPE html><html><head><meta charset='utf-8'>",
        "<title>TeamSync Basketball - Store Images Preview</title>",
        "<style>",
        "body { background:#0d1117; color:#f0f6fc; font-family:-apple-system,BlinkMacSystemFont,sans-serif; padding:32px; }",
        "h1 { color:#ff8c00; } h2 { margin-top:40px; border-bottom:1px solid #30363d; padding-bottom:8px; }",
        ".row { display:flex; gap:16px; overflow-x:auto; padding:12px 0; }",
        ".card { background:#161b22; border:1px solid #30363d; border-radius:12px; padding:12px; flex:0 0 auto; }",
        ".card img { max-height:420px; width:auto; border-radius:8px; display:block; }",
        ".meta { font-size:12px; color:#8b949e; margin-top:8px; text-align:center; }",
        "</style></head><body>",
        "<h1>🏀 TeamSync Basketball — App Store & Google Play Assets</h1>",
        "<h2>App Store Creative Assets (Product Page Header, Search Results & Universal 16:9)</h2>",
        "<div class='row'>",
    ]

    for filename, w, h, sx0, sy0, sx1, sy1, label in APP_STORE_CREATIVE_ASSETS:
        html.append(
            f"<div class='card'><img src='app_store/creative_assets/{filename}' style='max-height:300px'>"
            f"<div class='meta'>{label}<br>{filename}</div></div>"
        )

    html.extend(
        [
            "</div>",
            "<h2>Google Play Feature Graphic (1024 x 500) & High-Res Icon (512 x 512)</h2>",
            "<div class='row'>",
            "<div class='card'><img src='google_play/feature_graphic_1024x500.png'><div class='meta'>feature_graphic_1024x500.png</div></div>",
            "<div class='card'><img src='google_play/hi_res_icon_512x512.png' style='max-height:220px'><div class='meta'>hi_res_icon_512x512.png</div></div>",
            "</div>",
        ]
    )

    for rel_dir, w, h, _, _ in STORE_TARGETS:
        html.append(f"<h2>{rel_dir} ({w} x {h})</h2><div class='row'>")
        for slide in SLIDES:
            sid = slide["id"]
            html.append(
                f"<div class='card'><img src='{rel_dir}/{sid}.png'>"
                f"<div class='meta'>{sid}.png ({w}x{h})</div></div>"
            )
        html.append("</div>")

    html.append("</body></html>")
    preview_path.write_text("\n".join(html), encoding="utf-8")
    return preview_path


def main() -> int:
    phone_raw_dir = RAW_DIR / "phone"
    tablet_raw_dir = RAW_DIR / "tablet"
    duo_outer_raw_dir = RAW_DIR / "duo_outer"
    duo_inner_raw_dir = RAW_DIR / "duo_inner"

    if not phone_raw_dir.exists() or not any(phone_raw_dir.glob("*.png")):
        print(f"❌ No raw phone screenshots found in {phone_raw_dir}", file=sys.stderr)
        print("   Run `scripts/generate-basketball-store-images.sh` first.", file=sys.stderr)
        return 1

    icon_img = None
    if ICON_PATH.exists():
        icon_img = Image.open(ICON_PATH).convert("RGBA")

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    generated: list[str] = []

    raw_folders = {
        "phone": phone_raw_dir,
        "tablet": tablet_raw_dir if tablet_raw_dir.exists() else phone_raw_dir,
        "duo_outer": duo_outer_raw_dir if duo_outer_raw_dir.exists() else phone_raw_dir,
        "duo_inner": (
            duo_inner_raw_dir
            if duo_inner_raw_dir.exists()
            else (tablet_raw_dir if tablet_raw_dir.exists() else phone_raw_dir)
        ),
    }

    for rel_dir, target_w, target_h, source_type, is_tablet in STORE_TARGETS:
        src_folder = raw_folders.get(source_type, phone_raw_dir)
        dest_folder = OUT_DIR / rel_dir
        dest_folder.mkdir(parents=True, exist_ok=True)

        print(f"🎨 Generating {rel_dir} ({target_w}x{target_h})...")
        for slide in SLIDES:
            raw_path = src_folder / f"{slide['id']}.png"
            if not raw_path.exists():
                raw_path = phone_raw_dir / f"{slide['id']}.png"
            if not raw_path.exists():
                print(f"   ⚠️ Skipping missing raw screenshot: {raw_path}")
                continue

            raw_img = Image.open(raw_path).convert("RGBA")
            framed = render_marketing_slide(
                raw_shot=raw_img,
                slide=slide,
                out_w=target_w,
                out_h=target_h,
                is_tablet=is_tablet,
                icon_img=icon_img,
                source_type=source_type,
            )
            out_file = dest_folder / f"{slide['id']}.png"
            framed.save(out_file, format="PNG", optimize=True)
            generated.append(str(out_file.relative_to(PROJECT_ROOT)))

    # Generate App Store Connect Creative Assets (Product Page Header, Search Results & Universal Asset)
    creative_dir = OUT_DIR / "app_store" / "creative_assets"
    creative_dir.mkdir(parents=True, exist_ok=True)
    primary_shot_path = phone_raw_dir / "02_live_game_box_score.png"
    secondary_shot_path = phone_raw_dir / "01_team_home.png"
    duo_inner_shot_path = raw_folders["duo_inner"] / "01_team_home.png"

    if primary_shot_path.exists() and secondary_shot_path.exists():
        shot_primary_img = Image.open(primary_shot_path).convert("RGBA")
        shot_secondary_img = Image.open(secondary_shot_path).convert("RGBA")
        shot_duo_inner_img = (
            Image.open(duo_inner_shot_path).convert("RGBA")
            if duo_inner_shot_path.exists()
            else None
        )
        for filename, w, h, sx0, sy0, sx1, sy1, label in APP_STORE_CREATIVE_ASSETS:
            print(f"🎨 Generating {label}...")
            ca_img = generate_app_store_creative_asset(
                width=w,
                height=h,
                safe_x0=sx0,
                safe_y0=sy0,
                safe_x1=sx1,
                safe_y1=sy1,
                icon_img=icon_img,
                shot_primary=shot_primary_img,
                shot_secondary=shot_secondary_img,
                shot_duo_inner=shot_duo_inner_img,
            )
            ca_path = creative_dir / filename
            ca_img.save(ca_path, format="PNG", optimize=True)
            generated.append(str(ca_path.relative_to(PROJECT_ROOT)))

    # Generate Google Play Feature Graphic (1024 x 500)
    gp_dir = OUT_DIR / "google_play"
    gp_dir.mkdir(parents=True, exist_ok=True)
    if primary_shot_path.exists() and secondary_shot_path.exists():
        print("🎨 Generating Google Play Feature Graphic (1024x500)...")
        fg_img = generate_feature_graphic(
            icon_img=icon_img,
            shot_primary=Image.open(primary_shot_path).convert("RGBA"),
            shot_secondary=Image.open(secondary_shot_path).convert("RGBA"),
        )
        fg_path = gp_dir / "feature_graphic_1024x500.png"
        fg_img.save(fg_path, format="PNG", optimize=True)
        generated.append(str(fg_path.relative_to(PROJECT_ROOT)))

    # Generate Google Play 512 x 512 High-Res Icon
    if icon_img is not None:
        print("🎨 Generating Google Play High-Res Icon (512x512)...")
        hi_icon = generate_hi_res_icon(icon_img)
        hi_path = gp_dir / "hi_res_icon_512x512.png"
        hi_icon.save(hi_path, format="PNG", optimize=True)
        generated.append(str(hi_path.relative_to(PROJECT_ROOT)))

    preview_file = write_html_preview(generated)
    print(f"\n✅ Generated {len(generated)} store-ready images in: {OUT_DIR.relative_to(PROJECT_ROOT)}")
    print(f"🌐 Visual preview gallery: {preview_file.relative_to(PROJECT_ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
