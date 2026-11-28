#pragma once
// On-screen touch controls for iPhone (xr_touch_controls.mm), built only when XR_TOUCH_CONTROLS is defined (iOS).
//
// A UIKit view laid over the game's SDL view. The buttons act as a keyboard and mouse: they push SDL key, mouse
// button and relative motion events, so they go through CInput exactly like a hardware keyboard and mouse, and the
// game's own keybinds (default_controls.ltx / user.ltx) decide what they do. A gear button opens an in-game editor:
// drag buttons on a 10 pt grid, resize, hide/show, opacity and look speed. The layout is saved in NSUserDefaults.
//
// Plain C++ header on purpose: the engine's Win32 shim BOOL and Objective-C's BOOL cannot share a translation unit.

struct SDL_Window;

namespace xr_touch
{
enum Mode
{
	ModeHidden,   // no level, or a controller is connected
	ModeGameplay, // full set of buttons; touches no longer reach the SDL view
	ModeMenu,     // a dialog with a cursor is up: only a Back (Esc) button, every other touch goes to the game
};

// Once per frame from CInput (main thread). Installs the overlay on first use.
void Update(SDL_Window* window, Mode mode);
} // namespace xr_touch
