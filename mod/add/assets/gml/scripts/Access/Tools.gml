// Mistria Access: inventory, toolbar and tool targets.
//
//   Toolbar changes (1-0, mouse wheel, Tab)  say the held item
//   End                                      what's in front of you (the tile your tool hits)
//   F3                                       details of the focused slot, or of the held item
//
// Inventory slots are labelled in access_custom (Access.gml) from the
// "access_slot" board entry that edits.txt adds in InventoryMenu.build.

#macro TOOLS global.__fom_tools
TOOLS = {
    held_index: undefined,
    pending_index: undefined,   // a slot change waiting to be announced once the hotbar stops moving
    pending_frames: 0,
    near_text: "",              // the thing last announced as Ari walked up to it
    // Shop counters, stalls and the like, per room. Walking every interactable
    // instance each tick (hundreds of node renderers on the farm) cost frames.
    inter_room: undefined,
    inter_frame: -100000,
    inter_list: [],
};

#macro TOOLS_HOTBAR_SETTLE 8        // frames the held slot must stay put before it's spoken

// The room's real interactables, without doors, node renderers, people and animals.
function tools_interactables() {
    if TOOLS.inter_room != room() || ACCESS.frame - TOOLS.inter_frame > 600 {
        var out = [];
        var list = instances_of_object(par_interactable);
        for (var i = 0; i < array_length(list); i++) {
            var inst = list[i];
            if inst.object_index == obj_door || inst.object_index == obj_node_renderer
                || inst[$ "npc_id"] != undefined || inst[$ "me"] != undefined
            {
                continue;
            }
            array_push(out, inst);
        }
        TOOLS.inter_list = out;
        TOOLS.inter_room = room();
        TOOLS.inter_frame = ACCESS.frame;
    }
    return TOOLS.inter_list;
}

// "Wood, 12" / "Copper Hoe"
function tools_item_text(item, count) {
    if item == undefined || count <= 0 {
        return "Empty";
    }
    var name = item.get_display_name();
    return count > 1 ? (name + ", " + string(count)) : name;
}

function tools_item_details(item) {
    if item == undefined {
        return "";
    }
    var parts = [];
    var desc = access_clean(item.get_display_description());
    if desc != "" {
        array_push(parts, desc);
    }
    if item.prototype[$ "soulbind"] == undefined {
        var value = item.bin_value();
        if value != undefined && value > 0 {
            array_push(parts, "Sells for " + string(round(value)));
        }
    }
    return access_join_sentences(parts);
}

// ---------------------------------------------------------------- inventory slots

// Equipment slots only take one kind of item.
function tools_slot_kind(slot) {
    var tags = slot.required_tags;
    if tags.is_empty() { return ""; }
    if tags.contains("head") { return "Head slot"; }
    if tags.contains("chest") { return "Chest slot"; }
    if tags.contains("legs") { return "Legs slot"; }
    if tags.contains("boots") { return "Boots slot"; }
    if tags.contains("accessory") { return "Accessory slot"; }
    return "";
}

// Fills access_custom's out for an inventory square; returns true if it was one.
function tools_custom_slot(node, out) {
    var slot = node.board_get("access_slot");
    if slot == undefined {
        return false;
    }
    var kind = tools_slot_kind(slot);
    var text = tools_item_text(slot.item, slot.count);
    out.label = kind == "" ? text : (kind + ", " + text);
    var menu = node.board_get("access_inventory_menu");
    if kind == "" {
        // In a storage chest, the chest's own squares are told apart from the backpack.
        var where = "slot ";
        var storage = ANCHOR.get_menu(Menu.Storage);
        if menu != undefined && storage != undefined && storage[$ "left_menu"] == menu {
            where = "chest slot ";
        }
        var store = ANCHOR.get_menu(Menu.Store);
        if menu != undefined && store != undefined && store[$ "basket_ui"] == menu {
            where = "basket slot ";
        }
        out.extra = where + string(slot.index + 1);
    }
    if menu != undefined && menu[$ "hand"] != undefined {
        var hand = menu.hand.slot(0);
        if hand.count > 0 {
            out.extra = (out.extra == "" ? "" : out.extra + ", ") + "holding " + tools_item_text(hand.item, hand.count);
        }
    }
    if node.board_get("soft_locked") == true {
        out.extra = (out.extra == "" ? "" : out.extra + ", ") + "can't use here";
    }
    return true;
}

// ---------------------------------------------------------------- the tile in front

function tools_ground_text(g, ni) {
    switch g.node_terrain_kind[ni] {
        case TerrainKind.Water: return "water";
        case TerrainKind.Lava: return "lava";
        case TerrainKind.Ground:
            switch g.node_terrain_ground_kind[ni] {
                case GroundKind.Grass: return "grass";
                case GroundKind.RiverBank: return "riverbank";
                case GroundKind.Dirt: return "dirt";
                case GroundKind.Soil:
                    return g.node_terrain_is_watered[ni] ? "tilled soil, watered" : "tilled soil, dry";
            }
            return "ground";
    }
    return "nothing";
}

function tools_facing_text() {
    var g = GRID;
    var c = obj_ari.cell_select;
    if g == undefined || c == undefined {
        return "Nothing";
    }
    var cx = c.x;
    var cy = c.y;
    if cx < 0 || cy < 0 || cx >= g.dims.x || cy >= g.dims.y {
        return "Edge of the area";
    }
    var ni = cy * g.dims.x + cx;
    var parts = [];
    if g.node_object_id[ni] != undefined && g.node_parent[ni] != undefined {
        var node = g.node_parent[ni];
        var kind = scan_grid_kind(node);
        array_push(parts, names_grid(node));
        // Crops: say whether today's watering is done.
        if kind == ScanGridKind.Crops && g.node_terrain_kind[ni] == TerrainKind.Ground {
            array_push(parts, g.node_terrain_is_watered[ni] ? "watered" : "not watered");
        }
    } else {
        array_push(parts, scan_capitalize(tools_ground_text(g, ni)));
    }
    // Someone standing there.
    var px = cx * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2;
    var py = cy * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2;
    var npc = instance_nearest(px, py, par_NPC);
    if npc != undefined && npc[$ "me"] != undefined && point_distance(px, py, npc.x, npc.y) < 12 {
        array_insert(parts, 0, local_get(npc.me.prototype.name));
    }
    return access_join(parts, ", ");
}

// ---------------------------------------------------------------- per frame (world only)

function tools_step() {
    // The held toolbar slot changed. Spoken once it has stayed put for a few
    // frames, so flicking through slots with the bumpers says the one you
    // land on instead of every one on the way.
    var idx = ARI.held_item_index;
    if TOOLS.held_index == undefined {
        TOOLS.held_index = idx;
    } else if idx != TOOLS.held_index {
        if TOOLS.pending_index != idx {
            TOOLS.pending_index = idx;
            TOOLS.pending_frames = 0;
        }
        TOOLS.pending_frames += 1;
        if TOOLS.pending_frames >= TOOLS_HOTBAR_SETTLE {
            TOOLS.held_index = idx;
            TOOLS.pending_index = undefined;
            var slot = ARI.inventory.slot(idx);
            access_say(tools_item_text(slot.item, slot.count) + ", slot " + string((idx mod 10) + 1));
        }
    } else {
        TOOLS.pending_index = undefined;
    }
    if keyboard_check_pressed(vk_end) {
        access_say(tools_facing_text());
    }
    if keyboard_check_pressed(vk_f3) {
        tools_say_held_details();
    }
    tools_near_step();
}

function tools_say_held_details() {
    var item = ARI.held_item();
    if item == undefined {
        access_say("Nothing held");
        return;
    }
    var slot = ARI.inventory.slot(ARI.held_item_index);
    access_say(access_join_sentences([tools_item_text(item, slot.count), tools_item_details(item)]));
}

// ---------------------------------------------------------------- walking up to things

// The object Ari is facing or standing beside: a grid object, a person, an
// item on the ground, an interactable, or an exit. "" for plain ground.
function tools_near_text() {
    var g = GRID;
    var c = obj_ari.cell_select;
    if g != undefined && c != undefined
        && c.x >= 0 && c.y >= 0 && c.x < g.dims.x && c.y < g.dims.y
    {
        var ni = c.y * g.dims.x + c.x;
        if g.node_object_id[ni] != undefined && g.node_parent[ni] != undefined {
            var node = g.node_parent[ni];
            var cat = object_id_to_object_category(node.object_id);
            if cat == ObjectCategory.Crop && g.node_terrain_kind[ni] == TerrainKind.Ground {
                // Crops carry today's watering, so a watering round can be heard.
                return names_grid(node) + (g.node_terrain_is_watered[ni] ? ", watered" : ", not watered");
            }
            if cat != ObjectCategory.Grass {
                return names_grid(node);
            }
        } else if g.node_terrain_kind[ni] == TerrainKind.Water {
            return "Water";
        } else if g.node_terrain_kind[ni] == TerrainKind.Ground && g.node_terrain_ground_kind[ni] == GroundKind.Soil {
            // Tilled ground: heard when the hoe makes it and when the can waters it.
            return g.node_terrain_is_watered[ni] ? "Tilled soil, watered" : "Tilled soil, dry";
        }
    }
    var ax = obj_ari.x;
    var ay = obj_ari.y;
    var npc = instance_nearest(ax, ay, par_NPC);
    if npc != undefined && npc[$ "me"] != undefined && point_distance(ax, ay, npc.x, npc.y) < 24 {
        return local_get(npc.me.prototype.name);
    }
    var item = instance_nearest(ax, ay, obj_item);
    if item != undefined && point_distance(ax, ay, item.x, item.y) < 20 {
        var items = item[$ "items"];
        if items != undefined && items.count() > 0 {
            return items.first().get_display_name();
        }
    }
    var exits = instances_of_object(obj_roomtransition);
    for (var i = 0; i < array_length(exits); i++) {
        var e = exits[i];
        if e[$ "ari_can_use"] == false {
            continue;
        }
        var p = e.get_center_pos();
        if point_distance(ax, ay, p.x, p.y) < 24 {
            return "Exit to " + scan_location_name(e[$ "destination_id"]);
        }
    }
    var list = tools_interactables();
    for (var i = 0; i < array_length(list); i++) {
        var inst = list[i];
        if instance_exists(inst) && point_distance(ax, ay, inst.x, inst.y) < 28 {
            return names_interactable(inst);
        }
    }
    return "";
}

// Say what Ari is facing, once, when it changes: walking up to something,
// or a tool changing the tile in front (hoe, seeds, watering can). Checked
// every few frames; auto-walk announces its own arrival.
function tools_near_step() {
    if SCAN.walk != undefined || ACCESS.frame mod 10 != 0 {
        return;
    }
    var t = tools_near_text();
    if t == TOOLS.near_text {
        return;
    }
    TOOLS.near_text = t;
    // The tile in front changed (tilled, planted, watered, cleared): the
    // scanner's cached lists are stale now.
    scan_invalidate();
    if t != "" {
        access_say(t);
    }
}

// F3 inside menus: details of the focused inventory slot.
function tools_menu_details() {
    var cur = ANCHOR.current_hovered_node;
    if cur == undefined || cur.freed {
        return false;
    }
    var slot = cur.board_get("access_slot");
    if slot == undefined {
        return false;
    }
    if slot.item == undefined {
        access_say("Empty");
    } else {
        access_say(access_join_sentences([tools_item_text(slot.item, slot.count), tools_item_details(slot.item)]));
    }
    return true;
}
