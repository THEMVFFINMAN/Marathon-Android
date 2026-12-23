# Marathon-Android

Aleph One's engine running inside Godot 4.8 as a GDExtension.

The engine is the real C++ code in `Source_Files/`, on its own thread. Godot
shows its frames, plays its audio and sends it input. Changes to engine files
are guarded by `A1_GODOT`, so upstream changes can still be merged.

- `native/`: the extension, its CMake build and its vcpkg dependencies
- `project/`: the Godot project

Game data is not in this repository. `tools/pack_data.py` puts it into the app
from a folder holding the original files (`Map.scen`, `Shapes.shps`,
`Sounds.sndz`, and so on). Run it once before
starting the project in the editor, too. Without it the app asks for the files.

## Status

- Windows: playable with keyboard and mouse
  (Ctrl+T switches to the touch controls, with the mouse as a finger)
- Widescreen at 60 frames a second, with an analog touch stick
- Optional touch aids, off by default (Preferences, TOUCH): tap to fire,
  auto-fire and tilt aiming
- Menus made for touch, in the style of the iOS port (`project/game_menus.gd`);
  `--classic-menus` shows Aleph One's own
- Android (arm64, Android 9 or newer): playable with touch controls in an
  emulator; not yet tested on a phone. No gamepad support yet.

## Building (from a Windows machine)

Needs MinGW-w64, CMake, Ninja, vcpkg, godot-cpp (4.8 API) at
`../deps/godot-cpp`, and NDK r28 for Android.

1. `vcpkg install` with `--x-manifest-root=godot/native`,
   `--overlay-triplets=godot/native/triplets`,
   `--overlay-ports=godot/native/ports`, `--host-triplet=a1-mingw` and
   `--triplet=a1-mingw` (Windows) or `--triplet=a1-android` (arm64).
2. Configure `godot/native` with CMake using vcpkg's toolchain file, the same
   triplets, `VCPKG_INSTALLED_DIR` set to that install and
   `VCPKG_MANIFEST_INSTALL=OFF`. For Android also set
   `VCPKG_CHAINLOAD_TOOLCHAIN_FILE` to the NDK's `android.toolchain.cmake`,
   `ANDROID_ABI=arm64-v8a` and `ANDROID_PLATFORM=android-28`.
3. Build the `aleph_one` target. The library lands in `project/bin/`.
4. For Android, run `tools/pack_data.py <game data folder>`, then export the
   `Android` preset from Godot.

Automated check: `godot --path godot/project -- --scenario=<dir> --steps="..."`,
see `project/test_driver.gd`.

## Licence

GPLv3 or later, as Aleph One; see `COPYING`.

The menu pictures in `project/ui/` come from the
[iOS port](https://github.com/TrajansRow/marathon-ios) and are copyright Bungie.
`squarish_sans.ttf` is Squarish Sans CT by Tim Larson, under the SIL Open Font
License.
