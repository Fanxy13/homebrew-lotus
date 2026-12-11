# lotus qr – QR codes: in the terminal, or as a picture (JPG, PNG, SVG) in the look of /settings → QR codes
#   /qr <text or link>               the code in the terminal – then s saves it as a picture, c copies it
#   /qr                              asks what it should say (a link in the clipboard is already filled in)
#   /qr wifi [name] [password]       a code that joins a Wi-Fi: guests point the camera at it
#   /qr <text> --jpg|--png|--svg     saved as a picture in the QR folder (--save: in the format of the settings)
#   /qr <text> -o <file or folder>   saved there (the ending of a file names the format)
#   /qr settings · /qr output · /qr preview · /qr help
# For one code: --fg <color> --bg <color> --style square|rounded|dots --level L|M|Q|H --margin <modules> --size <pixels>
#   --large | --small (in the terminal) · --copy (the picture into the clipboard) · --no-open · -- (the rest is text)
# The code and the pictures are made by lib/qr/qr.py – Python's standard library, nothing to install. This file is the
# glue: the settings, the questions, what is said. A picture never replaces a file: a taken name gets " (2)".

typeset -g LOTUS_LOG_COMP=qr

lotus_cmd_qr() {
  [[ $1 == qr ]] && shift
  lotus_lang_group qr
  case $1 in
    help|-h|--help)   qr_help; return 0 ;;
    settings|config)  source $LOTUS_ROOT/lib/settings.zsh; lotus_settings_ui qr; return ;;
    output|folder)    ui_hero "$LOTUS_L[qr_title]" "$LOTUS_L[qr_out_q]"
                      qr_pick_output && lotus_save && ui_success "$LOTUS_L[saved]"; return 0 ;;
    preview|sample)   qr_preview; return ;;
    wifi|wlan|wi-fi)  shift; qr_wifi "$@"; return ;;
  esac
  qr_make "$@"
}

# ── Settings ──────────────────────────────────────────────────

# data/qr-colors.tsv → QR_HEX[id]=#rrggbb, QR_FG_IDS and QR_BG_IDS in the order of the file
qr_colors() {
  (( ${+QR_HEX} )) && return
  typeset -gA QR_HEX=()
  typeset -ga QR_FG_IDS=() QR_BG_IDS=()
  local line
  local -a f
  for line in "${(@f)$(<$LOTUS_ROOT/data/qr-colors.tsv)}"; do
    [[ $line == \#* || -z $line ]] && continue
    f=("${(@ps:\t:)line}")
    QR_HEX[$f[1]]=$f[2]
    [[ $f[3] == fg ]] && QR_FG_IDS+=($f[1]) || QR_BG_IDS+=($f[1])
  done
}

# A color as /qr takes it → REPLY for lib/qr/qr.py: a name of data/qr-colors.tsv, #rrggbb (#rgb and rrggbb too),
# "theme" (the accent color of the Lotus theme) or – for the ground – "transparent". Status 1: not a color.
qr_color() {
  setopt localoptions extendedglob
  qr_colors
  local c=${(L)1}
  if [[ -n $QR_HEX[$c] || $c == transparent ]]; then REPLY=$c; return 0; fi
  if [[ $c == theme ]]; then
    lotus_themes
    local -a rgb=(${=LOTUS_THEMES[$LOTUS_THEME]:-$LOTUS_THEMES[matcha]})
    REPLY=$rgb[3]
    return 0
  fi
  c=${c#\#}
  [[ $c == [0-9a-f](#c3) ]] && c=${c[1]}${c[1]}${c[2]}${c[2]}${c[3]}${c[3]}
  [[ $c == [0-9a-f](#c6) ]] || return 1
  REPLY="#$c"
}

# The settings of /settings → QR codes, each checked (a value an older or a hand-edited file has that makes no sense
# is its default here) → QR_S[fg bg style level margin size format output term after]
qr_settings() {
  typeset -gA QR_S=(fg black bg white style square level M margin 4 size 1024 format jpg output '~/Pictures/Lotus/QR codes'
    term auto after open)
  qr_color "$LOTUS_QR_FG" && [[ $REPLY != transparent ]] && QR_S[fg]=$LOTUS_QR_FG
  qr_color "$LOTUS_QR_BG" && QR_S[bg]=$LOTUS_QR_BG
  [[ $LOTUS_QR_STYLE == (square|rounded|dots) ]] && QR_S[style]=$LOTUS_QR_STYLE
  [[ $LOTUS_QR_LEVEL == (L|M|Q|H) ]] && QR_S[level]=$LOTUS_QR_LEVEL
  [[ $LOTUS_QR_MARGIN == <0-16> ]] && QR_S[margin]=$LOTUS_QR_MARGIN
  [[ $LOTUS_QR_SIZE == <64-8192> ]] && QR_S[size]=$LOTUS_QR_SIZE
  [[ $LOTUS_QR_FORMAT == (jpg|png|svg) ]] && QR_S[format]=$LOTUS_QR_FORMAT
  [[ -n ${LOTUS_QR_OUTPUT// } ]] && QR_S[output]=$LOTUS_QR_OUTPUT
  [[ $LOTUS_QR_TERM == (auto|small|large) ]] && QR_S[term]=$LOTUS_QR_TERM
  [[ $LOTUS_QR_AFTER == (open|reveal|copy|none) ]] && QR_S[after]=$LOTUS_QR_AFTER
  return 0
}

# JPG, PNG, SVG
qr_format_label() { REPLY=${(U)1} }

# ── The program ───────────────────────────────────────────────

qr_need_python() {
  (( $+commands[python3] )) && return 0
  lotus_pkg_hint python3
  [[ $LOTUS_OS == macos ]] && REPLY="xcode-select --install   (Apple's Command Line Tools bring it)"
  ui_error "$LOTUS_L[qr_need_py]" "" "$REPLY"
  return 1
}

# lib/qr/qr.py with the look of the code (QR_LOOK) and what it should say (QR_WHAT); what it made → QR_META[…], what
# it said about a problem → QR_ERR (the messages are Lotus' own, in the language of the settings)
qr_py() {
  typeset -gA QR_META=()
  typeset -g QR_ERR=
  local meta=$LOTUS_CACHE/qr/meta.$$ err=$LOTUS_CACHE/qr/err.$$ line
  zf_mkdir -p ${meta:h} 2>/dev/null
  rm -f -- $meta $err
  env PYTHONDONTWRITEBYTECODE=1 python3 -B $LOTUS_ROOT/lib/qr/qr.py --meta $meta $QR_LOOK "$@" $QR_WHAT 2>$err
  local -i rc=$?
  if [[ -r $meta ]]; then
    for line in "${(@f)$(<$meta)}"; do QR_META[${line%%=*}]=${line#*=}; done
  fi
  if [[ -s $err ]]; then
    local -a said=("${(@f)$(<$err)}")
    QR_ERR=${said[-1]#qr: }
  fi
  rm -f -- $meta $err
  (( rc && rc != 3 && rc != 4 )) && lotus_log WARN qr "qr.py ended with $rc${QR_ERR:+: $QR_ERR}"
  return rc
}

# The look of the code, from the settings and the options of this one → QR_LOOK (arguments of qr.py)
qr_look() {   # <fg> <bg> <style> <level> <margin>
  local fg bg
  qr_color "$1" && [[ $REPLY != transparent ]] || { ui_error "${LOTUS_L[qr_bad_color]//\%s/$1}" "" "$LOTUS_L[qr_colors_hint]"; return 2 }
  fg=$REPLY
  qr_color "$2" || { ui_error "${LOTUS_L[qr_bad_color]//\%s/$2}" "" "$LOTUS_L[qr_colors_hint]"; return 2 }
  bg=$REPLY
  [[ $3 == (square|rounded|dots) ]] || { ui_error "${LOTUS_L[qr_bad_value]//\%s/$3}" "" "--style square · rounded · dots"; return 2 }
  [[ ${(U)4} == (L|M|Q|H) ]] || { ui_error "${LOTUS_L[qr_bad_value]//\%s/$4}" "" "--level L · M · Q · H"; return 2 }
  [[ $5 == <0-16> ]] || { ui_error "${LOTUS_L[qr_bad_value]//\%s/$5}" "" "--margin 0 … 16"; return 2 }
  typeset -ga QR_LOOK=(--fg "$fg" --bg "$bg" --style $3 --level ${(U)4} --margin $5)
}

# ── Making one ────────────────────────────────────────────────

qr_make() {
  qr_settings
  local fg=$QR_S[fg] bg=$QR_S[bg] style=$QR_S[style] level=$QR_S[level] margin=$QR_S[margin] size=$QR_S[size]
  local fmt= out= term=$QR_S[term] after=$QR_S[after]
  local -i save=0 copy=0 rest=0
  local -a words=()
  while (( $# )); do
    if (( rest )); then words+=("$1"); shift; continue; fi
    if [[ $1 == (-o|--out|--to|--fg|--colou#r|--bg|--background|--style|--level|--ecc|--margin|--size) ]] && (( $# < 2 )); then
      ui_error "${LOTUS_L[qr_no_value]//\%s/$1}" "" "/qr help"
      return 2
    fi
    case $1 in
      --)                     rest=1 ;;
      --jpg|--jpeg|--png|--svg) fmt=${${1#--}/jpeg/jpg}; save=1 ;;
      --save|-s)              save=1 ;;
      -o|--out|--to)          out=$2; save=1; shift ;;
      --fg|--color|--colour)  fg=$2; shift ;;
      --bg|--background)      bg=$2; shift ;;
      --style)                style=$2; shift ;;
      --level|--ecc)          level=$2; shift ;;
      --margin)               margin=$2; shift ;;
      --size)                 size=$2; shift ;;
      --large|--big)          term=large ;;
      --small)                term=small ;;
      --copy)                 copy=1 ;;
      --open)                 after=open ;;
      --no-open)              after=none ;;
      --round|--rounded)      style=rounded ;;
      --dots)                 style=dots ;;
      -?*)                    ui_error "${LOTUS_L[qr_bad_opt]//\%s/$1}" "" "/qr help"; return 2 ;;
      *)                      words+=("$1") ;;
    esac
    shift
  done
  [[ $size == <64-8192> ]] || { ui_error "${LOTUS_L[qr_bad_value]//\%s/$size}" "" "--size 64 … 8192"; return 2 }
  qr_need_python || return 1
  qr_look "$fg" "$bg" "$style" "$level" "$margin" || return 2

  local text=${(j: :)words}
  if [[ -z $text ]]; then
    if ! { ui_has_tty && [[ -t 1 ]] }; then
      ui_error "$LOTUS_L[qr_what]" "" "/qr <text or link>"
      return 2
    fi
    qr_ask || return 0
    text=$REPLY
  fi
  typeset -ga QR_WHAT=(-- "$text")
  lotus_log INFO qr "A code of ${#text} characters"
  if (( save )); then
    qr_save "${fmt:-$QR_S[format]}" "$out" $size $after || return
    (( copy )) && qr_copy
    return 0
  fi
  qr_show "$term" "$text" || return
  (( copy )) && { qr_copy; return 0 }
  qr_keys "$size" "$after"
}

# What it should say: one line, with a link that is in the clipboard filled in → REPLY
qr_ask() {
  ui_hero "$LOTUS_L[qr_title]" "$LOTUS_L[qr_sub]"
  local clip=
  clip=$(lotus_os_clip_paste 2>/dev/null)
  [[ $clip == (#i)http(s|)://[^[:space:]]## && ${#clip} -le 1000 ]] || clip=
  ui_line "$LOTUS_L[qr_ask]" "$clip" || return 1
  REPLY=${REPLY##[[:space:]]#}
  [[ -n $REPLY ]]
}

# The code in the terminal; under it what it says and how big it is
qr_show() {   # <auto|small|large> <what it says, for the line under it>
  local large=auto
  [[ $1 == small ]] && large=0
  [[ $1 == large ]] && large=1
  local -a how=(--columns ${COLUMNS:-0} --lines ${LINES:-0} --truecolor ${LOTUS_TC:-1} --large $large)
  [[ -t 1 && -z $NO_COLOR ]] || how=(--plain --columns 0 --large $large)
  qr_py $how
  local -i rc=$?
  case $rc in
    0) ;;
    3) ui_error "${${LOTUS_L[qr_toolong]//\%n/$QR_META[chars]}//\%m/$QR_META[max]}" "" "$LOTUS_L[qr_toolong_hint]"; return 3 ;;
    4) ui_warn "${LOTUS_L[qr_toowide]//\%s/$QR_META[width]}"; ui_dim "$LOTUS_L[qr_toowide_hint]"
       QR_META[shown]=0; return 0 ;;
    *) ui_error "$LOTUS_L[qr_failed]" "$QR_ERR" "/qr help"; return $rc ;;
  esac
  QR_META[shown]=1
  local d=$'\e['"$LOTUS_C[dim]m" about=${2//$'\n'/ ⏎ }
  local -i room=${COLUMNS:-0}
  (( room >= 30 )) || room=80                       # no terminal: COLUMNS is 0
  (( ${#about} > room - 12 )) && about="${about[1,room-13]}…"
  print -r -- "  ${d}${about}${_UI_R}"
  print -r -- "  ${d}${${${${LOTUS_L[qr_about]//\%v/$QR_META[version]}//\%n/$QR_META[modules]}//\%l/$QR_META[level]}//\%p/$QR_META[percent]}${_UI_R}"
  qr_contrast_note
  return 0
}

qr_contrast_note() {
  case $QR_META[contrast] in
    low)      ui_warn "${LOTUS_L[qr_low]//\%s/$QR_META[ratio]}" ;;
    inverted) ui_warn "$LOTUS_L[qr_inverted]" ;;
  esac
}

# After a code in the terminal: s saves it as a picture, c copies it, ⏎ (or any other key) is done
qr_keys() {   # <size> <after>
  [[ -t 1 ]] && ui_has_tty || return 0
  qr_format_label $QR_S[format]
  local keys=${LOTUS_L[qr_keys]//\%s/$REPLY}
  print
  print -rn -- "  "$'\e['"$LOTUS_C[dim]m$keys"$_UI_R
  while :; do
    ui_keyx
    case $REPLY in
      s|S) print -rn -- $'\r\e[K'; qr_save $QR_S[format] "" $1 $2; break ;;
      c|C) print -rn -- $'\r\e[K'; qr_copy; break ;;
      *)   print -rn -- $'\r\e[K'; break ;;
    esac
  done
  return 0
}

# Saved as a picture: into the QR folder, or as/into what -o names; then opened, shown or copied (/settings)
qr_save() {   # <jpg|png|svg> <-o target or ""> <size> <after: open|reveal|copy|none>
  local -a where
  if [[ -n $2 ]]; then
    local t=${2/#\~/$HOME}
    where=(--out "$t")
  else
    local dir=${QR_S[output]/#\~/$HOME}
    where=(--dir "$dir")
  fi
  qr_py "${where[@]}" --format $1 --size $3 >/dev/null
  local -i rc=$?
  if (( rc )); then
    case $rc in
      3) ui_error "${${LOTUS_L[qr_toolong]//\%n/$QR_META[chars]}//\%m/$QR_META[max]}" "" "$LOTUS_L[qr_toolong_hint]" ;;
      5) ui_error "$LOTUS_L[qr_nowrite]" "$QR_ERR" "/qr output" ;;
      *) ui_error "$LOTUS_L[qr_failed]" "$QR_ERR" "/qr help" ;;
    esac
    return rc
  fi
  local file=$QR_META[path]
  lotus_log INFO qr "Saved ${file:t} ($1, $3 px)"
  ui_path $file
  ui_success "$LOTUS_L[qr_saved]  ${_UI_R}$REPLY"
  [[ -t 1 ]] && ui_has_tty || return 0
  case $4 in
    open)   lotus_os_open $file ;;
    reveal) lotus_os_reveal $file ;;
    copy)   [[ $1 == png ]] && { qr_copy_file $file; return 0 }; qr_copy ;;
  esac
  return 0
}

# The code as a PNG into the clipboard (whatever format pictures are saved in: PNG is what every app pastes)
qr_copy() {
  local png=$LOTUS_CACHE/qr/clipboard.png
  zf_mkdir -p ${png:h} 2>/dev/null
  rm -f -- $png
  qr_py --out $png --format png --size $QR_S[size] >/dev/null 2>&1 || { ui_error "$LOTUS_L[qr_failed]" "" "/qr help"; return 1 }
  qr_copy_file $png
}

qr_copy_file() {
  lotus_os_clip_put_image $1
  case $? in
    0) ui_success "$LOTUS_L[qr_copied]" ;;
    2) ui_warn "$LOTUS_L[qr_nocopy]" ;;
    *) ui_warn "$LOTUS_L[qr_copy_failed]" ;;
  esac
}

# ── Wi-Fi ─────────────────────────────────────────────────────

# /qr wifi [name] [password] [--security wpa|wep|none] [--hidden] – asks for what is missing
qr_wifi() {
  qr_settings
  local name= pass= sec= term=$QR_S[term] after=$QR_S[after]
  local -i hidden=0 given_pass=0 save=0
  local fmt= out=
  local -a words=()
  while (( $# )); do
    if [[ $1 == (-o|--out|--to|--security|--sec) ]] && (( $# < 2 )); then
      ui_error "${LOTUS_L[qr_no_value]//\%s/$1}" "" "/qr wifi [name] [password]"
      return 2
    fi
    case $1 in
      --security|--sec)   sec=${(L)2}; shift ;;
      --wpa|--wep)        sec=${1#--} ;;
      --open|--none|--nopass) sec=none ;;
      --hidden)           hidden=1 ;;
      --jpg|--png|--svg)  fmt=${1#--}; save=1 ;;
      --save|-s)          save=1 ;;
      -o|--out|--to)      out=$2; save=1; shift ;;
      --large|--small)    term=${1#--} ;;
      --no-open)          after=none ;;
      -?*)                ui_error "${LOTUS_L[qr_bad_opt]//\%s/$1}" "" "/qr wifi [name] [password]"; return 2 ;;
      *)                  words+=("$1") ;;
    esac
    shift
  done
  name=$words[1]
  (( ${#words} >= 2 )) && { pass=${(j: :)words[2,-1]}; given_pass=1 }
  [[ -z $sec || $sec == (wpa|wpa2|wpa3|wep|none|nopass|open) ]] || { ui_error "${LOTUS_L[qr_bad_value]//\%s/$sec}" "" "--security wpa · wep · none"; return 2 }
  qr_need_python || return 1
  qr_look "$QR_S[fg]" "$QR_S[bg]" "$QR_S[style]" "$QR_S[level]" "$QR_S[margin]" || return 2

  local -i ask=0
  [[ -z $name ]] && ask=1
  (( ! given_pass )) && [[ $sec != (none|nopass|open) ]] && ask=1
  if (( ask )); then
    if ! { ui_has_tty && [[ -t 1 ]] }; then
      ui_error "$LOTUS_L[qr_wifi_need]" "" "/qr wifi <name> <password>"
      return 2
    fi
    ui_hero "$LOTUS_L[qr_wifi_title]" "$LOTUS_L[qr_wifi_sub]"
    if [[ -z $name ]]; then
      ui_line "$LOTUS_L[qr_wifi_name]" "" || return 0
      name=$REPLY
      [[ -n $name ]] || return 0
    fi
    if [[ -z $sec ]]; then
      ui_blank
      ui_section "$LOTUS_L[qr_wifi_sec]"
      ui_select 1 "$LOTUS_L[qr_wifi_wpa]" "$LOTUS_L[qr_wifi_wep]" "$LOTUS_L[qr_wifi_open]" || return 0
      local -a secs=(wpa wep none)
      sec=$secs[REPLY]
    fi
    if [[ $sec != none ]] && (( ! given_pass )); then
      ui_line "$LOTUS_L[qr_wifi_pass]" "" || return 0
      pass=$REPLY
    fi
  fi
  case $sec in
    wep)              sec=WEP ;;
    none|nopass|open) sec=nopass pass= ;;
    *)                sec=WPA ;;
  esac
  typeset -ga QR_WHAT=(--wifi "$name" --password "$pass" --security $sec)
  (( hidden )) && QR_WHAT+=(--hidden)
  lotus_log INFO qr "A Wi-Fi code ($sec${${hidden:#0}:+, hidden})"
  if (( save )); then
    qr_save "${fmt:-$QR_S[format]}" "$out" $QR_S[size] $after
    return
  fi
  qr_show $term "${LOTUS_L[qr_wifi_scan]//\%s/$name}" || return
  qr_keys $QR_S[size] $after
}

# ── The look: a sample, the folder ────────────────────────────

# A code of the Lotus website in the look of the settings – /settings → QR codes → Show a sample code
qr_preview() {
  qr_settings
  qr_need_python || return 1
  qr_look "$QR_S[fg]" "$QR_S[bg]" "$QR_S[style]" "$QR_S[level]" "$QR_S[margin]" || return 2
  lotus_project
  local url=${LOTUS_P[website]:-https://fanxy13.github.io/homebrew-lotus/}
  typeset -ga QR_WHAT=(-- "$url")
  qr_show $QR_S[term] "$url" || return
  ui_path "${QR_S[output]/#\~/$HOME}"
  local folder=$REPLY
  qr_format_label $QR_S[format]
  ui_dim "${${${LOTUS_L[qr_sample_note]//\%f/$REPLY}//\%s/$QR_S[size]}//\%d/$folder}"
  [[ $QR_S[style] == square ]] || ui_dim "$LOTUS_L[qr_style_note]"
  return 0
}

# Where pictures go → LOTUS_QR_OUTPUT (the caller saves). Status 1: back.
qr_pick_output() {
  local def='~/Pictures/Lotus/QR codes' cur=${LOTUS_QR_OUTPUT:-'~/Pictures/Lotus/QR codes'}
  local desk='~/Desktop' down='~/Downloads'
  local -i sel=4
  case $cur in
    $def)  sel=1 ;;
    $desk) sel=2 ;;
    $down) sel=3 ;;
  esac
  local other=$LOTUS_L[qr_out_other_d]
  (( sel == 4 )) && { ui_path "${cur/#\~/$HOME}" 40; other=$REPLY }
  ui_select $sel "$LOTUS_L[qr_out_default]|$def" "$LOTUS_L[qr_out_desktop]|$desk" "$LOTUS_L[qr_out_downloads]|$down" \
    "$LOTUS_L[qr_out_other]|$other" || return 1
  local dir
  case $REPLY in
    1) dir=$def ;;
    2) dir=$desk ;;
    3) dir=$down ;;
    4) if ! lotus_os_choose_folder "$LOTUS_L[qr_out_q]" "${cur/#\~/$HOME}"; then
         ui_line "$LOTUS_L[qr_out_type]" "$cur" || return 1
       fi
       dir=$REPLY ;;
  esac
  local full=${dir/#\~/$HOME}
  full=${full:a}
  if [[ ! -d $full ]] && ! zf_mkdir -p $full 2>/dev/null; then ui_warn "$LOTUS_L[qr_out_nocreate] $dir"; return 1; fi
  if [[ ! -w $full ]]; then ui_warn "$LOTUS_L[qr_out_nowrite] $dir"; return 1; fi
  [[ $full == $HOME/* ]] && full="~${full#$HOME}"
  LOTUS_QR_OUTPUT=$full
  lotus_log INFO qr "Output folder: $LOTUS_QR_OUTPUT"
  return 0
}

# ── Help ──────────────────────────────────────────────────────

qr_help() {
  ui_hero "$LOTUS_L[qr_title]" "$LOTUS_L[qr_sub]"
  local k=$'\e['"$LOTUS_C[key]m" r
  local -a rows=(
    "/qr <text or link>|$LOTUS_L[qr_h_show]"
    "/qr|$LOTUS_L[qr_h_ask]"
    "/qr <…> --jpg|$LOTUS_L[qr_h_save]"
    "/qr <…> -o <file>|$LOTUS_L[qr_h_out]"
    "/qr wifi|$LOTUS_L[qr_h_wifi]"
    "/qr settings|$LOTUS_L[qr_h_settings]"
    "/qr output|$LOTUS_L[qr_h_output]")
  for r in $rows; do print -r -- "    ${k}${(r:22:)${r%%|*}}${_UI_R}${r#*|}"; done
  ui_blank
  ui_section "$LOTUS_L[qr_h_options]"; ui_blank
  rows=(
    "--fg <color>|$LOTUS_L[qr_h_fg]"
    "--bg <color>|$LOTUS_L[qr_h_bg]"
    "--style <style>|square · rounded · dots"
    "--level L|M|Q|H|$LOTUS_L[qr_h_level]"
    "--margin <n>|$LOTUS_L[qr_h_margin]"
    "--size <pixels>|$LOTUS_L[qr_h_size]"
    "--large · --small|$LOTUS_L[qr_h_large]"
    "--copy · --no-open|$LOTUS_L[qr_h_copy]")
  for r in $rows; do print -r -- "    ${k}${(r:22:)${r%|*}}${_UI_R}${r##*|}"; done
  ui_blank
  ui_section "$LOTUS_L[qr_h_examples]"; ui_blank
  ui_dim "  /qr https://github.com/Fanxy13/homebrew-lotus"
  ui_dim "  /qr \"https://example.com/?a=1&b=2\" --png --fg navy --style rounded"
  ui_dim "  /qr wifi \"Home Wi-Fi\""
  ui_blank
  ui_dim "$LOTUS_L[qr_h_quote]"
  ui_blank
}
