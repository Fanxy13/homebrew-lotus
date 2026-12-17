# lotus radio – internet radio: the stations of radio-browser.info (a free directory, tens of thousands of them),
# played in the background
#   /radio                       the radio: your stations, the most listened in your country, a search, the songs
#   /radio <name>                plays the station that fits best – one of yours first, then radio-browser.info
#   /radio <number>              your station with that number (/radio list)
#   /radio search <words>        everything that fits, to choose from · /radio top [country] · /radio genre <genre>
#   /radio stop · pause · play · now · next · previous
#   /radio vol [0–100|+|-]       louder, quieter – kept for next time
#   /radio sleep [minutes|off]   stops by itself, getting quieter at the end
#   /radio fav [name] · unfav [name] · list    your stations ($LOTUS_CONF/radio.tsv)
#   /radio history · /radio url <stream link> [name] · /radio settings · /radio help
# The sound comes from lib/radio/Radio.swift (lotus-radio), built once like the other Swift parts of Lotus: it plays on
# when the terminal closes, shows in Control Center and in Lotus' "now playing", and the media keys control it. It
# talks with this file through $LOTUS_STATE/radio (the top of Radio.swift says how). macOS only for now.

typeset -g RADIO_DIR=$LOTUS_STATE/radio RADIO_FAVS=$LOTUS_CONF/radio.tsv RADIO_CACHE=$LOTUS_CACHE/radio
typeset -g RADIO_BIN=
typeset -gi RADIO_QUIET=0 RADIO_SCREEN=0 RADIO_TTY=0

lotus_cmd_radio() {
  [[ $1 == radio ]] && shift
  local LOTUS_LOG_COMP=radio a
  lotus_lang_group radio
  if [[ $LOTUS_OS != macos ]]; then
    ui_error "$LOTUS_L[rd_mac_only]" "$LOTUS_L[rd_mac_only_why]"
    return 1
  fi
  local -a args=()
  for a in "$@"; do [[ $a == (-q|--quiet) ]] && RADIO_QUIET=1 || args+=("$a"); done
  set -- "${args[@]}"
  [[ -t 1 ]] && ui_has_tty && (( ! RADIO_QUIET )) && RADIO_TTY=1
  case $1 in
    '')                          radio_main ;;
    help|-h|--help)              radio_help ;;
    stop|off)                    radio_stop ;;
    pause)                       radio_pause pause ;;
    play|resume|on)              if (( $# > 1 )); then shift; radio_play_words "$*"; else radio_pause play; fi ;;
    toggle)                      radio_pause toggle ;;
    now|status|np)               radio_now ;;
    vol|volume)                  radio_volume "$2" ;;
    louder|up|+)                 radio_volume + ;;
    quieter|down|-)              radio_volume - ;;
    sleep|timer)                 radio_sleep "$2" ;;
    next|skip)                   radio_step 1 ;;
    previous|prev|back)          radio_step -1 ;;
    fav|favorite|add|save|keep)  shift; radio_fav_add "$*" ;;
    unfav|remove|rm|delete)      shift; radio_fav_del "$*" ;;
    list|favs|favorites|mine|stations) radio_list ;;
    history|songs|heard)         radio_history ;;
    search|find)                 shift; radio_search "$*" ;;
    top|popular)                 radio_top "$2" ;;
    genre|tag)                   shift; radio_genre "$*" ;;
    url|stream|link)             shift; radio_url "$@" ;;
    settings|config)             source $LOTUS_ROOT/lib/settings.zsh; lotus_settings_ui radio ;;
    <->)                         radio_play_number $1 ;;
    http://*|https://*)          radio_url "$@" ;;
    *)                           radio_play_words "$*" ;;
  esac
}

# ── The program ───────────────────────────────────────────────

# lotus-radio, built once with the Command Line Tools and signed as "Lotus Radio": the name that Control Center and
# Lotus' "now playing" show is the signing identifier → RADIO_BIN
radio_bin() {
  [[ -n $RADIO_BIN && -x $RADIO_BIN ]] && return 0
  local src=$LOTUS_ROOT/lib/radio sum
  sum=$(cat $src/Radio.swift $src/Info.plist | cksum)
  if [[ ! -x $LOTUS_CACHE/bin/lotus-radio-${sum%% *} ]]; then
    if ! lotus_can_swift; then
      ui_error "$LOTUS_L[rd_need_clt]" "$LOTUS_L[rd_need_clt_why]" "xcode-select --install"
      return 1
    fi
    (( RADIO_QUIET || RADIO_SCREEN )) || ui_step "$LOTUS_L[rd_building]"
  fi
  if ! lotus_swift_build lotus-radio $src/Radio.swift $src/Info.plist; then
    ui_error "$LOTUS_L[rd_build_failed]" "" "$LOTUS_CACHE/lotus-radio-build.log"
    return 1
  fi
  RADIO_BIN=$REPLY
  if [[ ! -e $RADIO_BIN.named ]]; then
    codesign -f -s - -i 'Lotus Radio' $RADIO_BIN >/dev/null 2>&1 && : >| $RADIO_BIN.named
  fi
  return 0
}

# lotus-radio find|click|region with the server that answered last → its output, its status
radio_ask() {
  radio_bin || return 1
  zf_mkdir -p $RADIO_CACHE 2>/dev/null
  local verb=$1; shift
  $RADIO_BIN $verb --cache $RADIO_CACHE/server --agent "Lotus/$LOTUS_VERSION" ${LOTUS_RADIO_API:+--api} $LOTUS_RADIO_API "$@" 2>/dev/null
}

# ── What plays ────────────────────────────────────────────────

# The radio that plays → RADIO_NOW[pid state name title url since volume sleep error uuid cc codec bitrate favicon
# homepage tags]; status 1 when none plays. A file whose program is gone is removed (not with "keep": radio_play reads
# the reason of a station that gave up).
radio_state() {
  typeset -gA RADIO_NOW=()
  local f=$RADIO_DIR/now line
  [[ -r $f ]] || return 1
  for line in "${(@f)$(<$f)}"; do RADIO_NOW[${line%%=*}]=${line#*=}; done
  if [[ $RADIO_NOW[pid] != <-> ]] || ! kill -0 $RADIO_NOW[pid] 2>/dev/null; then
    [[ $1 == keep ]] || { rm -f -- $f; RADIO_NOW=() }
    return 1
  fi
  [[ $RADIO_NOW[state] != error ]]
}

# Is this process number a lotus-radio (and not a program that got the number later)?
radio_alive() { [[ $1 == <-> ]] && [[ $(ps -o comm= -p $1 2>/dev/null) == */lotus-radio-* ]] }

# A command for the radio that plays (Radio.swift reads it on SIGUSR1)
radio_send() {
  radio_state || return 1
  print -r -- "$*" >> $RADIO_DIR/cmd && kill -USR1 $RADIO_NOW[pid] 2>/dev/null
}

# The station that plays, as a line of a list
radio_now_line() {
  REPLY="$RADIO_NOW[name]"$'\t'"$RADIO_NOW[url]"$'\t'"$RADIO_NOW[uuid]"$'\t'"$RADIO_NOW[cc]"$'\t'"$RADIO_NOW[codec]"
  REPLY+=$'\t'"$RADIO_NOW[bitrate]"$'\t'"$RADIO_NOW[favicon]"$'\t'"$RADIO_NOW[homepage]"$'\t'"$RADIO_NOW[tags]"
}

# Is this line (name url uuid …) the station that plays? The same id, or the same stream
radio_is_now() {
  [[ -n $RADIO_NOW[url] ]] || return 1
  local -a s=("${(@ps:\t:)1}")
  [[ -n $s[3] && $s[3] == $RADIO_NOW[uuid] ]] || [[ $s[2] == $RADIO_NOW[url] ]]
}

# ── Playing ───────────────────────────────────────────────────

# Plays a station – a line of a list: name, stream, uuid, country, codec, bitrate, logo, homepage, tags. The one that
# played stops (its sleep timer goes on with the new one). Waits until it plays or gives up – not with --quiet or in
# the radio's screen, which shows it as it happens. Status 1: it did not play.
radio_play() {
  local -a s=("${(@ps:\t:)1}")
  local name=${s[1]:-$s[2]} url=$s[2]
  if [[ $url != http(s|)://?* ]]; then
    ui_error "$LOTUS_L[rd_bad_url]" "$url"
    return 2
  fi
  radio_bin || return 1
  local -i sleep_at=0 pid
  radio_state && [[ $RADIO_NOW[sleep] == <-> ]] && (( RADIO_NOW[sleep] > EPOCHSECONDS )) && sleep_at=$RADIO_NOW[sleep]
  radio_kill
  zf_mkdir -p $RADIO_DIR
  rm -f -- $RADIO_DIR/now $RADIO_DIR/cmd
  local -a argv2=(play $url --dir $RADIO_DIR --name $name --volume ${LOTUS_RADIO_VOLUME:-60} --lotus $LOTUS_ROOT/bin/lotus
    --sleep $sleep_at --favicon "${s[7]:-}"
    --field "uuid=$s[3]" --field "cc=$s[4]" --field "codec=$s[5]" --field "bitrate=$s[6]" --field "favicon=$s[7]"
    --field "homepage=$s[8]" --field "tags=$s[9]")
  lotus_os_detach $RADIO_BIN "${argv2[@]}"
  pid=$!
  lotus_log INFO radio "Playing $name ($url)"
  print -r -- "$1" >| $RADIO_CACHE/last-station 2>/dev/null
  # radio-browser.info counts what is played – its list of the most listened is made of that
  [[ -n $s[3] ]] && { radio_ask click $s[3] >/dev/null 2>&1 &! } 2>/dev/null
  (( RADIO_QUIET || RADIO_SCREEN )) && return 0

  local -a spin=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  local -F t0=$EPOCHREALTIME
  local -i i=0 tty=0
  [[ -t 1 ]] && tty=1
  local d=$'\e['"$LOTUS_C[dim]m" a=$'\e['"$LOTUS_C[accent]m"
  (( tty )) && print -n $'\e[?25l'
  while (( EPOCHREALTIME - t0 < 20 )); do
    radio_state keep
    [[ $RADIO_NOW[state] == (playing|error) ]] && break
    kill -0 $pid 2>/dev/null || break
    (( tty )) && print -rn -- $'\r\e[K'"  ${a}${spin[i % 10 + 1]}${_UI_R} ${LOTUS_L[rd_connecting]//\%s/$name}"
    sleep 0.1
    (( i++ ))
  done
  (( tty )) && print -n $'\r\e[K\e[?25h'
  radio_state keep
  if [[ $RADIO_NOW[state] == playing ]]; then
    radio_playing_line
    return 0
  fi
  if [[ $RADIO_NOW[state] == (connecting|reconnecting) ]] && kill -0 $pid 2>/dev/null; then
    ui_info "${LOTUS_L[rd_still]//\%s/$name}"
    ui_dim "  /radio stop"
    return 0
  fi
  local why=${RADIO_NOW[error]:-$LOTUS_L[rd_no_answer]}
  radio_kill
  rm -f -- $RADIO_DIR/now
  lotus_log WARN radio "$name did not play: $why"
  ui_error "${LOTUS_L[rd_failed]//\%s/$name}" "$why" "${LOTUS_L[rd_failed_hint]//\%s/${name[1,40]}}"
  return 1
}

# "▶ Radio SRF 3  ·  song" and a dim line with the stream (after it started)
radio_playing_line() {
  local a=$'\e[1;'"$LOTUS_C[accent]m" d=$'\e['"$LOTUS_C[dim]m"
  print -r -- "  ${a}▶${_UI_R} ${_UI_B}$RADIO_NOW[name]${_UI_R}${RADIO_NOW[title]:+${d}  ·  ${_UI_R}$RADIO_NOW[title]}"
  radio_stream_text
  print -r -- "    ${d}${REPLY:+$REPLY · }$RADIO_NOW[volume] % · /radio stop · /radio fav${_UI_R}"
}

# "CH · AAC · 192 kbit/s" of the station that plays (or of a list line) → REPLY
radio_stream_text() {
  local cc=$RADIO_NOW[cc] codec=$RADIO_NOW[codec] br=$RADIO_NOW[bitrate]
  if [[ -n $1 ]]; then
    local -a s=("${(@ps:\t:)1}")
    cc=$s[4] codec=$s[5] br=$s[6]
  fi
  local -a parts=()
  [[ -n $cc ]] && parts+=($cc)
  [[ -n $codec && $codec != UNKNOWN ]] && parts+=($codec)
  [[ $br == <1-> ]] && parts+=("$br kbit/s")
  REPLY=${(j: · :)parts}
}

# Stops the radio that plays; waits until it faded out (a second at most)
radio_kill() {
  radio_state keep
  local pid=$RADIO_NOW[pid]
  radio_alive "$pid" || return 0
  kill -TERM $pid 2>/dev/null
  local -i i
  for (( i = 0; i < 20; i++ )); do kill -0 $pid 2>/dev/null || break; sleep 0.05; done
  kill -0 $pid 2>/dev/null && kill -KILL $pid 2>/dev/null
  return 0
}

radio_stop() {
  if ! radio_state; then
    ui_dim "$LOTUS_L[rd_nothing]"
    return 0
  fi
  local name=$RADIO_NOW[name]
  radio_kill
  rm -f -- $RADIO_DIR/now
  lotus_log INFO radio "Stopped $name"
  ui_info "${LOTUS_L[rd_stopped]//\%s/$name}"
}

# pause · play · toggle – with nothing playing, play brings the last station back
radio_pause() {
  if ! radio_state; then
    if [[ $1 != pause && -s $RADIO_CACHE/last-station ]]; then
      radio_play "$(<$RADIO_CACHE/last-station)"
      return
    fi
    ui_dim "$LOTUS_L[rd_nothing]"
    (( RADIO_QUIET )) || ui_dim "$LOTUS_L[rd_try]"
    return 1
  fi
  radio_send $1
  local -i i
  for (( i = 0; i < 10; i++ )); do
    sleep 0.05
    radio_state
    case $1 in
      pause) [[ $RADIO_NOW[state] == paused ]] && break ;;
      play)  [[ $RADIO_NOW[state] != paused ]] && break ;;
    esac
  done
  if [[ $RADIO_NOW[state] == paused ]]; then ui_info "${LOTUS_L[rd_paused]//\%s/$RADIO_NOW[name]}"
  else radio_playing_line; fi
}

# /radio <name>: one of your stations whose name has every word, else the best match of radio-browser.info
radio_play_words() {
  setopt localoptions extendedglob
  local q=${1## ##}
  q=${q%% ##}
  [[ -n $q ]] || { radio_main; return }
  radio_favs
  local line w
  local -i ok
  for line in $RADIO_FAV; do
    ok=1
    for w in ${=q}; do [[ ${(L)line%%$'\t'*} == *${(L)w}* ]] || { ok=0; break }; done
    (( ok )) && { radio_play "$line"; return }
  done
  radio_lookup "$q" || return
  radio_play "$RADIO_LIST[1]" || return
  (( ${#RADIO_LIST} > 1 && ! RADIO_QUIET )) && ui_dim "  ${${LOTUS_L[rd_not_the_one]//\%s/$q}//\%n/${#RADIO_LIST}}"
  return 0
}

# Stations of radio-browser.info for some words (by name, else by genre), the best first → RADIO_LIST.
# Status 1 with the error shown: none, or no server answered.
radio_lookup() {
  local q=$1
  (( RADIO_QUIET )) || { [[ -t 1 ]] && print -rn -- "  "$'\e['"$LOTUS_C[dim]m${LOTUS_L[rd_searching]//\%s/$q}"$_UI_R }
  radio_find name=$q limit=30
  local -i rc=$?
  (( rc == 0 && ${#RADIO_LIST} == 0 )) && { radio_find tag=$q limit=30; rc=$? }
  (( RADIO_QUIET )) || { [[ -t 1 ]] && print -n $'\r\e[K' }
  if (( rc )); then radio_offline; return 1; fi
  if (( ! ${#RADIO_LIST} )); then
    ui_error "${LOTUS_L[rd_none]//\%s/$q}" "" "$LOTUS_L[rd_none_hint]"
    return 1
  fi
  radio_rank "$q"
  return 0
}

radio_offline() { ui_error "$LOTUS_L[rd_offline]" "$LOTUS_L[rd_offline_why]" "https://www.radio-browser.info" }

# lotus-radio find <key=value…> → RADIO_LIST, one station per line (the same stream once); status 3: no server answered
radio_find() {
  typeset -ga RADIO_LIST=()
  local out line key
  radio_bin || return 1     # here, not in the $( ) below: what it says belongs on the screen, and RADIO_BIN stays
  out=$(radio_ask find "$@") || return
  local -A seen=()
  for line in "${(@f)out}"; do
    [[ $line == *$'\t'http(s|)://* ]] || continue
    key=${${(@ps:\t:)line}[2]}
    (( ${+seen[$key]} )) && continue
    seen[$key]=1
    RADIO_LIST+=("$line")
  done
  return 0
}

# The best first: the very name, then names that start with the words – else the most listened stay first
radio_rank() {
  local q=${(L)1} line n
  local -a exact=() starts=() rest=()
  for line in $RADIO_LIST; do
    n=${(L)line%%$'\t'*}
    if [[ $n == $q || $n == "radio $q" ]]; then exact+=("$line")
    elif [[ $n == $q* ]]; then starts+=("$line")
    else rest+=("$line"); fi
  done
  RADIO_LIST=("${exact[@]}" "${starts[@]}" "${rest[@]}")
}

radio_play_number() {
  radio_favs
  if (( $1 < 1 || $1 > ${#RADIO_FAV} )); then
    ui_error "${LOTUS_L[rd_no_number]//\%s/$1}" "" "${${#RADIO_FAV:#0}:+/radio list}${${#RADIO_FAV:#<1->}:+$LOTUS_L[rd_fav_how]}"
    return 2
  fi
  radio_play "$RADIO_FAV[$1]"
}

# /radio next · previous: the next of your stations (without any: of the list you chose from last)
radio_step() {
  local -i dir=$1 i=0 n
  radio_favs
  local -a list=("${RADIO_FAV[@]}")
  (( ${#list} )) || { [[ -s $RADIO_CACHE/last-list ]] && list=("${(@f)$(<$RADIO_CACHE/last-list)}") }
  list=(${list:#})
  n=${#list}
  if (( ! n )); then
    ui_warn "$LOTUS_L[rd_no_next]"
    return 1
  fi
  if radio_state; then
    local -i j
    for (( j = 1; j <= n; j++ )); do radio_is_now "$list[j]" && { i=j; break }; done
  fi
  if (( i )); then (( i = (i - 1 + dir + n) % n + 1 ))
  else (( i = dir > 0 ? 1 : n )); fi
  radio_play "$list[i]"
}

# /radio url <stream link> [name] – playlists (.pls, .m3u) are opened to the stream inside
radio_url() {
  local url=$1 name="${(j: :)@[2,-1]}"
  if [[ $url != http(s|)://?* ]]; then
    ui_error "$LOTUS_L[rd_bad_url]" "${url:-/radio url <link>}" "/radio url https://example.com/stream.mp3 My station"
    return 2
  fi
  if [[ ${(L)url} == *.(pls|m3u)(|\?*) ]]; then
    local list
    list=$(curl -fsSL -m 8 -A "Lotus/$LOTUS_VERSION" -- $url 2>/dev/null)
    local s=${${(M)${(f)list}:#(#i)(file[0-9]##=|)http(s|)://*}[1]}
    s=${s#*=}; s=${s%$'\r'}
    [[ $s == http(s|)://?* ]] || { ui_error "$LOTUS_L[rd_bad_list]" "$url"; return 1 }
    url=$s
  fi
  [[ -n $name ]] || { name=${url#*://}; name=${name%%[/:?]*} }
  radio_play "$name"$'\t'"$url" || return
  (( RADIO_QUIET )) || ui_dim "  $LOTUS_L[rd_url_keep]"
}

# ── Volume and sleep ──────────────────────────────────────────

radio_volume() {
  local v=$1
  local -i cur=${LOTUS_RADIO_VOLUME:-60} new
  radio_state && [[ $RADIO_NOW[volume] == <-> ]] && cur=$RADIO_NOW[volume]
  case $v in
    '')         radio_volume_line $cur; return 0 ;;
    +|up)       (( new = cur + 10 )) ;;
    -|down)     (( new = cur - 10 )) ;;
    +<->)       (( new = cur + ${v#+} )) ;;
    -<->)       (( new = cur - ${v#-} )) ;;
    <->|<->%)   new=${v%\%} ;;
    *)          ui_error "${LOTUS_L[rd_bad_volume]//\%s/$v}" "" "/radio vol 40 · /radio vol + · /radio vol -"; return 2 ;;
  esac
  (( new = new < 0 ? 0 : new > 100 ? 100 : new ))
  radio_state && radio_send volume $new
  if (( new != LOTUS_RADIO_VOLUME )); then LOTUS_RADIO_VOLUME=$new; lotus_save quiet; fi
  radio_volume_line $new
}

radio_volume_line() {   # <0–100>
  local -i n=$(( ($1 + 5) / 10 ))
  local d=$'\e['"$LOTUS_C[dim]m" k=$'\e['"$LOTUS_C[key]m"
  ui_info "${LOTUS_L[rd_volume]}  ${k}${${(l:n::x:)}//x/■}${d}${${(l:10-n::x:)}//x/·}${_UI_R} $1 %"
}

# /radio sleep [minutes|1h|off]: Radio.swift stops at that time and gets quieter in the last 20 seconds
radio_sleep() {
  setopt localoptions extendedglob
  local v=${(L)1}
  if ! radio_state; then
    ui_warn "$LOTUS_L[rd_nothing]"
    return 1
  fi
  local -i m
  case $v in
    off|0|stop|aus|no) radio_send sleep 0; ui_info "$LOTUS_L[rd_sleep_off]"; return 0 ;;
    '')               m=${LOTUS_RADIO_SLEEP:-30} ;;
    <->|<->m|<->min)  m=${v%%[^0-9]*} ;;
    <->h)             m=$(( ${v%h} * 60 )) ;;
    *)                ui_error "${LOTUS_L[rd_bad_sleep]//\%s/$1}" "" "/radio sleep 30 · /radio sleep 1h · /radio sleep off"; return 2 ;;
  esac
  (( m >= 1 && m <= 1440 )) || { ui_error "${LOTUS_L[rd_bad_sleep]//\%s/$1}" "" "/radio sleep 30 · /radio sleep 1h · /radio sleep off"; return 2 }
  local -i at=$(( EPOCHSECONDS + m * 60 ))
  radio_send sleep $at
  strftime -s REPLY '%H:%M' $at
  ui_info "${${LOTUS_L[rd_sleep_on]//\%s/$m}//\%t/$REPLY}"
}

# ── Your stations ─────────────────────────────────────────────

# $LOTUS_CONF/radio.tsv → RADIO_FAV, one line per station
radio_favs() {
  typeset -ga RADIO_FAV=()
  [[ -r $RADIO_FAVS ]] || return 0
  local line
  for line in "${(@f)$(<$RADIO_FAVS)}"; do
    [[ $line == \#* || $line != *$'\t'http* ]] && continue
    RADIO_FAV+=("$line")
  done
}

radio_favs_save() {
  zf_mkdir -p ${RADIO_FAVS:h}
  {
    print -r -- "# Your radio stations (lotus radio): name, stream, radio-browser.info id, country, codec, kbit/s, logo, homepage, genres"
    (( ${#RADIO_FAV} )) && print -rl -- "${RADIO_FAV[@]}"
  } >| $RADIO_FAVS.$$ && zf_mv -f $RADIO_FAVS.$$ $RADIO_FAVS
}

# The number of a station among yours (the same id, or the same stream) → REPLY; status 1 when it is not one of yours
radio_fav_find() {
  local -a s=("${(@ps:\t:)1}") f
  local -i i
  for (( i = 1; i <= ${#RADIO_FAV}; i++ )); do
    f=("${(@ps:\t:)RADIO_FAV[i]}")
    if [[ -n $s[3] && $f[3] == $s[3] ]] || [[ $f[2] == $s[2] ]]; then REPLY=$i; return 0; fi
  done
  REPLY=0
  return 1
}

# /radio fav [name]: without a name the station that plays
radio_fav_add() {
  local q=$1 line
  radio_favs
  if [[ -z $q ]]; then
    if ! radio_state keep || [[ -z $RADIO_NOW[url] ]]; then
      ui_warn "$LOTUS_L[rd_fav_none]"
      ui_dim "  $LOTUS_L[rd_fav_how]"
      return 1
    fi
    radio_now_line
    line=$REPLY
  else
    radio_lookup "$q" || return
    line=$RADIO_LIST[1]
  fi
  local name=${line%%$'\t'*}
  if radio_fav_find "$line"; then
    ui_dim "${${LOTUS_L[rd_fav_already]//\%s/$name}//\%n/$REPLY}"
    return 0
  fi
  RADIO_FAV+=("$line")
  radio_favs_save
  lotus_log INFO radio "Saved $name"
  ui_success "${${LOTUS_L[rd_fav_added]//\%s/$name}//\%n/${#RADIO_FAV}}"
}

# /radio unfav [name or number]: without one the station that plays
radio_fav_del() {
  local q=$1 line
  local -i i=0
  radio_favs
  if [[ -z $q ]]; then
    radio_state keep && { radio_now_line; radio_fav_find "$REPLY" && i=$REPLY }
  elif [[ $q == <-> ]]; then
    (( q >= 1 && q <= ${#RADIO_FAV} )) && i=$q
  else
    local -i j
    for (( j = 1; j <= ${#RADIO_FAV}; j++ )); do
      [[ ${(L)RADIO_FAV[j]%%$'\t'*} == *${(L)q}* ]] && { i=j; break }
    done
  fi
  if (( ! i )); then
    ui_warn "${LOTUS_L[rd_fav_missing]//\%s/${q:-${RADIO_NOW[name]:-?}}}"
    (( ${#RADIO_FAV} )) && ui_dim "  /radio list"
    return 1
  fi
  local name=${RADIO_FAV[i]%%$'\t'*}
  RADIO_FAV[i]=()
  radio_favs_save
  lotus_log INFO radio "Removed $name"
  ui_info "${LOTUS_L[rd_fav_removed]//\%s/$name}"
}

radio_list() {
  radio_favs
  radio_state
  ui_header "$LOTUS_L[rd_yours]" "${#RADIO_FAV}"
  if (( ! ${#RADIO_FAV} )); then
    ui_dim "$LOTUS_L[rd_yours_empty]"
    ui_dim "$LOTUS_L[rd_fav_how]"
    ui_blank
    return 0
  fi
  local d=$'\e['"$LOTUS_C[dim]m" a=$'\e['"$LOTUS_C[accent]m" mark
  local -i i
  for (( i = 1; i <= ${#RADIO_FAV}; i++ )); do
    radio_stream_text "$RADIO_FAV[i]"
    mark=' '
    radio_is_now "$RADIO_FAV[i]" && mark="${a}▶${_UI_R}"
    print -r -- "  $mark ${d}${(l:2:)i}${_UI_R}  ${RADIO_FAV[i]%%$'\t'*}${REPLY:+${d}  $REPLY${_UI_R}}"
  done
  ui_blank
  ui_dim "$LOTUS_L[rd_list_hint]"
  ui_blank
}

# ── Lists to choose from ──────────────────────────────────────

# The country of "Popular": the setting, else this Mac's region → REPLY (two letters)
radio_country() {
  setopt localoptions extendedglob
  local c=${(U)LOTUS_RADIO_COUNTRY}
  if [[ $c != [A-Z](#c2) ]]; then
    c=
    [[ -s $RADIO_CACHE/region ]] && c=$(<$RADIO_CACHE/region)
    if [[ $c != [A-Z](#c2) ]] && radio_bin; then
      c=${(U)$(radio_ask region)}
      [[ $c == [A-Z](#c2) ]] && print -r -- $c >| $RADIO_CACHE/region
    fi
  fi
  [[ $c == [A-Z](#c2) ]] || c=US
  REPLY=$c
}

# A country's name in the language of Lotus → REPLY (the code when macOS does not know it)
radio_country_name() {
  radio_bin || { REPLY=$1; return }
  REPLY=$(radio_ask region $1 $LOTUS_LANG)
  [[ -n $REPLY ]] || REPLY=$1
}

# The most listened stations of a country → RADIO_LIST (kept for six hours)
radio_top_list() {   # <country code>
  local f=$RADIO_CACHE/top-$1.tsv
  local -a st
  if [[ -s $f ]] && zstat -A st +mtime $f && (( EPOCHSECONDS - st[1] < 21600 )); then
    RADIO_LIST=("${(@f)$(<$f)}")
    return 0
  fi
  radio_find countrycode=$1 limit=60 || return
  (( ${#RADIO_LIST} )) && print -rl -- "${RADIO_LIST[@]}" >| $f
  return 0
}

radio_top() {
  setopt localoptions extendedglob
  local c=${(U)1}
  if [[ -z $c ]]; then radio_country; c=$REPLY
  elif [[ $c != [A-Z](#c2) ]]; then
    ui_error "${LOTUS_L[rd_bad_country]//\%s/$1}" "" "/radio top CH · /radio top DE · /radio top US"
    return 2
  fi
  if (( RADIO_TTY )); then radio_screen top "" $c; return; fi
  radio_top_list $c || { radio_offline; return 1 }
  radio_country_name $c
  radio_print_list "${LOTUS_L[rd_top_in]//\%s/$REPLY}"
}

radio_search() {
  local q=$1
  [[ -n ${q// } ]] || { ui_error "$LOTUS_L[rd_search_what]" "" "/radio search jazz"; return 2 }
  if (( RADIO_TTY )); then radio_screen search "$q"; return; fi
  radio_find name=$q limit=40 || { radio_offline; return 1 }
  (( ${#RADIO_LIST} )) || radio_find tag=$q limit=40
  radio_rank "$q"
  radio_print_list "${LOTUS_L[rd_found]//\%s/$q}"
}

radio_genre() {
  local q=$1
  [[ -n ${q// } ]] || { ui_error "$LOTUS_L[rd_search_what]" "" "/radio genre jazz · /radio genre rock · /radio genre news"; return 2 }
  if (( RADIO_TTY )); then radio_screen search "$q" "" tag; return; fi
  radio_find tag=$q limit=40 || { radio_offline; return 1 }
  radio_print_list "${LOTUS_L[rd_found]//\%s/$q}"
}

# A list without the screen (no keyboard): numbered, then how to play one
radio_print_list() {
  ui_header "$LOTUS_L[rd_title]" "$1"
  if (( ! ${#RADIO_LIST} )); then ui_dim "$LOTUS_L[rd_nothing_found]"; ui_blank; return 1; fi
  print -rl -- "${RADIO_LIST[@]}" >| $RADIO_CACHE/last-list 2>/dev/null
  local d=$'\e['"$LOTUS_C[dim]m"
  local -i i
  for (( i = 1; i <= ${#RADIO_LIST} && i <= 25; i++ )); do
    radio_stream_text "$RADIO_LIST[i]"
    print -r -- "  ${d}${(l:2:)i}${_UI_R}  ${RADIO_LIST[i]%%$'\t'*}${REPLY:+${d}  $REPLY${_UI_R}}"
  done
  ui_blank
  ui_dim "$LOTUS_L[rd_print_hint]"
  ui_blank
}

# ── Now, the songs, help ──────────────────────────────────────

radio_main() {
  if (( RADIO_TTY )); then radio_screen; return; fi
  radio_now
}

radio_now() {
  if ! radio_state; then
    ui_header "$LOTUS_L[rd_title]"
    ui_dim "$LOTUS_L[rd_nothing]"
    ui_dim "$LOTUS_L[rd_try]"
    ui_blank
    return 0
  fi
  local -i n=$(( (RADIO_NOW[volume] + 5) / 10 )) mins=$(( (EPOCHSECONDS - RADIO_NOW[since]) / 60 ))
  local state=${LOTUS_L[rd_st_$RADIO_NOW[state]]:-$RADIO_NOW[state]} since
  strftime -s since '%H:%M' $RADIO_NOW[since]
  radio_stream_text
  local -a rows=("${LOTUS_L[rd_k_station]}|$RADIO_NOW[name]")
  [[ -n $RADIO_NOW[title] ]] && rows+=("${LOTUS_L[rd_k_song]}|$RADIO_NOW[title]")
  [[ -n $REPLY ]] && rows+=("${LOTUS_L[rd_k_stream]}|$REPLY")
  rows+=("${LOTUS_L[rd_k_volume]}|${${(l:n::x:)}//x/■}${${(l:10-n::x:)}//x/·} $RADIO_NOW[volume] %"
         "${LOTUS_L[rd_k_since]}|$since · ${LOTUS_L[rd_min]//\%s/$mins}")
  if [[ $RADIO_NOW[sleep] == <1-> ]] && (( RADIO_NOW[sleep] > EPOCHSECONDS )); then
    strftime -s since '%H:%M' $RADIO_NOW[sleep]
    rows+=("${LOTUS_L[rd_k_sleep]}|$since · ${LOTUS_L[rd_min]//\%s/$(( (RADIO_NOW[sleep] - EPOCHSECONDS + 59) / 60 ))}")
  fi
  radio_favs
  radio_now_line
  radio_fav_find "$REPLY" && rows+=("${LOTUS_L[rd_k_yours]}|${LOTUS_L[rd_number]//\%s/$REPLY}")
  ui_header "$LOTUS_L[rd_title]" "$state"
  ui_card "$state" "${rows[@]}"
  ui_blank
}

radio_history() {
  local f=$RADIO_DIR/history.tsv
  ui_header "$LOTUS_L[rd_songs]"
  if [[ ! -s $f ]]; then ui_dim "$LOTUS_L[rd_songs_empty]"; ui_blank; return 0; fi
  local -a lines=("${(@f)$(<$f)}") v
  local d=$'\e['"$LOTUS_C[dim]m" day last= t today
  strftime -s today '%Y-%m-%d' $EPOCHSECONDS
  local -i i
  for (( i = ${#lines}; i >= 1 && i > ${#lines} - 30; i-- )); do
    v=("${(@ps:\t:)lines[i]}")
    [[ $v[1] == <-> ]] || continue
    strftime -s day '%Y-%m-%d' $v[1]
    if [[ $day != $today && $day != $last ]]; then
      strftime -s t '%d.%m.%Y' $v[1]
      ui_section "$t"
    fi
    last=$day
    strftime -s t '%H:%M' $v[1]
    print -r -- "  ${d}$t${_UI_R}  $v[3]${d}  ·  $v[2]${_UI_R}"
  done
  ui_blank
}

radio_help() {
  ui_header "$LOTUS_L[rd_title]" "radio-browser.info"
  local d=$'\e['"$LOTUS_C[dim]m" row
  for row in "/radio|rd_h_main" "/radio <name>|rd_h_name" "/radio search <words>|rd_h_search" "/radio top [CH]|rd_h_top" \
             "/radio genre <genre>|rd_h_genre" "/radio stop · pause · play|rd_h_stop" "/radio vol 40 · + · -|rd_h_vol" \
             "/radio sleep 30|rd_h_sleep" "/radio next · previous|rd_h_next" "/radio fav · unfav · list|rd_h_fav" \
             "/radio 2|rd_h_number" "/radio now · history|rd_h_now" "/radio url <link> [name]|rd_h_url" "/radio settings|rd_h_settings"; do
    print -r -- "  ${(r:28:)row%%|*}${d}$LOTUS_L[${row#*|}]${_UI_R}"
  done
  ui_blank
  ui_dim "$LOTUS_L[rd_h_keys]"
  ui_blank
}

# ── The radio screen ──────────────────────────────────────────
#   radio_screen [mine|top|search|songs] [words] [country] [name|tag]
# Four lists – your stations, the most listened in a country, what a search found, the songs that played – and at the
# top what plays, as Radio.swift writes it (it changes with the song). Playing, pausing, the volume, your stations and
# searching all happen here; q closes the screen and the radio plays on.

# A text cut with … and filled with spaces to a width in columns → REPLY
_rs_fit() {
  local s=$1
  local -i w=$2
  (( w < 1 )) && { REPLY=; return }
  if (( ${(m)#s} > w )); then
    s=${s[1,w]}
    while (( ${(m)#s} > w - 1 )); do s=${s[1,-2]}; done
    s+=…
  fi
  REPLY=$s${(l:w-${(m)#s}:: :)}
}

radio_screen() {
  setopt localoptions extendedglob
  RADIO_SCREEN=1
  local tab=$1 q=$2 country=$3 mode=${4:-name}
  radio_bin || return 1
  radio_favs
  [[ -n $country ]] || { radio_country; country=$REPLY }
  radio_country_name $country
  local cname=$REPLY
  local -a tabs=(mine top search songs) L_top=() L_search=() L_songs=() list=() sz v
  local -A sel=(mine 1 top 1 search 1 songs 1) off=(mine 0 top 0 search 0 songs 0)
  local -i top_tried=0 rows=24 cols=80 h i n vol=${LOTUS_RADIO_VOLUME:-60} vol0=${LOTUS_RADIO_VOLUME:-60} typing=0 tick=0 errpid=0 tuning=0
  local msg= msgc=dim input= line a=$'\e['"$LOTUS_C[accent]m" ab=$'\e[1;'"$LOTUS_C[accent]m" d=$'\e['"$LOTUS_C[dim]m"
  local k=$'\e[1;'"$LOTUS_C[key]m" red=$'\e[38;5;203m' buf
  local -a spin=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  if [[ -z $tab ]]; then (( ${#RADIO_FAV} )) && tab=mine || tab=top; fi

  _rs_songs() {
    L_songs=()
    [[ -s $RADIO_DIR/history.tsv ]] || return 0
    local -a all=("${(@f)$(<$RADIO_DIR/history.tsv)}")
    local -i j
    for (( j = ${#all}; j >= 1 && ${#L_songs} < 300; j-- )); do [[ $all[j] == <->$'\t'* ]] && L_songs+=("$all[j]"); done
  }
  _rs_list() {
    case $tab in
      mine)   list=("${RADIO_FAV[@]}") ;;
      top)    list=("${L_top[@]}") ;;
      search) list=("${L_search[@]}") ;;
      songs)  list=("${L_songs[@]}") ;;
    esac
  }
  _rs_search() {   # <words> [name|tag]
    q=$1
    local how=${2:-name}
    msg=${LOTUS_L[rd_searching]//\%s/$q} msgc=dim
    tab=search; _rs_draw
    radio_find $how=$q limit=60
    local -i rc=$?
    (( rc == 0 && ${#RADIO_LIST} == 0 )) && [[ $how == name ]] && { radio_find tag=$q limit=60; rc=$? }
    if (( rc )); then msg=$LOTUS_L[rd_offline] msgc=err; return; fi
    radio_rank "$q"
    L_search=("${RADIO_LIST[@]}")
    sel[search]=1 off[search]=0
    if (( ${#L_search} )); then msg=${${LOTUS_L[rd_found_n]//\%n/${#L_search}}//\%s/$q} msgc=dim
    else msg=${LOTUS_L[rd_none]//\%s/$q} msgc=err; fi
  }
  _rs_top() {
    (( top_tried )) && return
    top_tried=1
    msg=$LOTUS_L[rd_loading] msgc=dim
    _rs_draw
    if radio_top_list $country; then L_top=("${RADIO_LIST[@]}"); msg=
    else msg=$LOTUS_L[rd_offline] msgc=err; fi
  }

  _rs_draw() {
    sz=(${=$(stty size < /dev/tty 2>/dev/null)})
    rows=${sz[1]:-24} cols=${sz[2]:-80}
    (( rows < 12 )) && rows=12
    (( cols < 40 )) && cols=40
    _rs_list
    n=${#list}
    (( h = rows - 11 ))
    # the selection stays in the list and on screen
    (( sel[$tab] > n )) && sel[$tab]=$n
    (( sel[$tab] < 1 )) && sel[$tab]=1
    (( sel[$tab] <= off[$tab] )) && (( off[$tab] = sel[$tab] - 1 ))
    (( sel[$tab] > off[$tab] + h )) && (( off[$tab] = sel[$tab] - h ))
    (( off[$tab] < 0 )) && off[$tab]=0
    buf=$'\e[?2026h\e[H'
    # title
    buf+=$'\e[K\n'"    ${a}◇${_UI_R} ${_UI_B}lotus${_UI_R}${d} / ${_UI_R}${_UI_B}$LOTUS_L[rd_title]${_UI_R}${d}   radio-browser.info${_UI_R}"$'\e[K\n\e[K\n'
    # what plays
    radio_state keep
    local st=$RADIO_NOW[state] mark info
    # "Tuning in to …" goes once it plays
    if (( tuning )) && [[ $st == (playing|error) ]]; then
      [[ $st == playing ]] && msg=
      tuning=0
    fi
    if [[ -n $st && $st != error ]] && kill -0 ${RADIO_NOW[pid]:-0} 2>/dev/null; then
      case $st in
        playing)  mark="${ab}▶${_UI_R}" ;;
        paused)   mark="${d}⏸${_UI_R}" ;;
        *)        mark="${a}${spin[tick % 10 + 1]}${_UI_R}" ;;
      esac
      _rs_fit "$RADIO_NOW[name]" $(( cols / 2 - 6 ))
      local nm=${REPLY%% ##}
      _rs_fit "${RADIO_NOW[title]:-${LOTUS_L[rd_st_$st]:-$st}}" $(( cols - ${(m)#nm} - 13 ))
      buf+="    $mark ${_UI_B}$nm${_UI_R}${d}  ·  ${_UI_R}${REPLY%% ##}"$'\e[K\n'
      radio_stream_text
      info=$REPLY
      local -i nv=$(( (RADIO_NOW[volume] + 5) / 10 ))
      info+="${info:+ · }${k}${${(l:nv::x:)}//x/■}${_UI_R}${d}${${(l:10-nv::x:)}//x/·} $RADIO_NOW[volume] %"
      if [[ $RADIO_NOW[sleep] == <1-> ]] && (( RADIO_NOW[sleep] > EPOCHSECONDS )); then
        strftime -s REPLY '%H:%M' $RADIO_NOW[sleep]
        info+=" · ${LOTUS_L[rd_sleeps]//\%t/$REPLY}"
      fi
      buf+="      ${d}$info${_UI_R}"$'\e[K\n'
    else
      if [[ $st == error && $RADIO_NOW[pid] == <-> && $RADIO_NOW[pid] != $errpid ]]; then
        errpid=$RADIO_NOW[pid]
        msg="${LOTUS_L[rd_failed]//\%s/$RADIO_NOW[name]}: ${RADIO_NOW[error]:-$LOTUS_L[rd_no_answer]}" msgc=err
        rm -f -- $RADIO_DIR/now
      fi
      buf+="    ${d}○ $LOTUS_L[rd_nothing]${_UI_R}"$'\e[K\n'"      ${d}$LOTUS_L[rd_enter_plays]${_UI_R}"$'\e[K\n'
    fi
    buf+=$'\e[K\n'
    # the lists
    local t label tl= 
    for t in $tabs; do
      case $t in
        mine)   label=$LOTUS_L[rd_tab_mine]; (( ${#RADIO_FAV} )) && label+=" ${#RADIO_FAV}" ;;
        top)    label=${LOTUS_L[rd_top_in]//\%s/$cname} ;;
        search) label="$LOTUS_L[rd_tab_search]${q:+: $q}" ;;
        songs)  label=$LOTUS_L[rd_tab_songs] ;;
      esac
      if [[ $t == $tab ]]; then tl+="${ab}$label${_UI_R}   "; else tl+="${d}$label${_UI_R}   "; fi
    done
    buf+="    $tl"$'\e[K\n\e[K\n'
    local -i r j=0 w
    local row pre num nm2 rest star s1
    local -a f
    for (( r = off[$tab] + 1; r <= off[$tab] + h; r++ )); do
      if (( r > n )); then
        if (( n == 0 && r == 1 )); then
          case $tab in
            mine)   buf+="    ${d}$LOTUS_L[rd_yours_empty]${_UI_R}"$'\e[K\n'"    ${d}$LOTUS_L[rd_mine_hint]${_UI_R}" ;;
            top)    buf+="    ${d}${msg:-$LOTUS_L[rd_nothing_found]}${_UI_R}" ;;
            search) buf+="    ${d}$LOTUS_L[rd_search_hint]${_UI_R}" ;;
            songs)  buf+="    ${d}$LOTUS_L[rd_songs_empty]${_UI_R}" ;;
          esac
          (( n == 0 )) && [[ $tab == mine ]] && (( r++ ))
        fi
        buf+=$'\e[K\n'
        continue
      fi
      f=("${(@ps:\t:)list[r]}")
      if (( r == sel[$tab] )); then pre="  ${a}›${_UI_R} "; else pre="    "; fi
      if [[ $tab == songs ]]; then
        strftime -s s1 '%H:%M' $f[1]
        (( w = cols - 18 - 24 ))
        (( w < 20 )) && (( w = cols - 18 ))
        _rs_fit "$f[3]" $w
        row="$pre${d}$s1${_UI_R}  "
        (( r == sel[$tab] )) && row+="${_UI_B}$REPLY${_UI_R}" || row+=$REPLY
        (( cols - 18 - w >= 10 )) && { _rs_fit "$f[2]" $(( cols - 18 - w - 2 )); row+="  ${d}$REPLY${_UI_R}" }
        buf+="$row"$'\e[K\n'
        continue
      fi
      radio_is_now "$list[r]" && mark="${ab}♪${_UI_R} " || mark="  "
      num="    "
      [[ $tab == mine ]] && num="${d}${(l:2:)r}${_UI_R}  "
      star=" "
      [[ $tab != mine ]] && radio_fav_find "$list[r]" && star="${k}★${_UI_R}"
      # 4 + 2 + 4, the name, then "  CH  AAC 192   ★" (17) and the genres in what is left
      (( w = cols - 26 - 2, w = w > 40 ? 40 : w < 14 ? 14 : w ))
      _rs_fit "$f[1]" $w
      nm2=$REPLY
      (( r == sel[$tab] )) && nm2="${_UI_B}$nm2${_UI_R}"
      s1="${f[5]:#UNKNOWN}"
      [[ $f[6] == <1-> ]] && s1+=" $f[6]"
      _rs_fit "$s1" 9
      rest="  ${d}${(r:2:)f[4]}  $REPLY${_UI_R} $star"
      (( w = cols - 26 - w - 3 ))
      if (( w > 8 )) && [[ -n $f[9] ]]; then _rs_fit "$f[9]" $w; rest+="  ${d}${REPLY%% ##}${_UI_R}"; fi
      buf+="$pre$mark$num$nm2$rest"$'\e[K\n'
    done
    buf+=$'\e[K\n'
    if [[ $tab == songs ]]; then buf+="    ${d}$LOTUS_L[rd_keys_songs]${_UI_R}"$'\e[K\n'
    else buf+="    ${d}$LOTUS_L[rd_keys]${_UI_R}"$'\e[K\n'; fi
    if (( typing )); then
      buf+="    ${a}/${_UI_R} $LOTUS_L[rd_tab_search]: $input"$'\e[K\e[?25h'
    elif [[ -n $msg ]]; then
      [[ $msgc == err ]] && buf+="    ${red}$msg${_UI_R}"$'\e[K' || buf+="    ${d}$msg${_UI_R}"$'\e[K'
      buf+=$'\e[?25l'
    else
      buf+=$'\e[K\e[?25l'
    fi
    buf+=$'\e[J\e[?2026l'
    print -rn -- $buf
  }

  local state=$(stty -g < /dev/tty 2>/dev/null)
  stty -echo -icanon < /dev/tty 2>/dev/null
  print -n $'\e[?1049h\e[?25l\e[2J'
  UI_INT=0
  TRAPINT() { UI_INT=1; return 0 }
  _rs_songs
  [[ $tab == top ]] && _rs_top
  [[ $tab == search && -n $q ]] && _rs_search "$q" $mode
  [[ $tab == search && -z $q ]] && typing=1
  while :; do
    _rs_draw
    ui_keyx 0.4
    (( UI_INT )) && break
    [[ $REPLY == timeout ]] && { (( tick++ )); continue }
    if (( typing )); then
      case $REPLY in
        enter)  typing=0; [[ -n ${input// } ]] && _rs_search "$input"; input= ;;
        esc|interrupt) typing=0; input= ;;
        back)   input=${input[1,-2]} ;;
        space)  input+=' ' ;;
        ?)      input+=$REPLY ;;
      esac
      continue
    fi
    msg=
    _rs_list
    line=${list[sel[$tab]]:-}
    case $REPLY in
      q|Q|esc|interrupt) break ;;
      up|k)    (( sel[$tab] > 1 )) && (( sel[$tab]-- )) ;;
      down|j)  (( sel[$tab] < ${#list} )) && (( sel[$tab]++ )) ;;
      pgup)    (( sel[$tab] -= h )) ;;
      pgdn)    (( sel[$tab] += h )) ;;
      home|g)  sel[$tab]=1 ;;
      end|G)   sel[$tab]=${#list} ;;
      right|tab|l) i=${tabs[(i)$tab]}; tab=${tabs[i % 4 + 1]}; [[ $tab == top ]] && _rs_top; [[ $tab == songs ]] && _rs_songs ;;
      left|h)  i=${tabs[(i)$tab]}; tab=${tabs[(i + 2) % 4 + 1]}; [[ $tab == top ]] && _rs_top; [[ $tab == songs ]] && _rs_songs ;;
      /)       typing=1 input= ;;
      enter)
        [[ -n $line ]] || continue
        if [[ $tab == songs ]]; then
          lotus_os_clip_copy "${${(@ps:\t:)line}[3]}" && msg=${LOTUS_L[rd_copied]//\%s/${${(@ps:\t:)line}[3]}}
        else
          [[ $tab != mine ]] && print -rl -- "${list[@]}" >| $RADIO_CACHE/last-list 2>/dev/null
          radio_play "$line" && { msg=${LOTUS_L[rd_connecting]//\%s/${line%%$'\t'*}}; tuning=1 }
        fi ;;
      space)
        if radio_state; then radio_send toggle
        elif [[ -n $line && $tab != songs ]]; then radio_play "$line"; fi ;;
      <1-9>)
        if [[ $tab == mine ]] && (( REPLY <= ${#RADIO_FAV} )); then sel[mine]=$REPLY; radio_play "$RADIO_FAV[REPLY]"; fi ;;
      +|=)     (( vol = vol + 5 > 100 ? 100 : vol + 5 )); radio_send volume $vol; msg="$LOTUS_L[rd_volume] $vol %" ;;
      -|_)     (( vol = vol - 5 < 0 ? 0 : vol - 5 )); radio_send volume $vol; msg="$LOTUS_L[rd_volume] $vol %" ;;
      f|F|'*')
        [[ -n $line && $tab != songs ]] || continue
        if radio_fav_find "$line"; then
          RADIO_FAV[REPLY]=()
          msg=${LOTUS_L[rd_fav_removed]//\%s/${line%%$'\t'*}}
        else
          RADIO_FAV+=("$line")
          msg=${${LOTUS_L[rd_fav_added]//\%s/${line%%$'\t'*}}//\%n/${#RADIO_FAV}}
        fi
        radio_favs_save ;;
      s|S)
        if radio_state; then radio_kill; rm -f -- $RADIO_DIR/now; msg=${LOTUS_L[rd_stopped]//\%s/$RADIO_NOW[name]}; fi ;;
      n|N)     radio_step 1 >/dev/null 2>&1 ;;
      p|P)     radio_step -1 >/dev/null 2>&1 ;;
      o|O)
        v=("${(@ps:\t:)line}")
        [[ $v[8] == http(s|)://* ]] && lotus_os_open "$v[8]" ;;
      c|C)
        if [[ $tab == songs && -n $line ]]; then
          lotus_os_clip_copy "${${(@ps:\t:)line}[3]}" && msg=${LOTUS_L[rd_copied]//\%s/${${(@ps:\t:)line}[3]}}
        elif radio_state && [[ -n $RADIO_NOW[title] ]]; then
          lotus_os_clip_copy "$RADIO_NOW[title]" && msg=${LOTUS_L[rd_copied]//\%s/$RADIO_NOW[title]}
        fi ;;
    esac
  done
  unfunction TRAPINT 2>/dev/null
  print -n $'\e[?2026l\e[2J\e[?1049l\e[?25h'
  [[ -n $state ]] && stty $state < /dev/tty 2>/dev/null
  [[ -t 1 ]] && trap 'exit 130' INT
  unfunction _rs_songs _rs_list _rs_search _rs_top _rs_draw 2>/dev/null
  RADIO_SCREEN=0
  if (( vol != vol0 )); then LOTUS_RADIO_VOLUME=$vol; lotus_save quiet; fi
  if radio_state; then radio_playing_line; fi
  return 0
}
