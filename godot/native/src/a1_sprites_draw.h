// Draws the smoother sprites; part of scottish_textures.cpp.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include "a1_hd_draw.h"
#include "a1_sprites.h"

namespace a1hd {

template <bool glows>
inline void blend_pixel(pixel32 *to, pixel32 p, uint32 light, pixel32 opaque) {
	const uint32 solid = p >> 27;
	if (!solid) return;
	if (glows) light += (256 - light) * (p >> 24 & 7) / 14; // as the engine lights its glowing colors
	const pixel32 color = shade_one<false>(p, light, opaque);
	if (solid == 31) {
		*to = color;
		return;
	}
	const uint32 much = solid * 8 + (solid >> 2), rest = 256 - much;
	const pixel32 even = ((color & 0xff00ff) * much + (*to & 0xff00ff) * rest) >> 8 & 0xff00ff;
	const pixel32 odd = ((color & 0xff00) * much + (*to & 0xff00) * rest) >> 8 & 0xff00;
	*to = even | odd | opaque;
}

template <bool glows>
void sprite_columns(const a1host::HdSprite::Size &from, const rectangle_definition &r, uint32 light, bitmap_definition *screen, pixel32 opaque) {
	const int64_t wide = r.x1 - r.x0, high = r.y1 - r.y0;
	const int64_t step = (static_cast<int64_t>(from.height) << 16) / high;
	if (step <= 0) return;
	struct { const pixel32 *read; int64_t at; int y0, y1; } c[4];
	const int pitch = screen->bytes_per_row;
	for (int x = r.clip_left; x < r.clip_right; x += 4) { // side by side, as the screen is stored
		const int count = std::min(4, r.clip_right - x);
		int top = r.clip_bottom, bottom = r.clip_top;
		for (int k = 0; k < count; ++k) {
			int column = static_cast<int>((2 * (x + k - r.x0) + 1) * from.width / (2 * wide));
			if (r.flip_horizontal) column = from.width - 1 - column;
			const auto &part = from.columns[std::clamp(column, 0, from.width - 1)];
			// The first line whose middle is at or past a row of the picture.
			const auto line = [&](int row) { return static_cast<int>(r.y0 + ((static_cast<int64_t>(row) << 16) - step / 2 + step - 1) / step); };
			c[k].y0 = std::max<int>(line(part.first), r.clip_top);
			c[k].y1 = std::min<int>(line(part.last), r.clip_bottom);
			c[k].read = from.pixels.data() + part.start - part.first;
			c[k].at = step / 2 + (std::min(c[k].y0, c[k].y1) - r.y0) * step;
			if (c[k].y0 >= c[k].y1) {
				c[k].y1 = c[k].y0;
				continue;
			}
			top = std::min(top, c[k].y0);
			bottom = std::max(bottom, c[k].y1);
		}
		if (top >= bottom) continue;
		byte *line = reinterpret_cast<byte *>(screen->row_addresses[top]) + x * sizeof(pixel32);
		for (int y = top; y < bottom; ++y, line += pitch)
			for (int k = 0; k < count; ++k)
				if (y >= c[k].y0 && y < c[k].y1) {
					blend_pixel<glows>(reinterpret_cast<pixel32 *>(line) + k, c[k].read[c[k].at >> 16], light, opaque);
					c[k].at += step;
				}
	}
}

// The rectangle must be clipped to the screen already.
inline void draw_sprite(const a1host::HdSprite &sprite, const rectangle_definition &r, uint32 light, bitmap_definition *screen, pixel32 opaque) {
	const int wide = r.x1 - r.x0, high = r.y1 - r.y0;
	int size = 0;
	while (size < a1host::HdSprite::kSizes - 1 &&
			std::max(sprite.sizes[size].width * 2 / wide, sprite.sizes[size].height * 2 / high) >= 3) ++size;
	if (sprite.glows) sprite_columns<true>(sprite.sizes[size], r, light, screen, opaque);
	else sprite_columns<false>(sprite.sizes[size], r, light, screen, opaque);
}
} // namespace a1hd
