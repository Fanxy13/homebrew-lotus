# lotus – the Minecraft web panel from the terminal (the panel itself: lib/mc/web/panel.py, Python's standard library).
#   /mc web                  starts the panel in the background (once) and opens it in the browser
#   /mc web --lan            the same, and phones and computers in the same Wi-Fi may open it too (with the key)
#   /mc web stop|status|url  stops it, says whether it runs, prints the sign-in link
#   lotus mc mcp             the panel's tools for an AI over MCP on stdin/stdout (starts the panel when needed)
#   lotus mc java [major]    installs the Java a Minecraft version needs (the web setup points here)
# The panel keeps running when the browser closes – planned restarts need it. Its state: $LOTUS_STATE/mc-web
# (panel.json: pid, port; key: the sign-in key, only you can read it; panel.log).

typeset -g MCW_STATE=$LOTUS_STATE/mc-web

# The running panel → MCW_PID MCW_PORT MCW_VER; status 1 when none runs
_mcweb_state() {
  typeset -gi MCW_PID=0 MCW_PORT=0
  typeset -g MCW_VER= MCW_LAN=0
  local f=$MCW_STATE/panel.json
  [[ -r $f ]] || return 1
  local j=$(<$f)
  [[ $j == (#b)*\"pid\":\ ([0-9]##)* ]] && MCW_PID=$match[1]
  [[ $j == (#b)*\"port\":\ ([0-9]##)* ]] && MCW_PORT=$match[1]
  [[ $j == (#b)*\"version\":\ \"([^\"]#)\"* ]] && MCW_VER=$match[1]
  [[ $j == *\"lan\":\ true* ]] && MCW_LAN=1
  if (( ! MCW_PID || ! MCW_PORT )) || ! kill -0 $MCW_PID 2>/dev/null || [[ $(ps -p $MCW_PID -o args= 2>/dev/null) != *panel.py* ]]; then
    rm -f -- $f
    MCW_PID=0 MCW_PORT=0
    return 1
  fi
}

# Starts the panel (in its own session, so a closed terminal does not stop it) → status 0 when it answers
_mcweb_start() {   # [lan]
  if (( ! $+commands[python3] )); then
    ui_error "$LOTUS_L[mcw_python]" "" "${${LOTUS_OS:#macos}:+$LOTUS_L[mcw_python_linux]}${${LOTUS_OS:#linux}:+xcode-select --install}"
    return 1
  fi
  zf_mkdir -p $MCW_STATE 2>/dev/null
  chmod 700 $MCW_STATE 2>/dev/null
  rm -f -- $MCW_STATE/panel.json
  lotus_os_detach env PYTHONDONTWRITEBYTECODE=1 LOTUS_ROOT=$LOTUS_ROOT LOTUS_STATE=$LOTUS_STATE LOTUS_CACHE=$LOTUS_CACHE \
    LOTUS_DATA=$LOTUS_DATA LOTUS_MC_HOME=$MC_HOME LOTUS_SETTINGS=$LOTUS_CONF/settings.zsh LOTUS_THEME=$LOTUS_THEME \
    LOTUS_VERSION=$LOTUS_VERSION LOTUS_MC_WEB_LAN=${1:-0} ${LOTUS_MC_WEB_PORT:+LOTUS_MC_WEB_PORT=$LOTUS_MC_WEB_PORT} \
    python3 -B $LOTUS_ROOT/lib/mc/web/panel.py
  local -i i
  for (( i = 0; i < 300; i++ )); do      # 30 seconds: a slow or busy computer takes a while for Python's first start
    _mcweb_state && curl -s -m 1 -o /dev/null "http://127.0.0.1:$MCW_PORT/favicon.svg" && return 0
    sleep 0.1
  done
  return 1
}

# Running, in this version of Lotus (after an update the old one makes way) → status 0
_mcweb_ensure() {   # [lan]
  if _mcweb_state; then
    [[ $MCW_VER == $LOTUS_VERSION && ( -z $1 || $1 == $MCW_LAN ) ]] && return 0
    kill -TERM $MCW_PID 2>/dev/null
    local -i i
    for (( i = 0; i < 30; i++ )); do kill -0 $MCW_PID 2>/dev/null || break; sleep 0.1; done
  fi
  _mcweb_start ${1:-0}
}

_mcweb_url() { REPLY="http://127.0.0.1:$MCW_PORT/?key=$(<$MCW_STATE/key)" }

lotus_mc_web() {
  lotus_lang_group mc
  case ${1:-} in
    ''|open|start|--lan)
      local lan=0
      [[ $1 == --lan || $2 == --lan ]] && lan=1
      ui_step "$LOTUS_L[mcw_starting]"
      if ! _mcweb_ensure $lan; then
        ui_error "$LOTUS_L[mcw_failed]" "" "$MCW_STATE/panel.log"
        return 1
      fi
      _mcweb_url
      local url=$REPLY
      lotus_log INFO minecraft "Web panel on port $MCW_PORT"
      ui_success "${LOTUS_L[mcw_open]//\%s/http://127.0.0.1:$MCW_PORT}"
      if (( lan )); then
        lotus_os_lan_ip
        [[ -n $REPLY ]] && ui_dim "  ${LOTUS_L[mcw_lan]//\%s/http://$REPLY:$MCW_PORT/?key=…}"
      fi
      ui_dim "  $LOTUS_L[mcw_keeps]"
      lotus_os_open "$url" 2>/dev/null || lotus_os_open_failed "$url"
      ;;
    stop)
      if _mcweb_state; then
        kill -TERM $MCW_PID 2>/dev/null
        ui_success "$LOTUS_L[mcw_stopped]"
      else
        ui_info "$LOTUS_L[mcw_not_running]"
      fi
      ;;
    status)
      if _mcweb_state; then ui_success "${LOTUS_L[mcw_running]//\%s/http://127.0.0.1:$MCW_PORT}"
      else ui_info "$LOTUS_L[mcw_not_running]"; return 1; fi
      ;;
    url)
      _mcweb_ensure || return 1
      _mcweb_url
      print -r -- $REPLY
      ;;
    help|-h|--help)
      ui_text "/mc web          $LOTUS_L[mcw_h_open]"
      ui_text "/mc web --lan    $LOTUS_L[mcw_h_lan]"
      ui_text "/mc web stop     $LOTUS_L[mcw_h_stop]"
      ui_text "lotus mc mcp     $LOTUS_L[mcw_h_mcp]"
      ;;
    *)
      ui_error "Unknown option: $1" "" "/mc web [--lan|stop|status|url]"
      return 2
      ;;
  esac
}

# MCP over stdin/stdout – nothing but JSON-RPC may go to stdout, so every message of ours goes to stderr
lotus_mc_mcp() {
  _mcweb_ensure >/dev/null 2>&1 || { print -u2 -r -- "The Lotus Minecraft panel could not start – see $MCW_STATE/panel.log"; return 1 }
  exec env LOTUS_STATE=$LOTUS_STATE python3 -B $LOTUS_ROOT/lib/mc/web/panel.py --mcp-stdio
}

# Java for a Minecraft version: the version's own number, or the one the newest release needs
lotus_mc_java() {
  local major=$1
  if [[ $major != <8-99> ]]; then
    local manifest=$(curl -fsSL -m 10 https://piston-meta.mojang.com/mc/game/version_manifest_v2.json 2>/dev/null)
    local latest=$(print -r -- $manifest | lotus_jq -r '.latest.release' 2>/dev/null)
    local vurl=$(print -r -- $manifest | lotus_jq -r --arg v "$latest" '.versions[] | select(.id == $v) | .url' 2>/dev/null)
    major=$(curl -fsSL -m 10 "$vurl" 2>/dev/null | lotus_jq -r '.javaVersion.majorVersion // empty' 2>/dev/null)
    [[ $major == <8-99> ]] || major=21
  fi
  if lotus_os_java $major; then
    ui_success "Java $major: $(lotus_mc_java_label $REPLY)"
    return 0
  fi
  lotus_mc_install_java $major || return 1
  lotus_os_java $major && ui_success "Java $major: $(lotus_mc_java_label $REPLY)"
}
