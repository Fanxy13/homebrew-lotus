# lotus.txt – a Minecraft server in one text file

Every Minecraft server that Lotus runs has a file called **`lotus.txt`** in its folder (`~/Minecraft/<server>/lotus.txt`).
It holds every setting of the server and of the web panel (`/mc web`): the game, the look in the server list, the
leaderboard, restarts, announcements and the dashboard. Change it in the panel or in any text editor – the panel
picks up what you write within two seconds, and what the panel changes is written back into the file.

A **preset** is the same kind of file. The setup of the web panel offers the presets in
[`presets/`](presets) and every `.txt` file you put into `~/Minecraft/presets/`; it also takes a preset file you
load with *Load a preset file*. Share a preset by sharing its `.txt`.

## The format

```ini
# a note – Lotus does not read it
[world]
difficulty = hard        # a note after a value
max-players = 20
```

- `[section]` starts a group of settings. A setting is `key = value`, one per line.
- `#` starts a note: at the start of a line, or after a value with a space before it. A color like `#ff8ab4` is
  never a note; to write a `#` that is not a color, write `\#`.
- Upper and lower case of keys do not matter. Lines Lotus does not know are kept, and the panel's *lotus.txt* page
  lists them, so a typing mistake does not go unnoticed.
- On and off: `on`/`off`, `yes`/`no` and `true`/`false` all work.
- Some keys repeat on purpose (`line` in `[leaderboard]`, `message` in `[announcements]`); their order counts.
- In a preset, every section and key is optional – what is missing keeps Lotus' default.

## [preset] – only in preset files

| Key | What it is |
|---|---|
| `name` | The name the setup shows |
| `about` | One sentence about it |
| `icon` | `friends`, `creative`, `hardcore`, `pvp`, `peaceful`, `grass` … |

## [server]

| Key | Value | |
|---|---|---|
| `name` | Any text | The name in the panel |
| `type` | `paper`, `vanilla`, `fabric` | Only when the server is made. Paper runs plugins, Fabric mods |
| `version` | `1.21.4` … | Only when the server is made; empty = the newest |
| `memory` | `4G`, `6G`, `3072M` | The memory Java may use, from the next start |
| `port` | `25565` | The port friends connect to |
| `address` | `play.example.com` | The address you give friends (shown on the dashboard and the leaderboard) |

## [world] – the game (server.properties)

These keys are kept in step with the server's own `server.properties`: whichever file was changed last wins.

| Key | Values | server.properties |
|---|---|---|
| `gamemode` | `survival` `creative` `adventure` `spectator` | gamemode |
| `difficulty` | `peaceful` `easy` `normal` `hard` | difficulty |
| `hardcore` | on / off | hardcore |
| `pvp` | on / off | pvp |
| `max-players` | 1–500 | max-players |
| `view-distance` | 3–32 | view-distance |
| `simulation-distance` | 3–32 | simulation-distance |
| `spawn-protection` | 0–64 | spawn-protection |
| `whitelist` | on / off | white-list, enforce-whitelist |
| `online-mode` | on / off | online-mode |
| `allow-flight` | on / off | allow-flight |
| `command-blocks` | on / off | enable-command-block |
| `nether` | on / off | allow-nether |
| `structures` | on / off | generate-structures |
| `force-gamemode` | on / off | force-gamemode |
| `idle-kick` | minutes, 0 = never | player-idle-timeout |
| `seed` | any text | level-seed (a new world only) |
| `world-type` | `normal` `flat` `large_biomes` `amplified` | level-type (a new world only) |
| `world-name` | `world` | level-name |

## [look] – the server list

| Key | |
|---|---|
| `motd` | The first line under the server's name |
| `motd2` | The second line |

The icon is the file `server-icon.png` in the server's folder (64 × 64); the panel's *Look* page makes it from any
picture.

### Colors and styles

Every text Lotus shows in Minecraft – the description, the leaderboard, announcements – understands these:

| You write | You get |
|---|---|
| `&a` `&c` `&6` … | The 16 Minecraft colors (`&0`–`&9`, `&a`–`&f`) |
| `&l` `&o` `&n` `&m` `&k` | **bold**, *italic*, underlined, struck through, changing letters – `&r` ends them |
| `&#ff8ab4` | Any color |
| `<#ff8ab4>text</#ff8ab4>`, `<red>text</red>` | A color for a part |
| `<gradient:#ff8ab4:#ffd27a>text</gradient>` | A gradient – two or more colors |
| `<rainbow>text</rainbow>` | All colors |
| `<b>` `<i>` `<u>` `<s>` `<obf>` … `</b>` | The styles for a part |
| `\&` `\<` | The characters themselves |

As in Minecraft, a color code ends the styles before it: `&l&a` is green, not bold – write `&a&l`.
Gradients and any color need Paper with the Lotus plugin in the server list; Vanilla shows the nearest of the 16
colors there. Titles and the leaderboard show every color on every server type that has them.

## [players]

| Key | |
|---|---|
| `whitelist` | Names, separated by commas |
| `ops` | Operators – they may use every command |
| `banned` | Banned players |

The panel keeps these lists up to date with the server. Add or remove a name here and Lotus does the same on the
server: by command while it runs, in `whitelist.json`, `ops.json` and `banned-players.json` while it is stopped.

## [plugins]

| Key | |
|---|---|
| `install` | Projects from [Modrinth](https://modrinth.com) by the name in their address – `luckperms`, `chunky` … |

Lotus downloads them (checked against Modrinth's SHA-512), with what they need, for the server's version and type
(plugins for Paper, mods for Fabric), and installs them with the next start. Then the line is emptied. Removing a
name does not remove a plugin – the panel's *Plugins* page does that.

`geyser` is special: it brings [Geyser](https://geysermc.org) and Floodgate from GeyserMC's own download server
(checked against its SHA-256), so players on phones, tablets, consoles and Windows (Bedrock) join too, without a
Java account. They connect on UDP port 19132 – from outside your network, forward that port on your router. Their
names start with a dot (`.Steve`), also on the whitelist.

## [leaderboard] – the board at the side of the screen

| Key | |
|---|---|
| `show` | on / off |
| `title` | The title, with colors; empty = the server's name |
| `colors` | Two colors for the headings and numbers: `#ff8ab4 #ffd27a` |
| `line` | One line of the board – repeat it, top to bottom (at most 15) |

The lines:

| `line =` | Shows |
|---|---|
| `top kills 3` | The 3 players with the most kills (1–10) |
| `top kills,playtime,money 5` | Top lists that take turns, every 8 seconds (up to six numbers) |
| `top kills 3 \| Best fighters` | A top list with a heading of its own |
| `mine playtime` | Each player's own number – `mine money \| Wallet` with a label of its own |
| `text &7Have fun!` | Any text – with `{player}`, `{online}`, `{max}`, `{ping}`, `{world}`, `{money}` filled in |
| `space` | An empty line |
| `online` | Players online, like 3/20 |
| `countdown` | A planned restart, counting down (hidden when none is planned) |
| `address` | The address of `[server] address` |

The numbers: `kills`, `deaths`, `mobkills`, `playtime`, `money` (Lotus' economy, or any other through Vault),
`mined`, `jumps`, `walked`, `fish`, `damage`, `kd` (kills per death), `level`, `trades`, `diamonds`. They come from
Minecraft's own statistics, so they also count for players who are offline. Money shows in the server's own
currency (`1’250 ⛃`). The board shows in the game on Paper servers – the Lotus plugin draws it.

**PlaceholderAPI** works both ways when it is on the server: its `%placeholders%` are filled in on text lines, and
other plugins (scoreboards, tab lists, holograms, chat) can show Lotus' numbers – `%lotus_balance%`,
`%lotus_currency%`, `%lotus_stat_<number>%`, `%lotus_rank_<number>%`, `%lotus_top_<number>_<1–10>_name%`,
`%lotus_top_<number>_<1–10>_value%`, `%lotus_online%`, `%lotus_countdown%`. (Lotus' own placeholders come with
the first start after PlaceholderAPI was installed.)

## [announcements] – big text for everyone, again and again

| Key | |
|---|---|
| `every` | `15m`, `1h` … or `off` |
| `message` | `title \| subtitle` – repeat it; they take turns |

## [schedule] – restarts

| Key | |
|---|---|
| `restart` | A time every day, like `04:00`, or `off` |
| `update` | on / off – the daily restart also gets the newest server build and installs what waits |
| `warn` | When the players are warned in the chat before: `10m 5m 1m 30s 10s` |

The last five seconds show as big numbers in the middle of every screen, and the leaderboard counts down.

## [economy] – money and the shop

| Key | |
|---|---|
| `on` | on / off – money, `/shop`, `/sell`, `/money`, `/pay`, `/baltop` (and Vault, so other plugins use it too) |
| `currency` | The name of the money: `Coins` |
| `symbol` | Behind every amount: `⛃` |
| `decimals` | on / off – cents, like 12.50 |
| `start` | What a new player gets: `1000` |
| `sell-ratio` | What the shop pays of an item's price: `30%` |
| `daily-limit` | What one player can sell for in a day: `5000` – then the shop buys again the next day |
| `allow-dupes` | on / off – dupers work again: TNT, carpets and rails with pistons, string with tripwire hooks, sand and concrete powder through end portals (Paper's `unsupported-settings`, from the next start) |
| `dupe-ratio` | What duped things bring of the normal sell price: `35%` |
| `dupe-limit` | The part of the daily amount for duped things: `1500` |

The shop sells nearly every item of the server, sorted into categories (building blocks, colored blocks,
decoration, nature, redstone, transport, food, tools and armor, ores, mob drops, Nether and End, utility,
enchanted books – every level of every enchantment but the curses, priced by [`books.tsv`](books.tsv); the shop
does not buy books back) –
without the really rare ones (elytras, netherite, beacons, totems, spawn eggs, music discs …). Raw things cost
what [`prices.tsv`](prices.tsv) says; everything crafted, smelted or cut gets its price from the server's own
recipes (the ingredients plus 5 %). Change a price on the panel's *Economy* page – what is made from it follows.

Before the prices go to the server, the panel closes every money glitch it can find: nothing sells for more than
the cheapest way to get it (buying it, or crafting, smelting and cutting it from what the shop sells), no ore gives
more with Fortune III than it costs, emeralds do not sell (villagers hand them out for a stick), and with dupes
allowed, what dupers make – and what is made from it – sells for the dupe ratio. The plugin adds the rest: only
plain items sell (nothing named, enchanted, damaged or with things inside), items are taken before the money is
paid, and the daily amounts keep farms and trading halls from printing money without end.

## [island] – the spawn island in the sky

| Key | |
|---|---|
| `on` | on / off |
| `design` | `lotus-pond`, `sky-garden`, `cherry-hill`, `cozy-camp`, `crystal-isle`, `platform` (3 × 3, to build your own) – or one you uploaded |
| `height` | The island's lowest block: `200` |
| `x`, `z` | The point it floats over – without them, the world's spawn |
| `elytra` | on / off – the spawn elytra: jump off and press space twice – an invisible elytra takes the chest slot, F gives one strong boost with fireworks, and on landing it is gone and the chest slot is as it was |
| `boost` | How strong the boost is: `2.2` |
| `rescue` | on / off – who falls off without flying lands on the island again |
| `always` | on / off – everyone respawns on the island, also with a bed |
| `build` | Counts up to build the island again (the panel's *Build again*) |

The designs are Litematica schematics (`.litematic`): Lotus' own in [`islands/`](islands), made by
`scripts/make-islands.py`, and any other you upload on the panel's *Island* page. Only creative mode changes the
island; the spawn is always on it, and `/spawn` leads back. On `platform`, everything within 48 blocks is
protected too – build your island around the 3 × 3 in creative mode.

## [events] – world events

| Key | |
|---|---|
| `on` | on / off – the Lotus plugin makes the overworld's new land (it writes `generator: LotusBridge:events` into `bukkit.yml`; counts from the next start). It leaves a world alone that another plugin makes |
| `announce` | on / off – big text when an event begins and ends |
| `bar` | on / off – a bar with the time left at the top of every screen |
| `event` | `name \| kind \| how long \| when \| options` – repeat it, one event a line |

For as long as an event runs, every chunk that is made new is made differently; the land that is there stays as it
is. Without an event, Minecraft makes everything as always.

| Kind | New land is | Options |
|---|---|---|
| `amplified` | towering mountains and deep valleys, with caves, ores and trees | `height=1.0` (0.3–2) |
| `superflat` | flat land | `height=64`, `top=grass_block` (sand, snow_block, moss_block …), `trees=off` |
| `islands` | islands in the sky, nothing below them | `height=130`, `size=0.5` (how much of the sky) |
| `biome` | Minecraft's land, all one biome | `biome=cherry_grove` (mushroom_fields, desert, ice_spikes …) |
| `flood` | Minecraft's land under water | `level=120` |
| `void` | nothing at all – who walks into it falls | |

When: `manual` (the panel's *Start now*), `daily 20:00`, or `every 3h`.

```ini
[events]
on = on
event = Mountain madness | amplified | 10m | daily 20:00 | height=1.4
event = Cherry blossom | biome | 15m | every 3h | biome=cherry_grove
```

## [welcome] – who joins is greeted

| Key | |
|---|---|
| `on` | on / off |
| `title`, `subtitle` | Big text, and the line under it – `{player}`, `{server}`, `{online}`, `{money}` are filled in |
| `first-title`, `first-subtitle` | The same, for someone who joins for the first time |
| `chat` | A line in the chat |
| `sound` | on / off |

## [chat]

| Key | |
|---|---|
| `plugin-messages` | `admins` (only operators see what other plugins announce to everyone – players with the permission `lotus.pluginmessages` too) or `everyone` |

## [dashboard]

| Key | |
|---|---|
| `widgets` | The tiles in their order, each with a size `s`, `m` or `l`: `status m, players m, tps s, chart l` |

The tiles: `status`, `players`, `tps`, `memory`, `cpu`, `chart`, `map`, `console`, `address`, `board`, `schedule`,
`announce`, `plugins`, `events`, `world`.

## An example preset

```ini
[preset]
name = Skyblock with friends
about = An island in the sky, the top players on the board
icon = friends

[server]
type = paper
memory = 4G

[world]
difficulty = normal
whitelist = on
max-players = 8

[look]
motd = <gradient:#4facfe:#00f2fe><b>Skyblock</b></gradient> &7with friends
motd2 = &8One island. Make it grow.

[plugins]
install = chunky

[leaderboard]
show = on
line = top playtime 3
line = space
line = mine mined
line = online
line = countdown

[schedule]
restart = 05:00
```
