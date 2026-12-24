// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
#include "FileHandler.h"
#include "interface.h"
#include "render.h"
#include "collection_definition.h"
#include "scottish_textures.h"
#include "shape_descriptors.h"
#include "textures.h"
#include "a1_host.h"
#include "a1_smooth.h"
#include "a1_sprites.h"

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <fstream>
#include <map>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

#include <zlib.h>

extern collection_definition *get_collection_definition(short);
extern SDL_PixelFormat pixel_format_32;

namespace a1host {
namespace {
using a1smooth::Image;
using a1smooth::Pixel;

const size_t kMostBytes = 128 << 20;
const size_t kBytesAhead = 96 << 20; // for pictures nobody has asked for yet
const int kColors = MAXIMUM_SHADING_TABLE_INDEXES;

using Key = std::pair<const bitmap_definition *, const void *>;

// Where a picture is in the pack, and its size.
struct Place { uint32_t start, length; int width, height; };

// Holds copies, as the engine can unload its pictures while this is worked on.
struct Job {
	Key key;
	int width, height;
	std::vector<uint8_t> pixels; // by column
	uint32_t brightest[kColors], darkest[kColors];
	Place place = {}; // no length: not in the pack
};

struct Entry {
	std::unique_ptr<HdSprite> sprite; // null until it is ready
	uint64_t used = 0;
	bool wanted = false; // asked for, not just made ahead
	size_t guess = 0;
};

std::atomic<bool> g_enabled{ false };

std::mutex g_mutex; // guards the next five
std::condition_variable g_changed;
std::deque<std::unique_ptr<Job>> g_jobs;
std::vector<std::pair<Key, std::unique_ptr<HdSprite>>> g_done;
bool g_stop = false;
std::atomic<bool> g_any_done{ false };

// For the engine thread only.
std::vector<std::thread> workers;
std::map<Key, Entry> entries;
std::map<const void *, bool> begun; // sets of shading tables whose collection is queued
size_t bytes = 0;
uint64_t uses = 0;

uint32_t channel(float v) { return static_cast<uint32_t>(std::clamp(v, 0.f, 255.f) + 0.5f); }

HdSprite::Size pack(const Image &image, const std::vector<float> &glow) {
	const SDL_PixelFormat &format = pixel_format_32;
	HdSprite::Size size;
	size.width = image.width;
	size.height = image.height;
	size.columns.resize(image.width);
	const auto solid = [&](int x, int y) { return static_cast<uint32_t>(image.near(x, y).a * 31 / 255 + 0.5f); };
	for (int x = 0; x < image.width; ++x) {
		int first = 0, last = image.height;
		while (first < last && !solid(x, first)) ++first;
		while (last > first && !solid(x, last - 1)) --last;
		size.columns[x] = { static_cast<uint32_t>(size.pixels.size()), static_cast<uint16_t>(first), static_cast<uint16_t>(last) };
		for (int y = first; y < last; ++y) {
			const Pixel &p = image.near(x, y);
			const uint32_t glows = glow.empty() ? 0 : static_cast<uint32_t>(glow[size_t(y) * image.width + x] * 7 + 0.5f);
			size.pixels.push_back(channel(p.r) << format.Rshift | channel(p.g) << format.Gshift |
				channel(p.b) << format.Bshift | solid(x, y) << 27 | glows << 24);
		}
	}
	size.pixels.shrink_to_fit();
	return size;
}

void halve(Image &image, std::vector<float> &glow) {
	Image half((image.width + 1) / 2, (image.height + 1) / 2);
	std::vector<float> dim(glow.empty() ? 0 : half.pixels.size());
	for (int y = 0; y < half.height; ++y)
		for (int x = 0; x < half.width; ++x) {
			Pixel sum{ 0, 0, 0, 0 };
			float light = 0;
			for (int i = 0; i < 4; ++i) {
				const int fx = std::min(2 * x + (i & 1), image.width - 1), fy = std::min(2 * y + (i >> 1), image.height - 1);
				const Pixel &p = image.near(fx, fy);
				sum.r += p.r * p.a, sum.g += p.g * p.a, sum.b += p.b * p.a, sum.a += p.a;
				if (!glow.empty()) light += glow[size_t(fy) * image.width + fx];
			}
			if (sum.a > 0) sum.r /= sum.a, sum.g /= sum.a, sum.b /= sum.a;
			sum.a /= 4;
			half.at(x, y) = sum;
			if (!glow.empty()) dim[size_t(y) * half.width + x] = light / 4;
		}
	image = std::move(half);
	glow = std::move(dim);
}

// The pack: "A1SP", how many pictures, for each its collection, color table,
// bitmap, width and height (16 bits each), start and length (32 bits each),
// then the pictures: DXT5 blocks compressed with zlib. All little endian.
// Set up by the engine thread while no worker runs.
std::string pack_path;
std::map<uint32_t, Place> pack_places;

uint32_t place_key(int collection, int clut, int bitmap) { return collection << 24 | clut << 16 | bitmap; }

uint32_t le(const uint8_t *p, int count) {
	uint32_t v = 0;
	for (int i = 0; i < count; ++i) v |= uint32_t(p[i]) << (8 * i);
	return v;
}

void open_pack() {
	if (!pack_path.empty()) return;
	FileSpecifier file;
	if (!file.SetNameWithPath("HD Sprites.pack")) return;
	std::ifstream in(file.GetPath(), std::ios::binary);
	uint8_t head[8];
	if (!in.read(reinterpret_cast<char *>(head), 8) || std::memcmp(head, "A1SP", 4)) return;
	const uint32_t count = le(head + 4, 4);
	if (count > 65536) return;
	std::vector<uint8_t> list(size_t(count) * 18);
	if (!in.read(reinterpret_cast<char *>(list.data()), list.size())) return;
	for (const uint8_t *p = list.data(); p < list.data() + list.size(); p += 18) {
		const Place place{ le(p + 10, 4), le(p + 14, 4), int(le(p + 6, 2)), int(le(p + 8, 2)) };
		if (place.width && place.height && place.width <= 2048 && place.height <= 2048 && place.length < 8 << 20)
			pack_places[place_key(le(p, 2), le(p + 2, 2), le(p + 4, 2))] = place;
	}
	pack_path = file.GetPath();
}

bool read_picture(const Place &place, Image &out) {
	const int across = (place.width + 3) / 4, down = (place.height + 3) / 4;
	std::vector<uint8_t> packed(place.length), data(size_t(across) * down * 16);
	std::ifstream in(pack_path, std::ios::binary);
	if (!in.seekg(place.start) || !in.read(reinterpret_cast<char *>(packed.data()), packed.size())) return false;
	uLongf length = data.size();
	if (uncompress(data.data(), &length, packed.data(), packed.size()) != Z_OK || length != data.size()) return false;
	out = Image(place.width, place.height);
	const uint8_t *block = data.data();
	for (int by = 0; by < down; ++by)
		for (int bx = 0; bx < across; ++bx, block += 16) {
			float alphas[8] = { float(block[0]), float(block[1]) };
			if (block[0] > block[1])
				for (int i = 1; i < 7; ++i) alphas[i + 1] = (alphas[0] * (7 - i) + alphas[1] * i) / 7;
			else {
				for (int i = 1; i < 5; ++i) alphas[i + 1] = (alphas[0] * (5 - i) + alphas[1] * i) / 5;
				alphas[6] = 0, alphas[7] = 255;
			}
			const uint64_t solid = le(block + 2, 4) | uint64_t(le(block + 6, 2)) << 32;
			Pixel colors[4];
			for (int i = 0; i < 2; ++i) {
				const uint32_t c = le(block + 8 + 2 * i, 2);
				colors[i] = { (c >> 11) * 255 / 31.f, (c >> 5 & 63) * 255 / 63.f, (c & 31) * 255 / 31.f, 0 };
			}
			for (int i = 1; i < 3; ++i) {
				const Pixel &a = colors[0], &b = colors[1];
				colors[i + 1] = { (a.r * (3 - i) + b.r * i) / 3, (a.g * (3 - i) + b.g * i) / 3, (a.b * (3 - i) + b.b * i) / 3, 0 };
			}
			const uint32_t picks = le(block + 12, 4);
			for (int i = 0; i < 16; ++i) {
				const int x = bx * 4 + i % 4, y = by * 4 + i / 4;
				if (x >= place.width || y >= place.height) continue;
				Pixel &pixel = out.at(x, y);
				pixel = colors[picks >> (2 * i) & 3];
				pixel.a = alphas[solid >> (3 * i) & 7];
			}
		}
	return true;
}

std::unique_ptr<HdSprite> make(const Job &job) {
	const SDL_PixelFormat &format = pixel_format_32;
	Image own(job.width, job.height);
	std::vector<uint8_t> lit(own.pixels.size());
	bool glows = false;
	for (int x = 0; x < job.width; ++x)
		for (int y = 0; y < job.height; ++y) {
			const int index = job.pixels[size_t(x) * job.height + y];
			const uint32_t color = job.brightest[index];
			own.at(x, y) = { float(color >> format.Rshift & 255), float(color >> format.Gshift & 255),
				float(color >> format.Bshift & 255), index ? 255.f : 0.f };
			// As for walls: colors that are not black at the darkest shade glow.
			if (index && (job.darkest[index] & ~format.Amask)) lit[size_t(y) * job.width + x] = 1, glows = true;
		}
	Image image;
	if (!job.place.length || !read_picture(job.place, image)) image = a1smooth::enlarge(own);
	std::vector<float> glow;
	if (glows) { // between the four nearest
		const float across = float(image.width) / job.width, down = float(image.height) / job.height;
		glow.resize(image.pixels.size());
		for (int y = 0; y < image.height; ++y)
			for (int x = 0; x < image.width; ++x) {
				const float u = std::max(0.f, (x + 0.5f) / across - 0.5f), v = std::max(0.f, (y + 0.5f) / down - 0.5f);
				const int x0 = std::min(int(u), job.width - 1), y0 = std::min(int(v), job.height - 1), x1 = std::min(x0 + 1, job.width - 1), y1 = std::min(y0 + 1, job.height - 1);
				const float fx = u - x0, fy = v - y0;
				const auto at = [&](int i, int j) { return float(lit[size_t(j) * job.width + i]); };
				glow[size_t(y) * image.width + x] = (at(x0, y0) * (1 - fx) + at(x1, y0) * fx) * (1 - fy) +
					(at(x0, y1) * (1 - fx) + at(x1, y1) * fx) * fy;
			}
	}
	auto made = std::make_unique<HdSprite>();
	made->glows = glows;
	for (int i = 0; i < HdSprite::kSizes; ++i) {
		if (i) halve(image, glow);
		made->sizes[i] = pack(image, glow);
		made->bytes += made->sizes[i].pixels.size() * 4 + made->sizes[i].columns.size() * sizeof(HdSprite::Column);
	}
	return made;
}

void work() {
	std::unique_lock<std::mutex> lock(g_mutex);
	for (;;) {
		g_changed.wait(lock, [] { return g_stop || !g_jobs.empty(); });
		if (g_stop) return;
		auto job = std::move(g_jobs.front());
		g_jobs.pop_front();
		lock.unlock();
		auto sprite = make(*job);
		lock.lock();
		g_done.emplace_back(job->key, std::move(sprite));
		g_any_done = true;
	}
}

void unload() {
	{
		std::lock_guard<std::mutex> lock(g_mutex);
		g_stop = true;
		g_jobs.clear();
	}
	g_changed.notify_all();
	for (auto &worker : workers) worker.join();
	workers.clear();
	g_stop = false;
	g_done.clear();
	g_any_done = false;
	entries.clear();
	begun.clear();
	bytes = 0;
}

void collect() {
	if (!g_any_done) return;
	std::vector<std::pair<Key, std::unique_ptr<HdSprite>>> done;
	{
		std::lock_guard<std::mutex> lock(g_mutex);
		done.swap(g_done);
		g_any_done = false;
	}
	for (auto &[key, sprite] : done) {
		Entry &entry = entries[key];
		bytes += sprite->bytes;
		bytes -= std::exchange(entry.guess, 0);
		entry.sprite = std::move(sprite);
	}
	while (bytes > kMostBytes) { // forget what has not been drawn for longest
		auto oldest = entries.end();
		for (auto it = entries.begin(); it != entries.end(); ++it)
			if (it->second.sprite && (oldest == entries.end() || it->second.used < oldest->second.used)) oldest = it;
		if (oldest == entries.end()) break;
		bytes -= oldest->second.sprite->bytes;
		entries.erase(oldest);
	}
}

// Goes by low level shape, of which the engine's descriptors only hold 256.
void request(const Key &key, bool wanted, short code, short shape) {
	const bitmap_definition *own = key.first;
	auto job = std::make_unique<Job>();
	job->key = key;
	job->width = own->width;
	job->height = own->height;
	job->pixels.resize(size_t(own->width) * own->height);
	for (int x = 0; x < own->width; ++x) {
		const uint8_t *read = own->row_addresses[x];
		const int first = std::clamp<int>(read[0] << 8 | read[1], 0, own->height);
		const int last = std::clamp<int>(read[2] << 8 | read[3], first, own->height);
		std::copy(read + 4, read + 4 + last - first, job->pixels.begin() + size_t(x) * own->height + first);
	}
	const auto *tables = static_cast<const uint32_t *>(key.second);
	std::copy(tables, tables + kColors, job->darkest);
	tables += kColors * (number_of_shading_tables - 1);
	std::copy(tables, tables + kColors, job->brightest);

	if (const auto *definition = shape == NONE ? nullptr : get_low_level_shape_definition(GET_COLLECTION(code), shape)) {
		const auto place = pack_places.find(place_key(GET_COLLECTION(code), GET_COLLECTION_CLUT(code), definition->bitmap_index));
		if (place != pack_places.end()) job->place = place->second;
	}

	Entry &entry = entries[key];
	entry.wanted = wanted;
	entry.used = ++uses;
	entry.guess = job->pixels.size() * a1smooth::kTimes * a1smooth::kTimes * 3; // about two thirds of it is empty
	bytes += entry.guess;
	{
		std::lock_guard<std::mutex> lock(g_mutex);
		if (wanted) g_jobs.push_front(std::move(job));
		else g_jobs.push_back(std::move(job));
	}
	g_changed.notify_one();
}

bool usable(const bitmap_definition *own) {
	return own && own->bytes_per_row == NONE && own->width > 0 && own->height > 0 && own->width <= 1024 && own->height <= 1024;
}

// The engine only says which collection a sprite is from.
short find_shape(const bitmap_definition *own, short code) {
	const collection_definition *collection = get_collection_definition(GET_COLLECTION(code));
	for (short i = 0; collection && i < collection->low_level_shape_count; ++i) {
		bitmap_definition *its = nullptr;
		void *tables = nullptr;
		extended_get_shape_bitmap_and_shading_table(code, i, &its, &tables, _shading_normal);
		if (its == own) return i;
	}
	return NONE;
}

// Once one picture of a monster is seen, the others will be soon.
void request_collection(short code, const void *tables) {
	if (!begun.emplace(tables, true).second) return;
	collection_definition *collection = get_collection_definition(GET_COLLECTION(code));
	if (!collection) return;
	for (short i = 0; i < collection->low_level_shape_count && bytes < kBytesAhead; ++i) {
		bitmap_definition *own = nullptr;
		void *its_tables = nullptr;
		extended_get_shape_bitmap_and_shading_table(code, i, &own, &its_tables, _shading_normal);
		if (its_tables == tables && usable(own) && !entries.count({ own, tables })) request({ own, tables }, false, code, i);
	}
}
} // namespace

bool hd_sprites_enabled() { return g_enabled; }
void set_hd_sprites_enabled(bool on) { g_enabled = on; }

void hd_sprites_load() {
	const SDL_PixelFormat &format = pixel_format_32;
	unload();
	if (!g_enabled || bit_depth != 32 || ((format.Rmask | format.Gmask | format.Bmask) & 0xff000000)) return;
	static bool registered = false;
	if (!registered) engine_atexit(unload);
	registered = true;
	open_pack();
	const unsigned cores = std::thread::hardware_concurrency();
	for (unsigned i = 0; i < (cores > 4 ? 2u : 1u); ++i) workers.emplace_back(work);
}

const HdSprite *hd_sprite(const bitmap_definition *own, const void *tables, uint16_t shape) {
	if (workers.empty() || !usable(own)) return nullptr;
	collect();
	const Key key{ own, tables };
	const auto found = entries.find(key);
	if (found == entries.end()) {
		const short code = GET_DESCRIPTOR_COLLECTION(shape);
		request(key, true, code, find_shape(own, code));
		request_collection(code, tables);
		return nullptr;
	}
	Entry &entry = found->second;
	entry.used = ++uses;
	if (!entry.sprite && !entry.wanted) { // queued with its collection; now it is urgent
		entry.wanted = true;
		std::lock_guard<std::mutex> lock(g_mutex);
		const auto job = std::find_if(g_jobs.begin(), g_jobs.end(), [&](const auto &j) { return j->key == key; });
		if (job != g_jobs.end()) std::rotate(g_jobs.begin(), job, job + 1);
	}
	return entry.sprite.get();
}
} // namespace a1host
