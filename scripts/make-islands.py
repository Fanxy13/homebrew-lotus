#!/usr/bin/env python3
"""Builds the spawn islands Lotus comes with: data/minecraft/islands/*.litematic.

Each one is made here, block by block, from a seed – floating islands with a rocky underside that narrows to a
point, and on top a place to start: the spawn in the middle (the plugin puts the spawn on the middle of the island),
room around it, and the edge free to jump off with the spawn elytra. Run it again after a change:

    python3 scripts/make-islands.py

The web panel shows them on its Island page; a server can also take any other .litematic (Litematica's format).
"""
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "lib", "mc", "web"))
import litematic  # noqa: E402

OUT = os.path.join(HERE, "..", "data", "minecraft", "islands")

LEAF = "[distance=1,persistent=true,waterlogged=false]"
FENCE = "[east=false,north=false,south=false,waterlogged=false,west=false]"
LANTERN = "lantern[hanging=false,waterlogged=false]"


class Island:
    def __init__(self, seed):
        self.b = {}
        self.r = random.Random(seed)

    def set(self, x, y, z, st):
        self.b[(x, y, z)] = st

    def get(self, x, y, z):
        return self.b.get((x, y, z))

    def clear(self, x, y, z):
        self.b.pop((x, y, z), None)

    def body(self, radius, top, depth, surface="grass_block[snowy=false]", soil="dirt", rock=("stone",),
             ores=(), wobble=1.6, squash=1.0, shape=None):
        """The island itself: a round top (with an uneven edge), soil under it, rock that narrows to a point.
        → the footprint {(x, z): distance 0 … 1}"""
        foot = {}
        phase = [self.r.uniform(0, math.tau) for _ in range(4)]
        for x in range(-radius - 2, radius + 3):
            for z in range(-radius - 2, radius + 3):
                a = math.atan2(z, x)
                edge = radius + wobble * (math.sin(3 * a + phase[0]) * 0.6 + math.sin(5 * a + phase[1]) * 0.4)
                d = math.hypot(x, z * squash) if shape is None else shape(x, z)
                if d <= edge:
                    foot[(x, z)] = d / max(1.0, edge)
        for (x, z), f in foot.items():
            self.set(x, top, z, surface)
            down = int(round((1 - f) ** 0.75 * depth + self.r.uniform(-1.2, 1.2)))
            down = max(1, down)
            for k in range(1, down + 1):
                y = top - k
                if k <= 3 and k < down:
                    st = soil
                else:
                    st = self.r.choice(rock)
                    if ores and self.r.random() < 0.05:
                        st = self.r.choice(ores)
                self.set(x, y, z, st)
            # roots and vines hang from the underside near the edge
            if f > 0.7 and self.r.random() < 0.08:
                self.set(x, top - down - 1, z, "hanging_roots[waterlogged=false]")
        return foot

    def tree(self, x, y, z, log, leaves, height=5, radius=2, round_top=True):
        """A trunk and a round crown (a little uneven, so no two trees look the same)"""
        for k in range(height):
            self.set(x, y + k, z, log + "[axis=y]")
        cy = y + height - 1
        rv = max(2.0, radius * 0.75)
        for dx in range(-radius - 1, radius + 2):
            for dz in range(-radius - 1, radius + 2):
                for dy in range(-int(rv) - 1, int(rv) + 2):
                    d = (dx / (radius + 0.5)) ** 2 + (dz / (radius + 0.5)) ** 2 + ((dy - 0.6) / rv) ** 2
                    if d > 1.0 or (d > 0.72 and self.r.random() < 0.45):
                        continue
                    p = (x + dx, cy + dy, z + dz)
                    if p not in self.b:
                        self.set(*p, leaves + LEAF)

    def flowers(self, foot, top, kinds, share, keep=()):
        for (x, z), f in foot.items():
            if (x, z) in keep or self.get(x, top, z) is None or self.get(x, top + 1, z) is not None:
                continue
            if not self.get(x, top, z).startswith(("grass_block", "moss_block", "podzol")):
                continue
            if self.r.random() < share:
                self.set(x, top + 1, z, self.r.choice(kinds))

    def path(self, pts, y, st, width=1):
        for (x0, z0), (x1, z1) in zip(pts, pts[1:]):
            n = max(abs(x1 - x0), abs(z1 - z0), 1)
            for i in range(n + 1):
                x = round(x0 + (x1 - x0) * i / n)
                z = round(z0 + (z1 - z0) * i / n)
                for dx in range(-(width // 2), width - width // 2):
                    for dz in range(-(width // 2), width - width // 2):
                        if self.get(x + dx, y, z + dz):
                            self.set(x + dx, y, z + dz, st)
                            self.clear(x + dx, y + 1, z + dz)


def plaza(isl, top, r, center, ring, lamp_ring=None):
    """The spawn in the middle: a round plaza, a mark in its center."""
    for x in range(-r, r + 1):
        for z in range(-r, r + 1):
            d = math.hypot(x, z)
            if d <= r + 0.3:
                isl.set(x, top, z, ring if d > r - 1.2 else center)
                for k in range(1, 4):
                    isl.clear(x, top + k, z)
    isl.set(0, top, 0, "pink_glazed_terracotta[facing=north]")
    if lamp_ring:
        for (x, z) in ((r + 1, 0), (-r - 1, 0), (0, r + 1), (0, -r - 1)):
            if isl.get(x, top, z):
                isl.clear(x, top + 1, z)
                isl.set(x, top + 1, z, lamp_ring + FENCE)
                isl.set(x, top + 2, z, LANTERN)


def lotus_pond():
    i = Island(11)
    top = 14
    foot = i.body(15, top, 15, rock=("stone", "stone", "andesite", "tuff"),
                  ores=("coal_ore", "iron_ore", "copper_ore"))
    # the pond, to the north-east, with lily pads and a cherry bridge
    pond = {(x, z) for (x, z) in foot if math.hypot(x - 6, z + 5) <= 4.6}
    for (x, z) in pond:
        i.set(x, top, z, "water[level=0]")
        i.set(x, top - 1, z, "water[level=0]" if math.hypot(x - 6, z + 5) <= 3.4 else "clay")
        i.set(x, top - 2, z, "clay")
        if math.hypot(x - 6, z + 5) <= 3.4 and i.r.random() < 0.28:
            i.set(x, top + 1, z, "lily_pad")
    for (x, z) in foot:
        if (x, z) not in pond and math.hypot(x - 6, z + 5) <= 5.6:
            i.set(x, top, z, "sand")
    for x in range(1, 12):
        z = -5
        if i.get(x, top, z) == "water[level=0]" or i.get(x, top, z) == "sand":
            i.clear(x, top + 1, z)
            i.set(x, top + 1, z, "cherry_slab[type=bottom,waterlogged=false]")
    # cherry trees and a ring of pink around the plaza
    for (x, z) in ((-8, -6), (-6, 8), (9, 7)):
        i.tree(x, top + 1, z, "cherry_log", "cherry_leaves", height=4, radius=3)
    plaza(i, top, 3, "calcite", "polished_diorite", lamp_ring="cherry_fence")
    keep = {(x, z) for x in range(-5, 6) for z in range(-5, 6) if math.hypot(x, z) <= 4.5}
    i.flowers(foot, top, ["pink_petals[facing=north,flower_amount=4]", "pink_petals[facing=east,flower_amount=3]",
                          "pink_tulip", "allium", "short_grass", "short_grass", "azure_bluet", "lily_of_the_valley"],
              0.42, keep)
    i.path([(0, 3), (0, 13)], top, "dirt_path")
    i.path([(-3, 0), (-13, 0)], top, "dirt_path")
    return i, "Lotus Pond", "A round meadow with a lotus pond, cherry trees and a calcite plaza for the spawn"


def sky_garden():
    i = Island(23)
    top = 12
    sq = lambda x, z: max(abs(x), abs(z)) * 1.0  # noqa: E731
    foot = i.body(12, top, 13, rock=("stone", "cobblestone", "mossy_cobblestone"), wobble=0.4, shape=sq)
    # a low hedge around the edge with gaps toward the four sides
    for (x, z), f in foot.items():
        if max(abs(x), abs(z)) in (10, 11) and min(abs(x), abs(z)) > 2:
            i.set(x, top + 1, z, "azalea_leaves" + LEAF if i.r.random() < 0.8 else "flowering_azalea_leaves" + LEAF)
    # beds of flowers in the four corners
    for sx in (-1, 1):
        for sz in (-1, 1):
            for x in range(4, 9):
                for z in range(4, 9):
                    p = (sx * x, sz * z)
                    i.set(p[0], top, p[1], "moss_block")
                    if i.r.random() < 0.8:
                        i.set(p[0], top + 1, p[1], i.r.choice(["red_tulip", "orange_tulip", "white_tulip", "pink_tulip",
                                                               "cornflower", "oxeye_daisy", "allium"]))
    # stone paths in a cross
    for k in range(-11, 12):
        for w in (-1, 0, 1):
            for (x, z) in ((k, w), (w, k)):
                if (x, z) in foot:
                    i.set(x, top, z, "stone_bricks" if abs(w) == 1 else "polished_andesite")
                    i.clear(x, top + 1, z)
    # the fountain is the spawn: a basin around it, water in the corners
    for x in range(-3, 4):
        for z in range(-3, 4):
            i.set(x, top, z, "smooth_stone")
            for k in range(1, 4):
                i.clear(x, top + k, z)
    for (x, z) in ((-3, -3), (3, -3), (-3, 3), (3, 3)):
        i.set(x, top, z, "water[level=0]")
        i.set(x, top - 1, z, "stone_bricks")
        for (dx, dz) in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            if max(abs(x + dx), abs(z + dz)) == 4:
                i.set(x + dx, top + 1, z + dz, "stone_brick_slab[type=bottom,waterlogged=false]")
    i.set(0, top, 0, "pink_glazed_terracotta[facing=north]")
    for (x, z) in ((5, 0), (-5, 0), (0, 5), (0, -5)):
        i.set(x, top + 1, z, "stone_brick_wall[east=none,north=none,south=none,up=true,waterlogged=false,west=none]")
        i.set(x, top + 2, z, LANTERN)
    return i, "Sky Garden", "A square garden: hedges, four flower beds, stone paths and a fountain plaza"


def crystal_isle():
    i = Island(37)
    top = 13
    foot = i.body(12, top, 16, surface="calcite", soil="calcite",
                  rock=("smooth_basalt", "calcite", "tuff", "deepslate"), ores=("amethyst_block",), wobble=2.0)
    for (x, z), f in foot.items():
        if f > 0.35 and i.r.random() < 0.5:
            i.set(x, top, z, "amethyst_block")
    # crystals: amethyst spires of different heights, clusters on top
    spires = [(-6, -5, 6), (7, -3, 5), (-3, 8, 4), (5, 6, 7), (-8, 3, 3)]
    for (x, z, h) in spires:
        for k in range(1, h + 1):
            w = 1 if k > h // 2 else 2
            for dx in range(-w + 1, w):
                for dz in range(-w + 1, w):
                    if abs(dx) + abs(dz) <= w - 1:
                        i.set(x + dx, top + k, z + dz, "amethyst_block")
        i.set(x, top + h + 1, z, "amethyst_cluster[facing=up,waterlogged=false]")
    for (x, z), f in foot.items():
        if i.get(x, top + 1, z) is None and i.r.random() < 0.06 and f > 0.4:
            i.set(x, top + 1, z, i.r.choice(["small_amethyst_bud[facing=up,waterlogged=false]",
                                              "medium_amethyst_bud[facing=up,waterlogged=false]"]))
    plaza(i, top, 3, "purpur_block", "smooth_quartz")
    for (x, z) in ((4, 0), (-4, 0), (0, 4), (0, -4)):
        i.set(x, top + 1, z, "end_rod[facing=up]")
    return i, "Crystal Isle", "Calcite and amethyst: crystal spires around a purpur plaza, lit by end rods"


def cozy_camp():
    i = Island(53)
    top = 12
    foot = i.body(13, top, 14, rock=("stone", "andesite", "cobblestone"), ores=("coal_ore", "iron_ore"))
    for (x, z), f in foot.items():
        roll = i.r.random()
        if roll < 0.25:
            i.set(x, top, z, "podzol[snowy=false]")
        elif roll < 0.33:
            i.set(x, top, z, "coarse_dirt")
    for (x, z) in ((-8, -4), (-5, -9), (8, -6), (9, 4), (-9, 6), (3, 10)):
        i.tree(x, top + 1, z, "spruce_log", "spruce_leaves", height=6, radius=2)
    plaza(i, top, 2, "coarse_dirt", "packed_mud")
    # the camp to the south-east: a fire, log benches, a tent, barrels and lanterns
    cx, cz = 5, 4
    i.set(cx, top + 1, cz, "campfire[facing=north,lit=true,signal_fire=false,waterlogged=false]")
    for (x, z, axis) in ((cx - 2, cz, "z"), (cx + 2, cz, "z"), (cx, cz + 2, "x")):
        i.set(x, top + 1, z, "stripped_spruce_log[axis=%s]" % axis)
    for x in range(-6, -1):
        for k, z in enumerate((7, 8, 9)):
            if k == 1:
                i.set(x, top + 1, z, "white_wool")
                i.set(x, top + 2, z, "red_wool")
            else:
                i.set(x, top + 1, z, "red_wool")
        i.clear(-4, top + 1, 7)
    i.set(-7, top + 1, 8, "barrel[facing=up,open=false]")
    i.set(-7, top + 1, 9, "barrel[facing=up,open=false]")
    i.set(-7, top + 2, 9, LANTERN)
    i.flowers(foot, top, ["fern", "short_grass", "sweet_berry_bush[age=3]", "brown_mushroom", "fern"], 0.25,
              {(x, z) for x in range(-3, 9) for z in range(-3, 8)})
    return i, "Cozy Camp", "A spruce wood with a campfire, log benches, a tent and lanterns"


def cherry_hill():
    i = Island(71)
    top = 11
    foot = i.body(13, top, 13, rock=("stone", "andesite", "granite"), ores=("coal_ore", "copper_ore"))
    # a hill: raised in the middle
    for (x, z), f in foot.items():
        rise = int(round(max(0.0, 1 - f * 1.25) * 5))
        for k in range(1, rise + 1):
            i.set(x, top + k - 1, z, "dirt")
            i.set(x, top + k, z, "grass_block[snowy=false]")
    hill = top + 5
    # the big cherry tree on the hill, a little off the middle
    i.tree(3, hill + 1, -2, "cherry_log", "cherry_leaves", height=6, radius=4)
    for (dx, dz) in ((1, 0), (0, 1), (-1, 0)):
        i.set(3 + dx, hill + 1, -2 + dz, "cherry_log[axis=y]")
    # the spawn on a terrace on the hill's west side
    for x in range(-4, 1):
        for z in range(-2, 3):
            h = max(k for k in range(top, top + 8) if i.get(x, k, z))
            for y in range(h, hill, -1):
                i.clear(x, y, z)
            for y in range(top, hill + 1):
                i.set(x, y, z, "dirt")
            i.set(x, hill, z, "stone_bricks" if abs(z) == 2 or x in (-4, 0) else "mossy_stone_bricks")
            for k in range(1, 4):
                i.clear(x, hill + k, z)
    i.set(-2, hill, 0, "pink_glazed_terracotta[facing=north]")
    # petals everywhere
    for (x, z), f in foot.items():
        h = max(k for k in range(top - 2, top + 9) if i.get(x, k, z))
        if i.get(x, h, z).startswith("grass_block") and i.get(x, h + 1, z) is None and i.r.random() < 0.3:
            i.set(x, h + 1, z, "pink_petals[facing=%s,flower_amount=%d]" % (i.r.choice(["north", "east", "south", "west"]),
                                                                           i.r.randint(1, 4)))
    # a path that winds up
    pts = [(-13, 4), (-9, 4), (-6, 1), (-4, 0)]
    for (x0, z0), (x1, z1) in zip(pts, pts[1:]):
        n = max(abs(x1 - x0), abs(z1 - z0))
        for k in range(n + 1):
            x, z = round(x0 + (x1 - x0) * k / n), round(z0 + (z1 - z0) * k / n)
            h = max((y for y in range(top - 2, hill + 1) if i.get(x, y, z)), default=None)
            if h is not None and not i.get(x, h, z).startswith("stone"):
                i.set(x, h, z, "dirt_path")
                i.clear(x, h + 1, z)
    return i, "Cherry Hill", "A hill under a big cherry tree, pink petals all over and a stone terrace for the spawn"


def platform():
    i = Island(1)
    for x in (-1, 0, 1):
        for z in (-1, 0, 1):
            i.set(x, 1, z, "grass_block[snowy=false]")
            i.set(x, 0, z, "dirt")
    return i, "Your own (3×3)", "Three by three blocks to start from – build your own island around it in creative mode"


DESIGNS = {
    "lotus-pond": lotus_pond, "sky-garden": sky_garden, "crystal-isle": crystal_isle, "cozy-camp": cozy_camp,
    "cherry-hill": cherry_hill, "platform": platform,
}


def main():
    os.makedirs(OUT, exist_ok=True)
    for slug, make in DESIGNS.items():
        isl, name, desc = make()
        data = litematic.write(isl.b, name, "Lotus", desc)
        with open(os.path.join(OUT, slug + ".litematic"), "wb") as f:
            f.write(data)
        back = litematic.read(data)
        print("%-14s %-16s %5d blocks  %s" % (slug, name, len(back["blocks"]), "x".join(map(str, back["size"]))))
        if "--pictures" in sys.argv:
            with open(os.path.join(sys.argv[-1], slug + ".png"), "wb") as f:
                f.write(litematic.picture(back["blocks"]))


if __name__ == "__main__":
    main()
