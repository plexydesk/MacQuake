// in_macos.m -- macOS input handling

#import <Cocoa/Cocoa.h>
#import <GameController/GameController.h>

#include "quakedef.h"

cvar_t m_filter = {"m_filter","0", true};
cvar_t _windowed_mouse = {"_windowed_mouse","1", true};

// Gamepad knobs, live via defaults/config
cvar_t pad_enable = {"pad_enable","1", true};
cvar_t pad_deadzone = {"pad_deadzone","0.30", true};
cvar_t pad_look = {"pad_look","120", true};

#pragma mark - Gamepad (GCController)

static GCController *pad_controller = nil;
static int pad_move_held = 0;	// movement commands currently held
static int pad_btn_held = 0;	// action buttons currently held
static int pad_menu_held = 0;	// menu keys currently held

#define PAD_MOVE_FWD	1
#define PAD_MOVE_BACK	2
#define PAD_MOVE_LEFT	4
#define PAD_MOVE_RIGHT	8

#define PAD_BTN_ATTACK	1
#define PAD_BTN_JUMP	2
#define PAD_BTN_USE	4
#define PAD_BTN_NEXTWP	8

#define PAD_MENU_OPEN	1
#define PAD_MENU_UP	2
#define PAD_MENU_DOWN	4
#define PAD_MENU_LEFT	8
#define PAD_MENU_RIGHT	16

// Queue +cmd / -cmd on a press / release edge
static void PadCmdEdge (int now, int then, int bit, const char *cmd)
{
	char buf[32];

	if ((now & bit) && !(then & bit)) {
		sprintf (buf, "+%s\n", cmd);
		Cbuf_AddText (buf);
	}
	if (!(now & bit) && (then & bit)) {
		sprintf (buf, "-%s\n", cmd);
		Cbuf_AddText (buf);
	}
}

// Release everything held, so a disconnect or shutdown never leaves a key down
static void PadReleaseAll (void)
{
	PadCmdEdge (0, pad_move_held, PAD_MOVE_FWD, "forward");
	PadCmdEdge (0, pad_move_held, PAD_MOVE_BACK, "back");
	PadCmdEdge (0, pad_move_held, PAD_MOVE_LEFT, "moveleft");
	PadCmdEdge (0, pad_move_held, PAD_MOVE_RIGHT, "moveright");
	PadCmdEdge (0, pad_btn_held, PAD_BTN_ATTACK, "attack");
	PadCmdEdge (0, pad_btn_held, PAD_BTN_JUMP, "jump");
	PadCmdEdge (0, pad_btn_held, PAD_BTN_USE, "use");
	if (pad_menu_held & PAD_MENU_OPEN)
		Key_Event (K_ESCAPE, false);
	if (pad_menu_held & PAD_MENU_UP)
		Key_Event (K_UPARROW, false);
	if (pad_menu_held & PAD_MENU_DOWN)
		Key_Event (K_DOWNARROW, false);
	if (pad_menu_held & PAD_MENU_LEFT)
		Key_Event (K_LEFTARROW, false);
	if (pad_menu_held & PAD_MENU_RIGHT)
		Key_Event (K_RIGHTARROW, false);
	pad_move_held = pad_btn_held = pad_menu_held = 0;
}

static void IN_GamepadPoll (void)
{
	GCExtendedGamepad *ext;
	float lx, ly, rx, ry, dz;
	int move = 0, btn = 0, menu = 0;
	int prev_btn;

	prev_btn = pad_btn_held;

	if (!pad_enable.value)
		return;

	if (!pad_controller) {
		pad_controller = [GCController.controllers firstObject];
		if (pad_controller)
			Con_Printf ("Gamepad: %s connected\n", pad_controller.vendorName.UTF8String);
		return;
	}

	if (![GCController.controllers containsObject:pad_controller]) {
		PadReleaseAll ();
		pad_controller = nil;
		return;
	}

	ext = pad_controller.extendedGamepad;
	if (!ext)
		return;

	lx = ext.leftThumbstick.xAxis.value;
	ly = ext.leftThumbstick.yAxis.value;
	rx = ext.rightThumbstick.xAxis.value;
	ry = ext.rightThumbstick.yAxis.value;
	dz = pad_deadzone.value;

	if (ly > dz)
		move |= PAD_MOVE_FWD;
	if (ly < -dz)
		move |= PAD_MOVE_BACK;
	if (lx > dz)
		move |= PAD_MOVE_RIGHT;
	if (lx < -dz)
		move |= PAD_MOVE_LEFT;

	if (ext.buttonA.isPressed)
		btn |= PAD_BTN_JUMP;
	if (ext.buttonB.isPressed)
		btn |= PAD_BTN_USE;
	if (ext.rightShoulder.isPressed)
		btn |= PAD_BTN_NEXTWP;
	if (ext.rightTrigger.value > 0.5)
		btn |= PAD_BTN_ATTACK;

	if (ext.buttonMenu.isPressed)
		menu |= PAD_MENU_OPEN;
	if (ext.dpad.up.isPressed)
		menu |= PAD_MENU_UP;
	if (ext.dpad.down.isPressed)
		menu |= PAD_MENU_DOWN;
	if (ext.dpad.left.isPressed)
		menu |= PAD_MENU_LEFT;
	if (ext.dpad.right.isPressed)
		menu |= PAD_MENU_RIGHT;

	PadCmdEdge (move, pad_move_held, PAD_MOVE_FWD, "forward");
	PadCmdEdge (move, pad_move_held, PAD_MOVE_BACK, "back");
	PadCmdEdge (move, pad_move_held, PAD_MOVE_LEFT, "moveleft");
	PadCmdEdge (move, pad_move_held, PAD_MOVE_RIGHT, "moveright");
	pad_move_held = move;

	PadCmdEdge (btn, pad_btn_held, PAD_BTN_ATTACK, "attack");
	PadCmdEdge (btn, pad_btn_held, PAD_BTN_JUMP, "jump");
	PadCmdEdge (btn, pad_btn_held, PAD_BTN_USE, "use");
	if ((btn & PAD_BTN_NEXTWP) && !(pad_btn_held & PAD_BTN_NEXTWP))
		Cbuf_AddText ("impulse 10\n");
	pad_btn_held = btn;

	// The menu activates on Return only, so A and B confirm while it is up;
	// in game they stay jump and use
	if (key_dest == key_menu) {
		qboolean conf = (btn & (PAD_BTN_JUMP | PAD_BTN_USE)) != 0;
		qboolean prevconf = (prev_btn & (PAD_BTN_JUMP | PAD_BTN_USE)) != 0;
		if (conf && !prevconf)
			Key_Event (K_ENTER, true);
		if (!conf && prevconf)
			Key_Event (K_ENTER, false);
	}

	// Start opens or closes the menu; the dpad steers it only while it is up,
	// because in game the arrows belong to the movement binds.
	// The up edge is mandatory: keys.c counts autorepeats and only clears
	// the counter on a release, so a down-only edge works exactly once.
	if (menu != pad_menu_held) {
		if ((menu & PAD_MENU_OPEN) && !(pad_menu_held & PAD_MENU_OPEN))
			Key_Event (K_ESCAPE, true);
		if (!(menu & PAD_MENU_OPEN) && (pad_menu_held & PAD_MENU_OPEN))
			Key_Event (K_ESCAPE, false);
		if (key_dest == key_menu) {
			if ((menu & PAD_MENU_UP) && !(pad_menu_held & PAD_MENU_UP))
				Key_Event (K_UPARROW, true);
			if (!(menu & PAD_MENU_UP) && (pad_menu_held & PAD_MENU_UP))
				Key_Event (K_UPARROW, false);
			if ((menu & PAD_MENU_DOWN) && !(pad_menu_held & PAD_MENU_DOWN))
				Key_Event (K_DOWNARROW, true);
			if (!(menu & PAD_MENU_DOWN) && (pad_menu_held & PAD_MENU_DOWN))
				Key_Event (K_DOWNARROW, false);
			if ((menu & PAD_MENU_LEFT) && !(pad_menu_held & PAD_MENU_LEFT))
				Key_Event (K_LEFTARROW, true);
			if (!(menu & PAD_MENU_LEFT) && (pad_menu_held & PAD_MENU_LEFT))
				Key_Event (K_LEFTARROW, false);
			if ((menu & PAD_MENU_RIGHT) && !(pad_menu_held & PAD_MENU_RIGHT))
				Key_Event (K_RIGHTARROW, true);
			if (!(menu & PAD_MENU_RIGHT) && (pad_menu_held & PAD_MENU_RIGHT))
				Key_Event (K_RIGHTARROW, false);
		}
		pad_menu_held = menu;
	}

	// Right stick looks directly at the view angles, pad_look being degrees
	// per second at full deflection, so it is frame-rate independent and
	// works without +mlook
	if (rx > dz || rx < -dz || ry > dz || ry < -dz) {
		cl.viewangles[YAW] -= pad_look.value * rx * host_frametime;
		cl.viewangles[PITCH] -= pad_look.value * ry * host_frametime;
		if (cl.viewangles[PITCH] > 80)
			cl.viewangles[PITCH] = 80;
		if (cl.viewangles[PITCH] < -70)
			cl.viewangles[PITCH] = -70;
	}
}

// Called from Sys_SendKeyEvents while SCR_ModalMessage spins (key_count ==
// -1): the normal IN_Commands poll is blocked inside the dialog, so answer
// it here. A = yes, B = no, Start = escape. The first sample of each spin
// is only a baseline, because the button that opened the dialog is usually
// still down and must not answer it
void IN_ModalKeys (qboolean active)
{
	static int modal_prev = -1;
	GCExtendedGamepad *ext;
	int now = 0;

	if (!active) {
		modal_prev = -1;
		return;
	}

	if (!pad_enable.value || !pad_controller)
		return;
	if (![GCController.controllers containsObject:pad_controller])
		return;

	ext = pad_controller.extendedGamepad;
	if (!ext)
		return;

	if (ext.buttonA.isPressed)
		now |= 1;
	if (ext.buttonB.isPressed)
		now |= 2;
	if (ext.buttonMenu.isPressed)
		now |= 4;

	if (modal_prev < 0) {
		modal_prev = now;
		return;
	}

	if ((now & 1) && !(modal_prev & 1)) {
		Key_Event ('y', true);
		Key_Event ('y', false);
	}
	if ((now & 2) && !(modal_prev & 2)) {
		Key_Event ('n', true);
		Key_Event ('n', false);
	}
	if ((now & 4) && !(modal_prev & 4)) {
		Key_Event (K_ESCAPE, true);
		Key_Event (K_ESCAPE, false);
	}
	modal_prev = now;
}


// Mouse state (from vid_macos.m)
extern float mouse_x, mouse_y;
extern float old_mouse_x, old_mouse_y;
extern int mouse_buttons;
extern int mouse_buttonstate;
extern int mouse_oldbuttonstate;
extern qboolean mouse_avail;

void IN_Init(void)
{
	Cvar_RegisterVariable(&m_filter);
	Cvar_RegisterVariable(&_windowed_mouse);
	Cvar_RegisterVariable(&pad_enable);
	Cvar_RegisterVariable(&pad_deadzone);
	Cvar_RegisterVariable(&pad_look);

	if (COM_CheckParm("-nomouse"))
		return;

	mouse_x = mouse_y = 0.0;
	mouse_avail = true;
}

void IN_Shutdown(void)
{
	PadReleaseAll ();
	mouse_avail = false;
}

void IN_Commands(void)
{
	int i;

	IN_GamepadPoll ();

	if (!mouse_avail) return;

	for (i = 0; i < mouse_buttons; i++) {
		if ((mouse_buttonstate & (1<<i)) && !(mouse_oldbuttonstate & (1<<i)))
			Key_Event(K_MOUSE1 + i, true);

		if (!(mouse_buttonstate & (1<<i)) && (mouse_oldbuttonstate & (1<<i)))
			Key_Event(K_MOUSE1 + i, false);
	}
	mouse_oldbuttonstate = mouse_buttonstate;
}

void IN_Move(usercmd_t *cmd)
{
	if (!mouse_avail)
		return;

	if (m_filter.value) {
		mouse_x = (mouse_x + old_mouse_x) * 0.5;
		mouse_y = (mouse_y + old_mouse_y) * 0.5;
	}

	old_mouse_x = mouse_x;
	old_mouse_y = mouse_y;

	mouse_x *= sensitivity.value;
	mouse_y *= sensitivity.value;

	if ((in_strafe.state & 1) || (lookstrafe.value && (in_mlook.state & 1)))
		cmd->sidemove += m_side.value * mouse_x;
	else
		cl.viewangles[YAW] -= m_yaw.value * mouse_x;

	if (in_mlook.state & 1)
		V_StopPitchDrift();

	if ((in_mlook.state & 1) && !(in_strafe.state & 1)) {
		cl.viewangles[PITCH] += m_pitch.value * mouse_y;
		if (cl.viewangles[PITCH] > 80)
			cl.viewangles[PITCH] = 80;
		if (cl.viewangles[PITCH] < -70)
			cl.viewangles[PITCH] = -70;
	} else {
		if ((in_strafe.state & 1) && noclip_anglehack)
			cmd->upmove -= m_forward.value * mouse_y;
		else
			cmd->forwardmove -= m_forward.value * mouse_y;
	}

	mouse_x = mouse_y = 0.0;
}

void IN_ClearStates(void)
{
	mouse_x = mouse_y = 0.0;
	mouse_buttonstate = mouse_oldbuttonstate = 0;
}
