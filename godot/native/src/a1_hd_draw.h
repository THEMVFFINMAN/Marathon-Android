// Drawing loops for high resolution textures; part of scottish_textures.cpp.
// Each line picks the size of the texture closest to its size on screen, which
// keeps distant walls from shimmering and the texture reads close together.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include "a1_hd.h"
#include <cstring>

namespace a1hd {

struct Column {
	const pixel32 *read;
	uint32 y, dy;
	uint32 light; // 0 to 256
	int shift;
};

// The smaller size to use when neighbouring pixels are this far apart in the
// full size one, in 256ths of a texel.
inline int pick_size(uint32 step, int sizes) {
	int size = 0;
	while (step > 384 && size < sizes - 1) step >>= 1, ++size;
	return size;
}

// The light that the engine expressed as one of its 256 shading tables.
inline uint32 light_of(const void *table, const void *tables) {
	const auto level = (static_cast<const byte *>(table) - static_cast<const byte *>(tables)) /
		(MAXIMUM_SHADING_TABLE_INDEXES * sizeof(pixel32));
	return static_cast<uint32>(level + (level >> 7));
}

template <bool glows>
inline pixel32 shade_one(pixel32 p, uint32 light, pixel32 opaque) {
	if (glows) light += (256 - light) * (p >> 24) >> 9; // as the engine lights its glowing colors
	return ((((p & 0xff00ff) * light) >> 8) & 0xff00ff) | ((((p & 0xff00) * light) >> 8) & 0xff00) | opaque;
}

// Four pixels at once, with the compiler's own vectors: SSE on a PC, NEON on a
// phone. Products stay below 65536, so 16 bits are enough.
typedef uint32 Four __attribute__((vector_size(16)));
typedef uint16_t Eight __attribute__((vector_size(16)));

template <bool glows>
inline Four shade(Four p, Four light, Four opaque) {
	const Four low = Four{} + 0x00ff00ff;
	if (glows) light += (Four)((Eight)((Four{} + 256) - light) * (Eight)(p >> 24)) >> 9;
	const Eight times = (Eight)(light | light << 16);
	const Four even = (Four)((Eight)(p & low) * times) >> 8 & low;
	const Four odd = (Four)((Eight)(p >> 8 & low) * times) & 0x0000ff00;
	return even | odd | opaque;
}

inline void store(pixel32 *to, Four four) { std::memcpy(to, &four, sizeof(four)); }

template <bool glows>
void vertical_lines(const a1host::HdTexture &texture, const void *tables, bitmap_definition *screen,
		const _vertical_polygon_data *data, const short *y0_table, const short *y1_table, pixel32 opaque) {
	const auto *lines = reinterpret_cast<const _vertical_polygon_line_data *>(data + 1);
	const int count = data->width, bits = texture.bits, pitch = screen->bytes_per_row;
	const int whole = 1 << bits;

	const auto setup = [&](int i) {
		const _vertical_polygon_line_data &line = lines[i];
		const int x = texture.column_of(line.texture);
		const int other = count > 1 ? texture.column_of(lines[i ? i - 1 : 1].texture) : x;
		const int across = std::abs(((x - other + whole / 2) & (whole - 1)) - whole / 2);
		const uint32 down = static_cast<uint32>(line.texture_dy) >> (24 - bits);
		const int size = pick_size(std::max<uint32>(down, across * 128), static_cast<int>(texture.sizes.size()));
		return Column{ texture.sizes[size] + (static_cast<size_t>(x >> size) << (bits - size)),
			static_cast<uint32>(line.texture_y), static_cast<uint32>(line.texture_dy),
			light_of(line.shading_table, tables), 32 - bits + size };
	};
	const auto draw = [&](Column &c, int x, int from, int to) {
		if (to <= from) return;
		byte *write = reinterpret_cast<byte *>(screen->row_addresses[from]) + x * sizeof(pixel32);
		for (int y = from; y < to; ++y, write += pitch, c.y += c.dy)
			*reinterpret_cast<pixel32 *>(write) = shade_one<glows>(c.read[c.y >> c.shift], c.light, opaque);
	};

	int i = 0;
	for (; i + 4 <= count; i += 4) { // side by side, as the screen is stored
		Column c[4] = { setup(i), setup(i + 1), setup(i + 2), setup(i + 3) };
		const short *y0 = y0_table + i, *y1 = y1_table + i;
		const int x = data->x0 + i;
		const int top = std::max(std::max(y0[0], y0[1]), std::max(y0[2], y0[3]));
		const int bottom = std::min(std::min(y1[0], y1[1]), std::min(y1[2], y1[3]));
		if (top >= bottom) {
			for (int k = 0; k < 4; ++k) draw(c[k], x + k, y0[k], y1[k]);
			continue;
		}
		for (int k = 0; k < 4; ++k) draw(c[k], x + k, y0[k], top);
		byte *write = reinterpret_cast<byte *>(screen->row_addresses[top]) + x * sizeof(pixel32);
		// In locals, as the compiler must assume that c could be on the screen.
		const pixel32 *const r0 = c[0].read, *const r1 = c[1].read, *const r2 = c[2].read, *const r3 = c[3].read;
		uint32 v0 = c[0].y, v1 = c[1].y, v2 = c[2].y, v3 = c[3].y;
		const uint32 d0 = c[0].dy, d1 = c[1].dy, d2 = c[2].dy, d3 = c[3].dy;
		const int s0 = c[0].shift, s1 = c[1].shift, s2 = c[2].shift, s3 = c[3].shift;
		const Four light{ c[0].light, c[1].light, c[2].light, c[3].light }, solid = Four{} + opaque;
		for (int y = top; y < bottom; ++y, write += pitch) {
			const Four four{ r0[v0 >> s0], r1[v1 >> s1], r2[v2 >> s2], r3[v3 >> s3] };
			store(reinterpret_cast<pixel32 *>(write), shade<glows>(four, light, solid));
			v0 += d0, v1 += d1, v2 += d2, v3 += d3;
		}
		c[0].y = v0, c[1].y = v1, c[2].y = v2, c[3].y = v3;
		for (int k = 0; k < 4; ++k) draw(c[k], x + k, bottom, y1[k]);
	}
	for (; i < count; ++i) {
		Column c = setup(i);
		draw(c, data->x0 + i, y0_table[i], y1_table[i]);
	}
}

template <bool glows>
void horizontal_lines(const a1host::HdTexture &texture, const void *tables, bitmap_definition *screen, view_data *view,
		const _horizontal_polygon_line_data *data, int y, const short *x0_table, const short *x1_table, int count, pixel32 opaque) {
	const int bits = texture.bits;
	for (int i = 0; i < count; ++i, ++y, ++data) {
		int left = x1_table[i] - x0_table[i];
		if (left <= 0) continue;
		uint32 sx = data->source_x, sy = data->source_y;
		const uint32 dx = data->source_dx, dy = data->source_dy;
		const uint32 along = std::max(std::abs(static_cast<int32>(dx)), std::abs(static_cast<int32>(dy))) >> (24 - bits);
		// Floors are squashed towards the horizon, so the next line is further off.
		const int from_horizon = std::max(1, std::abs(view->half_screen_height - y + view->dtanpitch));
		const uint32 away = static_cast<uint32>(int64_t(along) * view->world_to_screen_y / from_horizon / 2);
		const int size = pick_size(std::max(along, away), static_cast<int>(texture.sizes.size()));
		const int width = bits - size, shift = 32 - width;
		const pixel32 *read = texture.sizes[size];
		const uint32 light = light_of(data->shading_table, tables);
		pixel32 *write = reinterpret_cast<pixel32 *>(screen->row_addresses[y]) + x0_table[i];
		const auto next = [&] {
			const pixel32 p = read[((sy >> shift) << width) | (sx >> shift)];
			sx += dx, sy += dy;
			return p;
		};
		const Four lights = Four{} + light, solid = Four{} + opaque;
		for (; left >= 4; left -= 4, write += 4) {
			const pixel32 a = next(), b = next(), c = next(), d = next();
			store(write, shade<glows>(Four{ a, b, c, d }, lights, solid));
		}
		for (; left > 0; --left, sx += dx, sy += dy)
			*write++ = shade_one<glows>(read[((sy >> shift) << width) | (sx >> shift)], light, opaque);
	}
}

inline void sky_lines(const a1host::HdTexture &texture, const void *tables, bitmap_definition *screen,
		const _horizontal_polygon_line_data *data, int y, const short *x0_table, const short *x1_table, int count, pixel32 opaque) {
	const int shift = 32 - texture.bits;
	for (int i = 0; i < count; ++i, ++y, ++data) {
		const pixel32 *read = texture.sizes[0] + (static_cast<size_t>(data->source_y) << texture.bits);
		const uint32 light = light_of(data->shading_table, tables), dx = data->source_dx;
		uint32 sx = data->source_x;
		pixel32 *write = reinterpret_cast<pixel32 *>(screen->row_addresses[y]) + x0_table[i];
		for (int left = x1_table[i] - x0_table[i]; left > 0; --left, sx += dx)
			*write++ = shade_one<false>(read[sx >> shift], light, opaque);
	}
}

// The texture to draw instead of the polygon's own, or null.
inline const a1host::HdTexture *stand_in(const polygon_definition *polygon, const view_data *view) {
	if (!a1host::hd_enabled() || bit_depth != 32 || view->shading_mode != _shading_normal) return nullptr;
	const bool sky = polygon->transfer_mode == _big_landscaped_transfer;
	if (!sky && (polygon->transfer_mode != _textured_transfer || (polygon->flags & _SHADELESS_BIT))) return nullptr;
	if (graphics_preferences->software_alpha_blending && !polygon->VoidPresent && !sky) {
		SW_Texture *see_through = SW_Texture_Extras::instance()->GetTexture(polygon->ShapeDesc);
		if (see_through && see_through->opac_type()) return nullptr;
	}
	const a1host::HdTexture *hd = a1host::hd_texture(polygon->ShapeDesc);
	return hd && (hd->sizes.size() == 1) == sky ? hd : nullptr; // a sky used as a wall, or the reverse
}
} // namespace a1hd
