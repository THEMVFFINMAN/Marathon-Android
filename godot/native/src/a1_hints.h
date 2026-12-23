// What the player could do right now, so the host can show fitting buttons.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <cstdint>

namespace a1host {
enum class Use { nothing, door, switch_, save, terminal, recharge, restart };

// --- called by the host ---
Use use_target(); // what the action key would work on
bool map_open();
void set_auto_fire(bool on); // shoot by itself while an enemy is in the sights

// --- called by the engine, once each time round the main loop ---
void update_hints(bool playing);
} // namespace a1host

// Adds the first trigger to a tick's action flags when auto-fire wants it.
uint32_t a1host_auto_fire(uint32_t action_flags);
