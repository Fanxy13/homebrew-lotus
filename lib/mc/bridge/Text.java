// lotus – small helpers for Minecraft's § text: a hex color as §x§r§r§g§g§b§b, two colors mixed, plain text.
package lotus.bridge;

import java.util.Locale;

final class Text {
  private Text() {}

  static String hex(String color) {
    String h = color.startsWith("#") ? color.substring(1) : color;
    if (h.length() != 6) return "§f";
    StringBuilder sb = new StringBuilder("§x");
    for (char c : h.toLowerCase(Locale.ROOT).toCharArray()) sb.append('§').append(c);
    return sb.toString();
  }

  static String mix(String a, String b, double t) {
    try {
      int x = Integer.parseInt(a.substring(1), 16), y = Integer.parseInt(b.substring(1), 16);
      t = Math.max(0, Math.min(1, t));
      int r = (int) Math.round(((x >> 16) & 255) * (1 - t) + ((y >> 16) & 255) * t);
      int g = (int) Math.round(((x >> 8) & 255) * (1 - t) + ((y >> 8) & 255) * t);
      int bl = (int) Math.round((x & 255) * (1 - t) + (y & 255) * t);
      return String.format(Locale.ROOT, "#%02x%02x%02x", r, g, bl);
    } catch (RuntimeException e) {
      return a;
    }
  }

  static String plain(String legacy) {
    return legacy.replaceAll("§x(§[0-9a-fA-F]){6}", "").replaceAll("§[0-9a-fk-orA-FK-OR]", "");
  }
}
