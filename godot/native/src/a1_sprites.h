// High resolution monsters, items, scenery and weapons for the software
// renderer, four times the size of the game's own. They are read from
// "HD Sprites.pack" in the game data (see tools/pack_data.py). Pictures that it
// lacks, or all of them without it, are made from the game's own (a1_smooth.h).
// That happens on threads of its own; until a picture is ready the game's own
// is drawn.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <cstdint>
#include <vector>

struct bitmap_definition;

namespace a1host {

// Stored by column, each without its empty ends. Pixels are in the screen's
// format; the byte the screen does not use holds how solid the pixel is (0 to
// 31) and, in the lowest three bits, how much it glows.
struct HdSprite {
	struct Column { uint32_t start; uint16_t first, last; };
	struct Size {
		int width = 0, height = 0;
		std::vector<Column> columns;
		std::vector<uint32_t> pixels;
	};
	static const int kSizes = 4; // four times the original, twice, the same, half
	Size sizes[kSizes];
	bool glows = false;
	size_t bytes = 0;
};

bool hd_sprites_enabled();
void set_hd_sprites_enabled(bool on); // the engine thread must load afterwards

// --- engine thread only ---
void hd_sprites_load(); // forgets everything; the collections have changed
// Null while it is not ready. Only the collection of the shape counts.
const HdSprite *hd_sprite(const bitmap_definition *own, const void *shading_tables, uint16_t shape);
} // namespace a1host
