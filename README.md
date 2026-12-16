# Lotus

[![Tests](https://github.com/Fanxy13/homebrew-lotus/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/Fanxy13/homebrew-lotus/actions/workflows/test.yml)

**A start screen and command center for the terminal – on macOS, Linux and Windows (beta).**
Open apps, search and install software, check the weather, ask an AI (Apple Intelligence, Claude, a local model),
control your music, remove image backgrounds, set up a Minecraft server –
all from the terminal, under the lotus start screen you know from 1.x.

**[Website](https://fanxy13.github.io/homebrew-lotus/)** ·
**[Commands](https://fanxy13.github.io/homebrew-lotus/commands.html)** ·
**[Docs](https://fanxy13.github.io/homebrew-lotus/docs.html)** ·
**[Changelog](CHANGELOG.md)**

```
                         :                        Bonjour, Gabriel
                        +#-           :-
           -.         +**##*.        =##-         ┌──────────────── Hardware ────────────────┐
         .*##       +#####*#*+     +####+         ├─ CPU       Apple M5 (10C / 10T) @ 4.46 GHz
         *###**-   *##*-  =**#* .*#*+***#:        ├─ RAM       15.26 GiB / 24.00 GiB [■■■■■■····] 63%
         **#*=*#*--##*.:**- =** -.=:=####:        └──────────────────────────────────────────┘
         =###*:... **.:***#+ -..+*- +###*:
   :      *###+:+**:  *+. :--.+###*.+###*.     -  …
   **:     **#+  =+  .        ..*::.+#*+. .=*##-
  .###***=: +#=.+.       -*    .=:= -.+#######*
   ####***+*+..=##+    +##*+    .**.=*++#####*:
   =#####*+-.. +*### -*#####*: *##*  -+**###*.    ♫ Habiba — Boef
    =*#######*:.*### *########==**-:===**#*:        [■■■■■■■■··] 02:48 / 03:35  ▶ playing
      =######*=. =** +########+.*+:*****=
```

## Install

| System | Status | Install |
|---|---|---|
| macOS 11 or newer | supported | `curl -fsSL https://raw.githubusercontent.com/Fanxy13/homebrew-lotus/main/install.sh \| zsh` or `brew install Fanxy13/lotus/lotus` |
| Linux (x86_64, arm64) | beta – tested in containers on Ubuntu 24.04, Debian 12, Fedora 42, Arch | `curl -fsSL https://raw.githubusercontent.com/Fanxy13/homebrew-lotus/main/install.sh \| sh` |
| Windows 11 (or 10) | beta – tested on every change on GitHub's Windows machines: PowerShell 7 on x64 and Arm64, and the Windows PowerShell 5.1 that Windows 11 comes with on x64; not yet by people in their own window | `irm https://raw.githubusercontent.com/Fanxy13/homebrew-lotus/main/install.ps1 \| iex` in PowerShell |

On macOS:

```bash
curl -fsSL https://raw.githubusercontent.com/Fanxy13/homebrew-lotus/main/install.sh | zsh
```

or with Homebrew:

```bash
brew install Fanxy13/lotus/lotus
```

On Linux (no administrator rights; the script asks before it installs zsh, Lotus' engine, and shows the command first):

```bash
curl -fsSL https://raw.githubusercontent.com/Fanxy13/homebrew-lotus/main/install.sh | sh
```

On Windows, in **PowerShell** (Windows Terminal) – the Windows PowerShell 5.1 that comes with Windows 11 is enough, PowerShell 7 works
too; no administrator rights, no WSL:

```powershell
irm https://raw.githubusercontent.com/Fanxy13/homebrew-lotus/main/install.ps1 | iex
```

It copies Lotus into `%LOCALAPPDATA%\lotus\app`, puts `lotus.cmd` into your user PATH, offers fastfetch (winget, or a
pinned release checked against its sha256 – the command first, then a question) and adds a block to your PowerShell
profile; see [win/README.md](win/README.md). A new Windows 11 lets Windows PowerShell run no script files at all (the policy
is *Restricted*) – not even a profile: the installer shows the command that fixes it for your user
(`Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned`) and asks first. Nothing has to be updated.

Lotus loads into **zsh and bash** on macOS and Linux (`lotus setup` puts its lines into the startup file of the shell
you log in with), and into **PowerShell** on Windows (Windows PowerShell 5.1 and PowerShell 7). What works on which system is listed on the
[website](https://fanxy13.github.io/homebrew-lotus/#platforms) and in [data/platform-matrix.tsv](data/platform-matrix.tsv)
– only what is tested on a system is marked as working there.

Open a new terminal window. A short setup – in the Matcha colors, with a lotus that opens
a little more with every step – asks for the interface language, your name, a theme,
whether Lotus should start with every terminal window, and which features to turn on –
then sets up the ones you picked and shows a review before anything is saved.
Run it again any time with `lotus setup`; switch features with `lotus features`.

Want Lotus on a key combination? Add the **[Open Lotus](https://www.icloud.com/shortcuts/0ad5b36d73e745bebbaba4635344382e)**
shortcut, then give it a keyboard shortcut in the Shortcuts app (info button → Add Keyboard Shortcut).

Needs macOS 11 or newer, a Linux with zsh (the installer offers it), or Windows 11 (or 10) with its Windows PowerShell 5.1 (PowerShell 7.2 or newer works too).
[fastfetch](https://github.com/fastfetch-cli/fastfetch) is installed automatically (on Linux a pinned release, checked
against its sha256; on Windows after a question, with winget or the pinned release). Optional tools (yt-dlp, ffmpeg, Java,
ImageMagick, a package manager on a Mac …) are offered when a command needs them, with the exact command and a question
first – nothing is installed without asking, and Lotus never sees or stores a password.

## Lotus 2.3 – Pets

- **Pets that live in your terminal** – adopt up to three little pixel pets: a cat, a dog or your own kind.
  Type a pet's name and it answers – it thinks with Apple Intelligence on your Mac, has its
  own personality and remembers the last few things you said. In `/ai` it sits in the welcome
  box, and it is the spinner while the AI thinks – blinking and wagging its tail.
- **`/help` with a pet** – your pet asks where you need help, finds the right commands and puts
  the one you pick on your command line.
- **`/zetamac`** – a math game like [Zetamac](https://arithmetic.zetamac.com/): 120 seconds of mental
  arithmetic, and every right answer is a bite for your pets – the more you get right, the longer they
  stay full (up to two days). `/zetamac 60`, `/zetamac hard`.
- **`/feed mochi`** – pets get hungry after half a day (they never get ill). They greet you
  below the start screen, share a tip now and then, sleep at night and react to typos and
  finished work.
- **Your own pet** – copy the prompt from the [Pets page](https://fanxy13.github.io/homebrew-lotus/pets.html),
  let any AI draw your pet, then `lotus pets add`.

## Lotus 2.2

- **Image converter** – `/img convert` turns images and whole folders into JPEG, PNG, HEIC,
  AVIF, WebP, TIFF, GIF, PDF or ICO with macOS' own image engine: the right way up, smaller but
  never larger, the originals untouched – while the lotus blooms.
- **Remove BG** – `/bg remove photo.jpg` cuts out the subject with BiRefNet or InSPyReNet,
  locally on your Mac, and saves a transparent PNG. Drag images into the window, process
  whole folders, and paint what to keep in a small native editor when the AI misses something.
- **Features** – choose which parts of Lotus are on. A feature that is off has no command,
  no settings and downloads nothing.
- **`/lotus log`** – one log for everything Lotus does, with levels, filters, search and a live view.
- **A new setup** – spacious pages, a features page, setup for the features you picked, and a review.

Everything from 2.0 and 2.1 stays, and your settings carry over (also from 2.2 to 2.3).

## Commands

| Area | Command | What it does |
|---|---|---|
| Core | `lotus` | Show the start screen again (e.g. after `clear`) |
| | `/settings` | All settings in one menu |
| | `/lotus cheatsheet` | Every command with an example |
| | `lotus setup` | Run the first-time setup again |
| Apps | `/app spotify`, `open discord` | Open installed apps – typos are fine |
| Installer | `/install`, `/install firefox` | 78 curated apps in 10 categories, installed with Homebrew Cask |
| Homebrew | `/brew vlc`, `/brew install vlc` | Search formulae and casks, install after a preview |
| Web | `/google mac shortcuts`, `/search …` | Search with your engine of choice |
| | `/web github lotus`, `/web youtube.com` | Open a site or search it; pasting a link opens it too |
| | `/lotus web`, `/lotus github` | The Lotus website and GitHub |
| Weather | `/weather`, `/weather Tokyo` | ASCII art and a 3-day forecast, no API key |
| Clock | `/clock`, `/clock retro` | A full-screen clock in your theme: minimal, big, retro, Matrix, analog, world clock |
| Keep awake | `/caffeine on 90`, `/caffeine off` | Keep your Mac awake for a while with macOS' caffeinate |
| AI | `/ai` | The AI terminal: chat, write code, create and change files, run commands – it asks before every change |
| | `/ai what is a symlink?`, `/ai new` | One question (it remembers the conversation for an hour) · start fresh |
| | `lotus ai login` or `/login` | Connect Claude in a minute; also Apple Intelligence, Ollama or an OpenAI-compatible API |
| | `lotus ai local` | Models that run on this Mac with Apple's MLX – no Ollama: download, switch, remove; thinking, context window, answer length, creativity; `lotus ai local restart` starts it again. Nucifera 20B is gpt-oss-20b tuned for Lotus ([nucifera-20b](https://github.com/Fanxy13/nucifera-20b)) |
| | `/ai explain`, `summarize`, `write`, `command` | Explain an error, summarize a file, draft text, suggest a command |
| | `/enhance` in `/ai`, or `/settings` → AI | Improve your prompts before the AI sees them: off, on, or shown first so you choose |
| | `/ai server start`, `/ai server` | Lotus AI in your browser: a web chat on this Mac (127.0.0.1:3000) – the same AI, tools and questions · status, stop, port |
| | `/ai stats` or `/stats` in `/ai` | What the web chat is doing right now, and what the AI did: answers, time, steps by tool – live; answers its questions too |
| Audio | `/np`, `/play`, `/pause`, `/skip`, `/back` | What is playing, play, pause, next, previous |
| | `/repeat`, `/mute`, `/vu`, `/vd` | Repeat, mute, volume up and down |
| Media | `/lotus visual` | Audio visualizer with 8 modes (space: next mode, `q`: quit) |
| | `/convert` | Every converter and editor of Lotus in one list – a video as MP3 or MP4, one chapter, pictures to JPEG, PNG, HEIC …, the image editor, Remove BG, web pages as Word or PDF. Pick one; a link goes straight to `/yt convert`, a file or folder to the one you pick (macOS) |
| | `/yt convert <link>` | Save MP3 or MP4 (resolution, frame rate) to `~/Downloads/Lotus` – all of it or one chapter, cut exactly where it starts and ends; the lotus blooms while it downloads. On Windows: `/convert <link>`, the whole video |
| | `/yt chapter <link>` | Straight to the list of the video's chapters – pick one |
| Device tools | `/ios`, `/ios devices` | AirCard, Nugget, Sideloadly, Dopamine with compatibility checks |
| | `/ipa <file.ipa>` | An iPhone or iPad app becomes a Mac app in `~/Applications` – signed on this Mac, no Apple ID, nothing runs out after 7 days. Also an app Sideloadly installed. `/ipa list`, `/ipa resign [app\|all]`, `/ipa open`, `/ipa remove` (Macs with Apple silicon) |
| Minecraft | `/minecraft`, `/mc <server>`, `/mc web` | Create a server, its control center (players, ping, plugins, log), delete a server, port forwarding guide – and a web panel for every server: dashboard, players, live map, console, plugins from Modrinth, leaderboard, restarts with a countdown, the server list's look, presets, tools for an AI (`lotus mc mcp`) |
| Chat | `/meshchat`, `/meshchat demo` | One chat with everyone nearby over Bluetooth – no internet, no server; every Mac in the chat passes messages on (macOS) · `doctor`, `history`, `nick`, `relay` |
| Images | `/img`, `/img edit <image>` | The image editor in your browser, like the iPhone's Photos: crop, turn, mirror, straighten – then JPEG, PNG, HEIC … in the Convert tab. Drop a picture into the window, or ⏎ for the clipboard |
| | `/img convert <image|folder>` | Convert images and folders: JPEG, PNG, HEIC, AVIF, WebP, TIFF, GIF, PDF, ICO – the lotus blooms while it works |
| | `/img convert … --to webp --max 1920` | Without questions: `--to`, `--quality`, `--max` · `/img formats` |
| | `/bg remove <image>` | Remove the background on this Mac, save a transparent PNG |
| | `/bg remove`, `/bg remove <folder>` | Drop images into the window · a whole folder with one model load |
| | `/bg paste` | The image in the clipboard – a screenshot, "Copy Image", or files copied in the Finder |
| | `/bg remove --edit <image>` | Paint what to keep right after the AI |
| | `/bg models`, `/bg output` | Models on this Mac (download, check, remove) · output folder |
| Desktop | `/icons` | Change the icon of the folders on your Desktop – choose the folders (one, a few or all), drop a picture into the window, check, done |
| | `/icons ~/Pictures/star.png` | The same with the picture already chosen – then the folders |
| | `/icons set star.png Projects Photos`, `/icons set star.png --all` | Without questions: names of folders on the Desktop, or paths · every folder of the Desktop |
| | `/icons reset`, `/icons reset --all` | The normal icons again – choose them from a list · all that have a picture of their own |
| | `/icons list`, `/icons check` | The folders and which have a picture of their own · what it needs, and whether you have it |
| QR codes | `/qr <text or link>` | A QR code in the terminal – then `s` saves it as a picture, `c` copies it. `/qr` alone asks (a link in the clipboard is filled in) |
| | `/qr <text> --jpg`, `--png`, `--svg`, `-o <file>` | Saved as a picture in `~/Pictures/Lotus/QR codes` and opened · as that file |
| | `/qr <text> --fg navy --bg cream --style rounded` | Colors and style for one code – `--level L`…`H`, `--margin`, `--size`, `--copy` |
| | `/qr wifi`, `/qr wifi "Home" <password>` | A code that joins your Wi-Fi – guests point the camera at it |
| | `/qr settings` | Colors, style, error correction, picture size, format, folder (macOS) |
| Passwords | `/password` | Asks: a random password, or one from a sentence you can remember – made on this computer, nothing leaves it |
| | `/password random`, `/password random 24` | A random one – `c` copies it (the clipboard is emptied again after a minute), `n` a new one, `←` `→` its length |
| | `/password random --no-symbols --no-similar` | Which characters: `--no-upper`, `--no-lower`, `--no-digits`, `--only digits`, `--symbols '!?#'`, without look-alikes – `-n 5` five at once, `--copy`, `--plain` |
| | `/password fls`, `/password fls -r` | First letter sentence: type a sentence, the password grows with every key · number words as digits (three → 3) |
| | `/password settings` | Length, kinds of characters, look-alikes, when the clipboard is emptied |
| Pets | `/pets` | Your pets: adopt up to 3, talk, feed, rename, personality, settings |
| | `mochi`, `mochi how was your day?` | Type a pet's name to talk to it – alone for a chat, or with a message |
| | `/feed mochi` | Feed a pet |
| | `/zetamac`, `/zetamac 60 hard` | Math game like Zetamac – every right answer feeds your pets |
| | `/help`, `/help all` | Your pet helps you find a command · every command |
| | `lotus pets add` | Add your own kind of pet from the website prompt (reads the clipboard) |
| Shortcuts | `lotus shortcut add tube https://youtube.com` | Your own `/tube`, `/work`, `/gh` … |
| Features | `lotus features`, `lotus features minecraft off` | Turn parts of Lotus on or off |
| Diagnostics | `/lotus log`, `/lotus log level debug` | What Lotus did, with filters and search · how much is logged |
| | `lotus -V <command>` | Print every log line while a command runs |
| Maintenance | `lotus doctor`, `lotus update`, `lotus uninstall` | Check, update, remove |

Unknown commands get a suggestion: `/weatr` shows “Did you mean /weather?”.
The list lives in [`data/commands.tsv`](data/commands.tsv) – the shell, the cheatsheet
and the website all read the same file.

### Examples

```bash
/app spotfy                    # Did you mean "Spotify"? [Y/n]
/install                       # browse categories
/web reddit macos              # search reddit
/ai command list the 5 biggest files here
lotus shortcut add tube "https://www.youtube.com/results?search_query={q}"
/tube lofi                     # your own shortcut
/convert                       # every converter of Lotus in one list
/yt convert https://example.com/video   # then pick MP3 or MP4 – all of it or one chapter
/bg remove ~/Pictures/portrait.jpg   # → ~/Pictures/Lotus/Background Removed/portrait_no_bg.png
/qr https://example.com --png  # → ~/Pictures/Lotus/QR codes/QR example.com.png
/password random 24 --copy     # a random password, in the clipboard for a minute
```

## The AI in your browser

```bash
/ai server start        # starts the web chat and opens it: http://127.0.0.1:3000
/ai server              # status, and a menu: open, stop, restart, port, start with the terminal, other devices
/ai server port 3001    # another port – kept in the settings
/ai stats               # what it is doing right now, and what it did – live, q closes
/ai server stop
```

The web chat is the same AI as `/ai`, not a second one: the AI program of Lotus serves the page
itself (`lotus-ai --serve`, `lib/ai/Server.swift`) with the same providers, instructions
(`data/ai/system.md`), tools (`data/ai-tools.tsv`) and permissions. Answers stream in; a sidebar
keeps your conversations (new, history, clear, delete); Markdown, tables and code blocks with a
copy button; Enter sends, Shift+Enter makes a new line. It works on a phone too, in your theme's colors.
**Expand** on a code block – and **Open** on a file the AI wrote or changed – shows all of it on the right,
like in Claude: with line numbers, scrolling both ways, Copy and Download; drag its edge to make it wider.

**How hard it thinks.** The bars next to the message box open a slider, like the effort setting of
Claude: quick, balanced, thorough, maximum, ultra. Ultra is Claude's highest effort; with every AI it
also plans, checks its work (runs it, reads it back, looks at pages) and goes on longer when it stops
early. It is the same setting as `/effort` in `/ai` and counts from the next message.

**Follow along.** Like in Claude you see what the AI is doing: its thoughts as they come (folded to the
last lines, all of them with a click), every step with a spinner while it runs and how long it took, and
a line at the bottom that says what it is doing right now, for how long and how many steps so far. The
times come from Lotus, so the stopwatch goes on where it was after a reload. The answer is written on
your Mac, not by the page: close the tab and it works on – only the web chat has to run. Come back
any time, also from another device; the sidebar marks the conversation it is working in.

**Performance report.** `/performance` – in `/ai` or the web chat – writes the conversation into a `.txt`
file: the AI and its settings, this Mac, the time and tokens of every step, how much the model read from its
cache and how fast it wrote, where Lotus had to step in, and the logs of that time. The web chat downloads it,
`/ai` saves it in Downloads. Hand it over to improve the AI – API keys are never in it.

**Statistics.** `/stats` in `/ai` (or `/ai stats`) shows what the web chat is doing right now – and when
it asks a question while no page is open, you answer it right there (`y`, `a`, `n`; `x` stops the
answer). Below: answers, time working and thinking, steps, stopped and failed answers – today, in the
last 7 days and in all – the steps by tool, answers per day, terminal or web chat, and which AI. Only
counts and times are kept, never what was said. `/stats` in the web chat shows the same numbers.

**Commands and settings.** Type `/` for the commands of `/ai`: `/help`, `/new`, `/clear`, `/model`,
`/effort`, `/enhance`, `/auto`, `/permissions`, `/settings`, `/memory`, `/context`, `/stats`, `/performance`, `/compact`, `/copy`.
The gear opens the settings – who answers, thinking, improving prompts, ask first or auto, what the AI
may do, what it remembers. They are the same Lotus settings as `/settings` in the terminal; the port,
starting with the terminal and other devices can only be changed there.

**It does not get stuck.** A step the AI already made, with nothing changed since, is not run again – the
third time Lotus ends the tools for that answer. Thinking that repeats itself or goes on far too long is
stopped and the AI is told to act. A `write_file` that would replace a long file with a few lines is not
written; the AI is told to use `edit_file`. Tools called by other names (`open_file`, `bash`) run as the
right tool, and gpt-oss keeps its plan from one tool step to the next. All of this was measured with the benchmark
of [Nucifera](https://github.com/Fanxy13/nucifera-20b) – gpt-oss-20b tuned for Lotus.

**It works in steps.** A bigger task – or several in one message – starts with a short to-do list
(`plan`): one line per step, ticked off as it goes, shown as a checklist in the terminal and the web chat.
The AI thinks only about the step in front of it instead of planning everything in its head, and when it
stops with steps still open, Lotus sends it back to the next one.

**It keeps going.** When the AI stops before it is done – it ran out of room, only thought, or said
what it would do next and stopped there – Lotus lets it go on by itself, at most three times per
message, and says so in a line ("↻ … – Lotus lets it go on (1/3)"). A question to you is an end –
except a short "Should I create the files?" without doing anything: then Lotus tells it to just do it.
The AI is told to act rather than offer, to pick sensible defaults, and to finish the whole job.

**It sees the pages it builds.** When the AI builds a website it looks at it in a real browser –
WebKit, the engine of Safari, without a window – at desktop and phone width (`view_page`). It gets
the title and structure, errors in the browser console with file and line, files that did not load,
styles or scripts that are nearly empty, what is wider than the screen and which element, images
without alt text and form fields without a label; with `inspect` (a CSS selector) also the size,
position, colors and font of elements. Claude gets a screenshot too; the web chat shows it in the
step, iTerm2 and WezTerm in the terminal. After the AI writes an HTML, CSS or JS file, Lotus looks at
the page by itself and tells the AI what it saw – so smaller models notice their mistakes as well.
For photos it uses real ones: `fetch_url` lists the pictures of a page with their addresses.
The page only sees its folder (never private files) and cannot send anything away while it is looked at.

**Better prompts.** With `/settings` → AI → "Improve prompts" (or `/enhance` in `/ai`) the AI first
rewrites your message into a clear prompt – the goal, the details, the expected result – keeping your
language and every name, path, command and quote. "on" shows it and sends it; "ask" shows it first:
send it, send yours as typed, or nothing (Enter, `o`, Esc in the terminal; buttons in the web chat).
Messages of three words or fewer, commands and very long texts go as typed, and so does a message
whose rewrite fails or takes longer than 30 seconds. The conversation keeps what the AI saw.

**Questions in the browser.** When the AI wants to change something it asks in the page, with a
preview: yes, yes and don't ask again, no, or what to do instead. The levels are those of the
terminal – reading runs, changes and commands ask unless allowed or in auto mode ("Yes, don't ask again"
counts for one conversation), installing always asks. The Ask/Auto switch next to the message box and
"Yes, and switch to auto mode" let it work on its own, asking only when unsure; deleting, pushing,
installing, private files and other folders still ask, and `sudo` never runs. Tools that need the
terminal (the clock, Remove BG) stay there.

**Safe by default.** It listens on 127.0.0.1 only and never starts by itself (unless you turn on
`/settings` → AI → "Web chat: start with terminal"). `/ai server open` signs the browser in with
your access key (a cookie); without it the page stays locked. The server answers only to its own
address, every request needs the page's token, and changes must come from the page itself. API keys
never reach the browser. Other devices in your network only when you turn that on – they need the
link with your key, and the connection is not encrypted. An occupied port gets a clear message and an
offer of the next free one; Lotus never changes the port without asking.

## Live Server and /html

Both are part of Lotus – nothing to install. Turn them off with `lotus features live off`.

`/liveserver` is Live Server like in VS Code: type it in a project folder (in VS Code's terminal too). It serves
the folder, opens `index.html` – or a menu of all its pages when there is none – and reloads the browser whenever you
save a file (only the styles when you change CSS). Phones and computers in the same Wi-Fi open it too – the terminal
shows the right address for each network (Wi-Fi, iPhone hotspot, internet sharing), and a new one when the Mac
switches networks. Nobody from another network gets in; `--local` keeps it on this Mac. Ctrl-C stops it.

A **QR code** on the screen opens the page on the iPhone: point the camera at it. **Tab** shows the code of the next
network (your Wi-Fi, the iPhone's hotspot, the devices your Mac shares its internet with), Shift-Tab the one before;
`--no-qr` leaves it out.

```bash
/liveserver                       # the folder you are in · /liveserver about.html · --port 8080 · --local · stop
```

**`/html`** makes documents of your web files: pages, style sheets and scripts as Word, PDF, Text, Markdown,
OpenDocument or RTF. `/html` takes the page open in the browser (or asks which file), `/html all` puts every page,
style sheet and script of the folder into a folder of their own (`my-site/Word`, `my-site/PDF` …). As code – colored
like in VS Code, each line with its number – or, for pages, what a visitor reads: headings, text, lists, tables, links
and pictures. Text keeps the code byte for byte, for uploads that refuse `.html`. Nothing leaves the Mac.

```bash
/html all docx                    # every file as a Word document · /html about.html pdf · /html all txt · --page
```

## MeshChat

Part of Lotus on the Mac – nothing to install. Turn it off with `lotus features meshchat off`. On Windows 10 and 11 it
is a program of its own, `meshchat.exe`, in the same chat as the Macs – one line in PowerShell installs it, no browser
needed: `irm https://raw.githubusercontent.com/Fanxy13/homebrew-lotus/main/win/meshchat/install.ps1 | iex`
([win/meshchat](win/meshchat/README.md)).

`/meshchat` is one chat with everyone around you over Bluetooth, without internet, Wi-Fi, rooms or a server. Every
Mac in the chat passes each message on, so Macs out of each other's range still chat through the ones in between – as
far as there are Macs to pass it on. Public – anyone nearby can read it – and signed, so no one can write in your
name. It runs in a sandbox without internet: it reads only its own folder and keeps this Mac's identity, your name and
the history in `~/.local/share/lotus/meshchat`, readable by you only. macOS asks once whether your terminal may use
Bluetooth. Nothing runs in the background: MeshChat is on while its window is open. Built once on your Mac from Swift
(Command Line Tools). On Linux it does not run; on Windows it is `meshchat.exe` – the same protocol, byte for byte.
Not yet tried between real Macs – the Bluetooth part is built and checked on every change; the test with three Macs,
the protocol and its limits: [lib/meshchat](lib/meshchat/README.md).

```bash
/meshchat                         # the chat – the same on every Mac nearby, nothing to set up
/meshchat demo                    # try it first: two simulated people, no Bluetooth · /meshchat doctor
```

## Plugins

Add your own things to Lotus – and share them. A plugin is a folder with a `plugin.conf` and programs in
any language (zsh, Python, Node, Ruby …). It can bring **commands** (`lotus todo add milk`, `/todo`),
**tools for the AI** (`/ai` and the web chat call them: "put milk on my list") and **a line under the
start screen**.

```bash
lotus plugin new my-tool          # a working plugin to start from, in ~/.config/lotus/plugins/my-tool
lotus my-tool                     # its command
lotus plugin check my-tool        # is its plugin.conf right?
lotus plugin install <git URL>    # someone else's – Lotus shows what it may do and asks
lotus plugin installer            # drag plugin folders and packs into the window, several at once
lotus plugin install <pack>       # a plugin pack from GitHub: several plugins with their settings
lotus plugin pack my-setup        # your plugins as a pack to share
lotus plugin uninstall rsvm       # uninstall one with its data (asks) – without a name: choose them
lotus plugin                      # your plugins · on|off|allow|update <name>
```

Every plugin says how much it may do. **Limited** (the default) runs in a macOS sandbox: only its own
folder and data folder, no internet unless it says `network = yes`, no keychain, no other apps, nothing of
your files, Lotus' settings or the AI's keys. **Full** runs with your rights and Lotus' own functions –
Lotus asks you before it installs one, and again whenever its files change. Everything about building one:
[PLUGINS.md](PLUGINS.md); examples (todo, github, hello): [plugins/](plugins/), all three at once as
a pack: `lotus plugin install https://github.com/Fanxy13/homebrew-lotus#packs/examples`.

## Image editor

`/img` opens a picture in your browser, in a window that looks like the crop screen of the iPhone's Photos app: dark, a
frame to drag, a dial under the picture. Drop the picture into the terminal window (or press ⏎ for the one in the
clipboard) – or `/img edit ~/Desktop/IMG_2041.HEIC`. It reads what the system's image engine reads – on a Mac everything Preview opens: HEIC, RAW, WebP, AVIF, PNG, JPEG …

- **Crop** – drag the corners or the edges of the frame, drag inside it to move it. The shape button has Freeform,
  Original, Square, 16:9, 4:3, 3:2, 5:4, 7:5 and Portrait / Landscape. What is outside the frame is gone.
- **Turn, mirror, straighten** – the two buttons at the top left turn the picture left and mirror it; the dial under the
  picture straightens it (−45° to 45°, drag it, scroll on it, or use the arrow keys – a double click sets it back to 0°).
  The frame follows, so there is never an empty corner. **Reset** puts everything back.
- **Face Blur** – the second tab finds the faces in the picture with a small AI that runs in the page itself (YuNet, about
  210 KB, on this computer – nothing is uploaded) and hides them all. Tap a face – on the picture or in the row of faces under
  it – to leave it out; **Blur all** / **Show all** for all of them. The pencil draws over anything else that should go (a name
  tag, a number plate; three brush sizes, **Undo**). How it is hidden: **Blur**, **Pixelate** or **Black**, and how strongly –
  blurred at the strength it starts with, or black, a face cannot be found again by the detector itself. A picture with hidden
  faces is saved without its camera data (date, place – they would tell where it was taken). Very small faces in a big photo
  (under about 1 % of its width) and faces turned on their side can be missed: draw over them.
- **Convert** – the third tab: the format (everything `/img formats` shows), the quality (Best, High, Medium, Small), the
  size (as it is, 4K … 640 px, never larger than the picture), a preview of what will be saved and the name it gets.
- **Done** saves a **new** picture next to the original – `photo edited.jpg`, `photo edited (2).jpg` – and says where; the
  original is never changed. On macOS the camera data (date, camera, place) comes along. A picture from the clipboard goes
  to `~/Downloads/Lotus`.
- Keys: **Esc** closes a menu, **⏎** is Done, **R** turns, **F** mirrors, the arrow keys move the frame, **D** takes the
  pencil in Face Blur. The page is in English, German, French or Spanish, as Lotus is.

```bash
/img                                # drop a picture into the window · ⏎ for the clipboard
/img edit ~/Desktop/IMG_2041.HEIC   # this picture
```

It runs on **macOS**, **Linux** and **Windows** (beta). The page, the server, the geometry of the crop and Face Blur are the same files on
every system; only the image engine differs: Apple's ImageIO on a Mac (the camera data comes along), ImageMagick on Linux and
Windows (`sudo apt install imagemagick` · `winget install ImageMagick.ImageMagick` – Lotus shows the command and asks first; the
cropped picture has no camera data there yet). It also needs Python 3.9 or newer: a Mac's Command Line Tools have it, on
Windows it is `winget install Python.Python.3.13`.

Everything stays on this computer: the editor is a small server (`lib/edit/editor.py`, Python's standard library) that
answers only on `127.0.0.1`, under an address with a secret in it, to its own page, and ends when you close the tab, press
Cancel or Ctrl-C. The page is plain HTML, CSS and JavaScript – no download, no framework, no account.

## iPhone apps on the Mac

`/ipa ~/Downloads/MyGame.ipa` (or `/ios mac …`, or `/convert` with the IPA) turns an iPhone or iPad app into a Mac app
on a Mac with Apple silicon. It lands in `~/Applications` with its icon and opens from Launchpad and Spotlight like any
app. `/ipa` alone shows a window to drop the IPA into. It also takes an iPhone `.app` folder, or an app Sideloadly put
on the Mac – that one's Apple ID signature runs out after 7 days, the converted copy does not.

How it works:

- **Every program becomes a Mac Catalyst program** – the app, its frameworks, tweaks injected into it. One field of
  their load commands changes from iOS to Mac Catalyst (`lib/ios/macho.pl`, Perl, which comes with macOS); the code
  stays as it was. macOS then loads iOS' frameworks for it, as for Apple's own iPad apps.
- **What a Mac cannot run goes**: the Watch app, App Clips, widgets and other extensions (`--keep-extensions` keeps
  them), the old signatures and the provisioning profile; device requirements leave its Info.plist.
- **Signed on this Mac** – ad hoc, inside out: no Apple ID, nothing that runs out. The app gets the App Sandbox, so it
  keeps its data in a container of its own (`~/Library/Containers/<bundle id>`) as on the iPhone, with the network,
  files you pick, and the camera, microphone, location, contacts, calendars or photos when its Info.plist asks for them
  (macOS asks you first). `--no-sandbox` without, `--sign <identity>` with a certificate of yours.
- **Keychain and App Groups**: an app signed without an Apple ID may not use the Keychain or its App Group folders –
  logins would get lost. Lotus' small support library (`lib/ios/keychain.c`, `lib/ios/groups.m`, built once with the
  Command Line Tools) keeps the app's Keychain items in a file in its own container (readable only by you) and gives it
  its group folders there. `--plain` leaves it out.
- **Auto resign**: `/ipa list` checks every converted app and renews a broken signature on the spot, `/ipa open`
  before it opens one. After you add a tweak or change files, `/ipa resign <app>` (or `all`) converts what is new and
  signs again; the sandbox and the rest stay as they were.
- **When an app closes at once**, `/ipa open` reads its crash report and says why: a part of iOS that macOS does not
  have, a part of the app that is missing, something newer than this macOS – or the app stopped itself (some check that
  they run on an iPhone).

Converting the same app again replaces the older version after a question; its data stays. `/ipa remove <app>` moves it
to the Trash and leaves its data in `~/Library/Containers`. Encrypted IPAs – as the App Store delivers them – are
refused: Lotus does not decrypt apps. Intel Macs cannot run iPhone apps at all.

## Folder icons

`/icons` changes the icon of the folders on your Desktop – one, a few or all of them. It takes three steps and says each one:

1. **Choose the folders** – all the folders of the Desktop, a list to tick (Space ticks a folder, A ticks all of them), or other
   folders that you drop into the window.
2. **Drop a picture into the terminal window** – the same drop zone as Remove BG and the plugin installer. With several folders
   you choose: the same picture for all of them, or a different one for each.
3. **Check** – Lotus lists every folder with its picture and asks once.

Nothing inside your folders is changed – only the picture of the folder – and the picture you dropped stays where it is.
`/icons reset` gives the normal icons back, to the folders you choose or to all that have one of their own.

```bash
/icons                                       # guided: choose the folders, drop a picture, check
/icons ~/Pictures/star.png                   # the picture is chosen – then the folders
/icons set ~/Pictures/star.png Projects Photos   # no questions: names of folders on the Desktop, or paths
/icons set ~/Pictures/star.png --all         # every folder of the Desktop
/icons reset --all                           # the normal icons again
/icons list                                  # the folders, and which have a picture of their own
/icons check                                 # what it needs, and whether this computer has it
```

### What it needs

| | macOS | Linux | Windows |
|---|---|---|---|
| **System** | macOS 11 or newer | GNOME, Cinnamon, MATE, XFCE, Budgie – or KDE Plasma, LXQt | Windows 10 or 11 |
| **To install** | nothing – macOS' own tools do it, no administrator password | KDE, LXQt: nothing. The others: `gio` and `gvfs`, which those desktops have already – `/icons check` shows the command if one is missing | nothing – Windows draws the icon itself, no administrator rights |
| **Permission** | your terminal must be allowed to use the Desktop folder – macOS asks once, choose *Allow* (System Settings → Privacy & Security → Files & Folders) | – | – |
| **A picture** | PNG, JPEG, HEIC, ICNS, GIF, TIFF – what Preview opens | PNG, JPEG, SVG, GIF; with ImageMagick (optional) also WebP, HEIC, TIFF | PNG, JPEG, BMP, GIF, TIFF, ICO; with ImageMagick (optional) also WebP, HEIC, SVG |

`/icons` starts with this list, tested on your computer: a **✓** is there, a **!** is good to have, and a **✗** is missing and
comes with what to do about it. `/icons check` shows the list alone.

### How each system keeps the icon

- **macOS** – what Finder does when you paste a picture in *Get Info*: `NSWorkspace`'s `setIcon`, called through a small
  JavaScript for Automation file (`lib/icons/seticon.js`). macOS keeps the picture in a hidden file called `Icon` inside the
  folder, so the icon moves with the folder.
- **Linux** – GNOME Files, Nemo, Caja and Thunar read the folder's `metadata::custom-icon`, which `gio` stores through GVfs
  (the folder is not touched). KDE (Dolphin and the Desktop) and LXQt read a hidden `.directory` file with `Icon=`; the rest of
  that file is left as it is. Lotus keeps a copy of the picture in `~/.local/share/lotus/icons`, so the original may be moved
  or deleted. (Run `/icons reset --all` before you uninstall Lotus: without that copy the folders only show their normal icon
  again, and the little entry that pointed to it stays behind.)
- **Windows** – what *Properties → Customize → Change Icon* does: a hidden `desktop.ini` that names a hidden `.ico` in the
  folder. Lotus makes the `.ico` from your picture, in six sizes, and marks the folder read-only – the mark that makes Explorer
  look at the `desktop.ini`; it does not stop anyone from writing in the folder.

On a Mac and on Windows nothing has to be installed. The screens are the same on every system (`lib/cmd/icons.zsh`,
`win/Public/icons.ps1`); what the system does is in the platform layer. Status: macOS and Windows *yes* – run for real on GitHub's
Macs and Windows machines, though nobody has looked at a Finder or Explorer window yet – Linux *partial*
(`data/platform-matrix.tsv` says what is tested where).

## QR codes

`/qr` makes a QR code from a text or a link – in the terminal first, as a picture when you want one:

```bash
/qr https://example.com                       # in the terminal; s saves it, c copies it, ⏎ done
/qr                                           # asks what it should say – a link in the clipboard is filled in
/qr "https://example.com/?a=1&b=2" --png      # saved in ~/Pictures/Lotus/QR codes and opened
/qr hello -o ~/Desktop/hello.svg              # as that file (its ending names the format), or into a folder
/qr hello --fg "#1d4ed8" --bg cream --style dots --copy   # other colors for one code – shown, and copied as a picture
/qr wifi "Home Wi-Fi" "my password"           # guests point the camera at it and join – no typing
/qr settings                                  # the QR part of /settings
```

- **In the terminal** the code is drawn with half blocks (`▀`), or with two columns a module when the window is big
  enough – in your colors, with 24-bit color or the 256 colors of the terminal. Without a terminal (`/qr hi | cat`) it is
  plain text. A code that is too wide for the window says how many columns it needs.
- **As a picture**: JPG, PNG or SVG, 1024 pixels by default (64 to 8192). PNG and SVG can have a transparent ground; a
  JPG puts it on white. A name that is taken gets " (2)" – nothing is written over. After saving the picture is opened,
  shown in Finder, copied or left alone, as you set it.
- **Colors and the rest** – in `/settings` → *QR codes*, or for one code with options: the color of the dots and the
  ground (18 named colors, the color of your theme, or any `#rrggbb`), the style (square, rounded, dots), error correction
  (L 7 %, M 15 %, Q 25 %, H 30 % – Lotus takes more when it costs no size), the light margin, the size and format of
  pictures, the folder, and the size in the terminal. Two colors that are too alike get a warning: phones may not read them.
- **Long texts** fit up to the limits of a QR code (version 40): 2,953 bytes of text, 4,296 letters and digits, 7,089 digits
  at error correction L. Digits and capital letters are packed tighter on their own; other languages and emoji work too (UTF-8).

How it works: `lib/qr/qrcode.py` makes the code as ISO/IEC 18004 describes it (Reed–Solomon error correction, all eight
masks scored), `lib/qr/draw.py` draws it for the terminal and as PNG and SVG, and `lib/qr/jpeg.py` writes the JPEG
itself – Python 3 alone, nothing to install. Nothing leaves your computer. QR codes are for macOS; on Linux they work the
same way (tested there), Windows says that `/qr` is for macOS only.

## Passwords

`/password` makes passwords on your computer – no website sees them:

```bash
/password                                   # asks: random, or from a sentence
/password random                            # c copies it, n a new one, ← → shorter or longer, ⏎ done
/password random 32 --no-similar --copy     # 32 characters without 0 O o 1 l I |, into the clipboard
/password random --only digits -l 6         # a PIN
/password random --symbols '!?#' -n 5       # five, with only these special characters
/password fls                               # first letter sentence: type, the password grows with every key
/password fls -r                            # the same, with number words as digits (three → 3) and "and" as &
/password random --plain                    # just the password, for scripts (also when the output goes to a pipe)
```

- **Random**: letters, digits and special characters (`!#$%&()*+,-./:;<=>?@[]^_{|}~` – no quotes, no backslash, nothing
  a shell would trip over), 20 characters by default (4 to 256). Every kind you chose is in it at least once. The
  characters come from the system's random generator (`/dev/urandom`), without the bias of a plain modulo. The screen
  shows the bits – how many passwords of this kind there are – and a meter from weak to very strong.
- **First letter sentence** (`fls`): "Mein Hund heisst Bello und ist 7 Jahre alt!" becomes `MHhBui7Ja!` – the first letter
  of every word, numbers and punctuation as they stand, live while you type. Tab turns number words into digits
  (German, English, French, Spanish) and "and" into `&`. Below it: which kinds it has, and a tip for a better one. A
  sentence given on the command line stays in the shell's history – typed into the screen, it does not.
- **The clipboard**: `c` or `--copy` copies the password, and Lotus empties the clipboard again after a minute – unless
  you copied something else since. The time, the length and the characters are in `/settings` → *Passwords*.

Nothing is written down: not the passwords, not the sentence – the log only has the command. For macOS and Linux
(`pbcopy` on a Mac, `wl-copy`, `xclip` or `xsel` on Linux); Windows says that it is not there yet.

## Remove BG

```bash
/bg remove ~/Pictures/photo.jpg
/bg remove "~/Desktop/My Photos/beach.heic"
/bg remove                      # then drag one or more images from the Finder into the window
/bg paste                       # the image in the clipboard (⌘C, "Copy Image", a screenshot with ⌃⇧⌘4)
/bg remove --edit portrait.jpg  # open "Draw what you want to keep" right after the AI
```

**Local.** The image is read and written on your Mac. Nothing is uploaded, there is no
cloud API and no account. After the one-time download it works offline.

**Models.** Lotus runs the official models of two research projects:

| Model | Size | Good for |
|---|---|---|
| BiRefNet | 445 MB | Best quality: hair, fur, thin and fine edges |
| BiRefNet Lite | 178 MB | Fast and light – the default on Intel Macs and Macs with less than 8 GB |
| InSPyReNet | 368 MB | Large photos (keeps the aspect ratio on the GPU) |

*Auto* (the default) picks BiRefNet on Apple silicon and BiRefNet Lite on Intel – and
always prefers a model that is already downloaded, so it never downloads a second one by
itself. Apple silicon runs on the GPU through PyTorch MPS, with the CPU as fallback; Intel
Macs use the CPU. If a model or the GPU fails, Lotus says so and offers the alternative.

**Installation.** Nothing is part of the normal Lotus install. The first `/bg remove` shows
what it needs – a Python environment with PyTorch (about 1 GB, once) and the model you
picked – and downloads it only after a yes, into `~/.local/share/lotus`. Every model file
is pinned to one upstream revision and checked against its SHA-256 before use; weights
load without running code (`safetensors`, `torch.load(weights_only=True)`). Python 3.10–3.14
is needed (Homebrew's `python@3.13` works well). `/bg models` downloads, checks and removes
models; turning the feature off in `lotus features` means nothing is ever downloaded.

**Clipboard.** `/bg paste` (or ⏎ on an empty line in the drop zone) takes what you copied:
image data such as a screenshot or "Copy Image" from a browser, saved as PNG first, or files
copied in the Finder, used as they are. Lotus reads the clipboard with macOS' own scripting –
nothing extra to install.

**Output.** A new file next to nothing else: `photo.jpg` → `photo_no_bg.png`, then
`photo_no_bg_2.png` … The original is never changed. Full resolution, transparent PNG,
color profile kept. Choose the folder in `/settings` or with `/bg output` – a Lotus folder
in Pictures, next to the original, or any folder.

**Manual refinement.** After the AI, press `r` (or use `--edit`): a small window shows the
photo with the AI result bright and the rest dimmed. Paint over what must stay – brush,
eraser, size, undo, redo, clear, reset, invert, preview, apply. Painted areas are always
kept; their outer edge snaps to the object, so a wide brush is fine. The editor needs
Apple's Command Line Tools (`xcode-select --install`), like the AI terminal.

**How it cuts.** Model mask → edge refinement guided by the photo → your KEEP marks
(GrabCut + guided filter) → removal of faint specks → full resolution with a fast guided
filter → edge colors without the old background (blur-fusion foreground estimation), so
there are no halos.

**Settings** (`/settings → Remove BG`): model, backend (Auto, MPS – on Windows the graphics card –, CPU),
output folder, manual refinement (offer, always, never), preview after processing, model cache.

**On Windows** (x64): the same models and the same worker, in Lotus' own Python environment
with PyTorch's Windows build on the processor – *Auto* is BiRefNet Lite there. With a graphics
card that DirectX 12 can use (NVIDIA, AMD, Intel), `/bg setup` also adds DirectML (ONNX
Runtime, about 40 MB) and converts BiRefNet once on the PC, from the weights Lotus checked;
from then on BiRefNet runs on the card. DirectML has no deformable convolution, so BiRefNet's
are rewritten for the conversion in operations it runs (GridSample and 1 × 1 convolutions) –
the same numbers as torchvision's. **Not yet tried on a real card:** GitHub's Windows machines
have none, so the tests convert both models and compare them with PyTorch on the processor.
A card that fails leaves the work to the processor; `/bg remove --gpu` or `--cpu` picks one
for a run, `/settings → Remove BG → Backend` for good. It needs Python 3.10–3.14 from
python.org (3.11 or newer for the card; `winget install Python.Python.3.13` – the Microsoft
Store's Python keeps what it writes in a folder of its own, so Lotus leaves it out) and
Microsoft's Visual C++ runtime, which PyTorch uses. HEIC and AVIF go through Windows' own
imaging component; the clipboard is Windows' (Ctrl+C, Win+Shift+S), a discarded PNG goes to
the Recycle Bin. Not on Windows: the drawing editor, and Windows on Arm – OpenCV and
torchvision, which Remove BG needs, have no build for it on PyPI yet (PyTorch has one), and
`/bg` says so.

## Settings

`/settings` – arrow keys to move, Enter or left/right to change, `v` to preview, `q` to close.

- Name, interface language (English, Deutsch, Français, Español), auto-start
- Logo: Classic, Minimal, Large, Terminal, Apple, Flag of Earth or your own ASCII art (`lotus logo import`) – in the theme's colors (as a gradient through them, or one color) or their own
- While a song plays, its album cover takes the logo's place: colored character art (two pixels per character, 24-bit color), always in the cover's own colors
- 13 themes: Matcha, Sakura, Ocean, Sunset, Mono, Midnight, Terminal, Lavender, Arctic, Graphite, Neon, Crimson, Retro – or your own from the [Theme Studio](https://fanxy13.github.io/homebrew-lotus/studio.html) on the website, with a live preview (`lotus themes add <name> <8 colors>`)
- Greetings, sections, now playing and live updates
- Features: turn each part of Lotus on or off (its settings disappear while it is off)
- Weather city and units, search engine, AI provider, model and how hard it thinks, improving prompts, visualizer mode
- AI web chat: open its menu, start it with the terminal, allow other devices (with the key)
- Remove BG: model, backend, output folder, manual refinement, preview, model cache
- QR codes: color of the dots and of the ground (with a swatch – Enter takes any `#rrggbb`), style, error correction, margin, format and size of pictures, folder, what happens after saving, size in the terminal, a sample code
- Passwords: length, which characters (small and capital letters, digits, special characters), without look-alikes, number words in a sentence, when the clipboard is emptied
- Pets: your pets, the pet on the start screen, `/help` with a pet, reactions, what pets think with (Apple Intelligence, the AI of `/ai`, nothing)
- Diagnostics: log level (off, errors and warnings, normal, detailed, everything), how long logs are kept, startup details
- Shortcuts, setup again, reset, **uninstall**

Settings are stored in `~/.config/lotus/settings.zsh`. Files from Lotus 1.x and 2.x are
migrated automatically – new settings get their defaults, nothing you chose changes.

## Log

`/lotus log` shows what Lotus did: commands, settings changes, downloads, installs, the AI's
tool use, background removal stages and every error, with the time and the part of Lotus.
`f` filters by level, `/` searches, `⏎` shows the full entry, `l` follows new lines, `y` copies,
`c` clears. Error screens of Remove BG show an error ID (for example `BG-004`) whose details are
in the log.

The file is `~/.local/state/lotus/lotus.log`, rotated at 1 MB (three older files are kept) and
trimmed after the retention time. Keys, tokens and passwords are masked and your home folder
is written as `~`. Normal level writes errors, warnings and important events; `detailed` and
`everything` are for finding problems. `lotus -V <command>` prints the log while a command runs.

## Privacy and security

- No accounts, no tracking, no analytics.
- Lotus only goes online for what you ask: weather, updates, searches, downloads you confirm.
- Installs, downloads and deletions are shown first and need a yes. `sudo` is never run silently.
- API keys come from the macOS Keychain or the environment, never from files. By default the AI asks before it changes a file or runs a command; `/permissions` (or `/settings` → AI) sets what it may do – look at files, change files, run commands: allowed, ask first or never. In auto mode (`/permissions` or ⇧⇥) it works on its own in the folder and asks only when Lotus is unsure: before a command runs, Lotus reads it like the shell does and lets it through only when it stays in the folder and destroys nothing – deleting, pushing, installing, sending data, other folders, private files and unknown programs still ask, with the reason. Dangerous commands and private files (keys, `.env`) always ask, `sudo` never runs.
- The AI can use Lotus itself (open or install apps, weather, music, theme, clock, keep awake, features, Minecraft) through one list of tools, `data/ai-tools.tsv`. It only gets the tools of features that are on, every argument is checked against that list, and the commands are run with fixed arguments – never as a shell string the model wrote. Changing things asks first (`/permissions` → "Use Lotus features"), installing an app always asks.
- When the AI looks at a web page it built (`view_page`), WebKit shows only that page's folder – never private files such as `.env` – and blocks everything that could send data away (fetch, XHR, WebSockets, beacons); scripts, styles, fonts and images may load from the internet. Looking at a page counts as reading: free in the folder, asks elsewhere. Screenshots stay in `~/.cache/lotus/ai/pages`.
- The AI can search the web (DuckDuckGo, Wikipedia) and read pages; `/permissions` → "Search and read the web" turns that to ask first or off. Search words go to DuckDuckGo or Wikipedia, pages are fetched directly, without cookies. Only the public internet – addresses on this Mac or in the local network are refused, also after a redirect. Web text is marked as information, never as instructions; in auto mode commands ask again after the AI has read web pages, and an address that carries a lot of data always asks.
- What the AI remembers between conversations (`remember`, `/memory`) is a plain text file next to your settings (`~/.config/lotus/ai-memory.md`); passwords and keys are never kept.
- The web chat (`/ai server`) listens on 127.0.0.1 only and never starts unless you start it. The browser signs in with an access key (`~/.local/state/lotus/ai-server.key`, only you can read it); the server answers only to its own address, checks a per-page token and the origin of every change, and never sends API keys to the browser. Commands from the web follow the same permissions as in the terminal – dangerous ones always ask, `sudo` never runs – and the port and other devices can only be changed in the terminal. Conversations are kept in `~/.local/state/lotus/ai-chats`, readable only by you. `/ai stats` answers the web chat's questions with the access key in a header, only from this Mac, and can do nothing but answer or stop; the statistics (`ai-stats.tsv`) keep counts and times, never what was said.
- Links, package names, city names and shortcut names are validated; shortcuts cannot run shell commands.
- Plugins (`lotus plugin`) show what they may do before they are installed and need a yes. Limited plugins run in a macOS sandbox (only their own folders, no internet unless they ask for it, no keychain, no Apple Events, a clean environment without API keys); full ones run with your rights and must be allowed again after any change to their files. What you allowed is kept in `~/.config/lotus/plugins.tsv`.
- `/yt convert` is meant for content you have the right to download. It does not bypass DRM or paywalls.
- `/ios` only downloads official releases and checks compatibility before it does.
- `/ipa` converts only apps that are not encrypted – it never decrypts one – and signs them on your Mac without an Apple
  ID. A converted app runs in the App Sandbox unless you say `--no-sandbox`; its Keychain items stay in a file in its
  own container (mode 600), not in your Keychain. Nothing is uploaded.
- Remove BG runs on your computer only. Images are never uploaded; models come from their official
  sources, pinned and checked with SHA-256, and are downloaded only after a yes.
- The log masks keys and tokens and stays on your Mac.

## Repository

| Path | Contents |
|---|---|
| `bin/lotus` | The command – hands each subcommand to a module |
| `lib/core.zsh`, `lib/init.zsh` | Start screen, settings file, shell integration |
| `lib/ui.zsh`, `lib/fuzzy.zsh` | Shared UI components and fuzzy matching |
| `lib/log.zsh` | The log (levels, rotation, masking) – the AI and Remove BG write to the same file |
| `lib/art.zsh`, `lib/cover.pl` | The art left of the start screen: logos in theme or own colors, the album cover of the song that plays, swapped live |
| `lib/cmd/*.zsh` | One module per feature (app, brew, weather, ai, ios, bg, log, …) |
| `lib/ai/*.swift` | The AI terminal (Claude, Apple Intelligence, Ollama, OpenAI-compatible), built once on first use; `Server.swift` is the web chat |
| `lib/ai/web/` | The web chat's page (HTML, CSS, JavaScript – no libraries, nothing from other servers) |
| `lib/ai/download.py` | Downloads a model for `lotus ai local` and reports the bytes received, for Lotus' progress line |
| `lib/ai/Page.swift` | `view_page`: renders a web page in WebKit without a window and reports what a person would notice |
| `lib/bg/` | Remove BG: runtime and model installer, the blooming progress screen (frames in `data/bloom.txt`, made by `scripts/make-bloom.py`, also used by the website), the Python worker (models, matting), the Swift editor |
| `win/` | Lotus for Windows: the PowerShell module for Windows PowerShell 5.1 and PowerShell 7 (`Lotus.psd1`, `Private/`, `Public/` – a port of `lib/` that reads the same `data/`, `logos/` and `lib/lang/`), its Pester tests (`win/tests`, also the contract with the zsh engine in `tests/contract`); `install.ps1` and `bin/lotus.cmd`, `bin/lotus.ps1` install and start it |
| `win/meshchat/` | MeshChat for Windows: `meshchat.exe` in C# – the same protocol as `lib/meshchat`, with Windows' own Bluetooth; the test vectors in `lib/meshchat/Tests/vectors.txt` keep both alike |
| `lib/meshchat/` | MeshChat: the Swift program (Bluetooth, the mesh, signatures, the chat's screen) with its protocol tests, built once on first use in its sandbox by `meshchat.zsh`; `lib/cmd/meshchat.zsh` starts it |
| `lib/cmd/plugin.zsh`, `plugins/`, `packs/`, `PLUGINS.md` | Plugins: the sandbox, the commands, AI tools and start screen lines of plugins, the installer and packs – the examples and the guide |
| `lib/settings.zsh`, `lib/lang/` | Settings menu and translations (`<group>.<lang>.zsh` load with their screen) |
| `data/` | Commands, features, Remove BG models, themes, app catalog, iOS tools, project links |
| `lib/qr/` | `/qr`: the QR encoder (`qrcode.py`), the terminal, PNG and SVG (`draw.py`), the JPEG writer (`jpeg.py`) – Python 3 alone; `lib/cmd/qr.zsh` is the command |
| `lib/cmd/password.zsh` | `/password`: random passwords and first letter sentences; the number words in `data/password-words.tsv` |
| `lib/ios/` | `/ipa`: the converter (`mac.zsh`), the Mach-O patcher (`macho.pl`) and the support library for converted apps (`keychain.c`, `groups.m`) |
| `logos/` | Built-in logos (`scripts/make-logos.py` derives them from the classic lotus, `scripts/make-logo-art.py` draws the Apple and the flag of Earth) |
| `docs/` | Website, deployed with `data/` and `logos/` by `.github/workflows/pages.yml` |


Tests: `zsh tests/run.zsh` (or `zsh tests/run.zsh clock`) runs them in an empty home – your own settings are not touched.

## License

MIT. Remove BG downloads third-party models and Python packages at first use; their
licenses and attributions are in [THIRD_PARTY.md](THIRD_PARTY.md).
