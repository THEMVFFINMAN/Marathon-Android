// High resolution walls, floors and skies for the software renderer. They are
// read from "HD Textures/<collection>/<bitmap>.dds" in the game data, where
// present, and stand in for the game's own 128 pixel ones.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <cstdint>
#include <memory>
#include <vector>

struct bitmap_definition;

namespace a1host {

// Pixels are in the screen's format. The byte the screen does not use says how
// much a pixel glows: 255 for the lights the game keeps lit in the dark.
struct HdTexture {
	int bits = 0;  // the longer side is 1 << bits pixels
	bool glows = false;
	std::vector<uint32_t> pixels;           // every size, one after the other
	std::vector<const uint32_t *> sizes;    // full size first, then each half the last
	std::vector<uint8_t> header;            // holds bitmap()
	bitmap_definition *bitmap() const;      // what the engine's own texture code needs
	int column_of(const uint8_t *row) const; // which of the bitmap's rows this is
};

bool hd_available();
bool hd_enabled();
void set_hd_enabled(bool on); // the engine thread must load or unload afterwards

// --- engine thread only ---
void hd_load(); // for every loaded collection
void hd_unload();
const HdTexture *hd_texture(uint16_t shape); // null: draw the game's own
} // namespace a1host
