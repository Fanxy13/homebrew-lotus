// lotus – the shop of the Lotus economy: /shop opens a chest menu with the categories (sorted the way the panel
// sorted the items: building, colored, decoration, nature, redstone, food, tools, ores, mob drops …), each a list
// of items with their price. Left click buys one, shift-click a stack, right click sells all of that item from the
// inventory. The sell box takes whatever is put into it and sells it when it is closed; what the shop does not take
// comes back. Every click in a menu is cancelled before anything happens, so no item can be taken out of it.
package lotus.bridge;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import net.kyori.adventure.text.Component;
import org.bukkit.Bukkit;
import org.bukkit.Material;
import org.bukkit.entity.Player;
import org.bukkit.event.EventHandler;
import org.bukkit.event.EventPriority;
import org.bukkit.event.Listener;
import org.bukkit.event.inventory.ClickType;
import org.bukkit.event.inventory.InventoryClickEvent;
import org.bukkit.event.inventory.InventoryCloseEvent;
import org.bukkit.event.inventory.InventoryDragEvent;
import org.bukkit.inventory.Inventory;
import org.bukkit.inventory.InventoryHolder;
import org.bukkit.inventory.ItemFlag;
import org.bukkit.inventory.ItemStack;
import org.bukkit.inventory.meta.ItemMeta;
import org.bukkit.plugin.java.JavaPlugin;

final class Shop implements Listener {
  // the categories in their order: id, name, icon
  private static final String[][] CATS = {
      {"building", "Building blocks", "BRICKS"}, {"colored", "Colored blocks", "PINK_WOOL"}, {"decoration", "Decoration", "FLOWER_POT"},
      {"nature", "Nature", "OAK_SAPLING"}, {"redstone", "Redstone", "REDSTONE"}, {"transport", "Transport", "MINECART"},
      {"food", "Food and farming", "BREAD"}, {"tools", "Tools and combat", "IRON_PICKAXE"}, {"ores", "Ores and materials", "DIAMOND"},
      {"mobs", "Mob drops and brewing", "BONE"}, {"nether", "Nether and End", "NETHERRACK"}, {"utility", "Workstations and storage", "CRAFTING_TABLE"},
      {"books", "Enchanted books", "ENCHANTED_BOOK"}, {"misc", "Everything else", "CHEST"},
  };

  static final class Menu implements InventoryHolder {
    final String kind;     // "main", "cat", "sell"
    final String cat;
    final int page;
    final List<Economy.Price> shown = new ArrayList<>();   // what a category page shows, slot by slot
    Inventory inv;

    Menu(String kind, String cat, int page) {
      this.kind = kind;
      this.cat = cat;
      this.page = page;
    }

    @Override
    public Inventory getInventory() {
      return inv;
    }
  }

  private final JavaPlugin plugin;
  private final Economy eco;

  Shop(JavaPlugin plugin, Economy eco) {
    this.plugin = plugin;
    this.eco = eco;
  }

  void start() {
    Bukkit.getPluginManager().registerEvents(this, plugin);
  }

  // with the economy: /shop (registered then, see Economy.Cmd)
  void commands() {
    Economy.Cmd.add(plugin, "shop", "The shop", "/shop", java.util.List.of(), new org.bukkit.command.TabExecutor() {
      @Override
      public boolean onCommand(org.bukkit.command.CommandSender s, org.bukkit.command.Command c, String l, String[] a) {
        if (!(s instanceof Player)) return true;
        if (!eco.on) {
          Economy.msg(s, "§7The economy is turned off on this server");
          return true;
        }
        open((Player) s);
        return true;
      }

      @Override
      public java.util.List<String> onTabComplete(org.bukkit.command.CommandSender s, org.bukkit.command.Command c, String l, String[] a) {
        return new ArrayList<>();
      }
    });
  }

  // the server stops: open menus close first, so a sell box gives its items back (or sells them)
  void closeAll() {
    for (Player p : Bukkit.getOnlinePlayers()) {
      if (p.getOpenInventory().getTopInventory().getHolder() instanceof Menu) p.closeInventory();
    }
  }

  void open(Player p) {
    eco.readPrices();
    Menu m = new Menu("main", null, 0);
    Inventory inv = Bukkit.createInventory(m, 54, Economy.LEGACY.deserialize("§8Shop"));
    m.inv = inv;
    inv.setItem(4, balanceItem(p));
    // the categories in rows 3 to 5, columns 2 to 8
    int k = 0;
    for (String[] c : CATS) {
      List<Economy.Price> list = eco.byCategory.get(c[0]);
      if (list == null || list.isEmpty() || k >= 21) continue;
      int slot = (2 + k / 7) * 9 + 1 + k % 7;
      k++;
      Material icon = Material.matchMaterial(c[2]);
      inv.setItem(slot, item(icon == null ? Material.CHEST : icon, "§f§l" + c[1], "§7" + list.size() + " items", "§8Click to open"));
    }
    if (k == 0) inv.setItem(31, item(Material.CLOCK, "§fThe shop is getting its prices", "§7The web panel makes them from the server's", "§7items and recipes – open it again in a moment"));
    inv.setItem(49, item(Material.HOPPER, "§a§lSell box", "§7Put items in and close it –", "§7they are sold, the rest comes back"));
    fill(inv, Material.BLACK_STAINED_GLASS_PANE, 45, 54);
    p.openInventory(inv);
  }

  private void openCategory(Player p, String cat, int page) {
    List<Economy.Price> list = new ArrayList<>(eco.byCategory.getOrDefault(cat, new ArrayList<>()));
    list.sort(Comparator.comparing((Economy.Price x) -> x.enchant != null ? x.enchant.getKey().getKey() : x.item.name()).thenComparingInt(x -> x.level));
    int pages = Math.max(1, (list.size() + 44) / 45);
    page = Math.max(0, Math.min(pages - 1, page));
    Menu m = new Menu("cat", cat, page);
    Inventory inv = Bukkit.createInventory(m, 54, Economy.LEGACY.deserialize("§8" + catName(cat) + (pages > 1 ? " §7" + (page + 1) + "/" + pages : "")));
    m.inv = inv;
    for (int i = 0; i < 45 && page * 45 + i < list.size(); i++) {
      Economy.Price pr = list.get(page * 45 + i);
      m.shown.add(pr);
      if (pr.enchant != null) {
        // the book itself, so its tooltip names the enchantment
        ItemStack b = eco.bookItem(pr);
        ItemMeta bm = b.getItemMeta();
        List<net.kyori.adventure.text.Component> bl = new ArrayList<>();
        bl.add(Economy.LEGACY.deserialize("§r§7Buy §f" + eco.format(pr.buy) + " §8· click"));
        bm.lore(bl);
        b.setItemMeta(bm);
        inv.setItem(i, b);
        continue;
      }
      List<String> lore = new ArrayList<>();
      if (pr.buy > 0) lore.add("§7Buy §f" + eco.format(pr.buy) + " §8· left click, shift: " + pr.item.getMaxStackSize());
      if (pr.sell > 0) lore.add("§7Sell §f" + eco.format(pr.sell) + " §8· right click sells all you carry");
      if (pr.dupe && pr.sell > 0) lore.add("§8Dupers or villagers make it without end – less money for it");
      inv.setItem(i, item(pr.item, null, lore.toArray(new String[0])));
    }
    fill(inv, Material.BLACK_STAINED_GLASS_PANE, 45, 54);
    inv.setItem(45, item(Material.ARROW, "§fBack"));
    if (page > 0) inv.setItem(48, item(Material.PAPER, "§fPrevious page"));
    inv.setItem(49, balanceItem(p));
    if (page < pages - 1) inv.setItem(50, item(Material.PAPER, "§fNext page"));
    inv.setItem(53, item(Material.HOPPER, "§a§lSell box"));
    p.openInventory(inv);
  }

  private void openSellBox(Player p) {
    Menu m = new Menu("sell", null, 0);
    Inventory inv = Bukkit.createInventory(m, 36, Economy.LEGACY.deserialize("§8Sell box – close it to sell"));
    m.inv = inv;
    p.openInventory(inv);
  }

  // ── Clicks ──

  @EventHandler(priority = EventPriority.LOWEST)
  public void onClick(InventoryClickEvent e) {
    if (!(e.getView().getTopInventory().getHolder() instanceof Menu)) return;
    Menu m = (Menu) e.getView().getTopInventory().getHolder();
    if (!(e.getWhoClicked() instanceof Player)) {
      e.setCancelled(true);
      return;
    }
    Player p = (Player) e.getWhoClicked();
    // the sell box: items may be moved in and out freely – they are only counted when it closes
    if (m.kind.equals("sell")) return;
    e.setCancelled(true);
    if (e.getRawSlot() < 0 || e.getRawSlot() >= e.getView().getTopInventory().getSize()) return;
    int slot = e.getRawSlot();
    ClickType click = e.getClick();
    if (m.kind.equals("main")) {
      if (slot == 49) {
        Bukkit.getScheduler().runTask(plugin, () -> openSellBox(p));
        return;
      }
      ItemStack it = e.getCurrentItem();
      if (it == null || it.getType().isAir() || slot < 18 || slot >= 45) return;
      String cat = catOfIcon(it.getType());
      if (cat != null) Bukkit.getScheduler().runTask(plugin, () -> openCategory(p, cat, 0));
      return;
    }
    // a category
    if (slot == 45) {
      Bukkit.getScheduler().runTask(plugin, () -> open(p));
      return;
    }
    if (slot == 48 || slot == 50) {
      int to = m.page + (slot == 50 ? 1 : -1);
      Bukkit.getScheduler().runTask(plugin, () -> openCategory(p, m.cat, to));
      return;
    }
    if (slot == 53) {
      Bukkit.getScheduler().runTask(plugin, () -> openSellBox(p));
      return;
    }
    if (slot >= 45) return;
    ItemStack it = e.getCurrentItem();
    if (it == null || it.getType().isAir()) return;
    if (eco.tooFast(p)) return;
    Economy.Price shownPrice = slot < m.shown.size() ? m.shown.get(slot) : null;
    if (shownPrice != null && shownPrice.enchant != null) {
      if (click == ClickType.LEFT || click == ClickType.SHIFT_LEFT) Economy.msg(p, eco.buyBook(p, shownPrice));
      else Economy.msg(p, "§7The shop sells books, it does not buy them");
      e.getView().getTopInventory().setItem(49, balanceItem(p));
      return;
    }
    Material mat = it.getType();
    if (click == ClickType.LEFT || click == ClickType.SHIFT_LEFT) {
      int n = click == ClickType.SHIFT_LEFT ? mat.getMaxStackSize() : 1;
      Economy.msg(p, eco.buy(p, mat, n));
    } else if (click == ClickType.RIGHT || click == ClickType.SHIFT_RIGHT) {
      long v = eco.sell(p, mat, -1);
      if (v > 0) Economy.msg(p, "§7Sold for §a" + eco.format(v));
      else if (v == -2) Economy.msg(p, eco.enough(p, eco.prices.get(mat)));
      else Economy.msg(p, "§cYou carry none of it (only plain items, nothing named or damaged)");
    }
    e.getView().getTopInventory().setItem(49, balanceItem(p));
  }

  @EventHandler(priority = EventPriority.LOWEST)
  public void onDrag(InventoryDragEvent e) {
    if (!(e.getView().getTopInventory().getHolder() instanceof Menu)) return;
    Menu m = (Menu) e.getView().getTopInventory().getHolder();
    if (!m.kind.equals("sell")) e.setCancelled(true);
  }

  @EventHandler
  public void onClose(InventoryCloseEvent e) {
    if (!(e.getInventory().getHolder() instanceof Menu) || !(e.getPlayer() instanceof Player)) return;
    Menu m = (Menu) e.getInventory().getHolder();
    if (!m.kind.equals("sell")) return;
    // the items leave the box first – then they are sold or given back, once
    ItemStack[] items = e.getInventory().getContents().clone();
    e.getInventory().clear();
    eco.sellBox((Player) e.getPlayer(), items);
  }

  // ── Little helpers ──

  private ItemStack balanceItem(Player p) {
    return item(Material.SUNFLOWER, "§6§l" + eco.format(eco.balance(p.getUniqueId())), "§7Your money",
        "§8You can still sell for §7" + eco.format(eco.leftToday(p)) + " §8today");
  }

  static ItemStack item(Material m, String name, String... lore) {
    ItemStack it = new ItemStack(m);
    ItemMeta meta = it.getItemMeta();
    if (meta != null) {
      if (name != null) meta.displayName(Economy.LEGACY.deserialize("§r" + name));
      List<Component> l = new ArrayList<>();
      for (String s : lore) l.add(Economy.LEGACY.deserialize("§r" + s));
      if (!l.isEmpty()) meta.lore(l);
      meta.addItemFlags(ItemFlag.values());
      it.setItemMeta(meta);
    }
    return it;
  }

  private static void fill(Inventory inv, Material m, int from, int to) {
    for (int i = from; i < to; i++) if (inv.getItem(i) == null) inv.setItem(i, item(m, " "));
  }

  private static String catName(String id) {
    for (String[] c : CATS) if (c[0].equals(id)) return c[1];
    return id;
  }

  private static String catOfIcon(Material m) {
    for (String[] c : CATS) if (c[2].equals(m.name())) return c[0];
    return null;
  }

  static List<String> categoryIds() {
    List<String> out = new ArrayList<>();
    for (String[] c : CATS) out.add(c[0]);
    return out;
  }
}
