// lotus – the map of the web panel: the world from above, one PNG per 256 × 256 blocks in
// plugins/LotusBridge/map/<world>/<x>_<z>.png. Chunks are drawn when they load and again after blocks changed –
// so the map grows where players go. The server thread only copies a chunk (a snapshot, a fraction of a
// millisecond, a few per tick at most); the colors are worked out and saved on a thread of its own.
// Each block gets Minecraft's own map color (BlockData#getMapColor), lighter on a slope up and darker on a slope
// down like a map item, water darker the deeper it is.
package lotus.bridge;

import java.awt.image.BufferedImage;
import java.io.File;
import java.io.IOException;
import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import javax.imageio.ImageIO;
import org.bukkit.Bukkit;
import org.bukkit.Chunk;
import org.bukkit.ChunkSnapshot;
import org.bukkit.Material;
import org.bukkit.World;
import org.bukkit.block.data.BlockData;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.block.BlockBreakEvent;
import org.bukkit.event.block.BlockPlaceEvent;
import org.bukkit.event.world.ChunkLoadEvent;
import org.bukkit.plugin.java.JavaPlugin;

final class MapTiles implements Listener {
  private static final int TILE = 256;
  private static final int KEEP = 48;               // tiles kept in memory (256 KB each)
  private static final long AGAIN = 120_000;        // a chunk is drawn again at most every 2 minutes …
  private static final long AGAIN_CHANGED = 10_000; // … or 10 seconds after a block changed
  private static Method mapColor;
  static {
    try {
      mapColor = BlockData.class.getMethod("getMapColor");
    } catch (Throwable e) {
      mapColor = null;
    }
  }

  private final JavaPlugin plugin;
  private final Path dir;
  private final ArrayDeque<long[]> queue = new ArrayDeque<>();   // {world index, chunk x, chunk z}
  private final Set<String> queued = new HashSet<>();
  private final Map<String, Long> drawn = new HashMap<>();
  private final ExecutorService worker = Executors.newSingleThreadExecutor(r -> {
    Thread t = new Thread(r, "Lotus map");
    t.setDaemon(true);
    t.setPriority(Thread.MIN_PRIORITY);
    return t;
  });
  // only the worker thread touches these
  private final LinkedHashMap<String, int[]> tiles = new LinkedHashMap<>(64, 0.75f, true);
  private final Set<String> dirty = new HashSet<>();
  private final AtomicInteger count = new AtomicInteger();
  private int taskId = -1;
  private long savedAt = 0;
  private long saveAsked = 0;

  MapTiles(JavaPlugin plugin, Path dir) {
    this.plugin = plugin;
    this.dir = dir;
  }

  void start() {
    if (System.getProperty("java.awt.headless") == null) System.setProperty("java.awt.headless", "true");
    Bukkit.getPluginManager().registerEvents(this, plugin);
    for (World w : Bukkit.getWorlds()) {
      for (Chunk c : w.getLoadedChunks()) want(w, c.getX(), c.getZ(), false);
    }
    taskId = Bukkit.getScheduler().scheduleSyncRepeatingTask(plugin, this::tick, 40L, 2L);
    try (java.util.stream.Stream<Path> s = Files.walk(dir, 2)) {
      count.set((int) s.filter(p -> p.toString().endsWith(".png")).count());
    } catch (IOException ignored) {
    }
  }

  void stop() {
    if (taskId != -1) Bukkit.getScheduler().cancelTask(taskId);
    worker.submit(this::saveAll);
    worker.shutdown();
    try {
      worker.awaitTermination(10, TimeUnit.SECONDS);
    } catch (InterruptedException ignored) {
      Thread.currentThread().interrupt();
    }
  }

  int tiles() {
    return count.get();
  }

  @EventHandler(priority = EventPriority.MONITOR)
  public void onChunk(ChunkLoadEvent e) {
    want(e.getWorld(), e.getChunk().getX(), e.getChunk().getZ(), false);
  }

  @EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
  public void onBreak(BlockBreakEvent e) {
    want(e.getBlock().getWorld(), e.getBlock().getX() >> 4, e.getBlock().getZ() >> 4, true);
  }

  @EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
  public void onPlace(BlockPlaceEvent e) {
    want(e.getBlock().getWorld(), e.getBlock().getX() >> 4, e.getBlock().getZ() >> 4, true);
  }

  private void want(World w, int cx, int cz, boolean changed) {
    int wi = Bukkit.getWorlds().indexOf(w);
    if (wi < 0) return;
    String key = wi + ":" + cx + ":" + cz;
    Long last = drawn.get(key);
    long now = System.currentTimeMillis();
    if (last != null && now - last < (changed ? AGAIN_CHANGED : AGAIN)) return;
    if (queued.add(key)) queue.add(new long[] {wi, cx, cz});
  }

  // On the server thread: copy a few chunks, at most ~2 ms
  private void tick() {
    long until = System.nanoTime() + 2_000_000L;
    int n = 0;
    while (!queue.isEmpty() && n < 8 && System.nanoTime() < until) {
      long[] q = queue.poll();
      String key = q[0] + ":" + q[1] + ":" + q[2];
      queued.remove(key);
      if (q[0] >= Bukkit.getWorlds().size()) continue;
      World w = Bukkit.getWorlds().get((int) q[0]);
      if (!w.isChunkLoaded((int) q[1], (int) q[2])) continue;
      ChunkSnapshot snap = w.getChunkAt((int) q[1], (int) q[2]).getChunkSnapshot(true, false, false);
      drawn.put(key, System.currentTimeMillis());
      int min = w.getMinHeight();
      boolean nether = w.getEnvironment() == World.Environment.NETHER;
      String name = w.getName();
      worker.submit(() -> draw(name, snap, min, nether));
      n++;
    }
    if (drawn.size() > 200_000) drawn.clear();
    // what was drawn is saved every 15 seconds, also when nothing new comes
    long now = System.currentTimeMillis();
    if (now - saveAsked > 15_000) {
      saveAsked = now;
      worker.submit(this::saveAll);
    }
  }

  // ── On the worker thread ──
  private void draw(String world, ChunkSnapshot s, int min, boolean nether) {
    try {
      int[] height = new int[16 * 16];
      int[] color = new int[16 * 16];
      for (int x = 0; x < 16; x++) {
        for (int z = 0; z < 16; z++) {
          int y = nether ? netherFloor(s, x, z, min) : s.getHighestBlockYAt(x, z);
          int c = 0;
          int depth = 0;
          while (y >= min) {
            BlockData bd = s.getBlockData(x, y, z);
            Material m = bd.getMaterial();
            if (m.isAir()) {
              y--;
              continue;
            }
            c = colorOf(bd);
            if (c == 0) {
              y--;
              continue;
            }
            if (m == Material.WATER) {
              int yy = y - 1;
              while (yy >= min && depth < 12 && s.getBlockType(x, yy, z) == Material.WATER) {
                depth++;
                yy--;
              }
            }
            break;
          }
          height[x + z * 16] = y;
          color[x + z * 16] = c;
          if (c != 0 && depth > 0) color[x + z * 16] = shade(c, Math.max(0.62, 1.0 - depth * 0.035));
        }
      }
      // a slope up toward the north is lighter, down darker – like a map
      for (int z = 1; z < 16; z++) {
        for (int x = 0; x < 16; x++) {
          int i = x + z * 16, c = color[i];
          if (c == 0) continue;
          int d = height[i] - height[i - 16];
          if (d > 0) color[i] = shade(c, 1.12);
          else if (d < 0) color[i] = shade(c, 0.84);
        }
      }
      int bx = s.getX() * 16, bz = s.getZ() * 16;
      int tx = Math.floorDiv(bx, TILE), tz = Math.floorDiv(bz, TILE);
      String key = world + "/" + tx + "_" + tz;
      int[] tile = tile(world, tx, tz);
      int ox = bx - tx * TILE, oz = bz - tz * TILE;
      for (int z = 0; z < 16; z++) {
        for (int x = 0; x < 16; x++) {
          int c = color[x + z * 16];
          tile[(oz + z) * TILE + ox + x] = c == 0 ? 0 : 0xFF000000 | c;
        }
      }
      dirty.add(key);
      // the first picture of a new map right away, then every 15 seconds (tick asks for it)
      if (savedAt == 0) {
        savedAt = System.currentTimeMillis();
        saveAll();
      }
    } catch (Throwable e) {
      plugin.getLogger().fine("map: " + e);
    }
  }

  // The Nether has a roof: under it, the first floor below open air
  private static int netherFloor(ChunkSnapshot s, int x, int z, int min) {
    int y = 100;
    while (y > min && !s.getBlockType(x, y, z).isAir()) y--;
    while (y > min && s.getBlockType(x, y, z).isAir()) y--;
    return y;
  }

  private static int colorOf(BlockData bd) {
    if (mapColor != null) {
      try {
        Object c = mapColor.invoke(bd);
        int rgb = ((org.bukkit.Color) c).asRGB();
        return rgb == 0 ? 0 : rgb;
      } catch (Throwable ignored) {
      }
    }
    String n = bd.getMaterial().name();
    if (n.contains("WATER")) return 0x3f76e4;
    if (n.contains("LEAVES")) return 0x2f7a2a;
    if (n.contains("GRASS")) return 0x6fae47;
    if (n.contains("SAND")) return 0xdbd3a0;
    if (n.contains("SNOW") || n.contains("ICE")) return 0xe8f0f8;
    if (n.contains("LAVA")) return 0xd96c1b;
    if (n.contains("LOG") || n.contains("WOOD") || n.contains("PLANKS")) return 0x8f6b3e;
    if (n.contains("DIRT") || n.contains("MUD")) return 0x8a6040;
    if (n.contains("NETHERRACK")) return 0x7a2e2e;
    if (n.contains("END_STONE")) return 0xdcdc9c;
    return 0x7f7f7f;
  }

  private static int shade(int c, double f) {
    int r = Math.min(255, (int) (((c >> 16) & 255) * f));
    int g = Math.min(255, (int) (((c >> 8) & 255) * f));
    int b = Math.min(255, (int) ((c & 255) * f));
    return (r << 16) | (g << 8) | b;
  }

  private int[] tile(String world, int tx, int tz) {
    String key = world + "/" + tx + "_" + tz;
    int[] t = tiles.get(key);
    if (t != null) return t;
    t = new int[TILE * TILE];
    File f = dir.resolve(world).resolve(tx + "_" + tz + ".png").toFile();
    if (f.isFile()) {
      try {
        BufferedImage img = ImageIO.read(f);
        if (img != null && img.getWidth() == TILE && img.getHeight() == TILE) img.getRGB(0, 0, TILE, TILE, t, 0, TILE);
      } catch (IOException ignored) {
      }
    }
    tiles.put(key, t);
    // too many in memory: the oldest goes (saved first when it changed)
    Iterator<Map.Entry<String, int[]>> it = tiles.entrySet().iterator();
    while (tiles.size() > KEEP && it.hasNext()) {
      Map.Entry<String, int[]> e = it.next();
      if (e.getKey().equals(key)) continue;
      if (dirty.remove(e.getKey())) save(e.getKey(), e.getValue());
      it.remove();
    }
    return t;
  }

  private void saveAll() {
    for (String k : dirty) {
      int[] t = tiles.get(k);
      if (t != null) save(k, t);
    }
    dirty.clear();
  }

  private void save(String key, int[] t) {
    try {
      Path p = dir.resolve(key + ".png");
      Files.createDirectories(p.getParent());
      boolean fresh = !Files.exists(p);
      BufferedImage img = new BufferedImage(TILE, TILE, BufferedImage.TYPE_INT_ARGB);
      img.setRGB(0, 0, TILE, TILE, t, 0, TILE);
      Path tmp = p.resolveSibling(p.getFileName() + ".part");
      ImageIO.write(img, "png", tmp.toFile());
      Files.move(tmp, p, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
      if (fresh) count.incrementAndGet();
    } catch (IOException ignored) {
    }
  }
}
