// On-screen touch controls for iPhone, built as the add-on Frameworks/libxrtouch.dylib (tools/xrtouch/build.sh).
// See xr_touch_controls.h.
//
// Only Apple and SDL headers here (no engine headers): the Win32 shim's BOOL clashes with Objective-C's. SDL is used for
// its types and constants only; every SDL and engine call goes through the host table the engine passes in.

#import <UIKit/UIKit.h>
#include <SDL3/SDL.h>

#include <cstdarg>
#include <cstdio>

#include <algorithm>
#include <cmath>
#include <string>
#include <unordered_map>
#include <vector>

#include "xr_touch_controls.h"

namespace
{
// ---------------------------------------------------------------------------------------------------------------
// What a button does
// ---------------------------------------------------------------------------------------------------------------
enum Kind
{
	KKey,        // key down while held
	KLatch,      // tap: key down, tap again: key up (crouch, walk)
	KMouse,      // mouse button while held; dragging it also looks (fire)
	KMouseLatch, // tap: mouse button down, tap again: up (aim)
	KStick,      // movement stick -> W A S D
	KEdit,       // opens the layout editor
	KMore,       // slides out the row of tucked-away buttons
	KBack,       // Esc, shown while a menu is up (and in the editor)
};

struct Def
{
	const char* id;
	const char* label;
	const char* symbol; // SF Symbol; nil image just means a text-only button
	Kind kind;
	int code;           // SDL_Scancode, or SDL mouse button for KMouse*
	char anchor[3];     // "bl", "br", "tl", "tr", "tc", "bc"
	float x, y, d, h;   // in layout units (see Geo::u); h > 0 = rectangle d x h
};

std::vector<Def> MakeDefs()
{
	std::vector<Def> v;
	auto add = [&](const char* id, const char* label, const char* sym, Kind k, int code, const char* an, float x, float y, float d,
	               float h) {
		Def def{id, label, sym, k, code, {an[0], an[1], 0}, x, y, d, h};
		v.push_back(def);
	};
	// arc of buttons around a centre, angles in degrees, counted from the anchor's edges (same as the layout mockup)
	auto arc = [&](float cx, float cy, float r, float a0, float step, int i) {
		const float t = (a0 + step * i) * float(M_PI) / 180.f;
		return std::pair<float, float>(cx + r * std::cos(t), cy + r * std::sin(t));
	};

	add("stick", "Move", nullptr, KStick, 0, "bl", 25, 27, 36, 0);
	add("fire", "Fire", "flame.fill", KMouse, SDL_BUTTON_LEFT, "br", 17, 22, 20, 0);

	struct Ring { const char* id; const char* label; const char* sym; Kind k; int code; };
	const Ring inner[] = {
		{"aim", "Aim", "scope", KMouseLatch, SDL_BUTTON_RIGHT},
		{"jump", "Jump", "arrow.up", KKey, SDL_SCANCODE_SPACE},
		{"reload", "Reload", "arrow.clockwise", KKey, SDL_SCANCODE_R},
		{"nade", "Nade", "circle.circle.fill", KKey, SDL_SCANCODE_4},
	};
	for (int i = 0; i < 4; ++i)
	{
		auto p = arc(17, 22, 25, 0, 30, i);
		add(inner[i].id, inner[i].label, inner[i].sym, inner[i].k, inner[i].code, "br", p.first, p.second, 12, 0);
	}
	const Ring outer[] = {
		{"crouch", "Crouch", "arrow.down", KLatch, SDL_SCANCODE_LCTRL},
		{"use", "Use", "hand.raised.fill", KKey, SDL_SCANCODE_F},
		{"firemode", "Mode", "list.bullet", KKey, SDL_SCANCODE_0},
	};
	for (int i = 0; i < 3; ++i)
	{
		auto p = arc(17, 22, 44, 8, 24, i);
		add(outer[i].id, outer[i].label, outer[i].sym, outer[i].k, outer[i].code, "br", p.first, p.second, 11, 0);
	}

	const Ring left_row[] = {
		{"walk", "Walk", "tortoise.fill", KLatch, SDL_SCANCODE_X},
		{"sprint", "Sprint", "hare.fill", KKey, SDL_SCANCODE_LSHIFT},
		{"leanL", "Lean L", "arrow.uturn.left", KKey, SDL_SCANCODE_Q},
		{"leanR", "Lean R", "arrow.uturn.right", KKey, SDL_SCANCODE_E},
		{"func", "GL/Scope", "plus.viewfinder", KKey, SDL_SCANCODE_V},
	};
	for (int i = 0; i < 5; ++i)
		add(left_row[i].id, left_row[i].label, left_row[i].sym, left_row[i].k, left_row[i].code, "bl", 8 + i * 13.f, 55, 11, 0);

	const Ring top_left[] = {
		{"inv", "Inv", "bag.fill", KKey, SDL_SCANCODE_I},
		{"pda", "PDA", "map.fill", KKey, SDL_SCANCODE_P},
		{"qsave", "Q-Save", "square.and.arrow.down", KKey, SDL_SCANCODE_F5},
	};
	for (int i = 0; i < 3; ++i)
		add(top_left[i].id, top_left[i].label, top_left[i].sym, top_left[i].k, top_left[i].code, "tl", 6 + i * 12.5f, 7, 10, 0);

	const Ring top_right[] = {
		{"menu", "Menu", "line.3.horizontal", KKey, SDL_SCANCODE_ESCAPE},
		{"edit", "Edit", "gearshape.fill", KEdit, 0},
		{"nv", "NVG", "eye.fill", KKey, SDL_SCANCODE_N},
		{"torch", "Light", "flashlight.on.fill", KKey, SDL_SCANCODE_L},
	};
	for (int i = 0; i < 4; ++i)
		add(top_right[i].id, top_right[i].label, top_right[i].sym, top_right[i].k, top_right[i].code, "tr", 6 + i * 12.5f, 7, 10, 0);
	add("more", "More", "ellipsis", KMore, 0, "tr", 6 + 4 * 12.5f, 7, 10, 0);

	const Ring quick[] = {
		{"q1", "Quick 1", "cross.case.fill", KKey, SDL_SCANCODE_F1},
		{"q2", "Quick 2", "bandage.fill", KKey, SDL_SCANCODE_F2},
		{"q3", "Quick 3", "fork.knife", KKey, SDL_SCANCODE_F3},
		{"q4", "Quick 4", "pills.fill", KKey, SDL_SCANCODE_F4},
	};
	for (int i = 0; i < 4; ++i)
		add(quick[i].id, quick[i].label, quick[i].sym, quick[i].k, quick[i].code, "tc", -1.5f * 12.5f + i * 12.5f, 19, 10, 0);

	const Ring weapons[] = {
		{"w1", "Knife", nullptr, KKey, SDL_SCANCODE_1},
		{"w2", "Pistol", nullptr, KKey, SDL_SCANCODE_2},
		{"w3", "Rifle", nullptr, KKey, SDL_SCANCODE_3},
		{"w5", "Binoc", nullptr, KKey, SDL_SCANCODE_5},
		{"w6", "Bolt", nullptr, KKey, SDL_SCANCODE_6},
		{"det", "Detector", nullptr, KKey, SDL_SCANCODE_O},
	};
	for (int i = 0; i < 6; ++i)
		add(weapons[i].id, weapons[i].label, weapons[i].sym, weapons[i].k, weapons[i].code, "bc", -2.5f * 11.f + i * 11.f, 6, 9, 7);

	add("back", "Back", "chevron.backward", KBack, SDL_SCANCODE_ESCAPE, "tl", 6, 20, 10, 0); // under Inv: menus show every button
	return v;
}

// ---------------------------------------------------------------------------------------------------------------
// Events into SDL (thread-safe; CInput reads them like a hardware keyboard and mouse)
// ---------------------------------------------------------------------------------------------------------------
const xr_touch_host* g_host = nullptr;

void Log(const char* fmt, ...)
{
	char buf[512];
	va_list args;
	va_start(args, fmt);
	vsnprintf(buf, sizeof(buf), fmt, args);
	va_end(args);
	g_host->log(buf);
}

SDL_WindowID g_window_id = 0;
constexpr SDL_MouseID kTouchMouse = 7; // any id that is not SDL_TOUCH_MOUSEID / SDL_PEN_MOUSEID: CInput ignores those in the world
int g_key_count[SDL_SCANCODE_COUNT] = {};
int g_mouse_count[8] = {};

void PushKey(int sc, bool down)
{
	if (sc <= 0 || sc >= SDL_SCANCODE_COUNT)
		return;
	int& n = g_key_count[sc];
	const bool was = n > 0;
	n = std::max(0, n + (down ? 1 : -1));
	if (was == (n > 0))
		return;
	SDL_Event e;
	SDL_zero(e);
	e.type = down ? SDL_EVENT_KEY_DOWN : SDL_EVENT_KEY_UP;
	e.key.timestamp = g_host->ticks_ns();
	e.key.windowID = g_window_id;
	e.key.scancode = SDL_Scancode(sc);
	e.key.key = SDL_Keycode(g_host->key_from_scancode(sc));
	e.key.down = down;
	e.key.repeat = false;
	g_host->push_event(&e);
}

void PushMouse(int button, bool down)
{
	if (button <= 0 || button >= 8)
		return;
	int& n = g_mouse_count[button];
	const bool was = n > 0;
	n = std::max(0, n + (down ? 1 : -1));
	if (was == (n > 0))
		return;
	SDL_Event e;
	SDL_zero(e);
	e.type = down ? SDL_EVENT_MOUSE_BUTTON_DOWN : SDL_EVENT_MOUSE_BUTTON_UP;
	e.button.timestamp = g_host->ticks_ns();
	e.button.windowID = g_window_id;
	e.button.which = kTouchMouse;
	e.button.button = Uint8(button);
	e.button.down = down;
	e.button.clicks = 1;
	g_host->push_event(&e);
}

void PushLook(float dx, float dy)
{
	if (dx == 0.f && dy == 0.f)
		return;
	SDL_Event e;
	SDL_zero(e);
	e.type = SDL_EVENT_MOUSE_MOTION;
	e.motion.timestamp = g_host->ticks_ns();
	e.motion.windowID = g_window_id;
	e.motion.which = kTouchMouse;
	e.motion.xrel = dx;
	e.motion.yrel = dy;
	g_host->push_event(&e);
}

void ReleaseEverything()
{
	for (int sc = 0; sc < SDL_SCANCODE_COUNT; ++sc)
		while (g_key_count[sc] > 0)
			PushKey(sc, false);
	for (int b = 0; b < 8; ++b)
		while (g_mouse_count[b] > 0)
			PushMouse(b, false);
}

constexpr CGFloat kGrid = 10.f;
constexpr float kLookCountsPerPoint = 4.f; // at look speed 1.0
NSString* const kLayoutKey = @"anomaly.touch.layout.v1";
NSString* const kOpacityKey = @"anomaly.touch.opacity";
NSString* const kLookKey = @"anomaly.touch.look";
NSString* const kMoreMenuKey = @"anomaly.touch.moreMenu";
NSString* const kRenderScaleKey = @"anomaly.video.renderScale"; // 0 or missing = the graphics profile's own
NSString* const kFpsKey = @"anomaly.video.fps";
constexpr float kScaleMin = 0.35f, kScaleMax = 1.0f, kScaleStep = 0.05f; // r__render_scale's range in this build

struct Geo
{
	CGFloat W = 0, H = 0, sT = 0, sR = 0, sB = 0, sL = 0, aw = 1, ah = 1, u = 1;
};

CGFloat R10(CGFloat v) { return std::max<CGFloat>(30.f, std::round(v / kGrid) * kGrid); }
CGFloat Snap(CGFloat v, CGFloat origin) { return origin + std::round((v - origin) / kGrid) * kGrid; }

struct Item
{
	Def def;
	CGFloat fx = .5f, fy = .5f; // centre, as a fraction of the safe area
	CGFloat d = 40, h = 0;      // size in points; h > 0 = rectangle
	bool inMore = false;   // tucked into the More row instead of sitting on screen
	int order = 0;         // place in the More row
	bool dragging = false; // editor: follows the finger even while in More
	bool latched = false;
	UIView* view = nil;
	UIImageView* icon = nil;
	UILabel* label = nil;
	UIView* knob = nil; // stick only
	int presses = 0;    // touches holding it
};

struct Track
{
	int item = -1; // index into items, -1 = look area
	CGPoint last = CGPointZero;
	CGPoint grab = CGPointZero; // editor: finger offset from the item's centre
	bool moved = false;
};
} // namespace

// ---------------------------------------------------------------------------------------------------------------
// The overlay
// ---------------------------------------------------------------------------------------------------------------
@interface XRTouchOverlay : UIView
@property(nonatomic) int mode;
@property(nonatomic) BOOL editing;
- (void)releaseAll;
- (void)attachFpsTo:(UIView*)host;
- (void)keepOnTop;
- (void)tick;
@end

@implementation XRTouchOverlay
{
	std::vector<Item> _items;
	std::unordered_map<void*, Track> _tracks;
	Geo _geo;
	CGSize _laidOutFor;
	UIEdgeInsets _laidOutInsets;
	int _selected;
	bool _moreOpen;
	bool _moreMenu; // More style: false = row next to the button, true = grid menu in the middle
	UIView* _morePanel;
	UIButton* _moreStyleButton;
	float _opacity;
	float _look;
	UIView* _dim;
	CAShapeLayer* _grid;
	UIStackView* _toolbar;
	UILabel* _status;
	bool _stickKeys[4]; // W S A D
	// video: render scale and the fps counter
	float _scale;        // the player's r__render_scale, 0 = the profile's
	float _profileScale; // what the profile set (first value seen)
	double _nextScaleCheck;
	bool _showFps;
	UILabel* _fpsLabel;
	UIButton* _fpsButton;
	UIButton* _resAutoButton;
	int _frames;
	double _fpsStart;
	float _fpsValue;
}

- (instancetype)initWithFrame:(CGRect)frame
{
	if ((self = [super initWithFrame:frame]))
	{
		self.multipleTouchEnabled = YES;
		self.backgroundColor = UIColor.clearColor;
		self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		_mode = xr_touch::ModeHidden;
		_selected = -1;
		_moreOpen = false;
		NSUserDefaults* ud = NSUserDefaults.standardUserDefaults;
		_opacity = [ud objectForKey:kOpacityKey] ? [ud floatForKey:kOpacityKey] : 0.6f;
		_look = [ud objectForKey:kLookKey] ? [ud floatForKey:kLookKey] : 1.0f;
		_moreMenu = [ud boolForKey:kMoreMenuKey];
		_scale = [ud floatForKey:kRenderScaleKey];
		if (_scale > 0)
			_scale = std::min(kScaleMax, std::max(kScaleMin, _scale));
		_profileScale = 0;
		_nextScaleCheck = 0;
		_showFps = [ud boolForKey:kFpsKey];
		_frames = 0;
		_fpsStart = 0;
		_fpsValue = 0;
		_fpsLabel = [[UILabel alloc] initWithFrame:CGRectZero];
		_fpsLabel.textColor = UIColor.whiteColor;
		_fpsLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
		_fpsLabel.textAlignment = NSTextAlignmentCenter;
		_fpsLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
		_fpsLabel.layer.cornerRadius = 5;
		_fpsLabel.clipsToBounds = YES;
		_fpsLabel.userInteractionEnabled = NO;
		_fpsLabel.hidden = !_showFps;
		for (bool& k : _stickKeys)
			k = false;

		_dim = [[UIView alloc] initWithFrame:self.bounds];
		_dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		_dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
		_dim.userInteractionEnabled = NO;
		_dim.hidden = YES;
		[self addSubview:_dim];
		_grid = [CAShapeLayer layer];
		_grid.strokeColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
		_grid.lineWidth = 0.5;
		[_dim.layer addSublayer:_grid];
		_morePanel = [[UIView alloc] initWithFrame:CGRectZero];
		_morePanel.userInteractionEnabled = NO;
		_morePanel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
		_morePanel.layer.cornerRadius = 12;
		_morePanel.hidden = YES;
		[self addSubview:_morePanel];

		for (const Def& def : MakeDefs())
		{
			Item it;
			it.def = def;
			_items.push_back(it);
		}
		[self makeItemViews];
		[self makeToolbar];
		self.hidden = YES;
	}
	return self;
}

// ---- geometry ----
- (Geo)currentGeo
{
	Geo g;
	g.W = self.bounds.size.width;
	g.H = self.bounds.size.height;
	UIEdgeInsets in = self.safeAreaInsets;
	g.sT = in.top;
	g.sR = in.right;
	g.sB = in.bottom;
	g.sL = in.left;
	g.aw = std::max<CGFloat>(1, g.W - g.sL - g.sR);
	g.ah = std::max<CGFloat>(1, g.H - g.sT - g.sB);
	g.u = std::min(g.ah / 95.f, g.aw / 190.f);
	return g;
}

- (void)applyDefaultTo:(Item&)it geo:(const Geo&)g
{
	const Def& d = it.def;
	const CGFloat u = g.u;
	const CGFloat cx = d.anchor[1] == 'l' ? g.sL + d.x * u : d.anchor[1] == 'r' ? g.W - g.sR - d.x * u : g.W / 2 + d.x * u;
	const CGFloat cy = d.anchor[0] == 't' ? g.sT + d.y * u : g.H - g.sB - d.y * u;
	it.fx = (cx - g.sL) / g.aw;
	it.fy = (cy - g.sT) / g.ah;
	it.d = R10(d.d * u);
	it.h = d.h > 0 ? R10(d.h * u) : 0;
	it.inMore = false;
}

- (void)loadLayout
{
	NSDictionary* saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:kLayoutKey];
	for (size_t i = 0; i < _items.size(); ++i)
	{
		Item& it = _items[i];
		[self applyDefaultTo:it geo:_geo];
		it.order = int(i);
		NSArray* a = saved[@(it.def.id)];
		if ([a isKindOfClass:NSArray.class] && a.count >= 5)
		{
			it.fx = [a[0] doubleValue];
			it.fy = [a[1] doubleValue];
			it.d = std::max(30.0, [a[2] doubleValue]);
			it.h = [a[3] doubleValue];
			it.inMore = [a[4] boolValue] && [self canTuck:it];
			if (a.count >= 6)
				it.order = [a[5] intValue];
		}
	}
}

- (BOOL)canTuck:(const Item&)it
{
	return it.def.kind != KStick && it.def.kind != KEdit && it.def.kind != KMore && it.def.kind != KBack;
}

- (int)moreIndex
{
	for (size_t i = 0; i < _items.size(); ++i)
		if (_items[i].def.kind == KMore)
			return int(i);
	return -1;
}

// Items in the More row, in row order.
- (std::vector<int>)moreList
{
	std::vector<int> v;
	for (size_t i = 0; i < _items.size(); ++i)
		if (_items[i].inMore)
			v.push_back(int(i));
	std::stable_sort(v.begin(), v.end(), [&](int a, int b) { return _items[a].order < _items[b].order; });
	return v;
}

// Slot k of the More row: slides out from the More button toward the middle of the screen, wrapping into more lines.
- (CGRect)moreSlot:(int)k
{
	const int mi = [self moreIndex];
	if (mi < 0)
		return CGRectZero;
	const Geo& g = _geo;
	if (_moreMenu)
	{
		// a grid in the middle of the screen
		const int n = std::max(1, int([self moreList].size()));
		const int cols = std::min(n, 6), rows = (n + cols - 1) / cols;
		const CGFloat cell = 60, gap = 10;
		const CGFloat w = cols * cell + (cols - 1) * gap, h = rows * cell + (rows - 1) * gap;
		const CGFloat x0 = g.sL + (g.aw - w) / 2, y0 = g.sT + (g.ah - h) / 2;
		return CGRectMake(x0 + (k % cols) * (cell + gap), y0 + (k / cols) * (cell + gap), cell, cell);
	}
	const CGRect m = [self frameFor:_items[mi]];
	const CGFloat cell = 50, gap = 6;
	const bool left = CGRectGetMidX(m) > g.W / 2;
	const CGFloat avail = left ? CGRectGetMinX(m) - g.sL - gap : g.W - g.sR - CGRectGetMaxX(m) - gap;
	const int per_line = std::max(1, int((avail + gap) / (cell + gap)));
	const int col = k % per_line, line = k / per_line;
	const CGFloat x = left ? CGRectGetMinX(m) - gap - (col + 1) * cell - col * gap : CGRectGetMaxX(m) + gap + col * (cell + gap);
	const CGFloat down = CGRectGetMidY(m) < g.H / 2 ? 1 : -1;
	const CGFloat y = CGRectGetMidY(m) - cell / 2 + down * line * (cell + gap);
	return CGRectMake(x, y, cell, cell);
}

- (void)renumberMore:(std::vector<int>)list
{
	for (size_t k = 0; k < list.size(); ++k)
		_items[list[k]].order = int(k);
}

- (void)saveLayout
{
	NSMutableDictionary* out = [NSMutableDictionary dictionary];
	for (const Item& it : _items)
		out[@(it.def.id)] = @[ @(it.fx), @(it.fy), @(it.d), @(it.h), @(it.inMore), @(it.order) ];
	NSUserDefaults* ud = NSUserDefaults.standardUserDefaults;
	[ud setObject:out forKey:kLayoutKey];
	[ud setFloat:_opacity forKey:kOpacityKey];
	[ud setFloat:_look forKey:kLookKey];
	[ud setBool:_moreMenu forKey:kMoreMenuKey];
}

// Snapped frame of an item: its top-left corner on the 10 pt grid that starts at the safe area's corner, kept on screen.
- (CGRect)frameFor:(const Item&)it
{
	if (it.inMore && !it.dragging)
	{
		const std::vector<int> list = [self moreList];
		for (size_t k = 0; k < list.size(); ++k)
			if (&_items[list[k]] == &it)
				return [self moreSlot:int(k)];
	}
	const Geo& g = _geo;
	const CGFloat w = it.d, h = it.h > 0 ? it.h : it.d;
	CGFloat l = Snap(g.sL + it.fx * g.aw - w / 2, g.sL);
	CGFloat t = Snap(g.sT + it.fy * g.ah - h / 2, g.sT);
	l = std::max(g.sL, std::min(g.W - g.sR - w, l));
	t = std::max(g.sT, std::min(g.H - g.sB - h, t));
	return CGRectMake(l, t, w, h);
}

// ---- views ----
- (void)makeItemViews
{
	for (Item& it : _items)
	{
		UIView* v = [[UIView alloc] initWithFrame:CGRectZero];
		v.userInteractionEnabled = NO;
		v.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.55].CGColor;
		v.layer.borderWidth = 1.5;
		if (it.def.symbol)
		{
			UIImage* img = [UIImage systemImageNamed:@(it.def.symbol)];
			if (img)
			{
				it.icon = [[UIImageView alloc] initWithImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
				it.icon.tintColor = UIColor.whiteColor;
				it.icon.contentMode = UIViewContentModeScaleAspectFit;
				[v addSubview:it.icon];
			}
		}
		it.label = [[UILabel alloc] initWithFrame:CGRectZero];
		it.label.text = @(it.def.label);
		it.label.textColor = UIColor.whiteColor;
		it.label.textAlignment = NSTextAlignmentCenter;
		it.label.adjustsFontSizeToFitWidth = YES;
		it.label.minimumScaleFactor = 0.5;
		[v addSubview:it.label];
		if (it.def.kind == KStick)
		{
			it.knob = [[UIView alloc] initWithFrame:CGRectZero];
			it.knob.userInteractionEnabled = NO;
			it.knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
			it.knob.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.7].CGColor;
			it.knob.layer.borderWidth = 1.5;
			[v addSubview:it.knob];
			it.label.hidden = YES;
		}
		it.view = v;
		[self addSubview:v];
	}
}

- (void)styleItem:(Item&)it
{
	UIView* v = it.view;
	const CGRect f = [self frameFor:it];
	v.frame = f;
	const CGFloat m = std::min(f.size.width, f.size.height);
	v.layer.cornerRadius = it.h > 0 ? 8 : m / 2;
	const bool lit = it.presses > 0 || it.latched || (it.def.kind == KMore && _moreOpen) ||
	                 (self.editing && _selected >= 0 && &_items[_selected] == &it);
	v.backgroundColor = [UIColor colorWithWhite:1 alpha:lit ? 0.38 : 0.10];
	v.layer.borderColor = (self.editing && _selected >= 0 && &_items[_selected] == &it) ? [UIColor colorWithRed:0.3 green:0.9 blue:1 alpha:1].CGColor
	                                                                                       : [UIColor colorWithWhite:1 alpha:0.55].CGColor;
	const bool show_label = !it.icon || m >= 54 || it.h > 0;
	if (it.icon)
	{
		const CGFloat s = m * (show_label ? 0.40 : 0.52);
		it.icon.frame = CGRectMake((f.size.width - s) / 2, show_label ? f.size.height * 0.16 : (f.size.height - s) / 2, s, s);
	}
	if (it.def.kind != KStick)
	{
		it.label.hidden = !show_label;
		const CGFloat fs = std::max<CGFloat>(8, m * (it.icon ? 0.17 : 0.30));
		it.label.font = [UIFont systemFontOfSize:fs weight:UIFontWeightSemibold];
		if (it.icon)
			it.label.frame = CGRectMake(2, f.size.height * 0.62, f.size.width - 4, fs * 1.3);
		else
			it.label.frame = CGRectMake(3, 0, f.size.width - 6, f.size.height);
	}
	if (it.knob && it.presses == 0)
	{
		const CGFloat k = f.size.width * 0.42;
		it.knob.frame = CGRectMake((f.size.width - k) / 2, (f.size.height - k) / 2, k, k);
		it.knob.layer.cornerRadius = k / 2;
	}
	v.alpha = self.editing ? std::max(_opacity, 0.85f) : _opacity;
}

- (BOOL)itemVisible:(const Item&)it
{
	if (it.def.kind == KBack)
		return self.mode == xr_touch::ModeMenu || self.editing;
	if (it.inMore)
		return self.editing || _moreOpen;
	if (it.def.kind == KMore && !self.editing)
		return ![self moreList].empty();
	return YES;
}

- (void)refreshAll
{
	for (Item& it : _items)
	{
		it.view.hidden = ![self itemVisible:it];
		[self styleItem:it];
	}
	// dark backing behind the More row / menu
	const std::vector<int> list = [self moreList];
	CGRect r = CGRectNull;
	for (size_t k = 0; k < list.size(); ++k)
		r = CGRectUnion(r, [self moreSlot:int(k)]);
	const bool open = !list.empty() && (self.editing || _moreOpen);
	_morePanel.hidden = !open;
	if (open)
	{
		_morePanel.frame = CGRectInset(r, -8, -8);
		[self insertSubview:_morePanel aboveSubview:_dim];
	}
}

- (void)layoutSubviews
{
	[super layoutSubviews];
	const UIEdgeInsets in = self.safeAreaInsets;
	if (!CGSizeEqualToSize(_laidOutFor, self.bounds.size) || !UIEdgeInsetsEqualToEdgeInsets(_laidOutInsets, in))
	{
		_laidOutFor = self.bounds.size;
		_laidOutInsets = in;
		_geo = [self currentGeo];
		[self loadLayout];
		[self drawGrid];
	}
	[self refreshAll];
	[self layoutToolbar];
}

- (void)drawGrid
{
	_grid.frame = self.bounds;
	UIBezierPath* p = [UIBezierPath bezierPath];
	for (CGFloat x = _geo.sL; x <= _geo.W - _geo.sR + 0.5; x += kGrid)
	{
		[p moveToPoint:CGPointMake(x, _geo.sT)];
		[p addLineToPoint:CGPointMake(x, _geo.H - _geo.sB)];
	}
	for (CGFloat y = _geo.sT; y <= _geo.H - _geo.sB + 0.5; y += kGrid)
	{
		[p moveToPoint:CGPointMake(_geo.sL, y)];
		[p addLineToPoint:CGPointMake(_geo.W - _geo.sR, y)];
	}
	_grid.path = p.CGPath;
}

// ---- editor toolbar ----
- (UIButton*)toolButton:(NSString*)title action:(SEL)action
{
	UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
	[b setTitle:title forState:UIControlStateNormal];
	[b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
	b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
	b.titleLabel.adjustsFontSizeToFitWidth = YES;
	b.titleLabel.minimumScaleFactor = 0.7;
	b.backgroundColor = [UIColor colorWithWhite:0.15 alpha:0.92];
	b.layer.cornerRadius = 8;
	b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.35].CGColor;
	b.layer.borderWidth = 1;
	b.contentEdgeInsets = UIEdgeInsetsMake(6, 5, 6, 5);
	[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return b;
}

- (void)makeToolbar
{
	NSArray* buttons = @[
		[self toolButton:@"Size −" action:@selector(sizeDown)], [self toolButton:@"Size +" action:@selector(sizeUp)],
		[self toolButton:@"To More" action:@selector(tuckSelected)],
		(_moreStyleButton = [self toolButton:@"More: Row" action:@selector(toggleMoreStyle)]),
		[self toolButton:@"Fade −" action:@selector(fadeDown)], [self toolButton:@"Fade +" action:@selector(fadeUp)],
		[self toolButton:@"Look −" action:@selector(lookDown)], [self toolButton:@"Look +" action:@selector(lookUp)],
		[self toolButton:@"Reset btn" action:@selector(resetSelected)], [self toolButton:@"Reset all" action:@selector(resetLayout)],
		[self toolButton:@"Done" action:@selector(endEditing)],
	];
	UIStackView* row1 = [[UIStackView alloc] initWithArrangedSubviews:buttons];
	row1.axis = UILayoutConstraintAxisHorizontal;
	row1.spacing = 5;
	row1.distribution = UIStackViewDistributionFillProportionally;
	NSArray* video = @[
		[self toolButton:@"Res −" action:@selector(resDown)], [self toolButton:@"Res +" action:@selector(resUp)],
		(_resAutoButton = [self toolButton:@"Res: Auto" action:@selector(resAuto)]),
		(_fpsButton = [self toolButton:@"FPS: Off" action:@selector(toggleFps)]),
	];
	UIStackView* row2 = [[UIStackView alloc] initWithArrangedSubviews:video];
	row2.axis = UILayoutConstraintAxisHorizontal;
	row2.spacing = 5;
	row2.distribution = UIStackViewDistributionFillProportionally;
	_toolbar = [[UIStackView alloc] initWithArrangedSubviews:@[ row1, row2 ]];
	_toolbar.axis = UILayoutConstraintAxisVertical;
	_toolbar.alignment = UIStackViewAlignmentCenter;
	_toolbar.spacing = 5;
	_toolbar.hidden = YES;
	[self addSubview:_toolbar];

	_status = [[UILabel alloc] initWithFrame:CGRectZero];
	_status.textColor = UIColor.whiteColor;
	_status.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
	_status.textAlignment = NSTextAlignmentCenter;
	_status.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
	_status.layer.cornerRadius = 6;
	_status.clipsToBounds = YES;
	_status.hidden = YES;
	[self addSubview:_status];
}

- (void)layoutToolbar
{
	_toolbar.hidden = !self.editing;
	_status.hidden = !self.editing;
	_dim.hidden = !self.editing;
	if (!self.editing)
		return;
	[_moreStyleButton setTitle:_moreMenu ? @"More: Menu" : @"More: Row" forState:UIControlStateNormal];
	[_fpsButton setTitle:_showFps ? @"FPS: On" : @"FPS: Off" forState:UIControlStateNormal];
	_resAutoButton.alpha = _scale > 0 ? 1.0 : 0.5;
	const CGSize fit = [_toolbar systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
	const CGFloat w = std::min(fit.width, _geo.aw);
	_toolbar.frame = CGRectMake(_geo.sL + (_geo.aw - w) / 2, _geo.sT + 4, w, fit.height);
	NSString* sel = _selected >= 0 ? [NSString stringWithFormat:@"Selected: %s", _items[_selected].def.label] : @"Drag to move · drop on More to tuck away · drag out of the row to bring back";
	const float scale = [self shownScale];
	const CGFloat px = self.window.screen ? self.window.screen.nativeScale : UIScreen.mainScreen.nativeScale;
	NSString* res = scale > 0 ? [NSString stringWithFormat:@"Render %d%% (%dx%d)%s", int(std::lround(scale * 100)), int(_geo.W * px * scale),
	                                                       int(_geo.H * px * scale), _scale > 0 ? "" : " auto"]
	                          : @"Render auto";
	_status.text = [NSString stringWithFormat:@"  %@   ·   Opacity %d%%   ·   Look %.2fx   ·   %@  ", sel, int(std::lround(_opacity * 100)), _look, res];
	[_status sizeToFit];
	CGRect sf = _status.frame;
	sf.size.height += 6;
	sf.origin = CGPointMake(_geo.sL + (_geo.aw - sf.size.width) / 2, CGRectGetMaxY(_toolbar.frame) + 6);
	_status.frame = sf;
	[self bringSubviewToFront:_toolbar];
	[self bringSubviewToFront:_status];
}

- (void)changed
{
	[self saveLayout];
	[self setNeedsLayout];
}

- (void)sizeDown
{
	if (_selected < 0)
		return;
	Item& it = _items[_selected];
	if (it.h > 0)
		it.h = std::max<CGFloat>(30, it.h - kGrid);
	it.d = std::max<CGFloat>(30, it.d - kGrid);
	[self changed];
}

- (void)sizeUp
{
	if (_selected < 0)
		return;
	Item& it = _items[_selected];
	if (it.h > 0)
		it.h = std::min<CGFloat>(200, it.h + kGrid);
	it.d = std::min<CGFloat>(it.def.kind == KStick ? 300 : 200, it.d + kGrid);
	[self changed];
}

- (void)tuck:(int)index
{
	if (index < 0 || ![self canTuck:_items[index]] || _items[index].inMore)
		return; // the stick, the gear and More always stay on screen
	std::vector<int> list = [self moreList];
	list.push_back(index);
	_items[index].inMore = true;
	[self renumberMore:list];
}

- (void)toggleMoreStyle
{
	_moreMenu = !_moreMenu;
	[self changed];
}

- (void)tuckSelected
{
	[self tuck:_selected];
	[self changed];
}

// Selected button back to its starting spot and size (out of More too).
- (void)resetSelected
{
	if (_selected < 0)
		return;
	[self applyDefaultTo:_items[_selected] geo:_geo];
	[self renumberMore:[self moreList]];
	[self changed];
}

- (void)fadeDown { _opacity = std::max(0.1f, _opacity - 0.1f); [self changed]; }
- (void)fadeUp { _opacity = std::min(1.0f, _opacity + 0.1f); [self changed]; }
- (void)lookDown { _look = std::max(0.25f, _look - 0.25f); [self changed]; }
- (void)lookUp { _look = std::min(5.0f, _look + 0.25f); [self changed]; }

// ---- video ----
- (float)shownScale
{
	if (_scale > 0)
		return _scale;
	const float cur = g_host->render_scale();
	return cur > 0 ? cur : _profileScale;
}

- (void)setScale:(float)scale
{
	_scale = scale;
	[NSUserDefaults.standardUserDefaults setFloat:_scale forKey:kRenderScaleKey];
	_nextScaleCheck = 0; // applied on the next frame, from the engine's input update like a menu option
	[self setNeedsLayout];
}

- (void)resDown
{
	const float base = [self shownScale] > 0 ? [self shownScale] : 0.5f;
	[self setScale:std::max(kScaleMin, std::round((base - kScaleStep) * 20.f) / 20.f)];
}

- (void)resUp
{
	const float base = [self shownScale] > 0 ? [self shownScale] : 0.5f;
	[self setScale:std::min(kScaleMax, std::round((base + kScaleStep) * 20.f) / 20.f)];
}

- (void)resAuto
{
	[self setScale:0];
	if (_profileScale > 0)
		g_host->set_render_scale(_profileScale);
}

- (void)toggleFps
{
	_showFps = !_showFps;
	[NSUserDefaults.standardUserDefaults setBool:_showFps forKey:kFpsKey];
	_fpsLabel.hidden = !_showFps;
	[self updateFpsLabel];
	[self setNeedsLayout];
}

- (void)attachFpsTo:(UIView*)host
{
	[host addSubview:_fpsLabel];
	[self updateFpsLabel];
}

- (void)updateFpsLabel
{
	if (!_showFps)
		return;
	_fpsLabel.text = [NSString stringWithFormat:@"%d fps", int(std::lround(_fpsValue))];
	[_fpsLabel sizeToFit];
	UIView* host = _fpsLabel.superview;
	const UIEdgeInsets in = host ? host.safeAreaInsets : UIEdgeInsetsZero;
	CGRect f = _fpsLabel.frame;
	f.size.width += 10;
	f.size.height += 4;
	f.origin = CGPointMake(in.left + 6, in.top + 4);
	_fpsLabel.frame = f;
}

// SDL may add its Metal view after us: the overlay on top, the fps counter above it
- (void)keepOnTop
{
	UIView* host = self.superview;
	if (!host)
		return;
	NSArray* sv = host.subviews;
	if (sv.count >= 2 && sv.lastObject == _fpsLabel && sv[sv.count - 2] == self)
		return;
	[host bringSubviewToFront:self];
	[host bringSubviewToFront:_fpsLabel];
}

// Once per frame (xr_touch::Update): counts frames for the fps counter, keeps the player's render scale applied (the profile
// sets its own again at start and at a quality/performance change).
- (void)tick
{
	const double now = CACurrentMediaTime();
	++_frames;
	if (_fpsStart == 0)
		_fpsStart = now;
	else if (now - _fpsStart >= 0.5)
	{
		_fpsValue = float(_frames / (now - _fpsStart));
		_frames = 0;
		_fpsStart = now;
		[self updateFpsLabel];
	}
	if (now < _nextScaleCheck || _mode == xr_touch::ModeHidden)
		return;
	_nextScaleCheck = now + 1.0;
	const float cur = g_host->render_scale();
	if (cur <= 0)
		return;
	if (_profileScale == 0)
		_profileScale = cur;
	if (_scale > 0 && std::fabs(cur - _scale) > 0.004f)
	{
		Log("touch controls: render scale %.3f -> %.3f", cur, _scale);
		g_host->set_render_scale(_scale);
		[self setNeedsLayout];
	}
}

- (void)resetLayout
{
	UIAlertController* ac = [UIAlertController alertControllerWithTitle:@"Reset layout?" message:@"All buttons go back to where they started."
	                                                     preferredStyle:UIAlertControllerStyleAlert];
	__weak XRTouchOverlay* weak = self;
	[ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[ac addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction*) {
		[weak doReset];
	}]];
	[self.window.rootViewController presentViewController:ac animated:YES completion:nil];
}

- (void)doReset
{
	for (Item& it : _items)
		[self applyDefaultTo:it geo:_geo];
	_moreOpen = false;
	_opacity = 0.6f;
	_look = 1.0f;
	_selected = -1;
	[self changed];
}

- (void)beginEditing
{
	if (self.editing)
		return;
	[self releaseAll];
	self.editing = YES;
	_selected = -1;
	PushKey(SDL_SCANCODE_PAUSE, true); // pause the game while editing
	PushKey(SDL_SCANCODE_PAUSE, false);
	[self setNeedsLayout];
}

- (void)endEditing
{
	if (!self.editing)
		return;
	self.editing = NO;
	_selected = -1;
	_tracks.clear();
	[self saveLayout];
	PushKey(SDL_SCANCODE_PAUSE, true); // unpause
	PushKey(SDL_SCANCODE_PAUSE, false);
	[self setNeedsLayout];
}

// ---- mode ----
- (void)setMode:(int)mode
{
	if (mode == _mode)
		return;
	if (self.editing && mode == xr_touch::ModeHidden)
	{
		self.editing = NO;
		_selected = -1;
		[self saveLayout];
	}
	Log("touch controls: mode %d -> %d", _mode, mode);
	_mode = mode;
	[self releaseAll];
	self.hidden = mode == xr_touch::ModeHidden;
	[self setNeedsLayout];
}

- (void)releaseAll
{
	for (Item& it : _items)
	{
		it.presses = 0;
		it.latched = false;
	}
	for (bool& k : _stickKeys)
		k = false;
	_tracks.clear();
	ReleaseEverything();
	[self setNeedsLayout];
}

// ---- touches ----
- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event
{
	if (self.hidden || self.mode == xr_touch::ModeHidden)
		return nil;
	UIView* v = [super hitTest:point withEvent:event];
	if (self.mode == xr_touch::ModeMenu && !self.editing)
	{
		// the buttons belong to us; touches off them go to the game's own touch handling (the menu cursor)
		return [self itemAt:point] >= 0 ? self : nil;
	}
	return v;
}

- (int)itemAt:(CGPoint)p
{
	int best = -1;
	CGFloat best_dist = 1e9;
	for (size_t i = 0; i < _items.size(); ++i)
	{
		const Item& it = _items[i];
		if (it.view.hidden)
			continue;
		const CGRect f = it.view.frame;
		const CGFloat slop = it.def.kind == KStick ? f.size.width * 0.35 : 6;
		if (!CGRectContainsPoint(CGRectInset(f, -slop, -slop), p))
			continue;
		const CGFloat dx = p.x - CGRectGetMidX(f), dy = p.y - CGRectGetMidY(f);
		const CGFloat dist = dx * dx + dy * dy;
		if (dist < best_dist)
		{
			best_dist = dist;
			best = int(i);
		}
	}
	return best;
}

- (void)updateStick:(Item&)it at:(CGPoint)p
{
	const CGRect f = it.view.frame;
	const CGFloat r = f.size.width / 2;
	CGFloat vx = (p.x - CGRectGetMidX(f)) / r, vy = (p.y - CGRectGetMidY(f)) / r;
	const CGFloat len = std::sqrt(vx * vx + vy * vy);
	if (len > 1)
	{
		vx /= len;
		vy /= len;
	}
	const CGFloat k = f.size.width * 0.42;
	it.knob.frame = CGRectMake(r + vx * r - k / 2, r + vy * r - k / 2, k, k);
	it.knob.layer.cornerRadius = k / 2;
	const CGFloat on = 0.32;
	const bool want[4] = {vy < -on, vy > on, vx < -on, vx > on};
	const int keys[4] = {SDL_SCANCODE_W, SDL_SCANCODE_S, SDL_SCANCODE_A, SDL_SCANCODE_D};
	for (int i = 0; i < 4; ++i)
	{
		if (want[i] != _stickKeys[i])
		{
			_stickKeys[i] = want[i];
			PushKey(keys[i], want[i]);
		}
	}
}

- (void)releaseStick:(Item&)it
{
	const int keys[4] = {SDL_SCANCODE_W, SDL_SCANCODE_S, SDL_SCANCODE_A, SDL_SCANCODE_D};
	for (int i = 0; i < 4; ++i)
	{
		if (_stickKeys[i])
			PushKey(keys[i], false);
		_stickKeys[i] = false;
	}
	it.presses = 0;
	[self styleItem:it];
}

- (void)press:(Item&)it
{
	switch (it.def.kind)
	{
	case KKey:
	case KBack: PushKey(it.def.code, true); break;
	case KMouse: PushMouse(it.def.code, true); break;
	case KLatch:
		it.latched = !it.latched;
		PushKey(it.def.code, it.latched);
		break;
	case KMouseLatch:
		it.latched = !it.latched;
		PushMouse(it.def.code, it.latched);
		break;
	default: break;
	}
}

- (void)unpress:(Item&)it
{
	switch (it.def.kind)
	{
	case KKey:
	case KBack: PushKey(it.def.code, false); break;
	case KMouse: PushMouse(it.def.code, false); break;
	default: break;
	}
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event
{
	for (UITouch* t in touches)
	{
		const CGPoint p = [t locationInView:self];
		Track tr;
		tr.last = p;
		tr.item = [self itemAt:p];
		if (self.editing)
		{
			_selected = tr.item;
			if (tr.item >= 0)
			{
				const CGRect f = _items[tr.item].view.frame;
				tr.grab = CGPointMake(p.x - CGRectGetMidX(f), p.y - CGRectGetMidY(f));
			}
			[self setNeedsLayout];
		}
		else if (tr.item < 0 && _moreOpen && _moreMenu)
		{
			_moreOpen = false; // tapping outside the menu closes it
			[self setNeedsLayout];
		}
		else if (tr.item >= 0)
		{
			Item& it = _items[tr.item];
			if (it.def.kind == KEdit)
			{
				[self beginEditing];
				return;
			}
			if (it.def.kind == KMore)
			{
				_moreOpen = !_moreOpen;
				[self setNeedsLayout];
			}
			it.presses++;
			if (it.def.kind == KStick)
				[self updateStick:it at:p];
			else
				[self press:it];
			[self styleItem:it];
		}
		_tracks[(__bridge void*)t] = tr;
	}
}

- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event
{
	float look_x = 0, look_y = 0;
	for (UITouch* t in touches)
	{
		auto found = _tracks.find((__bridge void*)t);
		if (found == _tracks.end())
			continue;
		Track& tr = found->second;
		const CGPoint p = [t locationInView:self];
		const CGFloat dx = p.x - tr.last.x, dy = p.y - tr.last.y;
		tr.last = p;
		if (self.editing)
		{
			if (tr.item < 0)
				continue;
			Item& it = _items[tr.item];
			it.dragging = true;
			[self bringSubviewToFront:it.view];
			it.fx = (p.x - tr.grab.x - _geo.sL) / _geo.aw;
			it.fy = (p.y - tr.grab.y - _geo.sT) / _geo.ah;
			tr.moved = true;
			[self styleItem:it];
			continue;
		}
		if (tr.item >= 0)
		{
			Item& it = _items[tr.item];
			if (it.def.kind == KStick)
			{
				[self updateStick:it at:p];
				continue;
			}
			if (it.def.kind != KMouse)
				continue; // only the fire button doubles as a look pad
		}
		look_x += float(dx);
		look_y += float(dy);
	}
	const float k = kLookCountsPerPoint * _look;
	PushLook(look_x * k, look_y * k);
}

- (void)finishTouches:(NSSet<UITouch*>*)touches
{
	for (UITouch* t in touches)
	{
		auto found = _tracks.find((__bridge void*)t);
		if (found == _tracks.end())
			continue;
		const Track tr = found->second;
		_tracks.erase(found);
		if (tr.item < 0)
			continue;
		Item& it = _items[tr.item];
		if (self.editing)
		{
			if (tr.moved)
				[self dropItem:tr.item at:tr.last];
			continue;
		}
		if (it.def.kind == KStick)
		{
			[self releaseStick:it];
			continue;
		}
		it.presses = std::max(0, it.presses - 1);
		[self unpress:it];
		[self styleItem:it];
		if (it.inMore && _moreMenu && _moreOpen)
		{
			_moreOpen = false; // the menu closes after use; the row stays open
			[self setNeedsLayout];
		}
	}
}

// Editor drop: onto More = tuck it away; inside the row = reorder; anywhere else = place it there (out of More if it was in).
- (void)dropItem:(int)index at:(CGPoint)p
{
	Item& it = _items[index];
	it.dragging = false;
	std::vector<int> list = [self moreList];
	const int mi = [self moreIndex];
	bool in_row = false;
	int nearest = 0;
	CGFloat best = 1e9;
	for (size_t k = 0; k < list.size(); ++k)
	{
		const CGRect s = [self moreSlot:int(k)];
		if (CGRectContainsPoint(CGRectInset(s, -3, -3), p))
			in_row = true;
		const CGFloat dx = p.x - CGRectGetMidX(s), dy = p.y - CGRectGetMidY(s);
		if (dx * dx + dy * dy < best)
		{
			best = dx * dx + dy * dy;
			nearest = int(k);
		}
	}
	const bool on_more = mi >= 0 && mi != index && CGRectContainsPoint(CGRectInset(_items[mi].view.frame, -6, -6), p);
	if (it.inMore && in_row)
	{
		list.erase(std::find(list.begin(), list.end(), index));
		list.insert(list.begin() + std::min<size_t>(nearest, list.size()), index);
		[self renumberMore:list];
	}
	else if ((on_more || in_row) && [self canTuck:it])
	{
		if (!it.inMore)
		{
			if (in_row)
				list.insert(list.begin() + nearest, index);
			else
				list.push_back(index);
			it.inMore = true;
			[self renumberMore:list];
		}
	}
	else
	{
		if (it.inMore)
		{
			it.inMore = false;
			list.erase(std::find(list.begin(), list.end(), index));
			[self renumberMore:list];
		}
		// store the snapped position, so what you see is what is saved
		const CGRect f = [self frameFor:it];
		it.fx = (CGRectGetMidX(f) - _geo.sL) / _geo.aw;
		it.fy = (CGRectGetMidY(f) - _geo.sT) / _geo.ah;
	}
	[self changed];
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self finishTouches:touches]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self finishTouches:touches]; }
@end

// ---------------------------------------------------------------------------------------------------------------
// Engine entry point
// ---------------------------------------------------------------------------------------------------------------
namespace
{
XRTouchOverlay* g_overlay = nil;
bool g_disabled = false;
id g_resign_observer = nil;

void Install(UIWindow* ui_window)
{
	UIView* host = ui_window.rootViewController.view;
	if (!host)
		return;
	g_overlay = [[XRTouchOverlay alloc] initWithFrame:host.bounds];
	[host addSubview:g_overlay];
	[g_overlay attachFpsTo:host];
	g_resign_observer = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification
	                                                                    object:nil
	                                                                     queue:NSOperationQueue.mainQueue
	                                                                usingBlock:^(NSNotification*) {
		                                                                [g_overlay releaseAll];
	                                                                }];
	Log("touch controls: overlay installed (%.0fx%.0f)", host.bounds.size.width, host.bounds.size.height);
}
} // namespace

extern "C" __attribute__((visibility("default"))) int xr_touch_init(const xr_touch_host* host)
{
	if (!host || host->api != XR_TOUCH_API)
		return XR_TOUCH_API;
	g_host = host;
	Log("touch controls: add-on built " __DATE__ " " __TIME__);
	return XR_TOUCH_API;
}

extern "C" __attribute__((visibility("default"))) void xr_touch_update(void* ui_window, uint32_t window_id, int mode)
{
	if (g_disabled || !g_host || !ui_window)
		return;
	if (![NSThread isMainThread])
	{
		g_disabled = true; // UIKit is main-thread only; never seen on iOS, where SDL runs the game on the main thread
		Log("touch controls: not on the main thread, disabled");
		return;
	}
	if (!g_overlay)
	{
		if (mode == xr_touch::ModeHidden)
			return;
		Install((__bridge UIWindow*)ui_window);
		if (!g_overlay)
			return;
	}
	[g_overlay keepOnTop];
	g_window_id = window_id;
	g_overlay.mode = mode;
	[g_overlay tick];
}
