// Mistria Access: object scanner and auto-walk.
//
//   Ctrl+Page Up / Ctrl+Page Down   previous / next category
//   Page Up / Page Down             previous / next object in the category (nearest first)
//   Home                            where the selected object is from you
//   Ctrl+Home                       walk there (any movement key stops)
//
// Entries are { name, x, y, key, ref }: x/y in room pixels, key a stable id so
// the selection survives a refresh, ref the instance when there is one.

#macro SCAN global.__fom_scan
#macro SCAN_TILE 16
#macro SCAN_CACHE_FRAMES 120    // a category's list is kept for 2 seconds between key presses

SCAN = {
    cat: 0,
    idx: 0,
    items: [],
    selected_key: undefined,
    walk: undefined,
    ready: false,
    last_room: undefined,
    // Collecting a category means walking the whole room grid, which is too
    // slow to repeat on every key press; the last list is reused for a while.
    cache: { cat: -1, room: undefined, frame: -100000, items: [] },
    // One walk of the grid fills every grid category (crops, trees, soil...)
    // at once, so cycling past empty categories costs one walk, not one each.
    grid_cache: { room: undefined, frame: -100000, lists: undefined },
};

// Forget the cached lists: a tool just changed the ground, or a room changed.
function scan_invalidate() {
    SCAN.cache.frame = -100000;
    SCAN.grid_cache.frame = -100000;
}

// An instance the game isn't drawing (a light that is off, a cutscene actor
// that hasn't appeared, a prop switched off) isn't something a player sees.
function scan_hidden(inst) {
    return inst[$ "visible"] == false;
}

function scan_active() {
    return is_world_room(room())
        && instance_exists(obj_ari)
        && !menu_or_cutscene_pause()
        && ANCHOR.get_menu(Menu.Textbox) == undefined;
}

// ---------------------------------------------------------------- speech helpers

function scan_plural(n, word) {
    return string(n) + " " + word + (n == 1 ? "" : "s");
}

// "3 tiles left, 1 tile up" from Ari to a point.
function scan_where(tx, ty) {
    var dx = round((tx - obj_ari.x) / SCAN_TILE);
    var dy = round((ty - obj_ari.y) / SCAN_TILE);
    if dx == 0 && dy == 0 {
        return "right here";
    }
    var parts = [];
    if dx != 0 {
        array_push(parts, scan_plural(abs(dx), "tile") + (dx < 0 ? " left" : " right"));
    }
    if dy != 0 {
        array_push(parts, scan_plural(abs(dy), "tile") + (dy < 0 ? " up" : " down"));
    }
    return access_join(parts, ", ");
}

function scan_distance_sq(e) {
    var dx = e.x - obj_ari.x;
    var dy = e.y - obj_ari.y;
    return dx * dx + dy * dy;
}

// ---------------------------------------------------------------- names

// "obj_general_store" -> "General store"
function scan_object_name(inst, strip) {
    var n = object_get_name(inst.object_index);
    if access_starts_with(n, strip) {
        n = access_after(n, strip);
    } else if access_starts_with(n, "obj_") {
        n = access_after(n, "obj_");
    }
    return scan_capitalize(access_humanize(n));
}

function scan_capitalize(s) {
    if !is_string(s) || s == "" {
        return s;
    }
    return string_upper(string_char_at(s, 1)) + string_copy(s, 2, string_length(s) - 1);
}

function scan_location_name(loc_id) {
    if loc_id == undefined {
        return "somewhere";
    }
    if loc_id == LocationId.Farm {
        return ARI.farm_name;
    }
    var loc = LOCATIONS[loc_id];
    if loc != undefined {
        var key = loc[$ "name"];
        if key == undefined && loc[$ "map_location"] != undefined {
            var map_loc = loc.map_location;
            if map_loc == LocationId.Farm {
                return ARI.farm_name;
            }
            key = LOCATIONS[map_loc][$ "name"];
        }
        if key != undefined {
            return local_get(key);
        }
    }
    return scan_capitalize(access_humanize(location_id_to_string(loc_id)));
}

function scan_item_name(item_id) {
    // Bushes with nothing to pick carry a harvest of "__none__", a string.
    if !is_real(item_id) || item_id < 0 || item_id >= array_length(ITEM_PROTOTYPES) {
        return undefined;
    }
    var proto = ITEM_PROTOTYPES[item_id];
    return proto == undefined ? undefined : local_get(proto.name_key);
}

// Furniture name: the item that places this object. Cached, the lookup walks every item.
function scan_furniture_name(object_id) {
    static cache = {};
    var k = string(object_id);
    if cache[$ k] == undefined {
        var proto = find_item_prototype(object_id);
        cache[$ k] = proto != undefined ? local_get(proto.name_key)
            : scan_capitalize(access_humanize(object_id_to_string(object_id)));
    }
    return cache[$ k];
}

function scan_add(out, name, xx, yy, key, ref) {
    array_push(out, { name: name, x: xx, y: yy, key: key, ref: ref, is_exit: false });
}

// ---------------------------------------------------------------- instance categories

function scan_collect_characters(out) {
    var list = instances_of_object(par_NPC);
    for (var i = 0; i < array_length(list); i++) {
        var inst = list[i];
        var me = inst[$ "me"];
        if me == undefined || scan_hidden(inst) {
            continue;
        }
        var name = local_get(me.prototype.name);
        scan_add(out, name, inst.x, inst.y, "npc " + name, inst);
    }
}

function scan_collect_animals(out) {
    var list = instances_of_object(par_animal);
    for (var i = 0; i < array_length(list); i++) {
        var inst = list[i];
        if scan_hidden(inst) {
            continue;
        }
        var me = inst[$ "me"];
        var name = (me != undefined && is_string(me[$ "name"]) && me.name != "") ? me.name : scan_object_name(inst, "obj_");
        scan_add(out, name, inst.x, inst.y, "animal " + string(inst.id), inst);
    }
}

function scan_collect_exits(out) {
    var list = instances_of_object(obj_roomtransition);
    for (var i = 0; i < array_length(list); i++) {
        var inst = list[i];
        if inst[$ "ari_can_use"] == false {
            continue;
        }
        var c = inst.get_center_pos();
        var name = "Exit to " + scan_location_name(inst[$ "destination_id"]);
        scan_add(out, name, c.x, c.y, "exit " + string(round(c.x)) + "," + string(round(c.y)), undefined);
        out[array_length(out) - 1].is_exit = true;
    }
    var ladders = instances_of_object(par_ladder);
    for (var i = 0; i < array_length(ladders); i++) {
        var inst = ladders[i];
        scan_add(out, scan_object_name(inst, "obj_dungeon_"), inst.x, inst.y, "ladder " + string(inst.id), inst);
    }
}

function scan_collect_interactables(out) {
    var list = instances_of_object(par_interactable);
    for (var i = 0; i < array_length(list); i++) {
        var inst = list[i];
        // Doors are listed with exits; people and animals have their own categories.
        // (NPCs carry npc_id, animals and pets carry me.)
        // Node renderers draw grid objects, which are listed under their own
        // categories (furniture, crops...).
        if inst.object_index == obj_door
            || inst.object_index == obj_node_renderer
            || inst[$ "npc_id"] != undefined
            || inst[$ "me"] != undefined
            || scan_hidden(inst)
        {
            continue;
        }
        if inst[$ "has_potential_interactions"] != undefined && !inst.has_potential_interactions() {
            continue;
        }
        scan_add(out, names_interactable(inst), inst.x, inst.y, "inter " + string(inst.id), inst);
    }
}

function scan_collect_items(out) {
    var list = instances_of_object(obj_item);
    for (var i = 0; i < array_length(list); i++) {
        var inst = list[i];
        if scan_hidden(inst) {
            continue;
        }
        var items = inst[$ "items"];
        var name = "Item";
        if items != undefined && items.count() > 0 {
            name = items.first().get_display_name();
            if items.count() > 1 {
                name += ", " + string(items.count());
            }
        }
        scan_add(out, name, inst.x, inst.y, "item " + string(inst.id), inst);
    }
}

function scan_collect_monsters(out) {
    var list = instances_of_object(par_monster);
    for (var i = 0; i < array_length(list); i++) {
        var inst = list[i];
        if scan_hidden(inst) {
            continue;
        }
        scan_add(out, names_monster(inst), inst.x, inst.y, "monster " + string(inst.id), inst);
    }
}

// ---------------------------------------------------------------- grid categories
//
// GRID is the current room's grid: flat arrays over 8 pixel cells. One node
// struct covers all the cells of a multi-cell object, so each node is taken once.

enum ScanGridKind { Crops, Forage, Trees, Debris, Furniture, Buildings, Soil, LEN }

function scan_grid_kind(node) {
    switch object_id_to_object_category(node.object_id) {
        case ObjectCategory.Crop:
            var ctx = node[$ "ctx"];
            return (ctx != undefined && has_flag(ctx, CropFlag.FORAGEABLE)) ? ScanGridKind.Forage : ScanGridKind.Crops;
        case ObjectCategory.Bush: return ScanGridKind.Forage;
        case ObjectCategory.Tree: return ScanGridKind.Trees;
        case ObjectCategory.Rock:
        case ObjectCategory.Stump:
        case ObjectCategory.Breakable:
        case ObjectCategory.DigSite:
            return ScanGridKind.Debris;
        case ObjectCategory.Furniture: return ScanGridKind.Furniture;
        case ObjectCategory.Building: return ScanGridKind.Buildings;
    }
    return undefined;   // grass
}

// Names.gml turns the data keys into player names ("Oak tree", "Small rock").
function scan_grid_name(node, kind) {
    return names_grid(node);
}

// Every grid category's entries, from one walk of the room grid, kept for
// SCAN_CACHE_FRAMES like the per-category cache.
function scan_grid_lists() {
    var c = SCAN.grid_cache;
    if c.lists != undefined && c.room == room() && ACCESS.frame - c.frame < SCAN_CACHE_FRAMES {
        return c.lists;
    }
    var lists = array_create(ScanGridKind.LEN, undefined);
    for (var k = 0; k < ScanGridKind.LEN; k++) {
        lists[k] = [];
    }
    var g = GRID;
    if g != undefined {
        var w = g.dims.x;
        var h = g.dims.y;
        var seen = {};
        var soil_seen = {};
        for (var yy = 0; yy < h; yy++) {
            for (var xx = 0; xx < w; xx++) {
                var ni = yy * w + xx;
                if g.node_object_id[ni] == undefined {
                    // Empty tilled soil, one entry per 16 pixel tile (the hoe
                    // tills a tile; the grid's cells are half that).
                    if g.node_terrain_kind[ni] == TerrainKind.Ground
                        && g.node_terrain_ground_kind[ni] == GroundKind.Soil
                    {
                        var tx = xx div 2;
                        var ty = yy div 2;
                        var skey = string(tx) + "," + string(ty);
                        if soil_seen[$ skey] == undefined {
                            soil_seen[$ skey] = true;
                            var sname = g.node_terrain_is_watered[ni] ? "Tilled soil, watered" : "Tilled soil, dry";
                            scan_add(lists[ScanGridKind.Soil], sname,
                                tx * SCAN_TILE + SCAN_TILE / 2, ty * SCAN_TILE + SCAN_TILE / 2, "soil " + skey, undefined);
                        }
                    }
                    continue;
                }
                var node = g.node_parent[ni];
                if node == undefined {
                    continue;
                }
                var key = string(node.top_left_x) + "," + string(node.top_left_y);
                if seen[$ key] != undefined {
                    continue;
                }
                seen[$ key] = true;
                var kind = scan_grid_kind(node);
                if kind == undefined {
                    continue;   // grass
                }
                // Invisible helper objects ("WaterBlocker") aren't things to walk to.
                if string_pos("Blocker", object_id_to_string(node.object_id)) > 0 {
                    continue;
                }
                var out = lists[kind];
                var cx = node.top_left_x * OBJECT_CELL_SIZE + node.write_size_x * OBJECT_CELL_SIZE / 2;
                var cy = node.top_left_y * OBJECT_CELL_SIZE + node.write_size_y * OBJECT_CELL_SIZE / 2;
                var name = scan_grid_name(node, kind);
                scan_add(out, name, cx, cy, "grid " + key, undefined);
                if kind == ScanGridKind.Furniture && node[$ "child_grid"] != undefined {
                    scan_collect_children(out, node, name, cx, cy, key);
                }
            }
        }
    }
    c.lists = lists;
    c.room = room();
    c.frame = ACCESS.frame;
    return lists;
}

// Copies a kind's entries into out (the caller sorts out in place).
function scan_collect_grid(out, want) {
    var lists = scan_grid_lists();
    var list = lists[want];
    for (var i = 0; i < array_length(list); i++) {
        array_push(out, list[i]);
    }
}

// Things standing on furniture (the diary on the table, a lamp on a nightstand).
// They live in the furniture's own small grid; their renderer has the room position.
function scan_collect_children(out, parent, parent_name, px, py, parent_key) {
    var cg = parent.child_grid;
    var seen = {};
    for (var yy = 0; yy < cg.dims.y; yy++) {
        for (var xx = 0; xx < cg.dims.x; xx++) {
            var ci = cg.node_index_for_cell(xx, yy);
            if cg.node_object_id[ci] == undefined {
                continue;
            }
            var child = cg.node_parent[ci];
            if child == undefined {
                continue;
            }
            var ckey = parent_key + "/" + string(child.top_left_x) + "," + string(child.top_left_y);
            if seen[$ ckey] != undefined {
                continue;
            }
            seen[$ ckey] = true;
            var cx = px;
            var cy = py;
            var r = child[$ "renderer"];
            if r != undefined && instance_exists(r) {
                cx = r.x;
                cy = r.y;
            }
            scan_add(out, scan_furniture_name(child.object_id) + " on " + parent_name, cx, cy, "grid " + ckey, undefined);
        }
    }
}

function scan_collect_soil(out) { scan_collect_grid(out, ScanGridKind.Soil); }
function scan_collect_crops(out) { scan_collect_grid(out, ScanGridKind.Crops); }
function scan_collect_forage(out) { scan_collect_grid(out, ScanGridKind.Forage); }
function scan_collect_trees(out) { scan_collect_grid(out, ScanGridKind.Trees); }
function scan_collect_debris(out) { scan_collect_grid(out, ScanGridKind.Debris); }
function scan_collect_furniture(out) { scan_collect_grid(out, ScanGridKind.Furniture); }
function scan_collect_buildings(out) { scan_collect_grid(out, ScanGridKind.Buildings); }

// ---------------------------------------------------------------- categories

function scan_categories() {
    static cats = [
        { name: "Characters", collect: scan_collect_characters },
        { name: "Exits and doors", collect: scan_collect_exits },
        { name: "Interactables", collect: scan_collect_interactables },
        { name: "Items on the ground", collect: scan_collect_items },
        { name: "Forage", collect: scan_collect_forage },
        { name: "Crops", collect: scan_collect_crops },
        { name: "Tilled soil", collect: scan_collect_soil },
        { name: "Trees", collect: scan_collect_trees },
        { name: "Rocks and debris", collect: scan_collect_debris },
        { name: "Furniture", collect: scan_collect_furniture },
        { name: "Buildings", collect: scan_collect_buildings },
        { name: "Animals", collect: scan_collect_animals },
        { name: "Monsters", collect: scan_collect_monsters },
        { name: "Fishing spots", collect: scan_collect_fishing },
    ];
    return cats;
}

// Rebuild the current category's list, nearest first, keeping the selection.
function scan_refresh() {
    var c = SCAN.cache;
    var out;
    if c.cat == SCAN.cat && c.room == room() && ACCESS.frame - c.frame < SCAN_CACHE_FRAMES {
        out = c.items;
    } else {
        var cat = scan_categories()[SCAN.cat];
        out = [];
        cat.collect(out);
        c.cat = SCAN.cat;
        c.room = room();
        c.frame = ACCESS.frame;
        c.items = out;
    }
    // Ties are broken by position, so two things at the same distance keep
    // their order between refreshes (the sort isn't stable, and a swap made
    // Page Down skip one of them). Strings can't be compared in this VM.
    array_sort(out, function(a, b) {
        var d = scan_distance_sq(a) - scan_distance_sq(b);
        if d != 0 {
            return d;
        }
        if a.y != b.y {
            return a.y - b.y;
        }
        return a.x - b.x;
    });
    SCAN.items = out;
    SCAN.idx = 0;
    if SCAN.selected_key != undefined {
        for (var i = 0; i < array_length(out); i++) {
            if out[i].key == SCAN.selected_key {
                SCAN.idx = i;
                break;
            }
        }
    }
}

function scan_selected() {
    if SCAN.idx < 0 || SCAN.idx >= array_length(SCAN.items) {
        return undefined;
    }
    return SCAN.items[SCAN.idx];
}

function scan_describe(e) {
    return e.name + ", " + scan_where(e.x, e.y);
}

function scan_say_selected(with_count) {
    var cat = scan_categories()[SCAN.cat];
    var n = array_length(SCAN.items);
    if n == 0 {
        access_say(cat.name + ", nothing here");
        return;
    }
    var e = SCAN.items[SCAN.idx];
    SCAN.selected_key = e.key;
    var s = scan_describe(e);
    if with_count {
        s = cat.name + ", " + string(n) + ". " + s;
    } else {
        s += ", " + string(SCAN.idx + 1) + " of " + string(n);
    }
    access_say(s);
}

// Next or previous category that has something in it.
function scan_change_category(delta) {
    var cats = scan_categories();
    var count = array_length(cats);
    var start = SCAN.cat;
    for (var i = 0; i < count; i++) {
        SCAN.cat = (SCAN.cat + delta + count) mod count;
        SCAN.selected_key = undefined;
        scan_refresh();
        if array_length(SCAN.items) > 0 {
            scan_say_selected(true);
            return;
        }
    }
    SCAN.cat = start;
    scan_refresh();
    access_say("Nothing to scan here");
}

// Empty categories are never landed on: when the current one has emptied
// (the last item picked up, every rock cleared), the next one with something
// in it is taken instead.
function scan_change_item(delta) {
    scan_refresh();
    var n = array_length(SCAN.items);
    if n == 0 {
        scan_change_category(delta);
        return;
    }
    SCAN.idx = (SCAN.idx + delta + n) mod n;
    scan_say_selected(false);
}

function scan_report_selected() {
    scan_refresh();
    var e = scan_selected();
    if e == undefined {
        scan_change_category(1);
        return;
    }
    access_say(scan_describe(e));
}

// ---------------------------------------------------------------- per frame

function scan_ctrl() {
    return keyboard_check(vk_control);
}

// Called from access_step every frame.
function scan_step() {
    if !scan_active() {
        // A cutscene or menu took over; let the game keep control of Ari.
        SCAN.walk = undefined;
        return;
    }
    if !SCAN.ready {
        SCAN.ready = true;
        access_log("Scanner ready");
        access_say("Mistria Access ready");      // in the world, with the scanner and walk-up names on
    }
    // New room: say where you are, and start the category list fresh.
    if room() != SCAN.last_room {
        SCAN.last_room = room();
        SCAN.selected_key = undefined;
        scan_invalidate();
        access_say(scan_location_name(CURRENT_LOCATION_ID));
    }
    tools_step();
    var ctrl = scan_ctrl();
    if keyboard_check_pressed(vk_pageup) {
        if ctrl { scan_change_category(-1); } else { scan_change_item(-1); }
    }
    if keyboard_check_pressed(vk_pagedown) {
        if ctrl { scan_change_category(1); } else { scan_change_item(1); }
    }
    if keyboard_check_pressed(vk_home) {
        if ctrl { walk_start(); } else { scan_report_selected(); }
    }
    walk_step();
}
