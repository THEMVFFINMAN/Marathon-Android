"""Packs Aleph One's own data files (not game data) for exported builds."""
import pathlib
import zipfile

godot = pathlib.Path(__file__).resolve().parent.parent
source = godot.parent / "data"
target = godot / "project" / "engine_data.zip"
SKIP = {"Scenarios", "icons", "Makefile.am"}

with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as out:
    for path in sorted(source.rglob("*")):
        name = path.relative_to(source)
        if path.is_file() and name.parts[0] not in SKIP:
            info = zipfile.ZipInfo(name.as_posix())  # fixed date: same input, same zip
            info.compress_type = zipfile.ZIP_DEFLATED
            out.writestr(info, path.read_bytes())
print(target, target.stat().st_size)
