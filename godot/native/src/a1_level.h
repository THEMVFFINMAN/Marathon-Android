// Autosaves, and what the player did on a level.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <string>

// Implemented in QuickSave.cpp.
bool a1host_write_save(const char *own_file, const char *name);

namespace a1host {

struct LevelStats {
	int serial = 0; // changes with each level finished
	std::string name;
	bool last = false;        // the game is won
	int seconds = -1;         // these two are -1 when not known: the level was
	int kills = -1;           // begun before the game kept track
	int explored = 0;         // percent of the map
	int secrets = 0, secrets_found = 0; // hidden doors
	int civilians = 0, civilians_alive = 0;
};

// --- called by the host ---
LevelStats level_stats();

// --- called by the engine ---
void level_entered(); // by playing on or starting anew, not from a saved game
void level_finished(bool last); // playing alone, while its map is still there
void update_level(bool in_game); // each time round the main loop, before it can sleep
bool autosaving();
bool suspending(); // the host wants the engine to sleep
} // namespace a1host
