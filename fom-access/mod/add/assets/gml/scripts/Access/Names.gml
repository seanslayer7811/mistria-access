// Mistria Access: readable names for things the game never labels.
//
// Trees, rocks, stumps, debris, bushes and monsters have no display name in
// the game data: a sighted player only ever sees their sprite. All there is
// to go on is the data key behind the ObjectId ("SmallRockStoneOne",
// "TreeOak", "StumpSmallPine"). This turns those keys into names a player
// would say ("Small rock", "Oak tree", "Pine stump"), and adds the state
// that matters: a crop that is ready, a tree with fruit, an open chest.

// "small rock stone one" -> ["small", "rock", "stone", "one"]
function names_words(s) {
    var out = [];
    var cur = "";
    for (var i = 1; i <= string_length(s); i++) {
        var c = string_char_at(s, i);
        if c == " " {
            if cur != "" {
                array_push(out, cur);
                cur = "";
            }
        } else {
            cur += c;
        }
    }
    if cur != "" {
        array_push(out, cur);
    }
    return out;
}

// Variant suffixes that pick a sprite set, not a different thing.
function names_is_variant(w) {
    switch w {
        case "one": case "two": case "three": case "four": case "five":
        case "upper": case "special":
            return true;
    }
    return false;
}

// The ObjectId key as lowercase words, without variant suffixes.
function names_id_words(object_id) {
    var all = names_words(string_lower(access_humanize(object_id_to_string(object_id))));
    var out = [];
    for (var i = 0; i < array_length(all); i++) {
        if !names_is_variant(all[i]) {
            array_push(out, all[i]);
        }
    }
    return out;
}

function names_words_from(words, start) {
    var out = [];
    for (var i = start; i < array_length(words); i++) {
        array_push(out, words[i]);
    }
    return out;
}

function names_without(words, drop) {
    var out = [];
    for (var i = 0; i < array_length(words); i++) {
        if words[i] != drop {
            array_push(out, words[i]);
        }
    }
    return out;
}

function names_join(words) {
    return scan_capitalize(access_join(words, " "));
}

// ---------------------------------------------------------------- grid objects

function names_rock(words) {
    if array_length(words) == 0 {
        return "Rock";
    }
    switch words[0] {
        case "boulder": return "Boulder";
        case "seam": return names_join(names_words_from(words, 2)) + " seam";          // seam rock copper
        case "node": return names_join(names_words_from(words, 1)) + " node";          // node pink diamond
        case "rock": return names_join(names_words_from(words, 1)) + " rock";          // rock void, rock copper
        case "small":
        case "large":
            if array_length(words) > 1 && words[1] == "dirt" {
                return scan_capitalize(words[0]) + " dirt rock";
            }
            return scan_capitalize(words[0]) + " rock";
    }
    return names_join(words);
}

function names_tree(node, words) {
    var proto = node.prototype;
    var base = undefined;
    var fruit = proto[$ "fruit_data"];
    if fruit != undefined {
        base = scan_item_name(fruit[$ "harvest"]);
    }
    if base == undefined {
        base = names_join(names_without(words, "tree"));            // "tree deep woods" -> "Deep woods"
    }
    var stage = node[$ "stage"];
    var name;
    if stage != undefined && stage <= 1 {
        name = base + " sapling";
    } else if stage != undefined && stage < MAX_TREE_STAGE {
        name = "Young " + string_lower(base) + " tree";
    } else {
        name = base + " tree";
    }
    if node[$ "has_fruit"] == true {
        name += ", has fruit";
    }
    return name;
}

function names_stump(words) {
    if array_length(words) == 0 || words[0] == "branch" {
        return "Branch";
    }
    var rest = names_without(names_without(words, "stump"), "small");   // "stump small oak" -> "oak"
    if array_length(rest) == 0 {
        return "Stump";
    }
    return names_join(rest) + " stump";                                   // "Oak stump", "Large stump"
}

function names_breakable(node, words) {
    if array_length(words) == 0 {
        return "Debris";
    }
    var n = array_length(words);
    var name;
    if n == 2 && (words[1] == "small" || words[1] == "large") {
        name = scan_capitalize(words[1]) + " " + words[0];               // "coral small" -> "Small coral"
    } else if n == 3 && words[0] == "ruins" && words[1] == "pot" {
        name = scan_capitalize(words[2]) + " ruins pot";
    } else if n == 3 && words[0] == "treasure" && words[1] == "chest" {
        name = (words[2] == "wood" ? "Wooden" : scan_capitalize(words[2])) + " treasure chest";
    } else {
        name = names_join(words);
    }
    if node[$ "is_open"] == true {
        name += ", open";
    } else if node[$ "is_locked"] == true {
        name += ", locked";
    }
    return name;
}

// Whether the game would let E harvest this crop or bush right now.
function names_can_pick(node) {
    try {
        return can_interact(node);
    } catch (e) {
        return false;
    }
}

function names_bush(node, words) {
    var proto = node.prototype;
    var harvest = scan_item_name(proto[$ "harvest"]);
    var name;
    if array_length(words) > 0 && words[array_length(words) - 1] == "bush" {
        name = harvest != undefined ? harvest + " bush" : names_join(words);   // "Blueberry bush", "Bush"
    } else {
        name = harvest != undefined ? harvest : names_join(words);             // "Cattail", "Water chestnut"
    }
    if harvest != undefined {
        if names_can_pick(node) {
            name += ", ready to pick";
        } else {
            // Bushes regrow by day count; out of season they stand still.
            var days = names_days_left(proto[$ "regrow_days"], node[$ "day_count"]);
            var seasons = proto[$ "seasons"];
            var in_season = !is_array(seasons) || seasons[CALENDAR.season()] != false;
            if days > 0 && in_season {
                name += ", " + scan_plural(days, "day") + " until ready";
            }
        }
    }
    return name;
}

// Days still to go, or 0 when the counts aren't known.
function names_days_left(total, done) {
    if !is_real(total) || !is_real(done) {
        return 0;
    }
    return max(0, total - done);
}

// A crop as a sighted player sees it: seeds, its growth stage (the sprite
// changes at each stage), or ready; with the days left to harvest.
function names_crop(node, words, is_forage) {
    var proto = node.prototype;
    var name = scan_item_name(proto[$ "harvest"]);
    if name == undefined {
        name = names_join(words);
    }
    if is_forage {
        return name;
    }
    var ctx = node[$ "ctx"];
    if ctx != undefined && has_flag(ctx, CropFlag.MANAGED) && node[$ "managed_timer"] != undefined {
        // A managed crop (a farm plot that regrows) waiting after a harvest.
        var wait = node.managed_timer;
        if is_real(wait) && wait > 0 {
            return name + ", regrowing, " + scan_plural(wait, "day");
        }
        return name + ", regrowing";
    }
    if names_can_pick(node) {
        return name + ", ready to harvest";
    }
    var stage = node[$ "stage"];
    var is_seed = stage == 0 && proto[$ "stage_zero_is_seed"] == true;
    // The day-to-stage table in use: the first growth, or the regrow after a harvest.
    var table = (node[$ "regrow_cycle"] == true && proto[$ "post_harvest_day_to_stage"] != undefined)
        ? proto.post_harvest_day_to_stage : proto[$ "day_to_stage"];
    var last_stage = undefined;
    var days = 0;
    if table != undefined {
        last_stage = table.last();
        days = names_days_left(table.count() - 1, node[$ "day_count"]);
    }
    var s = name;
    if is_seed {
        s += " seeds";
    } else if is_real(stage) && is_real(last_stage) && last_stage > 0 {
        // Seeds are stage 0 of a seeded crop, so the plant's stages count from 1.
        var shift = proto[$ "stage_zero_is_seed"] == true ? 0 : 1;
        if stage >= last_stage {
            s += ", fully grown";
        } else {
            s += ", stage " + string(stage + shift) + " of " + string(last_stage + shift);
        }
    } else {
        s += ", growing";
    }
    if days > 0 {
        s += ", " + scan_plural(days, "day") + " to harvest";
    }
    return s;
}

function names_dig_site(words) {
    for (var i = 0; i < array_length(words); i++) {
        if words[i] == "destroyed" {
            return "Dig site, dug up";
        }
    }
    return "Dig site";
}

function names_grass(words) {
    // "grass small", "marsh grass large": the size only picks a sprite.
    var rest = names_without(names_without(names_without(words, "small"), "medium"), "large");
    if array_length(rest) == 1 && rest[0] == "grass" {
        return "Tall grass";
    }
    return names_join(rest);
}

// The name of any grid node, whatever its category.
function names_grid(node) {
    var words = names_id_words(node.object_id);
    switch object_id_to_object_category(node.object_id) {
        case ObjectCategory.Rock: return names_rock(words);
        case ObjectCategory.Tree: return names_tree(node, words);
        case ObjectCategory.Stump: return names_stump(words);
        case ObjectCategory.Breakable: return names_breakable(node, words);
        case ObjectCategory.Bush: return names_bush(node, words);
        case ObjectCategory.DigSite: return names_dig_site(words);
        case ObjectCategory.Grass: return names_grass(words);
        case ObjectCategory.Crop:
            var ctx = node[$ "ctx"];
            var is_forage = ctx != undefined && has_flag(ctx, CropFlag.FORAGEABLE);
            return names_crop(node, words, is_forage);
        case ObjectCategory.Furniture:
            var n = scan_furniture_name(node.object_id);
            if node.prototype[$ "interaction_chest"] != undefined {
                n += ", storage";
            }
            return n;
        case ObjectCategory.Building:
            if is_string(node[$ "name"]) {
                return node.name;
            }
            break;
    }
    return names_join(words);
}

// ---------------------------------------------------------------- instances

// "bat blue" -> "Blue bat", "rockclod" -> "Rock clod", "sapling orange mini" -> "Mini orange sapling"
function names_monster(inst) {
    var id = inst[$ "monster_id"];
    var words;
    if id != undefined {
        words = names_words(string_lower(access_humanize(monster_id_to_string(id))));
    } else {
        words = names_words(string_lower(access_humanize(access_after(object_get_name(inst.object_index), "obj_monster_"))));
    }
    var front = [];
    var back = [];
    for (var i = 0; i < array_length(words); i++) {
        var w = words[i];
        switch w {
            case "blue": case "green": case "red": case "purple": case "orange":
            case "pink": case "cool": case "mini": case "void":
                array_push(front, w);
                break;
            default:
                if string_length(w) > 4 && string_copy(w, string_length(w) - 3, 4) == "clod" {
                    array_push(back, string_copy(w, 1, string_length(w) - 4));
                    array_push(back, "clod");
                } else {
                    array_push(back, w);
                }
        }
    }
    // Qualifiers go in front, last one first: [orange, mini] -> "mini orange sapling".
    var all = [];
    for (var i = array_length(front) - 1; i >= 0; i--) {
        array_push(all, front[i]);
    }
    for (var i = 0; i < array_length(back); i++) {
        array_push(all, back[i]);
    }
    return names_join(all);
}

// Shops, stalls and other interactable objects, by object name.
function names_interactable(inst) {
    var key = object_get_name(inst.object_index);
    switch key {
        case "obj_general_store": return "General store counter";
        case "obj_blacksmith_store": return "Blacksmith counter";
        case "obj_clinic_store": return "Clinic counter";
        case "obj_hayden_store": return "Hayden's shop counter";
        case "obj_ryis_store": return "Ryis's shop counter";
        case "obj_terithias_store": return "Terithia's shop counter";
        case "obj_inn": return "Inn counter";
        case "obj_inn_kitchen": return "Inn kitchen";
        case "obj_museum": return "Museum desk";
        case "obj_bathhouse": return "Bathhouse";
        case "obj_darcys_stall": return "Darcy's stall";
        case "obj_elsies_stall": return "Elsie's stall";
        case "obj_louis_stall": return "Louis's stall";
        case "obj_maples_stall": return "Maple's stall";
        case "obj_merris_stall": return "Merri's stall";
        case "obj_noras_stall": return "Nora's stall";
        case "obj_veras_stall": return "Vera's stall";
        case "obj_wheedle_stall": return "Wheedle's stall";
        case "obj_zorels_stall": return "Zorel's stall";
        case "obj_balors_wagon": return "Balor's wagon";
        case "obj_forge_menu": return "Forge";
        case "obj_mill_menu": return "Mill";
        case "obj_refining_menu": return "Refining station";
        case "obj_lost_and_found": return "Lost and found";
        case "obj_renown_chest": return "Renown chest";
        case "obj_noticeboard": return "Notice board";
        case "obj_signpost": return "Signpost";
        case "obj_signpost_carpenter": return "Carpenter's signpost";
        case "obj_signpost_dig_site": return "Dig site signpost";
        case "obj_fish_trap": return "Fish trap";
        case "obj_farm_bell": return "Farm bell";
        case "obj_farm_plate": return "Farm plate";
        case "obj_mist_spot": return "Mist spot";
        case "obj_wishing_well": return "Wishing well";
        case "obj_world_fountain": return "Fountain";
        case "obj_dungeon_fountain": return "Fountain";
        case "obj_dungeon_elevator": return "Elevator";
        case "obj_dungeon_shrine": return "Shrine";
        case "obj_dungeon_ritual_altar": return "Ritual altar";
        case "obj_dungeon_whirlpool": return "Whirlpool";
        case "obj_tower_ladder_down": return "Ladder down";
        case "obj_tower_ladder_up": return "Ladder up";
        case "obj_tower_resonator": return "Resonator";
        case "obj_pq_door": return "Door";
        case "obj_pq_scroll": return "Scroll";
        case "obj_pq_ne_shelf": return "Northeast shelf";
        case "obj_pq_nw_shelf": return "Northwest shelf";
        case "obj_pq_se_shelf": return "Southeast shelf";
        case "obj_pq_sw_shelf": return "Southwest shelf";
        case "obj_pq_dragon_forge": return "Dragon forge";
        case "obj_seal_altar": return "Seal altar";
        case "obj_seal_tablet": return "Seal tablet";
        case "obj_dragonshrine": return "Dragon shrine";
        case "obj_seridia_shrine": return "Seridia's shrine";
        case "obj_seridias_house_statue": return "Seridia statue";
        case "obj_caldarus_house_statue": return "Caldarus statue";
        case "obj_eiland_statue": return "Eiland statue";
        case "obj_horse_statue": return "Horse statue";
        case "obj_chicken_statue": return "Chicken statue";
        case "obj_museum_table": return "Museum table";
        case "obj_artifact_replicator": return "Artifact replicator";
        case "obj_incubator": return "Incubator";
        case "obj_divespot": return "Dive spot";
        case "obj_festival_post": return "Festival post";
        case "obj_harvest_pie": return "Harvest pie";
        case "obj_inn_soup": return "Soup pot";
        case "obj_pumpkin_patch": return "Pumpkin patch";
        case "obj_weathervane_item": return "Weathervane";
        case "obj_stillwell_challenge_board": return "Stillwell's challenge board";
        case "obj_taliferro_challenge_board": return "Taliferro's challenge board";
        case "obj_animal_small_booth": return "Small animal booth";
        case "obj_animal_large_booth": return "Large animal booth";
        case "obj_animal_souvenir_booth": return "Animal souvenir booth";
        case "obj_harvest_souvenir_booth": return "Harvest souvenir booth";
        case "obj_eastern_road_thorny_steps": return "Thorny steps";
        case "obj_void_teleport": return "Teleporter";
        case "obj_chalice": return "Chalice";
    }
    // Crafting stations know their own fiddle entry ("forge" -> "Forge").
    var fiddle = inst[$ "fiddle_name"];
    if is_string(fiddle) && fiddle != "" {
        return scan_capitalize(access_humanize(fiddle));
    }
    return scan_object_name(inst, "obj_");
}
