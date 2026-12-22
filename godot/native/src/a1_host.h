// Bridge between the Aleph One engine thread and its host (Godot).
// Licensed under the GNU GPL v3 or later; see COPYING.
#pragma once
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace a1host {

// --- called by the host ---
struct Paths {
	std::string engine_data; // Aleph One's own data directory
	std::string scenario;    // user-supplied game data
	std::string user;        // writable: saves, preferences, logs
};
bool start(const Paths &paths, const std::vector<std::string> &extra_args);
bool running();
void request_quit();
void join();
int exit_code();
// Copies the newest frame as RGBA8 when it is newer than last_serial.
bool copy_frame(uint64_t &last_serial, std::vector<uint8_t> &rgba, int &w, int &h);
void key(int scancode, bool pressed);
void text(const std::string &utf8);
void mouse_motion(int x, int y, int dx, int dy);
void mouse_button(int button, bool pressed, int x, int y);
void mouse_wheel(int dy);
void release_all_input();
// Analog movement: -1..1 of full running speed, forward and to the right.
struct Stick { float forward, side; };
void set_stick(Stick stick);
Stick velocity(); // the player's, in world units a tick
// A web page the engine wants opened, or an empty string.
std::string take_url();

enum class State { menu, playing, terminal };
State state();
bool text_input();        // a text field is being edited
std::string take_alert(); // an error to show, or an empty string
// Asks the engine to pause and then to sleep until resumed.
void suspend();
void resume();

// --- called by the engine ---
void set_state(State state, bool can_sleep);
void set_text_input(bool active);
void alert(const std::string &message);
// Stands in for exit(): unwinds the engine thread, leaving the host running.
struct Exit { int code; };
[[noreturn]] void engine_exit(int code);
// Stands in for atexit(): handlers run, newest first, when the engine ends.
int engine_atexit(void (*handler)());
void open_url(const char *url);
const Paths &paths();
void present(const void *pixels, int w, int h, int pitch, uint32_t sdl_format);
void merge_keys(uint8_t *key_map, size_t count);
uint32_t mouse_buttons();
Stick stick();
void report_velocity(float forward, float side);

} // namespace a1host

// Implemented in a1_move.cpp. Adds the stick to a tick's action flags.
uint32_t a1host_move(uint32_t action_flags);

// Implemented in OpenALManager.cpp. Output is interleaved stereo float.
bool a1host_mix_audio(float *out, int frames);
int a1host_audio_rate();
