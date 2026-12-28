#!/usr/bin/env python3
"""Composes the App Store screenshots from raw simulator captures.

Obsidian Navy ground, the Rumosol lockup, a two-part headline, and the screen
in a device frame that bleeds off the bottom edge and fades into the ground.
The frames are drawn here. Headline lines are set by hand so no word is left
alone on a line, in the app's own Geist at its Black weight.

  scripts/compose-store-screenshots.py <raw-dir>

<raw-dir> holds iphone-<screen>.png and ipad-<screen>.png from
ScreenshotUITests, taken on a 6.9" iPhone and a 13" iPad. Writes
fastlane/screenshots/en-US/, which deliver sorts by pixel size: 1320x2868 is
the 6.9" iPhone slot, 2064x2752 the 13" iPad slot. Needs Pillow.

Design/Store/rumosol-lockup-dark.png is the brand kit's horizontal lockup for
dark grounds (north/marketing/assets/rumosol-orbit-kit), rendered 1200 px wide.
"""
import os
import sys
from dataclasses import dataclass

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GEIST = os.path.join(ROOT, "NorthKit/Sources/NorthKit/Resources/Fonts/Geist-Variable.ttf")
LOCKUP = os.path.join(ROOT, "Design/Store/rumosol-lockup-dark.png")
OBSIDIAN = (0x0B, 0x11, 0x1C)
# The app's dark foreground and signal.
INK = (0xF3, 0xF3, 0xF9)
OCEAN = (0x5F, 0xBC, 0xF4)
SLATE = (0x34, 0x42, 0x58)

# Swipe order: the first screenshot carries the download decision.
SHOTS = [
    ("coach", "COACH", ["THAT REMEMBERS YOU"], ["THAT", "REMEMBERS YOU"]),
    ("training-day", "TRAIN", ["WITH A PLAN", "BUILT FOR YOU"], ["WITH A PLAN", "BUILT FOR YOU"]),
    ("today", "KEEP", ["YOUR STREAK GOING"], ["YOUR STREAK", "GOING"]),
    ("training-stats", "TRACK", ["YOUR STRENGTH", "AND YOUR PLAN"], ["YOUR STRENGTH", "AND YOUR PLAN"]),
    ("import-plan", "IMPORT", ["THE PLAN YOU", "ALREADY HAVE"], ["THE PLAN YOU", "ALREADY HAVE"]),
    ("goal-detail", "REACH", ["YOUR GOALS STEP BY STEP"], ["YOUR GOALS", "STEP BY STEP"]),
    ("friends", "CHEER", ["YOUR FRIENDS ON"], ["YOUR", "FRIENDS ON"]),
]


@dataclass
class Layout:
    width: int
    height: int
    device_w: int
    bezel: int
    screen_radius: int
    device_y: int
    lockup_top: int
    lockup_h: int
    text_top: int
    verb_size: int
    desc_size: int
    frame: Image.Image


def font(size):
    f = ImageFont.truetype(GEIST, size)
    f.set_variation_by_axes([900])
    return f


def device_frame(width, height, bezel, radius, island=None):
    """A plain dark bezel with a transparent screen and a slate rim, which
    keeps its edge apart from the navy ground. `island` is the Dynamic
    Island's width, height and distance from the top of the screen."""
    frame = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(frame)
    draw.rounded_rectangle([0, 0, width - 1, height + radius], radius=radius + bezel, fill=(*SLATE, 255))
    draw.rounded_rectangle([4, 4, width - 5, height + radius], radius=radius + bezel - 4, fill=(16, 16, 18, 255))
    draw.rounded_rectangle([bezel, bezel, width - 1 - bezel, height + radius], radius=radius, fill=(0, 0, 0, 0))
    if island:
        w, h, top = island
        left = (width - w) // 2
        draw.rounded_rectangle([left, bezel + top, left + w, bezel + top + h], radius=h // 2, fill=(0, 0, 0, 255))
    return frame


PHONE = Layout(1320, 2868, 1054, 20, 118, 800, 96, 130, 288, 250, 116, device_frame(1054, 2068, 20, 118, (286, 84, 32)))
PAD = Layout(2064, 2752, 1640, 28, 44, 740, 84, 140, 280, 220, 116, device_frame(1640, 2012, 28, 44))


def compose(layout, verb, lines, shot_path, out_path):
    L = layout
    canvas = Image.new("RGBA", (L.width, L.height), (*OBSIDIAN, 255))
    draw = ImageDraw.Draw(canvas)

    lockup = Image.open(LOCKUP).convert("RGBA")
    lockup = lockup.crop(lockup.getbbox())
    lockup = lockup.resize((round(lockup.width * L.lockup_h / lockup.height), L.lockup_h), Image.LANCZOS)
    canvas.alpha_composite(lockup, ((L.width - lockup.width) // 2, L.lockup_top))

    # Headline: the verb, then the descriptor lines, centred.
    y = L.text_top
    for text, f, gap, ink in [(verb, font(L.verb_size), 44, OCEAN)] + [(line, font(L.desc_size), 18, INK) for line in lines]:
        top, bottom = draw.textbbox((0, 0), text, font=f, anchor="mt")[1::2]
        draw.text((L.width // 2, y - top), text, fill=ink, font=f, anchor="mt")
        y += bottom - top + gap

    device_x = (L.width - L.device_w) // 2
    screen_x, screen_y = device_x + L.bezel, L.device_y + L.bezel
    screen_w = L.device_w - 2 * L.bezel
    screen_box = [screen_x, screen_y, screen_x + screen_w, L.height + 500]

    shot = Image.open(shot_path).convert("RGBA")
    shot = shot.resize((screen_w, round(shot.height * screen_w / shot.width)), Image.LANCZOS)
    screen = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(screen).rounded_rectangle(screen_box, radius=L.screen_radius, fill=(0, 0, 0, 255))
    screen.paste(shot, (screen_x, screen_y))
    mask = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(screen_box, radius=L.screen_radius, fill=255)
    screen.putalpha(mask)
    canvas = Image.alpha_composite(canvas, screen)

    frame = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    frame.paste(L.frame, (device_x, L.device_y))
    canvas = Image.alpha_composite(canvas, frame)

    # The device dissolves into the background at the bottom edge.
    fade_h = 200
    fade = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    fd = ImageDraw.Draw(fade)
    for row in range(fade_h):
        fd.line([(0, L.height - fade_h + row), (L.width, L.height - fade_h + row)],
                fill=(*OBSIDIAN, int(255 * (row / fade_h) ** 1.5)))
    canvas = Image.alpha_composite(canvas, fade)
    canvas.convert("RGB").save(out_path, "PNG")


def main():
    raw = sys.argv[1]
    out = os.path.join(ROOT, "fastlane/screenshots/en-US")
    os.makedirs(out, exist_ok=True)
    for i, (screen, verb, pad_lines, phone_lines) in enumerate(SHOTS, 1):
        compose(PHONE, verb, phone_lines, os.path.join(raw, f"iphone-{screen}.png"),
                os.path.join(out, f"{i}_iphone69_{screen}.png"))
        compose(PAD, verb, pad_lines, os.path.join(raw, f"ipad-{screen}.png"),
                os.path.join(out, f"{i}_ipad13_{screen}.png"))
        print(f"{i} {verb}")


if __name__ == "__main__":
    main()
