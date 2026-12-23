// Finds what the action key would work on, without touching it.
// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
#include "map.h"
#include "player.h"
#include "projectiles.h"
#include "monsters.h"
#include "computer_interface.h"
#define DONT_REPEAT_DEFINITIONS
#include "projectile_definitions.h"
#include "a1_hints.h"

#include <algorithm>
#include <atomic>

extern short get_panel_class(short panel_type);
extern projectile_definition *get_projectile_definition(short type);
extern short a1host_projectile_in_hand(short player_index);
extern bool a1host_is_hostile(short monster_index, short target_index);

namespace {
std::atomic<a1host::Use> g_use{ a1host::Use::nothing };
std::atomic<bool> g_map_open{ false };
std::atomic<bool> g_auto_fire{ false };

const int kFarthestShot = 14; // world units; about as far as the first levels are lit

a1host::Use find_use() {
	using a1host::Use;
	if (PLAYER_IS_TOTALLY_DEAD(local_player)) return Use::restart; // the action key starts again
	if (PLAYER_IS_DEAD(local_player)) return Use::nothing;
	short type;
	const short index = find_action_key_target(local_player_index, MAXIMUM_ACTIVATION_RANGE, &type, false);
	if (index == NONE) return Use::nothing;
	if (type == _target_is_platform) return Use::door; // only doors are ever found
	if (type != _target_is_control_panel) return Use::nothing;
	switch (get_panel_class(get_side_data(index)->control_panel_type)) {
		case _panel_is_pattern_buffer: return Use::save;
		case _panel_is_computer_terminal: return Use::terminal;
		case _panel_is_oxygen_refuel:
		case _panel_is_shield_refuel:
		case _panel_is_double_shield_refuel:
		case _panel_is_triple_shield_refuel: return Use::recharge;
		default: return Use::switch_;
	}
}

// Follows a shot straight from the player's eye until it hits something.
// Walls, windows, allies and scenery in between all count.
bool enemy_in_sights() {
	player_data *player = local_player;
	const short type = a1host_projectile_in_hand(local_player_index);
	if (type == NONE || player->camera_polygon_index == NONE) return false;
	const projectile_definition *shot = get_projectile_definition(type);
	const int range = shot->maximum_range == NONE ? kFarthestShot * WORLD_ONE :
		std::min<int>(shot->maximum_range, kFarthestShot * WORLD_ONE);

	world_point3d at = player->camera_location;
	short polygon = player->camera_polygon_index;
	for (int gone = 0; gone < range;) { // in short steps: coordinates are 16 bits
		const int step = std::min<int>(range - gone, WORLD_ONE);
		world_point3d next = at;
		translate_point3d(&next, step, player->facing, player->elevation);
		short next_polygon, hit;
		const uint16 flags = translate_projectile(type, &at, polygon, &next, &next_polygon,
			player->monster_index, &hit, nullptr, true, NONE);
		gone += step;
		if (flags & _projectile_hit_monster) {
			if (!a1host_is_hostile(player->monster_index, get_object_data(hit)->permutation)) return false;
			// Not so close that the blast would reach the player too.
			return shot->area_of_effect == 0 ||
				distance3d(&player->camera_location, &next) > shot->area_of_effect + WORLD_ONE;
		}
		if ((flags & _projectile_hit) || next_polygon == NONE) return false;
		at = next;
		polygon = next_polygon;
	}
	return false;
}
} // namespace

namespace a1host {
Use use_target() { return g_use; }
bool map_open() { return g_map_open; }
void set_auto_fire(bool on) { g_auto_fire = on; }

void update_hints(bool playing) {
	g_use = playing ? find_use() : Use::nothing;
	g_map_open = playing && PLAYER_HAS_MAP_OPEN(local_player);
}
} // namespace a1host

uint32_t a1host_auto_fire(uint32_t flags) {
	if (g_auto_fire && !PLAYER_IS_DEAD(local_player) && !PLAYER_HAS_MAP_OPEN(local_player) &&
			!player_in_terminal_mode(local_player_index) && enemy_in_sights())
		flags |= _left_trigger_state;
	return flags;
}
