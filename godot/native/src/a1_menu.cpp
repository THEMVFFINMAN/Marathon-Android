// Licensed under the GNU GPL v3 or later; see COPYING.
#include "cseries.h"
#include "map.h"
#include "player.h"
#include "interface.h"
#include "interface_menus.h"
#include "preferences.h"
#include "screen.h"
#include "shell.h"
#include "Music.h"
#include "OpenALManager.h"
#include "QuickSave.h"
#include "SoundManager.h"
#include "game_errors.h"
#include "game_wad.h"
#include "tags.h"
#include "wad.h"
#include "ViewControl.h"
#include "a1_display.h"
#include "a1_menu.h"

#include <algorithm>
#include <atomic>
#include <deque>
#include <map>
#include <mutex>

extern bool load_and_start_game(FileSpecifier &file);
extern void init_interpolated_world();
extern void UpdateFieldOfView();

namespace a1host {
namespace {

struct Command {
	std::string name, text;
	int value;
};

const int kWideView = 100; // degrees; the game's own view is 80
const int kSaveIsRecent = 5 * TICKS_PER_SECOND;

std::atomic<bool> g_host_menus{ false };
std::mutex g_mutex; // guards everything below
Menu g_menu = Menu::none;
std::deque<Command> g_commands;
std::map<std::string, int> g_settings;
std::vector<SavedGame> g_saves;
int g_saves_serial = 0;

bool sound_changed = false; // engine thread only

bool flag(uint16 bit) { return (input_preferences->modifiers & bit) != 0; }

void set_flag(uint16 bit, bool on) {
	if (on) input_preferences->modifiers |= bit;
	else input_preferences->modifiers &= ~bit;
}

std::map<std::string, int> read_settings(Menu showing) {
	const auto &screen = graphics_preferences->screen_mode;
	bool unsaved = false;
	if (showing == Menu::paused && local_player)
		unsaved = !PLAYER_IS_DEAD(local_player) &&
			dynamic_world->tick_count - local_player->ticks_at_last_successful_save >= kSaveIsRecent;
	return {
		{ "difficulty", player_preferences->difficulty_level },
		{ "look_speed", touch_look_speed() },
		{ "sound", static_cast<int>(sound_preferences->volume_db / 2 + 20) }, // 0 to 20
		{ "music", static_cast<int>(sound_preferences->music_db + 20) },      // 0 to 40
		{ "brightness", screen.gamma_level },                                 // 0 to 7
		{ "wide_view", screen.fov >= kWideView },
		{ "smooth", graphics_preferences->fps_target != 30 },
		{ "invert_look", flag(_inputmod_invert_mouse) },
		{ "auto_recenter", !flag(_inputmod_dont_auto_recenter) },
		{ "auto_switch", !flag(_inputmod_dont_switch_to_new_weapon) },
		{ "unsaved", unsaved },
	};
}

void change_setting(const std::string &name, int value, Menu showing) {
	auto &screen = graphics_preferences->screen_mode;
	if (name == "look_speed") {
		set_touch_look_speed(value);
	} else if (name == "sound") {
		sound_preferences->volume_db = (std::clamp(value, 0, 20) - 20) * 2;
		if (OpenALManager::Get()) OpenALManager::Get()->SetMasterVolume(SoundManager::From_db(sound_preferences->volume_db));
		sound_changed = true;
	} else if (name == "music") {
		sound_preferences->music_db = std::clamp(value, 0, 40) - 20;
		if (OpenALManager::Get()) OpenALManager::Get()->SetMusicVolume(SoundManager::From_db(sound_preferences->music_db, true));
		sound_changed = true;
	} else if (name == "brightness") {
		screen.gamma_level = std::clamp(value, 0, 7); // NUMBER_OF_GAMMA_LEVELS in fades.h is 8
		if (showing == Menu::paused) change_gamma_level(screen.gamma_level);
	} else if (name == "wide_view") {
		screen.fov = value ? kWideView : 0;
		if (showing == Menu::paused) UpdateFieldOfView();
	} else if (name == "smooth") {
		graphics_preferences->fps_target = value ? 60 : 30;
		if (showing == Menu::paused) init_interpolated_world();
	} else if (name == "invert_look") {
		set_flag(_inputmod_invert_mouse, value);
	} else if (name == "auto_recenter") {
		set_flag(_inputmod_dont_auto_recenter, !value);
	} else if (name == "auto_switch") {
		set_flag(_inputmod_dont_switch_to_new_weapon, !value);
	}
}

void apply_settings() {
	if (sound_changed) {
		sound_changed = false;
		auto slot = Music::instance()->GetSlot(Music::MusicSlot::Intro);
		const bool playing = slot && slot->Playing();
		SoundManager::instance()->SetParameters(*sound_preferences);
		if (playing) Music::instance()->RestartIntroMusic();
	}
	write_preferences();
}

std::vector<uint8_t> read_map_image(FileSpecifier &save) {
	if (!wad_file_is_intact(save))
		return {};
	std::vector<uint8_t> image;
	OpenedFile file;
	wad_header header;
	if (save.Open(file) && read_wad_header(file, &header)) {
		if (wad_data *wad = read_indexed_wad_from_file(file, &header, SAVE_GAME_METADATA_INDEX, true)) {
			size_t length = 0;
			if (auto data = static_cast<const uint8_t *>(extract_type_from_wad(wad, SAVE_IMG_TAG, &length)))
				image.assign(data, data + length);
			free_wad(wad);
		}
	}
	return image;
}

void list_saves() {
	std::vector<SavedGame> found;
	auto saves = QuickSaves::instance();
	saves->enumerate();
	for (auto &save : *saves)
		found.push_back({ save.save_file.GetPath(), save.name, save.level_name, save.formatted_time,
			save.formatted_ticks, read_map_image(save.save_file) });
	saves->clear();
	clear_game_error();
	std::lock_guard<std::mutex> lock(g_mutex);
	g_saves = std::move(found);
	++g_saves_serial;
}

void delete_save(const std::string &path) {
	auto saves = QuickSaves::instance();
	saves->enumerate();
	for (auto &save : *saves) // only ever a file from the list
		if (path == save.save_file.GetPath()) {
			delete_quick_save(save);
			break;
		}
	saves->clear();
	list_saves();
}

void run(const Command &command, Menu showing) {
	const std::string &name = command.name;
	if (name == "set") {
		change_setting(command.text, command.value, showing);
	} else if (name == "apply") {
		apply_settings();
	} else if (name == "quit") {
		set_game_state(_quit_game);
	} else if (showing == Menu::main) {
		if (name == "new") {
			player_preferences->difficulty_level = std::clamp<int>(command.value, _wuss_level, _total_carnage_level);
			write_preferences();
			do_menu_item_command(mInterface, iNewGame, false);
		} else if (name == "load") {
			FileSpecifier file(command.text);
			if (!load_and_start_game(file)) display_main_menu();
		} else if (name == "delete") {
			delete_save(command.text);
		} else if (name == "saves") {
			list_saves();
		} else if (name == "gather") {
			do_menu_item_command(mInterface, iGatherGame, false);
		} else if (name == "join") {
			do_menu_item_command(mInterface, iJoinGame, false);
		} else if (name == "classic") {
			do_menu_item_command(mInterface, iPreferences, false);
		}
	} else if (showing == Menu::paused) {
		if (name == "resume") {
			resume_game();
		} else if (name == "leave") {
			resume_game();
			set_game_state(_close_game);
		}
	}
}

// Commands after which the menu they came from is gone.
bool leaves_menu(const std::string &name) {
	return name != "set" && name != "apply" && name != "saves" && name != "delete";
}

} // namespace

void set_host_menus(bool on) { g_host_menus = on; }
bool host_menus() { return g_host_menus; }

Menu menu() {
	std::lock_guard<std::mutex> lock(g_mutex);
	return g_menu;
}

void menu_command(const std::string &command, const std::string &text, int value) {
	std::lock_guard<std::mutex> lock(g_mutex);
	if (leaves_menu(command)) {
		if (g_menu == Menu::none) return; // a second tap on a button that already worked
		g_menu = Menu::none;
	}
	g_commands.push_back({ command, text, value });
}

int setting(const std::string &name) {
	std::lock_guard<std::mutex> lock(g_mutex);
	// A change the engine has not made yet already counts.
	for (auto it = g_commands.rbegin(); it != g_commands.rend(); ++it)
		if (it->name == "set" && it->text == name) return it->value;
	const auto found = g_settings.find(name);
	return found == g_settings.end() ? -1 : found->second;
}

std::vector<SavedGame> saved_games() {
	std::lock_guard<std::mutex> lock(g_mutex);
	return g_saves;
}

int saved_games_serial() {
	std::lock_guard<std::mutex> lock(g_mutex);
	return g_saves_serial;
}

void run_menus(Menu showing, bool ready) {
	if (!g_host_menus) return;
	for (;;) {
		Command command;
		{
			auto settings = read_settings(showing);
			std::lock_guard<std::mutex> lock(g_mutex);
			g_settings = std::move(settings);
			if (!ready && !g_commands.empty()) return;
			if (g_commands.empty() || showing == Menu::none) {
				g_menu = showing;
				if (showing == Menu::none) g_commands.clear();
				return;
			}
			command = g_commands.front();
			g_commands.pop_front();
			if (leaves_menu(command.name)) g_menu = Menu::none; // engine dialogs may open
		}
		run(command, showing);
		if (leaves_menu(command.name)) return; // the game's state has changed
	}
}

} // namespace a1host
