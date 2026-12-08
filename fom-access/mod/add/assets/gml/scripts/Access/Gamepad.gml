// Mistria Access: controller support for the scanner.
//
// The D-pad and the left stick both move Ari, so out in the world the D-pad
// is free for the scanner, and the stick still walks:
//   Left / Right   previous or next category
//   Up / Down      previous or next object, nearest first
// Holding a direction for half a second does more:
//   hold Up        where the selected object is          (Home)
//   hold Down      walk to it                             (Ctrl+Home)
//   hold Left      what's in front of you                 (End)
//   hold Right     details of the held item               (F3)
// In menus and dialogue the D-pad stays the game's, so nothing else changes.
//
// The D-pad is read from INPUT.raw_gp_buttons right after INPUT.begin_frame
// fills it, then cleared, so the game's Up/Down/Left/Right bindings don't
// see it. A tap acts on release, so a hold doesn't first move the selection.

#macro PAD_HOLD_FRAMES 30

#macro GPAD global.__fom_gamepad
GPAD = {
    idx: undefined,                     // positions of the four D-pad buttons in GAMEPAD_BUTTONS
    held: [0, 0, 0, 0],                 // frames each direction has been down
    fired: [false, false, false, false],// the hold action already ran for this press
    avail: undefined,                   // whether the scanner had the D-pad last frame
};

function pad_indices() {
    if GPAD.idx == undefined {
        var want = [gp_padu, gp_padd, gp_padl, gp_padr];
        var out = [-1, -1, -1, -1];
        for (var i = 0; i < array_length(GAMEPAD_BUTTONS); i++) {
            for (var j = 0; j < 4; j++) {
                if GAMEPAD_BUTTONS[i] == want[j] {
                    out[j] = i;
                }
            }
        }
        GPAD.idx = out;
    }
    return GPAD.idx;
}

function pad_tap(d) {
    switch d {
        case 0: scan_change_item(-1); break;
        case 1: scan_change_item(1); break;
        case 2: scan_change_category(-1); break;
        case 3: scan_change_category(1); break;
    }
}

function pad_hold(d) {
    switch d {
        case 0: scan_report_selected(); break;
        case 1: walk_start(); break;
        case 2: access_say(tools_facing_text()); break;
        case 3: tools_say_held_details(); break;
    }
}

// The D-pad belongs to the scanner only during plain play: in the world, no
// cutscene or dialogue, no menu open other than the HUD, and no UI pilot
// waiting for arrow input (the journal, a shop, a chest, a popup's buttons).
// The moment any of those appears the game gets the D-pad back; when it
// closes, the scanner has it again.
// Menus that are only overlays during play: they take no arrow input.
function pad_is_overlay_menu(type) {
    switch type {
        case Menu.Toolbar:
        case Menu.InfoHud:
        case Menu.Vitals:
        case Menu.Mines:
        case Menu.ScreenFader:
        case Menu.InfoToasts:
        case Menu.ItemToasts:
        case Menu.GlyphGuide:
        case Menu.Dingaling:
        case Menu.CraftingSequence:
        case Menu.RenownSequence:
        case Menu.CaldarusStatueOverlay:
        case Menu.Bugger:
            return true;
    }
    return false;
}

// "" when the scanner may have the D-pad, otherwise why not.
function pad_blocker() {
    if !scan_active() {
        return "paused";
    }
    if ANCHOR[$ "active_pilot"] != undefined {
        return "pilot";
    }
    var menus = ANCHOR.open_menus;
    for (var i = 0; i < menus.count(); i++) {
        var m = menus.get(i);
        if m == undefined || m[$ "type"] == undefined {
            continue;
        }
        if !pad_is_overlay_menu(m.type) {
            return "menu " + string(menu_to_string(m.type));
        }
    }
    return "";
}

function pad_available() {
    return pad_blocker() == "";
}

// Called every frame from access_step.
function pad_step() {
    var raw = INPUT[$ "raw_gp_buttons"];
    if raw == undefined {
        return;
    }
    var why = pad_blocker();
    var avail = why == "";
    if avail != GPAD[$ "avail"] {
        GPAD.avail = avail;
        access_log(avail ? "D-pad: scanner" : ("D-pad: game (" + why + ")"));
    }
    if !avail {
        for (var d = 0; d < 4; d++) {
            GPAD.held[d] = 0;
            GPAD.fired[d] = false;
        }
        return;
    }
    var idx = pad_indices();
    for (var d = 0; d < 4; d++) {
        var i = idx[d];
        if i < 0 {
            continue;
        }
        var status = raw[i];
        if status == DigitalStatus.Off {
            GPAD.held[d] = 0;
            GPAD.fired[d] = false;
            continue;
        }
        // Keep the direction away from the game for this frame.
        raw[i] = DigitalStatus.Off;
        if has_flag(status, DigitalStatus.Released) {
            if !GPAD.fired[d] {
                pad_tap(d);
            }
            GPAD.held[d] = 0;
            GPAD.fired[d] = false;
            continue;
        }
        if has_flag(status, DigitalStatus.On) {
            GPAD.held[d] += 1;
            if !GPAD.fired[d] && GPAD.held[d] >= PAD_HOLD_FRAMES {
                GPAD.fired[d] = true;
                pad_hold(d);
            }
        }
    }
}
