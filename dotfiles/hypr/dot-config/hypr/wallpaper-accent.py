#!/usr/bin/env python3
"""Take the desktop's accent colour from the wallpaper.

wpaperd runs this (the `exec` key in its config) with the display name and the
image path each time a wallpaper changes.

The accent is the wallpaper's most prevalent colour among its colourful pixels:
a hue histogram, weighted by chroma, finds the hue family that covers most of
the picture, and the pixels of that family give the exact hue and how strong
the colour is. Near-grey pixels have no say, and a wallpaper with almost no
colour gets a neutral grey accent. Lightness starts from the base accent in
theme/tokens.toml and is raised until the accent meets WCAG AA contrast (4.5:1)
against the background, so every accent carries about the same visual weight.

Each image is analysed once; the answer is cached by path, size and mtime.

The result goes to $XDG_STATE_HOME/enchiridion/tokens.toml, which
theme/render.py layers over tokens.toml. Running programs are then updated:
Hyprland through hyprctl, kitty by SIGUSR1, Wayle by rewriting its config.
Launcher, power menu and lock screen read their files each time they open.

  wallpaper-accent.py <display> <image>   Called by wpaperd.
  wallpaper-accent.py --print <image>     Print the accent an image gives.
  wallpaper-accent.py --reset             Go back to the base accent.
"""

import json
import math
import os
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[4]
RENDER = ROOT / "theme" / "render.py"
STATE_HOME = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state")
OVERRIDES = STATE_HOME / "enchiridion" / "tokens.toml"

# system/greeter/install.sh creates this for the login screen, owned by the user.
GREETER = Path("/var/lib/enchiridion-greeter")

CACHE = STATE_HOME / "enchiridion" / "wallpaper-accents.json"

SAMPLE = 96  # the image is reduced to SAMPLE x SAMPLE pixels before counting
BIN = 10  # degrees of hue per histogram bin
FAMILY = 20  # degrees on each side of the winning bin's centre that form its family
MIN_CHROMA = 0.04  # pixels greyer than this say nothing about hue
MIN_COLOURFUL = 0.05  # share of pixels that must pass MIN_CHROMA
CHROMA_FLOOR = 0.6  # the accent keeps at least this share of the base accent's chroma
GTK_THEME = "adw-gtk3-dark"
HOVER_LIGHTER = 0.09  # OKLCH lightness added for the hover state
MIN_CONTRAST = 4.5  # WCAG AA for text, against the background colour


def to_oklch(rgb):
    """(r, g, b) in 0..255 -> (lightness, chroma, hue in degrees)."""
    r, g, b = (
        c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
        for c in (channel / 255 for channel in rgb)
    )
    l = math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    m = math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    s = math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    b2 = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return lightness, math.hypot(a, b2), math.degrees(math.atan2(b2, a)) % 360


def to_linear_rgb(lightness, chroma, hue):
    a = chroma * math.cos(math.radians(hue))
    b = chroma * math.sin(math.radians(hue))
    l = (lightness + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (lightness - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (lightness - 0.0894841775 * a - 1.2914855480 * b) ** 3
    return (
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
    )


def to_hex(lightness, chroma, hue):
    """OKLCH -> "#rrggbb", lowering chroma until the colour fits in sRGB."""
    while True:
        linear = to_linear_rgb(lightness, chroma, hue)
        if chroma <= 0 or all(-0.0005 <= c <= 1.0005 for c in linear):
            break
        chroma -= 0.005
    channels = (
        12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055
        for c in (min(max(c, 0.0), 1.0) for c in linear)
    )
    return "#" + "".join(f"{round(c * 255):02x}" for c in channels)


def from_hex(token):
    return tuple(int(token[i : i + 2], 16) for i in (1, 3, 5))


def luminance(token):
    linear = (
        c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
        for c in (channel / 255 for channel in from_hex(token))
    )
    red, green, blue = linear
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue


def contrast(a, b):
    """WCAG contrast ratio of two "#rrggbb" colours."""
    lighter, darker = sorted((luminance(a), luminance(b)), reverse=True)
    return (lighter + 0.05) / (darker + 0.05)


def prevalent_colour(image_path):
    """(hue in degrees, chroma) of the wallpaper's main colour, or None if it is grey."""
    with Image.open(image_path) as image:
        image.draft("RGB", (SAMPLE * 2, SAMPLE * 2))  # lets JPEG decode at reduced size
        data = image.convert("RGB").resize((SAMPLE, SAMPLE)).tobytes()

    # Convert each distinct colour once and weight it by how often it occurs.
    bins = [0.0] * (360 // BIN)
    counts = {}
    for pixel in zip(data[0::3], data[1::3], data[2::3]):
        counts[pixel] = counts.get(pixel, 0) + 1
    weighted = []
    total = SAMPLE * SAMPLE
    share = 0
    for pixel, count in counts.items():
        _, chroma, hue = to_oklch(pixel)
        if chroma >= MIN_CHROMA:
            weighted.append((chroma, hue, count))
            share += count
            bins[int(hue // BIN) % len(bins)] += chroma * count
    if share < MIN_COLOURFUL * total:
        return None

    # Score each bin with its neighbours, so a hue spread over a boundary counts once.
    size = len(bins)
    scores = [bins[i - 1] / 2 + bins[i] + bins[(i + 1) % size] / 2 for i in range(size)]
    centre = max(range(size), key=scores.__getitem__) * BIN + BIN / 2

    # The family's own pixels give the exact hue (a chroma-weighted circular mean)
    # and its strength (the chroma that three quarters of the family stay under).
    family = [
        (chroma, hue, count)
        for chroma, hue, count in weighted
        if abs((hue - centre + 180) % 360 - 180) <= FAMILY
    ]
    x = sum(chroma * count * math.cos(math.radians(hue)) for chroma, hue, count in family)
    y = sum(chroma * count * math.sin(math.radians(hue)) for chroma, hue, count in family)
    family.sort()
    seen, cutoff = 0, 0.75 * sum(count for _, _, count in family)
    for chroma, _, count in family:
        seen += count
        if seen >= cutoff:
            break
    return math.degrees(math.atan2(y, x)) % 360, chroma


def base_tokens():
    with open(ROOT / "theme" / "tokens.toml", "rb") as handle:
        return tomllib.load(handle)


def readable(lightness, chroma, hue, background):
    """The colour as "#rrggbb", lightened until it meets MIN_CONTRAST on background."""
    while True:
        colour = to_hex(lightness, chroma, hue)
        if contrast(colour, background) >= MIN_CONTRAST or lightness >= 0.95:
            return colour
        lightness += 0.01


def accent_for(image_path):
    """The [color] overrides an image gives."""
    color = base_tokens()["color"]
    lightness, base_chroma, _ = to_oklch(from_hex(color["accent"]))
    found = prevalent_colour(image_path)
    if found is None:
        hue, chroma = 0.0, 0.0
    else:
        hue, chroma = found
        chroma = min(max(chroma, CHROMA_FLOOR * base_chroma), base_chroma)
    return {
        "accent": readable(lightness, chroma, hue, color["bg"]),
        "accent_hover": readable(lightness + HOVER_LIGHTER, chroma, hue, color["bg"]),
        "accent_active": readable(lightness, chroma * 1.2, hue, color["bg"]),
    }


def cached_accent(image_path):
    """accent_for, remembered per image file and base accent."""
    stat = os.stat(image_path)
    key = f"{image_path}|{stat.st_size}|{stat.st_mtime_ns}|{base_tokens()['color']['accent']}"
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    if key not in cache:
        cache[key] = accent_for(image_path)
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_text(json.dumps(cache, indent=1))
    return cache[key]


def primary_display():
    """One accent serves every monitor: the first display by name decides it."""
    shown = json.loads(
        subprocess.run(
            ["wpaperctl", "all-wallpapers", "-j"], capture_output=True, text=True, check=True
        ).stdout
    )
    return min(entry["display"] for entry in shown)


def write_overrides(colors, source):
    """Store the overrides; return False when they are already in place."""
    if colors is None:
        if not OVERRIDES.exists():
            return False
        OVERRIDES.unlink()
        return True

    lines = [f"# Accent taken from {source} by wallpaper-accent.py.", "[color]"]
    lines += [f'{name} = "{value}"' for name, value in colors.items()]
    content = "\n".join(lines) + "\n"
    if OVERRIDES.exists() and OVERRIDES.read_text() == content:
        return False
    OVERRIDES.parent.mkdir(parents=True, exist_ok=True)
    OVERRIDES.write_text(content)
    return True


def quiet(*command):
    """Run a command whose failure must not stop the others."""
    subprocess.run(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def sync_greeter(source, name):
    """Copy a file to the login screen's directory, if this machine has one."""
    if not (GREETER.is_dir() and os.access(GREETER, os.W_OK) and Path(source).is_file()):
        return
    partial = GREETER / f".{name}.part"
    shutil.copyfile(source, partial)
    partial.chmod(0o644)
    partial.replace(GREETER / name)


def apply():
    """Render the configs and update the programs that are already running."""
    subprocess.run([sys.executable, str(RENDER)], stdout=subprocess.DEVNULL, check=True)
    sync_greeter(ROOT / "system" / "greeter" / "regreet.css", "regreet.css")
    tokens = json.loads((Path(__file__).resolve().parent / "tokens.json").read_text())
    accent = tokens["color"]["accent"][1:]
    glow = f"{accent}{round(tokens['opacity']['glow'] * 255):02x}"

    quiet(
        "hyprctl",
        "eval",
        "hl.config({"
        f'general = {{ col = {{ active_border = "rgb({accent})" }} }}, '
        f'decoration = {{ glow = {{ color = "rgba({glow})" }} }}'
        "})",
    )
    quiet("pkill", "-USR1", "-x", "kitty")
    quiet("bash", str(Path.home() / ".config/wayle/generate-config.sh"))
    # Running GTK3 apps reload gtk.css only when the theme name changes. GTK4
    # apps read it at startup.
    theme = ["gsettings", "set", "org.gnome.desktop.interface", "gtk-theme"]
    quiet(*theme, "")
    quiet(*theme, GTK_THEME)


def main():
    arguments = sys.argv[1:]
    if arguments == ["--reset"]:
        if write_overrides(None, None):
            apply()
    elif len(arguments) == 2 and arguments[0] == "--print":
        print(accent_for(arguments[1]))
    elif len(arguments) == 2:
        display, image = arguments
        if display != primary_display():
            return
        sync_greeter(image, "wallpaper")
        if write_overrides(cached_accent(image), image):
            apply()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
