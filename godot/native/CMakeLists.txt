cmake_minimum_required(VERSION 3.24)
project(marathon_godot LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

get_filename_component(REPO "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
set(SRC "${REPO}/Source_Files")
set(GODOT_CPP_DIR "${REPO}/../deps/godot-cpp" CACHE PATH "godot-cpp checkout")
set(GODOTCPP_API_VERSION "4.8" CACHE STRING "" FORCE)
set(GODOTCPP_DISABLE_EXCEPTIONS OFF CACHE BOOL "" FORCE)
add_subdirectory("${GODOT_CPP_DIR}" godot-cpp EXCLUDE_FROM_ALL)

find_package(Boost REQUIRED COMPONENTS filesystem iostreams)
find_package(SDL2 CONFIG REQUIRED)
find_package(SDL2_image CONFIG REQUIRED)
find_package(SDL2_ttf CONFIG REQUIRED)
find_package(SndFile CONFIG REQUIRED)
find_package(OpenAL CONFIG REQUIRED)
find_package(PNG REQUIRED)
find_package(ZLIB REQUIRED)
find_package(asio CONFIG REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(ZZIP REQUIRED IMPORTED_TARGET zziplib)

set(DIRS CSeries Files GameWorld Input Lua Misc ModelView Network Network/Metaserver
    RenderMain RenderOther Sound TCPMess Videos XML)
set(ENGINE_SOURCES)
foreach(d IN LISTS DIRS)
  file(GLOB found CONFIGURE_DEPENDS "${SRC}/${d}/*.cpp" "${SRC}/${d}/*.c")
  list(APPEND ENGINE_SOURCES ${found})
endforeach()
# Files the upstream makefiles also build only for other configurations.
list(FILTER ENGINE_SOURCES EXCLUDE REGEX
  "(steamshim_child|thread_priority_sdl_[a-z0-9]+|network_dummy|Rasterizer_Shader|RenderRasterize_Shader)\\.cpp$")
if(WIN32)
  list(APPEND ENGINE_SOURCES "${SRC}/Misc/thread_priority_sdl_win32.cpp")
else()
  list(APPEND ENGINE_SOURCES "${SRC}/Misc/thread_priority_sdl_dummy.cpp")
endif()
list(APPEND ENGINE_SOURCES "${SRC}/shell.cpp" "${SRC}/shell_misc.cpp" "${SRC}/shell_options.cpp"
  "${SRC}/main.cpp" src/a1_host.cpp src/a1_move.cpp src/a1_menu.cpp src/a1_hints.cpp src/a1_hd.cpp
  src/a1_sprites.cpp src/a1_level.cpp src/a1_view.cpp)

add_library(alephone_engine STATIC ${ENGINE_SOURCES})
target_include_directories(alephone_engine PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}/src" "${SRC}")
foreach(d IN LISTS DIRS)
  target_include_directories(alephone_engine PRIVATE "${SRC}/${d}")
endforeach()
target_precompile_headers(alephone_engine PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:${CMAKE_CURRENT_SOURCE_DIR}/src/a1_engine_prefix.h>")
set_source_files_properties(src/a1_host.cpp PROPERTIES SKIP_PRECOMPILE_HEADERS ON)
target_compile_definitions(alephone_engine PUBLIC HAVE_CONFIG_H A1_GODOT SDL_MAIN_HANDLED)
target_link_libraries(alephone_engine PUBLIC Boost::filesystem Boost::iostreams
  $<IF:$<TARGET_EXISTS:SDL2::SDL2-static>,SDL2::SDL2-static,SDL2::SDL2>
  $<IF:$<TARGET_EXISTS:SDL2_image::SDL2_image-static>,SDL2_image::SDL2_image-static,SDL2_image::SDL2_image>
  $<IF:$<TARGET_EXISTS:SDL2_ttf::SDL2_ttf-static>,SDL2_ttf::SDL2_ttf-static,SDL2_ttf::SDL2_ttf>
  SndFile::sndfile OpenAL::OpenAL PNG::PNG ZLIB::ZLIB asio::asio PkgConfig::ZZIP)
if(WIN32)
  target_compile_definitions(alephone_engine PRIVATE __USE_MINGW_ANSI_STDIO=1 _WIN32_WINNT=0x0A00)
  target_link_libraries(alephone_engine PUBLIC ws2_32 wsock32 iphlpapi shlwapi)
endif()

add_library(aleph_one SHARED src/extension.cpp)
target_link_libraries(aleph_one PRIVATE alephone_engine godot::cpp)
if(MINGW)
  target_link_options(aleph_one PRIVATE -static)
  # opus' package ends with -Bdynamic, which would leave the C++ and pthread
  # runtimes as external DLLs. These flags come last on the link line.
  string(APPEND CMAKE_CXX_STANDARD_LIBRARIES " -Wl,-Bstatic")
endif()
if(ANDROID)
  target_link_options(aleph_one PRIVATE "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/exports.map")
  set(OUT "${REPO}/godot/project/bin/android/${ANDROID_ABI}")
else()
  set(OUT "${REPO}/godot/project/bin/windows")
endif()
set_target_properties(aleph_one PROPERTIES PREFIX "lib"
  RUNTIME_OUTPUT_DIRECTORY "${OUT}" LIBRARY_OUTPUT_DIRECTORY "${OUT}")
