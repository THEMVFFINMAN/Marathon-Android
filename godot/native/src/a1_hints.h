// What the player could do right now, so the host can show fitting buttons.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once

namespace a1host {
enum class Use { nothing, door, switch_, save, terminal, recharge, restart };

// --- called by the host ---
Use use_target(); // what the action key would work on
bool map_open();

// --- called by the engine, once each time round the main loop ---
void update_hints(bool playing);
} // namespace a1host
