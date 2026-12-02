// lotus – the economy of the Lotus plugin: money, /money /pay /baltop /sell /eco, the shop's prices, and money for
// other plugins through Vault when it is installed. Switched on and set up in the web panel (panel.json, "economy").
//
// Money is kept in whole cents (a long) – never a floating-point number, so nothing is lost or made in rounding.
// Every change happens on the server thread, one at a time; the balances are saved from a copy, written whole.
// Selling takes plain items only (no name, enchantment, lore, damage or contents – a full shulker box is no plain
// item) and takes them before it pays. Each player can sell for a daily amount of money: one for everything, a smaller
// one for what dupers and villagers hand out without end (the "dupe" items) – after that the shop takes nothing more
// that day, so no farm, duper or trading hall prints money without end. Prices come from economy/prices.tsv, which
// the panel builds so that no buy → craft → sell or buy → sell loop makes money (lib/mc/web/economy.py).
package lotus.bridge;

import com.google.gson.Gson;
import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import java.io.IOException;
import java.lang.reflect.Constructor;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.serializer.legacy.LegacyComponentSerializer;
import org.bukkit.Bukkit;
import org.bukkit.Material;
import org.bukkit.OfflinePlayer;
import org.bukkit.command.Command;
import org.bukkit.command.CommandSender;
import org.bukkit.command.TabExecutor;
import org.bukkit.entity.Player;
import org.bukkit.inventory.CookingRecipe;
import org.bukkit.inventory.ItemStack;
import org.bukkit.inventory.PlayerInventory;
import org.bukkit.inventory.Recipe;
import org.bukkit.inventory.RecipeChoice;
import org.bukkit.inventory.ShapedRecipe;
import org.bukkit.inventory.ShapelessRecipe;
import org.bukkit.inventory.StonecuttingRecipe;
import org.bukkit.inventory.meta.BlockStateMeta;
import org.bukkit.inventory.meta.Damageable;
import org.bukkit.inventory.meta.ItemMeta;
import org.bukkit.plugin.ServicePriority;
import org.bukkit.plugin.java.JavaPlugin;

final class Economy implements TabExecutor {
  static final LegacyComponentSerializer LEGACY = LegacyComponentSerializer.builder()
      .character('§').hexColors().useUnusualXRepeatedCharacterHexFormat().build();
  static final long MAX = 1_000_000_000_000L;   // ten billion, in cents: the most anyone can have

  static final class Price {
    final Material item;
    final String category;
    final long buy;      // cents, 0 = not for sale
    final long sell;     // cents, 0 = the shop does not take it
    final boolean dupe;  // dupers or villagers hand it out without end: it sells on the smaller daily amount
    final org.bukkit.enchantments.Enchantment enchant;   // an enchanted book: its enchantment and level
    final int level;

    Price(Material item, String category, long buy, long sell, boolean dupe) {
      this(item, category, buy, sell, dupe, null, 0);
    }

    Price(Material item, String category, long buy, long sell, boolean dupe, org.bukkit.enchantments.Enchantment enchant, int level) {
      this.item = item;
      this.category = category;
      this.buy = buy;
      this.sell = sell;
      this.dupe = dupe;
      this.enchant = enchant;
      this.level = level;
    }
  }

  final JavaPlugin plugin;
  final Path dir;
  private final Gson gson = new Gson();
  final Map<UUID, Long> balances = new HashMap<>();
  final Map<Material, Price> prices = new EnumMap<>(Material.class);
  final List<Price> books = new ArrayList<>();
  final Map<String, List<Price>> byCategory = new LinkedHashMap<>();
  private final Map<UUID, long[]> soldToday = new HashMap<>();   // cents sold today: {everything, dupe items}
  private final Map<UUID, Long> lastAct = new HashMap<>();
  private LocalDate today = LocalDate.now();
  private boolean dirty = false;
  private long pricesStamp = -1;
  private Object vault = null;

  // what the panel set (panel.json "economy")
  boolean on = false;
  String symbol = "⛃";
  String currency = "Coins";
  boolean decimals = true;
  long start = 100_000;            // 1000.00
  long dailyLimit = 500_000;       // what one player can sell for in a day, in cents (5'000.00)
  long dupeLimit = 150_000;        // of that, for dupe items (1'500.00)

  Economy(JavaPlugin plugin, Path dir) {
    this.plugin = plugin;
    this.dir = dir;
  }

  void start() {
    try {
      Files.createDirectories(dir);
    } catch (IOException ignored) {
    }
    load();
    Bukkit.getScheduler().runTaskTimer(plugin, this::tick, 200L, 600L);
    Bukkit.getScheduler().runTaskLater(plugin, this::exportItems, 40L);
  }

  void stop() {
    save(true);
    unhookVault();
  }

  // panel.json → the settings; a change of "on" registers with Vault (or takes it back)
  void configure(JsonObject e) {
    boolean was = on;
    on = e != null && e.has("on") && e.get("on").getAsBoolean();
    if (e != null) {
      symbol = str(e, "symbol", symbol);
      currency = str(e, "currency", currency);
      decimals = !e.has("decimals") || e.get("decimals").getAsBoolean();
      if (e.has("start")) start = Math.max(0, Math.min(MAX, e.get("start").getAsLong()));
      if (e.has("dailyLimit")) dailyLimit = Math.max(0, Math.min(MAX, e.get("dailyLimit").getAsLong()));
      if (e.has("dupeLimit")) dupeLimit = Math.max(0, Math.min(MAX, e.get("dupeLimit").getAsLong()));
    }
    if (on && !was) {
      hookVault();
      // the commands come with the economy – a name another plugin has already (EssentialsX: /money …) stays
      // that plugin's, and ours is /lotus:<name>
      Cmd.add(plugin, "money", "Your money, or another player's", "/money [player]", List.of("bal", "balance"), this);
      Cmd.add(plugin, "pay", "Pay another player", "/pay <player> <amount>", List.of(), this);
      Cmd.add(plugin, "baltop", "The richest players", "/baltop", List.of("moneytop"), this);
      Cmd.add(plugin, "sell", "Sell what you hold, or everything the shop takes", "/sell [hand|all]", List.of(), this);
      Cmd.add(plugin, "eco", "Give, take or set a player's money (operators)", "/eco give|take|set <player> <amount>", List.of(), this);
    }
    if (!on && was) unhookVault();
  }

  // A command registered while the server runs (plugin.yml would take the names even with the economy off)
  static final class Cmd extends Command {
    private final TabExecutor exec;

    private Cmd(String name, String desc, String usage, List<String> aliases, TabExecutor exec) {
      super(name, desc, usage, aliases);
      this.exec = exec;
    }

    static void add(JavaPlugin plugin, String name, String desc, String usage, List<String> aliases, TabExecutor exec) {
      org.bukkit.command.CommandMap map = Bukkit.getCommandMap();
      if (map.getKnownCommands().containsKey("lotus:" + name)) return;
      map.register("lotus", new Cmd(name, desc, usage, aliases, exec));
      for (Player p : Bukkit.getOnlinePlayers()) p.updateCommands();
    }

    @Override
    public boolean execute(CommandSender s, String label, String[] args) {
      return exec.onCommand(s, this, label, args);
    }

    @Override
    public List<String> tabComplete(CommandSender s, String alias, String[] args) {
      List<String> r = exec.onTabComplete(s, this, alias, args);
      return r == null ? new ArrayList<>() : r;
    }
  }

  // ── Money ──

  long balance(UUID id) {
    Long b = balances.get(id);
    if (b != null) return b;
    return on ? start : 0;
  }

  private void setBalance(UUID id, long cents) {
    balances.put(id, Math.max(0, Math.min(MAX, cents)));
    dirty = true;
  }

  // adds (or takes, when negative) → false when there is not enough; never below 0, never above MAX
  boolean add(UUID id, long cents) {
    long b = balance(id);
    long n;
    try {
      n = Math.addExact(b, cents);
    } catch (ArithmeticException e) {
      return false;
    }
    if (n < 0 || n > MAX) return false;
    setBalance(id, n);
    return true;
  }

  String format(long cents) {
    long whole = cents / 100, frac = cents % 100;
    String s = String.format(Locale.ROOT, "%,d", whole).replace(',', '\'');
    if (decimals && frac != 0) s += String.format(Locale.ROOT, ".%02d", frac);
    return s + " " + symbol;
  }

  // "12", "12.5", "12.50", "1'000" → cents, or -1
  static long parse(String s) {
    s = s.replace("'", "").replace(",", "").trim();
    if (!s.matches("\\d{1,13}(\\.\\d{1,2})?")) return -1;
    String[] p = s.split("\\.");
    long c = Long.parseLong(p[0]) * 100;
    if (p.length > 1) c += Long.parseLong((p[1] + "0").substring(0, 2));
    return c;
  }

  void log(String kind, OfflinePlayer who, String what, long cents) {
    String line = System.currentTimeMillis() / 1000 + "\t" + kind + "\t" + who.getUniqueId() + "\t"
        + (who.getName() == null ? "?" : who.getName()) + "\t" + what.replace('\t', ' ') + "\t" + cents + "\t"
        + balance(who.getUniqueId()) + "\n";
    Bukkit.getScheduler().runTaskAsynchronously(plugin, () -> {
      synchronized (this) {
        try {
          Path f = dir.resolve("log.tsv");
          if (Files.exists(f) && Files.size(f) > 2_000_000) Files.move(f, dir.resolve("log.1.tsv"), StandardCopyOption.REPLACE_EXISTING);
          Files.write(f, line.getBytes(StandardCharsets.UTF_8), StandardOpenOption.CREATE, StandardOpenOption.APPEND);
        } catch (IOException ignored) {
        }
      }
    });
  }

  // a player who acts too fast (a macro) waits – 5 actions a second at most
  boolean tooFast(Player p) {
    long now = System.currentTimeMillis();
    Long last = lastAct.get(p.getUniqueId());
    lastAct.put(p.getUniqueId(), now);
    return last != null && now - last < 200;
  }

  // ── Selling ──

  // only items without anything special about them: the price is for the plain item
  static boolean plain(ItemStack it) {
    if (it == null || it.getType().isAir()) return false;
    if (!it.hasItemMeta()) return true;
    ItemMeta m = it.getItemMeta();
    if (m.hasDisplayName() || m.hasLore() || m.hasEnchants() || m.hasCustomModelData()) return false;
    if (m instanceof Damageable && ((Damageable) m).hasDamage()) return false;
    if (m instanceof BlockStateMeta && ((BlockStateMeta) m).hasBlockState()) return false;
    try {
      // bundles and anything else that can carry items
      Object bundle = m.getClass().getMethod("hasItems").invoke(m);
      if (Boolean.TRUE.equals(bundle)) return false;
    } catch (Throwable ignored) {
    }
    return true;
  }

  // how many of n items of a kind this player can still sell today (the daily amounts are money, not items)
  int canSell(Player p, Price pr, int n) {
    rollDay();
    if (pr.sell <= 0) return 0;
    long[] sold = soldToday.getOrDefault(p.getUniqueId(), new long[2]);
    long left = dailyLimit - sold[0];
    if (pr.dupe) left = Math.min(left, dupeLimit - sold[1]);
    if (left <= 0) return 0;
    return (int) Math.min(n, left / pr.sell);
  }

  private void noteSold(Player p, Price pr, long cents) {
    long[] sold = soldToday.computeIfAbsent(p.getUniqueId(), k -> new long[2]);
    sold[0] += cents;
    if (pr.dupe) sold[1] += cents;
    todayDirty = true;
  }

  private boolean todayDirty = false;

  private void rollDay() {
    LocalDate d = LocalDate.now();
    if (!d.equals(today)) {
      today = d;
      soldToday.clear();
      todayDirty = true;
    }
  }

  // what this player can still sell for today
  long leftToday(Player p) {
    rollDay();
    return Math.max(0, dailyLimit - soldToday.getOrDefault(p.getUniqueId(), new long[2])[0]);
  }

  // why the shop takes nothing more from this player today
  String enough(Player p, Price pr) {
    long[] sold = soldToday.getOrDefault(p.getUniqueId(), new long[2]);
    boolean dupe = pr != null && pr.dupe && sold[0] < dailyLimit;
    return "§7The shop has bought enough " + (dupe ? "of what farms and villagers make " : "") + "from you today (§f"
        + format(dupe ? dupeLimit : dailyLimit) + "§7) – it buys again tomorrow";
  }

  // sells the plain items of one kind from an inventory (or only the given slot), as many as today allows
  // → cents paid; -1 the shop does not take it, -2 enough for today
  long sell(Player p, Material m, int onlySlot) {
    Price pr = prices.get(m);
    if (!on || pr == null || pr.sell <= 0) return -1;
    PlayerInventory inv = p.getInventory();
    int n = 0;
    List<Integer> slots = new ArrayList<>();
    for (int i = 0; i < 36; i++) {
      if (onlySlot >= 0 && i != onlySlot) continue;
      ItemStack it = inv.getItem(i);
      if (it != null && it.getType() == m && plain(it)) {
        n += it.getAmount();
        slots.add(i);
      }
    }
    if (n == 0) return -1;
    int k = canSell(p, pr, n);
    if (k <= 0) return -2;
    long pay = pr.sell * k;
    // the items go first, then the money comes
    int take = k;
    for (int i : slots) {
      if (take <= 0) break;
      ItemStack it = inv.getItem(i);
      int a = it.getAmount();
      if (a <= take) {
        inv.setItem(i, null);
        take -= a;
      } else {
        it.setAmount(a - take);
        inv.setItem(i, it);
        take = 0;
      }
    }
    if (!add(p.getUniqueId(), pay)) {
      // the balance is full: everything back
      for (ItemStack left : inv.addItem(new ItemStack(m, k)).values()) p.getWorld().dropItemNaturally(p.getLocation(), left);
      return -1;
    }
    noteSold(p, pr, pay);
    log("sell", p, m.name() + " x" + k, pay);
    return pay;
  }

  // sells what a box holds (the shop's sell box) → what could not be sold goes back to the player
  void sellBox(Player p, ItemStack[] items) {
    long total = 0;
    int count = 0, kept = 0;
    boolean full = false;
    List<ItemStack> back = new ArrayList<>();
    Map<Material, Integer> plainCount = new EnumMap<>(Material.class);
    for (ItemStack it : items) {
      if (it == null || it.getType().isAir()) continue;
      Price pr = prices.get(it.getType());
      if (!on || pr == null || pr.sell <= 0 || !plain(it)) {
        back.add(it);
        kept += it.getAmount();
        continue;
      }
      plainCount.merge(it.getType(), it.getAmount(), Integer::sum);
    }
    Price last = null;
    for (Map.Entry<Material, Integer> e : plainCount.entrySet()) {
      Price pr = prices.get(e.getKey());
      int n = e.getValue(), k = canSell(p, pr, n);
      long v = pr.sell * k;
      if (k > 0 && add(p.getUniqueId(), v)) {
        noteSold(p, pr, v);
        total += v;
        count += k;
        log("sell", p, e.getKey().name() + " x" + k, v);
      } else {
        k = 0;
      }
      if (k < n) {
        full = true;
        last = pr;
        for (int left = n - k; left > 0; left -= e.getKey().getMaxStackSize())
          back.add(new ItemStack(e.getKey(), Math.min(left, e.getKey().getMaxStackSize())));
      }
    }
    for (ItemStack it : back) {
      for (ItemStack left : p.getInventory().addItem(it).values()) p.getWorld().dropItemNaturally(p.getLocation(), left);
    }
    if (count > 0) msg(p, "§7Sold §f" + count + " §7items for §a" + format(total));
    if (full) msg(p, enough(p, last));
    if (kept > 0) msg(p, "§7The shop does not take " + kept + " of them (only plain items, nothing named or damaged) – they are back in your inventory");
  }

  // ── Buying ──

  // room for n items of a kind in the player's inventory
  static int room(Player p, Material m) {
    int room = 0, max = m.getMaxStackSize();
    PlayerInventory inv = p.getInventory();
    for (int i = 0; i < 36; i++) {
      ItemStack it = inv.getItem(i);
      if (it == null || it.getType().isAir()) room += max;
      else if (it.getType() == m && plain(it)) room += Math.max(0, max - it.getAmount());
    }
    return room;
  }

  // → a message for the player
  String buy(Player p, Material m, int n) {
    Price pr = prices.get(m);
    if (!on || pr == null || pr.buy <= 0) return "§cThe shop does not sell that";
    if (n < 1) return "§cNothing to buy";
    if (room(p, m) < n) return "§cNot enough room in your inventory for " + n;
    long cost;
    try {
      cost = Math.multiplyExact(pr.buy, (long) n);
    } catch (ArithmeticException e) {
      return "§cThat is too much";
    }
    if (balance(p.getUniqueId()) < cost) return "§cYou need §f" + format(cost) + " §c– you have §f" + format(balance(p.getUniqueId()));
    // the money goes first, then the items come (there is room: checked above)
    if (!add(p.getUniqueId(), -cost)) return "§cThat did not work";
    Map<Integer, ItemStack> left = p.getInventory().addItem(new ItemStack(m, n));
    for (ItemStack it : left.values()) p.getWorld().dropItemNaturally(p.getLocation(), it);
    log("buy", p, m.name() + " x" + n, -cost);
    return "§7Bought §f" + n + " " + nice(m) + " §7for §c" + format(cost);
  }

  static String nice(Material m) {
    String[] w = m.name().toLowerCase(Locale.ROOT).split("_");
    StringBuilder sb = new StringBuilder();
    for (String s : w) sb.append(sb.length() > 0 ? " " : "").append(Character.toUpperCase(s.charAt(0))).append(s.substring(1));
    return sb.toString();
  }

  // ── Commands ──

  @Override
  public boolean onCommand(CommandSender s, Command cmd, String label, String[] a) {
    String c = cmd.getName();
    if (!on && !c.equals("eco")) {
      msg(s, "§7The economy is turned off on this server");
      return true;
    }
    switch (c) {
      case "money": {
        if (a.length >= 1) {
          OfflinePlayer o = known(a[0]);
          if (o == null) msg(s, "§cNobody called " + a[0] + " played here");
          else msg(s, "§f" + o.getName() + " §7has §a" + format(balance(o.getUniqueId())));
        } else if (s instanceof Player) {
          msg(s, "§7You have §a" + format(balance(((Player) s).getUniqueId())));
        }
        return true;
      }
      case "pay": {
        if (!(s instanceof Player)) return true;
        Player p = (Player) s;
        if (a.length != 2) {
          msg(s, "§7/pay <player> <amount>");
          return true;
        }
        OfflinePlayer to = known(a[0]);
        long cents = parse(a[1]);
        if (to == null) msg(s, "§cNobody called " + a[0] + " played here");
        else if (to.getUniqueId().equals(p.getUniqueId())) msg(s, "§cThat is you");
        else if (cents <= 0) msg(s, "§cNot an amount: " + a[1]);
        else if (tooFast(p)) msg(s, "§7One moment …");
        else if (balance(p.getUniqueId()) < cents) msg(s, "§cYou have §f" + format(balance(p.getUniqueId())));
        else if (balance(to.getUniqueId()) + cents > MAX) msg(s, "§c" + to.getName() + " cannot have more");
        else {
          add(p.getUniqueId(), -cents);
          add(to.getUniqueId(), cents);
          log("pay", p, "to " + to.getName(), -cents);
          log("pay", to, "from " + p.getName(), cents);
          msg(s, "§7Paid §a" + format(cents) + " §7to §f" + to.getName());
          if (to.getPlayer() != null) msg(to.getPlayer(), "§f" + p.getName() + " §7paid you §a" + format(cents));
        }
        return true;
      }
      case "baltop": {
        List<Map.Entry<UUID, Long>> top = new ArrayList<>(balances.entrySet());
        top.sort((x, y) -> Long.compare(y.getValue(), x.getValue()));
        msg(s, "§6§lRichest players");
        int i = 0;
        for (Map.Entry<UUID, Long> e : top) {
          if (++i > 10) break;
          OfflinePlayer o = Bukkit.getOfflinePlayer(e.getKey());
          msg(s, "§7" + i + ". §f" + (o.getName() == null ? "?" : o.getName()) + " §8· §a" + format(e.getValue()));
        }
        return true;
      }
      case "sell": {
        if (!(s instanceof Player)) return true;
        Player p = (Player) s;
        if (tooFast(p)) return true;
        if (a.length >= 1 && a[0].equalsIgnoreCase("all")) {
          long total = 0;
          Material stopped = null;
          for (Material m : itemsIn(p)) {
            long v = sell(p, m, -1);
            if (v > 0) total += v;
            if (v == -2 || v > 0 && Arrays.stream(p.getInventory().getStorageContents()).anyMatch(i -> i != null && i.getType() == m && plain(i))) stopped = m;
          }
          if (total > 0) msg(s, "§7Sold " + (stopped == null ? "everything the shop takes" : "what the shop takes today") + " for §a" + format(total));
          else if (stopped == null) msg(s, "§7Nothing the shop takes");
          if (stopped != null) msg(s, enough(p, prices.get(stopped)));
        } else {
          ItemStack hand = p.getInventory().getItemInMainHand();
          if (hand.getType().isAir()) {
            msg(s, "§7Hold what you want to sell – or /sell all");
            return true;
          }
          Material m = hand.getType();
          long v = sell(p, m, p.getInventory().getHeldItemSlot());
          if (v > 0) msg(s, "§7Sold for §a" + format(v));
          if (v == -2 || v > 0 && p.getInventory().getItemInMainHand().getType() == m) msg(s, enough(p, prices.get(m)));
          if (v == -1) msg(s, "§cThe shop does not take that (only plain items, nothing named or damaged)");
        }
        return true;
      }
      case "eco": {
        if (!s.isOp()) {
          msg(s, "§cOnly operators");
          return true;
        }
        if (a.length != 3) {
          msg(s, "§7/eco give|take|set <player> <amount>");
          return true;
        }
        OfflinePlayer o = known(a[1]);
        long cents = parse(a[2]);
        if (o == null || cents < 0) {
          msg(s, "§cNo such player, or not an amount");
          return true;
        }
        UUID id = o.getUniqueId();
        boolean ok = a[0].equalsIgnoreCase("give") ? add(id, cents) : a[0].equalsIgnoreCase("take") ? add(id, -Math.min(cents, balance(id)))
            : a[0].equalsIgnoreCase("set") && setTo(id, cents);
        if (ok) log("admin", o, a[0] + " by " + s.getName(), cents);
        msg(s, ok ? "§f" + o.getName() + " §7has §a" + format(balance(id)) : "§cThat did not work");
        return true;
      }
      default:
        return false;
    }
  }

  private boolean setTo(UUID id, long cents) {
    if (cents > MAX) return false;
    setBalance(id, cents);
    return true;
  }

  private static List<Material> itemsIn(Player p) {
    List<Material> out = new ArrayList<>();
    for (ItemStack it : p.getInventory().getStorageContents()) {
      if (it != null && !it.getType().isAir() && !out.contains(it.getType())) out.add(it.getType());
    }
    return out;
  }

  @Override
  public List<String> onTabComplete(CommandSender s, Command cmd, String label, String[] a) {
    List<String> out = new ArrayList<>();
    String c = cmd.getName();
    if ((c.equals("money") || c.equals("pay")) && a.length == 1 || c.equals("eco") && a.length == 2) {
      for (Player p : Bukkit.getOnlinePlayers()) if (p.getName().toLowerCase(Locale.ROOT).startsWith(a[a.length - 1].toLowerCase(Locale.ROOT))) out.add(p.getName());
    } else if (c.equals("sell") && a.length == 1) {
      out.add("hand");
      out.add("all");
    } else if (c.equals("eco") && a.length == 1) {
      out.add("give");
      out.add("take");
      out.add("set");
    }
    return out;
  }

  static OfflinePlayer known(String name) {
    Player online = Bukkit.getPlayerExact(name);
    if (online != null) return online;
    OfflinePlayer o = Bukkit.getOfflinePlayerIfCached(name);
    return o != null && o.hasPlayedBefore() ? o : null;
  }

  static void msg(CommandSender s, String legacy) {
    s.sendMessage(LEGACY.deserialize("§8[§dShop§8] " + legacy));
  }

  // ── Files ──

  private void load() {
    loadToday();
    Path f = dir.resolve("balances.json");
    if (!Files.exists(f)) return;
    try {
      JsonObject o = gson.fromJson(new String(Files.readAllBytes(f), StandardCharsets.UTF_8), JsonObject.class);
      for (Map.Entry<String, JsonElement> e : o.entrySet()) {
        try {
          balances.put(UUID.fromString(e.getKey()), Math.max(0, Math.min(MAX, e.getValue().getAsLong())));
        } catch (RuntimeException ignored) {
        }
      }
    } catch (Exception e) {
      plugin.getLogger().warning("economy/balances.json could not be read – it is kept, nothing is overwritten: " + e);
      balancesBroken = true;
    }
  }

  private boolean balancesBroken = false;

  // what each player sold today – kept over a restart, so restarting does not open the daily amounts again
  private void loadToday() {
    Path f = dir.resolve("today.json");
    if (!Files.exists(f)) return;
    try {
      JsonObject o = gson.fromJson(new String(Files.readAllBytes(f), StandardCharsets.UTF_8), JsonObject.class);
      if (!today.toString().equals(str(o, "day", ""))) return;
      JsonObject ps = o.getAsJsonObject("players");
      for (Map.Entry<String, JsonElement> e : ps.entrySet()) {
        try {
          JsonArray a = e.getValue().getAsJsonArray();
          soldToday.put(UUID.fromString(e.getKey()), new long[] {a.get(0).getAsLong(), a.get(1).getAsLong()});
        } catch (RuntimeException ignored) {
        }
      }
    } catch (Exception ignored) {
    }
  }

  private void saveToday(boolean now) {
    if (!todayDirty) return;
    todayDirty = false;
    JsonObject o = new JsonObject();
    o.addProperty("day", today.toString());
    JsonObject ps = new JsonObject();
    for (Map.Entry<UUID, long[]> e : soldToday.entrySet()) {
      JsonArray a = new JsonArray();
      a.add(e.getValue()[0]);
      a.add(e.getValue()[1]);
      ps.add(e.getKey().toString(), a);
    }
    o.add("players", ps);
    String text = gson.toJson(o);
    Runnable w = () -> write("today.json", text);
    if (now) w.run();
    else Bukkit.getScheduler().runTaskAsynchronously(plugin, w);
  }

  private void save(boolean now) {
    saveToday(now);
    if (!dirty || balancesBroken) return;
    dirty = false;
    JsonObject o = new JsonObject();
    for (Map.Entry<UUID, Long> e : balances.entrySet()) o.addProperty(e.getKey().toString(), e.getValue());
    String text = gson.toJson(o);
    Runnable w = () -> write("balances.json", text);
    if (now) w.run();
    else Bukkit.getScheduler().runTaskAsynchronously(plugin, w);
  }

  private synchronized void write(String name, String text) {
    try {
      Path tmp = dir.resolve(name + ".part");
      Files.write(tmp, text.getBytes(StandardCharsets.UTF_8));
      Files.move(tmp, dir.resolve(name), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    } catch (IOException ignored) {
    }
  }

  // every 30 seconds: save, read prices that changed, give new players their start money
  private void tick() {
    rollDay();
    readPrices();
    if (on) {
      for (Player p : Bukkit.getOnlinePlayers()) {
        if (!balances.containsKey(p.getUniqueId())) setBalance(p.getUniqueId(), start);
      }
    }
    save(false);
  }

  void readPrices() {
    Path f = dir.resolve("prices.tsv");
    long stamp;
    try {
      stamp = Files.getLastModifiedTime(f).toMillis() ^ Files.size(f);
    } catch (IOException e) {
      return;
    }
    if (stamp == pricesStamp) return;
    pricesStamp = stamp;
    prices.clear();
    books.clear();
    byCategory.clear();
    try {
      for (String line : Files.readAllLines(f, StandardCharsets.UTF_8)) {
        if (line.isEmpty() || line.startsWith("#")) continue;
        String[] p = line.split("\t");
        if (p.length < 4) continue;
        if (p[0].startsWith("ENCHANTED_BOOK@")) {
          Price b = book(p);
          if (b != null) {
            books.add(b);
            byCategory.computeIfAbsent(p[1], k -> new ArrayList<>()).add(b);
          }
          continue;
        }
        Material m = Material.matchMaterial(p[0]);
        if (m == null || !m.isItem()) continue;
        long buy = Long.parseLong(p[2]), sell = Long.parseLong(p[3]);
        // never sell for more than it costs – a buy-and-sell loop would make money
        if (buy > 0 && sell > buy) sell = buy;
        Price pr = new Price(m, p[1], Math.max(0, buy), Math.max(0, sell), p.length > 4 && p[4].contains("dupe"));
        prices.put(m, pr);
        byCategory.computeIfAbsent(p[1], k -> new ArrayList<>()).add(pr);
      }
    } catch (IOException | RuntimeException e) {
      plugin.getLogger().warning("economy/prices.tsv: " + e);
    }
  }

  // ENCHANTED_BOOK@sharpness:5 (or @namespace:name:level) → the book's price, or null
  private static Price book(String[] p) {
    String id = p[0].substring("ENCHANTED_BOOK@".length());
    int cut = id.lastIndexOf(':');
    if (cut <= 0) return null;
    int level;
    try {
      level = Integer.parseInt(id.substring(cut + 1));
    } catch (NumberFormatException e) {
      return null;
    }
    String name = id.substring(0, cut);
    org.bukkit.NamespacedKey key = name.contains(":") ? org.bukkit.NamespacedKey.fromString(name) : org.bukkit.NamespacedKey.minecraft(name);
    org.bukkit.enchantments.Enchantment en = key == null ? null : org.bukkit.Registry.ENCHANTMENT.get(key);
    if (en == null || level < 1 || level > Math.max(en.getMaxLevel(), 10)) return null;
    long buy = Math.max(0, Long.parseLong(p[2]));
    return buy > 0 ? new Price(Material.ENCHANTED_BOOK, p[1], buy, 0, false, en, level) : null;
  }

  ItemStack bookItem(Price pr) {
    ItemStack it = new ItemStack(Material.ENCHANTED_BOOK);
    org.bukkit.inventory.meta.EnchantmentStorageMeta m = (org.bukkit.inventory.meta.EnchantmentStorageMeta) it.getItemMeta();
    m.addStoredEnchant(pr.enchant, pr.level, true);
    it.setItemMeta(m);
    return it;
  }

  // a book from the shop (the shop does not buy books back) → a message for the player
  String buyBook(Player p, Price pr) {
    if (!on || pr == null || pr.enchant == null || pr.buy <= 0) return "§cThe shop does not sell that";
    if (p.getInventory().firstEmpty() < 0) return "§cNo room in your inventory";
    if (balance(p.getUniqueId()) < pr.buy) return "§cYou need §f" + format(pr.buy) + " §c– you have §f" + format(balance(p.getUniqueId()));
    if (!add(p.getUniqueId(), -pr.buy)) return "§cThat did not work";
    p.getInventory().addItem(bookItem(pr));
    log("buy", p, "ENCHANTED_BOOK@" + pr.enchant.getKey().getKey() + ":" + pr.level + " x1", -pr.buy);
    return "§7Bought a book for §c" + format(pr.buy);
  }

  // every item and every recipe, for the panel's price builder (lib/mc/web/economy.py)
  void exportItems() {
    JsonObject out = new JsonObject();
    out.addProperty("version", Bukkit.getMinecraftVersion());
    JsonArray items = new JsonArray();
    for (Material m : Material.values()) {
      if (!m.isItem() || m.isAir() || m.name().startsWith("LEGACY_")) continue;
      JsonObject o = new JsonObject();
      o.addProperty("id", m.name());
      o.addProperty("stack", m.getMaxStackSize());
      o.addProperty("block", m.isBlock());
      o.addProperty("food", m.isEdible());
      items.add(o);
    }
    out.add("items", items);
    JsonArray recipes = new JsonArray();
    Iterator<Recipe> it = Bukkit.recipeIterator();
    while (it.hasNext()) {
      Recipe r;
      try {
        r = it.next();
      } catch (RuntimeException e) {
        continue;
      }
      JsonObject o = recipe(r);
      if (o != null) recipes.add(o);
    }
    out.add("recipes", recipes);
    // the enchantments, for the books: how high they go, how rare the game makes them
    JsonArray ench = new JsonArray();
    try {
      for (org.bukkit.enchantments.Enchantment en : org.bukkit.Registry.ENCHANTMENT) {
        JsonObject o = new JsonObject();
        o.addProperty("key", en.getKey().toString());
        o.addProperty("max", en.getMaxLevel());
        o.addProperty("treasure", en.isTreasure());
        o.addProperty("curse", en.isCursed());
        o.addProperty("weight", en.getWeight());
        ench.add(o);
      }
    } catch (Throwable ignored) {
    }
    out.add("enchantments", ench);
    String text = gson.toJson(out);
    Bukkit.getScheduler().runTaskAsynchronously(plugin, () -> write("items.json", text));
  }

  private static JsonObject recipe(Recipe r) {
    ItemStack res = r.getResult();
    if (res == null || res.getType().isAir()) return null;
    JsonObject o = new JsonObject();
    o.addProperty("result", res.getType().name());
    o.addProperty("count", res.getAmount());
    JsonArray in = new JsonArray();
    if (r instanceof ShapedRecipe) {
      ShapedRecipe s = (ShapedRecipe) r;
      Map<Character, RecipeChoice> map = s.getChoiceMap();
      for (String row : s.getShape()) {
        for (char ch : row.toCharArray()) {
          RecipeChoice c = map.get(ch);
          if (c != null) in.add(choice(c));
        }
      }
      o.addProperty("type", "craft");
    } else if (r instanceof ShapelessRecipe) {
      for (RecipeChoice c : ((ShapelessRecipe) r).getChoiceList()) in.add(choice(c));
      o.addProperty("type", "craft");
    } else if (r instanceof CookingRecipe) {
      in.add(choice(((CookingRecipe<?>) r).getInputChoice()));
      o.addProperty("type", "smelt");
    } else if (r instanceof StonecuttingRecipe) {
      in.add(choice(((StonecuttingRecipe) r).getInputChoice()));
      o.addProperty("type", "cut");
    } else {
      return null;
    }
    o.add("inputs", in);
    return o;
  }

  // one ingredient: the items that may stand in for it
  private static JsonArray choice(RecipeChoice c) {
    JsonArray a = new JsonArray();
    if (c instanceof RecipeChoice.MaterialChoice) {
      for (Material m : ((RecipeChoice.MaterialChoice) c).getChoices()) a.add(m.name());
    } else if (c instanceof RecipeChoice.ExactChoice) {
      for (ItemStack i : ((RecipeChoice.ExactChoice) c).getChoices()) a.add(i.getType().name());
    }
    return a;
  }

  // ── Vault: other plugins (and PlaceholderAPI's vault placeholders) see this money ──

  private void hookVault() {
    if (Bukkit.getPluginManager().getPlugin("Vault") == null) return;
    try {
      Class<?> eco = Class.forName("net.milkbowl.vault.economy.Economy");
      Class<?> respCls = Class.forName("net.milkbowl.vault.economy.EconomyResponse");
      Class<?> typeCls = Class.forName("net.milkbowl.vault.economy.EconomyResponse$ResponseType");
      Constructor<?> resp = respCls.getConstructor(double.class, double.class, typeCls, String.class);
      Object ok = typeCls.getField("SUCCESS").get(null), fail = typeCls.getField("FAILURE").get(null);
      Object notImpl = typeCls.getField("NOT_IMPLEMENTED").get(null);
      InvocationHandler h = (proxy, m, args) -> vaultCall(m, args, resp, ok, fail, notImpl);
      vault = Proxy.newProxyInstance(eco.getClassLoader(), new Class<?>[] {eco}, h);
      registerVault(eco, vault);
      plugin.getLogger().info("Vault: other plugins use the Lotus economy");
    } catch (Throwable e) {
      vault = null;
      plugin.getLogger().warning("Vault: the Lotus economy could not be offered: " + e);
    }
  }

  @SuppressWarnings({"unchecked", "rawtypes"})
  private void registerVault(Class eco, Object provider) {
    Bukkit.getServicesManager().register(eco, provider, plugin, ServicePriority.High);
  }

  private void unhookVault() {
    if (vault == null) return;
    try {
      Bukkit.getServicesManager().unregister(vault);
    } catch (Throwable ignored) {
    }
    vault = null;
  }

  private Object vaultCall(Method m, Object[] a, Constructor<?> resp, Object ok, Object fail, Object notImpl) throws Exception {
    String n = m.getName();
    switch (n) {
      case "isEnabled": return on;
      case "getName": return "Lotus";
      case "hasBankSupport": return false;
      case "fractionalDigits": return decimals ? 2 : 0;
      case "format": return format(Math.round(((Number) a[0]).doubleValue() * 100));
      case "currencyNamePlural": case "currencyNameSingular": return currency;
      case "hasAccount": case "createPlayerAccount": return true;
      case "getBalance": return balance(player(a[0]).getUniqueId()) / 100.0;
      case "has": return balance(player(a[0]).getUniqueId()) >= cents(a[a.length - 1]);
      case "withdrawPlayer": case "depositPlayer": {
        UUID id = player(a[0]).getUniqueId();
        long c = cents(a[a.length - 1]);
        if (c < 0) return resp.newInstance(0.0, balance(id) / 100.0, fail, "Cannot use a negative amount");
        boolean done = Bukkit.isPrimaryThread() && add(id, n.equals("withdrawPlayer") ? -c : c);
        if (!Bukkit.isPrimaryThread()) {
          // another plugin from another thread: done on the server thread, in order
          final long cc = n.equals("withdrawPlayer") ? -c : c;
          if (n.equals("withdrawPlayer") && balance(id) < c) return resp.newInstance(0.0, balance(id) / 100.0, fail, "Insufficient funds");
          Bukkit.getScheduler().runTask(plugin, () -> add(id, cc));
          done = true;
        }
        if (done) log("vault", player(a[0]), n, n.equals("withdrawPlayer") ? -c : c);
        return resp.newInstance(c / 100.0, balance(id) / 100.0, done ? ok : fail, done ? null : "Insufficient funds");
      }
      case "getBanks": return new ArrayList<String>();
      default:
        if (m.getReturnType() == boolean.class) return false;
        if (m.getReturnType().getSimpleName().equals("EconomyResponse")) return resp.newInstance(0.0, 0.0, notImpl, "Lotus has no banks");
        if (m.getReturnType() == double.class) return 0.0;
        return null;
    }
  }

  @SuppressWarnings("deprecation")
  private static OfflinePlayer player(Object o) {
    return o instanceof OfflinePlayer ? (OfflinePlayer) o : Bukkit.getOfflinePlayer(String.valueOf(o));
  }

  private static long cents(Object o) {
    double d = ((Number) o).doubleValue();
    if (Double.isNaN(d) || Double.isInfinite(d)) return -1;
    return Math.round(d * 100);
  }

  private static String str(JsonObject o, String k, String d) {
    JsonElement e = o.get(k);
    return e == null || e.isJsonNull() ? d : e.getAsString();
  }
}
