// Sizes the player can choose for what is drawn over the game's view.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once

namespace a1host {
// --- called by the host, in percent ---
void set_hud_size(int percent);
void set_terminal_text(int percent);

// --- called by the engine ---
int hud_size(); // the HUD script asks for this as Screen.host_hud_scale
void update_view(); // each time round the main loop
// While this exists, terminals are written in the scenario's own size. Their
// borders have no room for more.
class OwnTextSize {
	bool changed;
public:
	OwnTextSize();
	~OwnTextSize();
};
} // namespace a1host
