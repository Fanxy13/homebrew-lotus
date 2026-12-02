// lotus – the spawn island in the sky: built from a Litematica schematic chosen in the web panel (panel.json,
// "island"), protected (only a player in creative mode can change it), the spawn of everyone (also after death,
// when the panel says "always"), a way back up for whoever falls off without flying, /spawn, and the spawn elytra
// known from CraftAttack: jump off the island and press space – you glide without an elytra, F gives one boost,
// and landing ends it (without fall damage).
package lotus.bridge;

import com.google.gson.Gson;
import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.bukkit.Bukkit;
import org.bukkit.GameMode;
import org.bukkit.Location;
import org.bukkit.Material;
import org.bukkit.Particle;
import org.bukkit.Sound;
import org.bukkit.World;
import org.bukkit.block.Block;
import org.bukkit.block.data.BlockData;
import org.bukkit.command.Command;
import org.bukkit.command.CommandSender;
import org.bukkit.command.TabExecutor;
import org.bukkit.entity.Entity;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.block.BlockBreakEvent;
import org.bukkit.event.block.BlockBurnEvent;
import org.bukkit.event.block.BlockExplodeEvent;
import org.bukkit.event.block.BlockFadeEvent;
import org.bukkit.event.block.BlockFromToEvent;
import org.bukkit.event.block.BlockIgniteEvent;
import org.bukkit.event.block.BlockPistonExtendEvent;
import org.bukkit.event.block.BlockPistonRetractEvent;
import org.bukkit.event.block.BlockPlaceEvent;
import org.bukkit.event.block.LeavesDecayEvent;
import org.bukkit.event.entity.EntityChangeBlockEvent;
import org.bukkit.event.entity.EntityDamageEvent;
import org.bukkit.event.entity.EntityExplodeEvent;
import org.bukkit.event.entity.EntityToggleGlideEvent;
import org.bukkit.event.player.PlayerBucketEmptyEvent;
import org.bukkit.event.player.PlayerBucketFillEvent;
import org.bukkit.event.player.PlayerJoinEvent;
import org.bukkit.event.player.PlayerMoveEvent;
import org.bukkit.event.player.PlayerQuitEvent;
import org.bukkit.event.player.PlayerRespawnEvent;
import org.bukkit.event.player.PlayerSwapHandItemsEvent;
import org.bukkit.event.player.PlayerToggleFlightEvent;
import org.bukkit.plugin.java.JavaPlugin;
import org.bukkit.util.Vector;

final class Island implements Listener, TabExecutor {
  private final JavaPlugin plugin;
  private final Path dir;
  private final Gson gson = new Gson();

  // what the panel wants
  boolean on = false, elytra = true, rescue = true, always = true;
  double boost = 1.6;
  String file = null;
  int height = 200, generation = 0;
  int margin = 1;               // how far around the built island it is protected (more for an island of one's own)
  Integer centerX = null, centerZ = null;

  // what is built
  private String world = null;
  private int minX, minY, minZ, maxX, maxY, maxZ, builtGeneration = -1;
  private Location spawn = null;
  private boolean building = false;

  private final Set<UUID> granted = new HashSet<>();
  private final Map<UUID, Boolean> gliders = new HashMap<>();   // uuid → boost still there
  private final Map<UUID, Long> landed = new HashMap<>();
  private final Set<UUID> hinted = new HashSet<>();
  private boolean commands = false;

  Island(JavaPlugin plugin, Path dir) {
    this.plugin = plugin;
    this.dir = dir;
  }

  void start() {
    Bukkit.getPluginManager().registerEvents(this, plugin);
    readBuilt();
    Bukkit.getScheduler().runTaskTimer(plugin, this::zone, 40L, 5L);
    Bukkit.getScheduler().runTaskTimer(plugin, this::glideTick, 41L, 2L);
  }

  void stop() {
    for (UUID id : new ArrayList<>(granted)) {
      Player p = Bukkit.getPlayer(id);
      if (p != null && survival(p)) p.setAllowFlight(false);
    }
  }

  void configure(JsonObject e) {
    on = e != null && e.has("on") && e.get("on").getAsBoolean();
    if (e == null) return;
    file = e.has("file") && !e.get("file").isJsonNull() ? e.get("file").getAsString() : null;
    height = e.has("height") ? e.get("height").getAsInt() : height;
    elytra = !e.has("elytra") || e.get("elytra").getAsBoolean();
    rescue = !e.has("rescue") || e.get("rescue").getAsBoolean();
    always = !e.has("always") || e.get("always").getAsBoolean();
    boost = e.has("boost") ? Math.max(0.5, Math.min(4, e.get("boost").getAsDouble())) : boost;
    generation = e.has("generation") ? e.get("generation").getAsInt() : 0;
    centerX = e.has("x") ? e.get("x").getAsInt() : null;
    centerZ = e.has("z") ? e.get("z").getAsInt() : null;
    margin = e.has("margin") ? Math.max(1, Math.min(64, e.get("margin").getAsInt())) : 1;
    if (on && !commands) {
      commands = true;
      Economy.Cmd.add(plugin, "spawn", "Back to the spawn island", "/spawn", List.of(), this);
    }
    if (on && file != null && generation != builtGeneration && !building) build();
  }

  Location spawn() {
    return on ? spawn : null;
  }

  // ── Building ──

  private void build() {
    Path f = dir.resolve(file).normalize();
    if (!f.startsWith(dir) || !Files.isRegularFile(f)) {
      plugin.getLogger().warning("Spawn island: " + file + " is not there");
      builtGeneration = generation;
      return;
    }
    Litematic l;
    try {
      l = Litematic.read(f);
    } catch (IOException e) {
      plugin.getLogger().warning("Spawn island: " + file + " could not be read: " + e.getMessage());
      builtGeneration = generation;
      return;
    }
    World w = Bukkit.getWorlds().get(0);
    int cx = centerX != null ? centerX : w.getSpawnLocation().getBlockX();
    int cz = centerZ != null ? centerZ : w.getSpawnLocation().getBlockZ();
    int y0 = Math.max(w.getMinHeight() + 8, Math.min(w.getMaxHeight() - l.sizeY - 4, height));
    int x0 = cx - l.sizeX / 2, z0 = cz - l.sizeZ / 2;
    building = true;
    final int gen = generation;
    // the old island goes first (when there was one), then the new one, a slice at a time
    List<int[]> clear = new ArrayList<>();
    if (world != null && world.equals(w.getName())) {
      for (int x = minX; x <= maxX; x++) for (int y = minY; y <= maxY; y++) for (int z = minZ; z <= maxZ; z++) clear.add(new int[] {x, y, z});
    }
    List<Litematic.Block> blocks = l.blocks;
    final int[] i = {0, 0};
    final BlockData air = Material.AIR.createBlockData();
    Map<String, BlockData> cache = new HashMap<>();
    plugin.getLogger().info("Spawn island: building " + (l.name.isEmpty() ? file : l.name) + " (" + blocks.size() + " blocks) at " + cx + ", " + y0 + ", " + cz);
    Bukkit.getScheduler().runTaskTimer(plugin, task -> {
      int budget = 6000;
      while (budget-- > 0 && i[0] < clear.size()) {
        int[] c = clear.get(i[0]++);
        Block b = w.getBlockAt(c[0], c[1], c[2]);
        if (!b.getType().isAir()) b.setBlockData(air, false);
      }
      while (budget-- > 0 && i[0] >= clear.size() && i[1] < blocks.size()) {
        Litematic.Block lb = blocks.get(i[1]++);
        BlockData bd = cache.computeIfAbsent(lb.state, s -> {
          try {
            return Bukkit.createBlockData(s);
          } catch (IllegalArgumentException e) {
            return Material.STONE.createBlockData();   // a block this version does not know
          }
        });
        w.getBlockAt(x0 + lb.x, y0 + lb.y, z0 + lb.z).setBlockData(bd, false);
      }
      if (i[0] >= clear.size() && i[1] >= blocks.size()) {
        task.cancel();
        world = w.getName();
        minX = x0; minY = y0; minZ = z0;
        maxX = x0 + l.sizeX - 1; maxY = y0 + l.sizeY - 1; maxZ = z0 + l.sizeZ - 1;
        spawn = findSpawn(w, cx, cz);
        w.setSpawnLocation(spawn);
        builtGeneration = gen;
        building = false;
        writeBuilt();
        plugin.getLogger().info("Spawn island: ready – the spawn is at " + spawn.getBlockX() + ", " + spawn.getBlockY() + ", " + spawn.getBlockZ());
      }
    }, 1L, 1L);
  }

  // the middle of the island, on top of its highest solid block with room above – or the nearest such place
  private Location findSpawn(World w, int cx, int cz) {
    for (int r = 0; r <= Math.max(maxX - minX, maxZ - minZ); r++) {
      for (int dx = -r; dx <= r; dx++) {
        for (int dz = -r; dz <= r; dz++) {
          if (Math.max(Math.abs(dx), Math.abs(dz)) != r) continue;
          int x = cx + dx, z = cz + dz;
          for (int y = maxY; y >= minY; y--) {
            Block b = w.getBlockAt(x, y, z);
            if (b.getType().isAir()) continue;
            if (b.getType().isSolid() && b.getRelative(0, 1, 0).isPassable() && b.getRelative(0, 2, 0).isPassable() && !b.isLiquid()) {
              return new Location(w, x + 0.5, y + 1, z + 0.5);
            }
            break;
          }
        }
      }
    }
    return new Location(w, cx + 0.5, maxY + 1, cz + 0.5);
  }

  private void readBuilt() {
    try {
      JsonObject o = gson.fromJson(new String(Files.readAllBytes(dir.resolve("built.json")), StandardCharsets.UTF_8), JsonObject.class);
      world = o.get("world").getAsString();
      JsonArray mn = o.getAsJsonArray("min"), mx = o.getAsJsonArray("max"), sp = o.getAsJsonArray("spawn");
      minX = mn.get(0).getAsInt(); minY = mn.get(1).getAsInt(); minZ = mn.get(2).getAsInt();
      maxX = mx.get(0).getAsInt(); maxY = mx.get(1).getAsInt(); maxZ = mx.get(2).getAsInt();
      builtGeneration = o.get("generation").getAsInt();
      World w = Bukkit.getWorld(world);
      if (w != null) spawn = new Location(w, sp.get(0).getAsDouble(), sp.get(1).getAsDouble(), sp.get(2).getAsDouble());
    } catch (Exception ignored) {
      world = null;
    }
  }

  private void writeBuilt() {
    JsonObject o = new JsonObject();
    o.addProperty("world", world);
    o.addProperty("generation", builtGeneration);
    o.addProperty("file", file);
    JsonArray mn = new JsonArray(), mx = new JsonArray(), sp = new JsonArray();
    mn.add(minX); mn.add(minY); mn.add(minZ);
    mx.add(maxX); mx.add(maxY); mx.add(maxZ);
    sp.add(spawn.getX()); sp.add(spawn.getY()); sp.add(spawn.getZ());
    o.add("min", mn);
    o.add("max", mx);
    o.add("spawn", sp);
    try {
      Files.createDirectories(dir);
      Files.write(dir.resolve("built.json"), gson.toJson(o).getBytes(StandardCharsets.UTF_8));
    } catch (IOException ignored) {
    }
  }

  JsonObject state() {
    JsonObject o = new JsonObject();
    o.addProperty("on", on);
    o.addProperty("built", builtGeneration);
    o.addProperty("building", building);
    if (spawn != null) {
      JsonArray sp = new JsonArray();
      sp.add(spawn.getBlockX());
      sp.add(spawn.getBlockY());
      sp.add(spawn.getBlockZ());
      o.add("spawn", sp);
    }
    return o;
  }

  // ── Protection: only creative mode changes the island ──

  private boolean protectedAt(Block b) {
    return on && world != null && b.getWorld().getName().equals(world) && b.getX() >= minX - margin && b.getX() <= maxX + margin
        && b.getZ() >= minZ - margin && b.getZ() <= maxZ + margin && b.getY() >= minY - margin && b.getY() <= maxY + 24 + margin;
  }

  private static boolean builder(Entity e) {
    return e instanceof Player && ((Player) e).getGameMode() == GameMode.CREATIVE;
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onBreak(BlockBreakEvent e) {
    if (protectedAt(e.getBlock()) && !builder(e.getPlayer())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onPlace(BlockPlaceEvent e) {
    if (protectedAt(e.getBlock()) && !builder(e.getPlayer())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onBucket(PlayerBucketEmptyEvent e) {
    if (protectedAt(e.getBlock()) && !builder(e.getPlayer())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onBucket(PlayerBucketFillEvent e) {
    if (protectedAt(e.getBlock()) && !builder(e.getPlayer())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onExplode(EntityExplodeEvent e) {
    e.blockList().removeIf(this::protectedAt);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onExplode(BlockExplodeEvent e) {
    e.blockList().removeIf(this::protectedAt);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onBurn(BlockBurnEvent e) {
    if (protectedAt(e.getBlock())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onIgnite(BlockIgniteEvent e) {
    if (protectedAt(e.getBlock()) && !builder(e.getPlayer())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onFade(BlockFadeEvent e) {
    if (protectedAt(e.getBlock())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onDecay(LeavesDecayEvent e) {
    if (protectedAt(e.getBlock())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onFlow(BlockFromToEvent e) {
    if (protectedAt(e.getToBlock()) && !protectedAt(e.getBlock())) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onPiston(BlockPistonExtendEvent e) {
    if (protectedAt(e.getBlock().getRelative(e.getDirection())) || e.getBlocks().stream().anyMatch(this::protectedAt)) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onPiston(BlockPistonRetractEvent e) {
    if (e.getBlocks().stream().anyMatch(this::protectedAt)) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onChange(EntityChangeBlockEvent e) {
    if (protectedAt(e.getBlock()) && !builder(e.getEntity())) e.setCancelled(true);
  }

  // ── Spawn: always on the island ──

  @EventHandler(priority = EventPriority.HIGHEST)
  public void onRespawn(PlayerRespawnEvent e) {
    // "always": also whoever has a bed or an anchor; otherwise only who has none (not somewhere next to the island)
    if (on && spawn != null && (always || !(e.isBedSpawn() || e.isAnchorSpawn()))) e.setRespawnLocation(spawn);
  }

  @EventHandler
  public void onJoin(PlayerJoinEvent e) {
    Player p = e.getPlayer();
    if (on && spawn != null && !p.hasPlayedBefore()) Bukkit.getScheduler().runTask(plugin, () -> p.teleport(spawn));
  }

  @EventHandler
  public void onQuit(PlayerQuitEvent e) {
    UUID id = e.getPlayer().getUniqueId();
    if (granted.remove(id) && survival(e.getPlayer())) e.getPlayer().setAllowFlight(false);
    gliders.remove(id);
    hinted.remove(id);
  }

  @Override
  public boolean onCommand(CommandSender s, Command c, String l, String[] a) {
    if (!(s instanceof Player)) return true;
    Player p = (Player) s;
    Location to = spawn() != null ? spawn : Bukkit.getWorlds().get(0).getSpawnLocation();
    p.teleport(to);
    p.setFallDistance(0);
    return true;
  }

  @Override
  public List<String> onTabComplete(CommandSender s, Command c, String l, String[] a) {
    return new ArrayList<>();
  }

  // ── Falling off: back up (when not flying) ──

  @EventHandler(priority = EventPriority.MONITOR, ignoreCancelled = true)
  public void onMove(PlayerMoveEvent e) {
    if (!on || !rescue || spawn == null || e.getTo().getBlockY() == e.getFrom().getBlockY()) return;
    Player p = e.getPlayer();
    if (p.isGliding() || p.isFlying() || !survival(p) || !p.getWorld().getName().equals(world)) return;
    if (e.getTo().getY() > minY - 20 || !near(e.getTo(), 40 + margin)) return;
    p.setFallDistance(0);
    p.teleport(spawn);
  }

  // ── The spawn elytra ──

  private boolean near(Location l, int margin) {
    return l.getX() >= minX - margin && l.getX() <= maxX + 1 + margin && l.getZ() >= minZ - margin && l.getZ() <= maxZ + 1 + margin;
  }

  private static boolean survival(Player p) {
    return p.getGameMode() == GameMode.SURVIVAL || p.getGameMode() == GameMode.ADVENTURE;
  }

  // every quarter second: who is on (or just off) the island may start gliding by pressing space
  private void zone() {
    if (!on || !elytra || spawn == null) {
      for (UUID id : new ArrayList<>(granted)) {
        Player p = Bukkit.getPlayer(id);
        if (p != null && survival(p) && !gliders.containsKey(id)) p.setAllowFlight(false);
        granted.remove(id);
      }
      return;
    }
    for (Player p : Bukkit.getOnlinePlayers()) {
      UUID id = p.getUniqueId();
      boolean in = survival(p) && p.getWorld().getName().equals(world) && near(p.getLocation(), 8 + margin) && p.getLocation().getY() >= minY - 6;
      if (in && !gliders.containsKey(id)) {
        if (!p.getAllowFlight()) {
          p.setAllowFlight(true);
          granted.add(id);
        }
        if (hinted.add(id)) p.sendActionBar(Economy.LEGACY.deserialize("§7Jump off the island and press §fspace §7to fly · §fF §7for a boost"));
      } else if (!in && granted.contains(id) && !gliders.containsKey(id)) {
        granted.remove(id);
        hinted.remove(id);
        if (survival(p)) p.setAllowFlight(false);
      }
    }
  }

  @EventHandler(priority = EventPriority.HIGH)
  public void onToggleFlight(PlayerToggleFlightEvent e) {
    Player p = e.getPlayer();
    if (!granted.contains(p.getUniqueId()) || !survival(p)) return;
    e.setCancelled(true);
    if (!e.isFlying() || p.isOnGround() || !on || !elytra) return;
    // space in the air: glide
    granted.remove(p.getUniqueId());
    p.setAllowFlight(false);
    gliders.put(p.getUniqueId(), true);
    p.setGliding(true);
    p.setVelocity(p.getVelocity().add(p.getLocation().getDirection().multiply(0.6)));
    p.playSound(p.getLocation(), Sound.ITEM_ELYTRA_FLYING, 0.5f, 1.2f);
  }

  @EventHandler(priority = EventPriority.HIGH)
  public void onGlideToggle(EntityToggleGlideEvent e) {
    if (!(e.getEntity() instanceof Player) || e.isGliding()) return;
    Player p = (Player) e.getEntity();
    if (!gliders.containsKey(p.getUniqueId())) return;
    // the game ends gliding without an elytra every tick – not before landing
    if (!p.isOnGround() && !p.isInWater() && !p.isInLava()) e.setCancelled(true);
  }

  @EventHandler(priority = EventPriority.HIGH)
  public void onSwap(PlayerSwapHandItemsEvent e) {
    Player p = e.getPlayer();
    Boolean left = gliders.get(p.getUniqueId());
    if (left == null) return;
    e.setCancelled(true);
    if (!left) return;
    gliders.put(p.getUniqueId(), false);
    Vector v = p.getLocation().getDirection().multiply(boost);
    p.setVelocity(v);
    p.getWorld().spawnParticle(Particle.FIREWORK, p.getLocation(), 12, 0.2, 0.2, 0.2, 0.05);
    p.playSound(p.getLocation(), Sound.ENTITY_FIREWORK_ROCKET_LAUNCH, 0.8f, 1f);
  }

  private void glideTick() {
    if (gliders.isEmpty()) return;
    for (UUID id : new ArrayList<>(gliders.keySet())) {
      Player p = Bukkit.getPlayer(id);
      if (p == null) {
        gliders.remove(id);
        continue;
      }
      if (p.isOnGround() || p.isInWater() || p.isInLava() || !survival(p)) {
        gliders.remove(id);
        landed.put(id, System.currentTimeMillis());
        p.setGliding(false);
        p.setFallDistance(0);
      } else if (!p.isGliding()) {
        p.setGliding(true);
      }
    }
  }

  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onDamage(EntityDamageEvent e) {
    if (!(e.getEntity() instanceof Player)) return;
    UUID id = e.getEntity().getUniqueId();
    EntityDamageEvent.DamageCause c = e.getCause();
    if (c != EntityDamageEvent.DamageCause.FALL && c != EntityDamageEvent.DamageCause.FLY_INTO_WALL) return;
    Long t = landed.get(id);
    if (gliders.containsKey(id) || t != null && System.currentTimeMillis() - t < 3000) e.setCancelled(true);
  }
}
