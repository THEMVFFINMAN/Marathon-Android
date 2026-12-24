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

Give it the TTEP zip as a second argument to add the HD textures option:
`tools/pack_data.py <game data folder> <TTEP zip>`. TTEP v7 by Tim Vogel is in
the `plugin-removal` release of Aleph One's `data-marathon` repository.
A third argument, a folder with the unpacked M1 Upscaled Monsters, Scenery and
Weapons from <https://lochnits.com/marathon/upscales/>, supplies the pictures for
the HD sprites option. Neither pack states a licence.

## Status

- Windows: playable with keyboard and mouse
  (Ctrl+T switches to the touch controls, with the mouse as a finger)
- Widescreen at 60 frames a second, with an analog touch stick
- Optional touch aids, off by default (Preferences, TOUCH): tap to fire, high
  taps for the second trigger, auto-fire, lift to use and tilt aiming
- Game controllers (`project/game_pad.gd`), in play and in the menus. Buttons,
  stick speed and dead zone can be changed (Preferences, CONTROLLER)
- Autosaves (`native/src/a1_level.cpp`) at the start of each level and when the
  app is sent to the background. They have two slots of their own. Dying goes
  back to the latest save, whether that is the player's or an autosave
- Holding NEXT or PREV shows all weapons to pick from
- Vibration for shots, hits and touch buttons; not yet felt on a real device
- Results after each level: time, kills, secret doors and how much was explored
- Sizes for the health and weapon panels, terminal text and button opacity.
  The panels' size needs game data packed by `tools/pack_data.py`
- HD walls, floors and skies, off by default (Preferences, SCREEN). They are
  drawn by the software renderer (`native/src/a1_hd*`)
- HD sprites, off by default: monsters, items, scenery and weapons at four
  times the size (`native/src/a1_sprites*`), from the pack above. Without it, or
  where it lacks a picture, the game's own are smoothed (`a1_smooth.h`)
- New games can start on any level already reached; cheats are in Preferences
- Menus made for touch, in the style of the iOS port (`project/game_menus.gd`);
  `--classic-menus` shows Aleph One's own
- Android (arm64, Android 9 or newer): playable with touch controls in an
  emulator; not yet tested on a phone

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
