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
| `mine playtime` | Each player's own number |
| `text &7Have fun!` | Any text |
| `space` | An empty line |
| `online` | Players online, like 3/20 |
| `countdown` | A planned restart, counting down (hidden when none is planned) |
| `address` | The address of `[server] address` |

The numbers: `kills`, `deaths`, `mobkills`, `playtime`, `money` (with a Vault economy), `mined`, `jumps`,
`walked`, `fish`, `damage`, `kd` (kills per death), `level`, `trades`, `diamonds`. They come from Minecraft's own
statistics, so they also count for players who are offline. The board shows in the game on Paper servers – the
Lotus plugin draws it.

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
