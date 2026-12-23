// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
#include "map.h"
#include "platforms.h"
#include "player.h"
#include "interface.h"
#include "FileHandler.h"
#include "a1_level.h"

#include <fstream>
#include <mutex>
#include <vector>

namespace a1host {
namespace {
// Where the counts stood when a level was entered. A saved game only holds the
// totals, so this is kept in a file. A game is known by its random seed.
struct Arrival { unsigned seed; int level, tick, kills; };
const size_t kMostArrivals = 500;

std::mutex g_mutex;
LevelStats g_stats;

// For the engine thread only.
std::vector<Arrival> arrivals;
bool arrivals_read = false;
bool entered = false;
bool saved = false; // since the host asked the engine to sleep
bool saving = false;

std::string arrivals_path() {
	FileSpecifier file;
	file.SetToLocalDataDir();
	file += "Level Arrivals";
	return file.GetPath();
}

void read_arrivals() {
	if (arrivals_read) return;
	arrivals_read = true;
	std::ifstream in(arrivals_path());
	for (Arrival a; in >> a.seed >> a.level >> a.tick >> a.kills;) arrivals.push_back(a);
}

unsigned seed() { return dynamic_world->game_information.initial_random_seed; }

bool playing_alone() {
	return local_player && player_controlling_game() && dynamic_world->player_count == 1;
}

void note_arrival() {
	read_arrivals();
	arrivals.push_back({ seed(), dynamic_world->current_level_number, dynamic_world->tick_count,
		local_player->monster_damage_given.kills });
	if (arrivals.size() > kMostArrivals) arrivals.erase(arrivals.begin());
	std::ofstream out(arrivals_path());
	for (const Arrival &a : arrivals) out << a.seed << ' ' << a.level << ' ' << a.tick << ' ' << a.kills << '\n';
}

// The player may have entered a level several times, from older saved games.
const Arrival *find_arrival() {
	read_arrivals();
	for (auto a = arrivals.rbegin(); a != arrivals.rend(); ++a)
		if (a->seed == seed() && a->level == dynamic_world->current_level_number &&
				a->tick <= dynamic_world->tick_count && a->kills <= local_player->monster_damage_given.kills)
			return &*a;
	return nullptr;
}

void autosave(const char *file, const char *name) {
	saving = true;
	a1host_write_save(file, name);
	saving = false;
}
} // namespace

LevelStats level_stats() {
	std::lock_guard<std::mutex> lock(g_mutex);
	return g_stats;
}

bool autosaving() { return saving; }

void level_entered() { entered = true; }

void level_finished(bool last) {
	if (!local_player || dynamic_world->player_count != 1) return;
	LevelStats stats;
	stats.name = mac_roman_to_utf8(static_world->level_name);
	stats.last = last;
	if (const Arrival *arrival = find_arrival()) {
		stats.seconds = (dynamic_world->tick_count - arrival->tick) / TICKS_PER_SECOND;
		stats.kills = local_player->monster_damage_given.kills - arrival->kills;
	}
	int seen = 0;
	for (short i = 0; i < dynamic_world->polygon_count; ++i)
		if (POLYGON_IS_IN_AUTOMAP(i)) ++seen;
	stats.explored = seen * 100 / std::max<int>(1, dynamic_world->polygon_count);
	for (short i = 0; i < dynamic_world->platform_count; ++i) {
		const platform_data *platform = get_platform_data(i);
		if (!PLATFORM_IS_SECRET(platform)) continue;
		++stats.secrets;
		if (POLYGON_IS_IN_AUTOMAP(platform->polygon_index)) ++stats.secrets_found;
	}
	stats.civilians = dynamic_world->current_civilian_count;
	stats.civilians_alive = std::max(0, stats.civilians - dynamic_world->current_civilian_causalties);
	std::lock_guard<std::mutex> lock(g_mutex);
	stats.serial = g_stats.serial + 1;
	g_stats = std::move(stats);
}

void update_level(bool in_game) {
	const bool alone = in_game && playing_alone();
	if (entered && in_game) {
		entered = false;
		if (alone) {
			note_arrival();
			autosave("Autosave Level", "Autosave: start of level");
		}
	}
	if (!suspending()) {
		saved = false;
	} else if (!saved && alone && !PLAYER_IS_DEAD(local_player)) {
		saved = true;
		autosave("Autosave Interrupted", "Autosave: interrupted");
	}
}
} // namespace a1host
