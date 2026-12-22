// Analog movement for the host's stick.
// Licensed under the GNU GPL v3 or later; see COPYING.
//
// Marathon's movement flags are on or off, and each tick they change the
// player's speed by a fixed step. This treats the stick as a wanted speed and
// each tick picks the flags whose result lands closest to it. Physics are
// untouched, so films and network games see ordinary input.
#include "cseries.h"
#include "map.h"
#include "player.h"
#include "ActionQueues.h"
#include "physics_models.h"
#include "a1_host.h"

#include <algorithm>
#include <cmath>
#include <deque>

physics_constants *get_physics_constants_for_model(short physics_model, uint32 action_flags);

namespace {
constexpr float kSwimPull = 0.9f;
constexpr uint32 kMoveFlags = _moving_forward | _moving_backward | _sidestepping_left | _sidestepping_right | _run_dont_walk;

struct Velocity { float forward, side; };

// One axis of physics_update().
float step(float v, int way, float lowest, float highest, float gain, float loss) {
	if (v < lowest || v > highest) way = 0; // too fast for this mode: controls lock
	if (way > 0) return std::min(v + gain + (v < 0 ? loss : 0), highest);
	if (way < 0) return std::max(v - gain - (v > 0 ? loss : 0), lowest);
	return v >= 0 ? std::max(v - loss, 0.f) : std::min(v + loss, 0.f);
}

int way(uint32 flags, uint32 plus, uint32 minus) {
	return ((flags & plus) ? 1 : 0) - ((flags & minus) ? 1 : 0);
}

Velocity predict(Velocity v, uint32 flags) {
	const physics_constants &c = *get_physics_constants_for_model(static_world->physics_model, flags);
	return {
		step(v.forward, way(flags, _moving_forward, _moving_backward),
			-c.maximum_backward_velocity, c.maximum_forward_velocity, c.acceleration, c.deceleration),
		step(v.side, way(flags, _sidestepping_right, _sidestepping_left),
			-c.maximum_perpendicular_velocity, c.maximum_perpendicular_velocity, c.acceleration, c.deceleration),
	};
}
} // namespace

uint32_t a1host_move(uint32_t flags) {
	static std::deque<uint32> sent; // newest last
	const physics_variables &now = local_player->variables;
	a1host::report_velocity(now.velocity / float(FIXED_ONE), now.perpendicular_velocity / float(FIXED_ONE));

	const a1host::Stick stick = a1host::stick();
	const float pull = std::max(std::fabs(stick.forward), std::fabs(stick.side));
	const bool keys = flags & (kMoveFlags & ~_run_dont_walk);
	if (pull > 0 && !keys) {
		// Start from the speed the player will have once waiting input is used.
		Velocity v{ float(now.velocity), float(now.perpendicular_velocity) };
		const size_t waiting = std::min<size_t>(GetRealActionQueues()->countActionFlags(local_player_index), sent.size());
		for (size_t i = sent.size() - waiting; i < sent.size(); ++i) v = predict(v, sent[i]);

		const physics_constants &run = *get_physics_constants_for_model(static_world->physics_model, _run_dont_walk);
		const Velocity wanted{
			stick.forward * (stick.forward > 0 ? run.maximum_forward_velocity : run.maximum_backward_velocity),
			stick.side * run.maximum_perpendicular_velocity,
		};
		const uint32 forward[] = { 0, _moving_forward, _moving_backward };
		const uint32 side[] = { 0, _sidestepping_right, _sidestepping_left };
		uint32 best = 0;
		float best_error = INFINITY;
		// Under water the run flag means swim up, which takes a full push.
		const bool under_water = now.flags & _HEAD_BELOW_MEDIA_BIT;
		const uint32 slowest = under_water && pull >= kSwimPull ? _run_dont_walk : 0;
		const uint32 fastest = under_water ? slowest : _run_dont_walk;
		for (uint32 pace = slowest; pace <= fastest; pace += _run_dont_walk) // walking wins ties: running uses oxygen
			for (uint32 f : forward)
				for (uint32 s : side) {
					const Velocity next = predict(v, pace | f | s);
					const float error = std::hypot(next.forward - wanted.forward, next.side - wanted.side);
					if (error < best_error - 1) {
						best_error = error;
						best = pace | f | s;
					}
				}
		flags = (flags & ~kMoveFlags) | best;
	}
	sent.push_back(flags);
	if (sent.size() > 64) sent.pop_front();
	return flags;
}
