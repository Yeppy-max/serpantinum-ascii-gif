#!/usr/bin/env python3
"""Turns a GIF or a video into a GIF drawn with text characters.

ffmpeg reads the source and shrinks it to one pixel per character. This script picks the
character for each of those pixels and draws it from a bitmap font. ffmpeg then colours the
result and writes the GIF. Only python3 and ffmpeg are needed.

The answer is one line of JSON: {"gif": path} or {"error": code, "detail": text}.
"""

import argparse
import collections
import hashlib
import json
import math
import operator
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

VERSION = 2  # raise it when the same options should give a new picture
HERE = os.path.dirname(os.path.abspath(__file__))

SHADES = "░▒▓█"  # the fonts do not have them, so shade() draws them
SETS = {
    "classic": ".:-=+*#%@",
    "detailed": ".'`^\",:;Il!i><~+_-?][}{1)(|/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$",
    "blocks": SHADES,
    "binary": "01",
    "letters": "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
}
FONTS = ((9, 15, "9x15B.bdf"), (6, 13, "6x13B.bdf"))
# These two need no font. Dots grow with the tone, and a braille cell is 2 by 4 dots of one size.
DOTS = "".join(map(chr, range(0xE000, 0xE008)))
DOT_CELLS = (11, 7)
BRAILLE_CELLS = (6, 3)
# For outlines a spot is looked at in parts, across and down, and each part has one of a few levels
OUTLINE = "".join(map(chr, range(33, 127)))
PARTS = (3, 4)
LEVELS = 5
BAYER = (0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5)
LARGE_FONT_PIXELS = 600_000  # above this size the small font is used
MIN_DELAY = 6  # hundredths of a second, so at most 16.7 frames per second
KEEP_PER_SLOT = 12
KINDS = (".gif", ".mp4", ".webm", ".mkv", ".mov", ".avi", ".m4v")
KEEP_DAYS = 30


class Failure(Exception):
    def __init__(self, code, detail=""):
        super().__init__(code)
        self.code = code
        self.detail = detail


def run(argv, **kwargs):
    try:
        done = subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, check=False, **kwargs)
    except FileNotFoundError:
        raise Failure("no_ffmpeg", argv[0]) from None
    if done.returncode != 0:
        lines = done.stderr.decode("utf-8", "replace").strip().splitlines()
        raise Failure("unreadable", lines[-1] if lines else "")
    return done.stdout


def ratio(text, fallback):
    """Reads 30000/1001 or 4:3."""
    try:
        top, bottom = re.split("[/:]", text)
        value = float(top) / float(bottom)
    except (TypeError, ValueError, ZeroDivisionError):
        return fallback
    return value if value > 0 else fallback


def probe(path):
    out = run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_streams", "-of", "json", "--", path])
    streams = json.loads(out).get("streams") or []
    if not streams or not streams[0].get("width"):
        raise Failure("unreadable", "no picture in this file")
    stream = streams[0]
    aspect = stream["width"] * ratio(stream.get("sample_aspect_ratio"), 1.0) / stream["height"]
    turned = any(abs(int(d.get("rotation", 0))) % 180 == 90 for d in stream.get("side_data_list", []))
    alpha = re.search(r"pal8|rgba|bgra|argb|abgr|yuva|gbrap|ya\d", stream.get("pix_fmt", "")) is not None
    return 1 / aspect if turned else aspect, ratio(stream.get("avg_frame_rate"), 10.0), alpha


def shade(width, height, level):
    """A square that is one to four quarters full."""
    order = ((0, 2), (3, 1))
    return [bytes(255 if order[y % 2][x % 2] < level else 0 for x in range(width)) for y in range(height)]


def dot(size, radius):
    """A round dot in the middle of a square."""
    middle = (size - 1) / 2
    return [bytes(255 if math.hypot(x - middle, y - middle) <= radius else 0 for x in range(size)) for y in range(size)]


def grid_of_dots(size):
    """An empty place and eight dots, up to one that touches its neighbours."""
    sizes = {c: dot(size, (i + 2) / 9 * size * 0.55) for i, c in enumerate(DOTS)}
    return {" ": dot(size, -1), **sizes}


def load_font(name):
    """Reads a BDF font as {character: rows}, each row a bytes of 0 and 255."""
    glyphs = {}
    width = code = 0
    rows = None
    with open(os.path.join(HERE, "fonts", name), encoding="ascii") as file:
        for line in file:
            word, _, rest = line.strip().partition(" ")
            if word == "FONTBOUNDINGBOX":
                width = int(rest.split()[0])
            elif word == "ENCODING":
                code = int(rest)
            elif word == "BITMAP":
                rows = []
            elif word == "ENDCHAR":
                glyphs[chr(code)] = rows
                rows = None
            elif rows is not None:
                bits = bin(int(word, 16))[2:].zfill(len(word) * 4)[:width]
                rows.append(bytes(255 if bit == "1" else 0 for bit in bits))
    height = len(glyphs[" "])
    glyphs.update({c: shade(width, height, i + 1) for i, c in enumerate(SHADES)})
    return glyphs


def choose_ramp(characters, glyphs):
    """The characters from the emptiest to the fullest. A space is always the first one."""
    ink = {c: sum(sum(row) for row in glyphs[c]) for c in dict.fromkeys(characters) if c in glyphs}
    ink[" "] = 0
    ramp = sorted(ink, key=ink.get)
    if len(ramp) < 2:
        return None, None
    # Half by ink and half by order: ink alone would leave most characters of a short set unused.
    place = [(i / (len(ramp) - 1) + ink[c] / ink[ramp[-1]]) / 2 for i, c in enumerate(ramp)]
    return ramp, place


def tones(gray, invert):
    """How full a spot of each brightness should be, from 0 to 1, stretched to the contrast of the source."""
    counts = collections.Counter(gray)
    total = sum(counts.values())
    low = high = None
    seen = 0
    for value in sorted(counts):
        seen += counts[value]
        if low is None and seen > total * 0.01:
            low = value
        if seen >= total * 0.99:
            high = value
            break
    if high - low < 40:  # nearly one colour: do not turn its noise into a pattern
        low, high = max(0, low - 20), min(255, high + 20)
    wants = []
    for value in range(256):
        want = min(1.0, max(0.0, (value - low) / (high - low)))
        want = (want + want * want * (3 - 2 * want)) / 2  # a little more contrast in the middle
        wants.append(1 - want if invert else want)
    return wants


def by_ramp(gray, wants, place):
    """The character of every spot, as its position in the ramp."""
    return gray.translate(bytes(min(range(len(place)), key=lambda i: abs(place[i] - want)) for want in wants))


def by_dots(gray, wants, width):
    """A dot or none for every spot. The pattern stands still, so it does not flicker in a film."""
    tables = [bytes(1 if want > (step + 0.5) / 16 else 0 for want in wants) for step in BAYER]
    out = bytearray(len(gray))
    for number, start in enumerate(range(0, len(gray), width)):
        line = gray[start:start + width]
        for x in range(4):
            out[start + x:start + width:4] = line[x::4].translate(tables[number % 4 * 4 + x])
    return bytes(out)


def outline_parts(rows):
    """How full each part of a character is, from 0 to 1. A part also feels what is close to it."""
    height, width = len(rows), len(rows[0])
    across, down = PARTS
    found = []
    for y in range(down):
        for x in range(across):
            middle = ((x + 0.5) * width / across - 0.5, (y + 0.5) * height / down - 0.5)
            total = weight = 0
            for j, row in enumerate(rows):
                for i, ink in enumerate(row):
                    near = math.exp(-((i - middle[0]) / width * across) ** 2 * 1.6 - ((j - middle[1]) / height * down) ** 2 * 1.6)
                    total += near * ink
                    weight += near * 255
            found.append(total / weight)
    return found


class Outline(dict):
    """The character that looks most like a spot, for the levels of the parts of the spot."""

    def __init__(self, ramp, glyphs):
        super().__init__()
        parts = [outline_parts(glyphs[c]) for c in ramp]
        full = max(max(part) for part in parts)
        self.shapes = [[value / full for value in part] for part in parts]
        self.sizes = [sum(value * value for value in part) for part in self.shapes]

    def __missing__(self, levels):
        top = max(levels)
        if top == 0:
            self[levels] = 0
            return 0
        # The weaker parts of the spot are made weaker still, so an edge stands out
        spot = [2 * (level / top) ** 1.7 * top / (LEVELS - 1) for level in levels]
        best = [size - sum(map(operator.mul, spot, shape)) for size, shape in zip(self.sizes, self.shapes)]
        self[levels] = result = best.index(min(best))
        return result


def split_parts(gray, columns):
    """The parts of all spots, one after the other: first every upper left one, and so on."""
    across, down = PARTS
    wide = columns * across
    return [
        b"".join(gray[start + x:start + wide:across] for start in range(y * wide, len(gray), wide * down))
        for y in range(down) for x in range(across)
    ]


def by_outline(planes, wants, shapes):
    table = bytes(round(want * (LEVELS - 1)) for want in wants)
    return bytes(map(shapes.__getitem__, zip(*(plane.translate(table) for plane in planes))))


def rgb(text):
    if not re.fullmatch(r"#[0-9a-fA-F]{6}", text):
        raise Failure("bad_option", text)
    return bytes.fromhex(text[1:])


def shrink(options, size, fps, alpha, folder):
    """One pixel per character: brightness, colour and, if there is one, transparency.

    For outlines the brightness has a few pixels per character.
    """
    fine = options.set == "outline"
    colour = options.color == "original"
    chain = f"fps={fps}"
    if alpha:
        chain += ",format=gbrap,premultiply=inplace=1"
    whole = f"scale={size[0]}:{size[1]}:flags=area"
    after = ",format=gbrap,unpremultiply=inplace=1" if alpha else ""
    if not fine:
        chain += "," + whole + after
    # Sharpened, because a line one character wide would otherwise melt into its surroundings.
    # Not at the edge of something cut out: that would come out brighter than the thing itself.
    sharpen = "" if alpha else "format=yuv444p,unsharp=3:3:0.9:3:3:0,"
    parts = ["gray"] + (["colour"] if colour else []) + (["alpha"] if alpha else [])
    filters = {"gray": sharpen + "format=gray", "colour": "format=rgb24", "alpha": "alphaextract,format=gray"}
    if fine:
        parted = f"scale={size[0] * PARTS[0]}:{size[1] * PARTS[1]}:flags=area"
        filters = {part: (parted if part == "gray" else whole) + after + "," + filters[part] for part in parts}
    graph = f"[0:v:0]{chain},split={len(parts)}" + "".join(f"[{p}0]" for p in parts)
    graph += "".join(f";[{p}0]{filters[p]}[{p}]" for p in parts)
    argv = ["ffmpeg", "-v", "error", "-nostdin", "-y"]
    if options.start > 0:
        argv += ["-ss", str(options.start)]
    argv += ["-t", str(options.seconds), "-i", "file:" + options.source, "-filter_complex", graph]
    for part in parts:
        argv += ["-map", f"[{part}]", "-f", "rawvideo", os.path.join(folder, part)]
    run(argv)
    found = {}
    for part in parts:
        with open(os.path.join(folder, part), "rb") as file:
            found[part] = file.read()
    return found


class Tones(dict):
    """The colour of a character for the colour of its spot.

    Thin characters cover little of their square, so the colour has to stand out more than in the
    source: lighter on something dark, darker on something light. The hue stays. How bright the
    spot is already shows in the character that stands there.
    """

    def __init__(self, light):
        super().__init__()
        self.light = light

    def __missing__(self, colour):
        if self.light:
            bright = luminance(colour)
            scale = min(1, 105 / bright) if bright else 0
            made = [part * scale for part in colour]
        else:
            top = max(colour)
            scale = (115 + 140 * (top / 255) ** 0.6) / top if top else 0
            made = [part * scale for part in colour]
            bright = luminance(made)
            if bright < 100:  # a full blue is still dark
                white = (100 - bright) / (255 - bright)
                made = [part + (255 - part) * white for part in made]
        self[colour] = result = bytes(min(255, round(part)) for part in made)
        return result


def luminance(colour):
    return 0.299 * colour[0] + 0.587 * colour[1] + 0.114 * colour[2]


def set_tones(colour, light, path):
    cells = zip(colour[0::3], colour[1::3], colour[2::3])
    with open(path, "wb") as file:
        file.write(b"".join(map(Tones(light).__getitem__, cells)))


def build_palette(options, size, folder):
    """256 colours as RGBA. The last one is transparent, the one before is the background."""
    if options.color == "original":
        raw = run([
            "ffmpeg", "-v", "error", "-nostdin", "-f", "rawvideo", "-pixel_format", "rgb24",
            "-video_size", f"{size[0]}x{size[1]}", "-i", os.path.join(folder, "colour"),
            "-vf", "palettegen=max_colors=254:reserve_transparent=0", "-f", "rawvideo", "-pix_fmt", "rgba", "-",
        ])
        entries = bytearray(raw[: 254 * 4])
    else:
        entries = bytearray((rgb(options.color) + b"\xff") * 254)
    back = rgb(options.background) if options.background != "none" else bytes(entries[:3])
    entries += back + b"\xff" + b"\x00\x00\x00\x00"
    path = os.path.join(folder, "palette")
    with open(path, "wb") as file:
        file.write(entries)
    return path


def choose_grid(options, aspect):
    """How many spots there are, how large each is drawn, and the characters for them."""
    small = lambda columns, rows, cell: columns * cell[0] * rows * cell[1] <= LARGE_FONT_PIXELS
    if options.set in ("dots", "braille") and not options.characters:
        fine = options.set == "braille"
        columns = options.columns * (2 if fine else 1)
        rows = max(1, min(300, round(options.columns / aspect / (2 if fine else 1)))) * (4 if fine else 1)
        for side in BRAILLE_CELLS if fine else DOT_CELLS:
            if small(columns, rows, (side, side)):
                break
        glyphs = {" ": dot(side, -1), DOTS[0]: dot(side, side * 0.36)} if fine else grid_of_dots(side)
        return (columns, rows), (side, side), glyphs, "".join(glyphs)
    for cell_width, cell_height, name in FONTS:
        rows = max(1, min(300, round(options.columns / aspect * cell_width / cell_height)))
        cell = (cell_width, cell_height)
        if small(options.columns, rows, cell):
            break
    if options.set == "outline":
        return (options.columns, rows), cell, load_font(name), options.characters or OUTLINE
    return (options.columns, rows), cell, load_font(name), options.characters or SETS.get(options.set, SETS["detailed"])


def draw(options, index, ramp, glyphs, size, cell, fps, count, folder, target):
    columns, rows = size
    width, height = columns * cell[0], rows * cell[1]
    palette = build_palette(options, size, folder)
    if options.color == "original":
        colour = ["-f", "rawvideo", "-pixel_format", "rgb24", "-video_size", f"{columns}x{rows}", "-framerate", fps,
                  "-i", os.path.join(folder, "colour")]
        paint = f"[0:v]scale={width}:{height}:flags=neighbor,format=gbrap[paint]"
    else:
        colour = ["-f", "lavfi", "-i", f"color=c=0x{options.color[1:]}:s={width}x{height}:r={fps},format=gbrap"]
        paint = "[0:v]null[paint]"
    graph = paint + ";[paint][1:v]alphamerge[text]"
    if options.background != "none":
        graph += f";color=c=0x{options.background[1:]}:s={width}x{height}:r={fps},format=gbrp[back]"
        graph += ";[back][text]overlay=format=gbrp:shortest=1[text2]"
    else:
        graph += ";[text]null[text2]"
    graph += ";[text2][2:v]paletteuse=dither=none:alpha_threshold=128[out]"
    argv = ["ffmpeg", "-v", "error", "-y"] + colour + [
        "-f", "rawvideo", "-pixel_format", "gray", "-video_size", f"{width}x{height}", "-framerate", fps, "-i", "pipe:0",
        "-f", "rawvideo", "-pixel_format", "rgba", "-video_size", "16x16", "-i", palette,
        "-filter_complex", graph, "-map", "[out]", "-frames:v", str(count), "-loop", "0", "-f", "gif", target,
    ]
    # For every pixel of a cell, a table from the character to that pixel: whole lines at once
    pixels = [[bytes(glyphs[c][y][x] for c in ramp).ljust(256, b"\0") for x in range(cell[0])] for y in range(cell[1])]
    with tempfile.TemporaryFile() as errors:
        encoder = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=errors)
        try:
            for start in range(0, count * columns * rows, columns):
                text = index[start:start + columns]
                made = bytearray(width * height // rows)
                for y, line in enumerate(pixels):
                    for x, table in enumerate(line):
                        made[y * width + x:(y + 1) * width:cell[0]] = text.translate(table)
                encoder.stdin.write(made)
            encoder.stdin.close()
        except BrokenPipeError:
            pass
        except BaseException:
            encoder.kill()
            raise
        if encoder.wait() != 0:
            errors.seek(0)
            raise Failure("write_failed", errors.read().decode("utf-8", "replace").strip()[-300:])


def convert(options, target):
    aspect, source_fps, alpha = probe(options.source)
    delay = max(MIN_DELAY, round(100 / source_fps))
    fps = f"100/{delay}"
    # Browsers show a delay below 2 as 10
    played = f"100/{max(2, round(delay / options.speed))}"
    size, cell, glyphs, characters = choose_grid(options, aspect)
    ramp, place = choose_ramp(characters, glyphs)
    if options.set == "outline" and ramp is None:
        ramp, place = choose_ramp(OUTLINE, glyphs)
    if ramp is None:
        ramp, place = choose_ramp(SETS.get(options.set, SETS["classic"]), glyphs)

    with tempfile.TemporaryDirectory(prefix="work-", dir=options.cache) as folder:
        found = shrink(options, size, fps, alpha, folder)
        cells = size[0] * size[1]
        fine = PARTS[0] * PARTS[1] if options.set == "outline" else 1
        count = min(len(data) // (cells * {"colour": 3, "gray": fine}.get(part, 1)) for part, data in found.items())
        if count < 1:
            raise Failure("no_frames")
        gray = found["gray"][: count * cells * fine]
        if fine > 1:
            planes = split_parts(gray, size[0])
            gray = planes[fine // 2]  # one for every spot is enough to see how bright it all is
        solid = found.get("alpha", b"")[: count * cells]
        if solid and min(solid) >= 128:
            solid = b""
        wants = tones(bytes(g for g, a in zip(gray, solid) if a >= 128) or gray if solid else gray, options.invert != options.light)
        if options.set == "braille" and not options.characters:
            if solid:
                wants = [max(want, 0.1) for want in wants]
            index = by_dots(gray, wants, size[0])
        elif fine > 1:
            index = by_outline(planes, wants, Outline(ramp, glyphs))
        else:
            index = by_ramp(gray, wants, place)
        if solid and options.set == "braille" and not options.characters:
            index = bytes(i if a >= 128 else 0 for i, a in zip(index, solid))
        elif solid:
            # Only what is cut out is empty: the darkest tone must not become a space
            index = bytes(max(1, i) if a >= 128 else 0 for i, a in zip(index, solid))
        if "colour" in found:
            set_tones(found["colour"][: count * cells * 3], options.light, os.path.join(folder, "colour"))
        draw(options, index, ramp, glyphs, size, cell, played, count, folder, target)


def pictures_folder():
    try:
        named = subprocess.run(["xdg-user-dir", "PICTURES"], capture_output=True, text=True, check=False).stdout.strip()
    except FileNotFoundError:
        named = ""
    home = os.path.expanduser("~")
    return named if named and os.path.realpath(named) != os.path.realpath(home) else os.path.join(home, "Pictures")


def free_name(folder, stem):
    number = 1
    while True:
        path = os.path.join(folder, f"{stem}-ascii{'' if number == 1 else '-' + str(number)}.gif")
        if not os.path.exists(path):
            return path
        number += 1


def write_atomically(options, target):
    os.makedirs(os.path.dirname(target) or ".", exist_ok=True)
    part = target + ".part"
    try:
        convert(options, part)
        os.replace(part, target)
    finally:
        if os.path.exists(part):
            os.remove(part)


def cached(options):
    """Converts only when the file or an option changed since the last time."""
    info = os.stat(options.source)
    facts = [VERSION, options.source, info.st_mtime_ns, info.st_size, options.columns, options.set, options.characters,
             options.color, options.background, options.invert, options.light, options.start, options.seconds, options.speed]
    digest = hashlib.sha256(json.dumps(facts).encode()).hexdigest()[:16]
    slot = re.sub(r"[^A-Za-z0-9_]", "_", options.slot)
    target = os.path.join(options.cache, f"{slot}-{digest}.gif")
    if os.path.exists(target):
        os.utime(target)
    else:
        write_atomically(options, target)
    tidy(options.cache, slot)
    return target


def tidy(folder, slot):
    """Keeps the last few GIFs of this widget. Drops those of widgets that are gone, and what was
    left when the shell stopped a conversion half way."""
    mine = []
    now = time.time()
    for entry in os.scandir(folder):
        age = now - entry.stat(follow_symlinks=False).st_mtime
        if re.fullmatch(r"work-\w+", entry.name) and entry.is_dir(follow_symlinks=False):
            if age > 3600:
                shutil.rmtree(entry.path, ignore_errors=True)
        elif re.fullmatch(r"\w+-[0-9a-f]{16}\.gif\.part", entry.name):
            if age > 3600:
                os.remove(entry.path)
        elif re.fullmatch(r"\w+-[0-9a-f]{16}\.gif", entry.name):
            if entry.name.startswith(slot + "-"):
                mine.append((age, entry.path))
            elif age > KEEP_DAYS * 86400:
                os.remove(entry.path)
    for _, path in sorted(mine)[KEEP_PER_SLOT:]:
        os.remove(path)


def following(path, back):
    """The file after this one in its folder, by name. After the last one comes the first."""
    folder = os.path.dirname(path)
    if not os.path.isdir(folder):
        raise Failure("missing", folder)
    names = [n for n in os.listdir(folder) if n.lower().endswith(KINDS) and not n.startswith(".") and os.path.isfile(os.path.join(folder, n))]
    order = lambda name: [int(part) if part.isdigit() else part for part in re.split(r"(\d+)", name.lower())]
    names.sort(key=order)
    if not names:
        raise Failure("missing", folder)
    mine = os.path.basename(path)
    if back:
        before = [n for n in names if order(n) < order(mine)]
        return os.path.join(folder, before[-1] if before else names[-1])
    after = [n for n in names if order(n) > order(mine)]
    return os.path.join(folder, after[0] if after else names[0])


def main():
    parser = argparse.ArgumentParser(description="Turn a GIF or a video into a GIF drawn with text characters.")
    parser.add_argument("source", help="the GIF or video")
    parser.add_argument("output", nargs="?", help="where to save it, by default the Pictures folder")
    parser.add_argument("--columns", type=int, default=80, help="characters per line, 10 to 200 (default 80)")
    parser.add_argument("--set", choices=sorted([*SETS, "dots", "braille", "outline"]), default="detailed", help="which characters to use (default detailed)")
    parser.add_argument("--characters", default="", help="your own characters instead of a set")
    parser.add_argument("--color", default="original", help="original or #rrggbb")
    parser.add_argument("--background", default="none", help="none or #rrggbb")
    parser.add_argument("--invert", action="store_true", help="swap the full and the empty parts")
    parser.add_argument("--light", action="store_true", help="for a light background: dark characters where the picture is dark")
    parser.add_argument("--start", type=float, default=0, help="where to start, in seconds")
    parser.add_argument("--seconds", type=float, default=10, help="how much to convert (default 10, at most 30)")
    parser.add_argument("--speed", type=float, default=1, help="how fast the GIF plays, 0.25 to 3 (default 1)")
    parser.add_argument("--next", action="store_true", help="only print which file comes after this one in its folder")
    parser.add_argument("--back", action="store_true", help="with --next: which one comes before")
    parser.add_argument("--cache", help=argparse.SUPPRESS)
    parser.add_argument("--slot", default="widget", help=argparse.SUPPRESS)
    options = parser.parse_args()
    options.source = os.path.abspath(options.source)
    options.columns = min(200, max(10, options.columns))
    options.seconds = min(30.0, max(0.1, options.seconds))
    options.start = max(0.0, options.start)
    options.speed = min(3.0, max(0.25, options.speed))
    try:
        if options.next:
            print(json.dumps({"file": following(options.source, options.back)}))
            return 0
        for value in (options.color, options.background):
            if value not in ("original", "none"):
                rgb(value)
        if not os.path.isfile(options.source):
            raise Failure("missing", options.source)
        if options.cache:
            target = cached(options)
        else:
            stem = os.path.splitext(os.path.basename(options.source))[0]
            target = os.path.abspath(options.output) if options.output else free_name(pictures_folder(), stem)
            write_atomically(options, target)
        answer = {"gif": target}
    except Failure as failure:
        answer = {"error": failure.code, "detail": failure.detail}
    except OSError as failure:
        answer = {"error": "write_failed", "detail": str(failure)}
    print(json.dumps(answer))
    return 1 if "error" in answer else 0


if __name__ == "__main__":
    sys.exit(main())
