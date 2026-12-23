// Lets the host draw its own menus: the engine reports which one belongs on
// screen, and carries out what the player picks there.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace a1host {

enum class Menu { none, main, paused };

struct Level {
	int number;
	std::string name;
	bool reached; // the player has been there, in any game
};

struct SavedGame {
	std::string path, name, level, time, played;
	std::vector<uint8_t> map; // a PNG image
};

// --- called by the host ---
void set_host_menus(bool on); // off: the engine shows its own. Set before starting.
Menu menu();
// Carried out by the engine thread, in order:
//   new <level> <difficulty>  load <path>  delete <path>    (main menu)
//   duplicate <path>  saves  levels                         (main menu)
//   gather  join  classic                                   (main menu; engine dialogs)
//   resume  leave                                           (paused)
//   cheat <shields|ammo|weapons|invincible|save>            (paused, alone)
//   set <name> <value>  apply                               (both)
//   quit                                                    (both)
void menu_command(const std::string &command, const std::string &text, int value);
int setting(const std::string &name); // the current value, or -1
// Saved games, newest first. The number changes when a requested list is ready.
std::vector<SavedGame> saved_games();
int saved_games_serial();
// Levels a game can start on, in order; likewise.
std::vector<Level> levels();
int levels_serial();

// --- called by the engine ---
bool host_menus();
short take_start_level(); // for the game about to start
// Called once each time round the main loop. Until ready, the menu shows but
// what the player picks waits.
void run_menus(Menu showing, bool ready);

} // namespace a1host
