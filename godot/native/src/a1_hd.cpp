// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
#include "FileHandler.h"
#include "interface.h"
#include "render.h"
#include "collection_definition.h"
#include "scottish_textures.h"
#include "shape_descriptors.h"
#include "textures.h"
#include "a1_hd.h"

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <thread>

extern collection_definition *get_collection_definition(short);
extern SDL_PixelFormat pixel_format_32;

namespace a1host {
namespace {
std::atomic<bool> g_enabled{ false };
std::vector<std::unique_ptr<HdTexture>> g_textures[MAXIMUM_COLLECTIONS]; // by bitmap

const int kSmallest = 3; // 8 pixels
const int kDdsHeader = 128;

struct Picture {
	int width = 0, height = 0;
	std::vector<uint32_t> pixels; // 0xRRGGBB, by column if square, by row if not
};

uint32_t le(const uint8_t *p, int bytes) {
	uint32_t v = 0;
	for (int i = 0; i < bytes; ++i) v |= uint32_t(p[i]) << (8 * i);
	return v;
}

// The largest picture in a DXT1 file, which is the only kind the pack has.
bool read_dds(FileSpecifier &file, Picture &out) {
	OpenedFile opened;
	int32 length = 0;
	if (!file.Open(opened) || !opened.GetLength(length) || length < kDdsHeader) return false;
	std::vector<uint8_t> data(length);
	if (!opened.Read(length, data.data())) return false;
	if (std::memcmp(data.data(), "DDS ", 4) || std::memcmp(&data[84], "DXT1", 4)) return false;
	const uint32_t height = le(&data[12], 4), width = le(&data[16], 4);
	if (width < 8 || height < 8 || width > 2048 || height > 2048) return false;
	const bool turned = width == height;
	const uint32_t across = (width + 3) / 4, down = (height + 3) / 4;
	if (data.size() < kDdsHeader + size_t(across) * down * 8) return false;
	out.width = width;
	out.height = height;
	out.pixels.assign(size_t(width) * height, 0);
	const uint8_t *block = &data[kDdsHeader];
	for (uint32_t by = 0; by < down; ++by)
		for (uint32_t bx = 0; bx < across; ++bx, block += 8) {
			const uint32_t a = le(block, 2), b = le(block + 2, 2), picks = le(block + 4, 4);
			int colors[4][3] = {};
			for (int i = 0; i < 2; ++i) {
				const uint32_t c = i ? b : a;
				colors[i][0] = (c >> 11) * 255 / 31;
				colors[i][1] = ((c >> 5) & 63) * 255 / 63;
				colors[i][2] = (c & 31) * 255 / 31;
			}
			for (int k = 0; k < 3; ++k) {
				colors[2][k] = a > b ? (2 * colors[0][k] + colors[1][k]) / 3 : (colors[0][k] + colors[1][k]) / 2;
				colors[3][k] = a > b ? (colors[0][k] + 2 * colors[1][k]) / 3 : 0;
			}
			for (uint32_t i = 0; i < 16; ++i) {
				const uint32_t x = bx * 4 + i % 4, y = by * 4 + i / 4;
				if (x >= width || y >= height) continue;
				const int *c = colors[(picks >> (2 * i)) & 3];
				out.pixels[turned ? size_t(x) * height + y : size_t(y) * width + x] = c[0] << 16 | c[1] << 8 | c[2];
			}
		}
	return true;
}

int bits_for(int size) {
	int bits = 0;
	while ((1 << bits) < size) ++bits;
	return (1 << bits) == size ? bits : 0;
}

// The average of four pixels, each byte on its own.
uint32_t blend(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
	const uint32_t low = 0x00ff00ff, round = 0x00020002;
	const uint32_t even = ((a & low) + (b & low) + (c & low) + (d & low) + round) >> 2;
	const uint32_t odd = ((a >> 8 & low) + (b >> 8 & low) + (c >> 8 & low) + (d >> 8 & low) + round) >> 2;
	return (even & low) | (odd & low) << 8;
}

// Which pixels of the game's own texture stay lit in the dark: those whose
// color is not black even at the darkest shade.
std::vector<uint8_t> find_glow(const bitmap_definition *own, const uint32_t *darkest, int size) {
	std::vector<uint8_t> glow;
	if (own->width != size || own->height != size || own->bytes_per_row != size) return glow;
	bool any = false;
	glow.resize(size * size);
	for (int r = 0; r < size; ++r)
		for (int c = 0; c < size; ++c) {
			const uint32_t color = darkest[own->row_addresses[r][c]] & ~pixel_format_32.Amask;
			glow[r * size + c] = color ? 255 : 0;
			any |= color != 0;
		}
	if (!any) glow.clear();
	return glow;
}

uint32_t sample_glow(const std::vector<uint8_t> &glow, int size, int r, int c, int times) {
	// Between the four nearest, wrapping round as the texture does.
	const int y = 2 * r + 1 - times + 2 * size * times, x = 2 * c + 1 - times + 2 * size * times;
	const int unit = 2 * times, fy = y % unit, fx = x % unit;
	const int r0 = y / unit % size, c0 = x / unit % size, r1 = (r0 + 1) % size, c1 = (c0 + 1) % size;
	const int top = glow[r0 * size + c0] * (unit - fx) + glow[r0 * size + c1] * fx;
	const int low = glow[r1 * size + c0] * (unit - fx) + glow[r1 * size + c1] * fx;
	return (top * (unit - fy) + low * fy) / (unit * unit);
}

int brightness(uint32_t r, uint32_t g, uint32_t b) { return (r * 77 + g * 151 + b * 28) >> 8; }

// How much to brighten a picture, in 256ths. Many are darker than what they
// replace, too dark to play by on a phone.
int find_gain(const Picture &picture, const bitmap_definition *own, const uint32_t *brightest) {
	const SDL_PixelFormat &format = pixel_format_32;
	uint64_t before = 0, after = 0;
	for (int r = 0; r < own->width; ++r) // see build() about rows
		for (int c = 0; c < own->height; ++c) {
			const uint32_t color = brightest[own->row_addresses[r][c]];
			before += brightness(color >> format.Rshift & 255, color >> format.Gshift & 255, color >> format.Bshift & 255);
		}
	for (uint32_t color : picture.pixels) after += brightness(color >> 16, color >> 8 & 255, color & 255);
	before /= std::max(1, own->width * own->height);
	after /= std::max<size_t>(1, picture.pixels.size());
	return static_cast<int>(std::clamp<uint64_t>(before * 256 / std::max<uint64_t>(after, 1), 256, 512));
}

std::unique_ptr<HdTexture> build(const Picture &picture, const bitmap_definition *own, const uint32_t *darkest) {
	const SDL_PixelFormat &format = pixel_format_32;
	const bool sky = picture.width != picture.height;
	auto made = std::make_unique<HdTexture>();
	// The game stores walls by column and skies by row. Both are "rows" of the
	// bitmap here: a wall's are as long as the picture is high.
	const int rows = sky ? picture.height : picture.width;
	const int columns = sky ? picture.width : picture.height;
	made->bits = bits_for(columns);
	if (!made->bits || made->bits > 10 || (!sky && (rows != columns || made->bits < 8))) return nullptr;

	std::vector<uint8_t> glow;
	if (!sky) glow = find_glow(own, darkest, own->width);
	made->glows = !glow.empty();
	const int gain = sky ? 256 : find_gain(picture, own, darkest + MAXIMUM_SHADING_TABLE_INDEXES * (number_of_shading_tables - 1));
	const auto lift = [gain](uint32_t channel) { return std::min<uint32_t>((channel & 255) * gain >> 8, 255); };
	const int times = sky ? 1 : columns / own->width;

	size_t total = size_t(rows) * columns;
	if (!sky)
		for (int bits = made->bits - 1; bits >= kSmallest; --bits) total += size_t(1) << (2 * bits);
	made->pixels.resize(total);
	uint32_t *at = made->pixels.data();
	made->sizes.push_back(at);
	for (int r = 0; r < rows; ++r)
		for (int c = 0; c < columns; ++c) {
			const uint32_t color = picture.pixels[size_t(r) * columns + c];
			uint32_t pixel = lift(color >> 16) << format.Rshift | lift(color >> 8) << format.Gshift | lift(color) << format.Bshift;
			if (made->glows) pixel |= sample_glow(glow, own->width, r, c, times) << 24;
			at[size_t(r) * columns + c] = pixel;
		}
	if (!sky)
		for (int bits = made->bits - 1; bits >= kSmallest; --bits) {
			const uint32_t *from = at;
			const int size = 1 << bits;
			at += size_t(4) << (2 * bits);
			for (int r = 0; r < size; ++r)
				for (int c = 0; c < size; ++c) {
					const uint32_t *four = from + (size_t(r) * 4 * size) + 2 * c;
					at[r * size + c] = blend(four[0], four[1], four[2 * size], four[2 * size + 1]);
				}
			made->sizes.push_back(at);
		}

	made->header.resize(sizeof(bitmap_definition) + rows * sizeof(pixel8 *));
	bitmap_definition *bitmap = made->bitmap();
	bitmap->width = rows;
	bitmap->height = columns;
	bitmap->bytes_per_row = columns * sizeof(uint32_t);
	bitmap->flags = own->flags;
	bitmap->bit_depth = 32;
	for (int r = 0; r < rows; ++r)
		bitmap->row_addresses[r] = reinterpret_cast<pixel8 *>(made->pixels.data() + size_t(r) * columns);
	return made;
}
} // namespace

bitmap_definition *HdTexture::bitmap() const {
	return reinterpret_cast<bitmap_definition *>(const_cast<uint8_t *>(header.data()));
}

int HdTexture::column_of(const uint8_t *row) const {
	return static_cast<int>((reinterpret_cast<const uint32_t *>(row) - pixels.data()) >> bits);
}

bool hd_available() {
	static const bool found = [] {
		FileSpecifier file;
		return file.SetNameWithPath("HD Textures/17/00.dds");
	}();
	return found;
}

bool hd_enabled() { return g_enabled; }
void set_hd_enabled(bool on) { g_enabled = on; }

void hd_unload() {
	for (auto &collection : g_textures) collection.clear();
}

void hd_load() {
	const SDL_PixelFormat &format = pixel_format_32;
	if (!g_enabled || bit_depth != 32 || !hd_available() ||
			((format.Rmask | format.Gmask | format.Bmask) & 0xff000000)) { // no room for the glow
		hd_unload();
		return;
	}
	struct Job {
		FileSpecifier file;
		const bitmap_definition *own;
		const uint32_t *shades;
		std::unique_ptr<HdTexture> *made;
	};
	std::vector<Job> jobs;
	for (short index = 0; index < MAXIMUM_COLLECTIONS; ++index) {
		collection_definition *collection = get_collection_definition(index);
		auto &textures = g_textures[index];
		if (!collection || collection->type != _wall_collection) {
			textures.clear();
			continue;
		}
		if (!textures.empty()) continue; // the last level used them too
		textures.resize(collection->bitmap_count);
		std::vector<bool> tried(collection->bitmap_count);
		for (short shape = 0; shape < collection->low_level_shape_count; ++shape) {
			bitmap_definition *own = nullptr;
			void *shades = nullptr;
			extended_get_shape_bitmap_and_shading_table(BUILD_COLLECTION(index, 0), shape, &own, &shades, _shading_normal);
			const short number = get_low_level_shape_definition(index, shape)->bitmap_index;
			if (!own || !shades || tried[number]) continue;
			tried[number] = true;
			if (own->bytes_per_row == NONE || (own->flags & _TRANSPARENT_BIT)) continue; // has holes in it
			char name[48];
			std::snprintf(name, sizeof(name), "HD Textures/%02d/%02d.dds", index, number);
			FileSpecifier file;
			if (file.SetNameWithPath(name))
				jobs.push_back({ file, own, static_cast<const uint32_t *>(shades), &textures[number] });
		}
	}

	std::atomic<size_t> next{ 0 };
	const auto work = [&] {
		for (size_t i; (i = next++) < jobs.size();) {
			Picture picture;
			if (read_dds(jobs[i].file, picture))
				*jobs[i].made = build(picture, jobs[i].own, jobs[i].shades);
		}
	};
	std::vector<std::thread> helpers;
	const size_t wanted = std::min<size_t>({ jobs.size(), 4, std::max(1u, std::thread::hardware_concurrency()) });
	for (size_t i = 1; i < wanted; ++i) helpers.emplace_back(work);
	work();
	for (auto &helper : helpers) helper.join();
}

const HdTexture *hd_texture(uint16_t shape) {
	if (!g_enabled) return nullptr;
	const short code = GET_DESCRIPTOR_COLLECTION(shape);
	const auto &textures = g_textures[GET_COLLECTION(code)];
	if (textures.empty() || GET_COLLECTION_CLUT(code)) return nullptr; // recolored ones have no picture
	const auto *definition = get_low_level_shape_definition(GET_COLLECTION(code), GET_DESCRIPTOR_SHAPE(shape));
	if (!definition || definition->bitmap_index < 0 || size_t(definition->bitmap_index) >= textures.size()) return nullptr;
	return textures[definition->bitmap_index].get();
}
} // namespace a1host
