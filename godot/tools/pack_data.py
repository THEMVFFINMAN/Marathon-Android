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


def pack(source, target, skip):
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as out:
        for path in sorted(source.rglob("*")):
            name = path.relative_to(source)
            if path.is_file() and name.parts[0] not in skip:
                info = zipfile.ZipInfo(name.as_posix())  # fixed date: same input, same zip
                info.compress_type = zipfile.ZIP_DEFLATED
                out.writestr(info, path.read_bytes())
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
