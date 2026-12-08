# lotus – /ios mac, also /ipa: an iPhone or iPad app (an IPA) becomes a Mac app – on Macs with Apple silicon.
#   /ios mac                         drop an IPA into the window; the apps converted so far below it
#   /ios mac <app.ipa|App.app> …     convert it into ~/Applications, signed on this Mac – also an iPhone .app folder,
#                                    or an app Sideloadly installed (its Apple ID signature runs out after 7 days)
#        --to <folder>               somewhere else than ~/Applications
#        --name <name>               another name in the Finder (default: its name on the iPhone)
#        --no-sandbox                without a container of its own: the app sees your home folder
#        --plain                     without Lotus' support library (the Keychain and App Groups, see below)
#        --keep-extensions           keep widgets and other app extensions – they rarely work on a Mac
#        --sign <identity>           a certificate from your keychain instead of an ad-hoc signature
#        -y, --yes                   no questions: an older version is replaced, nothing opens
#   /ios mac list                    the converted apps; a broken signature is renewed on the spot
#   /ios mac resign [<app>|all]      sign again – after you changed or added files (tweaks), or when macOS says "damaged"
#   /ios mac open <app>              open it: a broken signature is renewed first, a crash at the start is explained
#   /ios mac remove <app>            to the Trash; its data stays in ~/Library/Containers/<id>
#
# How: the IPA is unpacked. Every program in it – the app, its frameworks, injected tweaks – is switched from iOS to
# Mac Catalyst: one field in its load commands (lib/ios/macho.pl), the code stays as it is. What cannot run on a Mac
# goes: the Watch app, App Clips, extensions, the old signatures and the provisioning profile. The app gets the App
# Sandbox (a container of its own, as on the iPhone) and Lotus' support library (lib/ios/keychain.c, groups.m): an app
# signed on this Mac may not use the Keychain or App Group folders, so their contents are kept in its container.
# Then everything is signed on this Mac, inside out: ad hoc, no Apple ID, nothing runs out. Encrypted IPAs, as the
# App Store delivers them, cannot be converted – Lotus does not decrypt apps.

typeset -g LOTUS_LOG_COMP=ios
typeset -g IOSM_SUPPORT=@executable_path/Frameworks/LotusSupport.dylib
typeset -g IOSM_REG=$LOTUS_STATE/ios-mac.tsv        # converted apps outside the Applications folders: path ⇥ bundle id
typeset -ga IOSM_ROOTS=(${HOME:a}/Applications /Applications)   # where converted apps are found without a note
typeset -g IOSM_LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
typeset -ga IOSM_IN=() IOSM_MISSING=()
typeset -gA IOSM_OPT=()

ios_mac() {
  case $1 in
    list|ls)                      ios_mac_list ;;
    resign|sign|repair)           shift; ios_mac_resign "$@" ;;
    open|run|start)               shift; ios_mac_open "$@" ;;
    remove|rm|uninstall|delete)   shift; ios_mac_remove "$@" ;;
    help|-h|--help)               ios_mac_help ;;
    '')                           if ui_has_tty; then ios_mac_home; else ios_mac_help; fi ;;
    *)                            ios_mac_convert "$@" ;;
  esac
}

ios_mac_help() {
  ui_hero "iPhone app → Mac app" "An IPA becomes a Mac app on $LOTUS_THIS – signed here, nothing runs out"
  local k=$'\e['"$LOTUS_C[key]m" d=$'\e['"$LOTUS_C[dim]m" r
  local -a rows=(
    "/ipa|drop an IPA into the window – your converted apps below"
    "/ipa <file.ipa>|convert it into ~/Applications – also an iPhone .app, or one Sideloadly installed"
    "  --to <folder>|somewhere else than ~/Applications"
    "  --name <name>|another name in the Finder"
    "  --no-sandbox|no container of its own – the app sees your home folder"
    "  --plain|without Lotus' Keychain and App Group support"
    "  --keep-extensions|keep widgets and other extensions (they rarely work on a Mac)"
    "  --sign <identity>|your own certificate instead of an ad-hoc signature"
    "  -y|no questions: an older version is replaced, nothing opens"
    "/ipa list|your converted apps – a broken signature is renewed on the spot"
    "/ipa resign [app|all]|sign again, after you changed or added files (tweaks)"
    "/ipa open <app>|open it – and if it closes at once, say why"
    "/ipa remove <app>|to the Trash (its data stays in ~/Library/Containers)"
    "/ios mac …|the same as /ipa …")
  for r in $rows; do print -r -- "    ${k}${(r:28:)${r%|*}}${_UI_R}${r##*|}"; done     # (the last | – [app|all])
  ui_blank
  ui_section Examples; ui_blank
  print -r -- "    ${d}/ipa ~/Downloads/MyGame.ipa${_UI_R}"
  print -r -- "    ${d}/ipa /Applications/MyGame.app        ${_UI_R}${d}(installed with Sideloadly)${_UI_R}"
  print -r -- "    ${d}/ipa resign all${_UI_R}"
  ui_blank
  ui_dim "  Needs a Mac with Apple silicon. The IPA must be decrypted: App Store IPAs are encrypted, Lotus does not decrypt apps."
  ui_dim "  For an encrypted one, Lotus finds the app in the App Store – a Mac installs many iPhone and iPad apps from there."
  ui_blank
}

# ── What this Mac can do ──────────────────────────────────────

_iosm_ready() {
  if [[ $LOTUS_OS != macos ]]; then
    ui_error "Only on a Mac" "iPhone and iPad apps run on Macs with Apple silicon (M1 and newer)."
    return 1
  fi
  if [[ $(sysctl -n hw.optional.arm64 2>/dev/null) != 1 ]]; then
    ui_error "This Mac has an Intel processor" "iPhone and iPad apps run only on Macs with Apple silicon (M1 and newer)."
    return 1
  fi
}

# The newest Mac Catalyst version this macOS runs, in iOS numbers (macOS 11 ⇒ 14 … macOS 15 ⇒ 18, from 26 on the same)
_iosm_catalyst() {
  local v=${IOSM_MACOS:-$(sw_vers -productVersion 2>/dev/null)}
  local -i major=${v%%.*}
  local minor=0
  [[ $v == *.* ]] && minor=${${v#*.}%%.*}
  (( major >= 26 )) && REPLY=$major.$minor || REPLY=$(( major + 3 )).$minor
}

# <plist> <key[:key…]> → the value (PlistBuddy answers a file that is not there on stdout: "File Doesn't Exist, Will Create")
_iosm_pl() { [[ -f $1 ]] && /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null }

# The first or last line of a text → REPLY (${${(f)x}[1]} would give the first letter of a text of one line)
_iosm_first() { local -a l=(${(f)1}); REPLY=$l[1] }
_iosm_last()  { local -a l=(${(f)1}); REPLY=$l[-1] }

# 1536000 → "1.5 MB" (1000s, as the Finder counts)
_iosm_human() {
  local -F b=$1
  if   (( b >= 1e9 )); then printf '%.1f GB' $(( b / 1e9 ))
  elif (( b >= 1e6 )); then printf '%.1f MB' $(( b / 1e6 ))
  else printf '%d KB' $(( (b + 999) / 1000 )); fi
}

# ── What comes in ─────────────────────────────────────────────

# Arguments → IOSM_IN (paths that are there; a folder of IPAs gives its IPAs), IOSM_MISSING
_iosm_collect() {
  local -a in=("${(@)@:#}") found=()          # (an empty argument would be the current folder)
  local -i i=1 j ok
  IOSM_IN=() IOSM_MISSING=()
  while (( i <= ${#in} )); do
    ui_clean_path "${in[i]}"
    if [[ -e $REPLY ]]; then found+=($REPLY); (( i++ )); continue; fi
    ok=0
    for (( j = i + 1; j <= ${#in}; j++ )); do      # a path with spaces that was not quoted
      ui_clean_path "${(j: :)in[i,j]}"
      if [[ -e $REPLY ]]; then found+=($REPLY); (( i = j + 1 )); ok=1; break; fi
    done
    (( ok )) || { IOSM_MISSING+=("${in[i]}"); (( i++ )) }
  done
  local p
  for p in $found; do
    if [[ -d $p && $p != *.app && ! -d $p/Payload ]]; then IOSM_IN+=($p/*.(#i)ipa(N.on))
    else IOSM_IN+=($p); fi
  done
}

# What a path is → IOSM_KIND (ipa | app | wrapped), IOSM_SRC (the IPA, or the iPhone app's folder); IOSM_WHY when not
_iosm_source() {
  local p=$1
  typeset -g IOSM_KIND= IOSM_SRC= IOSM_WHY=
  if [[ -f $p ]]; then
    if [[ $(head -c 2 -- $p 2>/dev/null) != PK ]]; then IOSM_WHY="it is not an IPA (an IPA is a zip file)"; return 1; fi
    IOSM_KIND=ipa IOSM_SRC=$p; return 0
  fi
  [[ -d $p ]] || { IOSM_WHY="it is not there"; return 1 }
  local -a inner
  if [[ -d $p/Wrapper ]]; then                       # installed with Sideloadly (or from the App Store): Wrapper/<x>.app
    inner=($p/Wrapper/*.app(N/))
    (( ${#inner} == 1 )) || { IOSM_WHY="there is no app in its Wrapper folder"; return 1 }
    IOSM_KIND=wrapped IOSM_SRC=$inner[1]; return 0
  fi
  if [[ -f $p/Info.plist && -n $(_iosm_pl $p/Info.plist LotusIPA:Lotus) ]]; then
    IOSM_WHY="Lotus converted it already – /ipa resign signs it again"; return 1
  fi
  if [[ -f $p/Contents/Info.plist ]]; then IOSM_WHY="it is a Mac app already"; return 1; fi
  if [[ -f $p/Info.plist ]]; then IOSM_KIND=app IOSM_SRC=$p; return 0; fi
  inner=($p/Payload/*.app(N/))                       # an unpacked IPA
  (( ${#inner} == 1 )) && { IOSM_KIND=app IOSM_SRC=$inner[1]; return 0 }
  IOSM_WHY="it is neither an IPA nor an iPhone app"
  return 1
}

# The app's Info.plist inside an IPA, without unpacking all of it → <out>
_iosm_ipa_info() {   # <ipa> <out>
  local entry
  entry=$(unzip -Z1 -- $1 2>/dev/null | grep -m1 -E '^Payload/[^/]+\.app/Info\.plist$') || return 1
  unzip -p -- $1 "${entry//(#m)[\[\]\*\?]/\\$MATCH}" >| $2 2>/dev/null && [[ -s $2 ]]
}

# Unpacks an IPA into <dir>, with a progress bar in a terminal; status 1 when it is broken
_iosm_unzip() {   # <ipa> <dir>
  local ipa=$1 dir=$2 line
  local -i total n=0 last=-1 pct rc
  if [[ -t 1 ]]; then
    total=$(unzip -Z1 -- $ipa 2>/dev/null | wc -l)
    (( total > 0 )) || return 1
    unzip -o -- $ipa -d $dir 2>/dev/null | while read -r line; do
      (( n++, pct = n * 100 / total ))
      (( pct > 99 )) && pct=99
      (( pct != last )) && { ui_progress "Unpacking" $pct; last=pct }
    done
    rc=$pipestatus[1]
    ui_progress "Unpacking" 100
  else
    unzip -qq -o -- $ipa -d $dir 2>/dev/null
    rc=$?
  fi
  (( rc <= 1 )) && return 0         # 1: warnings only
  # what unzip cannot read, ditto may
  rm -rf -- $dir/Payload
  ditto -x -k -- $ipa $dir 2>/dev/null
}

# The team the app was signed for (some apps read it from the Keychain) → REPLY, or empty
_iosm_team() {   # <app> <program> <work dir>
  local ent=$3/orig-entitlements.plist v
  REPLY=
  if codesign -d --entitlements - --xml "$1/$2" >| $ent 2>/dev/null && [[ -s $ent ]]; then
    v=$(_iosm_pl $ent com.apple.developer.team-identifier)
    [[ -z $v ]] && { v=$(_iosm_pl $ent application-identifier); [[ $v == *.* ]] && v=${v%%.*} || v= }
  fi
  if [[ -z $v && -f $1/embedded.mobileprovision ]]; then
    security cms -D -i $1/embedded.mobileprovision >| $3/profile.plist 2>/dev/null && v=$(_iosm_pl $3/profile.plist TeamIdentifier:0)
  fi
  [[ $v == [A-Z0-9](#c10) ]] && REPLY=$v
  return 0
}

# ── The parts of a conversion ─────────────────────────────────

# Lotus' support library for converted apps (Keychain, App Groups), built once with the Command Line Tools → REPLY.
# Status 1: no Command Line Tools (Homebrew needs them, so they are there on almost every Mac with Lotus), 2: not built
_iosm_support_lib() {
  local -a src=($LOTUS_ROOT/lib/ios/keychain.c $LOTUS_ROOT/lib/ios/groups.m)
  local sum=$(cat $src | cksum)
  REPLY=$LOTUS_CACHE/bin/LotusSupport-${sum%% *}.dylib
  [[ -r $REPLY ]] && return 0
  local lib=$REPLY
  { xcode-select -p && xcrun --find clang } >/dev/null 2>&1 || return 1
  zf_mkdir -p ${lib:h}
  lotus_log INFO ios "Building LotusSupport.dylib"
  if ! xcrun clang -target arm64-apple-ios14.0-macabi -dynamiclib -O2 -fobjc-arc -o $lib.tmp $src \
       -framework Foundation -framework Security -framework CoreFoundation -install_name $IOSM_SUPPORT \
       >/dev/null 2>$LOTUS_CACHE/LotusSupport-build.log; then
    rm -f $lib.tmp
    lotus_log ERROR ios "LotusSupport: the compiler failed, see $LOTUS_CACHE/LotusSupport-build.log"
    return 2
  fi
  zf_mv -f $lib.tmp $lib
  rm -f ${lib:h}/LotusSupport-^${${lib:t}#LotusSupport-}(N)    # older builds
  REPLY=$lib
}

# Copies the support library into the app and links it in: into its program – or, when the program's header has no
# room for one more library, into one of the app's own frameworks that the program loads at its start.
# Status 1: no Command Line Tools, 2: no room anywhere, 3: the library could not be built
_iosm_add_support() {   # <app> <program> <work dir>
  local app=$1 exe=$2 line name t
  local -a cand=($1/$2) rpaths=() deps
  _iosm_support_lib
  case $? in 0) ;; 1) return 1 ;; *) return 3 ;; esac
  zf_mkdir -p $app/Frameworks
  cp -f -- $REPLY $app/Frameworks/LotusSupport.dylib || return 3
  # the app's own libraries the program loads at its start: @rpath/…, @executable_path/…, @loader_path/…
  deps=(${(f)"$(perl $LOTUS_ROOT/lib/ios/macho.pl deps $app/$exe 2>/dev/null)"})
  for line in ${(M)deps:#rpath$'\t'*}; do rpaths+=(${line#rpath$'\t'}); done
  (( ${#rpaths} )) || rpaths=(@executable_path/Frameworks)
  for line in ${(M)deps:#dylib$'\t'*}; do
    name=${line#dylib$'\t'}
    case $name in
      @rpath/*)
        for t in $rpaths; do
          t=${${t/#@executable_path/$app}/#@loader_path/$app}/${name#@rpath/}
          [[ -f $t ]] && { cand+=($t); break }
        done ;;
      @executable_path/*|@loader_path/*)
        t=$app/${name#@*/}
        [[ -f $t ]] && cand+=($t) ;;
    esac
  done
  for t in $cand; do
    [[ ${t:A} == ${app:A}/* ]] || continue          # never a file outside the app
    if perl $LOTUS_ROOT/lib/ios/macho.pl insert $t $IOSM_SUPPORT >/dev/null 2>>$3/insert.err; then
      [[ $t != $app/$exe ]] && lotus_log INFO ios "LotusSupport is linked through ${t#$app/}: $exe has no room"
      return 0
    fi
  done
  lotus_log WARN ios "LotusSupport not linked: ${"$(<$3/insert.err)"//$'\n'/; }"
  rm -f -- $app/Frameworks/LotusSupport.dylib
  return 2
}

# The entitlements of a converted app → <out>: the App Sandbox with what the app asks for in its Info.plist
# (camera, microphone, location …); the network and game controllers always. Nothing an Apple ID would have to allow.
_iosm_entitlements() {   # <app> <out> <sandbox 1|0>
  local dump=$'\n'$(plutil -p $1/Info.plist 2>/dev/null) k
  local -a keys=()
  _has() { local w; for w in "$@"; do [[ $dump == *$'\n  "'$w'" =>'* ]] && return 0; done; return 1 }
  if (( $3 )); then
    keys=(app-sandbox network.client network.server files.user-selected.read-write device.usb print)
    _has NSCameraUsageDescription && keys+=(device.camera)
    _has NSMicrophoneUsageDescription && keys+=(device.audio-input)
    _has NSBluetoothAlwaysUsageDescription NSBluetoothPeripheralUsageDescription && keys+=(device.bluetooth)
    _has NSLocationWhenInUseUsageDescription NSLocationAlwaysAndWhenInUseUsageDescription NSLocationUsageDescription \
         NSLocationAlwaysUsageDescription && keys+=(personal-information.location)
    _has NSContactsUsageDescription && keys+=(personal-information.addressbook)
    _has NSCalendarsUsageDescription NSCalendarsFullAccessUsageDescription NSCalendarsWriteOnlyAccessUsageDescription \
         NSRemindersUsageDescription NSRemindersFullAccessUsageDescription && keys+=(personal-information.calendars)
    _has NSPhotoLibraryUsageDescription NSPhotoLibraryAddUsageDescription && keys+=(personal-information.photos-library)
  fi
  unfunction _has
  {
    print -r -- '<?xml version="1.0" encoding="UTF-8"?>'
    print -r -- '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    print -r -- '<plist version="1.0"><dict>'
    for k in $keys; do print -r -- "  <key>com.apple.security.$k</key><true/>"; done
    print -r -- '</dict></plist>'
  } >| $2
}

# Signs an app inside out: each program that is not the main program of a bundle, then the bundles, the deepest first,
# then the app with <entitlements>. Status 1 with IOSM_ERR when codesign refuses.
_iosm_sign() {   # <app> <entitlements plist> <identity>
  local app=$1 ent=$2 id=${3:--} line rel f b main t err
  local -A targets=()
  typeset -g IOSM_ERR=
  main=$(_iosm_pl $app/Info.plist CFBundleExecutable)
  for line in ${(f)"$(perl $LOTUS_ROOT/lib/ios/macho.pl scan $app)"}; do
    rel=${line%%$'\t'*}
    [[ -z $rel || $rel == $main ]] && continue
    f=$app/$rel b=${f:h}
    if [[ $b != $app && ${b:e} == (framework|appex|bundle|app|xpc) && -f $b/Info.plist ]] \
       && [[ $(_iosm_pl $b/Info.plist CFBundleExecutable) == ${f:t} ]]; then targets[$b]=1
    else targets[$f]=1; fi
  done
  local -a order=(${(f)"$(for t in ${(k)targets}; do print -r -- ${#${t//[^\/]/}}$'\t'$t; done | sort -t$'\t' -k1,1nr | cut -f2-)"})
  for t in ${order:#}; do
    local -a opt=()
    [[ ${t:e} == appex ]] && opt=(--entitlements $ent)        # extensions must be sandboxed on a Mac
    err=$(codesign -f -s $id --timestamp=none $opt $t 2>&1) || { _iosm_last $err; IOSM_ERR="${t#$app/}: $REPLY"; return 1 }
  done
  err=$(codesign -f -s $id --timestamp=none --entitlements $ent $app 2>&1) || { _iosm_last $err; IOSM_ERR=$REPLY; return 1 }
  return 0
}

# Is the signature whole? (--strict first; iOS bundles sometimes only pass without it)
_iosm_valid() { codesign --verify --deep --strict $1 >/dev/null 2>&1 || codesign --verify --deep $1 >/dev/null 2>&1 }

_iosm_register() {   # tell Launchpad and Spotlight
  [[ -n $LOTUS_IOS_NOREGISTER ]] && return 0
  $IOSM_LSREG -f $1 >/dev/null 2>&1
  return 0
}

_iosm_unregister() {   # an app that is gone (replaced under another name): out of their lists
  [[ -n $LOTUS_IOS_NOREGISTER ]] && return 0
  $IOSM_LSREG -u $1 >/dev/null 2>&1
  return 0
}

# Converts the iPhone app in <app> in place (also used to sign it again): programs → Mac Catalyst, the support library,
# entitlements, signature. Status 1 with IOSM_ERR. IOSM_DONE: "<patched programs>|<support 1/0>"
_iosm_make_mac() {   # <app> <sandbox> <support> <identity> <work dir>
  local app=$1 exe out line failed= noswift=
  local -i sandbox=$2 support=$3 patched=0 sup=0
  typeset -g IOSM_ERR= IOSM_DONE=
  exe=$(_iosm_pl $app/Info.plist CFBundleExecutable)
  chmod -R u+w -- $app 2>/dev/null
  xattr -cr -- $app 2>/dev/null           # quarantine, Finder information: codesign refuses "detritus"
  _iosm_catalyst
  out=$(perl $LOTUS_ROOT/lib/ios/macho.pl patch $app $REPLY 2>&1)
  for line in ${(f)out}; do
    case $line in
      patched$'\t'*) (( patched++ )) ;;
      failed$'\t'*)  local -a p=("${(@ps:\t:)line}"); failed+="${failed:+, }$p[2] ($p[3])"
                     [[ $p[2] == $exe ]] && { IOSM_ERR="its program could not be converted: $p[3]"; return 1 } ;;
      noswift$'\t'*) local -a p=("${(@ps:\t:)line}"); noswift+="${noswift:+, }$p[2]" ;;
    esac
  done
  [[ -n $failed ]] && ui_warn "Not converted (they will not load): $failed"
  [[ -n $noswift ]] && ui_warn "No room to point these to iOS' Swift libraries on a Mac (they may not load): $noswift"
  if (( support )); then
    _iosm_add_support $app $exe $5
    case $? in
      0) sup=1 ;;
      1) ui_warn "Without Lotus' Keychain support – it needs Apple's Command Line Tools: xcode-select --install. Logins may not be kept." ;;
      2) ui_warn "Without Lotus' Keychain support: the app's programs have no room for one more library. Logins may not be kept." ;;
      *) ui_warn "Without Lotus' Keychain support: it could not be built (${LOTUS_CACHE/#$HOME/~}/LotusSupport-build.log). Logins may not be kept." ;;
    esac
  fi
  _iosm_entitlements $app $5/entitlements.plist $sandbox
  _iosm_sign $app $5/entitlements.plist $4 || return 1
  _iosm_valid $app || { IOSM_ERR="the new signature does not check out"; return 1 }
  IOSM_DONE="$patched|$sup"
}

# ── An encrypted app: the App Store ───────────────────────────
# Lotus does not decrypt apps. But a Mac with Apple silicon installs many iPhone and iPad apps from the App Store, where
# macOS takes care of the encryption – when their developers allow Macs. Apple's lookup finds the app by its bundle ID,
# and its page in the App Store says whether this Mac can have it ("Not compatible with this device" when it cannot).

_iosm_country() {   # the App Store's country, from the Mac's region → REPLY (en_US@rg=chzzzz → ch, de_CH → ch, else us)
  local loc=$(defaults read -g AppleLocale 2>/dev/null)
  REPLY=
  if [[ $loc == *@rg=[A-Za-z][A-Za-z]* ]]; then REPLY=${${loc#*@rg=}[1,2]}
  elif [[ ${loc%%@*} == *_* ]]; then REPLY=${${loc%%@*}##*_}; fi
  REPLY=${(L)REPLY}
  [[ $REPLY == [a-z][a-z] ]] || REPLY=us
}

# May a conversion ask – to open the new app, or the App Store? Not with -y, not without a keyboard and a terminal.
_iosm_can_ask() { (( ! IOSM_OPT[yes] )) && ui_has_tty && [[ -t 1 ]] }

_iosm_lookup() {   # <bundle id> <country> → Apple's answer (JSON) – only these two go out
  curl -fsS -m 8 -G --data-urlencode "bundleId=$1" --data-urlencode "country=$2" -- https://itunes.apple.com/lookup 2>/dev/null
}

_iosm_store() {   # <bundle id> – said after "is encrypted": the app in the App Store, and its page to open
  local id=$1 cc json track title seller url
  _iosm_country; cc=$REPLY
  [[ -n $id ]] && json=$(_iosm_lookup $id $cc)
  if [[ -z $json ]]; then      # no bundle ID, or Apple not reached
    ui_dim "  If its developer allows it, the App Store on $LOTUS_THIS has it under iPhone & iPad Apps."
    return 1
  fi
  _x() { print -r -- $json | plutil -extract results.0.$1 raw -o - - 2>/dev/null }
  track=$(_x trackId) title=$(_x trackName) seller=$(_x sellerName)
  unfunction _x
  if [[ $track != <-> ]]; then
    ui_dim "  The App Store (${(U)cc}) does not have it: Apple knows no app $id there."
    return 1
  fi
  url=https://apps.apple.com/$cc/app/id$track
  ui_info "${title:-It}${seller:+ by $seller} is in the App Store"     # (right under the error, which ends with a blank line)
  ui_dim "  A Mac with Apple silicon installs many iPhone and iPad apps from there, and macOS takes care of the encryption."
  ui_dim "  Its page says whether $LOTUS_THIS can – \"Not compatible with this device\" means its developer does not allow Macs."
  ui_dim "  $url"
  if _iosm_can_ask; then
    ui_blank
    ui_confirm "Open its page in the App Store?" y && lotus_os_open macappstore://${url#https://}
  fi
  return 0
}

# ── Convert ───────────────────────────────────────────────────

ios_mac_convert() {
  _iosm_ready || return 1
  local -a args=()
  IOSM_OPT=(to ~/Applications name '' sandbox 1 support 1 ext 0 sign - yes 0)
  while (( $# )); do
    case $1 in
      --to)               [[ -n $2 ]] || { ui_error "--to needs a folder"; return 1 }; IOSM_OPT[to]=$2; shift 2 ;;
      --name)             [[ -n $2 ]] || { ui_error "--name needs a name"; return 1 }; IOSM_OPT[name]=$2; shift 2 ;;
      --sign)             [[ -n $2 ]] || { ui_error "--sign needs a certificate name" "" "Yours: security find-identity -v -p codesigning"; return 1 }
                          IOSM_OPT[sign]=$2; shift 2 ;;
      --no-sandbox)       IOSM_OPT[sandbox]=0; shift ;;
      --plain|--no-keychain) IOSM_OPT[support]=0; shift ;;
      --keep-extensions)  IOSM_OPT[ext]=1; shift ;;
      -y|--yes)           IOSM_OPT[yes]=1; shift ;;
      --*)                ui_error "Unknown option: $1" "" "/ipa help shows what it understands."; return 1 ;;
      *)                  args+=("$1"); shift ;;
    esac
  done
  _iosm_collect "${args[@]}"
  local m
  for m in $IOSM_MISSING; do ui_error "Not found" "$m"; done
  if (( ! ${#IOSM_IN} )); then
    (( ${#IOSM_MISSING} )) || ui_error "Nothing to convert" "" "/ipa <file.ipa> – or /ipa alone, and drop the IPA into the window."
    return 1
  fi
  ui_clean_path "$IOSM_OPT[to]"; IOSM_OPT[to]=$REPLY
  [[ $IOSM_OPT[sign] != - ]] && ! security find-identity -v -p codesigning 2>/dev/null | grep -qF -- "$IOSM_OPT[sign]" && {
    ui_error "No such certificate" "$IOSM_OPT[sign]" "Yours: security find-identity -v -p codesigning"; return 1 }
  local -i bad=0
  local p
  for p in $IOSM_IN; do _iosm_convert_one $p || bad=1; done
  return bad
}

_iosm_clean_stale() {   # work folders of conversions that were stopped (ctrl-c ends Lotus before it can clean up)
  local d
  for d in $LOTUS_CACHE/ios-mac/work-*(N/); do
    local pid=${${d:t}#work-}; pid=${pid%%-*}
    [[ $pid == <-> ]] && kill -0 $pid 2>/dev/null && continue
    rm -rf -- $d
  done
}

_iosm_convert_one() {   # <path>
  local input=$1
  if ! _iosm_source $input; then
    ui_error "Cannot convert ${input:t}" "${(C)IOSM_WHY[1]}${IOSM_WHY[2,-1]}." "Give an .ipa file – or an iPhone app (.app)."
    return 1
  fi
  _iosm_clean_stale
  local work=$LOTUS_CACHE/ios-mac/work-$$-$RANDOM
  zf_mkdir -p $work && chmod 700 $work
  local -i rc=1
  {
    _iosm_convert_in $input $work
    rc=$?
  } always {
    [[ $work == $LOTUS_CACHE/ios-mac/work-* ]] && rm -rf -- $work
  }
  return rc
}

_iosm_convert_in() {   # <input> <work dir>
  local input=$1 work=$2 info app name id ver build exe fam dest old_ver prev=
  local -i replace=0
  # ── first look: name and version, before the long work ──
  if [[ $IOSM_KIND == ipa ]]; then
    _iosm_ipa_info $IOSM_SRC $work/peek.plist && info=$work/peek.plist
  else
    info=$IOSM_SRC/Info.plist
  fi
  if [[ -n $info ]]; then
    id=$(_iosm_pl $info CFBundleIdentifier)
    name=$(_iosm_pl $info CFBundleDisplayName); [[ -z $name ]] && name=$(_iosm_pl $info CFBundleName)
    name=${${${name//[[:space:]]##/ }# }% }      # "Subway Surf " → "Subway Surf"
    ver=$(_iosm_pl $info CFBundleShortVersionString) build=$(_iosm_pl $info CFBundleVersion)
    fam=$(_iosm_pl $info UIDeviceFamily)
  fi
  ui_hero "iPhone app → Mac app" "${input/#$HOME/~}"
  if [[ -n $id ]]; then
    local devices="iPhone"
    [[ $fam == *2* ]] && devices+=" & iPad"
    [[ $fam != *1* && $fam == *2* ]] && devices="iPad"
    ui_text "${_UI_B}${name:-?}${_UI_R} ${ver}${build:+ ($build)} · $id · $devices"
    ui_blank
  fi
  # ── where it goes, and whether an older one is there ──
  local fname=${IOSM_OPT[name]:-${name:-${IOSM_SRC:t:r}}}
  fname=${${${fname//[\/:]/-}//[[:space:]]##/ }##[[:space:].]#}   # no / or :, one space at a time, no space or dot first
  fname=${fname% }                                               # and no space last
  [[ -n $fname ]] || fname=App
  if ! zf_mkdir -p $IOSM_OPT[to] 2>/dev/null || [[ ! -w $IOSM_OPT[to] ]]; then
    ui_error "Cannot write to ${IOSM_OPT[to]/#$HOME/~}" "" "Pick another folder: --to <folder>"
    return 1
  fi
  # only an older version of the same app is replaced; a name another app has gets " (iOS)"
  dest=$IOSM_OPT[to]/$fname.app
  [[ -e $dest ]] && ! _iosm_ours $dest $id && dest=$IOSM_OPT[to]/"$fname (iOS).app"
  if [[ -e $dest ]] && ! _iosm_ours $dest $id; then
    ui_error "${fname}.app and ${fname} (iOS).app are taken in ${IOSM_OPT[to]/#$HOME/~}" "" "Give it another name: --name <name>"
    return 1
  fi
  # the older version: there, or under another name in that folder (Lotus 3.6.0 kept a space at the end of some)
  if [[ -e $dest ]]; then prev=$dest
  elif [[ -n $id ]]; then
    for prev in $IOSM_OPT[to]/*.app(N/); do _iosm_ours $prev $id && break; prev=; done
  fi
  if [[ -n $prev ]]; then
    old_ver=$(_iosm_pl $prev/Info.plist CFBundleShortVersionString)
    if (( ! IOSM_OPT[yes] )); then
      ui_confirm "${prev:t:r} ${old_ver:+$old_ver }is in ${${prev:h}/#$HOME/~} already. Replace it${ver:+ with $ver}? Its data stays." y || { ui_blank; return 1 }
    fi
    replace=1
  fi
  # ── room for it ──
  local -F need have
  if [[ $IOSM_KIND == ipa ]]; then
    need=$(unzip -Zt -- $IOSM_SRC 2>/dev/null | sed -nE 's/.* ([0-9]+) bytes uncompressed.*/\1/p')
  else
    need=$(( $(du -sk -- $IOSM_SRC 2>/dev/null | cut -f1) * 1024. ))
  fi
  have=$(( $(df -Pk -- $work | awk 'NR == 2 { print $4 }') * 1024. ))
  if (( need > 0 && have > 0 && need * 1.05 + 50e6 > have )); then
    ui_error "Not enough free space" "It needs $(_iosm_human $(( need * 1.05 ))), there are $(_iosm_human $have) free."
    return 1
  fi
  # ── unpack (an IPA) or copy (an app – the original stays as it is) ──
  zf_mkdir -p $work/Payload
  if [[ $IOSM_KIND == ipa ]]; then
    ui_step "Unpacking ${IOSM_SRC:t} ($(_iosm_human $(zstat +size -- $IOSM_SRC)))"
    _iosm_unzip $IOSM_SRC $work || { ui_error "The IPA is broken" "unzip could not read ${IOSM_SRC:t}."; return 1 }
    local -a apps=($work/Payload/*.app(N/))
    (( ${#apps} == 1 )) || { ui_error "No app in this IPA" "An IPA holds Payload/<name>.app – this one does not."; return 1 }
    app=$apps[1]
  else
    ui_step "Copying ${IOSM_SRC:t} (the original stays as it is)"
    app=$work/Payload/${IOSM_SRC:t}
    ditto -- $IOSM_SRC $app || { ui_error "Could not copy ${IOSM_SRC:t}"; return 1 }
  fi
  info=$app/Info.plist
  [[ -f $info ]] || { ui_error "No Info.plist in ${app:t}" "Without it, no Mac can start the app."; return 1 }
  id=$(_iosm_pl $info CFBundleIdentifier) exe=$(_iosm_pl $info CFBundleExecutable)
  [[ -z $name ]] && { name=$(_iosm_pl $info CFBundleDisplayName); [[ -z $name ]] && name=$(_iosm_pl $info CFBundleName)
                      name=${${${name//[[:space:]]##/ }# }% } }
  [[ -z $ver ]] && ver=$(_iosm_pl $info CFBundleShortVersionString)
  [[ -n $exe && -f $app/$exe ]] || { ui_error "The app's program is missing" "${exe:-CFBundleExecutable} is not in ${app:t}."; return 1 }
  # ── what is in it ──
  local line rel kind archs plats enc main=
  local -a encrypted=() progs=()
  for line in ${(f)"$(perl $LOTUS_ROOT/lib/ios/macho.pl scan $app)"}; do
    IFS=$'\t' read -r rel kind archs plats enc <<< "$line"
    progs+=($rel)
    [[ $enc == 1 ]] && encrypted+=($rel)
    [[ $rel == $exe ]] && main=$line
  done
  if [[ -z $main ]]; then ui_error "${exe} is not a program" "The app's main file is no Mach-O program."; return 1; fi
  IFS=$'\t' read -r rel kind archs plats enc <<< "$main"
  if (( ${#encrypted} )); then
    ui_error "$name is encrypted" "The App Store encrypts the apps it delivers (FairPlay). Only a decrypted IPA can become a Mac app – Lotus does not decrypt apps." \
      "Encrypted: ${(j:, :)encrypted[1,4]}${${encrypted[5]:+ …}}"
    _iosm_store $id
    return 1
  fi
  if [[ ,$archs, != *,arm64(|e),* ]]; then
    ui_error "$name is too old for $LOTUS_THIS" "It is built for ${archs:-?} only – Macs with Apple silicon run 64-bit (arm64) apps."
    return 1
  fi
  case ,$plats, in
    *,ios,*|*,maccatalyst,*) ;;
    *,iossim,*) ui_error "$name is built for the iOS Simulator" "Simulator builds run in Xcode's Simulator, not as apps. Build it for a device (Any iOS Device)."; return 1 ;;
    *)          ui_error "$name is not an iPhone or iPad app" "Its program is built for ${plats:-an unknown system}."; return 1 ;;
  esac
  ui_success "${#progs} program${${${#progs}:#1}:+s} for iPhone and iPad, none encrypted"
  # ── what a Mac cannot run ──
  local team
  _iosm_team $app $exe $work; team=$REPLY
  local -a gone=() ext=($app/PlugIns/*.appex(N/) $app/Extensions/*.appex(N/))
  [[ -d $app/Watch || -d $app/WatchKitSupport2 || -d $app/com.apple.WatchPlaceholder ]] && gone+=("the Watch app")
  [[ -d $app/AppClips ]] && gone+=("the App Clip")
  if (( ! IOSM_OPT[ext] && ${#ext} )); then
    gone+=("${#ext} extension${${${#ext}:#1}:+s} (widgets, share sheet …)")
    rm -rf -- $app/PlugIns $app/Extensions
  fi
  rm -rf -- $app/Watch $app/WatchKitSupport $app/WatchKitSupport2 $app/com.apple.WatchPlaceholder $app/AppClips $app/SC_Info
  [[ -f $app/embedded.mobileprovision ]] && gone+=("the provisioning profile")
  rm -f -- $app/embedded.mobileprovision
  rm -rf -- $app/**/_CodeSignature(N/) $app/**/SC_Info(N/)
  # ── its Info.plist: what would keep macOS from starting it ──
  _iosm_catalyst
  local cat=$REPLY minos=$(_iosm_pl $info MinimumOSVersion)
  /usr/libexec/PlistBuddy -c "Delete :UIRequiredDeviceCapabilities" $info >/dev/null 2>&1
  /usr/libexec/PlistBuddy -c "Delete :UISupportedDevices" $info >/dev/null 2>&1
  [[ -n $minos ]] && ! lotus_ver_le $minos $cat && plutil -replace MinimumOSVersion -string $cat $info
  local sb=false su=false        # (PlistBuddy reads "1 " as false)
  (( IOSM_OPT[sandbox] )) && sb=true
  (( IOSM_OPT[support] )) && su=true
  /usr/libexec/PlistBuddy -c "Delete :LotusIPA" $info >/dev/null 2>&1
  /usr/libexec/PlistBuddy -c "Add :LotusIPA dict" -c "Add :LotusIPA:Sandbox bool $sb" -c "Add :LotusIPA:Support bool $su" \
    $info >/dev/null 2>&1
  plutil -replace LotusIPA.Lotus -string $LOTUS_VERSION $info
  plutil -replace LotusIPA.Source -string ${IOSM_SRC:t} $info
  plutil -replace LotusIPA.Converted -string $(strftime %Y-%m-%dT%H:%M:%S $EPOCHSECONDS) $info
  plutil -replace LotusIPA.Identity -string $IOSM_OPT[sign] $info
  [[ -n $team ]] && plutil -replace LotusTeamIdentifier -string $team $info
  (( ${#gone} )) && ui_success "Taken out, a Mac cannot run it: ${(j:, :)gone}"
  # ── programs → Mac Catalyst, the support library, entitlements, signature ──
  ui_step "Signing on $LOTUS_THIS ($(_iosm_human $(( $(du -sk -- $app | cut -f1) * 1024 ))))"
  if ! _iosm_make_mac $app $IOSM_OPT[sandbox] $IOSM_OPT[support] $IOSM_OPT[sign] $work; then
    ui_error "Could not make $name a Mac app" "$IOSM_ERR"
    return 1
  fi
  local -a made=("${(@s:|:)IOSM_DONE}")
  ui_success "$made[1] program${${made[1]:#1}:+s} switched from iOS to Mac Catalyst"
  (( made[2] )) && ui_success "Keychain and App Groups: kept in the app's own container"
  if [[ $IOSM_OPT[sign] == - ]]; then ui_success "Signed ad hoc on $LOTUS_THIS – no Apple ID, nothing runs out"
  else ui_success "Signed with ${IOSM_OPT[sign]}"; fi
  # ── into place: the new one first, then the old one goes ──
  # (mv, not zsh's own: that one only renames, and --to may be another disk)
  if (( replace )); then
    local old=$prev.lotus-old-$$
    zf_mv -f -- $prev $old || { ui_error "Could not replace ${prev/#$HOME/~}" "Is ${prev:t:r} still open? Quit it, then try again."; return 1 }
    if ! command mv -f -- $app $dest 2>/dev/null; then
      rm -rf -- $dest; zf_mv -f -- $old $prev
      ui_error "Could not move the app to ${${dest:h}/#$HOME/~}"
      return 1
    fi
    rm -rf -- $old
    [[ $prev != $dest ]] && { _iosm_unregister $prev; _iosm_forget $prev }
  elif ! command mv -f -- $app $dest 2>/dev/null; then
    rm -rf -- $dest
    ui_error "Could not move the app to ${${dest:h}/#$HOME/~}"
    return 1
  fi
  _iosm_register $dest
  _iosm_remember $dest $id
  lotus_log INFO ios "Converted ${IOSM_SRC:t} → $dest ($id $ver)"
  # ── done ──
  ui_blank
  local -a rows=("VERSION|${ver:-?}${build:+ ($build)}" "APP|${dest/#$HOME/~}")
  (( IOSM_OPT[sandbox] )) && rows+=("DATA|~/Library/Containers/$id") || rows+=("DATA|your home folder (no sandbox)")
  rows+=("SIGNED|${${IOSM_OPT[sign]:#-}:-ad hoc on $LOTUS_THIS}")
  ui_card ${dest:t:r} $rows
  if _iosm_sideloaded $id $dest; then
    ui_blank
    ui_dim "  ${REPLY/#$HOME/~} is the copy from Sideloadly: its Apple ID signature runs out every 7 days, this one does not."
  fi
  if _iosm_can_ask; then
    ui_blank
    if ui_confirm "Open ${dest:t:r} now?" y; then _iosm_launch $dest; else ui_dim "  Later: from Launchpad or Spotlight, or /ipa open ${(q-)${dest:t:r}}"; fi
  fi
  ui_blank
  return 0
}

# Did Lotus convert this app – the same one, when a bundle ID is given?
_iosm_ours() {   # <app> [<bundle id>]
  [[ -d $1 && -n $(_iosm_pl $1/Info.plist LotusIPA:Lotus) ]] || return 1
  [[ -z $2 || $(_iosm_pl $1/Info.plist CFBundleIdentifier) == $2 ]]
}

# An app with the same bundle ID that Sideloadly (or the App Store) put into /Applications, wrapped → REPLY
_iosm_sideloaded() {   # <bundle id> <our app>
  local w i
  for w in ${IOSM_ROOTS[-1]}/*.app(N/); do
    [[ -d $w/Wrapper && $w != $2 ]] || continue
    for i in $w/Wrapper/*.app/Info.plist(N); do
      local wid=$(_iosm_pl $i CFBundleIdentifier)
      [[ $wid == $1 || $wid == $1.* || $1 == $wid.* ]] && { REPLY=$w; return 0 }
    done
  done
  return 1
}

# ── The converted apps ────────────────────────────────────────

_iosm_remember() {   # <app> <bundle id> – only apps outside the Applications folders need a note
  local r
  for r in $IOSM_ROOTS; do [[ ${1:h} == $r ]] && return 0; done
  zf_mkdir -p ${IOSM_REG:h}
  local -a keep=()
  [[ -r $IOSM_REG ]] && keep=(${(f)"$(<$IOSM_REG)"})
  keep=(${keep:#$1$'\t'*})
  print -rl -- $keep "$1"$'\t'"$2" >| $IOSM_REG
}

_iosm_forget() {   # <app>
  [[ -r $IOSM_REG ]] || return 0
  local -a keep=(${(f)"$(<$IOSM_REG)"})
  keep=(${keep:#$1$'\t'*})
  print -rl -- $keep >| $IOSM_REG
}

# The apps Lotus converted → reply (paths), in name order
_iosm_apps() {
  local -a cand=(${^IOSM_ROOTS}/*.app(N/))
  [[ -r $IOSM_REG ]] && cand+=(${${(f)"$(<$IOSM_REG)"}%%$'\t'*})
  local a
  local -A seen=()
  reply=()
  for a in $cand; do
    [[ -n $a && -z ${seen[$a]} && -f $a/Info.plist ]] || continue
    seen[$a]=1
    grep -q LotusIPA -- $a/Info.plist 2>/dev/null && reply+=($a)
  done
  reply=(${(oi)reply})
}

# A converted app by name (typos are fine) or path → REPLY
_iosm_find() {   # <name or path> <what for>
  local q=$1 a
  if [[ $q == */* || $q == *.app ]]; then
    ui_clean_path "$q"
    [[ -d $REPLY && ( -f $REPLY/Info.plist || -f $REPLY/Contents/Info.plist ) ]] && return 0
    [[ $q == */* ]] && { ui_error "Not found" "$q"; return 1 }
  fi
  _iosm_apps
  (( ${#reply} )) || { ui_error "No converted apps yet" "" "Convert one: /ipa <file.ipa>"; return 1 }
  local -A by=()
  for a in $reply; do by[${a:t:r}]=$a; done
  local -a names=(${(oi)${(k)by}})
  if [[ -z $q ]]; then
    ui_choose "Which app${2:+ $2}?" $names || return 1
    REPLY=$by[$names[REPLY]]; return 0
  fi
  lotus_pick "$q" app $names || { ui_error "No converted app called \"$q\"" "" "Yours: ${(j:, :)names}"; return 1 }
  REPLY=$by[$REPLY]
}

# Signs a converted app again: new programs (a tweak you added) are converted too. Status 1 with an error shown.
_iosm_resign_one() {   # <app>
  local app=$1 info=$1/Info.plist name=${1:t:r}
  local -i sandbox=1 support=1
  [[ $(_iosm_pl $info LotusIPA:Sandbox) == false ]] && sandbox=0
  [[ $(_iosm_pl $info LotusIPA:Support) == false ]] && support=0
  local id=$(_iosm_pl $info LotusIPA:Identity)
  [[ -n $id ]] || id=-
  if [[ ! -w $app ]]; then ui_error "Cannot change $name" "${app/#$HOME/~} is not writable for you."; return 1; fi
  _iosm_clean_stale
  local work=$LOTUS_CACHE/ios-mac/work-$$-$RANDOM
  zf_mkdir -p $work && chmod 700 $work
  local -i rc=0
  {
    _iosm_make_mac $app $sandbox $support $id $work || { ui_error "Could not sign $name" "$IOSM_ERR"; rc=1 }
  } always {
    [[ $work == $LOTUS_CACHE/ios-mac/work-* ]] && rm -rf -- $work
  }
  (( rc )) && return 1
  _iosm_register $app
  lotus_log INFO ios "Signed again: $app"
  return 0
}

ios_mac_resign() {
  _iosm_ready || return 1
  local -a apps=()
  if [[ $1 == all ]]; then
    _iosm_apps; apps=($reply)
    (( ${#apps} )) || { ui_text "No converted apps yet."; return 0 }
  else
    _iosm_find "$*" "to sign again" || return 1
    apps=($REPLY)
    if [[ -z $(_iosm_pl $REPLY/Info.plist LotusIPA:Lotus) ]]; then
      ui_error "Lotus did not convert ${REPLY:t}" "" "Convert it first: /ipa ${(q-)REPLY}"
      return 1
    fi
  fi
  local a
  local -i bad=0
  ui_blank
  for a in $apps; do
    ui_step "Signing ${a:t:r} …"
    if _iosm_resign_one $a; then ui_success "${a:t:r} is signed again"; else bad=1; fi
  done
  ui_blank
  return bad
}

ios_mac_list() {
  _iosm_ready || return 1
  ui_hero "iPhone apps on $LOTUS_THIS" "Converted by Lotus – signed here, nothing runs out"
  _iosm_apps
  local -a apps=($reply)
  if (( ! ${#apps} )); then
    ui_text "None yet."
    ui_dim "  Convert one: /ipa <file.ipa> – or /ipa alone, and drop the IPA into the window."
    ui_blank; return 0
  fi
  local a info state size ver k=$'\e[1;'"$LOTUS_C[key]m" d=$'\e['"$LOTUS_C[dim]m" w=$'\e[1;'"$LOTUS_C[key2]m"
  for a in $apps; do
    info=$a/Info.plist
    ver=$(_iosm_pl $info CFBundleShortVersionString)
    size=$(_iosm_human $(( $(du -sk -- $a 2>/dev/null | cut -f1) * 1024 )))
    if _iosm_valid $a; then state="${k}✓${_UI_R} signed"
    elif [[ -w $a ]] && _iosm_resign_one $a >/dev/null 2>&1; then state="${k}✓${_UI_R} signed again just now"   # auto resign
    else state="${w}!${_UI_R} signature broken – /ipa resign ${(q-)a:t:r}"; fi
    print -r -- "    ${_UI_B}${(r:22:)${a:t:r}[1,22]}${_UI_R} ${d}${(r:10:)${ver:--}[1,10]} ${(l:8:)size}${_UI_R}   $state"
    print -r -- "    ${d}${${a:h}/#$HOME/~}${_UI_R}"
  done
  ui_blank
  ui_dim "  /ipa open <app> · /ipa resign <app> · /ipa remove <app>"
  ui_blank
}

# Opens an app and watches it for a few seconds: one that closes at once left a crash report that says why
_iosm_launch() {   # <app>
  local app=${1:A} exe name=${1:t:r}
  exe=$(_iosm_pl $app/Info.plist CFBundleExecutable)
  local -i t0=$EPOCHSECONDS i seen=0
  if ! open -- $app 2>/dev/null; then
    ui_error "macOS did not open $name" "" "Try: /ipa resign ${(q-)name}"
    return 1
  fi
  ui_step "Opening $name …"
  for (( i = 0; i < 16; i++ )); do
    if _iosm_running $app $exe; then seen=1; (( i >= 8 )) && break
    elif (( seen || i >= 8 )); then break; fi
    sleep 0.5
  done
  if _iosm_running $app $exe; then ui_success "$name is running"; return 0; fi
  for (( i = 0; i < 8; i++ )); do           # the crash report is written a moment after the end
    _iosm_crash $exe $t0 $name && break
    sleep 0.5
  done
  if [[ -n $IOSM_CRASH ]]; then
    ui_error "$name closed right away" "$IOSM_CRASH" "$IOSM_HINT"
  else
    ui_error "$name closed right away" "It left no crash report." "Some apps check that they run on an iPhone and quit on a Mac."
  fi
  return 1
}

_iosm_running() {   # <app> <program>
  local line
  for line in ${(f)"$(ps -axo command= 2>/dev/null)"}; do [[ $line == "$1/$2"(| *) ]] && return 0; done
  return 1
}

# Why a program ended, from its newest crash report (~/Library/Logs/DiagnosticReports/<program>-….ips: a line of JSON,
# then the report as JSON) → IOSM_CRASH, IOSM_HINT; status 1 when there is none since <time>
_iosm_crash() {   # <program> <since, epoch seconds> <the app's name>
  local -a reports=(~/Library/Logs/DiagnosticReports/${(b)1}-*.ips(N.om))
  typeset -g IOSM_CRASH= IOSM_HINT=
  (( ${#reports} )) || return 1
  local f=$reports[1]
  (( $(zstat +mtime -- $f) >= $2 )) || return 1
  local body=$(tail -n +2 -- $f) ns ind why typ lib part
  _x() { print -r -- $body | plutil -extract $1 raw -o - - 2>/dev/null }
  ns=$(_x termination.namespace) ind=$(_x termination.indicator) typ=$(_x exception.type)
  why=$(_x termination.reasons.0)                        # "Library not loaded: …", "Symbol not found: …"
  [[ -z $why ]] && why=$(_x termination.details.0)
  unfunction _x
  _iosm_first $why; why=$REPLY
  case $ns in
    DYLD)
      IOSM_CRASH=${why:-${ind:-macOS could not load it}}
      lib=${${why#*Library not loaded: }%% *} part=${lib:t}
      [[ ${lib:h:t} == *.framework ]] && part=${lib:h:t}
      if [[ $why == *"Library not loaded"* && $lib == @* ]]; then
        IOSM_HINT="A part of the app is missing: $part. Convert the whole IPA again."
      elif [[ $why == *"Library not loaded"* ]]; then
        IOSM_HINT="It needs $part, a part of iOS that macOS does not have – this app cannot run on a Mac."
      elif [[ $why == *"Symbol not found"* || $ind == *[Ss]ymbol* ]]; then
        IOSM_HINT="It uses something newer than this macOS has – a macOS update may help."
      else
        IOSM_HINT="Sign it again: /ipa resign ${(q-)3}"
      fi ;;
    CODESIGNING)
      IOSM_CRASH="macOS refused its signature${ind:+ ($ind)}"
      IOSM_HINT="Sign it again: /ipa resign ${(q-)3}" ;;
    *)
      IOSM_CRASH="${typ:-It crashed}${ns:+ ($ns${ind:+: $ind})}"
      IOSM_HINT="The app itself stopped: some apps check that they run on an iPhone, others need a login a Mac cannot give them. The report: ${f/#$HOME/~}" ;;
  esac
  return 0
}

ios_mac_open() {
  _iosm_ready || return 1
  _iosm_find "$*" "to open" || return 1
  local app=$REPLY name=${REPLY:t:r}
  if [[ -n $(_iosm_pl $app/Info.plist LotusIPA:Lotus) ]] && ! _iosm_valid $app; then
    ui_step "The signature of $name is broken (a file in it changed) – signing it again"
    _iosm_resign_one $app || return 1
    ui_success "Signed again"
  fi
  _iosm_launch $app
}

ios_mac_remove() {
  _iosm_ready || return 1
  _iosm_find "$*" "to remove" || return 1
  local app=$REPLY name=${REPLY:t:r} id=$(_iosm_pl $REPLY/Info.plist CFBundleIdentifier)
  if [[ -z $(_iosm_pl $app/Info.plist LotusIPA:Lotus) ]]; then
    ui_error "Lotus did not convert ${app:t}" "" "Only apps from /ipa are removed here."
    return 1
  fi
  ui_confirm "Move $name to the Trash?" n || return 0
  if ! lotus_os_trash $app; then ui_error "Could not move $name to the Trash" "Is it still open?"; return 1; fi
  _iosm_forget $app
  ui_success "$name is in the Trash"
  [[ -d ~/Library/Containers/$id ]] && ui_dim "  Its data stays in ~/Library/Containers/$id – delete that folder if you no longer need it."
  ui_blank
}

# /ios mac without anything: the drop zone, the converted apps below
ios_mac_home() {
  _iosm_ready || return 1
  ui_hero "iPhone app → Mac app" "An IPA becomes a Mac app – signed on $LOTUS_THIS, no Apple ID, nothing runs out"
  local -i W=${COLUMNS:-80}
  (( W > 20 )) || W=80
  if (( W >= 44 )); then ui_drop_zone $(( W - 8 > 60 ? 60 : W - 8 )) "Drop an IPA here" ".ipa · iPhone .app · apps from Sideloadly"
  else ui_text "Drag an IPA into this window"; fi
  _iosm_apps
  if (( ${#reply} )); then
    local a names=()
    for a in $reply; do names+=(${a:t:r}); done
    ui_dim "    Converted: ${(j:, :)names}  ·  /ipa list"
  fi
  ui_dim "  Drop, then ⏎ · or type a path · ⏎ alone goes back"
  ui_blank
  print -rn -- "    "$'\e['"$LOTUS_C[accent]m›"$_UI_R" "
  local line
  read -r line < /dev/tty || return 1
  [[ -z ${line//[[:space:]]/} || $line == $'\e'* ]] && return 0
  ios_mac_convert ${(Q)${(z)line}}      # split like the shell would, quotes removed – nothing is expanded or run
}
