// Mistria Access: fishing.
//
// Fishing here has no bar minigame. Facing water with a rod held, hold the
// tool button to aim further out (the game ticks one tile at a time, with a
// rising pip), let go to cast, wait for nibbles, and press the tool button
// when the fish bites. The bite window is about half a second, so the bite is
// a tone first and a word second. Tones come from the speech DLL (mode B)
// and never wait behind speech.
//
//   Aiming   "Aiming. Water. Hold to aim further, let go to cast", then
//            "Water" / "Not water" as the aim crosses the shore
//   Nibble   low tone, "Nibble"
//   Bite     two high tones, "Bite! Reel now"
//   Missed   low tone, "Missed"
//   Caught   rising tones, "Caught Trout"
//
// The scanner's "Fishing spots" category lists each stretch of fishable
// water by its nearest shore; auto-walk goes there and faces the water.

#macro FISHA global.__fom_fishing
FISHA = { aiming: false, water: undefined };

function fishing_is_water_cell(cx, cy) {
    var g = GRID;
    if g == undefined || cx < 0 || cy < 0 || cx >= g.dims.x || cy >= g.dims.y {
        return false;
    }
    var ni = g.try_node_index_for_cell(cx, cy);
    return ni != undefined && g.node_terrain_kind[ni] == TerrainKind.Water && g.node_collideable[ni] == false;
}

// Called every frame from access_step.
function fishing_step() {
    var m = ANCHOR.get_menu(Menu.FishingIndicator);
    if m == undefined || m[$ "in_release"] == true {
        FISHA.aiming = false;
        return;
    }
    var p = FISHING.fishing_grid_position;
    var water = fishing_is_water_cell(p.x, p.y);
    if !FISHA.aiming {
        FISHA.aiming = true;
        FISHA.water = water;
        access_say("Aiming. " + (water ? "Water" : "Not water") + ". Hold to aim further, let go to cast");
        return;
    }
    if water != FISHA.water {
        FISHA.water = water;
        access_say(water ? "Water" : "Not water");
    }
}

function access_on_fishing_inner(kind, value) {
    switch kind {
        case FishingEvent.Nibble:
            access_beep("350,60");
            access_say("Nibble");
            break;
        case FishingEvent.Bite:
            access_beep("1000,60;0,30;1000,60");
            access_say("Bite! Reel now");
            break;
        case FishingEvent.Missed:
            access_beep("250,150");
            access_say("Missed");
            break;
        case FishingEvent.Caught:
            var name = "a fish";
            if value != undefined && value[$ "item"] != undefined {
                name = value.item.get_display_name();
            }
            access_beep("600,50;800,50;1000,90");
            access_say("Caught " + name);
            break;
    }
}

// Hook: FISHING.notify (FishingHub.gml), for every fishing event.
function access_on_fishing(kind, value) {
    try { access_on_fishing_inner(kind, value); } catch (e) { access_report("fishing", e); }
}

// ---------------------------------------------------------------- scanner category

// A cell of land beside a water cell that Ari can stand on.
function fishing_shore_cell(cx, cy) {
    var g = GRID;
    var dxs = [0, 0, 1, -1];
    var dys = [1, -1, 0, 0];
    for (var i = 0; i < 4; i++) {
        var nx = cx + dxs[i];
        var ny = cy + dys[i];
        if nx < 0 || ny < 0 || nx >= g.dims.x || ny >= g.dims.y {
            continue;
        }
        var ni = ny * g.dims.x + nx;
        if g.node_terrain_kind[ni] == TerrainKind.Water || PATHFINDING.get_local_position_is_taken(nx, ny) {
            continue;
        }
        return { x: nx, y: ny };
    }
    return undefined;
}

// One entry per stretch of fishable water (the game's fish spawner areas):
// the shore cell nearest Ari, facing the water.
function scan_collect_fishing(out) {
    var g = GRID;
    if g == undefined || !instance_exists(obj_ari) {
        return;
    }
    var list = instances_of_object(obj_fish_spawner);
    for (var i = 0; i < array_length(list); i++) {
        var sp = list[i];
        var x1 = max(0, sp.bbox_left div OBJECT_CELL_SIZE);
        var y1 = max(0, sp.bbox_top div OBJECT_CELL_SIZE);
        var x2 = min(g.dims.x - 1, sp.bbox_right div OBJECT_CELL_SIZE);
        var y2 = min(g.dims.y - 1, sp.bbox_bottom div OBJECT_CELL_SIZE);
        var best = undefined;
        var best_d = 0;
        for (var cy = y1; cy <= y2; cy++) {
            for (var cx = x1; cx <= x2; cx++) {
                if !fishing_is_water_cell(cx, cy) {
                    continue;
                }
                var land = fishing_shore_cell(cx, cy);
                if land == undefined {
                    continue;
                }
                var lx = land.x * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2;
                var ly = land.y * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2;
                var d = point_distance(obj_ari.x, obj_ari.y, lx, ly);
                if best == undefined || d < best_d {
                    best = {
                        x: lx,
                        y: ly,
                        wx: cx * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2,
                        wy: cy * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2,
                    };
                    best_d = d;
                }
            }
        }
        if best == undefined {
            continue;
        }
        var kind = "";
        try {
            kind = string_lower(access_humanize(water_type_to_string(sp.water_kind)));
        } catch (e) {
            kind = "";
        }
        var name = (kind == "" || kind == "none") ? "Fishing spot" : ("Fishing spot, " + kind);
        scan_add(out, name, best.x, best.y, "fish " + string(sp.id), undefined);
        out[array_length(out) - 1].face = { x: best.wx, y: best.wy };
    }
}
