"""The shop's prices: nearly every item of the server, sorted into categories, without the really rare ones.

    raw things   their price from data/minecraft/prices.tsv
    the rest     from its recipe: the ingredients plus 5 % (crafting), plus a bit of fuel (smelting), the cheapest
                 recipe when there are several – the Lotus plugin writes every item and recipe of the server to
                 plugins/LotusBridge/economy/items.json
    selling      30 % of the price (sell-ratio). Where dupes are allowed, what dupers make (TNT, carpets, rails, string,
                 sand …) brings less (dupe-ratio) – and so does what is made from it, by the share of duped things
                 in it (glass from duped sand, TNT minecarts from duped TNT)

Money glitches are looked for before the prices go to the server: an item must never sell for more than it costs,
no recipe may turn bought ingredients into products that sell for more than the ingredients cost (buy logs →
planks → sell, buy a block → nine ingots → sell, buy cobblestone → smelt → sell …), no ore may give more with
Fortune III than it costs, and emeralds do not sell (villagers hand them out for almost nothing). Every such loop
is closed – the product sells for less, or the ore costs more – and named in the report. The plugin adds the rest:
only plain items sell, and each player sells for a daily amount of money at most (farms and trading halls cannot
print money without end). The prices are whole cents (no rounding to win).
The file the plugin reads: plugins/LotusBridge/economy/prices.tsv (item, category, buy, sell, flags).
"""
import json
import math
import os
import re
import time

import conf

CRAFT = 1.05            # crafting adds 5 %
FUEL = 10               # cents of fuel per item smelted (coal: 3 coins for 8 items, rounded up)

# Really rare things are not for sale: what bosses, trial vaults, ancient cities or the End drop, creative-only blocks
RARE = re.compile(r"^(ELYTRA|NETHER_STAR|BEACON|DRAGON_EGG|DRAGON_HEAD|DRAGON_BREATH|TOTEM_OF_UNDYING|ENCHANTED_GOLDEN_APPLE|"
                  r"NETHERITE_.*|.*_NETHERITE_.*|NETHERITE|ANCIENT_DEBRIS|HEART_OF_THE_SEA|CONDUIT|TRIDENT|MACE|HEAVY_CORE|"
                  r".*_SPAWN_EGG|SPAWNER|TRIAL_SPAWNER|VAULT|OMINOUS_.*|TRIAL_KEY|COMMAND_BLOCK.*|.*_COMMAND_BLOCK|STRUCTURE_.*|"
                  r"JIGSAW|BARRIER|LIGHT|BEDROCK|END_PORTAL_FRAME|END_CRYSTAL|REINFORCED_DEEPSLATE|BUDDING_AMETHYST|SHULKER_SHELL|"
                  r".*SHULKER_BOX|KNOWLEDGE_BOOK|DEBUG_STICK|PETRIFIED_OAK_SLAB|ECHO_SHARD|RECOVERY_COMPASS|DISC_FRAGMENT_5|"
                  r"MUSIC_DISC_.*|SNIFFER_EGG|TORCHFLOWER_SEEDS|TORCHFLOWER|PITCHER_POD|PITCHER_PLANT|ENCHANTED_BOOK|"
                  r".*_SMITHING_TEMPLATE|.*_POTTERY_SHERD|GOAT_HORN|SCULK_SHRIEKER|SCULK_SENSOR|CALIBRATED_SCULK_SENSOR|"
                  r"SCULK_CATALYST|PLAYER_HEAD|WITHER_SKELETON_SKULL|PIGLIN_HEAD|CREEPER_HEAD|ZOMBIE_HEAD|SKELETON_SKULL|"
                  r"FROGSPAWN|.*_FROGLIGHT|TEST_.*|FILLED_MAP|WRITTEN_BOOK|POTION|SPLASH_POTION|LINGERING_POTION|TIPPED_ARROW|"
                  r"SUSPICIOUS_STEW|FIREWORK_STAR|AIR|CAVE_AIR|VOID_AIR|BUNDLE|.*_BUNDLE|CREAKING_HEART|END_PORTAL|"
                  r"NETHER_PORTAL|FIRE|SOUL_FIRE|.*_CANDLE_CAKE|SPAWN_EGG|TRIAL_.*|INFESTED_.*|SUSPICIOUS_SAND|"
                  r"SUSPICIOUS_GRAVEL|.*_MAP|MAP_.*|DIRT_PATH|FARMLAND|AXOLOTL_BUCKET|TADPOLE_BUCKET|.*_CUBE_BUCKET)$")

# What dupers make, where the server allows dupes (Paper blocks them unless told otherwise): pistons duplicate TNT,
# carpets and rails, tripwire hooks duplicate string (and themselves), end portals duplicate falling blocks
DUPE = re.compile(r"^(TNT|.*_CARPET|RAIL|POWERED_RAIL|DETECTOR_RAIL|ACTIVATOR_RAIL|TRIPWIRE_HOOK|STRING|SAND|RED_SAND|"
                  r"GRAVEL|.*_CONCRETE_POWDER|ANVIL|CHIPPED_ANVIL|DAMAGED_ANVIL)$")

# Never bought back: villagers (and raid farms) hand out emeralds for a stick or a wheat – selling them would be money
# from nothing
NO_SELL = re.compile(r"^(EMERALD|EMERALD_BLOCK)$")

# Not made by a recipe, but turned into: an axe strips a log, water hardens concrete powder, copper weathers …
# (item pattern, what it is made of; \\1 = the part in brackets) – the price is the same, no 5 % on top
TURNS = [
    (r"^STRIPPED_(.+)$", [r"\1"]),
    (r"^(\w+)_CONCRETE$", [r"\1_CONCRETE_POWDER"]),
    (r"^(?:EXPOSED|WEATHERED|OXIDIZED)_(.+)$", [r"\1"]),
    (r"^CARVED_PUMPKIN$", ["PUMPKIN"]),
    (r"^WET_SPONGE$", ["SPONGE"]),
    (r"^(COD|SALMON|PUFFERFISH|TROPICAL_FISH)_BUCKET$", ["WATER_BUCKET", r"\1"]),
    (r"^POWDER_SNOW_BUCKET$", ["BUCKET", "SNOW_BLOCK"]),
    (r"^COPPER_GOLEM_STATUE$", ["COPPER_BLOCK", "CARVED_PUMPKIN"]),
]
# what an anvil is worth once it is chipped or damaged
WORN = {"CHIPPED_ANVIL": ("ANVIL", 0.66), "DAMAGED_ANVIL": ("ANVIL", 0.33)}

# The most Fortune III gets out of a block – buying the block has to cost more than selling that brings
FORTUNE = {
    "COAL_ORE": ("COAL", 4), "DEEPSLATE_COAL_ORE": ("COAL", 4), "IRON_ORE": ("RAW_IRON", 4),
    "DEEPSLATE_IRON_ORE": ("RAW_IRON", 4), "COPPER_ORE": ("RAW_COPPER", 20), "DEEPSLATE_COPPER_ORE": ("RAW_COPPER", 20),
    "GOLD_ORE": ("RAW_GOLD", 4), "DEEPSLATE_GOLD_ORE": ("RAW_GOLD", 4), "REDSTONE_ORE": ("REDSTONE", 8),
    "DEEPSLATE_REDSTONE_ORE": ("REDSTONE", 8), "LAPIS_ORE": ("LAPIS_LAZULI", 36), "DEEPSLATE_LAPIS_ORE": ("LAPIS_LAZULI", 36),
    "DIAMOND_ORE": ("DIAMOND", 4), "DEEPSLATE_DIAMOND_ORE": ("DIAMOND", 4), "EMERALD_ORE": ("EMERALD", 4),
    "DEEPSLATE_EMERALD_ORE": ("EMERALD", 4), "NETHER_GOLD_ORE": ("GOLD_NUGGET", 24), "NETHER_QUARTZ_ORE": ("QUARTZ", 4),
    "GLOWSTONE": ("GLOWSTONE_DUST", 4), "MELON": ("MELON_SLICE", 9), "SEA_LANTERN": ("PRISMARINE_CRYSTALS", 5),
    "AMETHYST_CLUSTER": ("AMETHYST_SHARD", 16), "GILDED_BLACKSTONE": ("GOLD_NUGGET", 5), "CLAY": ("CLAY_BALL", 4),
    "SNOW_BLOCK": ("SNOWBALL", 4), "BOOKSHELF": ("BOOK", 3),
}

COLORS = ("WHITE|ORANGE|MAGENTA|LIGHT_BLUE|YELLOW|LIME|PINK|GRAY|LIGHT_GRAY|CYAN|PURPLE|BLUE|BROWN|GREEN|RED|BLACK")
# The categories, first match wins (the same ids as lib/mc/bridge/Shop.java, which shows them in this order)
CATEGORIES = [
    ("colored", r"^(%s)_(WOOL|CARPET|CONCRETE|CONCRETE_POWDER|TERRACOTTA|GLAZED_TERRACOTTA|STAINED_GLASS|STAINED_GLASS_PANE|BED|BANNER|"
                r"CANDLE|DYE|CUSHION|WOOL_SLAB|WOOL_STAIRS)$" % COLORS),
    ("tools", r"(_PICKAXE|_AXE|_SHOVEL|_HOE|_SWORD|_SPEAR|_HELMET|_CHESTPLATE|_LEGGINGS|_BOOTS|_HORSE_ARMOR|_NAUTILUS_ARMOR)$|^(BOW|CROSSBOW|ARROW|SPECTRAL_ARROW|SHIELD|"
              r"FISHING_ROD|SHEARS|FLINT_AND_STEEL|COMPASS|CLOCK|SPYGLASS|BRUSH|LEAD|NAME_TAG|SADDLE|CARROT_ON_A_STICK|"
              r"WARPED_FUNGUS_ON_A_STICK|TURTLE_HELMET|WOLF_ARMOR|MAP|BOOK|WRITABLE_BOOK|FIRE_CHARGE|SNOWBALL|EGG|FIREWORK_ROCKET)$"),
    ("redstone", r"^(REDSTONE|REDSTONE_BLOCK|REDSTONE_TORCH|REPEATER|COMPARATOR|PISTON|STICKY_PISTON|OBSERVER|HOPPER|DROPPER|DISPENSER|"
                 r"LEVER|TRIPWIRE_HOOK|DAYLIGHT_DETECTOR|TARGET|NOTE_BLOCK|REDSTONE_LAMP|TNT|CRAFTER|SCULK_SENSOR|LIGHTNING_ROD|"
                 r"SLIME_BLOCK|HONEY_BLOCK|COPPER_BULB|.*_COPPER_BULB|TRAPPED_CHEST)$|_BUTTON$|_PRESSURE_PLATE$"),
    ("transport", r"(RAIL|MINECART|_BOAT|_RAFT|_CHEST_BOAT|_CHEST_RAFT|_HARNESS)$"),
    ("food", r"^(BREAD|CAKE|COOKIE|PUMPKIN_PIE|MUSHROOM_STEW|RABBIT_STEW|BEETROOT_SOUP|GOLDEN_APPLE|GOLDEN_CARROT|GLISTERING_MELON_SLICE|"
             r"HONEY_BOTTLE|SUGAR|WHEAT|WHEAT_SEEDS|CARROT|POTATO|BAKED_POTATO|POISONOUS_POTATO|BEETROOT|BEETROOT_SEEDS|MELON|MELON_SLICE|"
             r"MELON_SEEDS|PUMPKIN|PUMPKIN_SEEDS|CARVED_PUMPKIN|JACK_O_LANTERN|SWEET_BERRIES|GLOW_BERRIES|APPLE|COCOA_BEANS|DRIED_KELP|"
             r"DRIED_KELP_BLOCK|HAY_BLOCK|BONE_MEAL|MILK_BUCKET|CHORUS_FRUIT|POPPED_CHORUS_FRUIT|BEEF|COOKED_BEEF|PORKCHOP|COOKED_PORKCHOP|"
             r"CHICKEN|COOKED_CHICKEN|MUTTON|COOKED_MUTTON|RABBIT|COOKED_RABBIT|COD|COOKED_COD|SALMON|COOKED_SALMON|TROPICAL_FISH|"
             r"PUFFERFISH|SUGAR_CANE|COMPOSTER|HONEYCOMB|BEEHIVE|BEE_NEST)$"),
    ("ores", r"(_ORE|_INGOT|_NUGGET)$|^(RAW_.*|COAL|CHARCOAL|DIAMOND|EMERALD|LAPIS_LAZULI|QUARTZ|AMETHYST_SHARD|COPPER_.*|EXPOSED_.*|"
             r"WEATHERED_.*|OXIDIZED_.*|WAXED_.*|.*_BLOCK_OF_.*|IRON_BLOCK|GOLD_BLOCK|DIAMOND_BLOCK|EMERALD_BLOCK|LAPIS_BLOCK|COAL_BLOCK|"
             r"RAW_IRON_BLOCK|RAW_GOLD_BLOCK|RAW_COPPER_BLOCK|AMETHYST_BLOCK|AMETHYST_CLUSTER|.*_AMETHYST_BUD|GLOWSTONE_DUST|FLINT|CLAY_BALL)$"),
    ("mobs", r"^(ROTTEN_FLESH|BONE|BONE_BLOCK|STRING|SPIDER_EYE|FERMENTED_SPIDER_EYE|GUNPOWDER|ENDER_PEARL|BLAZE_ROD|BLAZE_POWDER|GHAST_TEAR|"
             r"SLIME_BALL|MAGMA_CREAM|LEATHER|FEATHER|INK_SAC|GLOW_INK_SAC|PHANTOM_MEMBRANE|RABBIT_HIDE|RABBIT_FOOT|NAUTILUS_SHELL|"
             r"TURTLE_SCUTE|ARMADILLO_SCUTE|PRISMARINE_SHARD|PRISMARINE_CRYSTALS|GLASS_BOTTLE|BREWING_STAND|CAULDRON|NETHER_WART|"
             r"GLISTERING_MELON_SLICE|BLUE_EGG|BROWN_EGG|EXPERIENCE_BOTTLE|COBWEB|ITEM_FRAME|GLOW_ITEM_FRAME|DRIED_GHAST|"
             r"BREEZE_ROD|WIND_CHARGE|ENDER_EYE|.*_FISH_BUCKET|COD_BUCKET|SALMON_BUCKET|PUFFERFISH_BUCKET)$"),
    ("nether", r"^(NETHERRACK|SOUL_SAND|SOUL_SOIL|MAGMA_BLOCK|GLOWSTONE|SHROOMLIGHT|.*NETHER_BRICK.*|NETHER_BRICKS|RED_NETHER_BRICK.*|"
               r"BASALT|SMOOTH_BASALT|POLISHED_BASALT|.*BLACKSTONE.*|CRIMSON_.*|WARPED_.*|NETHER_WART_BLOCK|WARPED_WART_BLOCK|"
               r"END_STONE.*|PURPUR_.*|CHORUS_PLANT|CHORUS_FLOWER|END_ROD|OBSIDIAN|CRYING_OBSIDIAN|RESPAWN_ANCHOR|"
               r"NETHER_SPROUTS|TWISTING_VINES|WEEPING_VINES|LODESTONE|QUARTZ_.*|CHISELED_QUARTZ_BLOCK|SMOOTH_QUARTZ.*)$"),
    ("utility", r"^(CRAFTING_TABLE|FURNACE|BLAST_FURNACE|SMOKER|CHEST|BARREL|ENDER_CHEST|ANVIL|CHIPPED_ANVIL|DAMAGED_ANVIL|"
                r"ENCHANTING_TABLE|BOOKSHELF|CHISELED_BOOKSHELF|LECTERN|SMITHING_TABLE|LOOM|CARTOGRAPHY_TABLE|FLETCHING_TABLE|"
                r"GRINDSTONE|STONECUTTER|BUCKET|WATER_BUCKET|LAVA_BUCKET|POWDER_SNOW_BUCKET|.*_BUCKET|JUKEBOX|BEACON|CAMPFIRE|"
                r"SOUL_CAMPFIRE|SCAFFOLDING|LADDER|RESPAWN_ANCHOR|CONDUIT|CRAFTER|DECORATED_POT|BELL|PAPER|BOWL|STICK)$"),
    ("decoration", r"(_FENCE|_FENCE_GATE|_SIGN|_HANGING_SIGN|_PANE|_DOOR|_TRAPDOOR|_LANTERN|LANTERN|_TORCH|TORCH|_CANDLE|CANDLE|_BANNER|"
                   r"_POT|FLOWER_POT|_CHAIN|CHAIN|_BARS|_HEAD|_SKULL|PAINTING|ARMOR_STAND|_SHELF|_BANNER_PATTERN|_GOLEM_STATUE)$|^(GLASS|TINTED_GLASS|STRAW_BED|"
                   r"END_ROD|SEA_LANTERN|JACK_O_LANTERN|ITEM_FRAME|GLOW_ITEM_FRAME|BELL|CAMPFIRE|SOUL_CAMPFIRE|LECTERN|"
                   r"PINK_PETALS|WILDFLOWERS|LEAF_LITTER|DECORATED_POT|LIGHTNING_ROD|COPPER_GRATE|.*_COPPER_GRATE|HEAVY_CORE)$"),
    ("nature", r"(_SAPLING|_LEAVES|_FLOWER|_TULIP|_MUSHROOM|_MUSHROOM_BLOCK|_FUNGUS|_ROOTS|_PROPAGULE|_VINES|_CORAL|_CORAL_FAN|"
               r"_CORAL_BLOCK)$|^(DIRT|COARSE_DIRT|ROOTED_DIRT|GRASS_BLOCK|PODZOL|MYCELIUM|MUD|MUDDY_MANGROVE_ROOTS|CLAY|SAND|RED_SAND|"
               r"GRAVEL|ICE|PACKED_ICE|BLUE_ICE|SNOW|SNOW_BLOCK|POWDER_SNOW_BUCKET|MOSS_BLOCK|MOSS_CARPET|PALE_MOSS_BLOCK|PALE_MOSS_CARPET|"
               r"PALE_HANGING_MOSS|DANDELION|POPPY|BLUE_ORCHID|ALLIUM|AZURE_BLUET|OXEYE_DAISY|CORNFLOWER|LILY_OF_THE_VALLEY|"
               r"WITHER_ROSE|SUNFLOWER|LILAC|ROSE_BUSH|PEONY|LILY_PAD|VINE|SEAGRASS|SEA_PICKLE|SHORT_GRASS|TALL_GRASS|FERN|LARGE_FERN|"
               r"DEAD_BUSH|SPORE_BLOSSOM|AZALEA|FLOWERING_AZALEA|BIG_DRIPLEAF|SMALL_DRIPLEAF|GLOW_LICHEN|HANGING_ROOTS|CACTUS|"
               r"BAMBOO|KELP|SUGAR_CANE|POINTED_DRIPSTONE|DRIPSTONE_BLOCK|CALCITE|TUFF|SCULK|SCULK_VEIN|SPONGE|WET_SPONGE|"
               r"FIREFLY_BUSH|BUSH|CACTUS_FLOWER|SHORT_DRY_GRASS|TALL_DRY_GRASS|OPEN_EYEBLOSSOM|CLOSED_EYEBLOSSOM|TURTLE_EGG|"
               r"GOLDEN_DANDELION|SHELF_MUSHROOM|RED_SHRUB|RESIN_CLUMP|SULFUR_SPIKE|NYLIUM|CRIMSON_NYLIUM|WARPED_NYLIUM)$"),
    ("building", r"(_PLANKS|_LOG|_WOOD|_STEM|_HYPHAE|_STAIRS|_SLAB|_WALL|_BRICKS|_BRICK|_TILES|_PILLAR|_BLOCK)$|^(STONE|COBBLESTONE|"
                 r"MOSSY_COBBLESTONE|SMOOTH_STONE|ANDESITE|DIORITE|GRANITE|POLISHED_.*|DEEPSLATE|COBBLED_DEEPSLATE|CHISELED_.*|"
                 r"CRACKED_.*|MOSSY_.*|SANDSTONE|RED_SANDSTONE|SMOOTH_SANDSTONE|SMOOTH_RED_SANDSTONE|CUT_.*|TERRACOTTA|BRICKS|"
                 r"PRISMARINE|DARK_PRISMARINE|PRISMARINE_BRICKS|PACKED_MUD|MUD_BRICKS|RESIN_BRICKS|RESIN_BLOCK|BAMBOO_MOSAIC|"
                 r"STRIPPED_.*|CLAY|INFESTED_.*|BRICK|RESIN_BRICK|SULFUR|POTENT_SULFUR|CINNABAR)$"),
]
CATEGORY_RX = [(c, re.compile(r)) for c, r in CATEGORIES]


def category(item):
    for c, rx in CATEGORY_RX:
        if rx.search(item):
            return c
    return "misc"


SMALL_WORDS = {"of", "the", "a", "an", "on", "and", "o"}


def nice(item):
    """BANE_OF_ARTHROPODS → Bane of Arthropods"""
    words = item.lower().split("_")
    return " ".join(w if i and w in SMALL_WORDS else w.capitalize() for i, w in enumerate(words))


def load_base(root):
    """data/minecraft/prices.tsv → {ITEM: cents}"""
    out = {}
    try:
        with open(os.path.join(root, "data", "minecraft", "prices.tsv"), encoding="utf-8") as f:
            for line in f:
                if not line.strip() or line.startswith("#"):
                    continue
                p = line.rstrip("\n").split("\t")
                if len(p) >= 2:
                    try:
                        out[p[0].strip().upper()] = int(round(float(p[1]) * 100))
                    except ValueError:
                        pass
    except OSError:
        pass
    return out


def load_books(root):
    """data/minecraft/books.tsv → {enchantment: cents of its highest level}"""
    out = {}
    try:
        with open(os.path.join(root, "data", "minecraft", "books.tsv"), encoding="utf-8") as f:
            for line in f:
                if not line.strip() or line.startswith("#"):
                    continue
                p = line.rstrip("\n").split("\t")
                if len(p) >= 2:
                    try:
                        out[p[0].strip().lower()] = int(round(float(p[1]) * 100))
                    except ValueError:
                        pass
    except OSError:
        pass
    return out


ROMAN = ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]


def book_rows(enchantments, books):
    """Enchanted books for the shop: every level of every enchantment but the curses → {ENCHANTED_BOOK@id:level: row}.
    The highest level costs what books.tsv says (or, for one it does not know, what its rarity suggests), the lower
    ones their share. The shop does not buy books back."""
    rows = {}
    for e in enchantments or []:
        key = str(e.get("key") or "")
        if not key or e.get("curse"):
            continue
        eid = key.split(":", 1)[1] if key.startswith("minecraft:") else key
        top = books.get(eid)
        if top is None:
            weight = int(e.get("weight") or 5)
            top = {10: 6000, 5: 12000, 2: 20000, 1: 30000}.get(weight, 15000) * (3 if e.get("treasure") else 2) // 2
        hi = max(1, min(10, int(e.get("max") or 1)))
        for lvl in range(1, hi + 1):
            cents = max(100, int(round(top * lvl / hi / 100.0)) * 100)
            name = nice(eid.split(":")[-1]) + ("" if hi == 1 else " " + ROMAN[lvl])
            rows["ENCHANTED_BOOK@%s:%d" % (eid, lvl)] = {"cat": "books", "buy": cents, "sell": 0, "dupe": False,
                                                       "name": name + " book", "book": True}
    return rows


def load_items(path):
    """What the plugin wrote: {"items": [{id, stack, block, food}], "recipes": [{type, result, count, inputs}]}"""
    try:
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
        if isinstance(d, dict) and isinstance(d.get("items"), list):
            return d
    except (OSError, ValueError):
        pass
    return None


def turns(items):
    """The TURNS as recipes of their own (type "turn": no 5 % on top) for the items this server has"""
    known = set(items)
    out = []
    for it in sorted(known):
        for rx, parts in TURNS:
            m = re.match(rx, it)
            if not m:
                continue
            ins = [m.expand(p) for p in parts]
            ins = ["COPPER_BLOCK" if i == "COPPER" else i for i in ins]
            if all(i in known for i in ins) and it not in ins:
                out.append({"type": "turn", "result": it, "count": 1, "inputs": [[i] for i in ins]})
            break
    return out


def derive(items, recipes, base, fixed=()):
    """Prices for everything a recipe makes from priced things: the cheapest recipe, rounds until nothing changes.
    A price from data/minecraft/prices.tsv stays – unless a recipe makes the item for less than half of it (the
    game made it craftable: name tags from paper and a nugget). A fixed price (the server's own) always stays."""
    price = {k: v for k, v in base.items()}
    known = {i["id"] for i in items}
    for _ in range(14):
        changed = False
        for r in recipes:
            res = r.get("result")
            if not res or res not in known or RARE.match(res):
                continue
            cents = recipe_cost(r, price)
            if cents is None:
                continue
            if res in fixed:
                continue
            if res in base:
                if cents * 2 < base[res] and cents < price[res]:
                    price[res] = cents
                    changed = True
            elif res not in price or cents < price[res]:
                price[res] = cents
                changed = True
        for k, (of, share) in WORN.items():
            if k in known and of in price and k not in base:
                v = max(1, int(price[of] * share))
                if price.get(k) != v:
                    price[k] = v
                    changed = True
        if not changed:
            break
    return price


def recipe_cost(r, price):
    """What one of the recipe's products costs from the current prices, or None"""
    n = max(1, int(r.get("count") or 1))
    total = 0
    for choices in r.get("inputs", []):
        cs = [price[c] for c in choices if c in price and not RARE.match(c)]
        if not cs:
            return None
        total += min(cs)
    if total <= 0:
        return None
    t = r.get("type")
    each = total + FUEL if t == "smelt" else total if t == "turn" else total * CRAFT
    return max(1, int(math.ceil(each / n)))


def dupe_shares(items, recipes, price, base):
    """How much of each item's worth comes from duped things (0 … 1): a duped item 1, glass from duped sand most of
    it. The highest share of any recipe counts – whichever way a player makes it, it never sells for more than the
    duped things in it would. Raw things keep their own (wool from sheep is no duped string)."""
    share = {k: 1.0 for k in price if DUPE.match(k)}
    for _ in range(14):
        changed = False
        for r in recipes:
            res = r.get("result")
            if res not in price or DUPE.match(res) or price[res] == base.get(res):
                continue
            tot = dup = 0.0
            ok = True
            for choices in r.get("inputs", []):
                ps = [price[c] for c in choices if c in price]
                if not ps:
                    ok = False
                    break
                p = min(ps)
                tot += p
                dup += p * max(share.get(c, 0.0) for c in choices)
            if not ok or tot <= 0:
                continue
            f = round(dup / tot, 3)
            if f > share.get(res, 0.0) + 0.001:
                share[res] = f
                changed = True
        if not changed:
            break
    return share


def build(items_doc, base, settings=None, own=None, books=None):
    """→ (rows {ITEM: {"cat", "buy", "sell", "dupe", "name"}}, report). settings: sell (0.3), dupe (0.35), dupes (False:
    the server blocks dupes, nothing counts as duped). own: the server's own prices from the panel
    {ITEM: {"buy": cents|None, "sell": cents|None, "off": bool}}."""
    settings = settings or {}
    sell_ratio = float(settings.get("sell", 0.3))
    dupe_ratio = float(settings.get("dupe", 0.35))
    dupes = bool(settings.get("dupes", False))
    own = own or {}
    items = items_doc.get("items", []) if items_doc else [{"id": k} for k in base]
    recipes = list(items_doc.get("recipes", [])) if items_doc else []
    recipes += turns([i["id"] for i in items])
    # the server's own buy prices count like Lotus' raw prices: what is made from them follows
    fixed = {k: int(o["buy"]) for k, o in own.items() if o.get("buy") is not None and not RARE.match(k)}
    price = derive(items, recipes, dict(base, **fixed), set(fixed))
    share = dupe_shares(items, recipes, price, base) if dupes else {}
    rows = {}
    rare = 0
    for it in items:
        k = it["id"]
        if RARE.match(k):
            rare += 1
            continue
        if k not in price:
            continue
        f = share.get(k, 0.0)
        buy = price[k]
        sell = 0 if NO_SELL.match(k) else int(buy * sell_ratio * (1 - f + f * dupe_ratio))
        rows[k] = {"cat": category(k), "buy": buy, "sell": sell, "dupe": f >= 0.5, "name": nice(k)}
        if 0 < f < 1:
            rows[k]["share"] = f
    rows.update(book_rows(items_doc.get("enchantments") if items_doc else [], books or {}))
    # the server's own prices (and what it took out of the shop)
    for k, o in own.items():
        if k not in rows and o.get("buy") and not RARE.match(k):
            rows[k] = {"cat": category(k), "buy": 0, "sell": 0, "dupe": bool(dupes and DUPE.match(k)), "name": nice(k)}
        if k not in rows:
            continue
        if o.get("off"):
            rows[k]["off"] = True
        if o.get("buy") is not None:
            rows[k]["buy"] = max(0, int(o["buy"]))
        if o.get("sell") is not None:
            rows[k]["sell"] = max(0, int(o["sell"]))
        rows[k]["own"] = True
    fixes = check(rows, recipes)
    known = {i["id"] for i in items}
    missing = sorted(k for k in known if k not in rows and not RARE.match(k))
    report = {"items": len([r for r in rows.values() if not r.get("off")]), "rare": rare, "fixes": fixes,
              "recipes": len(recipes), "fromServer": bool(items_doc), "missing": missing,
              "dupes": len([r for r in rows.values() if r["dupe"] and not r.get("off")]) if dupes else 0}
    return rows, report


def check(rows, recipes, fix=True):
    """Money glitches: an ore that gives more with Fortune III than it costs, or anything that sells for more than
    the cheapest way to get it – buying it, or making it from what the shop sells (logs → planks → slabs, a block →
    nine ingots, cobblestone → stone …). Each one is closed (when fix): the ore's buy price goes up, the sell price
    down → [{item, price: "buy"|"sell", was, now, why}]"""
    out = []
    for k, (drop, n) in sorted(FORTUNE.items()):
        r, d = rows.get(k), rows.get(drop)
        if not r or not d or r.get("off") or r["buy"] <= 0 or d["sell"] <= 0:
            continue
        worth = d["sell"] * n
        if worth > r["buy"] * 0.95:
            now = int(math.ceil(worth / 0.95))
            out.append({"item": k, "price": "buy", "was": r["buy"], "now": now,
                        "why": "Fortune III gets up to %d %s out of it, which sell for %s" % (n, nice(drop), money(worth))})
            if fix:
                r["buy"] = now
    # the cheapest way to get each thing: bought, or made by the player from what is bought (no 5 % on top, no fuel)
    cost, how = {}, {}
    for k, r in rows.items():
        if not r.get("off") and r["buy"] > 0:
            cost[k], how[k] = float(r["buy"]), None
    for _ in range(20):
        changed = False
        for rc in recipes:
            res = rc.get("result")
            if res not in rows:
                continue
            total = 0.0
            for choices in rc.get("inputs", []):
                cs = [cost[c] for c in choices if c in cost]
                if not cs:
                    total = None
                    break
                total += min(cs)
            if total is None:
                continue
            each = total / max(1, int(rc.get("count") or 1))
            if res not in cost or each < cost[res] - 0.001:
                cost[res], how[res] = each, (rc.get("type"), total, max(1, int(rc.get("count") or 1)))
                changed = True
        if not changed:
            break
    for k in sorted(rows):
        r = rows[k]
        if r.get("off") or r["sell"] <= 0 or k not in cost:
            continue
        if how[k] is None:
            if r["sell"] > r["buy"]:
                out.append({"item": k, "price": "sell", "was": r["sell"], "now": r["buy"], "why": "sold for more than it costs"})
                if fix:
                    r["sell"] = r["buy"]
        elif r["sell"] > cost[k]:
            kind, total, n = how[k]
            now = int(cost[k] * 0.95)
            word = {"smelt": "smelted", "cut": "cut", "turn": "made"}.get(kind, "crafted")
            out.append({"item": k, "price": "sell", "was": r["sell"], "now": now,
                        "why": "%s from things the shop sells for %s%s" % (word, money(int(round(total))),
                                                                           " (%d at once)" % n if n > 1 else "")})
            if fix:
                r["sell"] = now
    return out


def money(cents):
    """12.50, 12 (never 12.5 – cents are two digits)"""
    return "%d" % (cents // 100) if cents % 100 == 0 else "%.2f" % (cents / 100.0)


def write_tsv(path, rows):
    """plugins/LotusBridge/economy/prices.tsv – written only when it changed. → True when written"""
    lines = ["# Lotus shop – made by the web panel (lib/mc/web/economy.py): item, category, buy and sell in cents, flags\n"]
    for k in sorted(rows):
        r = rows[k]
        if r.get("off") or (r["buy"] <= 0 and r["sell"] <= 0):
            continue
        lines.append("%s\t%s\t%d\t%d\t%s\n" % (k, r["cat"], r["buy"], r["sell"], "dupe" if r["dupe"] else ""))
    text = "".join(lines)
    try:
        with open(path, encoding="utf-8") as f:
            if f.read() == text:
                return False
    except OSError:
        pass
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)
    return True


def load_own(path):
    """.lotus/prices-own.tsv: item, buy, sell (cents or -), off"""
    out = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                p = line.rstrip("\n").split("\t")
                if len(p) < 4 or line.startswith("#"):
                    continue
                out[p[0]] = {"buy": None if p[1] == "-" else int(p[1]), "sell": None if p[2] == "-" else int(p[2]),
                             "off": p[3] == "off"}
    except (OSError, ValueError):
        pass
    return out


def save_own(path, own):
    lines = ["# The shop prices this server changed in the web panel: item, buy, sell (cents, - = Lotus' price), off\n"]
    for k in sorted(own):
        o = own[k]
        if o.get("buy") is None and o.get("sell") is None and not o.get("off"):
            continue
        lines.append("%s\t%s\t%s\t%s\n" % (k, "-" if o.get("buy") is None else int(o["buy"]),
                                           "-" if o.get("sell") is None else int(o["sell"]), "off" if o.get("off") else ""))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write("".join(lines))
    os.replace(tmp, path)


def log(path, limit=60):
    """The newest transactions of plugins/LotusBridge/economy/log.tsv → [{t, kind, name, what, cents, balance}]"""
    out = []
    try:
        with open(path, "rb") as f:
            f.seek(0, 2)
            size = f.tell()
            f.seek(max(0, size - 64000))
            lines = f.read().decode("utf-8", "replace").splitlines()[-limit:]
    except OSError:
        return out
    for line in lines:
        p = line.split("\t")
        if len(p) >= 7:
            try:
                out.append({"t": int(p[0]), "kind": p[1], "uuid": p[2], "name": p[3], "what": p[4], "cents": int(p[5]),
                            "balance": int(p[6])})
            except ValueError:
                pass
    return list(reversed(out))


# ── One server: its settings, its prices, its money ─────────

# the unsupported-settings in config/paper-global.yml that let dupers work (Paper turns them off): pistons (TNT,
# carpets, rails), tripwire hooks (string), end portals (falling blocks: sand, gravel, concrete powder, anvils)
PAPER_DUPES = ("allow-piston-duplication", "skip-tripwire-hook-placement-validation", "allow-unsafe-end-portal-teleportation")


def paths(srv_dir):
    d = os.path.join(srv_dir, "plugins", "LotusBridge", "economy")
    return {"dir": d, "items": os.path.join(d, "items.json"), "prices": os.path.join(d, "prices.tsv"),
            "balances": os.path.join(d, "balances.json"), "log": os.path.join(d, "log.tsv"),
            "own": os.path.join(srv_dir, ".lotus", "prices-own.tsv"),
            "report": os.path.join(srv_dir, ".lotus", "prices-report.json")}


def paper_dupes(srv_dir, on=None):
    """config/paper-global.yml: whether dupers work (on=None) or let them (True) / stop them (False) → True/False,
    or None when the file is not there yet (the server writes it when it first starts)"""
    p = os.path.join(srv_dir, "config", "paper-global.yml")
    try:
        with open(p, encoding="utf-8") as f:
            lines = f.read().split("\n")
    except OSError:
        return None
    rx = re.compile(r"^(\s+)(%s):\s*(true|false)\s*$" % "|".join(re.escape(k) for k in PAPER_DUPES))
    inside, found, changed = False, [], False
    for i, line in enumerate(lines):
        if re.match(r"^unsupported-settings:\s*$", line):
            inside = True
            continue
        if inside and re.match(r"^\S", line):
            inside = False
        m = rx.match(line) if inside else None
        if not m:
            continue
        found.append(m.group(3) == "true")
        if on is not None and (m.group(3) == "true") != on:
            lines[i] = "%s%s: %s" % (m.group(1), m.group(2), "true" if on else "false")
            changed = True
    if changed:
        tmp = p + ".part"
        with open(tmp, "w", encoding="utf-8") as f:
            f.write("\n".join(lines))
        os.replace(tmp, p)
    if on is not None:
        return on
    return any(found)


def values(cfg, srv_dir):
    """[economy] of lotus.txt, cleaned, with the defaults – allow-dupes as Paper has it when lotus.txt says nothing"""
    v = conf.section_values(cfg, "economy", conf.ECONOMY, conf.ECONOMY_DEFAULTS)
    if not (cfg and cfg.get("economy", "allow-dupes")):
        v["allow-dupes"] = "on" if paper_dupes(srv_dir) else "off"
    return v


def plugin_settings(v):
    """[economy] → what the plugin reads (panel.json "economy")"""
    return {"on": conf.yes(v["on"]), "currency": (v["currency"] or "Coins")[:24], "symbol": (v["symbol"] or "")[:8],
            "decimals": conf.yes(v["decimals"]), "start": conf.coins(v["start"]) or 0,
            "dailyLimit": conf.coins(v["daily-limit"]) or 0, "dupeLimit": conf.coins(v["dupe-limit"]) or 0}


def _mtime(p):
    try:
        return os.stat(p).st_mtime_ns
    except OSError:
        return 0


def prices_for(root, srv_dir, v):
    """The shop of one server (nothing is written) → (rows, report)"""
    p = paths(srv_dir)
    items_doc = load_items(p["items"])
    rows, rep = build(items_doc, load_base(root), {"sell": conf.percent(v["sell-ratio"]), "dupe": conf.percent(v["dupe-ratio"]),
                                                   "dupes": conf.yes(v["allow-dupes"])}, load_own(p["own"]), load_books(root))
    rep["version"] = items_doc.get("version") if items_doc else None
    return rows, rep


def rebuild(root, srv_dir, v, force=False):
    """plugins/LotusBridge/economy/prices.tsv, when something it comes from changed (the plugin's list of items,
    Lotus' prices, the server's own, the ratios) → the report, or None when nothing had to be done"""
    p = paths(srv_dir)
    if not os.path.isdir(os.path.dirname(p["dir"])):
        return None
    stamp = json.dumps([_mtime(p["items"]), _mtime(p["own"]), _mtime(os.path.join(root, "data", "minecraft", "prices.tsv")),
                        _mtime(os.path.join(root, "data", "minecraft", "books.tsv")),
                        v["sell-ratio"], v["dupe-ratio"], v["allow-dupes"], 3])
    old = read_json(p["report"])
    if not force and old and old.get("stamp") == stamp and os.path.exists(p["prices"]):
        return None
    rows, rep = prices_for(root, srv_dir, v)
    write_tsv(p["prices"], rows)
    rep["stamp"], rep["at"] = stamp, int(time.time())
    write_json(p["report"], rep)
    return rep


def read_json(p):
    try:
        with open(p, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else None
    except (OSError, ValueError):
        return None


def write_json(p, d):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    tmp = p + ".part"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False)
    os.replace(tmp, p)


def balances(srv_dir):
    """{uuid: cents} as the plugin saved them"""
    d = read_json(paths(srv_dir)["balances"]) or {}
    out = {}
    for k, c in d.items():
        try:
            out[k] = max(0, int(c))
        except (TypeError, ValueError):
            pass
    return out


def set_balance(srv_dir, uuid, cents):
    """While the server is stopped: one player's money, straight into balances.json (the plugin reads it when it
    starts) → False when the file cannot be read (it is never overwritten then)"""
    p = paths(srv_dir)["balances"]
    if os.path.exists(p):
        d = read_json(p)
        if d is None:
            return False
    else:
        d = {}
    d[uuid] = max(0, min(1000000000000, int(cents)))
    write_json(p, d)
    return True
