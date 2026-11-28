// Loads the touch controls add-on (Frameworks/libxrtouch.dylib), see xr_touch_controls.h.
#include <dlfcn.h>

#include <SDL3/SDL.h>

#include "xr_touch_controls.h"

namespace
{
bool g_tried = false;
xr_touch_update_fn g_update = nullptr;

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
	if (!g_tried)
	{
		if (mode == ModeHidden)
			return;
		Load();
	}
	if (!g_update)
		return;
	void* ui_window =
		SDL_GetPointerProperty(SDL_GetWindowProperties(window), SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr);
	g_update(ui_window, SDL_GetWindowID(window), int(mode));
}
