"""Prepare private copies of the owner's PingFang files for local use."""
import hashlib
from fontTools.ttLib import TTFont


FACES = {
    "PingFang Regular.ttf": ("SC", 400),
    "PingFang Medium.ttf": ("SC", 500),
    "PingFang Bold.ttf": ("SC", 600),
    "PingFang Heavy.ttf": ("SC", 700),
    "PingFangTC.ttf": ("TC", 400),
    "PingFangTC-Medium.ttf": ("TC", 500),
    "PingFangTC-Semibold.ttf": ("TC", 600),
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def prepare_faces(directory, staging):
    for name, (region, weight) in FACES.items():
        matches = list(directory.rglob(name))
        if len(matches) != 1:
            raise ValueError(f"Expected one {name}, found {len(matches)}")
        dest = staging / f"{region}-{weight}.ttf"
        with TTFont(matches[0], recalcTimestamp=False) as font:
            if "PingFang" not in str(font["name"].getDebugName(6)).replace(" ", ""):
                raise ValueError(f"Unexpected font in {name}")
            if font.getBestCmap().get(0x24) is None:
                raise ValueError(f"Missing dollar glyph in {name}")
            os2 = font["OS/2"]
            os2.usWeightClass = weight
            os2.fsSelection = (os2.fsSelection & ~0x60) | (0x20 if weight >= 700 else 0x40 if weight == 400 else 0)
            font["head"].macStyle = (font["head"].macStyle & ~1) | int(weight >= 700)
            font.save(dest)
        yield dest
