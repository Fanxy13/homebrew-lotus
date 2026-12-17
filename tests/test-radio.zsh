# /radio: the player (lib/radio/Radio.swift) built with its Info.plist and named "Lotus Radio", the directory (a fake
# radio-browser.info, tests/fake-radio.py), stations that play for real – a silent AAC stream from 127.0.0.1 with song
# titles, at volume 0 – pause, volume, sleep timer, your stations, next and previous, the songs, a station that never
# plays, a playlist, the AI tools, /pause and /np handing over to the radio, the texts in every language, Windows and Linux
source $LOTUS_ROOT/lib/core.zsh
source $LOTUS_ROOT/lib/ui.zsh
lotus_load
plain() { sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g' }

# --- the parts every system has: the texts, Windows ---
typeset -A keys=()
local l k
for l in en de fr es; do
  keys[$l]=${(j: :)${(ok)$(zsh -c 'typeset -A LOTUS_L; source $1; print -r -- ${(k)LOTUS_L}' _ $LOTUS_ROOT/lib/lang/radio.$l.zsh)}}
done
for l in de fr es; do check_eq "the radio texts: $l has every key of en" "${keys[$l]}" "${keys[en]}"; done
local -a used=(${(f)"$(grep -ho 'LOTUS_L\[rd_[a-z_]*\]' $LOTUS_ROOT/lib/cmd/radio.zsh $LOTUS_ROOT/lib/settings.zsh | sed 's/LOTUS_L\[//; s/\]//' | sort -u)"})
local -a missing=()
for k in $used; do [[ " ${keys[en]} " == *" $k "* ]] || missing+=($k); done
check_eq "every text the radio uses is there" "${missing[*]}" ""
for l in de fr es; do check "the feature has a name in $l" grep -q "feat_radio" $LOTUS_ROOT/lib/lang/$l.zsh; done
check "Windows says the radio is for macOS" grep -q "radio     = @('The radio (/radio) is for macOS" $LOTUS_ROOT/win/Public/lotus.ps1
check "the radio is a feature of its own" grep -q $'^radio\tInternet Radio\tradio\t' $LOTUS_ROOT/data/features.tsv
check "/radio is a slash command" grep -q $'^Radio\t/radio\tradio\t' $LOTUS_ROOT/data/commands.tsv
check "the settings know the radio" eval '(( ${LOTUS_KEYS[(Ie)LOTUS_RADIO_VOLUME]} && ${LOTUS_KEYS[(Ie)LOTUS_RADIO_COUNTRY]} && ${LOTUS_KEYS[(Ie)LOTUS_RADIO_SLEEP]} ))'
check_eq "the radio starts at 60 %" "$LOTUS_RADIO_VOLUME" 60

# elsewhere the command says that it is for macOS, and does nothing else
local out=$( (LOTUS_OS=linux; source $LOTUS_ROOT/lib/cmd/radio.zsh; lotus_cmd_radio radio srf 3) 2>&1 | plain)
check_has "on Linux: macOS only" "$out" "The radio is for macOS for now"

onlyon macos "the radio plays with AVFoundation" || return 0
if ! lotus_can_swift; then print -r -- "  · skipped: no Command Line Tools to build the player"; return 0; fi

# --- the fake directory and stations ---
local fake=$HOME/fake
mkdir -p $fake $HOME/.config/lotus
silence() {   # <file.wav> <seconds>
  python3 -c 'import sys, wave
w = wave.open(sys.argv[1], "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(44100)
w.writeframes(b"\0\0" * int(44100 * float(sys.argv[2]))); w.close()' $1 $2
}
silence $fake/s.wav 6
afconvert -f adts -d aac -b 64000 $fake/s.wav $fake/silence.aac
check "a silent AAC stream for the stations" test -s $fake/silence.aac
python3 $LOTUS_ROOT/tests/fake-radio.py $fake $fake/port 2>$fake/server.log &
local -i fakepid=$!
trap "kill $fakepid 2>/dev/null" EXIT    # also when the test stops halfway
local -i i
for (( i = 0; i < 300; i++ )); do [[ -s $fake/port ]] && break; kill -0 $fakepid 2>/dev/null || break; sleep 0.1; done
check "the stand-in for radio-browser.info starts" test -s $fake/port
if [[ ! -s $fake/port ]]; then
  sed 's/^/      /' $fake/server.log
  return 0
fi
local port=$(<$fake/port)
export LOTUS_RADIO_API=http://127.0.0.1:$port
# never a sound: volume 0 (and the stream is silence anyway)
print -r -- "LOTUS_CONFIGURED=1
LOTUS_RADIO_VOLUME=0
LOTUS_RADIO_COUNTRY=CH" >| $HOME/.config/lotus/settings.zsh
local state=$HOME/.local/state/lotus/radio
lotus() { zsh $LOTUS_ROOT/bin/lotus "$@" 2>&1 | plain }
now() { sed -n "s/^$1=//p" $state/now 2>/dev/null }
wait_for() {   # <key> <value> – up to 8 seconds
  local -i j
  for (( j = 0; j < 80; j++ )); do [[ $(now $1) == $2 ]] && return 0; sleep 0.1; done
  return 1
}
cleanup() {
  lotus radio stop >/dev/null
  local p
  for p in $(pgrep -f "lotus-radio-[0-9]* play .* --dir $state" 2>/dev/null); do kill $p 2>/dev/null; done
  kill $fakepid 2>/dev/null
}

# --- the program ---
out=$(lotus radio help)
check_has "help: the commands" "$out" "/radio sleep 30"
out=$(lotus radio search test)
local bin=($HOME/.cache/lotus/bin/lotus-radio-<->(N))
check "the player was built" test -x "$bin[1]"
check "it carries its Info.plist (App Transport Security lets http:// stations in)" eval "otool -s __TEXT __info_plist $bin[1] | grep -q '[0-9a-f]'"
check_has "and is signed as Lotus Radio" "$(codesign -dv $bin[1] 2>&1)" "Identifier=Lotus Radio"

# --- the directory ---
check_has "search: a numbered list" "$out" " 1  Test Station"
check_has "search: country, codec, bitrate" "$out" "CH · AAC · 64 kbit/s"
check "search: the same stream once" eval '(( $(print -r -- $out | grep -c "Test Station") == 1 ))'
check_has "search: a tab in a name becomes a space" "$(lotus radio search station)" "Other Station"
local log=$(<$fake/requests.log)
check_has "search: broken stations left out" "$log" "hidebroken=true"
check_has "search: Lotus says who it is" "$log" " Lotus/$LOTUS_VERSION"
out=$(lotus radio top)
check_has "top: the stations of the country of the settings" "$out" "Popular in"
check_has "top: asked for CH" "$(<$fake/requests.log)" "countrycode=CH"
out=$(lotus radio genre jazz)
check_has "genre: by genre" "$out" "Other Station"
out=$(zsh $LOTUS_ROOT/bin/lotus ai-tool radio_find test 2>&1)
check_has "AI: radio_find" "$out" "- Test Station (CH · AAC · 64 kbit/s) – pop, test"
out=$(lotus radio url ftp://example.com/x)
check_has "url: only http and https" "$out" "not a stream link"
out=$(lotus radio nothing like this)
check_has "no station with that name" "$out" "No station called"
the_end() {   # the directory gone: it says so (it stops the stand-in, so it is the last check)
  kill $fakepid 2>/dev/null
  out=$(lotus radio jazz music)
  check_has "no directory: it says so" "$out" "radio-browser.info does not answer"
  cleanup
}

# --- playing needs the Mac's sound output: AVPlayer waits for it. A CI Mac may have none, and a sound system that hangs
# makes every player wait (afplay too). Then the checks of playing are left out, and it says so ---
silence $fake/blip.wav 0.3
afplay -v 0 $fake/blip.wav >/dev/null 2>&1 &
local -i ap=$! sound=0
for (( i = 0; i < 50; i++ )); do kill -0 $ap 2>/dev/null || break; sleep 0.1; done
if kill -0 $ap 2>/dev/null; then kill $ap 2>/dev/null; else wait $ap && sound=1; fi
if (( ! sound )); then
  print -r -- "  · skipped: playing – this Mac's sound output does not answer (afplay did not play 0.3 s of silence in 5 s)"
  the_end
  return 0
fi

out=$(lotus radio test station)
check_has "/radio <name> plays the best match" "$out" "▶ Test Station"
check_eq "it plays" "$(now state)" playing
check_eq "at the volume of the settings" "$(now volume)" 0
check "the song title comes" wait_for title "Test Artist - Test Song"
check_has "the song is kept" "$(<$state/history.tsv 2>/dev/null)" $'\tTest Station\tTest Artist - Test Song'
check_has "radio-browser.info hears of the play" "$(<$fake/requests.log)" "/json/url/u-test"
out=$(lotus radio now)
check_has "now: the station" "$out" "Test Station"
check_has "now: the song" "$out" "Test Artist - Test Song"
local pid=$(now pid)
check_eq "it runs on its own (a session of its own: closing the terminal does not stop it)" "$(ps -o pgid= -p $pid | tr -d ' ')" "$pid"

out=$(lotus radio pause)
check_has "pause" "$out" "Paused: Test Station"
check_eq "pause: the player is paused" "$(now state)" paused
out=$(lotus radio play)
check "play: it goes on" wait_for state playing
out=$(lotus radio vol 25)
check_has "vol 25" "$out" "25 %"
check "vol: the player hears it" wait_for volume 25
check "vol: kept in the settings" grep -q "LOTUS_RADIO_VOLUME='25'" $HOME/.config/lotus/settings.zsh
out=$(lotus radio vol -30)
check_has "vol -30 stops at 0" "$out" " 0 %"
check "vol: back at 0" wait_for volume 0
out=$(lotus radio vol loud)
check_has "vol: a word is no volume" "$out" "is no volume"
out=$(lotus radio sleep 20)
check_has "sleep 20" "$out" "stops in 20 min"
check "sleep: the player has the time" eval '(( $(now sleep) > EPOCHSECONDS + 1100 ))'
out=$(lotus radio sleep off)
check "sleep off" wait_for sleep 0
out=$(lotus radio sleep soon)
check_has "sleep: a word is no time" "$out" "is not a time"

# --- your stations ---
out=$(lotus radio fav)
check_has "fav: the station that plays" "$out" "Test Station is your station number 1"
out=$(lotus radio fav)
check_has "fav: only once" "$out" "already your station number 1"
out=$(lotus radio fav slogan)
check_has "fav <name>: found and saved" "$out" "Slogan FM is your station number 2"
out=$(lotus radio list)
check_has "list: numbered" "$out" " 2  Slogan FM"
check_has "list: the one that plays is marked" "$out" "▶  1  Test Station"
out=$(lotus radio next)
check_has "next: your next station" "$out" "▶ Slogan FM"
check "a station's own name is no song" eval 'sleep 2.5; [[ -z $(now title) && $(now state) == playing ]]'
out=$(lotus radio next)
check_has "next: around to the first" "$out" "▶ Test Station"
out=$(lotus radio previous)
check_has "previous" "$out" "▶ Slogan FM"
out=$(lotus radio 1)
check_has "/radio 1: your number 1" "$out" "▶ Test Station"
out=$(lotus radio 7)
check_has "/radio 7: there is none" "$out" "no station number 7"
check "only one player at a time" eval '(( $(pgrep -f "lotus-radio-[0-9]* play .* --dir $state" | wc -l) == 1 ))'
out=$(lotus radio unfav 2)
check_has "unfav 2" "$out" "Removed from your stations: Slogan FM"
check "unfav: gone from the file" eval '! grep -q "Slogan FM" $HOME/.config/lotus/radio.tsv'

# --- /pause and /np hand over to the radio, when macOS names it as the player ---
if [[ -z $CI ]] && $LOTUS_FF --logo none -s media --format json 2>/dev/null | grep -q '"Lotus Radio"'; then
  out=$(lotus audio now)
  check_has "/np: the radio's card" "$out" "STATION"
  out=$(lotus audio pause)
  check_has "/pause: pauses the radio itself" "$out" "Paused: Test Station"
  lotus audio play >/dev/null
  check "/play: goes on" wait_for state playing
else
  print -r -- "  · skipped: macOS does not show the radio as the player here (CI)"
fi

# --- the AI tools ---
out=$(zsh $LOTUS_ROOT/bin/lotus ai-tool radio_now 2>&1)
check_has "AI: radio_now" "$out" "Playing: Test Station"
check_has "AI: radio_now with the songs" "$out" "Test Artist - Test Song (on Test Station)"
out=$(zsh $LOTUS_ROOT/bin/lotus ai-tool radio_control quieter 2>&1)
check_has "AI: radio_control, without colors" "$out" "Volume"
check "AI: no escape codes" eval '[[ $out != *$'"'"'\e'"'"'* ]]'

# --- a playlist link, a station that never plays, stop ---
out=$(lotus radio url http://127.0.0.1:$port/list.pls My Playlist)
check_has "url: a .pls is opened to its stream" "$out" "▶ My Playlist"
check_eq "url: the stream inside" "$(now url)" "http://127.0.0.1:$port/stream"
out=$(lotus radio dead radio)
check_has "a station that never plays says so" "$out" "Dead Radio does not play"
check_has "with the reason" "$out" "not found"
check "and leaves no player behind" eval '! pgrep -f "lotus-radio-[0-9]* play .* --dir $state" >/dev/null'
check "and no state" test ! -e $state/now
out=$(lotus radio)
check_has "/radio without a terminal: what plays" "$out" "No radio is playing"
out=$(lotus radio play)
check_has "play: the last station again" "$out" "Dead Radio"
lotus radio test station >/dev/null
out=$(lotus radio stop)
check_has "stop" "$out" "Stopped: Test Station"
check "stop: the player is gone" eval '! pgrep -f "lotus-radio-[0-9]* play .* --dir $state" >/dev/null'
out=$(lotus radio stop)
check_has "stop again: nothing plays" "$out" "No radio is playing"
the_end
