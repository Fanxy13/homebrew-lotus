// lotus – world events: for a while, the land that is made new is made differently – amplified mountains, a flat
// world, floating islands, one biome everywhere, a flood, or nothing at all. The web panel starts and ends an event
// (panel.json, "event"); this generator makes the land. Without an event it lets Minecraft make everything as
// always, step by step, so the world is the same as without it.
//
// It is the overworld's generator when bukkit.yml says so (worlds: <world>: generator: LotusBridge:events – the
// panel writes that, and it counts from the next start). A chunk is made in several steps, on several threads: the
// mode it gets in its first step is kept for all of them, so no chunk is half one thing and half another.
package lotus.bridge;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Random;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import org.bukkit.Material;
import org.bukkit.NamespacedKey;
import org.bukkit.Registry;
import org.bukkit.World;
import org.bukkit.block.Biome;
import org.bukkit.block.data.BlockData;
import org.bukkit.generator.BiomeProvider;
import org.bukkit.generator.ChunkGenerator;
import org.bukkit.generator.WorldInfo;
import org.bukkit.util.noise.SimplexOctaveGenerator;

public final class EventGenerator extends ChunkGenerator {
  // an event: what kind, until when, with which settings
  static final class Mode {
    final String id, name, kind;
    final long until;
    final Map<String, String> opts;
    final AtomicInteger chunks = new AtomicInteger();

    Mode(String id, String name, String kind, long until, Map<String, String> opts) {
      this.id = id;
      this.name = name;
      this.kind = kind;
      this.until = until;
      this.opts = opts;
    }

    String opt(String k, String d) {
      String v = opts.get(k);
      return v == null || v.isEmpty() ? d : v;
    }

    int num(String k, int d, int lo, int hi) {
      try {
        return Math.max(lo, Math.min(hi, (int) Math.round(Double.parseDouble(opts.get(k)))));
      } catch (RuntimeException e) {
        return d;
      }
    }

    double dec(String k, double d, double lo, double hi) {
      try {
        return Math.max(lo, Math.min(hi, Double.parseDouble(opts.get(k))));
      } catch (RuntimeException e) {
        return d;
      }
    }
  }

  private static final Mode VANILLA = new Mode("", "", "vanilla", Long.MAX_VALUE, Collections.emptyMap());
  static volatile Mode now = null;                                  // what the panel says is going on
  static final Set<String> worlds = ConcurrentHashMap.newKeySet();   // the worlds this generator makes

  // the mode each chunk got in its first step (the newest 40 000 chunks)
  private final Map<Long, Mode> chunks = Collections.synchronizedMap(new LinkedHashMap<Long, Mode>(4096, 0.75f, false) {
    @Override
    protected boolean removeEldestEntry(Map.Entry<Long, Mode> e) {
      return size() > 40_000;
    }
  });
  private final Map<Long, Noise> noises = new ConcurrentHashMap<>();

  public EventGenerator(String world) {
    worlds.add(world);
  }

  private static long key(int x, int z) {
    return ((long) x << 32) ^ (z & 0xffffffffL);
  }

  private static Mode current() {
    Mode m = now;
    return m != null && System.currentTimeMillis() < m.until ? m : null;
  }

  // a chunk's mode: decided in its first step, kept for the others → null = as Minecraft makes it
  private Mode mode(WorldInfo w, int x, int z) {
    if (w.getEnvironment() != World.Environment.NORMAL) return null;
    long k = key(x, z);
    synchronized (chunks) {
      Mode m = chunks.get(k);
      if (m == null) {
        Mode cur = current();
        m = cur != null ? cur : VANILLA;
        chunks.put(k, m);
        if (cur != null) cur.chunks.incrementAndGet();
      }
      return m == VANILLA ? null : m;
    }
  }

  // for a look at the biome only: the chunk's mode when it has one, otherwise what is going on now – nothing is kept
  private Mode peek(WorldInfo w, int x, int z) {
    if (w.getEnvironment() != World.Environment.NORMAL) return null;
    Mode m = chunks.get(key(x, z));
    if (m != null) return m == VANILLA ? null : m;
    return current();
  }

  private static boolean is(Mode m, String... kinds) {
    if (m == null) return false;
    for (String k : kinds) if (m.kind.equals(k)) return true;
    return false;
  }

  // ── Which of Minecraft's own steps run ──

  @Override
  public boolean shouldGenerateStructures(WorldInfo w, Random r, int x, int z) {
    Mode m = mode(w, x, z);
    return m == null || is(m, "amplified", "biome", "flood");
  }

  @Override
  public boolean shouldGenerateNoise(WorldInfo w, Random r, int x, int z) {
    Mode m = mode(w, x, z);
    return m == null || is(m, "biome", "flood");
  }

  @Override
  public boolean shouldGenerateSurface(WorldInfo w, Random r, int x, int z) {
    Mode m = mode(w, x, z);
    return m == null || is(m, "amplified", "islands", "biome", "flood");
  }

  @Override
  public boolean shouldGenerateCaves(WorldInfo w, Random r, int x, int z) {
    Mode m = mode(w, x, z);
    return m == null || is(m, "amplified", "biome", "flood");
  }

  @Override
  public boolean shouldGenerateDecorations(WorldInfo w, Random r, int x, int z) {
    Mode m = mode(w, x, z);
    return m == null || is(m, "amplified", "islands", "biome", "flood") || is(m, "superflat") && m.opt("trees", "off").equals("on");
  }

  @Override
  public boolean shouldGenerateMobs(WorldInfo w, Random r, int x, int z) {
    Mode m = mode(w, x, z);
    return m == null || !is(m, "void");
  }

  // ── The land of an event ──

  @Override
  public void generateNoise(WorldInfo w, Random r, int cx, int cz, ChunkData d) {
    Mode m = mode(w, cx, cz);
    if (m == null) return;
    switch (m.kind) {
      case "amplified": amplified(w, m, cx, cz, d); break;
      case "superflat": superflat(w, m, d); break;
      case "islands": islands(w, m, cx, cz, d); break;
      case "flood": flood(w, m, d); break;
      default: break;                                          // biome: Minecraft's land; void: nothing
    }
  }

  private static final class Noise {
    final SimplexOctaveGenerator base, ridge, detail, island, height;

    Noise(long seed) {
      base = new SimplexOctaveGenerator(seed, 6);
      base.setScale(1 / 220.0);
      ridge = new SimplexOctaveGenerator(seed ^ 0x5DEECE66DL, 5);
      ridge.setScale(1 / 140.0);
      detail = new SimplexOctaveGenerator(seed * 31 + 7, 3);
      detail.setScale(1 / 24.0);
      island = new SimplexOctaveGenerator(seed ^ 0x2545F4914F6CDD1DL, 4);
      island.setScale(1 / 90.0);
      height = new SimplexOctaveGenerator(seed + 977, 2);
      height.setScale(1 / 160.0);
    }
  }

  private Noise noise(WorldInfo w) {
    return noises.computeIfAbsent(w.getSeed(), Noise::new);
  }

  // towering mountains, deep valleys and lakes – Minecraft then puts grass, caves, ores and trees on them
  private void amplified(WorldInfo w, Mode m, int cx, int cz, ChunkData d) {
    Noise n = noise(w);
    double strength = m.dec("height", 1.0, 0.3, 2.0);
    int min = d.getMinHeight(), max = d.getMaxHeight(), sea = 62;
    for (int bx = 0; bx < 16; bx++) {
      for (int bz = 0; bz < 16; bz++) {
        double wx = cx * 16 + bx, wz = cz * 16 + bz;
        double b = n.base.noise(wx, wz, 0.5, 0.5, true);
        double rg = 1 - Math.abs(n.ridge.noise(wx, wz, 0.5, 0.5, true));
        double det = n.detail.noise(wx, wz, 0.5, 0.5, true);
        // the noise stays near 0 most of the time: wide swings, and ridges that shoot up to the sky
        int h = (int) Math.round(72 + strength * (b * 85 + rg * rg * 215 + det * 7));
        h = Math.max(min + 6, Math.min(max - 12, h));
        d.setRegion(bx, min, bz, bx + 1, Math.min(0, h + 1), bz + 1, Material.DEEPSLATE);
        if (h >= 0) d.setRegion(bx, 0, bz, bx + 1, h + 1, bz + 1, Material.STONE);
        if (h < sea) d.setRegion(bx, h + 1, bz, bx + 1, sea + 1, bz + 1, Material.WATER);
      }
    }
  }

  // flat land: bedrock, stone, three of dirt (or sandstone under sand), the top block
  private void superflat(WorldInfo w, Mode m, ChunkData d) {
    int min = d.getMinHeight();
    int top = m.num("height", 64, min + 5, d.getMaxHeight() - 2);
    Material surface = block(m.opt("top", "grass_block"), Material.GRASS_BLOCK);
    Material under = surface == Material.SAND || surface == Material.RED_SAND ? Material.SANDSTONE
        : surface == Material.GRASS_BLOCK || surface == Material.PODZOL || surface == Material.MYCELIUM || surface == Material.MOSS_BLOCK ? Material.DIRT : surface;
    d.setRegion(0, min, 0, 16, min + 1, 16, Material.BEDROCK);
    d.setRegion(0, min + 1, 0, 16, Math.min(0, top - 3), 16, Material.DEEPSLATE);
    if (top - 3 > 0) d.setRegion(0, Math.max(min + 1, 0), 0, 16, top - 3, 16, Material.STONE);
    d.setRegion(0, Math.max(min + 1, top - 3), 0, 16, top, 16, under);
    d.setRegion(0, top, 0, 16, top + 1, 16, surface);
  }

  // islands in the sky: flat on top, a rocky point underneath – nothing below them
  private void islands(WorldInfo w, Mode m, int cx, int cz, ChunkData d) {
    Noise n = noise(w);
    int mid = m.num("height", 130, d.getMinHeight() + 60, d.getMaxHeight() - 40);
    double share = m.dec("size", 0.5, 0.1, 0.9);                     // how much of the sky is island
    double cut = 0.4 - share * 0.6;
    for (int bx = 0; bx < 16; bx++) {
      for (int bz = 0; bz < 16; bz++) {
        double wx = cx * 16 + bx, wz = cz * 16 + bz;
        double v = n.island.noise(wx, wz, 0.5, 0.5, true);
        if (v <= cut) continue;
        double s = Math.min(1, (v - cut) / 0.35);
        int lift = (int) Math.round(n.height.noise(wx, wz, 0.5, 0.5, true) * 18);
        int top = mid + lift + (int) Math.round(s * 6 + n.detail.noise(wx, wz, 0.5, 0.5, true) * 2);
        int bottom = top - (int) Math.round(2 + s * s * 38 + Math.abs(n.detail.noise(wz, wx, 0.5, 0.5, true)) * 6);
        d.setRegion(bx, bottom, bz, bx + 1, top + 1, bz + 1, Material.STONE);
      }
    }
  }

  // Minecraft's land under water, up to a height
  private void flood(WorldInfo w, Mode m, ChunkData d) {
    int level = m.num("level", 120, 63, d.getMaxHeight() - 1);
    BlockData water = Material.WATER.createBlockData();
    for (int bx = 0; bx < 16; bx++) {
      for (int bz = 0; bz < 16; bz++) {
        for (int y = d.getMinHeight(); y <= level; y++) {
          Material t = d.getType(bx, y, bz);
          if (t == Material.AIR || t == Material.CAVE_AIR) d.setBlock(bx, y, bz, water);
        }
      }
    }
  }

  private static Material block(String name, Material fallback) {
    Material m = Material.matchMaterial(name == null ? "" : name);
    return m != null && m.isBlock() && m.isSolid() ? m : fallback;
  }

  // ── Biomes: Minecraft's, or one for all the land of a "biome" event ──

  @Override
  public BiomeProvider getDefaultBiomeProvider(WorldInfo w) {
    return new Biomes(w);
  }

  private final class Biomes extends BiomeProvider {
    private final BiomeProvider vanilla;
    private final Map<String, Biome> named = new ConcurrentHashMap<>();

    Biomes(WorldInfo w) {
      vanilla = w.vanillaBiomeProvider();
    }

    @Override
    public Biome getBiome(WorldInfo w, int x, int y, int z) {
      Mode m = peek(w, x >> 4, z >> 4);
      if (is(m, "biome")) {
        Biome b = biome(m.opt("biome", "cherry_grove"));
        if (b != null) return b;
      }
      return vanilla.getBiome(w, x, y, z);
    }

    @Override
    public List<Biome> getBiomes(WorldInfo w) {
      // every biome an event could bring, and Minecraft's own
      List<Biome> all = new ArrayList<>(vanilla.getBiomes(w));
      for (Biome b : Registry.BIOME) if (!all.contains(b)) all.add(b);
      return all;
    }

    private Biome biome(String name) {
      return named.computeIfAbsent(name.toLowerCase(Locale.ROOT), k -> {
        try {
          return Registry.BIOME.get(NamespacedKey.minecraft(k));
        } catch (RuntimeException e) {
          return null;
        }
      });
    }
  }
}
