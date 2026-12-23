// Enlarges a small picture four times without showing its pixels: values in
// between are taken along edges, not across them (directional cubic
// convolution, after Zhou, Shen and Dong, 2012). Knows nothing of the engine.
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace a1smooth {

struct Pixel { float r, g, b, a; }; // 0 to 255

struct Image {
	int width = 0, height = 0;
	std::vector<Pixel> pixels;
	Image() = default;
	Image(int w, int h) : width(w), height(h), pixels(size_t(w) * h) {}
	Pixel &at(int x, int y) { return pixels[size_t(y) * width + x]; }
	const Pixel &near(int x, int y) const {
		return pixels[size_t(std::clamp(y, 0, height - 1)) * width + std::clamp(x, 0, width - 1)];
	}
};

inline float apart(const Pixel &p, const Pixel &q) {
	return std::fabs(p.r - q.r) * 0.3f + std::fabs(p.g - q.g) * 0.6f + std::fabs(p.b - q.b) * 0.1f + std::fabs(p.a - q.a);
}

// The middle of four in a row.
inline Pixel middle(const Pixel &a, const Pixel &b, const Pixel &c, const Pixel &d) {
	const auto one = [](float w, float x, float y, float z) {
		return std::clamp((9 * (x + y) - w - z) / 16, std::min(x, y) - 8, std::max(x, y) + 8);
	};
	return { one(a.r, b.r, c.r, d.r), one(a.g, b.g, c.g, d.g), one(a.b, b.b, c.b, d.b), one(a.a, b.a, c.a, d.a) };
}

// Two candidates, and how much the picture changes along the way each was made.
inline Pixel choose(const Pixel &p, float change_p, const Pixel &q, float change_q) {
	if (1 + change_q > 1.15f * (1 + change_p)) return p;
	if (1 + change_p > 1.15f * (1 + change_q)) return q;
	const float wp = 1 + change_q, wq = 1 + change_p, sum = wp + wq;
	return { (p.r * wp + q.r * wq) / sum, (p.g * wp + q.g * wq) / sum, (p.b * wp + q.b * wq) / sum, (p.a * wp + q.a * wq) / sum };
}

inline Image twice(const Image &from) {
	Image to(from.width * 2, from.height * 2);
	for (int y = 0; y < from.height; ++y)
		for (int x = 0; x < from.width; ++x) to.at(2 * x, 2 * y) = from.near(x, y);
	// The middles of each four, along one diagonal or the other.
	for (int y = 0; y < from.height; ++y)
		for (int x = 0; x < from.width; ++x) {
			float down = 0, up = 0;
			for (int j = -1; j < 2; ++j)
				for (int i = -1; i < 2; ++i) {
					down += apart(from.near(x + i, y + j), from.near(x + i + 1, y + j + 1));
					up += apart(from.near(x + i + 1, y + j), from.near(x + i, y + j + 1));
				}
			to.at(2 * x + 1, 2 * y + 1) = choose(
				middle(from.near(x - 1, y - 1), from.near(x, y), from.near(x + 1, y + 1), from.near(x + 2, y + 2)), down,
				middle(from.near(x + 2, y - 1), from.near(x + 1, y), from.near(x, y + 1), from.near(x - 1, y + 2)), up);
		}
	// The rest, across or down. All their neighbours are known by now.
	for (int y = 0; y < to.height; ++y)
		for (int x = 1 - (y & 1); x < to.width; x += 2) {
			// Clamped by whole steps of two, to stay on pixels that are known.
			const auto known = [&](int i, int j) -> const Pixel & {
				i = i < 0 ? i & 1 : i >= to.width ? to.width - 2 + (i & 1) : i;
				j = j < 0 ? j & 1 : j >= to.height ? to.height - 2 + (j & 1) : j;
				return to.pixels[size_t(j) * to.width + i];
			};
			float across = 0, down = 0;
			for (int k = -1; k < 2; k += 2) {
				across += apart(known(x - 2, y + k), known(x, y + k)) + apart(known(x, y + k), known(x + 2, y + k));
				down += apart(known(x + k, y - 2), known(x + k, y)) + apart(known(x + k, y), known(x + k, y + 2));
			}
			across += apart(known(x - 1, y), known(x + 1, y)) * 2 + apart(known(x - 3, y), known(x - 1, y)) + apart(known(x + 1, y), known(x + 3, y));
			down += apart(known(x, y - 1), known(x, y + 1)) * 2 + apart(known(x, y - 3), known(x, y - 1)) + apart(known(x, y + 1), known(x, y + 3));
			to.at(x, y) = choose(middle(known(x - 3, y), known(x - 1, y), known(x + 1, y), known(x + 3, y)), across,
				middle(known(x, y - 3), known(x, y - 1), known(x, y + 1), known(x, y + 3)), down);
		}
	return to;
}

// Gives the empty pixels round the shape the color of the shape beside them, so
// that its outline does not pick up the color of nothing.
inline void spread(Image &image, int steps) {
	std::vector<uint8_t> full(image.pixels.size());
	for (size_t i = 0; i < full.size(); ++i) full[i] = image.pixels[i].a > 0;
	while (steps-- > 0) {
		auto next = full;
		for (int y = 0; y < image.height; ++y)
			for (int x = 0; x < image.width; ++x) {
				const size_t at = size_t(y) * image.width + x;
				if (full[at]) continue;
				Pixel sum{ 0, 0, 0, 0 };
				int count = 0;
				for (int j = std::max(0, y - 1); j <= std::min(image.height - 1, y + 1); ++j)
					for (int i = std::max(0, x - 1); i <= std::min(image.width - 1, x + 1); ++i) {
						const size_t beside = size_t(j) * image.width + i;
						if (!full[beside]) continue;
						const Pixel &p = image.pixels[beside];
						sum.r += p.r, sum.g += p.g, sum.b += p.b, ++count;
					}
				if (!count) continue;
				image.pixels[at] = { sum.r / count, sum.g / count, sum.b / count, 0 };
				next[at] = 1;
			}
		full.swap(next);
	}
}

const int kTimes = 4;

// The result is exactly four times the size, with everything in its place.
inline Image enlarge(const Image &from) {
	const int edge = 2;
	Image wide(from.width + 2 * edge, from.height + 2 * edge);
	std::fill(wide.pixels.begin(), wide.pixels.end(), Pixel{ 0, 0, 0, 0 });
	for (int y = 0; y < from.height; ++y)
		for (int x = 0; x < from.width; ++x) wide.at(x + edge, y + edge) = from.near(x, y);
	spread(wide, 3);
	const Image large = twice(twice(wide));
	Image to(from.width * kTimes, from.height * kTimes);
	const int skip = edge * kTimes - kTimes / 2; // a pixel's own value belongs in its middle
	for (int y = 0; y < to.height; ++y)
		for (int x = 0; x < to.width; ++x) {
			Pixel p = large.near(x + skip, y + skip);
			p.r = std::clamp(p.r, 0.f, 255.f), p.g = std::clamp(p.g, 0.f, 255.f), p.b = std::clamp(p.b, 0.f, 255.f);
			p.a = std::clamp((p.a - 127.5f) * 2 + 127.5f, 0.f, 255.f); // a crisp outline, about a pixel wide
			to.at(x, y) = p;
		}
	return to;
}

} // namespace a1smooth
