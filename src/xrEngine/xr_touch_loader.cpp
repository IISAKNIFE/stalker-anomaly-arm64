// Loads the touch controls add-on (Frameworks/libxrtouch.dylib), see xr_touch_controls.h, and keeps the player's render
// scale applied. Both are set in the launcher's Mods screen ("Game settings"); the scale also from the add-on's editor.
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>

#include <cmath>

#include <SDL3/SDL.h>

#include "xr_touch_controls.h"

namespace
{
bool g_tried = false;
xr_touch_update_fn g_update = nullptr;
uint64_t g_next_scale_check = 0;

// NSUserDefaults of the app (the launcher and the add-on write them)
float PrefFloat(const char* key, float fallback)
{
	CFStringRef k = CFStringCreateWithCString(nullptr, key, kCFStringEncodingUTF8);
	CFPropertyListRef v = CFPreferencesCopyAppValue(k, kCFPreferencesCurrentApplication);
	CFRelease(k);
	float out = fallback;
	if (v && CFGetTypeID(v) == CFNumberGetTypeID())
		CFNumberGetValue((CFNumberRef)v, kCFNumberFloatType, &out);
	else if (v && CFGetTypeID(v) == CFBooleanGetTypeID())
		out = CFBooleanGetValue((CFBooleanRef)v) ? 1.f : 0.f;
	if (v)
		CFRelease(v);
	return out;
}

// Once a second: the player's render scale (0 = the graphics profile's own), set again past the profile's lock when the
// profile has put its own back (at start and at a quality change)
void KeepRenderScale()
{
	const uint64_t now = SDL_GetTicksNS();
	if (now < g_next_scale_check)
		return;
	g_next_scale_check = now + 1000000000ull;
	const float want = PrefFloat("anomaly.video.renderScale", 0.f);
	if (want <= 0.f)
		return;
	const float cur = xr_touch::EngineRenderScale();
	if (cur > 0.f && std::fabs(cur - want) > 0.004f)
	{
		SDL_Log("render scale %.3f -> %.3f (player setting)", cur, want);
		xr_touch::EngineSetRenderScale(want);
	}
}

bool HostPushEvent(SDL_Event* e) { return SDL_PushEvent(e); }
uint64_t HostTicks() { return SDL_GetTicksNS(); }
int HostKey(int sc) { return int(SDL_GetKeyFromScancode(SDL_Scancode(sc), SDL_KMOD_NONE, false)); }
void HostLog(const char* msg) { SDL_Log("%s", msg); }

const xr_touch_host g_host = {
	XR_TOUCH_API, HostPushEvent, HostTicks, HostKey, HostLog, xr_touch::EngineRenderScale, xr_touch::EngineSetRenderScale,
};

void Load()
{
	g_tried = true;
	if (PrefFloat("anomaly.addon.touch", 1.f) == 0.f)
	{
		SDL_Log("touch controls: switched off in the launcher");
		return;
	}
	void* lib = dlopen("@executable_path/Frameworks/libxrtouch.dylib", RTLD_NOW | RTLD_LOCAL);
	if (!lib)
	{
		SDL_Log("touch controls: add-on not loaded: %s", dlerror());
		return;
	}
	auto init = (xr_touch_init_fn)dlsym(lib, "xr_touch_init");
	auto update = (xr_touch_update_fn)dlsym(lib, "xr_touch_update");
	if (!init || !update)
	{
		SDL_Log("touch controls: add-on is missing its entry points");
		return;
	}
	const int api = init(&g_host);
	if (api != XR_TOUCH_API)
	{
		SDL_Log("touch controls: add-on API %d, engine wants %d", api, XR_TOUCH_API);
		return;
	}
	g_update = update;
	SDL_Log("touch controls: add-on loaded");
}
} // namespace

void xr_touch::Update(SDL_Window* window, Mode mode)
{
	if (!window)
		return;
	if (mode != ModeHidden)
	{
		KeepRenderScale();
		if (!g_tried)
			Load(); // first frame with something on screen
	}
	if (!g_update)
		return;
	void* ui_window =
		SDL_GetPointerProperty(SDL_GetWindowProperties(window), SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr);
	g_update(ui_window, SDL_GetWindowID(window), int(mode));
}
