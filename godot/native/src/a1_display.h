// The size of the host's display, which stands in for the desktop's.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once

namespace a1host {
void set_display_size(int w, int h); // call before starting the engine
bool display_size(int &w, int &h);   // false when the host has not set one
} // namespace a1host
