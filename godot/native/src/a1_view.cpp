// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
#include "map.h"
#include "player.h"
#include "interface.h"
#include "computer_interface.h"
#include "screen_drawing.h"
#include "FontHandler.h"
#include "lua_hud_script.h"
#include "a1_view.h"

#include <algorithm>
#include <atomic>

extern FontSpecifier &get_interface_font(short index);

namespace a1host {
namespace {
std::atomic<int> g_hud_size{ 100 };
std::atomic<int> g_terminal_text{ 100 };

// For the engine thread only.
int hud_now = 100;
int font_base = 0; // the scenario's own size
int font_now = 0;

FontSpecifier &terminal_font() { return get_interface_font(_computer_interface_font); }

void resize_font(int size) {
	terminal_font().Size = size;
	terminal_font().Update();
}
} // namespace

OwnTextSize::OwnTextSize() : changed(font_base && terminal_font().Size == font_now && font_now != font_base) {
	if (changed) resize_font(font_base);
}

OwnTextSize::~OwnTextSize() {
	if (changed) resize_font(font_now);
}

void set_hud_size(int percent) { g_hud_size = std::clamp(percent, 50, 130); }
void set_terminal_text(int percent) { g_terminal_text = std::clamp(percent, 100, 150); }
int hud_size() { return g_hud_size; }

void update_view() {
	if (get_game_state() != _game_in_progress || !local_player) return;
	if (hud_now != g_hud_size) {
		hud_now = g_hud_size;
		L_Call_HUDResize();
	}
	if (player_in_terminal_mode(local_player_index)) return; // its pages are already laid out
	if (terminal_font().Size != font_now) font_base = terminal_font().Size; // not ours, so freshly loaded
	const int wanted = (font_base * g_terminal_text + 50) / 100;
	if (terminal_font().Size != wanted) resize_font(wanted);
	font_now = wanted;
}
} // namespace a1host
