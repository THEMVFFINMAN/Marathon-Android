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
#include "game_window.h"
#include "tags.h"
#include "wad.h"
#include "ViewControl.h"
#include "Crosshairs.h"
#include "FileHandler.h"
#include "cspaths.h"
#include "items.h"
#include "a1_display.h"
#include "a1_hd.h"
#include "a1_sprites.h"
#include "a1_menu.h"

#include <algorithm>
#include <atomic>
#include <deque>
#include <fstream>
#include <map>
#include <mutex>
#include <set>

extern bool load_and_start_game(FileSpecifier &file);
extern void init_interpolated_world();
extern void UpdateFieldOfView();
extern void create_updated_save(QuickSave &save);
extern void a1host_stock_item(short player_index, short type, short count);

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
std::vector<Level> g_levels;
int g_levels_serial = 0;

// The rest is for the engine thread only.
bool sound_changed = false;
short start_level = 0;
std::set<int> reached; // levels, by number
bool reached_read = false;

bool flag(uint16 bit) { return (input_preferences->modifiers & bit) != 0; }

void set_flag(uint16 bit, bool on) {
	if (on) input_preferences->modifiers |= bit;
	else input_preferences->modifiers &= ~bit;
}

bool can_cheat(Menu showing) {
	return showing == Menu::paused && local_player && player_controlling_game() &&
		dynamic_world->player_count == 1 && !PLAYER_IS_DEAD(local_player);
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
		{ "crosshairs", player_preferences->crosshairs_active },
		{ "hd_textures", hd_available() ? hd_enabled() : -1 }, // -1: not in this build
		{ "hd_sprites", hd_sprites_enabled() },
		{ "can_cheat", can_cheat(showing) },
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
	} else if (name == "crosshairs") {
		player_preferences->crosshairs_active = value != 0;
		if (showing == Menu::paused) Crosshairs_SetActive(value != 0);
	} else if (name == "hd_textures") {
		set_hd_enabled(value != 0);
		if (showing == Menu::paused) hd_load(); // otherwise the next level loads them
	} else if (name == "hd_sprites") {
		set_hd_sprites_enabled(value != 0);
		if (showing == Menu::paused) hd_sprites_load();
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

void duplicate_save(const std::string &path) {
	auto saves = QuickSaves::instance();
	saves->enumerate();
	for (auto &save : *saves) {
		if (path != save.save_file.GetPath() || !wad_file_is_intact(save.save_file)) continue;
		QuickSave copy = save;
		const std::string base = path.substr(0, path.rfind('.'));
		int number = 2;
		do {
			copy.save_file = FileSpecifier(base + "-" + std::to_string(number++) + ".sgaA");
		} while (copy.save_file.Exists());
		if (copy.save_file.CopyContents(save.save_file)) {
			copy.name = (save.name.empty() ? save.level_name : save.name) + " copy";
			create_updated_save(copy);
		}
		break;
	}
	saves->clear();
	list_saves();
}

std::string reached_path() {
	FileSpecifier file;
	file.SetToLocalDataDir();
	file += "Levels Reached";
	return file.GetPath();
}

void read_reached() {
	if (reached_read) return;
	reached_read = true;
	std::ifstream in(reached_path());
	for (int level; in >> level;) reached.insert(level);
}

void note_level(Menu showing) {
	if (showing != Menu::none || get_game_state() != _game_in_progress || !player_controlling_game() ||
			dynamic_world->player_count != 1) return;
	read_reached();
	if (!reached.insert(dynamic_world->current_level_number).second) return;
	std::ofstream out(reached_path());
	for (int level : reached) out << level << '\n';
}

void list_levels() {
	read_reached();
	std::vector<entry_point> entries;
	get_entry_points(entries, _single_player_entry_point);
	// Games saved before this was kept say where the player has been too.
	std::set<std::string> saved;
	auto saves = QuickSaves::instance();
	saves->enumerate();
	for (auto &save : *saves) saved.insert(save.level_name);
	saves->clear();
	clear_game_error();
	std::vector<Level> found;
	for (const auto &entry : entries) {
		const std::string name = mac_roman_to_utf8(entry.level_name);
		found.push_back({ entry.level_number, name,
			entry.level_number == 0 || reached.count(entry.level_number) || saved.count(name) });
	}
	std::lock_guard<std::mutex> lock(g_mutex);
	g_levels = std::move(found);
	++g_levels_serial;
}

void cheat(const std::string &what) {
	if (what == "shields") {
		local_player->suit_energy = std::max<short>(local_player->suit_energy, 3 * PLAYER_MAXIMUM_SUIT_ENERGY);
		local_player->suit_oxygen = std::max<short>(local_player->suit_oxygen, PLAYER_MAXIMUM_SUIT_OXYGEN);
		mark_shield_display_as_dirty();
		mark_oxygen_display_as_dirty();
	} else if (what == "invincible") {
		process_player_powerup(local_player_index, _i_invincibility_powerup);
	} else if (what == "save") {
		if (save_game()) local_player->ticks_at_last_successful_save = dynamic_world->tick_count;
	} else {
		const short kind = what == "weapons" ? _weapon : _ammunition;
		const short count = what == "weapons" ? 2 : 10; // two at most: a pair of pistols
		for (short type = 0; type < NUMBER_OF_DEFINED_ITEMS; ++type)
			if (type != _i_knife && get_item_kind(type) == kind) a1host_stock_item(local_player_index, type, count);
	}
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
			start_level = static_cast<short>(std::atoi(command.text.c_str()));
			do_menu_item_command(mInterface, iNewGame, false);
			start_level = 0;
		} else if (name == "load") {
			FileSpecifier file(command.text);
			if (!load_and_start_game(file)) display_main_menu();
		} else if (name == "delete") {
			delete_save(command.text);
		} else if (name == "saves") {
			list_saves();
		} else if (name == "duplicate") {
			duplicate_save(command.text);
		} else if (name == "levels") {
			list_levels();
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
		} else if (name == "cheat" && can_cheat(showing)) {
			cheat(command.text);
		}
	}
}

// Commands after which the menu they came from is gone.
bool leaves_menu(const std::string &name) {
	static const std::set<std::string> stay = { "set", "apply", "saves", "delete", "duplicate", "levels", "cheat" };
	return !stay.count(name);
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

std::vector<Level> levels() {
	std::lock_guard<std::mutex> lock(g_mutex);
	return g_levels;
}

int levels_serial() {
	std::lock_guard<std::mutex> lock(g_mutex);
	return g_levels_serial;
}

short take_start_level() { return start_level; }

void run_menus(Menu showing, bool ready) {
	note_level(showing);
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
