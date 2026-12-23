// Finds what the action key would work on, without touching it.
// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
#include "map.h"
#include "player.h"
#include "a1_hints.h"

#include <atomic>

extern short get_panel_class(short panel_type);

namespace {
std::atomic<a1host::Use> g_use{ a1host::Use::nothing };
std::atomic<bool> g_map_open{ false };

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
} // namespace

namespace a1host {
Use use_target() { return g_use; }
bool map_open() { return g_map_open; }

void update_hints(bool playing) {
	g_use = playing ? find_use() : Use::nothing;
	g_map_open = playing && PLAYER_HAS_MAP_OPEN(local_player);
}
} // namespace a1host
