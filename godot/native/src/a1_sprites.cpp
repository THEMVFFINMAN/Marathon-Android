// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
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
#include <deque>
#include <map>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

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

// Holds copies, as the engine can unload its pictures while this is worked on.
struct Job {
	Key key;
	int width, height;
	std::vector<uint8_t> pixels; // by column
	uint32_t brightest[kColors], darkest[kColors];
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
	Image image = a1smooth::enlarge(own);
	std::vector<float> glow;
	if (glows) { // between the four nearest
		const float times = a1smooth::kTimes;
		glow.resize(image.pixels.size());
		for (int y = 0; y < image.height; ++y)
			for (int x = 0; x < image.width; ++x) {
				const float u = std::max(0.f, (x + 0.5f) / times - 0.5f), v = std::max(0.f, (y + 0.5f) / times - 0.5f);
				const int x0 = int(u), y0 = int(v), x1 = std::min(x0 + 1, job.width - 1), y1 = std::min(y0 + 1, job.height - 1);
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

void request(const Key &key, bool wanted) {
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

// Once one picture of a monster is seen, the others will be soon.
void request_collection(uint16_t shape, const void *tables) {
	if (!begun.emplace(tables, true).second) return;
	const short code = GET_DESCRIPTOR_COLLECTION(shape);
	collection_definition *collection = get_collection_definition(GET_COLLECTION(code));
	if (!collection) return;
	for (short i = 0; i < collection->low_level_shape_count && bytes < kBytesAhead; ++i) {
		bitmap_definition *own = nullptr;
		void *its_tables = nullptr;
		extended_get_shape_bitmap_and_shading_table(code, i, &own, &its_tables, _shading_normal);
		if (its_tables == tables && usable(own) && !entries.count({ own, tables })) request({ own, tables }, false);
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
	const unsigned cores = std::thread::hardware_concurrency();
	for (unsigned i = 0; i < (cores > 4 ? 2u : 1u); ++i) workers.emplace_back(work);
}

const HdSprite *hd_sprite(const bitmap_definition *own, const void *tables, uint16_t shape) {
	if (workers.empty() || !usable(own)) return nullptr;
	collect();
	const Key key{ own, tables };
	const auto found = entries.find(key);
	if (found == entries.end()) {
		request(key, true);
		request_collection(shape, tables);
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
