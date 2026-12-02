// lotus – the part of the Lotus plugin that the web panel (lib/mc/web) talks to. Files only, no network:
//   writes  plugins/LotusBridge/state.json  every second: TPS, memory, every player (where, health, ping, numbers),
//                                           the worlds; money.json every minute (with a Vault economy)
//   reads   plugins/LotusBridge/panel.json  what the panel wants shown: the leaderboard, the description in the
//                                           server list, a countdown before a restart
//           plugins/LotusBridge/inbox/*.json  one-time jobs: a title for everyone, a chat line
// and draws the map (MapTiles). Built by lib/mc/run.zsh with the server's own Paper API; on a server too old for
// it, LotusBridge.java alone is built and only the ping and TPS work.
package lotus.bridge;

import com.google.gson.Gson;
import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import java.io.File;
import java.io.IOException;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import net.kyori.adventure.bossbar.BossBar;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.serializer.legacy.LegacyComponentSerializer;
import net.kyori.adventure.title.Title;
import org.bukkit.Bukkit;
import org.bukkit.Location;
import org.bukkit.OfflinePlayer;
import org.bukkit.Sound;
import org.bukkit.Statistic;
import org.bukkit.World;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.player.PlayerQuitEvent;
import org.bukkit.event.server.ServerListPingEvent;
import org.bukkit.plugin.RegisteredServiceProvider;
import org.bukkit.plugin.java.JavaPlugin;
import org.bukkit.scoreboard.DisplaySlot;
import org.bukkit.scoreboard.Objective;
import org.bukkit.scoreboard.Scoreboard;
import org.bukkit.scoreboard.Team;
import org.bukkit.util.CachedServerIcon;

public final class Panel implements Listener {
  private static final LegacyComponentSerializer LEGACY = LegacyComponentSerializer.builder()
      .character('§').hexColors().useUnusualXRepeatedCharacterHexFormat().build();
  private static final String[] ENTRY = new String[15];
  static {
    String codes = "0123456789abcde";
    for (int i = 0; i < 15; i++) ENTRY[i] = "§" + codes.charAt(i) + "§r";
  }

  private final JavaPlugin plugin;
  private final Path dir;
  private final Gson gson = new Gson();
  private final Map<UUID, Scoreboard> boards = new HashMap<>();
  private final Set<Integer> said = new HashSet<>();
  private JsonObject cfg = new JsonObject();
  private long cfgStamp = -1;
  private String cdId = null;
  private volatile Component motd = null;
  private volatile CachedServerIcon icon = null;
  private long iconStamp = -1;
  private Object economy = null;
  private Method balance = null;
  private MapTiles map;
  private Economy eco;
  private Shop shop;
  private Island island;
  private boolean shopCommands = false;
  private int seconds = 0;
  private Object papiExpansion = null;   // Lotus' placeholders for other plugins (%lotus_…%), when PlaceholderAPI is there
  private Method papiSet = null;         // PlaceholderAPI.setPlaceholders(Player, String) – their placeholders on the board

  public Panel(JavaPlugin plugin) {
    this.plugin = plugin;
    this.dir = plugin.getDataFolder().toPath();
  }

  public void start() {
    try {
      Files.createDirectories(dir.resolve("inbox"));
    } catch (IOException ignored) {
    }
    Bukkit.getPluginManager().registerEvents(this, plugin);
    eco = new Economy(plugin, dir.resolve("economy"));
    eco.start();
    shop = new Shop(plugin, eco);
    shop.start();
    island = new Island(plugin, dir.resolve("islands"));
    island.start();
    Bukkit.getScheduler().runTaskTimer(plugin, this::second, 20L, 20L);
    Bukkit.getScheduler().runTaskTimer(plugin, this::quick, 7L, 5L);
    Bukkit.getScheduler().runTaskTimerAsynchronously(plugin, this::readInbox, 10L, 10L);
    // other plugins (an economy, PlaceholderAPI) are there one tick after all of them were enabled
    Bukkit.getScheduler().runTask(plugin, this::hookVault);
    Bukkit.getScheduler().runTask(plugin, this::hookPlaceholders);
    plugin.getLogger().info("Lotus web panel: map, leaderboard, titles and the server list are on");
  }

  // The map is drawn only for a server the web panel knows (it wrote panel.json) – no work for anyone without it
  private void startMap() {
    if (map != null || !Files.exists(dir.resolve("panel.json"))) return;
    map = new MapTiles(plugin, dir.resolve("map"));
    map.start();
  }

  public void stop() {
    if (papiExpansion != null) {
      try {
        papiExpansion.getClass().getMethod("unregister").invoke(papiExpansion);
      } catch (Throwable ignored) {
      }
    }
    if (shop != null) shop.closeAll();
    if (eco != null) eco.stop();
    if (island != null) island.stop();
    if (map != null) map.stop();
    for (Player p : Bukkit.getOnlinePlayers()) {
      if (boards.containsKey(p.getUniqueId())) p.setScoreboard(Bukkit.getScoreboardManager().getMainScoreboard());
    }
    boards.clear();
    try {
      Files.deleteIfExists(dir.resolve("state.json"));
    } catch (IOException ignored) {
    }
  }

  // ── Every second: what the panel wants, the state for the panel, the boards ──
  private void second() {
    seconds++;
    readPanel();
    if (seconds % 5 == 1) startMap();
    readIcon();
    JsonObject state = state();
    String text = gson.toJson(state);
    Bukkit.getScheduler().runTaskAsynchronously(plugin, () -> write("state.json", text));
    // the balances of everyone, for the top list of money: every minute from Lotus' own economy, every five minutes
    // from another one (it may ask a database)
    if (eco.on ? seconds % 60 == 5 : economy != null && seconds % 300 == 5) money();
    boards();
    eventBar();
  }

  // ── World events: the panel says which one runs (EventGenerator makes the land), players see a bar ──
  private BossBar eventBar = null;
  private String eventBarId = null;

  private void readEvent(JsonObject e) {
    try {
      Class.forName("lotus.bridge.EventGenerator");
    } catch (ClassNotFoundException x) {
      return;
    }
    if (e == null || !e.has("until") || !e.has("kind")) {
      EventGenerator.now = null;
      return;
    }
    EventGenerator.Mode cur = EventGenerator.now;
    String id = str(e, "id", "") + "@" + e.get("until").getAsLong();
    if (cur != null && (cur.id + "@" + cur.until).equals(id)) return;
    java.util.Map<String, String> opts = new java.util.HashMap<>();
    if (e.has("options") && e.get("options").isJsonObject()) {
      for (java.util.Map.Entry<String, JsonElement> o : e.getAsJsonObject("options").entrySet()) opts.put(o.getKey(), o.getValue().getAsString());
    }
    EventGenerator.now = new EventGenerator.Mode(str(e, "id", ""), str(e, "name", "Event"), str(e, "kind", ""), e.get("until").getAsLong(), opts);
    plugin.getLogger().info("World event: " + str(e, "name", "") + " (" + str(e, "kind", "") + ") until " + new java.util.Date(e.get("until").getAsLong()));
  }

  private void eventBar() {
    EventGenerator.Mode m = null;
    try {
      m = EventGenerator.now;
    } catch (NoClassDefFoundError ignored) {
      return;
    }
    JsonObject e = cfg.has("event") && cfg.get("event").isJsonObject() ? cfg.getAsJsonObject("event") : null;
    boolean show = m != null && System.currentTimeMillis() < m.until && (e == null || !e.has("bar") || e.get("bar").getAsBoolean());
    if (!show) {
      if (eventBar != null) {
        for (Player p : Bukkit.getOnlinePlayers()) p.hideBossBar(eventBar);
        eventBar = null;
        eventBarId = null;
      }
      return;
    }
    long left = Math.max(0, m.until - System.currentTimeMillis());
    long total = e != null && e.has("seconds") ? Math.max(1, e.get("seconds").getAsLong()) * 1000 : Math.max(left, 1);
    long sec = (left + 999) / 1000;
    String[] cols = colors();
    Component name = LEGACY.deserialize(Text.hex(cols[0]) + "§l" + m.name + " §7· " + str(e, "line", "new land is different")
        + " §f" + (sec / 60) + ":" + String.format(Locale.ROOT, "%02d", sec % 60));
    float progress = Math.max(0f, Math.min(1f, (float) left / total));
    if (eventBar == null || !m.id.equals(eventBarId)) {
      if (eventBar != null) for (Player p : Bukkit.getOnlinePlayers()) p.hideBossBar(eventBar);
      eventBar = BossBar.bossBar(name, progress, BossBar.Color.PINK, BossBar.Overlay.PROGRESS);
      eventBarId = m.id;
    } else {
      eventBar.name(name);
      eventBar.progress(progress);
    }
    for (Player p : Bukkit.getOnlinePlayers()) p.showBossBar(eventBar);
  }

  private JsonObject eventState() {
    JsonObject o = new JsonObject();
    try {
      JsonArray w = new JsonArray();
      for (String n : EventGenerator.worlds) w.add(n);
      o.add("generator", w);
      EventGenerator.Mode m = EventGenerator.now;
      if (m != null) {
        o.addProperty("id", m.id);
        o.addProperty("kind", m.kind);
        o.addProperty("until", m.until);
        o.addProperty("chunks", m.chunks.get());
      }
    } catch (NoClassDefFoundError ignored) {
    }
    return o;
  }

  // ── Four times a second: the countdown's warnings and its last five seconds ──
  private void quick() {
    JsonObject cd = countdown();
    if (cd == null) {
      if (cdId != null) {
        cdId = null;
        said.clear();
      }
      return;
    }
    String id = str(cd, "id", "") + "@" + cd.get("until").getAsLong();
    if (!id.equals(cdId)) {
      cdId = id;
      said.clear();
    }
    long left = cd.get("until").getAsLong() - System.currentTimeMillis();
    int sec = (int) Math.ceil(left / 1000.0);
    String label = str(cd, "label", "Restart").toLowerCase(Locale.ROOT);
    if (cd.has("warn") && cd.get("warn").isJsonArray()) {
      for (JsonElement e : cd.getAsJsonArray("warn")) {
        int w = e.getAsInt();
        if (w > 5 && sec <= w && sec > w - 3 && said.add(w)) {
          String when = w >= 60 ? (w / 60) + (w == 60 ? " minute" : " minutes") : w + " seconds";
          broadcast("§8[§dLotus§8] §7The server will " + label + " in §f" + when);
        }
      }
    }
    if (sec >= 1 && sec <= 5 && said.add(-sec)) {
      String[] cols = colors();
      String c = Text.hex(Text.mix(cols[0], cols[1], (5 - sec) / 4.0));
      Title t = Title.title(LEGACY.deserialize(c + "§l" + sec), Component.empty(),
          Title.Times.times(Duration.ZERO, Duration.ofMillis(1100), Duration.ofMillis(150)));
      for (Player p : Bukkit.getOnlinePlayers()) {
        p.showTitle(t);
        try {
          p.playSound(p.getLocation(), Sound.BLOCK_NOTE_BLOCK_HAT, 0.8f, sec == 1 ? 1.4f : 1.0f);
        } catch (Throwable ignored) {
        }
      }
    }
  }

  private String[] colors() {
    String a = "#f8b8d0", b = "#f5d39b";
    if (cfg.has("colors") && cfg.get("colors").isJsonArray() && cfg.getAsJsonArray("colors").size() >= 2) {
      a = cfg.getAsJsonArray("colors").get(0).getAsString();
      b = cfg.getAsJsonArray("colors").get(1).getAsString();
    }
    return new String[] {a, b};
  }

  private JsonObject countdown() {
    JsonElement e = cfg.get("countdown");
    if (e == null || !e.isJsonObject() || !e.getAsJsonObject().has("until")) return null;
    JsonObject cd = e.getAsJsonObject();
    // a countdown that ended a while ago and was not taken away
    if (cd.get("until").getAsLong() < System.currentTimeMillis() - 30000) return null;
    return cd;
  }

  // ── panel.json ──
  private void readPanel() {
    Path p = dir.resolve("panel.json");
    long stamp;
    try {
      stamp = Files.getLastModifiedTime(p).toMillis() ^ Files.size(p);
    } catch (IOException e) {
      if (cfgStamp != -1) {
        cfg = new JsonObject();
        cfgStamp = -1;
        motd = null;
      }
      return;
    }
    if (stamp == cfgStamp) return;
    try {
      JsonElement e = gson.fromJson(new String(Files.readAllBytes(p), StandardCharsets.UTF_8), JsonElement.class);
      if (e == null || !e.isJsonObject()) return;
      cfg = e.getAsJsonObject();
      cfgStamp = stamp;
      Component m = null;
      if (cfg.has("motd") && cfg.get("motd").isJsonArray()) {
        JsonArray lines = cfg.getAsJsonArray("motd");
        String l1 = lines.size() > 0 ? lines.get(0).getAsString() : "";
        String l2 = lines.size() > 1 ? lines.get(1).getAsString() : "";
        m = LEGACY.deserialize(l2.isEmpty() ? l1 : l1 + "\n" + l2);
      }
      motd = m;
      eco.configure(cfg.has("economy") && cfg.get("economy").isJsonObject() ? cfg.getAsJsonObject("economy") : null);
      if (eco.on && !shopCommands) {
        shopCommands = true;
        shop.commands();
      }
      island.configure(cfg.has("island") && cfg.get("island").isJsonObject() ? cfg.getAsJsonObject("island") : null);
      readEvent(cfg.has("event") && cfg.get("event").isJsonObject() ? cfg.getAsJsonObject("event") : null);
    } catch (Exception ignored) {
    }
  }

  // server-icon.png: shown in the list right away when it changes (Minecraft itself reads it only when it starts)
  private void readIcon() {
    File f = new File(Bukkit.getWorldContainer(), "server-icon.png");
    long stamp = f.isFile() ? f.lastModified() ^ f.length() : 0;
    if (stamp == iconStamp) return;
    iconStamp = stamp;
    if (stamp == 0) {
      icon = null;
      return;
    }
    try {
      icon = Bukkit.loadServerIcon(f);
    } catch (Exception e) {
      icon = null;
    }
  }

  @EventHandler(priority = EventPriority.HIGH)
  public void onPing(ServerListPingEvent e) {
    Component m = motd;
    if (m != null) e.motd(m);
    CachedServerIcon i = icon;
    if (i != null) {
      try {
        e.setServerIcon(i);
      } catch (Exception ignored) {
      }
    }
  }

  @EventHandler
  public void onQuit(PlayerQuitEvent e) {
    boards.remove(e.getPlayer().getUniqueId());
  }

  // ── Who joins is greeted: big text, a line in the chat, a sound (panel.json "welcome") ──
  @EventHandler(priority = EventPriority.MONITOR)
  public void onWelcome(org.bukkit.event.player.PlayerJoinEvent e) {
    JsonObject w = cfg.has("welcome") && cfg.get("welcome").isJsonObject() ? cfg.getAsJsonObject("welcome") : null;
    if (w == null || !w.has("on") || !w.get("on").getAsBoolean()) return;
    Player p = e.getPlayer();
    boolean first = !p.hasPlayedBefore();
    // a moment later: the player's game has loaded the world by then and sees it
    Bukkit.getScheduler().runTaskLater(plugin, () -> {
      if (!p.isOnline()) return;
      String t = fill(str(w, first ? "firstTitle" : "title", ""), p, w), sub = fill(str(w, first ? "firstSubtitle" : "subtitle", ""), p, w);
      if (!t.isEmpty() || !sub.isEmpty()) {
        p.showTitle(Title.title(LEGACY.deserialize(t), LEGACY.deserialize(sub),
            Title.Times.times(Duration.ofMillis(600), Duration.ofMillis(3600), Duration.ofMillis(1000))));
      }
      String c = fill(str(w, "chat", ""), p, w);
      if (!c.isEmpty()) p.sendMessage(LEGACY.deserialize(c));
      if (!w.has("sound") || w.get("sound").getAsBoolean()) p.playSound(p.getLocation(), Sound.BLOCK_AMETHYST_BLOCK_CHIME, 1f, 1.1f);
    }, 30L);
  }

  private String fill(String s, Player p, JsonObject w) {
    if (s.isEmpty()) return s;
    return s.replace("{player}", p.getName()).replace("{server}", str(w, "server", "the server"))
        .replace("{online}", String.valueOf(Bukkit.getOnlinePlayers().size())).replace("{max}", String.valueOf(Bukkit.getMaxPlayers()))
        .replace("{world}", p.getWorld().getName()).replace("{money}", moneyText(p));
  }

  // ── Messages that other plugins send to everyone: only operators see them (panel.json "chat") ──
  @EventHandler(priority = EventPriority.HIGH, ignoreCancelled = true)
  public void onBroadcast(org.bukkit.event.server.BroadcastMessageEvent e) {
    JsonObject c = cfg.has("chat") && cfg.get("chat").isJsonObject() ? cfg.getAsJsonObject("chat") : null;
    if (c != null && "everyone".equals(str(c, "pluginMessages", "admins"))) return;
    try {
      e.getRecipients().removeIf(r -> r instanceof Player && !r.isOp() && !r.hasPermission("lotus.pluginmessages"));
    } catch (UnsupportedOperationException ignored) {
    }
  }

  // ── inbox/: one-time jobs ──
  private void readInbox() {
    List<JsonObject> jobs = new ArrayList<>();
    try (DirectoryStream<Path> ds = Files.newDirectoryStream(dir.resolve("inbox"), "*.json")) {
      List<Path> files = new ArrayList<>();
      for (Path p : ds) files.add(p);
      files.sort(null);
      for (Path p : files) {
        try {
          JsonElement e = gson.fromJson(new String(Files.readAllBytes(p), StandardCharsets.UTF_8), JsonElement.class);
          if (e != null && e.isJsonObject()) jobs.add(e.getAsJsonObject());
        } catch (Exception ignored) {
        }
        Files.deleteIfExists(p);
      }
    } catch (IOException ignored) {
    }
    if (!jobs.isEmpty()) Bukkit.getScheduler().runTask(plugin, () -> jobs.forEach(this::job));
  }

  private void job(JsonObject j) {
    String type = str(j, "type", "");
    if (type.equals("title")) {
      int in = 10, stay = 70, out = 20;
      if (j.has("times") && j.get("times").isJsonArray() && j.getAsJsonArray("times").size() == 3) {
        in = j.getAsJsonArray("times").get(0).getAsInt();
        stay = j.getAsJsonArray("times").get(1).getAsInt();
        out = j.getAsJsonArray("times").get(2).getAsInt();
      }
      Title t = Title.title(LEGACY.deserialize(str(j, "title", "")), LEGACY.deserialize(str(j, "subtitle", "")),
          Title.Times.times(Duration.ofMillis(in * 50L), Duration.ofMillis(stay * 50L), Duration.ofMillis(out * 50L)));
      boolean sound = !j.has("sound") || j.get("sound").getAsBoolean();
      for (Player p : Bukkit.getOnlinePlayers()) {
        p.showTitle(t);
        if (sound) {
          try {
            p.playSound(p.getLocation(), Sound.UI_TOAST_CHALLENGE_COMPLETE, 0.6f, 1.2f);
          } catch (Throwable ignored) {
          }
        }
      }
      plugin.getLogger().info("Announcement: " + Text.plain(str(j, "title", "")));
    } else if (type.equals("chat")) {
      broadcast(str(j, "text", ""));
    } else if (type.equals("actionbar")) {
      Component c = LEGACY.deserialize(str(j, "text", ""));
      for (Player p : Bukkit.getOnlinePlayers()) p.sendActionBar(c);
    }
  }

  private void broadcast(String legacy) {
    Component c = LEGACY.deserialize(legacy);
    for (Player p : Bukkit.getOnlinePlayers()) p.sendMessage(c);
    Bukkit.getConsoleSender().sendMessage(c);
  }

  // ── The board at the side of the screen, one per player ──
  private void boards() {
    JsonObject board = cfg.has("board") && cfg.get("board").isJsonObject() ? cfg.getAsJsonObject("board") : new JsonObject();
    boolean on = board.has("on") && board.get("on").getAsBoolean();
    JsonObject cd = countdown();
    String cdLine = null;
    if (cd != null) {
      long left = Math.max(0, cd.get("until").getAsLong() - System.currentTimeMillis());
      long s = (left + 999) / 1000;
      String[] cols = colors();
      cdLine = Text.hex(cols[1]) + "⌛ §7" + str(cd, "label", "Restart") + " in §f" + (s / 60) + ":" + String.format(Locale.ROOT, "%02d", s % 60);
    }
    if (!on && cdLine == null) {
      for (Player p : Bukkit.getOnlinePlayers()) {
        if (boards.remove(p.getUniqueId()) != null) p.setScoreboard(Bukkit.getScoreboardManager().getMainScoreboard());
      }
      return;
    }
    String title;
    List<String> lines = new ArrayList<>();
    if (on) {
      title = str(board, "title", "§lLotus");
      if (board.has("lines") && board.get("lines").isJsonArray()) {
        for (JsonElement e : board.getAsJsonArray("lines")) {
          if (e.isJsonObject() && e.getAsJsonObject().has("rotate")) {
            // top lists that take turns: the page of now
            JsonArray pages = e.getAsJsonObject().getAsJsonArray("rotate");
            int every = e.getAsJsonObject().has("every") ? Math.max(2, e.getAsJsonObject().get("every").getAsInt()) : 8;
            if (pages.size() == 0) continue;
            JsonArray page = pages.get((int) ((System.currentTimeMillis() / 1000 / every) % pages.size())).getAsJsonArray();
            for (JsonElement l : page) lines.add(l.getAsString());
          } else if (e.isJsonPrimitive()) {
            lines.add(e.getAsString());
          }
        }
      }
    } else {
      title = Text.hex(colors()[0]) + "§l" + str(cd, "label", "Restart");
      lines.add("{countdown}");
    }
    JsonObject mine = board.has("mine") && board.get("mine").isJsonObject() ? board.getAsJsonObject("mine") : new JsonObject();
    int online = Bukkit.getOnlinePlayers().size();
    String max = String.valueOf(Bukkit.getMaxPlayers());
    for (Player p : Bukkit.getOnlinePlayers()) {
      Scoreboard sb = boards.get(p.getUniqueId());
      if (sb == null) {
        sb = Bukkit.getScoreboardManager().getNewScoreboard();
        boards.put(p.getUniqueId(), sb);
      }
      if (p.getScoreboard() != sb) p.setScoreboard(sb);
      JsonObject own = mine.has(p.getUniqueId().toString()) && mine.get(p.getUniqueId().toString()).isJsonObject()
          ? mine.getAsJsonObject(p.getUniqueId().toString()) : new JsonObject();
      List<String> out = new ArrayList<>();
      for (String l : lines) {
        if (l.equals("{countdown}")) {
          if (cdLine != null) out.add(cdLine);
          continue;
        }
        String s = l.replace("{online}", String.valueOf(online)).replace("{max}", max).replace("{player}", p.getName())
            .replace("{ping}", String.valueOf(ping(p))).replace("{world}", p.getWorld().getName());
        if (s.contains("{money}")) s = s.replace("{money}", moneyText(p));
        if (papiSet != null && s.indexOf('%') >= 0) s = papi(p, s);
        int i;
        while ((i = s.indexOf("{mine:")) >= 0) {
          int j = s.indexOf('}', i);
          if (j < 0) break;
          String key = s.substring(i + 6, j);
          s = s.substring(0, i) + (own.has(key) ? own.get(key).getAsString() : "0") + s.substring(j + 1);
        }
        out.add(s);
      }
      draw(sb, title, out);
    }
  }

  private String moneyText(OfflinePlayer p) {
    if (eco != null && eco.on) return eco.format(eco.balance(p.getUniqueId()));
    Double m = balance(p);
    return m == null ? "–" : String.format(Locale.ROOT, "%,.2f", m).replace(",", "\u2019");
  }

  // ── PlaceholderAPI: theirs on the board, ours for them ──
  private void hookPlaceholders() {
    if (Bukkit.getPluginManager().getPlugin("PlaceholderAPI") == null) return;
    try {
      Class<?> api = Class.forName("me.clip.placeholderapi.PlaceholderAPI");
      papiSet = api.getMethod("setPlaceholders", Player.class, String.class);
    } catch (Throwable e) {
      papiSet = null;
    }
    try {
      // built with PlaceholderAPI on the server (lib/mc/run.zsh) – otherwise from the next start on
      Class<?> c = Class.forName("lotus.bridge.LotusExpansion");
      Object exp = c.getConstructor(Panel.class).newInstance(this);
      if (Boolean.TRUE.equals(c.getMethod("register").invoke(exp))) {
        papiExpansion = exp;
        plugin.getLogger().info("PlaceholderAPI: %lotus_…% placeholders are there for other plugins");
      }
    } catch (ClassNotFoundException e) {
      plugin.getLogger().info("PlaceholderAPI: Lotus' own placeholders come with the next start");
    } catch (Throwable e) {
      plugin.getLogger().warning("PlaceholderAPI: " + e);
    }
  }

  private String papi(Player p, String s) {
    try {
      String r = (String) papiSet.invoke(null, p, s);
      return r == null ? s : r.replaceAll("&([0-9a-fk-orA-FK-OR])", "§$1");
    } catch (Throwable e) {
      return s;
    }
  }

  // %lotus_<params>% – what other plugins (scoreboards, tab lists, holograms, chat) can show
  public String placeholder(OfflinePlayer p, String params) {
    String q = params.toLowerCase(Locale.ROOT);
    JsonObject board = cfg.has("board") && cfg.get("board").isJsonObject() ? cfg.getAsJsonObject("board") : new JsonObject();
    switch (q) {
      case "balance": return p == null ? "" : moneyText(p);
      case "balance_raw": return p == null ? "" : eco != null && eco.on ? String.format(Locale.ROOT, "%.2f", eco.balance(p.getUniqueId()) / 100.0)
          : String.valueOf(balance(p) == null ? 0 : balance(p));
      case "currency": return eco != null ? eco.currency : "";
      case "symbol": return eco != null ? eco.symbol : "";
      case "online": return String.valueOf(Bukkit.getOnlinePlayers().size());
      case "max": return String.valueOf(Bukkit.getMaxPlayers());
      case "countdown": {
        JsonObject cd = countdown();
        if (cd == null) return "";
        long s = (Math.max(0, cd.get("until").getAsLong() - System.currentTimeMillis()) + 999) / 1000;
        return (s / 60) + ":" + String.format(Locale.ROOT, "%02d", s % 60);
      }
      default:
        break;
    }
    if (q.startsWith("stat_") && p != null) {
      JsonObject all = board.has("all") && board.get("all").isJsonObject() ? board.getAsJsonObject("all") : new JsonObject();
      JsonElement mine = all.get(p.getUniqueId().toString());
      String stat = q.substring(5);
      if (stat.equals("money")) return moneyText(p);
      return mine != null && mine.isJsonObject() && mine.getAsJsonObject().has(stat) ? mine.getAsJsonObject().get(stat).getAsString() : "0";
    }
    JsonObject tops = board.has("tops") && board.get("tops").isJsonObject() ? board.getAsJsonObject("tops") : new JsonObject();
    if (q.startsWith("rank_") && p != null) {
      JsonElement t = tops.get(q.substring(5));
      if (t == null || !t.isJsonArray()) return "–";
      int i = 0;
      for (JsonElement e : t.getAsJsonArray()) {
        i++;
        if (p.getName() != null && p.getName().equals(e.getAsJsonArray().get(0).getAsString())) return String.valueOf(i);
      }
      return "–";
    }
    if (q.startsWith("top_")) {
      // top_<stat>_<n>[_name|_value]
      String[] w = q.substring(4).split("_");
      if (w.length < 2) return null;
      int n;
      String part = "";
      int k = w.length - 1;
      if (w[k].equals("name") || w[k].equals("value")) part = w[k--];
      try {
        n = Integer.parseInt(w[k]);
      } catch (NumberFormatException e) {
        return null;
      }
      String stat = String.join("_", java.util.Arrays.copyOfRange(w, 0, k));
      JsonElement t = tops.get(stat);
      if (t == null || !t.isJsonArray() || n < 1 || n > t.getAsJsonArray().size()) return part.isEmpty() ? "–" : "";
      JsonArray row = t.getAsJsonArray().get(n - 1).getAsJsonArray();
      if (part.equals("name")) return row.get(0).getAsString();
      if (part.equals("value")) return row.get(1).getAsString();
      return row.get(0).getAsString() + " · " + row.get(1).getAsString();
    }
    return null;
  }

  private void draw(Scoreboard sb, String title, List<String> lines) {
    Objective o = sb.getObjective("lotus");
    if (o == null) {
      o = sb.registerNewObjective("lotus", "dummy", LEGACY.deserialize(title));
      o.setDisplaySlot(DisplaySlot.SIDEBAR);
      blankNumbers(o);
    }
    Component t = LEGACY.deserialize(title);
    if (!t.equals(o.displayName())) o.displayName(t);
    int n = Math.min(15, lines.size());
    for (int i = 0; i < 15; i++) {
      String entry = ENTRY[i];
      Team team = sb.getTeam("lotus" + i);
      if (i >= n) {
        sb.resetScores(entry);
        continue;
      }
      if (team == null) {
        team = sb.registerNewTeam("lotus" + i);
        team.addEntry(entry);
      }
      Component c = LEGACY.deserialize(lines.get(i));
      if (!c.equals(team.prefix())) team.prefix(c);
      if (o.getScore(entry).getScore() != n - i || !o.getScore(entry).isScoreSet()) o.getScore(entry).setScore(n - i);
    }
  }

  // Paper 1.20.4 and newer: no red numbers at the right of the board
  private static void blankNumbers(Objective o) {
    try {
      Class<?> nf = Class.forName("io.papermc.paper.scoreboard.numbers.NumberFormat");
      Object blank = nf.getMethod("blank").invoke(null);
      Objective.class.getMethod("numberFormat", nf).invoke(o, blank);
    } catch (Throwable ignored) {
    }
  }

  // ── state.json ──
  private JsonObject state() {
    JsonObject s = new JsonObject();
    s.addProperty("t", System.currentTimeMillis() / 1000);
    double[] tps = Bukkit.getTPS();
    s.addProperty("tps", Math.round(Math.min(20.0, tps[0]) * 10) / 10.0);
    s.addProperty("mspt", Math.round(Bukkit.getAverageTickTime() * 10) / 10.0);
    Runtime rt = Runtime.getRuntime();
    JsonArray heap = new JsonArray();
    heap.add((rt.totalMemory() - rt.freeMemory()) / 1048576L);
    heap.add(rt.maxMemory() / 1048576L);
    s.add("heap", heap);
    s.addProperty("economy", eco.on || economy != null);
    s.addProperty("lotusEconomy", eco.on);
    s.addProperty("shopItems", eco.prices.size());
    s.add("island", island.state());
    s.add("events", eventState());
    s.addProperty("online", Bukkit.getOnlinePlayers().size());
    s.addProperty("max", Bukkit.getMaxPlayers());
    JsonArray players = new JsonArray();
    for (Player p : Bukkit.getOnlinePlayers()) {
      JsonObject o = new JsonObject();
      Location l = p.getLocation();
      o.addProperty("name", p.getName());
      o.addProperty("uuid", p.getUniqueId().toString());
      o.addProperty("world", p.getWorld().getName());
      o.addProperty("x", Math.round(l.getX() * 10) / 10.0);
      o.addProperty("y", Math.round(l.getY() * 10) / 10.0);
      o.addProperty("z", Math.round(l.getZ() * 10) / 10.0);
      o.addProperty("yaw", Math.round(l.getYaw()));
      o.addProperty("health", Math.round(p.getHealth() * 10) / 10.0);
      o.addProperty("food", p.getFoodLevel());
      o.addProperty("level", p.getLevel());
      o.addProperty("mode", p.getGameMode().name().toLowerCase(Locale.ROOT));
      o.addProperty("ping", ping(p));
      o.addProperty("op", p.isOp());
      String skin = skin(p);
      if (skin != null) o.addProperty("skin", skin);
      JsonObject st = new JsonObject();
      st.addProperty("kills", stat(p, Statistic.PLAYER_KILLS));
      st.addProperty("deaths", stat(p, Statistic.DEATHS));
      st.addProperty("mobkills", stat(p, Statistic.MOB_KILLS));
      st.addProperty("playtime", stat(p, Statistic.PLAY_ONE_MINUTE));
      st.addProperty("jumps", stat(p, Statistic.JUMP));
      st.addProperty("walked", stat(p, Statistic.WALK_ONE_CM) + stat(p, Statistic.SPRINT_ONE_CM)
          + stat(p, Statistic.CROUCH_ONE_CM) + stat(p, Statistic.WALK_ON_WATER_ONE_CM) + stat(p, Statistic.WALK_UNDER_WATER_ONE_CM));
      st.addProperty("fish", stat(p, Statistic.FISH_CAUGHT));
      st.addProperty("damage", stat(p, Statistic.DAMAGE_DEALT));
      st.addProperty("trades", stat(p, Statistic.TRADED_WITH_VILLAGER));
      o.add("stats", st);
      Double m = balance(p);
      if (m != null) o.addProperty("money", m);
      players.add(o);
    }
    s.add("players", players);
    JsonArray worlds = new JsonArray();
    for (World w : Bukkit.getWorlds()) {
      JsonObject o = new JsonObject();
      o.addProperty("name", w.getName());
      o.addProperty("env", w.getEnvironment().name().toLowerCase(Locale.ROOT));
      o.addProperty("time", w.getTime());
      o.addProperty("storm", w.hasStorm());
      o.addProperty("thunder", w.isThundering());
      o.addProperty("players", w.getPlayers().size());
      Location sp = w.getSpawnLocation();
      JsonArray spawn = new JsonArray();
      spawn.add(sp.getBlockX());
      spawn.add(sp.getBlockY());
      spawn.add(sp.getBlockZ());
      o.add("spawn", spawn);
      worlds.add(o);
    }
    s.add("worlds", worlds);
    if (map != null) s.addProperty("mapTiles", map.tiles());
    return s;
  }

  private static int stat(Player p, Statistic s) {
    try {
      return p.getStatistic(s);
    } catch (Throwable e) {
      return 0;
    }
  }

  private static int ping(Player p) {
    try {
      return p.getPing();
    } catch (Throwable e) {
      return -1;
    }
  }

  // The skin's address, from the player's profile (Paper and Spigot 1.18.1 and newer)
  private static String skin(Player p) {
    try {
      Object prof = p.getClass().getMethod("getPlayerProfile").invoke(p);
      Object tex = prof.getClass().getMethod("getTextures").invoke(prof);
      Object url = tex.getClass().getMethod("getSkin").invoke(tex);
      return url == null ? null : url.toString();
    } catch (Throwable e) {
      return null;
    }
  }

  // ── Money, when a Vault economy is there (asked by name – Lotus does not need Vault) ──
  private void hookVault() {
    try {
      Class<?> eco = Class.forName("net.milkbowl.vault.economy.Economy");
      RegisteredServiceProvider<?> rsp = Bukkit.getServicesManager().getRegistration(eco);
      if (rsp == null) return;
      economy = rsp.getProvider();
      balance = eco.getMethod("getBalance", OfflinePlayer.class);
      plugin.getLogger().info("Money comes from " + rsp.getPlugin().getName());
    } catch (Throwable ignored) {
      economy = null;
    }
  }

  private Double balance(OfflinePlayer p) {
    if (eco != null && eco.on) return eco.balance(p.getUniqueId()) / 100.0;
    if (economy == null) return null;
    try {
      return ((Number) balance.invoke(economy, p)).doubleValue();
    } catch (Throwable e) {
      return null;
    }
  }

  private void money() {
    JsonObject all = new JsonObject();
    if (eco.on) {
      for (java.util.Map.Entry<UUID, Long> e : eco.balances.entrySet()) all.addProperty(e.getKey().toString(), e.getValue() / 100.0);
      String text = gson.toJson(all);
      Bukkit.getScheduler().runTaskAsynchronously(plugin, () -> write("money.json", text));
      return;
    }
    int n = 0;
    for (OfflinePlayer p : Bukkit.getOfflinePlayers()) {
      if (++n > 300) break;
      Double m = balance(p);
      if (m != null) all.addProperty(p.getUniqueId().toString(), Math.round(m * 100) / 100.0);
    }
    String text = gson.toJson(all);
    Bukkit.getScheduler().runTaskAsynchronously(plugin, () -> write("money.json", text));
  }

  private synchronized void write(String name, String text) {
    try {
      Path tmp = dir.resolve(name + ".part");
      Files.write(tmp, text.getBytes(StandardCharsets.UTF_8));
      Files.move(tmp, dir.resolve(name), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    } catch (IOException ignored) {
    }
  }

  private static String str(JsonObject o, String k, String d) {
    JsonElement e = o == null ? null : o.get(k);
    return e == null || e.isJsonNull() ? d : e.getAsString();
  }
}
