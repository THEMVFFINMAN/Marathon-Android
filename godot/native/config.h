/* Build configuration for the Godot port: software renderer, no film export. */
#pragma once
#define HAVE_CONFIG_H 1
#define HAVE_SDL 1
#define HAVE_SDL_IMAGE 1
#define HAVE_SDL_TTF 1
#define HAVE_SNDFILE 1
#define HAVE_OPENAL 1
#define HAVE_ZLIB 1
#define HAVE_ZZIP 1
#define HAVE_PNG 1
#define HAVE_SNPRINTF 1
#define HAVE_VSNPRINTF 1
#define HAVE_UNISTD_H 1
#ifdef __ANDROID__
#define HAVE_PWD_H 1
#define HAVE_SYSCONF 1
#define TARGET_PLATFORM "android"
#else
#define TARGET_PLATFORM "windows"
#endif
#define PACKAGE "AlephOne"
#define VERSION "godot-port"
