#!/usr/bin/env python3
"""Lock the session with hyprlock over the wallpaper each monitor is showing.

hypridle runs this as its lock_cmd. It pauses wpaperd, writes a hyprlock config
with one set of widgets per monitor, runs hyprlock, and resumes wpaperd after
the unlock. The wallpaper stays frozen while locked so the clock color, chosen
for that image, keeps matching it.

Locking must never depend on the styling: any failure here leaves that monitor,
or the whole screen, on hyprlock.conf's plain dark background.

hyprlock takes font sizes in physical pixels and ignores the monitor scale, so
every size below is written for a 2256x1504 panel and scaled to the output.
"""

import fcntl
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

BASE_CONFIG = Path(__file__).resolve().parent / "hyprlock.conf"
RUNTIME_DIR = Path(os.environ["XDG_RUNTIME_DIR"]) / "hyprlock"

REF_W, REF_H = 2256, 1504
CLOCK_BOX = (920, 150, 490)  # width, top and bottom of the area behind the clock
GRADIENT_END = 1000  # the gradient is full strength behind the clock, gone here

# Generated from theme/tokens.toml by theme/render.py.
TOKENS = json.loads((Path(__file__).resolve().parent / "tokens.json").read_text())


def rgb(token):
    """A "#rrggbb" token as an (r, g, b) tuple."""
    return tuple(int(token[i : i + 2], 16) for i in (1, 3, 5))


WHITE = rgb(TOKENS["color"]["fg_strong"])
INK = rgb(TOKENS["color"]["bg"])
UI_FONT = TOKENS["font"]["ui"]
REGULAR = TOKENS["font"]["style_regular"]
STRONG = TOKENS["font"]["style_strong"]
MIN_WHITE = 3.0  # WCAG contrast minimum for large text
MIN_INK = 4.5  # stricter: ink has no shadow or gradient to help it


def log(message):
    print(f"lock: {message}", file=sys.stderr)


def output_of(*command):
    return subprocess.run(
        command, capture_output=True, text=True, timeout=1, check=True
    ).stdout


def luminance(rgb):
    channels = [
        c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
        for c in (v / 255 for v in rgb)
    ]
    return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]


def contrast(a, b):
    lighter, darker = sorted((luminance(a), luminance(b)), reverse=True)
    return (lighter + 0.05) / (darker + 0.05)


def layout_scale(width, height):
    return min(width / REF_W, height / REF_H)


def choose_style(wallpaper, width, height):
    """Return (text color, gradient strength) for a wallpaper on one output.

    White is judged against the brightest tenth of the area behind the clock and
    ink against the darkest tenth, so a mixed background fails both and gets
    white text on the weakest gradient that makes it readable.
    """
    from PIL import Image

    k = layout_scale(width, height)
    with Image.open(wallpaper) as source:
        source.draft("RGB", (width // 2, height // 2))
        image = source.convert("RGB")

    # hyprlock scales the image to cover the output and centers the overflow.
    cover = max(width / image.width, height / image.height)
    left = (image.width - width / cover) / 2
    top = (image.height - height / cover) / 2
    box_w, box_top, box_bottom = (v * k for v in CLOCK_BOX)
    area = image.resize(
        (230, 85),
        Image.Resampling.BOX,
        box=(
            left + (width - box_w) / 2 / cover,
            top + box_top / cover,
            left + (width + box_w) / 2 / cover,
            top + box_bottom / cover,
        ),
    )
    data = area.tobytes()
    pixels = sorted(zip(data[::3], data[1::3], data[2::3]), key=luminance)
    dark, bright = pixels[len(pixels) // 10], pixels[len(pixels) * 9 // 10]

    if contrast(WHITE, bright) >= MIN_WHITE:
        return WHITE, 0
    if contrast(INK, dark) >= MIN_INK:
        return INK, 0
    for percent in range(1, 100):
        strength = percent / 100
        shaded = [b + (i - b) * strength for b, i in zip(bright, INK)]
        if contrast(WHITE, shaded) >= MIN_WHITE:
            return WHITE, strength
    return WHITE, 1


def write_shaded(path, wallpaper, width, height, strength):
    """Write the wallpaper, cropped to the output, with an INK gradient on top.

    The gradient is baked in so each output has a single opaque background. The
    live desktop is drawn underneath it.
    """
    from PIL import Image, ImageOps

    k = layout_scale(width, height)
    start, end = CLOCK_BOX[2] * k, GRADIENT_END * k
    column = Image.new("L", (1, height))
    for y in range(height):
        t = min(max((y - start) / (end - start), 0), 1)
        column.putpixel((0, y), round(255 * strength * (1 - t * t * (3 - 2 * t))))
    with Image.open(wallpaper) as source:
        image = ImageOps.fit(source.convert("RGB"), (width, height))
    image.paste(INK, mask=column.resize((width, height)))
    image.save(path, quality=95, subsampling=0)


def block(kind, **options):
    lines = "".join(f"    {key} = {value}\n" for key, value in options.items())
    return f"{kind} {{\n{lines}}}\n"


def monitor_blocks(name, width, height, wallpaper):
    k = layout_scale(width, height)

    def px(value):
        return round(value * k)

    blocks = []
    color = WHITE
    if wallpaper:
        try:
            color, strength = choose_style(wallpaper, width, height)
            if strength:
                path = RUNTIME_DIR / f"wallpaper-{name}.jpg"
                write_shaded(path, wallpaper, width, height, strength)
            else:
                # A link with a plain name: hyprlock's parser would misread a
                # wallpaper path containing "#" or "$".
                path = RUNTIME_DIR / f"wallpaper-{name}{Path(wallpaper).suffix}"
                path.symlink_to(wallpaper)
            blocks.append(block("background", monitor=name, path=path, zindex=-3))
        except Exception as error:
            log(f"{name}: no wallpaper: {error!r}")
            blocks, color = [], WHITE

    text = {
        "monitor": name,
        "color": "rgb({:02x}{:02x}{:02x})".format(*color),
        "halign": "center",
        "valign": "top",
    }
    if color == WHITE:
        text |= {"shadow_passes": 3, "shadow_size": max(px(6), 1), "shadow_boost": 0.8}
    blocks.append(
        block(
            "label",
            text='cmd[update:60000] date +"%A, %B %-d"',
            font_family=f"{UI_FONT} {STRONG}",
            font_size=px(38),
            position=f"0, {-px(165)}",
            **text,
        )
    )
    blocks.append(
        block(
            "label",
            text='cmd[update:1000] date +"%-I:%M"',
            font_family=f"{UI_FONT} Display {STRONG}",
            font_size=px(188),
            position=f"0, {-px(200)}",
            **text,
        )
    )

    # setup.sh installs fprintd only on machines with a reader. The pill sits
    # under the password field, which covers it once typing starts.
    hint = "$FPRINTPROMPT" if shutil.which("fprintd-list") else "Type password to unlock"
    center = px(119)  # height of the pill's center above the bottom edge
    blocks.append(
        block(
            "shape",
            monitor=name,
            size=f"{px(580)}, {px(64)}",
            color="rgba({}{:02x})".format(TOKENS["color"]["surface_2"][1:], round(TOKENS["opacity"]["overlay"] * 255)),
            rounding=px(TOKENS["radius"]["xl"]),
            position=f"0, {center - px(32)}",
            halign="center",
            valign="bottom",
            zindex=1,
        )
    )
    blocks.append(
        block(
            "label",
            monitor=name,
            text=hint,
            color="rgb({})".format(TOKENS["color"]["fg_strong"][1:]),
            font_family=f"{UI_FONT} {REGULAR}",
            font_size=px(24),
            position=f"0, {center - px(18)}",
            halign="center",
            valign="bottom",
            zindex=2,
        )
    )
    return blocks


def write_config():
    """Write the config for this lock and return its path."""
    shutil.rmtree(RUNTIME_DIR, ignore_errors=True)
    RUNTIME_DIR.mkdir(mode=0o700)

    wallpapers = {}
    try:
        shown = json.loads(output_of("wpaperctl", "all-wallpapers", "-j"))
        wallpapers = {entry["display"]: entry["path"] for entry in shown}
    except Exception as error:
        log(f"wpaperd did not report its wallpapers: {error!r}")

    parts = [f"source = {BASE_CONFIG}\n"]
    for monitor in json.loads(output_of("hyprctl", "monitors", "-j")):
        width, height = monitor["width"], monitor["height"]
        if monitor["transform"] % 2:
            width, height = height, width
        parts += monitor_blocks(
            monitor["name"], width, height, wallpapers.get(monitor["name"])
        )

    config = RUNTIME_DIR / "hyprlock.conf"
    config.write_text("\n".join(parts))
    return config


def pause_wallpapers():
    """Pause wpaperd. Return the displays to resume, leaving any already paused."""
    try:
        running = [
            line.split(":")[0]
            for line in output_of("wpaperctl", "get-status").splitlines()
            if ": running" in line
        ]
        if running:
            output_of("wpaperctl", "pause-wallpaper", *running)
        return running
    except Exception as error:
        log(f"could not pause wpaperd: {error!r}")
        return []


def main():
    lock_file = open(Path(os.environ["XDG_RUNTIME_DIR"]) / "hyprlock.lock", "w")
    try:
        fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return 0  # already locked, or about to be

    paused = pause_wallpapers()
    try:
        try:
            config = write_config()
        except Exception as error:
            log(f"using the plain lock screen: {error!r}")
            config = BASE_CONFIG
        return subprocess.run(["hyprlock", "--config", str(config)]).returncode
    finally:
        if paused:
            try:
                output_of("wpaperctl", "resume-wallpaper", *paused)
            except Exception as error:
                log(f"could not resume wpaperd: {error!r}")


if __name__ == "__main__":
    sys.exit(main())
