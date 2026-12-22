// Included before every C++ file of the engine (see CMakeLists.txt).
// Licensed under the GNU GPL v3 or later; see COPYING.
//
// The engine runs on a thread inside the host, so it must not end the process,
// and its exit handlers must run when that thread ends. Left to the C runtime
// they would run while this library is being unloaded, which is too late.
#pragma once
#include <cstdlib>
#include <thread>
#include "a1_host.h"
#define exit(code) a1host::engine_exit(code)
#define atexit(handler) a1host::engine_atexit(handler)
