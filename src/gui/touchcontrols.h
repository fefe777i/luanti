// Luanti
// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (C) 2014 sapier
// Copyright (C) 2024 grorp, Gregor Parzefall

#pragma once

#include "irrlichttypes.h"
#include "IEventReceiver.h"

#include <memory>
#include <optional>
#include <unordered_map>
#include <vector>

#include "itemdef.h"
#include "player.h" // RtsButton
#include "touchscreenlayout.h"
#include "util/basic_macros.h"
#include "client/keycode.h"

class IrrlichtDevice;
namespace gui
{
	class IGUIEnvironment;
	class IGUIImage;
	class IGUIStaticText;
}

class ISimpleTextureSource;

using namespace core;
using namespace gui;


enum class TapState
{
	None,
	ShortTap,
	LongTap,
};


#define BUTTON_REPEAT_DELAY 0.5f
#define BUTTON_REPEAT_INTERVAL 0.333f

// Our simulated clicks last some milliseconds so that server-side mods have a
// chance to detect them via l_get_player_control.
// If you tap faster than this value, the simulated clicks are of course shorter.
#define SIMULATED_CLICK_DURATION_MS 50


struct button_info
{
	touch_gui_button_id id;
	float repeat_counter;
	GameKeyType game_key;
	std::vector<size_t> pointer_ids;
	std::shared_ptr<IGUIImage> gui_button = nullptr;

	enum {
		NOT_TOGGLEABLE,
		FIRST_TEXTURE,
		SECOND_TEXTURE
	} toggleable = NOT_TOGGLEABLE;
	std::string toggle_textures[2];
};


class TouchControls
{
public:
	TouchControls(IrrlichtDevice *device, ISimpleTextureSource *tsrc);
	~TouchControls();
	DISABLE_CLASS_COPY(TouchControls);

	// Voice chat button is switched on (green).
	bool isVoiceToggled() const;


	void translateEvent(const SEvent &event);
	void applyContextControls(const TouchInteractionMode &mode);

	double getYawChange()
	{
		double res = m_camera_yaw_change;
		m_camera_yaw_change = 0;
		return res;
	}

	double getPitchChange() {
		double res = m_camera_pitch_change;
		m_camera_pitch_change = 0;
		return res;
	}

	bool isShootlineAvailable() { return m_interaction_style == TAP; }

	/**
	 * RTS camera mode (top-down camera): the joystick and all buttons are
	 * hidden, one finger pans the camera, two fingers zoom, taps still work.
	 */
	void setRtsMode(bool enabled);
	bool isRtsMode() const { return m_rts_mode; }

	// Toolbar of the RTS camera. The buttons come from the server.
	void setRtsButtons(const std::vector<RtsButton> &buttons, const std::string &active);

	/**
	 * The toolbar floats above a point of the world (the phantom of a building).
	 * base and top are the screen positions of the bottom and the top of
	 * the phantom. The button named drag_button can be dragged over the
	 * screen: the game then gets the screen position the base is dragged to.
	 */
	void setRtsFloat(bool enabled, const v2s32 &base, const v2s32 &top,
			const std::string &drag_button);
	struct RtsDrag
	{
		v2s32 pos;  // where the base of the phantom is dragged to (screen)
		bool end;   // finger released
	};
	std::optional<RtsDrag> takeRtsDrag()
	{
		auto res = m_rts_drag_result;
		m_rts_drag_result.reset();
		return res;
	}

	// Name of the toolbar button that was pressed, or nothing. Taken once.
	// WS47: which of the stage 2 buttons make sense right now
	void setWs47State(bool mod, bool gun, bool weapon);
	// WS47: name of the stage 2 button that was just pressed
	std::optional<std::string> takeWs47Button()
	{
		auto res = m_ws47_result;
		m_ws47_result.reset();
		return res;
	}

	std::optional<std::string> takeRtsButton()
	{
		auto res = m_rts_button_result;
		m_rts_button_result.reset();
		return res;
	}

	// Selection box (long press, then drag): the finished box in screen
	// pixels, or nothing. Taken once.
	std::optional<std::pair<v2s32, v2s32>> takeRtsBox()
	{
		auto res = m_rts_box_result;
		m_rts_box_result.reset();
		return res;
	}

	// Accumulated finger movement in pixels since the last call.
	v2f getRtsPan()
	{
		v2f res = m_rts_pan;
		m_rts_pan = v2f(0.0f, 0.0f);
		return res;
	}

	// Accumulated two-finger twist in degrees since the last call
	// (positive = clockwise on screen).
	f32 getRtsRotate()
	{
		f32 res = m_rts_rotate;
		m_rts_rotate = 0.0f;
		return res;
	}

	// Accumulated pinch factor since the last call:
	// < 1 means the fingers moved apart (zoom in), > 1 means together (zoom out).
	f32 getRtsZoomMul()
	{
		f32 res = m_rts_zoom_mul;
		m_rts_zoom_mul = 1.0f;
		return res;
	}

	/**
	 * Returns a line which describes what the player is pointing at.
	 * The starting point and looking direction are significant,
	 * the line should be scaled to match its length to the actual distance
	 * the player can reach.
	 * The line starts at the camera and ends on the camera's far plane.
	 * The coordinates do not contain the camera offset.
	 *
	 * This may only be used if isShootlineAvailable returns true.
	 * Otherwise, the normal crosshair must be used.
	 */
	line3d<f32> getShootline() { return m_shootline; }

	void step(float dtime);

	void setVisible(bool visible);
	void hide();
	void show();

	void resetHotbarRects();
	void registerHotbarRect(u16 index, const recti &rect);
	std::optional<u16> getHotbarSelection();

	// "Hide interface" button. While hidden, all buttons are invisible and a
	// double tap shows them again.
	bool isInterfaceHidden() const { return m_interface_hidden; }
	void setInterfaceHidden(bool hidden);
	// Returns the new state once after every change, so the game can hide or
	// show the HUD as well.
	std::optional<bool> takeInterfaceHidden();

	void resetTouchableHudRects();
	void registerTouchableHudRect(const std::string &name, const recti &rect);
	std::optional<std::string> getTouchedHudElement();

	bool isStatusTextOverridden() { return m_overflow_open; }
	IGUIStaticText *getStatusText() { return m_status_text.get(); }

private:
	IrrlichtDevice *m_device = nullptr;
	IGUIEnvironment *m_guienv = nullptr;
	IEventReceiver *m_receiver = nullptr;
	ISimpleTextureSource *m_texturesource = nullptr;
	bool m_visible = true;

	// changes to these two values are handled in TouchControls::step
	v2u32 m_screensize;
	s32 m_button_size;

	// cached settings
	TouchInteractionStyle m_interaction_style;
	double m_touchscreen_threshold;
	u16 m_long_tap_delay;
	bool m_fixed_joystick;
	bool m_joystick_triggers_aux1;

	static void settingChangedCallback(const std::string &name, void *data);
	void readSettings();

	ButtonLayout m_layout;
	void applyLayout(const ButtonLayout &layout);

	std::unordered_map<u16, recti> m_hotbar_rects;
	std::optional<u16> m_hotbar_selection = std::nullopt;

	std::unordered_map<std::string, recti> m_touchable_hud_rects;
	std::optional<std::string> m_touched_hud_element = std::nullopt;

	// value in degree
	double m_camera_yaw_change = 0.0;
	double m_camera_pitch_change = 0.0;

	/**
	 * A line starting at the camera and pointing towards the selected object.
	 * The line ends on the camera's far plane.
	 * The coordinates do not contain the camera offset.
	 *
	 * Only used for m_interaction_style == TAP
	 */
	line3d<f32> m_shootline;

	bool m_has_move_id = false;
	size_t m_move_id;
	bool m_move_has_really_moved = false;
	u64 m_move_downtime = 0;
	// m_move_pos stays valid even after the m_move_id pointer has been
	// released and m_pointer_pos[m_move_id] has been erased
	// (or even overwritten by a new pointer reusing the same id).
	v2s32 m_move_pos;
	// This is needed so that we don't miss if m_has_move_id is true for less
	// than one client step, i.e. press and release happen in the same step.
	bool m_had_move_id = false;
	bool m_move_prevent_short_tap = false;

	// RTS camera mode
	bool m_rts_mode = false;
	v2f m_rts_pan = v2f(0.0f, 0.0f);
	f32 m_rts_zoom_mul = 1.0f;
	f32 m_rts_rotate = 0.0f;
	bool m_has_rts_second = false; // second finger of a pinch (first is m_move_id)
	size_t m_rts_second_id = 0;
	void rtsPointerMoved(size_t id, const v2s32 &prev, const v2s32 &now);

	// RTS toolbar
	struct RtsButtonGui
	{
		RtsButton def;
		recti rect;
		std::shared_ptr<IGUIImage> image;
	};
	std::vector<RtsButton> m_rts_button_defs;
	std::vector<RtsButtonGui> m_rts_buttons;
	std::string m_rts_active_button;
	std::unordered_map<size_t, size_t> m_rts_button_pointers; // pointer id -> button
	std::optional<std::string> m_rts_button_result;
	void buildRtsButtons();
	void refreshRtsButtonColors();

	// floating toolbar and dragging of its button
	bool m_rts_float = false;
	v2s32 m_rts_float_base, m_rts_float_top;
	std::string m_rts_float_drag;
	bool m_rts_dragging = false;
	size_t m_rts_drag_pointer = 0;
	v2s32 m_rts_drag_grab;  // finger - base when the drag started
	v2s32 m_rts_drag_up;    // top - base when the drag started
	v2s32 m_rts_drag_base;  // where the base is dragged to now
	u64 m_rts_drag_hold_until = 0; // keep the dropped place until the server answers
	u64 m_rts_drag_last_send = 0;
	std::optional<RtsDrag> m_rts_drag_result;
	void layoutRtsFloat();
	void rtsButtonMoved(size_t button, size_t pointer_id, const v2s32 &pos);

	// RTS selection box
	bool m_rts_box_active = false;
	v2s32 m_rts_box_start;
	v2s32 m_rts_box_cur;
	std::optional<std::pair<v2s32, v2s32>> m_rts_box_result;
	std::shared_ptr<IGUIElement> m_rts_box_gui;
	void rtsBoxStart();
	void rtsBoxUpdateGui();
	void rtsBoxCancel();
	void rtsBoxFinish();

	bool m_has_joystick_id = false;
	size_t m_joystick_id;
	bool m_joystick_has_really_moved = false;
	bool m_joystick_status_aux1 = false;
	std::shared_ptr<IGUIImage> m_joystick_btn_off;
	std::shared_ptr<IGUIImage> m_joystick_btn_bg;
	std::shared_ptr<IGUIImage> m_joystick_btn_center;

	std::vector<button_info> m_buttons;

	// WS47
	bool m_ws47_mod = false;
	bool m_ws47_gun = false;
	bool m_ws47_weapon = false;
	std::optional<std::string> m_ws47_result;
	bool isWs47Shown(touch_gui_button_id id) const;
	std::shared_ptr<IGUIImage> m_overflow_btn;

	bool m_overflow_open = false;

	bool m_interface_hidden = false;
	bool m_interface_hidden_changed = false;
	bool m_interface_hidden_pending = false;
	u64 m_last_tap_time = 0;
	v2s32 m_last_tap_pos;
	std::shared_ptr<IGUIStaticText> m_overflow_bg;
	std::vector<button_info> m_overflow_buttons;
	std::vector<std::shared_ptr<IGUIStaticText>> m_overflow_button_titles;
	std::vector<recti> m_overflow_button_rects;

	std::shared_ptr<IGUIStaticText> m_status_text;

	// Note: TouchControls intentionally uses IGUIImage instead of IGUIButton
	// for its buttons. We only want static image display, not interactivity,
	// from Irrlicht.

	void emitGameKeyEvent(GameKeyType key, float value);

	void loadButtonTexture(IGUIImage *gui_button, const std::string &path);
	void buttonEmitAction(button_info &btn, bool action);

	bool buttonsHandlePress(std::vector<button_info> &buttons, size_t pointer_id, IGUIElement *element);
	bool buttonsHandleRelease(std::vector<button_info> &buttons, size_t pointer_id);
	bool buttonsStep(std::vector<button_info> &buttons, float dtime);

	void toggleOverflowMenu();
	void updateVisibility();
	void releaseAll();

	// initialize a button
	bool mayAddButton(touch_gui_button_id id);
	void addButton(std::vector<button_info> &buttons,
			touch_gui_button_id id, const std::string &image,
			const recti &rect, bool visible);
	void addToggleButton(std::vector<button_info> &buttons,
			touch_gui_button_id id,
			const std::string &image_1, const std::string &image_2,
			const recti &rect, bool visible);

	IGUIImage *makeButtonDirect(touch_gui_button_id id,
			const recti &rect, bool visible);

	// handle pressing hotbar items
	bool isHotbarButton(const SEvent &event);
	bool isTouchableHudButton(const SEvent &event);

	// handle release event
	void handleReleaseEvent(size_t pointer_id);

	// apply joystick status
	void applyJoystickStatus();

	// map to store the IDs and original positions of currently pressed pointers
	std::unordered_map<size_t, v2s32> m_pointer_downpos;
	// map to store the IDs and positions of currently pressed pointers
	std::unordered_map<size_t, v2s32> m_pointer_pos;

	// The following are not used if m_interaction_style == BUTTONS_CROSSHAIR

	TouchInteractionMode m_last_mode = TouchInteractionMode_END;
	TapState m_tap_state = TapState::None;

	bool m_dig_pressed = false;
	u64 m_dig_pressed_until = 0;

	bool m_place_pressed = false;
	u64 m_place_pressed_until = 0;
};

extern TouchControls *g_touchcontrols;
