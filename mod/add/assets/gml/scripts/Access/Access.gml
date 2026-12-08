// Mistria Access: screen reader output for menus.
//
// Text reaches NVDA through clipboard_set_text with a "#FOMA#" prefix.
// The SDL3.dll proxy shipped with the mod catches those calls, speaks the
// text and never touches the real clipboard.
//
// Everything said during one frame is collected and sent once, at the start
// of the next Anchor begin step, so a popup's title and body come before the
// button that gets focus, and fast focus jumps don't pile up.

#macro ACCESS global.__fom_access
#macro ACCESS_PREFIX "#FOMA#"
#macro ACCESS_VERSION "1.1"

ACCESS = {
    parts: [],             // things to say before the focused item (menu name, popup text)
    pending_node: undefined,
    last_node: undefined,
    last_node_label: "",
    last_node_value: "",
    last_spoken: "",
    last_dialogue: "",
    last_before: "",
    tutorial: undefined,    // open tutorial popup, and the page text last spoken
    tutorial_text: "",
    input_node: undefined,  // text field of an open name-entry popup
    input_text: "",
    input_popup: undefined, // the popup that owns it, so Escape can close it without applying
    input_closing: undefined, // a field just cancelled, not to be announced again while it closes
    input_opened: -1000,    // frame the current field was opened on
    notes: [],             // queued after current speech instead of interrupting
    queue_next_hover: false,
    map_loc: undefined,     // location shown on the journal map, to notice changes
    frame: 0,
    started: false,
};

// A tone pattern, "freq,ms;freq,ms" (0 Hz is a pause), played by the DLL.
function access_beep(pattern) {
    access_send("B", pattern);
}

// "Monday, Spring 3, Year 1, 9:40am. 500 tesserae. Health 100 of 100, stamina 80 of 100. Weather clear. Mistgrove Farm"
function access_status_text() {
    var parts = [];
    try {
        var t = CLOCK.time;
        var weekday = "";
        try {
            // total_days() counts from 1; the first day of the game is a Monday.
            weekday = scan_capitalize(access_humanize(day_to_string((total_days() - 1) mod Day.LEN))) + ", ";
        } catch (e) {
            weekday = "";
        }
        array_push(parts, weekday
            + local_get("misc_local/" + season_to_string(CALENDAR.season())) + " " + string(CALENDAR.day() + 1)
            + ", " + local_get("misc_local/year") + " " + string(CALENDAR.year() + 1)
            + ", " + clock_time_to_string(t));
    } catch (e) {
        access_report("status time", e);
    }
    try {
        array_push(parts, string(ARI.gold) + " tesserae");
        array_push(parts, "Health " + string(round(ARI.get_health())) + " of " + string(round(ARI.get_max_health()))
            + ", stamina " + string(round(ARI.get_stamina())) + " of " + string(round(ARI.get_max_stamina())));
    } catch (e) {
        access_report("status vitals", e);
    }
    try {
        var w = "";
        switch WEATHER.weather {
            case Weather.Calm: w = "clear"; break;
            case Weather.Inclement: w = "rain"; break;
            case Weather.HeavyInclement: w = "storm"; break;
            case Weather.Special: w = "special"; break;
        }
        if w != "" {
            array_push(parts, "Weather " + w);
        }
        array_push(parts, scan_location_name(CURRENT_LOCATION_ID));
    } catch (e) {
        access_report("status weather", e);
    }
    return access_join(parts, ". ");
}

// Send text to the screen reader right away.
//   mode "S" = interrupt and speak, "Q" = queue after current speech,
//   "X" = stop speech, "L" = write to the mod log only.
function access_send(mode, text) {
    if !is_string(text) {
        text = string(text);
    }
    clipboard_set_text(ACCESS_PREFIX + mode + text);
}

function access_log(text) {
    access_send("L", text);
}

// Queue text to be spoken with the next flush.
function access_say(text) {
    text = access_clean(text);
    if text == "" {
        return;
    }
    var n = array_length(ACCESS.parts);
    if n > 0 && ACCESS.parts[n - 1] == text {
        return;
    }
    array_push(ACCESS.parts, text);
}

function access_clean(text) {
    if text == undefined {
        return "";
    }
    if !is_string(text) {
        text = string(text);
    }
    text = string_replace_all(text, "\n", " ");
    text = string_replace_all(text, "\r", " ");
    text = string_replace_all(text, "\t", " ");
    while string_pos("  ", text) > 0 {
        text = string_replace_all(text, "  ", " ");
    }
    return string_trim(text);
}

function access_push_unique(out, t) {
    if t == "" {
        return;
    }
    var n = array_length(out);
    if n == 0 || out[n - 1] != t {
        array_push(out, t);
    }
}

// Join parts as sentences: ". " between them, unless a part already ends in
// punctuation ("...the soil." + "Next" -> "...the soil. Next").
function access_join_sentences(arr) {
    var s = "";
    for (var i = 0; i < array_length(arr); i++) {
        var part = arr[i];
        if part == "" {
            continue;
        }
        if s == "" {
            s = part;
            continue;
        }
        var last = string_char_at(s, string_length(s));
        s += ((last == "." || last == "!" || last == "?" || last == ":") ? " " : ". ") + part;
    }
    return s;
}

function access_node_alive(node) {
    return node != undefined && is_struct(node) && !node.freed && !node.marked_for_death && node.safe_enabled;
}

function access_is_text(node) {
    return node.type == NodeId.Text || node.type == NodeId.Typewriter;
}

// State shown only as a picture.
function access_sprite_state(node) {
    var spr = node[$ "sprite"];
    if spr == undefined {
        return "";
    }
    if spr == spr_ui_generic_checkbox_on {
        return "checked";
    }
    if spr == spr_ui_generic_checkbox_off {
        return "not checked";
    }
    return "";
}

// Collect every visible text in a node and its children, in tree order.
// Picture-only states (checkboxes) go to `states`.
function access_collect(node, texts, states, depth) {
    if depth > 10 || !access_node_alive(node) {
        return;
    }
    if access_is_text(node) {
        access_push_unique(texts, access_clean(node.text));
    } else {
        access_push_unique(states, access_sprite_state(node));
    }
    var kids = node.children;
    for (var i = 0; i < array_length(kids); i++) {
        access_collect(kids[i], texts, states, depth + 1);
    }
}

// Text nodes sitting directly beside `skip` under `parent`: the label of a
// value button, or of a slider whose knob is the focused node.
function access_collect_siblings(parent, skip, out) {
    var kids = parent.children;
    for (var i = 0; i < array_length(kids); i++) {
        var k = kids[i];
        if k == skip || !access_node_alive(k) || !access_is_text(k) {
            continue;
        }
        access_push_unique(out, access_clean(k.text));
    }
}

// A value that only the layout shows (a slider knob's position).
function access_widget_value(node) {
    var p = node.parent;
    if p != undefined && p[$ "sprite"] == spr_ui_journal_settings_slider_range {
        var span = p.width - node.width;
        if span > 0 {
            return string(round(clamp(node.x / span, 0, 1) * 100)) + " percent";
        }
    }
    return "";
}

// ---------------------------------------------------------------- icon-only controls

function access_starts_with(s, prefix) {
    return is_string(s) && string_pos(prefix, s) == 1;
}

function access_after(s, prefix) {
    return string_copy(s, string_length(prefix) + 1, string_length(s) - string_length(prefix));
}

function access_cosmetic_name(key) {
    var asset = PLAYER_ANIMATION_DATABASE.player_assets.get(key);
    return asset == undefined ? key : local_get(asset.name);
}

function access_slot_name(i) {
    switch i {
        case ParUiSlot.Skin: return "Skin tone";
        case ParUiSlot.Eyes: return "Eyes";
        case ParUiSlot.Hair: return "Hair";
        case ParUiSlot.FacialHair: return "Facial hair";
        case ParUiSlot.FaceGear: return "Face accessory";
        case ParUiSlot.HeadGear: return "Head accessory";
        case ParUiSlot.Top: return "Top";
        case ParUiSlot.Back: return "Back";
        case ParUiSlot.Bottom: return "Bottom";
        case ParUiSlot.Feet: return "Shoes";
    }
    return "Slot";
}

// What a customization slot is wearing right now.
function access_slot_contents(menu, i) {
    if i == ParUiSlot.Skin {
        return "tone " + string(menu.active_preset.skin_tone);
    }
    var entry = menu.active_preset.assets.find_value(function(data, slot) {
        return slot == PLAYER_ANIMATION_DATABASE.player_assets.get(data.name).ui_slot;
    }, i);
    return entry == undefined ? "empty" : access_cosmetic_name(entry.name);
}

// Text of a customization square's group heading ("Hats", "Short hair").
function access_group_heading(square) {
    var container = square.parent;
    if container == undefined || container.parent == undefined {
        return "";
    }
    var element = container.parent;
    var texts = [];
    var states = [];
    var kids = element.children;
    for (var i = 0; i < array_length(kids); i++) {
        if kids[i] != container {
            access_collect(kids[i], texts, states, 0);
        }
    }
    return access_join(texts, ", ");
}

// Labels for controls drawn only as pictures. Fills out.label (replaces the
// item's name), out.extra (added to its value) and out.before (said first,
// once, like a group heading).
function access_custom(node, out) {
    var label = node.label;
    // Shop shelves and the Buy button (Shop.gml).
    if shop_custom(node, out) {
        return;
    }
    // Inventory, storage and shop slots (Tools.gml).
    if tools_custom_slot(node, out) {
        return;
    }
    // Journal pages drawn as pictures: villagers, almanac items.
    if access_custom_relationship(node, out) || access_custom_almanac(node, out) {
        return;
    }

    var cust = ANCHOR.get_menu(Menu.Customization);
    var menu = node.source_menu;
    var menu_type = (menu != undefined && is_struct(menu)) ? menu.type : undefined;

    if cust != undefined {
        // Equipment slots on the left page.
        for (var i = 0; i < array_length(cust.slots); i++) {
            if cust.slots[i] == node {
                out.label = access_slot_name(i);
                out.extra = access_slot_contents(cust, i);
                return;
            }
        }
        if node == cust[$ "birthday_field"] {
            out.label = "Birthday";
            return;
        }
        if node == cust[$ "preset_button"] {
            out.label = "Outfit presets";
            return;
        }
        // The two turn arrows: 16 pixel buttons with the tab-switch click,
        // the left one at x 50, the right one at x 104. (The customization page
        // lives on the journal's canvas, so its nodes have no source_menu.)
        if node.tap_sound == "SoundEffects/UI/UIJournalTabSwitch" && node.width == 16 && node.height == 16
            && node.parent == cust.player_slot_root
        {
            out.label = node.x < 80 ? "Turn character left" : "Turn character right";
            return;
        }
    }

    if is_string(label) {
        switch label {
            case "name_field": out.label = "Name"; return;
            case "pronoun_field": out.label = "Pronouns"; return;
            case "farm_field": out.label = "Farm name"; return;
            case "trash": out.label = "Delete preset"; return;
            case "removal_square":
                out.label = "None";
                if cust != undefined { out.before = access_group_heading(node); }
                return;
        }
        if access_starts_with(label, "tone_") {
            var n = real(access_after(label, "tone_"));
            out.label = "Skin tone " + string(n);
            if cust != undefined && cust.active_preset.skin_tone == n {
                out.extra = "selected";
            }
            return;
        }
        if access_starts_with(label, "color_square_") {
            out.label = "Color " + access_after(label, "color_square_");
            return;
        }
        if access_starts_with(label, "body_frame_") {
            var idx = node.board_get("index");
            out.label = (idx == undefined) ? "New outfit preset" : ("Outfit preset " + string(idx + 1));
            if idx != undefined && cust != undefined && cust.ari.preset_index_selected == idx {
                out.extra = "selected";
            }
            return;
        }
        if cust != undefined && PLAYER_ANIMATION_DATABASE.player_assets.contains_key(label) {
            out.label = access_cosmetic_name(label);
            var worn = cust.active_preset.assets.find_value(function(data, key) {
                return data.name == key;
            }, label);
            if worn != undefined {
                out.extra = "wearing";
            } else if node.soft_locked {
                out.extra = "locked";
            }
            out.before = access_group_heading(node);
            return;
        }
    }

    // Calendar days: add the season, and the banner the first time.
    if menu_type == Menu.Calendar {
        out.extra = access_clean(menu.title.text);
        if menu[$ "banner"] != undefined && menu[$ "__access_banner_said"] != true {
            menu.__access_banner_said = true;
            out.before = access_clean(menu.banner.text_label.text) + ". Bracket keys change season";
        }
    }
}

// { label, value }: label is what the item is, value its current state.
function access_describe(node) {
    var own = [];
    var states = [];
    access_collect(node, own, states, 0);

    var custom = { label: "", extra: "", before: "", hide_own: false };
    access_custom(node, custom);
    if custom.label != "" {
        // A named control: its own texts are the value (a field's "Ari"),
        // unless the label already covers them (hide_own).
        var value_parts = [];
        if !custom.hide_own {
            for (var i = 0; i < array_length(own); i++) {
                access_push_unique(value_parts, own[i]);
            }
        }
        access_push_unique(value_parts, custom.extra);
        if custom.extra != "locked" && node.soft_locked {
            access_push_unique(value_parts, "unavailable");
        }
        return { label: custom.label, value: access_join(value_parts, ", "), before: custom.before };
    }

    var context = [];
    var child = node;
    var up = node.parent;
    for (var level = 0; up != undefined && level < 4; level++) {
        access_collect_siblings(up, child, context);
        // Only keep climbing while there's still nothing to call this item.
        if array_length(own) > 0 || array_length(context) > 0 {
            break;
        }
        child = up;
        up = up.parent;
    }

    var label_parts = [];
    for (var i = 0; i < array_length(context); i++) {
        access_push_unique(label_parts, context[i]);
    }
    for (var i = 0; i < array_length(own); i++) {
        access_push_unique(label_parts, own[i]);
    }
    var value_parts = states;
    access_push_unique(value_parts, access_widget_value(node));
    access_push_unique(value_parts, access_choice_info(node));
    access_push_unique(value_parts, custom.extra);
    if node.soft_locked {
        access_push_unique(value_parts, "unavailable");
    }
    return {
        label: access_join(label_parts, ", "),
        value: access_join(value_parts, ", "),
        before: custom.before,
    };
}

function access_join(arr, sep) {
    var s = "";
    for (var i = 0; i < array_length(arr); i++) {
        if arr[i] == "" {
            continue;
        }
        s = (s == "") ? arr[i] : (s + sep + arr[i]);
    }
    return s;
}

// Hook: Anchor.hover_node. Keyboard, gamepad and mouse focus all land here.
function access_on_hover(node) {
    ACCESS.pending_node = node;
}

// Queue text that shouldn't cut off speech (item pickups, notifications).
function access_notify(text) {
    text = access_clean(text);
    if text != "" {
        array_push(ACCESS.notes, text);
    }
}

// ---------------------------------------------------------------- dialogue

// Hook: TypewriterNode.play, with the line's tags filled in and its style
// markers removed. Only the dialogue box uses a typewriter, which covers NPC
// talk, cutscenes (Mist scripts) and narration/info boxes alike.
function access_on_typewriter_inner(node, text) {
    var tb = ANCHOR.get_menu(Menu.Textbox);
    if tb == undefined || tb.text != node {
        access_say(text);
        return;
    }
    var line = access_clean(text);
    if line == "" {
        return;
    }
    var name = "";
    if tb.current_speaker != undefined {
        name = access_clean(tb.namebox_text.text);
    }
    ACCESS.last_dialogue = (name == "") ? line : (name + ": " + line);
    access_say(ACCESS.last_dialogue);
    // The choices that follow a question shouldn't cut the question off.
    ACCESS.queue_next_hover = true;
}

// Hook: DingalingMenu.__create_dingaling, the level-up pop over Ari's head.
function access_on_dingaling_inner(data, level) {
    var what = "";
    if data.type == DingalingType.Heart {
        what = local_get(NPCS[data.npc_id].prototype.name) + ", heart level";
    } else {
        what = access_humanize(format("{Skill}", data.skill_id)) + " level";
        // Skill names come out lower case ("farming"); capitalize the first letter.
        what = string_upper(string_char_at(what, 1)) + string_copy(what, 2, string_length(what) - 1);
    }
    access_notify(what + " " + string(level));
}

// "Choice 2 of 3" and a romance marker for dialogue answers.
function access_choice_info(node) {
    var menu = node.source_menu;
    if menu == undefined || !is_struct(menu) || menu.type != Menu.Textbox {
        return "";
    }
    var boxes = [menu.prompt_one, menu.prompt_two, menu.prompt_three];
    for (var i = 0; i < 3; i++) {
        if boxes[i] == node {
            var s = string(i + 1) + " of " + string(menu.option_count ?? 3);
            if node.blackboard.get("pink") == true {
                s += ", heart choice";
            }
            return s;
        }
    }
    return "";
}

// Hook: Anchor.spawn_menu.
function access_on_menu_spawn_inner(menu_id, menu) {
    if menu_is_hud(menu_id) {
        return;
    }
    switch menu_id {
        case Menu.Popup:            // spoken from access_on_popup when it actually appears
        case Menu.ScreenFader:
        case Menu.Textbox:          // dialogue: later
        case Menu.FishingIndicator:
        case Menu.InfoToasts:
        case Menu.ItemToasts:
        case Menu.Toolbar:
        case Menu.Vitals:
        case Menu.InfoHud:
        case Menu.Bugger:
        case Menu.CraftingSequence:
        case Menu.RenownSequence:
        case Menu.CaldarusStatueOverlay:
        case Menu.GlyphGuide:       // on-screen button prompts
        case Menu.Dingaling:        // level-up overlay; each level-up is read from access_on_dingaling
            return;
    }
    if menu_id == Menu.Store {
        shop_announce_open(menu);      // the shop's own name and category, before its first item
        return;
    }
    access_say(access_menu_name(menu_id));
    if menu_id == Menu.Customization && menu.creation_behavior {
        access_say("Arrows move, E selects, Escape goes back. Q starts the game when you're done");
    }
}

// Hook: PopupMenu.spawn. Title and body come before the focused button.
function access_on_popup_inner(popup) {
    // Item tooltips open half a second after you land on a slot; the slot's
    // name was already said, so queue only the description and price.
    if popup[$ "is_tooltip"] == true {
        var parts = [];
        if popup.body_text != undefined {
            access_push_unique(parts, access_clean(popup.body_text.text));
        }
        if popup[$ "gold_text"] != undefined {
            access_push_unique(parts, "Sells for " + access_clean(popup.gold_text.text));
        }
        access_notify(access_join_sentences(parts));
        return;
    }
    if popup.title != undefined {
        access_say(popup.title.text);
    }
    if popup.body_text != undefined {
        access_say(popup.body_text.text);
    }
    // Tutorials: the page text is a plain text node that changes with Next/Back.
    if popup[$ "tutorial"] != undefined && popup[$ "text"] != undefined {
        ACCESS.tutorial = popup;
        ACCESS.tutorial_text = popup.text.text;
        access_say(popup.text.text);
    }
    // Name entry: the text field isn't in any pilot, so nothing would be focused.
    var input = popup[$ "name_input"];
    if input != undefined {
        ACCESS.input_node = input;
        ACCESS.input_text = input.text;
        ACCESS.input_popup = popup;
        ACCESS.input_opened = ACCESS.frame;
        access_say("Text field, " + (input.text == "" ? "empty" : input.text));
        access_say(access_input_hint());
    }
}

// Tutorial page turned: say the new page before the button that gets focus.
function access_watch_tutorial() {
    var t = ACCESS.tutorial;
    if t == undefined {
        return;
    }
    if t.close_requested || t.text.freed {
        ACCESS.tutorial = undefined;
        return;
    }
    if t.text.text != ACCESS.tutorial_text {
        ACCESS.tutorial_text = t.text.text;
        access_say(t.text.text);
    }
}

// ---------------------------------------------------------------- journal pages

// Relationships: each villager is a name beside a portrait, a heart meter and
// two checkboxes (talked today, gift given today), all pictures.
function access_custom_relationship(node, out) {
    if ANCHOR.get_menu(Menu.Relationships) == undefined {
        return false;
    }
    var npc_id = node.board_get("npc_id");
    if npc_id == undefined {
        return false;
    }
    var npc = NPCS[npc_id];
    out.hide_own = true;
    if !npc.has_met() {
        out.label = "Someone you haven't met";
        return true;
    }
    out.label = local_get(npc.prototype.name);
    var hearts = npc.heart_level();
    var bits = [];
    array_push(bits, string(hearts) + (hearts == 1 ? " heart" : " hearts"));
    array_push(bits, npc.times_spoken_today > 0 ? "talked today" : "not talked today");
    array_push(bits, npc.gift_flag ? "no gift yet today" : "gift given today");
    out.extra = access_join(bits, ", ");
    return true;
}

// Item name from its icon, for squares that show only the picture.
function access_item_name_for_sprite(spr) {
    static cache = undefined;
    if cache == undefined {
        cache = {};
        for (var i = 0; i < array_length(ITEM_PROTOTYPES); i++) {
            var p = ITEM_PROTOTYPES[i];
            if p == undefined || p[$ "icon_sprite"] == undefined {
                continue;
            }
            var k = string(p.icon_sprite);
            if cache[$ k] == undefined {
                cache[$ k] = local_get(p.name_key);
            }
        }
    }
    return cache[$ string(spr)];
}

// Almanac: a grid of item icons; a lock stands for an item not found yet.
function access_custom_almanac(node, out) {
    if ANCHOR.get_menu(Menu.Almanac) == undefined {
        return false;
    }
    var kids = node.children;
    for (var i = 0; i < array_length(kids); i++) {
        var spr = kids[i][$ "sprite"];
        if spr == undefined {
            continue;
        }
        if spr == spr_ui_generic_lock_icon {
            out.label = "Not found yet";
            return true;
        }
        var name = access_item_name_for_sprite(spr);
        if name != undefined {
            out.label = name;
            return true;
        }
    }
    return false;
}

// The map page: arrows move between places, with nothing to focus. Say the
// place when it changes, with who is there.
function access_map_location_of(loc_id) {
    if loc_id == undefined {
        return undefined;
    }
    var loc = LOCATIONS[loc_id];
    if loc != undefined && loc[$ "map_location"] != undefined {
        return loc.map_location;
    }
    return loc_id;
}

function access_map_residents(loc) {
    var out = [];
    var unmet = 0;
    for (var i = 0; i < NpcId.LEN; i++) {
        if !npc_is_unlocked(i) {
            continue;
        }
        var npc = NPCS[i];
        var lp = npc[$ "location_position"];
        if lp == undefined || access_map_location_of(lp[$ "location_id"]) != loc {
            continue;
        }
        if npc.has_met() {
            array_push(out, local_get(npc.prototype.name));
        } else {
            unmet += 1;
        }
    }
    if unmet == 1 {
        array_push(out, "someone you haven't met");
    } else if unmet > 1 {
        array_push(out, string(unmet) + " people you haven't met");
    }
    return out;
}

function access_watch_map() {
    var m = ANCHOR.get_menu(Menu.Map);
    if m == undefined {
        ACCESS.map_loc = undefined;
        return;
    }
    var loc = m[$ "selected_location_id"];
    if loc == undefined || loc == ACCESS.map_loc {
        return;
    }
    var first = ACCESS.map_loc == undefined;
    ACCESS.map_loc = loc;
    var parts = [scan_location_name(loc)];
    if access_map_location_of(CURRENT_LOCATION_ID) == loc {
        array_push(parts, "You are here");
    }
    var people = access_map_residents(loc);
    if array_length(people) > 0 {
        array_push(parts, "Here: " + access_join(people, ", "));
    }
    if first {
        array_push(parts, "Arrows move between places");
    }
    access_say(access_join(parts, ". "));
}

// The end-of-day screen after sleeping: a date, the day's earnings, and two
// buttons (Summary on Escape, Next day on E). Its nodes appear a moment
// after the menu, once the screen has faded, so it's announced from here.
function access_watch_eod() {
    var m = ANCHOR.get_menu(Menu.Eod);
    if m == undefined || m[$ "next_day_button"] == undefined || m[$ "__access_said"] == true {
        return;
    }
    m.__access_said = true;
    var date = local_get("misc_local/" + season_to_string(CALENDAR.season())) + " " + string(CALENDAR.day() + 1)
        + ", " + local_get("misc_local/year") + " " + string(CALENDAR.year() + 1);
    var parts = [date];
    var gold = m[$ "gold_earned"] ?? 0;
    var renown = m[$ "renown_earned"] ?? 0;
    if gold == 0 && renown == 0 {
        array_push(parts, "Nothing sold today");
    } else {
        array_push(parts, "Earned " + string(gold) + " tesserae and " + string(renown) + " renown");
    }
    array_push(parts, "E starts the next day. Escape shows or hides the summary");
    access_say(access_join(parts, ". "));
}

function access_input_hint() {
    return "Backspace deletes, Enter confirms, Escape cancels, F2 reads the text";
}

// The popup whose text field this is, found among the open menus.
function access_popup_owning(input) {
    var menus = ANCHOR.open_menus;
    for (var i = 0; i < menus.count(); i++) {
        var m = menus.get(i);
        if m != undefined && m[$ "name_input"] == input {
            return m;
        }
    }
    return undefined;
}

// Name entry echo: say what Backspace removed (NVDA already echoes typed letters).
function access_watch_input() {
    var input = ACCESS.input_node;
    // Any text field anywhere: a node taking typed input registers itself as
    // ANCHOR.text_input_node. Popups announce theirs on spawn (above); this
    // catches the rest, such as the creation name field or a chest's name.
    var active = ANCHOR[$ "text_input_node"];
    if active != undefined && active != input && active != ACCESS.input_closing
        && !active.freed && !active.marked_for_death
    {
        ACCESS.input_node = active;
        ACCESS.input_text = active.text;
        ACCESS.input_popup = access_popup_owning(active);
        ACCESS.input_opened = ACCESS.frame;
        access_say("Text field, " + (active.text == "" ? "empty" : active.text));
        access_say(access_input_hint());
        return;
    }
    if input == undefined {
        return;
    }
    if input.freed || input.marked_for_death {
        ACCESS.input_node = undefined;
        ACCESS.input_popup = undefined;
        return;
    }
    // Escape: back out. The game mutes every key but Enter while a field is
    // taking text, so this is the mod's own cancel: the field is emptied and
    // the popup closed, and an empty field is what the game treats as "no
    // change" (the name or farm name keeps its old value).
    if keyboard_check_pressed(vk_escape) && ACCESS.input_popup != undefined {
        var popup = ACCESS.input_popup;
        ACCESS.input_node = undefined;
        ACCESS.input_popup = undefined;
        ACCESS.input_closing = input;
        input.set_text("");
        popup.close();
        access_say("Cancelled");
        return;
    }
    // The key that opened the field (E) can land in it as a typed "e" on the
    // same frame, depending on how quickly it was released. That is never
    // something the player typed, so it's taken back out.
    if ACCESS.frame - ACCESS.input_opened <= 10 && input.text == ACCESS.input_text + "e" {
        input.set_text(ACCESS.input_text);
        return;
    }
    var now = input.text;
    var was = ACCESS.input_text;
    if now == was {
        return;
    }
    var n = string_length(now);
    var w = string_length(was);
    if n < w && string_copy(was, 1, n) == now {
        var gone = string_copy(was, n + 1, w - n);
        access_say(gone == " " ? "space" : gone);
        if n == 0 {
            access_say("empty");
        }
    }
    ACCESS.input_text = now;
}

function access_menu_name(menu_id) {
    switch menu_id {
        case Menu.Title: return "Main menu";
        case Menu.Load: return "Load game";
        case Menu.Settings: return "Settings";
        case Menu.Credits: return "Credits";
        case Menu.Player: return "Player menu";
        case Menu.QuestLog: return "Quest log";
        case Menu.Customization: return "Character customization";
        case Menu.Eod: return "End of day";
        case Menu.FarmBuildingSelection: return "Farm buildings";
        case Menu.SellAnimals: return "Sell animals";
        case Menu.Calendar: return "Calendar";
    }
    var name = access_humanize(menu_to_string(menu_id));
    return string_upper(string_char_at(name, 1)) + string_copy(name, 2, string_length(name) - 1);
}

// "QuestLog" -> "Quest log", "glyph_guide" -> "glyph guide"
function access_humanize(name) {
    if !is_string(name) {
        return string(name);
    }
    name = string_replace_all(name, "_", " ");
    var out = "";
    for (var i = 1; i <= string_length(name); i++) {
        var c = string_char_at(name, i);
        var code = ord(c);
        if i > 1 && code >= 65 && code <= 90 {
            out += " " + string_lower(c);
        } else {
            out += c;
        }
    }
    return out;
}

// Hook: start of Anchor.on_begin_step, once per frame.
// ---------------------------------------------------------------- guarded entry points
//
// A runtime error in GML closes the game, so every hook the game calls goes
// through one of these. A mod bug is written to mistria_access.log and skipped.

function access_report(where, e) {
    var msg = is_struct(e) && e[$ "message"] != undefined ? e.message : string(e);
    access_log("ERROR in " + where + ": " + msg);
}

function access_on_typewriter(node, text) {
    try { access_on_typewriter_inner(node, text); } catch (e) { access_report("typewriter", e); }
}

function access_on_dingaling(data, level) {
    try { access_on_dingaling_inner(data, level); } catch (e) { access_report("dingaling", e); }
}

function access_on_menu_spawn(menu_id, menu) {
    try { access_on_menu_spawn_inner(menu_id, menu); } catch (e) { access_report("menu spawn", e); }
}

function access_on_popup(popup) {
    try { access_on_popup_inner(popup); } catch (e) { access_report("popup", e); }
}

function access_step() {
    try {
        access_step_inner();
    } catch (e) {
        // Drop whatever caused it so the same error doesn't repeat every frame.
        ACCESS.pending_node = undefined;
        ACCESS.last_node = undefined;
        ACCESS.input_node = undefined;
        ACCESS.parts = [];
        access_report("step", e);
    }
}

function access_step_inner() {
    ACCESS.frame += 1;
    if !ACCESS.started {
        ACCESS.started = true;
        access_log("GML module running");
        access_say("Mistria Access " + ACCESS_VERSION);     // the game has started
    }

    // F1: repeat the last dialogue line. F2: repeat the focused item.
    if keyboard_check_pressed(vk_f1) {
        access_say(ACCESS.last_dialogue != "" ? ACCESS.last_dialogue : "No dialogue yet");
    }
    access_watch_input();
    access_watch_tutorial();
    access_watch_map();
    access_watch_eod();
    try { fishing_step(); } catch (e) { access_report("fishing step", e); }
    try { shop_step(); } catch (e) { access_report("shop step", e); }
    // F4: the day, time, money, health, stamina and weather.
    if keyboard_check_pressed(vk_f4) {
        access_say(access_status_text());
    }
    // F3 in a menu: details of the focused slot (in the world, Tools.gml handles it).
    if keyboard_check_pressed(vk_f3) && !scan_active() {
        if !tools_menu_details() {
            access_say("No details");
        }
    }
    if keyboard_check_pressed(vk_f2) {
        var cur = ANCHOR.current_hovered_node;
        if ACCESS.input_node != undefined {
            var t = ACCESS.input_node.text;
            access_say("Text field, " + (t == "" ? "empty" : t));
        } else if cur != undefined && !cur.freed {
            var d = access_describe(cur);
            access_say(access_join([d.label, d.value], ", "));
        } else {
            access_say("Nothing focused");
        }
    }

    // Object scanner and auto-walk (Scanner.gml, AutoWalk.gml).
    try {
        scan_step();
    } catch (e) {
        SCAN.walk = undefined;
        access_report("scanner", e);
    }
    // Controller D-pad: the scanner's during plain play, the game's in any menu (Gamepad.gml).
    try {
        pad_step();
    } catch (e) {
        access_report("gamepad", e);
    }

    var node = ACCESS.pending_node;
    ACCESS.pending_node = undefined;

    // A hover arriving on its own right after a dialogue line (the answer
    // choices sliding in) waits for the line instead of interrupting it.
    var hover_mode = "S";
    if node != undefined {
        if array_length(ACCESS.parts) == 0 && ACCESS.queue_next_hover {
            hover_mode = "Q";
        }
        ACCESS.queue_next_hover = false;
    }

    if node != undefined && is_struct(node) && !node.freed {
        var d = access_describe(node);
        ACCESS.last_node = node;
        ACCESS.last_node_label = d.label;
        ACCESS.last_node_value = d.value;
        // Group headings are said when you move into a new group.
        if d.before != "" && d.before != ACCESS.last_before {
            access_say(d.before);
        }
        ACCESS.last_before = d.before;
        var label = d.label;
        if label == "" && node.label != undefined {
            // An automatic name ("scroller element 1") means a list row with
            // nothing visible in it, such as the end-of-day receipt while it
            // is hidden. Say nothing rather than the internal name.
            var raw = string(node.label);
            if access_starts_with(raw, "scroller") && d.value == "" {
                return;
            }
            label = access_humanize(raw);
        }
        access_say(access_join([label, d.value], ", "));
    } else if ACCESS.last_node != undefined && (ACCESS.frame mod 6) == 0 {
        // Same item still focused: speak again if it changed
        // (a slider moving, a checkbox toggled, a value button cycling).
        var cur = ACCESS.last_node;
        if cur.freed || !cur.in_hover {
            ACCESS.last_node = undefined;
        } else {
            var d = access_describe(cur);
            if d.label != ACCESS.last_node_label {
                access_say(access_join([d.label, d.value], ", "));
            } else if d.value != ACCESS.last_node_value {
                access_say(d.value);
            }
            ACCESS.last_node_label = d.label;
            ACCESS.last_node_value = d.value;
        }
    }

    if array_length(ACCESS.parts) > 0 {
        var msg = access_join_sentences(ACCESS.parts);
        ACCESS.parts = [];
        if msg != "" {
            ACCESS.last_spoken = msg;
            access_send(hover_mode, msg);
        }
    }

    if array_length(ACCESS.notes) > 0 {
        var note = access_join(ACCESS.notes, ". ");
        ACCESS.notes = [];
        access_send("Q", note);
    }
}
