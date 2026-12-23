// Godot 4.8 GDExtension exposing the Aleph One engine.
// Licensed under the GNU GPL v3 or later; see COPYING.
#include "a1_host.h"
#include "a1_display.h"
#include "a1_menu.h"
#include "a1_hints.h"
#include "a1_level.h"
#include "a1_view.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/audio_frame.hpp>
#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback_resampled.hpp>
#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/image_texture.hpp>
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <cstring>

using namespace godot;

static std::string utf8(const String &s) { return std::string(s.utf8().get_data()); }

class AlephOneEngine : public Node {
	GDCLASS(AlephOneEngine, Node)
	uint64_t serial = 0;
	std::vector<uint8_t> frame;
	Ref<ImageTexture> texture;
	Vector2i size;

public:
	enum { STATE_MENU, STATE_PLAYING, STATE_TERMINAL }; // a1host::State
	enum { MENU_NONE, MENU_MAIN, MENU_PAUSED }; // a1host::Menu
	enum { USE_NOTHING, USE_DOOR, USE_SWITCH, USE_SAVE, USE_TERMINAL, USE_RECHARGE, USE_RESTART }; // a1host::Use

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("start", "engine_data", "scenario", "user_dir", "extra_args"), &AlephOneEngine::start, DEFVAL(PackedStringArray()));
		ClassDB::bind_method(D_METHOD("set_display_size", "size"), &AlephOneEngine::set_display_size);
		ClassDB::bind_method(D_METHOD("is_running"), &AlephOneEngine::is_running);
		ClassDB::bind_method(D_METHOD("get_exit_code"), &AlephOneEngine::get_exit_code);
		ClassDB::bind_method(D_METHOD("stop"), &AlephOneEngine::stop);
		ClassDB::bind_method(D_METHOD("poll_frame"), &AlephOneEngine::poll_frame);
		ClassDB::bind_method(D_METHOD("get_texture"), &AlephOneEngine::get_texture);
		ClassDB::bind_method(D_METHOD("get_image"), &AlephOneEngine::get_image);
		ClassDB::bind_method(D_METHOD("get_frame_size"), &AlephOneEngine::get_frame_size);
		ClassDB::bind_method(D_METHOD("send_key", "scancode", "pressed"), &AlephOneEngine::send_key);
		ClassDB::bind_method(D_METHOD("send_text", "text"), &AlephOneEngine::send_text);
		ClassDB::bind_method(D_METHOD("send_mouse_motion", "position", "relative"), &AlephOneEngine::send_mouse_motion);
		ClassDB::bind_method(D_METHOD("send_mouse_button", "button", "pressed", "position"), &AlephOneEngine::send_mouse_button);
		ClassDB::bind_method(D_METHOD("send_mouse_wheel", "delta"), &AlephOneEngine::send_mouse_wheel);
		ClassDB::bind_method(D_METHOD("set_stick", "pull"), &AlephOneEngine::set_stick);
		ClassDB::bind_method(D_METHOD("get_player_velocity"), &AlephOneEngine::get_player_velocity);
		ClassDB::bind_method(D_METHOD("get_state"), &AlephOneEngine::get_state);
		ClassDB::bind_method(D_METHOD("is_showing_picture"), &AlephOneEngine::is_showing_picture);
		ClassDB::bind_method(D_METHOD("get_touch_look_speed"), &AlephOneEngine::get_touch_look_speed);
		ClassDB::bind_method(D_METHOD("is_editing_text"), &AlephOneEngine::is_editing_text);
		ClassDB::bind_method(D_METHOD("take_alert"), &AlephOneEngine::take_alert);
		ClassDB::bind_method(D_METHOD("suspend"), &AlephOneEngine::suspend);
		ClassDB::bind_method(D_METHOD("resume"), &AlephOneEngine::resume);
		ClassDB::bind_method(D_METHOD("set_host_menus", "on"), &AlephOneEngine::set_host_menus);
		ClassDB::bind_method(D_METHOD("get_menu"), &AlephOneEngine::get_menu);
		ClassDB::bind_method(D_METHOD("menu_command", "command", "text", "value"), &AlephOneEngine::menu_command, DEFVAL(""), DEFVAL(0));
		ClassDB::bind_method(D_METHOD("get_setting", "name"), &AlephOneEngine::get_setting);
		ClassDB::bind_method(D_METHOD("get_saved_games"), &AlephOneEngine::get_saved_games);
		ClassDB::bind_method(D_METHOD("get_saved_games_serial"), &AlephOneEngine::get_saved_games_serial);
		ClassDB::bind_method(D_METHOD("get_levels"), &AlephOneEngine::get_levels);
		ClassDB::bind_method(D_METHOD("get_levels_serial"), &AlephOneEngine::get_levels_serial);
		ClassDB::bind_method(D_METHOD("get_use_target"), &AlephOneEngine::get_use_target);
		ClassDB::bind_method(D_METHOD("set_auto_fire", "on"), &AlephOneEngine::set_auto_fire);
		ClassDB::bind_method(D_METHOD("is_map_open"), &AlephOneEngine::is_map_open);
		ClassDB::bind_method(D_METHOD("get_weapons"), &AlephOneEngine::get_weapons);
		ClassDB::bind_method(D_METHOD("choose_weapon", "place"), &AlephOneEngine::choose_weapon);
		ClassDB::bind_method(D_METHOD("take_feel"), &AlephOneEngine::take_feel);
		ClassDB::bind_method(D_METHOD("get_level_stats"), &AlephOneEngine::get_level_stats);
		ClassDB::bind_method(D_METHOD("set_hud_size", "percent"), &AlephOneEngine::set_hud_size);
		ClassDB::bind_method(D_METHOD("set_terminal_text", "percent"), &AlephOneEngine::set_terminal_text);
		BIND_CONSTANT(USE_NOTHING);
		BIND_CONSTANT(USE_DOOR);
		BIND_CONSTANT(USE_SWITCH);
		BIND_CONSTANT(USE_SAVE);
		BIND_CONSTANT(USE_TERMINAL);
		BIND_CONSTANT(USE_RECHARGE);
		BIND_CONSTANT(USE_RESTART);
		BIND_CONSTANT(MENU_NONE);
		BIND_CONSTANT(MENU_MAIN);
		BIND_CONSTANT(MENU_PAUSED);
		BIND_CONSTANT(STATE_MENU);
		BIND_CONSTANT(STATE_PLAYING);
		BIND_CONSTANT(STATE_TERMINAL);
		ClassDB::bind_method(D_METHOD("take_url"), &AlephOneEngine::take_url);
		ClassDB::bind_method(D_METHOD("release_all_input"), &AlephOneEngine::release_all_input);
	}

public:
	bool start(const String &data, const String &scenario, const String &user, const PackedStringArray &extra) {
		std::vector<std::string> args;
		for (int i = 0; i < extra.size(); ++i) args.push_back(utf8(extra[i]));
		return a1host::start({ utf8(data), utf8(scenario), utf8(user) }, args);
	}
	void set_display_size(Vector2i size) { a1host::set_display_size(size.x, size.y); }
	bool is_running() const { return a1host::running(); }
	int get_exit_code() const { return a1host::exit_code(); }
	void stop() {
		a1host::request_quit();
	}
	// Returns true when a new frame was uploaded to the texture.
	bool poll_frame() {
		int w = 0, h = 0;
		if (!a1host::copy_frame(serial, frame, w, h)) return false;
		PackedByteArray bytes;
		bytes.resize(frame.size());
		std::memcpy(bytes.ptrw(), frame.data(), frame.size());
		Ref<Image> image = Image::create_from_data(w, h, false, Image::FORMAT_RGBA8, bytes);
		if (texture.is_null() || size != Vector2i(w, h)) {
			texture = ImageTexture::create_from_image(image);
			size = Vector2i(w, h);
		} else {
			texture->update(image);
		}
		return true;
	}
	Ref<ImageTexture> get_texture() const { return texture; }
	Vector2i get_frame_size() const { return size; }
	// The newest frame's pixels; unlike the texture, these work without a GPU.
	Ref<Image> get_image() const {
		if (size.x <= 0 || size.y <= 0) return Ref<Image>();
		PackedByteArray bytes;
		bytes.resize(frame.size());
		std::memcpy(bytes.ptrw(), frame.data(), frame.size());
		return Image::create_from_data(size.x, size.y, false, Image::FORMAT_RGBA8, bytes);
	}
	void send_key(int sc, bool pressed) { a1host::key(sc, pressed); }
	void send_text(const String &t) { a1host::text(utf8(t)); }
	void send_mouse_motion(Vector2i p, Vector2i r) { a1host::mouse_motion(p.x, p.y, r.x, r.y); }
	void send_mouse_button(int b, bool pressed, Vector2i p) { a1host::mouse_button(b, pressed, p.x, p.y); }
	void send_mouse_wheel(int d) { a1host::mouse_wheel(d); }
	// x is right and y is down, as on screen; length 1 is running speed.
	void set_stick(Vector2 pull) {
		pull = pull.clamp(Vector2(-1, -1), Vector2(1, 1));
		a1host::set_stick({ static_cast<float>(-pull.y), static_cast<float>(pull.x) });
	}
	Vector2 get_player_velocity() const {
		const a1host::Stick v = a1host::velocity();
		return Vector2(v.side, -v.forward);
	}
	int get_use_target() const { return static_cast<int>(a1host::use_target()); }
	void set_auto_fire(bool on) { a1host::set_auto_fire(on); }
	bool is_map_open() const { return a1host::map_open(); }
	// The weapons the player could take up now, in the order they are cycled through.
	TypedArray<Dictionary> get_weapons() const {
		TypedArray<Dictionary> list;
		for (const auto &weapon : a1host::weapons()) {
			Dictionary entry;
			entry["place"] = weapon.place;
			entry["type"] = weapon.type;
			entry["rounds"] = weapon.rounds;
			entry["chosen"] = weapon.chosen;
			list.push_back(entry);
		}
		return list;
	}
	void choose_weapon(int place) { a1host::choose_weapon(place); }
	// Shots fired and strength lost since the last call.
	Vector2i take_feel() {
		const a1host::Feel feel = a1host::take_feel();
		return Vector2i(feel.shots, feel.hurt);
	}
	Dictionary get_level_stats() const {
		const a1host::LevelStats stats = a1host::level_stats();
		Dictionary entry;
		entry["serial"] = stats.serial; // 0: no level finished yet
		entry["name"] = String::utf8(stats.name.c_str());
		entry["last"] = stats.last;
		entry["seconds"] = stats.seconds;
		entry["kills"] = stats.kills;
		entry["explored"] = stats.explored;
		entry["secrets"] = stats.secrets;
		entry["secrets_found"] = stats.secrets_found;
		entry["civilians"] = stats.civilians;
		entry["civilians_alive"] = stats.civilians_alive;
		return entry;
	}
	void set_hud_size(int percent) { a1host::set_hud_size(percent); }
	void set_terminal_text(int percent) { a1host::set_terminal_text(percent); }
	bool is_showing_picture() const { return a1host::showing_picture(); }
	double get_touch_look_speed() const { return a1host::touch_look_speed() / 100.0; } // 1 is normal
	// See a1_menu.h for the commands and settings.
	void set_host_menus(bool on) { a1host::set_host_menus(on); }
	int get_menu() const { return static_cast<int>(a1host::menu()); }
	void menu_command(const String &command, const String &text, int value) { a1host::menu_command(utf8(command), utf8(text), value); }
	int get_setting(const String &name) const { return a1host::setting(utf8(name)); }
	int get_saved_games_serial() const { return a1host::saved_games_serial(); }
	int get_levels_serial() const { return a1host::levels_serial(); }
	TypedArray<Dictionary> get_levels() const {
		TypedArray<Dictionary> list;
		for (const auto &level : a1host::levels()) {
			Dictionary entry;
			entry["number"] = level.number;
			entry["name"] = String::utf8(level.name.c_str());
			entry["reached"] = level.reached;
			list.push_back(entry);
		}
		return list;
	}
	TypedArray<Dictionary> get_saved_games() const {
		TypedArray<Dictionary> list;
		for (const auto &save : a1host::saved_games()) {
			Dictionary entry;
			entry["path"] = String::utf8(save.path.c_str());
			entry["name"] = String::utf8(save.name.c_str());
			entry["level"] = String::utf8(save.level.c_str());
			entry["time"] = String::utf8(save.time.c_str());
			entry["played"] = String::utf8(save.played.c_str());
			PackedByteArray map;
			map.resize(save.map.size());
			if (!save.map.empty()) std::memcpy(map.ptrw(), save.map.data(), save.map.size());
			entry["map"] = map;
			list.push_back(entry);
		}
		return list;
	}
	int get_state() const { return static_cast<int>(a1host::state()); }
	bool is_editing_text() const { return a1host::text_input(); }
	String take_alert() { return String::utf8(a1host::take_alert().c_str()); }
	void suspend() { a1host::suspend(); }
	void resume() { a1host::resume(); }
	String take_url() { return String::utf8(a1host::take_url().c_str()); }
	void release_all_input() { a1host::release_all_input(); }
};

class AlephOneAudioPlayback : public AudioStreamPlaybackResampled {
	GDCLASS(AlephOneAudioPlayback, AudioStreamPlaybackResampled)
	bool active = false;

protected:
	static void _bind_methods() {}

public:
	void _start(double) override { active = true; begin_resample(); }
	void _stop() override { active = false; }
	bool _is_playing() const override { return active; }
	float _get_stream_sampling_rate() const override { return static_cast<float>(a1host_audio_rate()); }
	int32_t _mix_resampled(AudioFrame *dst, int32_t frames) override {
		static_assert(sizeof(AudioFrame) == 2 * sizeof(float), "AudioFrame must be stereo float");
		if (!active || !a1host_mix_audio(reinterpret_cast<float *>(dst), frames))
			std::memset(dst, 0, sizeof(AudioFrame) * frames);
		return frames;
	}
};

class AlephOneAudioStream : public AudioStream {
	GDCLASS(AlephOneAudioStream, AudioStream)
protected:
	static void _bind_methods() {}

public:
	Ref<AudioStreamPlayback> _instantiate_playback() const override {
		Ref<AlephOneAudioPlayback> p;
		p.instantiate();
		return p;
	}
	double _get_length() const override { return 0.0; }
};

static void initialize(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
	GDREGISTER_CLASS(AlephOneAudioPlayback);
	GDREGISTER_CLASS(AlephOneAudioStream);
	GDREGISTER_CLASS(AlephOneEngine);
}

static void uninitialize(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
	a1host::request_quit();
	a1host::join();
}

extern "C" GDExtensionBool GDE_EXPORT aleph_one_init(GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library, GDExtensionInitialization *init) {
	GDExtensionBinding::InitObject obj(get_proc, library, init);
	obj.register_initializer(initialize);
	obj.register_terminator(uninitialize);
	obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return obj.init();
}
