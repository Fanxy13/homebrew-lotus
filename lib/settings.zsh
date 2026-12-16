# lotus – settings menu (lotus settings or /settings)
# Returns 10 when lotus was uninstalled, so the shell can unload it.
#   lotus_settings_ui [qr|password]   with a section: the menu opens at it (/qr settings, /password settings)

lotus_settings_ui() {
  emulate -L zsh
  setopt extendedglob
  local start=$1

  local hush=$HOME/.hushlogin hush_mark=$LOTUS_CONF/hushlogin-by-lotus
  local -i LOTUS_HUSH=0 sel=2 i rc=0 top=1
  [[ -e $hush ]] && LOTUS_HUSH=1
  local msg= key rest
  local -a items

  # type|variable|label|values (value=label;…) – rebuilt when the language or a feature changes.
  # Sections of features that are turned off are left out.
  _ls_items() {
    local n themes= logos=
    local -a feats=()
    lotus_features
    for n in $LOTUS_THEME_NAMES; do themes+="$n=$LOTUS_THEME_LABELS[$n];"; done
    for n in $LOTUS_LOGOS; do logos+="$n=$LOTUS_LOGO_LABELS[$n];"; done
    for n in ${LOTUS_FEATURE_IDS:#core}; do lotus_feature_label $n; feats+=("feature|$n|$REPLY|"); done
    _on() { lotus_feature_on $1 }
    items=(
      "head||$LOTUS_L[head_general]|"
      "text|LOTUS_NAME|$LOTUS_L[name]|"
      "choice|LOTUS_LANG|$LOTUS_L[lang]|en=English;de=Deutsch;fr=Français;es=Español"
      "bool|LOTUS_STARTUP|$LOTUS_L[startup]|"
      "choice|LOTUS_LOGO|$LOTUS_L[logo]|${logos%;}"
      "bool|LOTUS_LOGO_THEME|${LOTUS_L[logo_theme]:-Logo in theme colors}|")
    # the gradient is made of the theme's colors – shown while the logo takes them
    (( LOTUS_LOGO_THEME )) && items+=("bool|LOTUS_LOGO_FADE|${LOTUS_L[logo_fade]:-Logo gradient}|")
    items+=(
      "action|logos|$LOTUS_L[logos_action]|"
      "choice|LOTUS_THEME|$LOTUS_L[theme]|${themes%;}"
      "bool|LOTUS_PROMPT|$LOTUS_L[prompt]|"
      "bool|LOTUS_HUSH|$LOTUS_L[hush]|"
      "head||$LOTUS_L[head_features]|"
      $feats
      "head||$LOTUS_L[head_greeting]|"
      "choice|LOTUS_GREETING|$LOTUS_L[greet_top]|rotate=$LOTUS_L[rotate];random=$LOTUS_L[random];off=$LOTUS_L[off]"
      "choice|LOTUS_SALUTE|$LOTUS_L[greet_bottom]|off=$LOTUS_L[off];fr=$LOTUS_L[sal_fr];de=$LOTUS_L[sal_de];en=$LOTUS_L[sal_en];es=$LOTUS_L[sal_es]"
      "head||$LOTUS_L[head_sections]|"
      "bool|LOTUS_SHOW_HARDWARE|$LOTUS_L[sec_hw]|"
      "bool|LOTUS_SHOW_SESSION|$LOTUS_L[sec_session]|"
      "bool|LOTUS_SHOW_TIME|$LOTUS_L[sec_time]|"
    )
    _on music && items+=(
      "bool|LOTUS_SHOW_MUSIC|$LOTUS_L[sec_music]|"
      "head||$LOTUS_L[head_np]|"
      "bool|LOTUS_LIVE|$LOTUS_L[live]|"
      "bool|LOTUS_COVER|${LOTUS_L[cover]:-Album cover instead of the logo}|"
      "choice|LOTUS_INTERVAL|$LOTUS_L[interval]|1=$LOTUS_L[sec1];2=2 $LOTUS_L[secs];3=3 $LOTUS_L[secs];5=5 $LOTUS_L[secs]")
    items+=("choice|LOTUS_COLORS|$LOTUS_L[colors]|auto=$LOTUS_L[col_auto];truecolor=$LOTUS_L[col_tc];256=$LOTUS_L[col_256]")
    items+=(
      "head||${LOTUS_L[head_clock]:-Clock}|"
      "choice|LOTUS_CLOCK_DESIGN|${LOTUS_L[clk_design]:-Design}|minimal=${LOTUS_L[clk_minimal]:-Minimal};big=${LOTUS_L[clk_big]:-Big};retro=${LOTUS_L[clk_retro]:-Retro};matrix=${LOTUS_L[clk_matrix]:-Matrix};analog=${LOTUS_L[clk_analog]:-Analog};world=${LOTUS_L[clk_world]:-World}"
      "choice|LOTUS_CLOCK_SECONDS|${LOTUS_L[clk_secs]:-Seconds}|1=$LOTUS_L[on];0=$LOTUS_L[off]"
      "text|LOTUS_CLOCK_ZONES|${LOTUS_L[clk_zones]:-World clock: time zones}|")
    _ls_qr_items
    _ls_pw_items
    _on visualizer && items+=("choice|LOTUS_VISUAL_MODE|$LOTUS_L[visual_mode]|bars=Bars;wave=Wave;spectrum=Spectrum;particles=Particles;minimal=Minimal;circular=Circular;retro=Retro terminal;matrix=Matrix")
    if _on weather || _on web; then
      items+=("head||$LOTUS_L[head_weather]|")
      _on weather && items+=(
        "text|LOTUS_WEATHER_LOCATION|$LOTUS_L[weather_city]|"
        "choice|LOTUS_WEATHER_UNITS|$LOTUS_L[units]|metric=°C, km/h;imperial=°F, mph")
      _on web && items+=("choice|LOTUS_SEARCH_ENGINE|$LOTUS_L[search_engine]|google=Google;duckduckgo=DuckDuckGo;bing=Bing;ecosia=Ecosia;brave=Brave Search")
    fi
    _on ai && items+=(
      "head||$LOTUS_L[head_ai]|"
      "choice|LOTUS_AI_PROVIDER|$LOTUS_L[ai_provider]|auto=$LOTUS_L[col_auto];claude=Claude;local=${LOTUS_L[ai_local]:-On this Mac (MLX)};apple=Apple Intelligence;ollama=Ollama;openai=OpenAI-compatible"
      "action|aillm|${LOTUS_L[ai_local_get]:-Models on this Mac}|"
      "choice|LOTUS_AI_CONTEXT|${LOTUS_L[ai_ctx]:-Context window}|8192=8K;16384=16K;32768=32K;65536=64K;131072=128K"
      "choice|LOTUS_AI_MAXTOKENS|${LOTUS_L[ai_len]:-Answer length}|2048=2K;4096=4K;8192=8K;16384=16K;32768=32K"
      "choice|LOTUS_AI_TEMP|${LOTUS_L[ai_temp]:-Creativity}|0.2=${LOTUS_L[ai_temp_p]:-precise};0.6=${LOTUS_L[ai_temp_b]:-balanced};1.0=${LOTUS_L[ai_temp_c]:-creative}"
      "choice|LOTUS_AI_KVBITS|${LOTUS_L[ai_kv]:-Memory saver}|0=$LOTUS_L[off];8=$LOTUS_L[on]"
      "choice|LOTUS_AI_EFFORT|$LOTUS_L[ai_effort]|low=$LOTUS_L[effort_low];medium=$LOTUS_L[effort_medium];high=$LOTUS_L[effort_high];max=$LOTUS_L[effort_max];ultra=$LOTUS_L[effort_ultra]"
      "choice|LOTUS_AI_ENHANCE|${LOTUS_L[ai_enhance]:-Improve prompts}|off=$LOTUS_L[off];on=$LOTUS_L[on];ask=${LOTUS_L[ai_enhance_ask]:-on, you choose each time}"
      "text|LOTUS_AI_MODEL|$LOTUS_L[ai_model]|"
      "text|LOTUS_AI_URL|$LOTUS_L[ai_url]|"
      "action|aikey|$LOTUS_L[ai_key]|"
      "action|aiserver|${LOTUS_L[ai_srv]:-Web chat in the browser}|"
      "choice|LOTUS_AI_SERVER_BOOT|${LOTUS_L[ai_srv_boot]:-Web chat: start with terminal}|0=$LOTUS_L[off];1=$LOTUS_L[on]"
      "choice|LOTUS_AI_SERVER_LAN|${LOTUS_L[ai_srv_lan]:-Web chat: other devices}|0=$LOTUS_L[off];1=$LOTUS_L[on]"
      "head||${LOTUS_L[head_ai_perm]:-AI: what it may do}|"
      "choice|LOTUS_AI_PERM_MODE|${LOTUS_L[ai_p_mode]:-Mode}|ask=${LOTUS_L[ai_p_mode_ask]:-ask first};auto=${LOTUS_L[ai_p_mode_auto]:-auto – asks only when unsure}"
      "choice|LOTUS_AI_TOOLS|${LOTUS_L[ai_tools]:-Work on this Mac}|1=$LOTUS_L[on];0=$LOTUS_L[off]"
      "choice|LOTUS_AI_PERM_READ|${LOTUS_L[ai_p_read]:-Look at files in the folder}|allow=${LOTUS_L[ai_p_allow]:-allowed};ask=${LOTUS_L[ai_p_ask]:-ask first};never=${LOTUS_L[ai_p_never]:-never}"
      "choice|LOTUS_AI_PERM_READ_OUT|${LOTUS_L[ai_p_read_out]:-Look at files elsewhere}|ask=${LOTUS_L[ai_p_ask]:-ask first};allow=${LOTUS_L[ai_p_allow]:-allowed};never=${LOTUS_L[ai_p_never]:-never}"
      "choice|LOTUS_AI_PERM_WRITE|${LOTUS_L[ai_p_write]:-Change files in the folder}|ask=${LOTUS_L[ai_p_ask]:-ask first};allow=${LOTUS_L[ai_p_allow]:-allowed};never=${LOTUS_L[ai_p_never]:-never}"
      "choice|LOTUS_AI_PERM_WRITE_OUT|${LOTUS_L[ai_p_write_out]:-Change files elsewhere}|ask=${LOTUS_L[ai_p_ask]:-ask first};never=${LOTUS_L[ai_p_never]:-never}"
      "choice|LOTUS_AI_PERM_RUN|${LOTUS_L[ai_p_run]:-Run commands}|ask=${LOTUS_L[ai_p_ask]:-ask first};allow=${LOTUS_L[ai_p_allow]:-allowed};never=${LOTUS_L[ai_p_never]:-never}"
      "choice|LOTUS_AI_PERM_WEB|${LOTUS_L[ai_p_web]:-Search and read the web}|allow=${LOTUS_L[ai_p_allow]:-allowed};ask=${LOTUS_L[ai_p_ask]:-ask first};never=${LOTUS_L[ai_p_never]:-never}"
      "choice|LOTUS_AI_PERM_LOTUS|${LOTUS_L[ai_p_lotus]:-Use Lotus features}|ask=${LOTUS_L[ai_p_ask]:-ask first};allow=${LOTUS_L[ai_p_allow]:-allowed};never=${LOTUS_L[ai_p_never]:-never}")
    _on bg && items+=(
      "head||$LOTUS_L[head_bg]|"
      "choice|LOTUS_BG_MODEL|$LOTUS_L[bg_model]|auto=$LOTUS_L[col_auto];birefnet=BiRefNet;birefnet-lite=BiRefNet Lite;inspyrenet=InSPyReNet"
      "choice|LOTUS_BG_BACKEND|$LOTUS_L[bg_backend]|auto=$LOTUS_L[col_auto];mps=$LOTUS_L[bg_mps];cpu=CPU"
      "path|LOTUS_BG_OUTPUT|$LOTUS_L[bg_output]|bgout"
      "choice|LOTUS_BG_REFINE|$LOTUS_L[bg_refine]|ask=$LOTUS_L[bg_refine_ask];always=$LOTUS_L[bg_refine_always];never=$LOTUS_L[bg_refine_never]"
      "bool|LOTUS_BG_PREVIEW|$LOTUS_L[bg_preview]|"
      "action|bgmodels|$LOTUS_L[bg_cache]|")
    _on pets && items+=(
      "head||$LOTUS_L[head_pets]|"
      "action|pets|$LOTUS_L[pet_manage]|"
      "bool|LOTUS_PET_START|$LOTUS_L[pet_start]|"
      "bool|LOTUS_PET_HELP|$LOTUS_L[pet_help]|"
      "bool|LOTUS_PET_REACT|$LOTUS_L[pet_react]|"
      "choice|LOTUS_PET_BRAIN|$LOTUS_L[pet_brain]|apple=Apple Intelligence;ai=$LOTUS_L[pet_brain_ai];off=$LOTUS_L[pet_brain_off]")
    items+=(
      "head||$LOTUS_L[head_diag]|"
      "choice|LOTUS_LOG_LEVEL|$LOTUS_L[log_level]|off=$LOTUS_L[log_off];warn=$LOTUS_L[log_warn];info=$LOTUS_L[log_info];debug=$LOTUS_L[log_debug];trace=$LOTUS_L[log_trace]"
      "choice|LOTUS_LOG_RETENTION|$LOTUS_L[log_keep]|1=1 $LOTUS_L[day];7=7 $LOTUS_L[days];30=30 $LOTUS_L[days];90=90 $LOTUS_L[days]"
      "bool|LOTUS_LOG_STARTUP|$LOTUS_L[log_startup]|"
      "action|log|$LOTUS_L[log_open]|"
      "head||$LOTUS_L[head_lotus]|"
      "action|shortcuts|$LOTUS_L[shortcuts_action]|"
      "action|setup|$LOTUS_L[setup_again]|"
      "action|uninstall|$LOTUS_L[uninstall]|"
    )
  }

  # QR codes (/qr): colors are rows of their own kind – ←→ go through the named ones of data/qr-colors.tsv, ⏎ takes
  # one of your own (#rrggbb); each shows a swatch of itself
  typeset -A _ls_hex=()
  _ls_qr_items() {
    lotus_lang_group qr
    local line id fgs= bgs= L
    local -a f
    for line in "${(@f)$(<$LOTUS_ROOT/data/qr-colors.tsv)}"; do
      [[ $line == \#* || -z $line ]] && continue
      f=("${(@ps:\t:)line}")
      _ls_hex[$f[1]]=$f[2]
      L=${LOTUS_L[qr_c_$f[1]]:-$f[4]}
      [[ $f[3] == fg ]] && fgs+="$f[1]=$L;" || bgs+="$f[1]=$L;"
    done
    local -a acc=(${=LOTUS_THEMES[$LOTUS_THEME]:-$LOTUS_THEMES[matcha]})
    _ls_hex[theme]=$acc[3] _ls_hex[transparent]=
    fgs+="theme=$LOTUS_L[qr_theme];white=$LOTUS_L[qr_c_white]"
    bgs+="transparent=$LOTUS_L[qr_transparent];black=$LOTUS_L[qr_c_black]"
    items+=(
      "head||$LOTUS_L[head_qr]|"
      "color|LOTUS_QR_FG|$LOTUS_L[qr_fg]|$fgs"
      "color|LOTUS_QR_BG|$LOTUS_L[qr_bg]|$bgs"
      "choice|LOTUS_QR_STYLE|$LOTUS_L[qr_style]|square=$LOTUS_L[qr_st_square];rounded=$LOTUS_L[qr_st_rounded];dots=$LOTUS_L[qr_st_dots]"
      "choice|LOTUS_QR_LEVEL|$LOTUS_L[qr_level]|L=$LOTUS_L[qr_lv_L];M=$LOTUS_L[qr_lv_M];Q=$LOTUS_L[qr_lv_Q];H=$LOTUS_L[qr_lv_H]"
      "choice|LOTUS_QR_MARGIN|$LOTUS_L[qr_margin]|0=$LOTUS_L[qr_mg_none];1=$LOTUS_L[qr_mg_one];2=${LOTUS_L[qr_mg_n]//\%s/2};4=$LOTUS_L[qr_mg_std];6=${LOTUS_L[qr_mg_n]//\%s/6}"
      "choice|LOTUS_QR_FORMAT|$LOTUS_L[qr_format]|jpg=JPG;png=PNG;svg=SVG"
      "choice|LOTUS_QR_SIZE|$LOTUS_L[qr_size]|512=512 px;1024=1024 px;2048=2048 px;4096=4096 px"
      "path|LOTUS_QR_OUTPUT|$LOTUS_L[qr_output]|qrout"
      "choice|LOTUS_QR_AFTER|$LOTUS_L[qr_after]|open=$LOTUS_L[qr_af_open];reveal=$LOTUS_L[qr_af_reveal];copy=$LOTUS_L[qr_af_copy];none=$LOTUS_L[qr_af_none]"
      "choice|LOTUS_QR_TERM|$LOTUS_L[qr_term]|auto=$LOTUS_L[qr_tm_auto];small=$LOTUS_L[qr_tm_small];large=$LOTUS_L[qr_tm_large]"
      "action|qrpreview|$LOTUS_L[qr_preview]|")
  }

  # Passwords (/password): the defaults of a random one, the sentence's number words, the clipboard
  _ls_pw_items() {
    lotus_lang_group password
    items+=(
      "head||$LOTUS_L[head_pw]|"
      "choice|LOTUS_PW_LENGTH|$LOTUS_L[pw_s_length]|12=12;16=16;20=20;24=24;32=32;64=64"
      "bool|LOTUS_PW_LOWER|$LOTUS_L[pw_s_lower]|"
      "bool|LOTUS_PW_UPPER|$LOTUS_L[pw_s_upper]|"
      "bool|LOTUS_PW_DIGITS|$LOTUS_L[pw_s_digits]|"
      "bool|LOTUS_PW_SYMBOLS|$LOTUS_L[pw_s_symbols]|"
      "bool|LOTUS_PW_AVOID|$LOTUS_L[pw_s_avoid]|"
      "bool|LOTUS_PW_REPLACE|$LOTUS_L[pw_s_replace]|"
      "choice|LOTUS_PW_CLEAR|$LOTUS_L[pw_s_clear]|0=$LOTUS_L[pw_s_never];30=${LOTUS_L[pw_s_after]//\%s/30 s};60=${LOTUS_L[pw_s_after]//\%s/1 min};120=${LOTUS_L[pw_s_after]//\%s/2 min}")
  }

  # A swatch of a color: ██ in it (a transparent ground as a checkerboard ▚) → REPLY
  _ls_swatch() {
    local v=$1 rgb=
    if [[ -n ${_ls_hex[$v]+x} ]]; then v=$_ls_hex[$v]; fi
    if [[ -z $v ]]; then REPLY=$'\e['"${LOTUS_C[dim]}m▚▚"$'\e[0m'; return; fi
    if [[ $v == *\;*\;* ]]; then rgb=$v
    elif [[ $v == \#[0-9a-fA-F](#c6) ]]; then rgb="$(( 16#${v[2,3]} ));$(( 16#${v[4,5]} ));$(( 16#${v[6,7]} ))"
    else REPLY='  '; return; fi
    lotus_sgr $rgb
    REPLY=$'\e['"${REPLY}m██"$'\e[0m'
  }

  _ls_field() { reply=("${(@s:|:)items[$1]}") }

  _ls_move() {
    local -i n=${#items} j=$sel
    repeat $n; do
      (( j = (j - 1 + $1 + n) % n + 1 ))
      _ls_field $j
      [[ $reply[1] != head ]] && { sel=$j; return }
    done
  }

  # All rows of the menu; only the part around the selection fits on screen
  _ls_draw() {
    local acc=$LOTUS_C[accent] dim=$LOTUS_C[dim] t k label v shown
    local -a vals keys rows
    local -i selrow h
    for i in {1..${#items}}; do
      _ls_field $i
      t=$reply[1] k=$reply[2] label=$reply[3]
      if [[ $t == head ]]; then
        (( i > 1 )) && rows+=("")
        rows+=("  "$'\e['"${dim}m${label:u}"$'\e[0m')
        continue
      fi
      [[ -n $k && $t != (feature|action) ]] && v=${(P)k} || v=
      case $t in
        feature) lotus_feature_on $k && shown=$'\e['"${LOTUS_C[key]}m● $LOTUS_L[on]"$'\e[0m' \
                        || shown=$'\e['"${dim}m○ ${(L)LOTUS_L[off]}"$'\e[0m' ;;
        path)   ui_path "${v/#\~/$HOME}" $(( ${COLUMNS:-80} - 42 )); shown=$REPLY
                (( i == sel )) && shown+=$'\e['"${dim}m  $LOTUS_L[edit]"$'\e[0m' ;;
        bool)   (( v )) && shown=$'\e['"${LOTUS_C[key]}m● $LOTUS_L[on]"$'\e[0m' \
                        || shown=$'\e['"${dim}m○ ${(L)LOTUS_L[off]}"$'\e[0m' ;;
        choice) vals=(${(s:;:)reply[4]}); keys=(${vals%%=*})
                shown=${${vals[${keys[(i)$v]}]}#*=}
                [[ -z $shown ]] && shown=$v
                (( i == sel )) && shown="‹ $shown ›" ;;
        color)  vals=(${(s:;:)reply[4]}); keys=(${vals%%=*})
                shown=${${vals[${keys[(Ie)$v]}]}#*=}
                [[ -z $shown ]] && shown="$v"$'\e['"${dim}m ($LOTUS_L[qr_own])"$'\e[0m'
                _ls_swatch $v
                (( i == sel )) && shown="‹ $shown ›"$'\e['"${dim}m  ⏎ #rrggbb"$'\e[0m'
                shown="$REPLY $shown" ;;
        text)   shown=${v:-$'\e['"${dim}m–"$'\e[0m'}; (( i == sel )) && shown+=$'\e['"${dim}m  $LOTUS_L[edit]"$'\e[0m' ;;
        action) shown=; (( i == sel )) && shown=$'\e['"${dim}m$LOTUS_L[run]"$'\e[0m' ;;
      esac
      label=${(r:32:)label}
      [[ $k == uninstall ]] && label=$'\e[38;5;203m'"$label"$'\e[0m'
      if (( i == sel )); then
        selrow=$(( ${#rows} + 1 ))
        rows+=($'  \e['"${acc}m›"$'\e[0;1m '"$label"$'\e[0m'"$shown")
      else
        rows+=("    $label$shown")
      fi
    done
    (( h = ${LINES:-24} - 7, h = h < 6 ? 6 : h ))
    (( selrow < top + 1 )) && (( top = selrow > 2 ? selrow - 2 : 1 ))
    (( selrow > top + h - 2 )) && (( top = selrow - h + 2 ))
    (( top > ${#rows} - h + 1 )) && (( top = ${#rows} - h + 1 ))
    (( top < 1 )) && top=1
    local out=$'\e[H\e[K\n'
    out+="  "$'\e[1;'"${acc}mlotus"$'\e[0;'"${dim}m / $LOTUS_L[settings] · v$LOTUS_VERSION"$'\e[0m\e[K\n\e[K\n'
    for (( i = top; i < top + h && i <= ${#rows}; i++ )); do out+="${rows[i]}"$'\e[K\n'; done
    out+=$'\e[K\n  \e['"${dim}m$LOTUS_L[footer]"$'\e[0m\e[K\n'
    out+="  ${msg}"$'\e[K\e[J'
    print -rn -- $out
    msg=
  }

  # Asks at the bottom of the screen; returns 0 for yes
  _ls_ask() {
    print -n $'\e['"${LINES:-24};1H"$'\e[K\e[?25h  '
    read -q "?$1"
    local -i yes=$?
    print -n $'\e[?25l'
    return yes
  }

  # Runs a bigger screen (logos, shortcuts, …), then comes back to the menu.
  # Full-screen tools (the log) return on their own, the others wait for a key.
  _ls_run() {
    print -n $'\e[H\e[2J\e[?25h'
    source $LOTUS_ROOT/lib/cmd/$1.zsh
    lotus_cmd_$1 "${@[2,-1]}"
    lotus_load; _ls_items
    print -n $'\e[?25l'
    if [[ $1 != (log|pets) ]]; then ui_dim "$LOTUS_L[back]"; ui_key; fi
    print -n $'\e[2J'
  }

  # After the list changed (a feature was turned on or off): select the same row again
  _ls_reselect() {
    local -i j
    for (( j = 1; j <= ${#items}; j++ )); do [[ ${items[j]} == "$1|"* ]] && { sel=j; return } done
  }

  _ls_change() {
    _ls_field $sel
    local t=$reply[1] k=$reply[2]
    local -a vals keys
    local -i j
    case $t in
      bool)
        (( ${(P)k} )) && typeset -g $k=0 || typeset -g $k=1 ;;
      feature)
        lotus_feature_on $k && lotus_feature_set $k 0 || lotus_feature_set $k 1
        lotus_save; lotus_load; _ls_items; _ls_reselect "feature|$k"
        msg=$'\e['"${LOTUS_C[key]}m$LOTUS_L[saved]"$'\e[0m'
        return ;;
      path)
        case $reply[4] in
          qrout) _ls_run qr qr output ;;
          *)     _ls_run bg bg output ;;
        esac
        return ;;
      color)
        if [[ $1 == edit ]]; then
          local new hex
          print -n $'\e['"${LINES:-24};1H"$'\e[K\e[?25h  '"$reply[3] – $LOTUS_L[qr_hex_prompt]: "
          read -r new
          print -n $'\e[?25l'
          new=${${new##[[:space:]]#}%%[[:space:]]#}
          [[ -z $new ]] && return
          hex=${(L)new#\#}
          [[ $hex == [0-9a-f](#c3) ]] && hex=${hex[1]}${hex[1]}${hex[2]}${hex[2]}${hex[3]}${hex[3]}
          if [[ $hex != [0-9a-f](#c6) ]]; then
            msg=$'\e[38;5;203m'"${LOTUS_L[qr_hex_bad]//\%s/$new}"$'\e[0m'
            return
          fi
          typeset -g $k="#$hex"
        else
          vals=(${(s:;:)reply[4]}); keys=(${vals%%=*})
          j=${keys[(Ie)${(P)k}]}
          (( j == 0 && $1 < 0 )) && j=1
          (( j = (j - 1 + $1 + ${#keys}) % ${#keys} + 1 ))
          typeset -g $k=$keys[j]
        fi ;;
      choice)
        vals=(${(s:;:)reply[4]}); keys=(${vals%%=*})
        j=${keys[(i)${(P)k}]}
        (( j = (j - 1 + $1 + ${#keys}) % ${#keys} + 1 ))
        typeset -g $k=$keys[j] ;;
      text)
        local new
        print -n $'\e['"${LINES:-24};1H"$'\e[K\e[?25h  '"$reply[3]: "
        read -r new
        print -n $'\e[?25l'
        [[ $k == LOTUS_NAME && -z ${new// } ]] && return
        typeset -g $k=${new## #} ;;
      action)
        case $k in
          uninstall) _ls_ask "$LOTUS_L[confirm_un]" && rc=10 ;;
          logos)     _ls_run logo logo ;;
          shortcuts) _ls_run shortcuts shortcuts ;;
          setup)     _ls_run setup setup ;;
          aikey)     _ls_run ai ai key ;;
          aillm)     _ls_run ai ai local ;;
          aiserver)  _ls_run ai ai server ;;
          bgmodels)  _ls_run bg bg models ;;
          log)       _ls_run log log ;;
          pets)      _ls_run pets pets ;;
          qrpreview) _ls_run qr qr preview ;;
        esac
        return ;;
    esac
    if [[ $k == LOTUS_HUSH ]]; then
      if (( LOTUS_HUSH )); then
        [[ -e $hush ]] || { : >| $hush; zf_mkdir -p $LOTUS_CONF; : >| $hush_mark }
      else
        rm -f $hush $hush_mark
      fi
    else
      lotus_save
      _lotus_log_max=-1
      lotus_lang
      lotus_lang_group qr          # the texts of the QR and password rows (lotus_lang starts the groups again)
      lotus_lang_group password
      lotus_colors
      [[ $k == (LOTUS_LANG|LOTUS_LOGO_THEME|LOTUS_THEME) ]] && _ls_items
    fi
    msg=$'\e['"${LOTUS_C[key]}m$LOTUS_L[saved]"$'\e[0m'
  }

  _ls_preview() {
    print -n $'\e[H\e[2J'
    lotus_render
    print -n $'\n  \e['"${LOTUS_C[dim]}m$LOTUS_L[back]"$'\e[0m'
    read -rsk1
    print -n $'\e[2J'
  }

  _ls_items
  [[ $start == qr ]] && _ls_reselect "color|LOTUS_QR_FG"
  [[ $start == password ]] && _ls_reselect "choice|LOTUS_PW_LENGTH"
  print -n $'\e[?1049h\e[?25l\e[2J'
  trap 'print -n "\e[?1049l\e[?25h"' EXIT
  trap 'return 130' INT

  while (( rc == 0 )); do
    _ls_draw
    read -rsk1 key || break
    if [[ $key == $'\e' ]]; then
      read -rsk2 -t 0.05 rest && key+=$rest
    fi
    case $key in
      $'\e[A'|k)                  _ls_move -1 ;;
      $'\e[B'|j)                  _ls_move 1 ;;
      $'\n'|$'\r')               _ls_field $sel; if [[ $reply[1] == color ]]; then _ls_change edit; else _ls_change 1; fi ;;
      $'\e[C'|l|' ')             _ls_change 1 ;;
      $'\e[D'|h)                  _ls_field $sel; [[ $reply[1] == (text|action|path) ]] || _ls_change -1 ;;
      v|p)                        _ls_preview ;;
      r)  if _ls_ask "$LOTUS_L[confirm_reset] "; then
            local name=$LOTUS_NAME lang=$LOTUS_LANG off=$LOTUS_FEATURES_OFF bg=$LOTUS_BG_READY
            local -A shortcuts=("${(@kv)LOTUS_SHORTCUTS}")
            lotus_defaults; LOTUS_NAME=$name LOTUS_LANG=$lang LOTUS_CONFIGURED=1 LOTUS_CONFIG_VERSION=3
            LOTUS_FEATURES_OFF=$off LOTUS_BG_READY=$bg
            LOTUS_SHORTCUTS=("${(@kv)shortcuts}")
            lotus_save; lotus_lang; lotus_colors; _ls_items
            msg=$'\e['"${LOTUS_C[key]}m$LOTUS_L[reset_done]"$'\e[0m'
          fi ;;
      q|Q|$'\e')                  break ;;
    esac
  done

  unfunction _ls_items _ls_qr_items _ls_pw_items _ls_swatch _ls_field _ls_move _ls_draw _ls_ask _ls_run _ls_change _ls_preview _ls_reselect _on
  if (( rc == 10 )); then
    print -n $'\e[?1049l\e[?25h'
    source $LOTUS_ROOT/lib/cmd/system.zsh
    lotus_uninstall --yes
  fi
  return rc
}
