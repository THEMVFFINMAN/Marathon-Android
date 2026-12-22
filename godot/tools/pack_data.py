"""Packs the data files an exported build carries.

usage: pack_data.py [game data folder]

Always packs Aleph One's own data. Given a game data folder, packs that too, so
the build starts straight into the game; without one, the player is asked for it.
"""
import hashlib
import pathlib
import sys
import zipfile

godot = pathlib.Path(__file__).resolve().parent.parent
project = godot / "project"


# While a terminal is open, hide the health and weapon panels and let the
# terminal fill the screen, so its text can be read on a phone.
CHANGES = {
    "Plugins/Enhanced HUD/Plugin.lua": [
        (b"  -- net stats", b"  if Screen.term_active then return end\r\n\r\n  -- net stats"),
        (b"math.floor(sh - 260*scale)", b"math.floor(sh)"),
        (b"math.floor(sw - 400*scale)", b"math.floor(sw)"),
        (b"sy + 0.23*(sh - h)", b"sy + (sh - h)/2"),
    ],
}


def read(path, name):
    data = path.read_bytes()
    for old, new in CHANGES.get(name, []):
        if data.count(old) != 1:
            sys.exit(f"{path} is not the version this script changes: {old}")
        data = data.replace(old, new)
    return data


def pack(source, target, skip):
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as out:
        for path in sorted(source.rglob("*")):
            name = path.relative_to(source)
            if path.is_file() and name.parts[0] not in skip:
                info = zipfile.ZipInfo(name.as_posix())  # fixed date: same input, same zip
                info.compress_type = zipfile.ZIP_DEFLATED
                out.writestr(info, read(path, name.as_posix()))
    stamp = target.with_name(target.name + ".md5")  # tells the app when to unpack again
    stamp.write_text(hashlib.md5(target.read_bytes()).hexdigest())
    print(target, target.stat().st_size)


pack(godot.parent / "data", project / "engine_data.zip", {"Scenarios", "icons", "Makefile.am"})
game_zip = project / "game_data.zip"
if len(sys.argv) > 1:
    game = pathlib.Path(sys.argv[1])
    if not any(game.glob("*.sce[na]")):
        sys.exit(f"No map file in {game}")
    pack(game, game_zip, {".git", ".github", ".gitignore", ".gitattributes"})
else:
    game_zip.unlink(missing_ok=True)
    game_zip.with_name("game_data.zip.md5").unlink(missing_ok=True)
