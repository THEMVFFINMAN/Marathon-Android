// Licensed under the GNU GPL v3 or later; see COPYING.
#include "a1_host.h"
#include "a1_level.h"
#include "a1_display.h"
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <timeapi.h>
#endif

#include <SDL2/SDL.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <thread>
#include <utility>

int a1_engine_main(int argc, char **argv);

namespace a1host {
namespace {
Paths g_paths;
std::thread g_thread;
std::atomic<bool> g_running{ false };
std::atomic<int> g_exit_code{ 0 };

std::mutex g_frame_mutex;
std::vector<uint8_t> g_frame;
int g_w = 0, g_h = 0;
uint64_t g_serial = 0;
std::atomic<int> g_display_w{ 0 }, g_display_h{ 0 };

std::atomic<uint8_t> g_keys[SDL_NUM_SCANCODES];
// Pressed since the engine last looked, so that a quick tap is not missed.
std::atomic<uint8_t> g_tapped[SDL_NUM_SCANCODES];
std::atomic<uint32_t> g_buttons{ 0 };
std::atomic<Stick> g_stick{ Stick{ 0, 0 } };
std::atomic<Stick> g_velocity{ Stick{ 0, 0 } };

std::vector<void (*)()> g_exit_handlers; // engine thread only
std::mutex g_url_mutex;
std::string g_url;
std::string g_alert;

std::atomic<State> g_state{ State::menu };
std::atomic<bool> g_text_input{ false };
std::mutex g_suspend_mutex;
std::condition_variable g_suspend_changed;
bool g_suspended = false;

uint16_t current_mods() {
	auto down = [](int s) { return g_keys[s].load() != 0; };
	uint16_t m = KMOD_NONE;
	if (down(SDL_SCANCODE_LSHIFT)) m |= KMOD_LSHIFT;
	if (down(SDL_SCANCODE_RSHIFT)) m |= KMOD_RSHIFT;
	if (down(SDL_SCANCODE_LCTRL)) m |= KMOD_LCTRL;
	if (down(SDL_SCANCODE_RCTRL)) m |= KMOD_RCTRL;
	if (down(SDL_SCANCODE_LALT)) m |= KMOD_LALT;
	if (down(SDL_SCANCODE_RALT)) m |= KMOD_RALT;
	return m;
}
} // namespace

bool start(const Paths &p, const std::vector<std::string> &extra) {
	// The engine keeps global state, so it can only run once per process.
	static bool started = false;
	if (started) return false;
	started = true;
	g_paths = p;
	g_running = true;
	g_thread = std::thread([extra]() {
#ifdef _WIN32
		// The engine paces frames with 1 ms sleeps, which Windows would otherwise
		// stretch to about 15 ms.
		timeBeginPeriod(1);
#endif
		SDL_SetMainReady();
		SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");
		SDL_setenv("SDL_VIDEODRIVER", "dummy", 1);
		SDL_setenv("SDL_AUDIODRIVER", "dummy", 1);
		std::vector<std::string> args = { "alephone", "--nogl", "--no-chooser" };
		args.push_back("--nojoystick"); // the host reads game controllers
		args.insert(args.end(), extra.begin(), extra.end());
		args.push_back(g_paths.scenario);
		std::vector<char *> argv;
		for (auto &a : args) argv.push_back(a.data());
		argv.push_back(nullptr);
		try {
			g_exit_code = a1_engine_main(static_cast<int>(args.size()), argv.data());
		} catch (const Exit &e) { // thrown while parsing options
			g_exit_code = e.code;
		}
		while (!g_exit_handlers.empty()) {
			auto handler = g_exit_handlers.back();
			g_exit_handlers.pop_back();
			handler();
		}
		g_running = false;
	});
	return true;
}

void set_display_size(int w, int h) {
	g_display_w = w;
	g_display_h = h;
}

bool display_size(int &w, int &h) {
	if (g_display_w <= 0 || g_display_h <= 0) return false;
	w = g_display_w;
	h = g_display_h;
	return true;
}

bool running() { return g_running; }
int exit_code() { return g_exit_code; }

void request_quit() {
	resume();
	if (!g_running) return;
	SDL_Event e{};
	e.type = SDL_QUIT;
	SDL_PushEvent(&e);
}

void join() {
	if (!g_thread.joinable()) return;
	// The engine drops queued events at some transitions, so keep asking.
	for (int i = 0; i < 50 && g_running; ++i) {
		request_quit();
		std::this_thread::sleep_for(std::chrono::milliseconds(100));
	}
	if (g_running) {
		// Unloading this library under a live thread would crash.
		std::fprintf(stderr, "The engine did not stop in time\n");
#ifdef _WIN32
		// _Exit would still unload libraries, which crashes for the same reason.
		TerminateProcess(GetCurrentProcess(), static_cast<UINT>(g_exit_code.load()));
#endif
		std::_Exit(g_exit_code);
	}
	g_thread.join();
}

bool copy_frame(uint64_t &last, std::vector<uint8_t> &out, int &w, int &h) {
	std::lock_guard<std::mutex> lock(g_frame_mutex);
	if (g_serial == last) return false;
	last = g_serial;
	out = g_frame;
	w = g_w;
	h = g_h;
	return true;
}

void present(const void *pixels, int w, int h, int pitch, uint32_t format) {
	std::lock_guard<std::mutex> lock(g_frame_mutex);
	g_frame.resize(static_cast<size_t>(w) * h * 4);
	SDL_ConvertPixels(w, h, format, pixels, pitch, SDL_PIXELFORMAT_RGBA32, g_frame.data(), w * 4);
	for (size_t i = 3; i < g_frame.size(); i += 4) g_frame[i] = 255;
	g_w = w;
	g_h = h;
	++g_serial;
}

void key(int sc, bool pressed) {
	if (sc <= 0 || sc >= SDL_NUM_SCANCODES) return;
	const bool was = g_keys[sc].exchange(pressed ? 1 : 0) != 0;
	if (pressed) g_tapped[sc] = 1;
	if (!g_running) return;
	SDL_Event e{};
	e.type = pressed ? SDL_KEYDOWN : SDL_KEYUP;
	e.key.state = pressed ? SDL_PRESSED : SDL_RELEASED;
	e.key.repeat = pressed && was;
	e.key.keysym.scancode = static_cast<SDL_Scancode>(sc);
	e.key.keysym.sym = SDL_GetKeyFromScancode(static_cast<SDL_Scancode>(sc));
	e.key.keysym.mod = current_mods();
	SDL_PushEvent(&e);
}

void text(const std::string &s) {
	if (!g_running || s.size() >= SDL_TEXTINPUTEVENT_TEXT_SIZE) return;
	SDL_Event e{};
	e.type = SDL_TEXTINPUT;
	std::memcpy(e.text.text, s.c_str(), s.size() + 1);
	SDL_PushEvent(&e);
}

// Window ID stays 0 so SDL's renderer does not rescale these coordinates:
// the host already sends them in engine pixels.
void mouse_motion(int x, int y, int dx, int dy) {
	if (!g_running) return;
	SDL_Event e{};
	e.type = SDL_MOUSEMOTION;
	e.motion.state = g_buttons;
	e.motion.x = x;
	e.motion.y = y;
	e.motion.xrel = dx;
	e.motion.yrel = dy;
	SDL_PushEvent(&e);
}

void mouse_button(int b, bool pressed, int x, int y) {
	if (b < 1 || b > 5) return;
	if (pressed) g_buttons |= SDL_BUTTON(b);
	else g_buttons &= ~SDL_BUTTON(b);
	if (!g_running) return;
	SDL_Event e{};
	e.type = pressed ? SDL_MOUSEBUTTONDOWN : SDL_MOUSEBUTTONUP;
	e.button.button = static_cast<Uint8>(b);
	e.button.state = pressed ? SDL_PRESSED : SDL_RELEASED;
	e.button.clicks = 1;
	e.button.x = x;
	e.button.y = y;
	SDL_PushEvent(&e);
}

void mouse_wheel(int dy) {
	if (!g_running) return;
	SDL_Event e{};
	e.type = SDL_MOUSEWHEEL;
	e.wheel.y = dy;
	SDL_PushEvent(&e);
}

void release_all_input() {
	for (int i = 1; i < SDL_NUM_SCANCODES; ++i)
		if (g_keys[i]) key(i, false);
	g_buttons = 0;
	g_stick = Stick{ 0, 0 };
}

void set_stick(Stick stick) { g_stick = stick; }
Stick stick() { return g_stick; }
void report_velocity(float forward, float side) { g_velocity = Stick{ forward, side }; }
Stick velocity() { return g_velocity; }

void engine_exit(int code) { throw Exit{ code }; }

int engine_atexit(void (*handler)()) {
	g_exit_handlers.push_back(handler);
	return 0;
}

State state() { return g_state; }
bool text_input() { return g_text_input; }
void set_text_input(bool active) { g_text_input = active; }

void set_state(State state, bool can_sleep) {
	g_state = state;
	if (state == State::menu)
		for (auto &tapped : g_tapped) tapped = 0; // menus use key events instead
	if (!can_sleep) return;
	std::unique_lock<std::mutex> lock(g_suspend_mutex);
	g_suspend_changed.wait(lock, [] { return !g_suspended; });
}

static std::atomic<bool> g_showing_picture{ false };

void set_showing_picture(bool showing) {
	g_showing_picture = showing;
	if (showing) set_state(State::menu, false);
}

bool showing_picture() { return g_showing_picture; }

static std::atomic<int> g_touch_look_speed{ 100 };

void set_touch_look_speed(int percent) { g_touch_look_speed = std::clamp(percent, 10, 300); }
int touch_look_speed() { return g_touch_look_speed; }

void suspend() {
	if (!g_running) return;
	release_all_input();
	SDL_Event e{};
	e.type = SDL_WINDOWEVENT;
	e.window.event = SDL_WINDOWEVENT_FOCUS_LOST; // pauses a game in progress
	SDL_PushEvent(&e);
	std::lock_guard<std::mutex> lock(g_suspend_mutex);
	g_suspended = true;
}

bool suspending() {
	std::lock_guard<std::mutex> lock(g_suspend_mutex);
	return g_suspended;
}

void resume() {
	{
		std::lock_guard<std::mutex> lock(g_suspend_mutex);
		if (!g_suspended) return;
		g_suspended = false;
	}
	SDL_Event e{};
	e.type = SDL_WINDOWEVENT;
	e.window.event = SDL_WINDOWEVENT_FOCUS_GAINED;
	SDL_PushEvent(&e);
	g_suspend_changed.notify_all();
}

void alert(const std::string &message) {
	std::lock_guard<std::mutex> lock(g_url_mutex);
	g_alert += (g_alert.empty() ? "" : "\n\n") + message;
}

std::string take_alert() {
	std::lock_guard<std::mutex> lock(g_url_mutex);
	return std::exchange(g_alert, std::string());
}

void open_url(const char *url) {
	std::lock_guard<std::mutex> lock(g_url_mutex);
	g_url = url;
}

std::string take_url() {
	std::lock_guard<std::mutex> lock(g_url_mutex);
	return std::exchange(g_url, std::string());
}

const Paths &paths() { return g_paths; }

void merge_keys(uint8_t *map, size_t count) {
	for (size_t i = 0; i < count && i < SDL_NUM_SCANCODES; ++i)
		if (g_tapped[i].exchange(0) | g_keys[i]) map[i] = 1;
}

uint32_t mouse_buttons() { return g_buttons; }

} // namespace a1host
