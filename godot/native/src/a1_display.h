// What the host and the engine tell each other about the display.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once

namespace a1host {
void set_display_size(int w, int h); // call before starting the engine
bool display_size(int &w, int &h);   // false when the host has not set one

// True while a chapter picture fills the screen, waiting for a tap. The engine
// does not run its main loop then, so this also reports the menu state.
void set_showing_picture(bool showing);
bool showing_picture();
} // namespace a1host
