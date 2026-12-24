"""Packs the data files an exported build carries.

usage: pack_data.py [game data folder [HD texture zip [HD sprite folder]]]
       pack_data.py none

Without arguments, packs everything in godot/game_files.

Always packs Aleph One's own data. Given a game data folder, packs that too, so
the build starts straight into the game; with "none", the player is asked for it.

The zip is TTEP.v7.zip by Tim Vogel, from the "plugin-removal" release of
github.com/Aleph-One-Marathon/data-marathon. With it, the game offers HD textures.

The sprite folder holds M1_Upscaled_Monsters, M1_Upscaled_Scenery and
M1_Upscaled_Weapons from lochnits.com/marathon/upscales, as zips. Without it, HD sprites
are smoothed from the game's own pictures.
"""
import hashlib
import pathlib
import re
import struct
import sys
import zipfile
import zlib
from concurrent.futures import ThreadPoolExecutor

godot = pathlib.Path(__file__).resolve().parent.parent
project = godot / "project"
files = godot / "game_files"
args = sys.argv[1:] or [files / "marathon", files / "hd" / "TTEP.v7.zip", files / "hd"]


# Changes for a phone. While a terminal is open, hide the health and weapon
# panels and let the terminal fill the screen, so its text can be read.
CHANGES = {
    "Plugins/Enhanced HUD/Plugin.lua": [
        (b"  -- net stats", b"  if Screen.term_active then return end\r\n\r\n  -- net stats"),
        (b"math.floor(sh - 260*scale)", b"math.floor(sh)"),
        (b"math.floor(sw - 400*scale)", b"math.floor(sw)"),
        (b"sy + 0.23*(sh - h)", b"sy + (sh - h)/2"),
        # The player can choose how large the panels are. The crosshairs stay.
        (b"  for k in pairs(img) do\r\n    if type(img[k])",
         b"  local whole = scale\r\n  local panels = scale * Screen.host_hud_scale\r\n  scale = panels\r\n"
         b"  for k in pairs(img) do\r\n    scale = string.find(k, \"Crosshair\") and whole or panels\r\n    if type(img[k])"),
        (b"  pos = {}\r\n", b"  scale = panels\r\n  pos = {}\r\n"),
        (b"  bgf = Fonts.new", b"  pos.crosshairRocket.x = math.floor(rawpos.crosshairRocket.x * whole)\r\n"
         b"  pos.crosshairAlien.y = math.floor(rawpos.crosshairAlien.y * whole)\r\n\r\n  bgf = Fonts.new"),
    ],
}


def read(path, name):
    data = path.read_bytes()
    for old, new in CHANGES.get(name, []):
        if data.count(old) != 1:
            sys.exit(f"{path} is not the version this script changes: {old}")
        data = data.replace(old, new)
    return data


def hd_textures(path):
    """The pictures, under the names that the engine looks for."""
    found = {}
    with zipfile.ZipFile(path) as pack:
        for name in pack.namelist():
            place = re.search(r"/Collections/(\d\d/\d\d\.dds)$", name)
            if place:
                found["HD Textures/" + place[1]] = pack.read(name)
            elif name.endswith(".rtf"):
                found["HD Textures/TTEP.rtf"] = pack.read(name)  # who made them
    if "HD Textures/17/00.dds" not in found:
        sys.exit(f"{path} is not the HD texture pack")
    return found


def hd_sprites(folder):
    """All pictures in one file; its layout is described in a1_sprites.cpp."""
    pictures = {}
    for kind in ("Monsters", "Scenery", "Weapons"):
        zips = list(folder.glob(f"M1_Upscaled_{kind}_*.zip"))
        if len(zips) != 1:
            sys.exit(f"{folder} needs one M1_Upscaled_{kind} zip")
        source = zipfile.ZipFile(zips[0])
        top = zips[0].stem + "/"
        for tag in re.findall(r"<texture ([^>]*)>", source.read(top + "Shapes.mml").decode()):
            about = dict(re.findall(r'(\w+)="([^"]*)"', tag))
            data = source.read(top + about["normal_image"])
            height, width = struct.unpack_from("<II", data, 12)
            size = (width + 3) // 4 * ((height + 3) // 4) * 16
            if data[84:88] != b"DXT5" or len(data) < 128 + size:
                sys.exit(f"{about['normal_image']} is not in the expected format")
            key = tuple(int(about[name]) for name in ("coll", "clut", "bitmap"))
            pictures[key] = (width, height, data[128:128 + size])
    with ThreadPoolExecutor(4) as threads:
        bodies = list(threads.map(lambda key: zlib.compress(pictures[key][2], 9), sorted(pictures)))
    start = 8 + 18 * len(pictures)
    index = []
    for key, data in zip(sorted(pictures), bodies):
        width, height, _ = pictures[key]
        index.append(struct.pack("<5H2I", *key, width, height, start, len(data)))
        start += len(data)
    return {"HD Sprites.pack": b"".join([b"A1SP", struct.pack("<I", len(pictures)), *index, *bodies])}


def pack(source, target, skip, more={}):
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as out:
        for path in sorted(source.rglob("*")):
            name = path.relative_to(source)
            if path.is_file() and name.parts[0] not in skip:
                info = zipfile.ZipInfo(name.as_posix())  # fixed date: same input, same zip
                info.compress_type = zipfile.ZIP_DEFLATED
                out.writestr(info, read(path, name.as_posix()))
        for name in sorted(more):
            info = zipfile.ZipInfo(name)
            info.compress_type = zipfile.ZIP_DEFLATED
            out.writestr(info, more[name])
    stamp = target.with_name(target.name + ".md5")  # tells the app when to unpack again
    stamp.write_text(hashlib.md5(target.read_bytes()).hexdigest())
    print(target, target.stat().st_size)


pack(godot.parent / "data", project / "engine_data.zip", {"Scenarios", "icons", "Makefile.am"})
game_zip = project / "game_data.zip"
if args[0] != "none":
    game = pathlib.Path(args[0])
    if not any(game.glob("*.sce[na]")):
        sys.exit(f"No map file in {game}")
    pack(game, game_zip, {".git", ".github", ".gitignore", ".gitattributes"},
         {**(hd_textures(args[1]) if len(args) > 1 else {}),
          **(hd_sprites(pathlib.Path(args[2])) if len(args) > 2 else {})})
else:
    game_zip.unlink(missing_ok=True)
    game_zip.with_name("game_data.zip.md5").unlink(missing_ok=True)
