// Mistria Access: shops.
//
// A shop (StoreMenu) is a shelf of up to 25 picture squares on the left, a
// receipt on the right with a six-slot basket and a Buy button, and, when the
// shop has more than one category, a carousel of icons above the shelf that
// the bracket keys turn. The squares carry only an icon and a price, so their
// names come from the store's stock list.
//
//   shelf square   "Turnip Seed, 20 tesserae" plus "can't afford" / "2 in basket"
//   E on a square  adds one to the basket; the running total is queued after
//   basket square  "Turnip Seed, 2, basket slot 1" (E takes one back out)
//   Buy            "Buy, total 60 tesserae"
//   [ and ]        change category: "Seeds, 12 items"

#macro SHOP global.__fom_shop
SHOP = { menu: undefined, total: undefined, stock: undefined };

function shop_menu() {
    return ANCHOR.get_menu(Menu.Store);
}

function shop_price(store, item) {
    return round(item.store_value() * store.price_markup);
}

function shop_in_basket(store, item) {
    var n = 0;
    var slots = store.basket.slots;
    for (var i = 0; i < slots.count(); i++) {
        var s = slots.get(i);
        if s.count > 0 && s.item != undefined && s.item.partial_eq(item) {
            n += s.count;
        }
    }
    return n;
}

// The category's icon name from the store data ("spr_ui_store_category_icon_seeds"),
// which keeps the raw strings the game turns into sprites.
function shop_category_icon_name(store, idx) {
    var raw = fiddle_get("stores");
    var keys = struct_get_names(raw);
    for (var i = 0; i < array_length(keys); i++) {
        if string_to_store(keys[i]) != store.store.id {
            continue;
        }
        var cats = raw[$ keys[i]].categories;
        if idx < array_length(cats) && is_string(cats[idx][$ "icon"]) {
            return cats[idx].icon;
        }
    }
    return undefined;
}

// "Seeds, 12 items": the current category, named after its icon.
function shop_category_name(store) {
    var cats = store.categories;
    var idx = -1;
    for (var i = 0; i < cats.count(); i++) {
        if cats.get(i).items == store.stock {
            idx = i;
            break;
        }
    }
    var name = "";
    if idx >= 0 && cats.count() > 1 {
        name = "Category " + string(idx + 1) + " of " + string(cats.count());
        try {
            var icon = shop_category_icon_name(store, idx);
            if icon != undefined {
                name = scan_capitalize(access_humanize(access_after(icon, "spr_ui_store_category_icon_")));
            }
        } catch (e) {
            access_report("shop category", e);
        }
    }
    var count = store.stock.count();
    var items = string(count) + (count == 1 ? " item" : " items");
    return name == "" ? items : (name + ", " + items);
}

// Said when the shop opens (from the menu spawn hook), before the first item.
function shop_announce_open(store) {
    SHOP.menu = store;
    SHOP.total = store.basket_total;
    SHOP.stock = store.stock;
    var name = "Shop";
    try {
        name = access_clean(local_get(store.store.name));
    } catch (e) {
        name = "Shop";
    }
    var hint = store.categories.count() > 1 ? "Bracket keys change category. " : "";
    access_say(name + ". " + shop_category_name(store) + ". " + hint
        + "E adds to the basket. Right past the last column goes to the basket; Buy is below the basket's last slot");
}

// Labels for the shop's picture controls (called from access_custom).
function shop_custom(node, out) {
    var store = shop_menu();
    if store == undefined {
        return false;
    }
    var nodes = store[$ "shelf_item_nodes"];
    if nodes != undefined {
        for (var i = 0; i < nodes.count(); i++) {
            if nodes.get(i).icon != node {
                continue;
            }
            out.hide_own = true;      // the square's own text is the bare price
            var item = store.stock.try_get(i);
            if item == undefined {
                out.label = "Empty shelf";
                return true;
            }
            var price = shop_price(store, item);
            out.label = item.get_display_name() + ", " + string(price) + " tesserae";
            var bits = [];
            if price > ARI.get_gold() - store.basket_total {
                array_push(bits, "can't afford");
            }
            var n = shop_in_basket(store, item);
            if n > 0 {
                array_push(bits, string(n) + " in basket");
            }
            out.extra = access_join(bits, ", ");
            return true;
        }
    }
    if node == store[$ "buy_button"] {
        out.hide_own = true;
        out.label = "Buy, total " + string(store.basket_total) + " tesserae";
        if store.basket_total == 0 {
            out.extra = "basket empty";
        }
        return true;
    }
    return false;
}

// Called every frame from access_step: the opening line, category changes,
// and the running total.
function shop_step() {
    var store = shop_menu();
    if store == undefined {
        SHOP.menu = undefined;
        return;
    }
    if SHOP.menu != store {
        // Opened without going through the spawn hook; just start tracking it.
        SHOP.menu = store;
        SHOP.total = store.basket_total;
        SHOP.stock = store.stock;
        return;
    }
    if store.stock != SHOP.stock {
        SHOP.stock = store.stock;
        access_say(shop_category_name(store));
    }
    if store.basket_total != SHOP.total {
        SHOP.total = store.basket_total;
        var left = ARI.get_gold() - store.basket_total;
        // Buy stays locked (and out of reach) while the basket costs more than you have.
        var rest = left >= 0 ? (string(left) + " left") : (string(-left) + " more than you have");
        access_notify("Total " + string(store.basket_total) + ", " + rest);
    }
}
