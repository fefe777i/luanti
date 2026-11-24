// Luanti
// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (C) 2010-2013 celeron55, Perttu Ahola <celeron55@gmail.com>
// Copyright (C) 2017 nerzhul, Loic Blot <loic.blot@unix-experience.fr>

#include <optional>
#include <cmath>
#include <algorithm>
#include <irrlicht.h>
#include "IMeshCache.h"
#include "fontengine.h"
#include "client.h"
#include "clouds.h"
#include "util/numeric.h"
#include "guiscalingfilter.h"
#include "localplayer.h"
#include "gettext.h"
#include "client/hud.h"
#include "client/texturesource.h"
#include "camera.h"
#include "minimap.h"
#include "porting.h"
#include "clientmap.h"
#include "renderingengine.h"
#include "render/core.h"
#include "render/factory.h"
#include "filesys.h"
#include "irrlicht_changes/static_text.h"
#include "irr_ptr.h"

RenderingEngine *RenderingEngine::s_singleton = nullptr;

/* Helper classes */

void FpsControl::reset()
{
	last_time = porting::getTimeUs();
}

void FpsControl::limit(IrrlichtDevice *device, f32 *dtime)
{
	const float fps_limit = device->isWindowFocused()
			? g_settings->getFloat("fps_max")
			: g_settings->getFloat("fps_max_unfocused");
	const u64 frametime_min = 1000000.0f / std::max(fps_limit, 1.0f);

	u64 time = porting::getTimeUs();

	if (time > last_time) // Make sure time hasn't overflowed
		busy_time = time - last_time;
	else
		busy_time = 0;

	if (busy_time < frametime_min) {
		sleep_time = frametime_min - busy_time;
		porting::preciseSleepUs(sleep_time);
	} else {
		sleep_time = 0;
	}

	// Read the timer again to accurately determine how long we actually slept,
	// rather than calculating it by adding sleep_time to time.
	time = porting::getTimeUs();

	if (time > last_time) // Make sure last_time hasn't overflowed
		*dtime = (time - last_time) / 1000000.0f;
	else
		*dtime = 0;

	last_time = time;
}

class FogShaderUniformSetter : public IShaderUniformSetter
{
	CachedPixelShaderSetting<float, 4> m_fog_color{"fogColor"};
	CachedPixelShaderSetting<float> m_fog_distance{"fogDistance"};
	CachedPixelShaderSetting<float> m_fog_shading_parameter{"fogShadingParameter"};

public:
	void onSetUniforms(video::IMaterialRendererServices *services) override
	{
		auto *driver = services->getVideoDriver();
		assert(driver);

		video::SColor fog_color;
		video::E_FOG_TYPE fog_type = video::EFT_FOG_LINEAR;
		f32 fog_start = 0;
		f32 fog_end = 0;
		f32 fog_density = 0;
		bool fog_pixelfog = false;
		bool fog_rangefog = false;
		driver->getFog(fog_color, fog_type, fog_start, fog_end, fog_density,
				fog_pixelfog, fog_rangefog);

		video::SColorf fog_colorf(fog_color);
		m_fog_color.set(fog_colorf, services);

		m_fog_distance.set(&fog_end, services);

		float parameter = 0;
		if (fog_end > 0)
			parameter = 1.0f / (1.0f - fog_start / fog_end);
		m_fog_shading_parameter.set(&parameter, services);
	}
};

IShaderUniformSetter *FogShaderUniformSetterFactory::create(const std::string &name)
{
	return new FogShaderUniformSetter();
}

/* Other helpers */

static std::optional<video::E_DRIVER_TYPE> chooseVideoDriver()
{
	auto &&configured_name = g_settings->get("video_driver");
	if (configured_name.empty())
		return std::nullopt;

	auto &&drivers = RenderingEngine::getSupportedVideoDrivers();
	for (auto driver: drivers) {
		auto &&info = RenderingEngine::getVideoDriverInfo(driver);
		if (!strcasecmp(configured_name.c_str(), info.name.c_str()))
			return driver;
	}

	errorstream << "Invalid video_driver specified: " << configured_name << std::endl;
	return std::nullopt;
}

static inline auto getVideoDriverName(video::E_DRIVER_TYPE driver)
{
	return RenderingEngine::getVideoDriverInfo(driver).friendly_name;
}

static IrrlichtDevice *createDevice(SIrrlichtCreationParameters params, std::optional<video::E_DRIVER_TYPE> requested_driver)
{
	if (requested_driver) {
		params.DriverType = *requested_driver;
		infostream << "Trying video driver " << getVideoDriverName(params.DriverType) << std::endl;
		if (auto *device = createDeviceEx(params))
			return device;
		errorstream << "Failed to initialize the " << getVideoDriverName(params.DriverType) << " video driver" << std::endl;
	}
	sanity_check(requested_driver != video::EDT_NULL);

	// try to find any working video driver
	for (auto fallback_driver: RenderingEngine::getSupportedVideoDrivers()) {
		if (fallback_driver == video::EDT_NULL || fallback_driver == requested_driver)
			continue;
		params.DriverType = fallback_driver;
		infostream << "Trying video driver " << getVideoDriverName(params.DriverType) << std::endl;
		if (auto *device = createDeviceEx(params))
			return device;
	}

	throw BaseException(gettext("Could not initialize any supported video driver!"));
}

/* RenderingEngine class */

RenderingEngine::RenderingEngine(MyEventReceiver *receiver)
{
	sanity_check(!s_singleton);

	// Resolution selection
	bool fullscreen = g_settings->getBool("fullscreen");
#ifdef __ANDROID__
	u16 screen_w = 0, screen_h = 0;
	bool window_maximized = false;
#else
	u16 screen_w = std::max<u16>(g_settings->getU16("screen_w"), 1);
	u16 screen_h = std::max<u16>(g_settings->getU16("screen_h"), 1);
	// If I…
	// 1. … set fullscreen = true and window_maximized = true on startup
	// 2. … set fullscreen = false later
	// on Linux with SDL, everything breaks.
	// => Don't do it.
	bool window_maximized = !fullscreen && g_settings->getBool("window_maximized");
#endif

	// bpp, fsaa, vsync
	bool vsync = g_settings->getBool("vsync");
	// Don't enable MSAA in OpenGL context creation if post-processing is enabled,
	// the post-processing pipeline handles it.
	bool enable_fsaa = g_settings->get("antialiasing") == "fsaa" &&
			!g_settings->getBool("enable_post_processing");
	u16 fsaa = enable_fsaa ? MYMAX(2, g_settings->getU16("fsaa")) : 0;

	// Determine driver
	auto driverType = chooseVideoDriver();

	SIrrlichtCreationParameters params = SIrrlichtCreationParameters();
	if (tracestream)
		params.LoggingLevel = ELL_DEBUG;
	params.WindowSize = core::dimension2d<u32>(screen_w, screen_h);
	params.AntiAlias = fsaa;
	params.Fullscreen = fullscreen;
	params.WindowMaximized = window_maximized;
	params.WindowResizable = 1; // 1 means always (required for window_maximized)
	params.Stencilbuffer = false;
	params.Vsync = vsync;
	params.EventReceiver = receiver;
	params.DriverDebug = g_settings->getBool("opengl_debug");

	// there is no standardized path for these on desktop
	std::string rel_path = std::string("client") + DIR_DELIM
			+ "shaders" + DIR_DELIM + "Irrlicht";
	params.OGLES2ShaderPath = (porting::path_share + DIR_DELIM + rel_path + DIR_DELIM).c_str();

	m_device = createDevice(params, driverType);
	driver = m_device->getVideoDriver();
	verbosestream << "Using the " << getVideoDriverName(driver->getDriverType()) << " video driver" << std::endl;

	// This changes the minimum allowed number of vertices in a VBO. Default is 500.
	driver->setMinHardwareBufferVertexCount(4);

	m_receiver = receiver;

	s_singleton = this;

	g_settings->registerChangedCallback("fullscreen", settingChangedCallback, this);
	g_settings->registerChangedCallback("window_maximized", settingChangedCallback, this);
}

RenderingEngine::~RenderingEngine()
{
	sanity_check(s_singleton == this);

	g_settings->deregisterAllChangedCallbacks(this);

	core.reset();
	m_device->closeDevice();
	m_device->drop();
	s_singleton = nullptr;
}

void RenderingEngine::settingChangedCallback(const std::string &name, void *data)
{
	IrrlichtDevice *device = static_cast<RenderingEngine*>(data)->m_device;
	if (name == "fullscreen") {
		device->setFullscreen(g_settings->getBool("fullscreen"));

	} else if (name == "window_maximized") {
		if (!device->isFullscreen()) {
			if (g_settings->getBool("window_maximized"))
				device->maximizeWindow();
			else
				device->restoreWindow();
		}
	}
}

v2u32 RenderingEngine::_getWindowSize() const
{
	if (core)
		return core->getVirtualSize();
	return m_device->getVideoDriver()->getScreenSize();
}

void RenderingEngine::setResizable(bool resize)
{
	m_device->setResizable(resize);
}

void RenderingEngine::removeMesh(const scene::IMesh* mesh)
{
	m_device->getSceneManager()->getMeshCache()->removeMesh(mesh);
}

void RenderingEngine::cleanupMeshCache()
{
	auto mesh_cache = m_device->getSceneManager()->getMeshCache();
	mesh_cache->clear();
}

bool RenderingEngine::setupTopLevelWindow()
{
	return setWindowIcon();
}

bool RenderingEngine::setWindowIcon()
{
	irr_ptr<video::IImage> img(driver->createImageFromFile(
			(porting::path_share + "/textures/base/pack/logo.png").c_str()));
	if (!img) {
		warningstream << "Could not load icon file." << std::endl;
		return false;
	}

	return m_device->setWindowIcon(img.get());
}

/*
	Draws a screen with a single text on it.
	Text will be removed when the screen is drawn the next time.
	Additionally, a progressbar can be drawn when percent is set between 0 and 100.
*/
// Workshop 47: animated eye scene (shared by the loading screen and the main menu).
// menu_mode = false: purple night sky with stars (loading screen)
// menu_mode = true:  picture background, the eye floats where the picture has its
//                    floating eye (main menu)
// "prefix" is prepended to the texture names (the main menu texture source needs
// absolute paths).
void RenderingEngine::draw_ws47_scene(ISimpleTextureSource *tsrc, const std::string &prefix,
		const v2u32 &screensize, float eye_cy, float eye_size, bool menu_mode)
{
	if (!tsrc || screensize.X == 0 || screensize.Y == 0)
		return;

	video::IVideoDriver *driver = get_video_driver();
	const float PI_F = 3.14159265f;
	const float t = (float) (porting::getTimeMs() % 3600000UL) / 1000.0f;

	auto get = [&](const char *name) -> video::ITexture * {
		return tsrc->getTexture(prefix + name);
	};
	auto blit = [&](video::ITexture *tex, const core::rect<s32> &dst,
			const core::rect<s32> *clip, const video::SColor *colors) {
		if (!tex)
			return;
		core::dimension2du ts = tex->getOriginalSize();
		driver->draw2DImage(tex, dst, core::rect<s32>(0, 0, ts.Width, ts.Height),
				clip, colors, true);
	};

	// eye layers are 800x800 canvases; the frame spans x 48..730, y 168..621
	const float FRAME_CX = 389.0f, FRAME_CY = 394.5f, FRAME_W = 683.0f;

	float cx = screensize.X * 0.5f;
	float cy = screensize.Y * eye_cy;
	float S = screensize.Y * eye_size;     // size of the 800x800 canvas on screen

	// --- background (cover) ---
	const core::rect<s32> full(0, 0, screensize.X, screensize.Y);
	video::ITexture *bg = get(menu_mode ? "ws47_menu_bg.jpg" : "ws47_sky.png");
	if (bg) {
		core::dimension2du ts = bg->getOriginalSize();
		float sc = std::max((float) screensize.X / ts.Width,
				(float) screensize.Y / ts.Height);
		s32 sw = (s32) (screensize.X / sc);
		s32 sh = (s32) (screensize.Y / sc);
		s32 sx0 = ((s32) ts.Width - sw) / 2;
		s32 sy0 = ((s32) ts.Height - sh) / 2;
		core::rect<s32> src(sx0, sy0, sx0 + sw, sy0 + sh);
		driver->draw2DImage(bg, full, src);

		if (menu_mode) {
			// put the eye where the picture has its floating eye
			cx = (0.382f * ts.Width - sx0) * sc;
			cy = (0.27f * ts.Height - sy0) * sc;
			S = (0.17f * ts.Width * sc) * 800.0f / FRAME_W;
		} else {
			video::ITexture *tw = get("ws47_twinkle.png");
			if (tw) {
				u32 a = (u32) (115.0f + 105.0f * sinf(t * 1.7f));
				video::SColor c(a, 255, 255, 255);
				const video::SColor cols[4] = {c, c, c, c};
				driver->draw2DImage(tw, full, src, nullptr, cols, true);
			}
		}
	}

	cy += screensize.Y * 0.006f * sinf(t * 0.8f);
	const float k = S / 800.0f;

	// halo
	{
		video::ITexture *halo = get("ws47_halo.png");
		float hs = S * (menu_mode ? 1.6f : 2.3f);
		float base = menu_mode ? 110.0f : 200.0f;
		u32 a = (u32) (base + 0.28f * base * sinf(t * 0.9f));
		video::SColor c(a, 255, 255, 255);
		const video::SColor cols[4] = {c, c, c, c};
		core::rect<s32> hr((s32) (cx - hs / 2), (s32) (cy - hs / 2),
				(s32) (cx + hs / 2), (s32) (cy + hs / 2));
		if (halo)
			driver->draw2DImage(halo, hr,
					core::rect<s32>(0, 0, halo->getOriginalSize().Width,
							halo->getOriginalSize().Height), nullptr, cols, true);
	}

	// model-unit -> canvas-pixel vectors of the render
	const float UX_X = -4.8214f, UX_Y = 0.0f;       // +1 model x
	const float UY_X = 0.3383f, UY_Y = -5.1210f;    // +1 model y

	// gaze (screen-right is -x in the model) and blinking
	float gh, gv;
	if (menu_mode) {
		// main menu: looks slightly to the right and down, with a small drift
		gh = 7.0f + 3.0f * sinf(t * 0.5f) + 1.5f * sinf(t * 1.3f);
		gv = -2.2f + 1.0f * sinf(t * 0.43f + 1.3f);
	} else {
		// loading screen: looks straight ahead
		gh = 0.0f;
		gv = 0.0f;
	}
	float gx = -gh;

	const float period = 4.7f;
	float ph = fmodf(t, period);
	long cycle = (long) (t / period);
	float blink = 0.0f;
	if (ph < 0.30f)
		blink = sinf(ph / 0.30f * PI_F);
	else if ((cycle % 3) == 2 && ph > 0.50f && ph < 0.75f)
		blink = sinf((ph - 0.50f) / 0.25f * PI_F);

	// half-open lids at rest ("calm" look), they close on a blink
	float ct = 0.30f - 0.015f * gv + 0.36f * blink;  // part of the window covered from the top
	float cb = 0.12f + 0.38f * blink;                // ... from the bottom
	const float WIN_H = 48.0f;                       // eye window height in model units

	auto layer_rect = [&](float dx_canvas, float dy_canvas) {
		s32 x0 = (s32) (cx - FRAME_CX * k + dx_canvas * k);
		s32 y0 = (s32) (cy - FRAME_CY * k + dy_canvas * k);
		return core::rect<s32>(x0, y0, x0 + (s32) S, y0 + (s32) S);
	};

	core::rect<s32> clip(
			(s32) (cx - FRAME_CX * k + 165 * k), (s32) (cy - FRAME_CY * k + 273 * k),
			(s32) (cx - FRAME_CX * k + 631 * k), (s32) (cy - FRAME_CY * k + 525 * k));

	blit(get("ws47_eye_back.png"), layer_rect(0, 0), nullptr, nullptr);
	blit(get("ws47_eye_iris.png"),
			layer_rect(gx * UX_X + gv * UY_X, gx * UX_Y + gv * UY_Y), &clip, nullptr);
	blit(get("ws47_eye_lid_top.png"),
			layer_rect((1.0f - ct) * WIN_H * UY_X, (1.0f - ct) * WIN_H * UY_Y), &clip, nullptr);
	blit(get("ws47_eye_lid_bot.png"),
			layer_rect(-(1.0f - cb) * WIN_H * UY_X, -(1.0f - cb) * WIN_H * UY_Y), &clip, nullptr);
	blit(get("ws47_eye_front.png"), layer_rect(0, 0), nullptr, nullptr);
}

void RenderingEngine::draw_load_screen(const std::wstring &text,
  gui::IGUIEnvironment *guienv, ITextureSource *tsrc, float dtime,
  int percent, float *indef_pos)
{
 v2u32 screensize = getWindowSize();
 v2s32 center(screensize.X / 2, (s32) (screensize.Y * 0.84f));
 const video::SColor bg_color(255, 5, 5, 15);
 const video::SColor bar_bg_color(255, 40, 40, 60);
 const video::SColor bar_color(255, 127, 208, 255);

 // статус (над смужкою)
 v2s32 textsize(g_fontengine->getTextWidth(text), g_fontengine->getLineHeight());
 v2s32 tc(center.X, center.Y - 30);
 gui::IGUIStaticText *guitext = gui::StaticText::add(guienv, text,
   core::rect<s32>(tc - textsize / 2, tc + textsize / 2), false, false);
 guitext->setTextAlignment(gui::EGUIA_CENTER, gui::EGUIA_UPPERLEFT);
 guitext->setOverrideColor(video::SColor(255, 255, 255, 255));

 // заголовок
 std::wstring title = L"ПЕРЕХІД";
 v2s32 titlesize(g_fontengine->getTextWidth(title), g_fontengine->getLineHeight());
 v2s32 hc(center.X, center.Y - 90);
 gui::IGUIStaticText *guititle = gui::StaticText::add(guienv, title,
   core::rect<s32>(hc - titlesize / 2, hc + titlesize / 2), false, false);
 guititle->setTextAlignment(gui::EGUIA_CENTER, gui::EGUIA_UPPERLEFT);
 guititle->setOverrideColor(bar_color);

 auto *driver = get_video_driver();

 driver->setFog(bg_color);
 driver->beginScene(true, true, bg_color);

 // Workshop 47: нічне небо + живе око
 draw_ws47_scene(tsrc, "", screensize, 0.40f, 0.66f, false);

 int percent_min = 0;
 int percent_max = percent;
 if (indef_pos) {
  *indef_pos = fmodf(*indef_pos + (dtime * 50.0f), 140.0f);
  percent_max = std::min((int) *indef_pos, 100);
  percent_min = std::max((int) *indef_pos - 40, 0);
 }

 // смужка прогресу
 if ((percent_min >= 0) && (percent_max <= 100)) {
  s32 w = screensize.X * 0.4f;
  s32 h = std::max<s32>(10, screensize.Y / 50);
  s32 x0 = center.X - w / 2;
  s32 y0 = center.Y;
  driver->draw2DRectangle(bar_bg_color,
    core::rect<s32>(x0, y0, x0 + w, y0 + h));
  driver->draw2DRectangle(bar_color,
    core::rect<s32>(x0 + (percent_min * w) / 100, y0,
      x0 + (percent_max * w) / 100, y0 + h));
 }

 guienv->drawAll();
	driver->endScene();
	guititle->remove();
	guitext->remove();
}

std::vector<video::E_DRIVER_TYPE> RenderingEngine::getSupportedVideoDrivers()
{
	// Only check these drivers. We do not support software and D3D in any capacity.
	// ordered by preference (best first)
	static const video::E_DRIVER_TYPE glDrivers[] = {
		video::EDT_OPENGL3,
		video::EDT_OPENGL,
		video::EDT_OGLES2,
		video::EDT_NULL,
	};
	std::vector<video::E_DRIVER_TYPE> drivers;

	for (auto driver : glDrivers) {
		if (IrrlichtDevice::isDriverSupported(driver))
			drivers.push_back(driver);
	}

	return drivers;
}

void RenderingEngine::initialize(Client *client, Hud *hud)
{
	const std::string &draw_mode = g_settings->get("3d_mode");
	core.reset(createRenderingCore(draw_mode, m_device, client, hud));
}

void RenderingEngine::finalize()
{
	core.reset();
}

void RenderingEngine::draw_scene(video::SColor skycolor, bool show_hud,
		bool draw_wield_tool, bool draw_crosshair)
{
	core->draw(skycolor, show_hud, draw_wield_tool, draw_crosshair);
}

const VideoDriverInfo &RenderingEngine::getVideoDriverInfo(video::E_DRIVER_TYPE type)
{
	static const std::unordered_map<int, VideoDriverInfo> driver_info_map = {
		{(int)video::EDT_NULL,    {"null",    "NULL Driver"}},
		{(int)video::EDT_OPENGL,  {"opengl",  "OpenGL (legacy)"}},
		{(int)video::EDT_OPENGL3, {"opengl3", "OpenGL 3+"}},
		{(int)video::EDT_OGLES2,  {"ogles2",  "OpenGL ES 2"}},
	};
	return driver_info_map.at((int)type);
}

void RenderingEngine::showErrorMessageBox(const std::string &message)
{
	auto *device = s_singleton ? s_singleton->m_device : nullptr;
	::showErrorMessageBox(device, PROJECT_NAME_C, message.c_str());
}

float RenderingEngine::getDisplayDensity()
{
	float user_factor = g_settings->getFloat("display_density_factor", 0.5f, 5.0f);
#ifndef __ANDROID__
	float dpi = get_raw_device()->getDisplayDensity();
	if (dpi == 0.0f)
		dpi = 96.0f;
	return std::max(dpi / 96.0f * user_factor, 0.5f);
#else // __ANDROID__
	return porting::getDisplayDensity() * user_factor;
#endif // __ANDROID__
}

void RenderingEngine::autosaveScreensizeAndCo(
		const core::dimension2d<u32> initial_screen_size,
		const bool initial_window_maximized)
{
	if (!g_settings->getBool("autosave_screensize"))
		return;

	// Note: If the screensize or similar hasn't changed (i.e. it's the same as
	// the setting was when minetest started, as given by the initial_* parameters),
	// we do not want to save the thing. This allows users to also manually change
	// the settings.

	// Don't save the fullscreen size, we want the windowed size.
	bool fullscreen = RenderingEngine::get_raw_device()->isFullscreen();
	// Screen size
	const core::dimension2d<u32> current_screen_size =
		RenderingEngine::get_video_driver()->getScreenSize();
	// Don't replace good value with (0, 0)
	if (!fullscreen &&
			current_screen_size != core::dimension2d<u32>(0, 0) &&
			current_screen_size != initial_screen_size) {
		g_settings->setU16("screen_w", current_screen_size.Width);
		g_settings->setU16("screen_h", current_screen_size.Height);
	}

	// Window maximized
	const bool is_window_maximized = RenderingEngine::get_raw_device()
			->isWindowMaximized();
	if (is_window_maximized != initial_window_maximized)
		g_settings->setBool("window_maximized", is_window_maximized);
}
