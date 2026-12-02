// lotus – the Lotus plugin. This part tells the control center (lib/mc/control.zsh) what the server
// alone knows: each player's ping, world, health and game mode, and the TPS and tick time – every two seconds
// in plugins/LotusBridge/status.tsv. The web panel's part (Panel.java: the map, the leaderboard, titles, the
// description in the server list) starts with it when it was built too. No network, only files.
// Built by lib/mc/run.zsh against the server's own API, so it fits every version; what only newer versions
// have is asked for by name. A server too old for Panel.java gets this part alone. It starts before the worlds
// (load: STARTUP): with the web panel's part, the plugin is LotusPlugin.java, which makes the overworld's new land
// during world events (EventGenerator.java).
package lotus.bridge;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Locale;
import org.bukkit.Bukkit;
import org.bukkit.entity.Player;
import org.bukkit.plugin.java.JavaPlugin;

public class LotusBridge extends JavaPlugin {
  private Path out;
  private Path tmp;
  private Object panel;

  @Override
  public void onEnable() {
    getDataFolder().mkdirs();
    out = getDataFolder().toPath().resolve("status.tsv");
    tmp = getDataFolder().toPath().resolve("status.tsv.part");
    Bukkit.getScheduler().runTaskTimer(this, this::snapshot, 20L, 40L);
    // the web panel's part, when it is in this build (it says so itself; this part uses only the oldest API)
    try {
      Class<?> c = Class.forName("lotus.bridge.Panel");
      panel = c.getConstructor(JavaPlugin.class).newInstance(this);
      c.getMethod("start").invoke(panel);
    } catch (ClassNotFoundException e) {
      panel = null;
    } catch (Throwable e) {
      panel = null;
      System.err.println("[LotusBridge] The web panel's part could not start: " + e);
    }
  }

  @Override
  public void onDisable() {
    if (panel != null) {
      try {
        panel.getClass().getMethod("stop").invoke(panel);
      } catch (Throwable ignored) {
      }
    }
    try {
      Files.deleteIfExists(out);
    } catch (IOException ignored) {
    }
  }

  // On the server thread: read everything, then write it on another thread
  private void snapshot() {
    StringBuilder sb = new StringBuilder();
    sb.append("time\t").append(System.currentTimeMillis() / 1000).append('\n');
    sb.append("tps\t").append(num(tps())).append('\t').append(num(mspt())).append('\n');
    for (Player p : Bukkit.getOnlinePlayers()) {
      sb.append("player\t").append(clean(p.getName()))
        .append('\t').append(ping(p))
        .append('\t').append(clean(p.getWorld().getName()))
        .append('\t').append(Math.round(p.getHealth()))
        .append('\t').append(p.getGameMode().name().toLowerCase(Locale.ROOT))
        .append('\t').append(p.getLevel())
        .append('\n');
    }
    final String text = sb.toString();
    Bukkit.getScheduler().runTaskAsynchronously(this, () -> write(text));
  }

  private synchronized void write(String text) {
    try {
      Files.write(tmp, text.getBytes(StandardCharsets.UTF_8));
      Files.move(tmp, out, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    } catch (IOException ignored) {
    }
  }

  // Player.getPing() since 1.17, player.spigot().getPing() before
  private static int ping(Player p) {
    try {
      return ((Number) p.getClass().getMethod("getPing").invoke(p)).intValue();
    } catch (Throwable e) {
      try {
        Object spigot = p.getClass().getMethod("spigot").invoke(p);
        return ((Number) spigot.getClass().getMethod("getPing").invoke(spigot)).intValue();
      } catch (Throwable e2) {
        return -1;
      }
    }
  }

  // Paper only: Bukkit.getTPS() and Bukkit.getAverageTickTime()
  private static double tps() {
    try {
      double[] t = (double[]) Bukkit.class.getMethod("getTPS").invoke(null);
      return Math.min(20.0, t[0]);
    } catch (Throwable e) {
      return -1;
    }
  }

  private static double mspt() {
    try {
      return ((Number) Bukkit.class.getMethod("getAverageTickTime").invoke(null)).doubleValue();
    } catch (Throwable e) {
      return -1;
    }
  }

  private static String num(double v) {
    return v < 0 ? "-" : String.format(Locale.ROOT, "%.1f", v);
  }

  private static String clean(String s) {
    return s.replace('\t', ' ').replace('\n', ' ');
  }
}
