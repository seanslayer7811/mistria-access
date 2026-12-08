// Mistria Access: auto-walk to the scanner's selected object.
//
// Uses the game's own player pathfinding: try_path_ari_to (AriUtils.gml) puts
// Ari in PlayerState.Pathfind along a hyperpath route, the same way scripted
// scenes move her. That state ignores input, so a movement key cancels it here.
//
// Most targets stand on a blocked tile (a tree, a rock, a person), so the
// destination is the nearest free 8 pixel cell around the target that has a path.

#macro WALK_SEARCH_RADIUS 6     // cells around the target to look for a free spot
#macro WALK_MAX_TRIES 12        // candidate spots to try a path to

function walk_movement_key_held() {
    return keyboard_check(vk_left) || keyboard_check(vk_right)
        || keyboard_check(vk_up) || keyboard_check(vk_down)
        || keyboard_check(ord("W")) || keyboard_check(ord("A"))
        || keyboard_check(ord("S")) || keyboard_check(ord("D"))
        || INPUT.gp_left_mag >= GP_DEAD_ZONE;    // the controller stick
}

// Free cells near the target, nearest to the target first (ties: nearer Ari).
function walk_candidates(tx, ty) {
    var cx = tx div OBJECT_CELL_SIZE;
    var cy = ty div OBJECT_CELL_SIZE;
    var out = [];
    for (var dy = -WALK_SEARCH_RADIUS; dy <= WALK_SEARCH_RADIUS; dy++) {
        for (var dx = -WALK_SEARCH_RADIUS; dx <= WALK_SEARCH_RADIUS; dx++) {
            var x2 = cx + dx;
            var y2 = cy + dy;
            if x2 < 0 || y2 < 0 || x2 >= GRID.dims.x || y2 >= GRID.dims.y {
                continue;
            }
            if PATHFINDING.get_local_position_is_taken(x2, y2) {
                continue;
            }
            var px = x2 * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2;
            var py = y2 * OBJECT_CELL_SIZE + OBJECT_CELL_SIZE / 2;
            var ax = px - obj_ari.x;
            var ay = py - obj_ari.y;
            array_push(out, {
                x: px,
                y: py,
                score: (dx * dx + dy * dy) * 1000 + sqrt(ax * ax + ay * ay),
            });
        }
    }
    array_sort(out, function(a, b) { return a.score - b.score; });
    return out;
}

// A reachable spot next to the target, or undefined.
function walk_find_spot(tx, ty) {
    var cands = walk_candidates(tx, ty);
    var tries = min(array_length(cands), WALK_MAX_TRIES);
    for (var i = 0; i < tries; i++) {
        var c = cands[i];
        if PATHFINDING.calculate_local_path(obj_ari.x, obj_ari.y, c.x, c.y, true) != undefined {
            return Vec2(c.x, c.y);
        }
    }
    return undefined;
}

function walk_is_pathing() {
    return instance_exists(obj_ari) && obj_ari.fsm.current_state_id() == PlayerState.Pathfind;
}

function walk_start() {
    scan_refresh();
    var e = scan_selected();
    if e == undefined {
        access_say("Nothing selected. Use Page Up and Page Down to pick something");
        return;
    }
    if walk_is_pathing() {
        access_say("Already walking");
        return;
    }
    var spot = walk_find_spot(e.x, e.y);
    if spot == undefined {
        access_say("Can't find a way to " + e.name);
        return;
    }
    if !try_path_ari_to(spot) {
        access_say("Can't find a way to " + e.name);
        return;
    }
    // The Pathfind state starts on a later frame; until it has, don't read
    // "not pathing" as "arrived".
    SCAN.walk = { target: e, room: room(), seen_pathing: false, frames: 0 };
    access_say("Walking to " + e.name);
}

function walk_stop(message) {
    SCAN.walk = undefined;
    if message != "" {
        access_say(message);
    }
}

// Push the left stick toward a direction for this frame. AriFsm reads the
// stick through INPUT.check_value, and access_step runs right after
// INPUT.begin_frame, so this counts as this frame's movement input.
function walk_steer(dx, dy) {
    var len = sqrt(dx * dx + dy * dy);
    if len <= 0 {
        return;
    }
    INPUT.gp_left_stick.x = dx / len;
    INPUT.gp_left_stick.y = dy / len;
    INPUT.gp_left_mag = 1;
}

// Turn Ari toward a point, so the interact key works on it.
function walk_face(tx, ty) {
    var dx = tx - obj_ari.x;
    var dy = ty - obj_ari.y;
    var c;
    if abs(dx) > abs(dy) {
        c = dx > 0 ? Cardinal.East : Cardinal.West;
    } else {
        c = dy > 0 ? Cardinal.South : Cardinal.North;
    }
    obj_ari.set_cardinal(c);
}

function walk_step() {
    var w = SCAN.walk;
    if w == undefined {
        return;
    }
    // Went through an exit: the new room is announced elsewhere.
    if room() != w.room || !instance_exists(obj_ari) {
        SCAN.walk = undefined;
        return;
    }
    w.frames += 1;
    if walk_is_pathing() {
        w.seen_pathing = true;
        if walk_movement_key_held() {
            obj_ari.fsm.change_state(PlayerState.Default);
            walk_stop("Stopped");
        }
        return;
    }
    if !w.seen_pathing {
        if w.frames > 30 {
            walk_stop("Couldn't start walking");
        }
        return;
    }
    // Pathing has ended next to the target. An exit only works when Ari steps
    // onto it, so keep walking straight in (the room change ends the walk).
    var t = w.target;
    if t.is_exit {
        w.push_frames = (w[$ "push_frames"] ?? 0) + 1;
        if w.push_frames <= 240 {
            // Outside doors (the farmhouse, shops) are opened like pressing E:
            // obj_door.request_open, then wait for the swing to finish.
            var door = instance_nearest(t.x, t.y, obj_door);
            if door != undefined && point_distance(t.x, t.y, door.x, door.y) < 40 {
                if door.state == OpenStateId.Closed {
                    door.request_open();
                    return;
                }
                if door.state != OpenStateId.Open {
                    return;
                }
            }
            walk_steer(t.x - obj_ari.x, t.y - obj_ari.y);
            return;
        }
    }
    if t.ref != undefined && instance_exists(t.ref) {
        t.x = t.ref.x;
        t.y = t.ref.y;
    }
    // A fishing spot is a place to stand; face the water beside it.
    var face = t[$ "face"];
    if face != undefined {
        walk_face(face.x, face.y);
    } else {
        walk_face(t.x, t.y);
    }
    // The walk-up announcer would otherwise repeat the name on the next step.
    TOOLS.near_text = t.name;
    walk_stop("Arrived. " + scan_describe(t));
}
