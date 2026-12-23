// What the player could do right now, so the host can show fitting buttons.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <cstdint>
#include <vector>

namespace a1host {
enum class Use { nothing, door, switch_, save, terminal, recharge, restart };

// --- called by the host ---
Use use_target(); // what the action key would work on
bool map_open();
void set_auto_fire(bool on); // shoot by itself while an enemy is in the sights

struct Weapon {
	int place; // in the order they are cycled through
	int type;  // Marathon's own number for it
	int rounds; // for its first trigger, with what is carried; -1 if it needs none
	bool chosen;
};
std::vector<Weapon> weapons(); // those the player could take up now
void choose_weapon(int place);

// What the player should feel, added up since the last call.
struct Feel { int shots, hurt; };
Feel take_feel();

// --- called by the engine ---
void update_hints(bool playing); // once each time round the main loop
int take_weapon_choice(); // a place, or -1
} // namespace a1host

// Adds the first trigger to a tick's action flags when auto-fire wants it.
uint32_t a1host_auto_fire(uint32_t action_flags);
