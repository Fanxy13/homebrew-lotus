// lotus – Lotus' placeholders for PlaceholderAPI: %lotus_balance%, %lotus_stat_kills%, %lotus_top_playtime_1_name% …
// Built into the plugin only when PlaceholderAPI is on the server (lib/mc/run.zsh); the answers come from Panel.
package lotus.bridge;

import me.clip.placeholderapi.expansion.PlaceholderExpansion;
import org.bukkit.OfflinePlayer;

public final class LotusExpansion extends PlaceholderExpansion {
  private final Panel panel;

  public LotusExpansion(Panel panel) {
    this.panel = panel;
  }

  @Override
  public String getIdentifier() {
    return "lotus";
  }

  @Override
  public String getAuthor() {
    return "Lotus";
  }

  @Override
  public String getVersion() {
    return "3";
  }

  @Override
  public boolean persist() {
    return true;
  }

  @Override
  public String onRequest(OfflinePlayer player, String params) {
    return panel.placeholder(player, params);
  }
}
