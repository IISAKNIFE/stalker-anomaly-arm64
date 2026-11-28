#pragma once
// On-screen touch controls for iPhone, built only when XR_TOUCH_CONTROLS is defined (iOS).
//
// The overlay itself lives in a separate add-on, Frameworks/libxrtouch.dylib (xr_touch_controls.mm, built on any
// machine with an iOS SDK by tools/xrtouch/build.sh), so it can be changed and re-signed into the app without
// rebuilding the engine. The engine side (xr_touch_loader.cpp) only loads it and hands it the few engine and SDL
// functions it needs; SDL is linked statically into the app, so the add-on cannot call it directly.
//
// The overlay is a UIKit view laid over the game's SDL view. The buttons act as a keyboard and mouse: they push SDL
// key, mouse button and relative motion events, so they go through CInput exactly like a hardware keyboard and mouse,
// and the game's own keybinds (default_controls.ltx / user.ltx) decide what they do. A gear button opens an in-game
// editor (layout, opacity, look speed, render scale, fps counter), saved in NSUserDefaults.
//
// Plain C++ header on purpose: the engine's Win32 shim BOOL and Objective-C's BOOL cannot share a translation unit.

#include <cstdint>

struct SDL_Window;
union SDL_Event;

namespace xr_touch
{
enum Mode
{
	ModeHidden,   // a level is precaching, or a controller is being played
	ModeGameplay, // full set of buttons; touches no longer reach the SDL view
	ModeMenu,     // main menu or a dialog with a cursor: every button plus Back (Esc), other touches go to the game
};

// Once per frame from CInput (main thread). Loads the add-on and installs the overlay on first use.
void Update(SDL_Window* window, Mode mode);

// Engine hooks handed to the add-on (xr_input_sdl.cpp): the 3D render scale (r__render_scale, 0 when unknown), set
// past the graphics profile's lock from the editor's Res buttons.
float EngineRenderScale();
void EngineSetRenderScale(float scale);
} // namespace xr_touch

// ---- add-on interface (C ABI, shared by the engine and libxrtouch.dylib) ----------------------------------------
// Bump XR_TOUCH_API when a field is added or changed; the add-on refuses a host with a different version.
#define XR_TOUCH_API 1

extern "C" {
struct xr_touch_host
{
	int api;
	bool (*push_event)(SDL_Event* e);
	uint64_t (*ticks_ns)();
	int (*key_from_scancode)(int scancode); // SDL_Keycode for an SDL_Scancode, no modifiers
	void (*log)(const char* msg);
	float (*render_scale)();
	void (*set_render_scale)(float scale);
};

// Exported by the add-on. init returns XR_TOUCH_API on success. update gets the UIWindow* and SDL window ID.
typedef int (*xr_touch_init_fn)(const xr_touch_host* host);
typedef void (*xr_touch_update_fn)(void* ui_window, uint32_t window_id, int mode);
}
