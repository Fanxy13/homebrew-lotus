# lotus password – passwords made on this computer: a random one with the characters you choose, or the first letters
# of a sentence you can remember, worked out while you type it.
#   /password                        asks which of the two (without a terminal: a random one)
#   /password random [length]        a random password – then c copies it, n draws a new one, ← → make it shorter, longer
#   /password fls ['sentence']       first letter sentence: of every word its first letter, numbers and punctuation as they
#                                    stand – the password grows with every key while you type the sentence
#   /password settings · /password help
# Options of random: -l|--length <n> · --lower --upper --digits --symbols and --no-… · --letters · --only <kinds>
#   --symbols '<characters>' · --no-similar · --similar · -n|--count <n> · -c|--copy · --plain
# Options of fls: -r|--replace (number words become digits, "and" becomes &) · --no-replace · -c|--copy · --plain
# A sentence from a pipe works too:  print -r -- '…' | lotus password fls
# Nothing leaves this computer and no password is written to a file or the log. The random numbers come from the
# system's generator (/dev/urandom), each character drawn without a bias; a copied password is taken out of the
# clipboard again after the time in /settings → Passwords – unless something else was copied since.

typeset -g LOTUS_LOG_COMP=password
typeset -g PW_SOURCE=/dev/urandom      # the tests put a file of known bytes here
typeset -gi PW_ROWS=0                  # lines of the block on the screen above the cursor (pw_block)

# The four kinds of characters, in this order. The special characters leave out " ' ` \ and the space: they are the ones
# that sites, forms and shells get wrong. Look-alikes (--no-similar) are the characters that are told apart badly.
typeset -gA PW_KIND=(
  lower   abcdefghijklmnopqrstuvwxyz
  upper   ABCDEFGHIJKLMNOPQRSTUVWXYZ
  digits  0123456789
  symbols '!#$%&()*+,-./:;<=>?@[]^_{|}~'
)
typeset -ga PW_KINDS=(lower upper digits symbols)
typeset -g PW_SIMILAR='0Oo1Il|'

lotus_cmd_password() {
  [[ $1 == password ]] && shift
  lotus_lang_group password
  case $1 in
    '')                       pw_choose; return ;;
    help|-h|--help)           pw_help; return 0 ;;
    settings|config)          source $LOTUS_ROOT/lib/settings.zsh; lotus_settings_ui password; return ;;
    random|rand)              shift; pw_random_cmd "$@"; return ;;
    fls|sentence)             shift; pw_fls_cmd "$@"; return ;;
    <->|-*)                   pw_random_cmd "$@"; return ;;      # /password 24, /password --no-symbols …
  esac
  ui_error "${LOTUS_L[pw_bad_sub]//\%s/$1}" "" "/password random · /password fls · /password help"
  return 2
}

# ── Settings ──────────────────────────────────────────────────

# /settings → Passwords, each checked (a value a hand-edited file has that makes no sense is its default) → PW_S[…]
pw_settings() {
  typeset -gA PW_S=(length 20 lower 1 upper 1 digits 1 symbols 1 avoid 0 replace 0 clear 60)
  [[ $LOTUS_PW_LENGTH == <4-256> ]] && PW_S[length]=$LOTUS_PW_LENGTH
  local k v
  for k in lower upper digits symbols avoid replace; do
    v=${(P)${:-LOTUS_PW_${(U)k}}}
    [[ $v == (0|1) ]] && PW_S[$k]=$v
  done
  # no kind at all would make no password: then all of them
  (( PW_S[lower] + PW_S[upper] + PW_S[digits] + PW_S[symbols] )) || PW_S[lower]=1 PW_S[upper]=1 PW_S[digits]=1 PW_S[symbols]=1
  [[ $LOTUS_PW_CLEAR == <0-3600> ]] && PW_S[clear]=$LOTUS_PW_CLEAR
  return 0
}

# ── Random passwords ──────────────────────────────────────────

# The kinds that are on, with their characters → PW_SETS[kind], PW_ORDER (the kinds, in the order of PW_KINDS) and
# PW_ALPHA (every character once). Look-alikes are left out when asked; a character that is in an earlier kind already
# (a set of special characters of your own may have a letter) counts once.
pw_sets() {   # <lower> <upper> <digits> <symbols: 0|1 each> <the special characters> <leave out look-alikes 0|1>
  typeset -gA PW_SETS=()
  typeset -ga PW_ORDER=()
  typeset -g PW_ALPHA=
  local -a on=($1 $2 $3 $4)
  local -i i
  local chars c u
  for (( i = 1; i <= 4; i++ )); do
    (( on[i] )) || continue
    chars=$PW_KIND[$PW_KINDS[i]]
    (( i == 4 )) && chars=$5
    u=
    for c in "${(@s::)chars}"; do
      [[ -n $c ]] || continue
      (( $6 )) && [[ $PW_SIMILAR == *"$c"* ]] && continue
      [[ $PW_ALPHA$u == *"$c"* ]] && continue
      u+=$c
    done
    [[ -n $u ]] || continue
    PW_SETS[$PW_KINDS[i]]=$u
    PW_ORDER+=($PW_KINDS[i])
    PW_ALPHA+=$u
  done
}

# <count> random numbers from 0 to <max> - 1 → reply. Each is made of four bytes of the system's generator; a number
# from the last, incomplete round of <max> is thrown away, so that every result is as likely as every other.
pw_draw() {   # <count> <max>
  local -i n=$1 m=$2 lim x rounds=0
  reply=()
  (( m > 0 && n > 0 )) || return 1
  (( lim = 4294967296 / m * m ))
  local -a raw
  while (( ${#reply} < n )); do
    (( ++rounds > 100 )) && return 1
    raw=($(od -An -tu4 -N $(( 4 * (n - ${#reply}) + 16 )) $PW_SOURCE 2>/dev/null))
    (( ${#raw} )) || return 1
    for x in $raw; do
      (( x < lim )) || continue
      reply+=($(( x % m )))
      (( ${#reply} < n )) || break
    done
  done
}

# A random password of <length> characters of PW_ALPHA that has every kind of PW_ORDER at least once → REPLY. A draw
# that misses a kind is thrown away whole and drawn again: so every password that has them all is as likely as any other.
pw_make() {   # <length>
  local -i len=$1 i tries
  local k ok
  for (( tries = 0; tries < 10000; tries++ )); do
    pw_draw $len ${#PW_ALPHA} || return 1
    REPLY=
    for i in $reply; do REPLY+=$PW_ALPHA[i+1]; done
    ok=1
    for k in $PW_ORDER; do pw_has_any "$REPLY" "$PW_SETS[$k]" || { ok=0; break } done
    (( ok )) && return 0
  done
  return 1
}

pw_has_any() {   # <text> <characters>: is one of the characters in the text?
  local c
  for c in "${(@s::)2}"; do [[ -n $c && $1 == *"$c"* ]] && return 0; done
  return 1
}

# How much chance is in a password pw_make makes, in bits: log2 of how many it can make – every password of <length>
# characters of PW_ALPHA, less those that miss a kind (inclusion–exclusion over the kinds), counted as
# m^n · Σ ±((m − s)/m)^n so that no number gets too big → REPLY (whole bits)
pw_bits() {   # <length>
  zmodload zsh/mathfunc 2>/dev/null
  local -i n=$1 m=${#PW_ALPHA} k=${#PW_ORDER} mask j size odd
  local -F sum=0 term
  for (( mask = 0; mask < (1 << k); mask++ )); do
    size=0 odd=0
    for (( j = 0; j < k; j++ )); do
      (( mask & (1 << j) )) || continue
      (( size += ${#PW_SETS[$PW_ORDER[j+1]]}, odd = !odd ))
    done
    (( term = (1.0 * (m - size) / m) ** n ))
    if (( odd )); then (( sum -= term )); else (( sum += term )); fi
  done
  if (( m < 2 || sum <= 0 )); then REPLY=0; return; fi
  printf -v REPLY '%.0f' $(( n * log2(m) + log2(sum) ))
}

# A rating of 1 (very weak) to 5 (very strong) and how many of 10 cells of the bar are full, from bits → reply
pw_rate_bits() {   # <bits>
  local -i b=$1 r c
  if   (( b < 40 ));  then r=1
  elif (( b < 60 ));  then r=2
  elif (( b < 80 ));  then r=3
  elif (( b < 110 )); then r=4
  else r=5; fi
  (( c = (b + 6) / 12, c = c > 10 ? 10 : c, c = c < 1 ? 1 : c ))
  reply=($r $c)
}

# ── First letter sentence ─────────────────────────────────────

# data/password-words.tsv → PW_WORDS[word]=what it becomes
pw_words() {
  (( ${+PW_WORDS} )) && return
  typeset -gA PW_WORDS=()
  local line
  for line in "${(@f)$(<$LOTUS_ROOT/data/password-words.tsv)}"; do
    [[ $line == \#* || $line != *$'\t'* ]] && continue
    PW_WORDS[${line%%$'\t'*}]=${line#*$'\t'}
  done
}

# The password of a sentence → REPLY: of every word its first letter as it is written (big or small), a number whole
# (7, 1990, 3,5, 12:30) and the punctuation before and after a word as it stands ("Hallo, → "H,  alt! → a!  – → –).
# With replace, a number word becomes its digits and "and" a & (Drei, → 3,).
pw_fls() {   # <sentence> [<replace 0|1>]
  setopt localoptions extendedglob
  local word lead rest tail core out=
  local -i replace=${2:-0}
  (( replace )) && pw_words
  for word in ${=1}; do
    lead=${(M)word##[^[:alnum:]]#}
    rest=${word#"$lead"}
    tail=${(M)rest%%[^[:alnum:]]#}
    core=${rest%"$tail"}
    if [[ -z $core ]]; then
      out+=$word
    elif (( replace )) && [[ -n ${PW_WORDS[${(L)core}]} ]]; then
      out+=$lead$PW_WORDS[${(L)core}]$tail
    elif [[ $core == [0-9]* ]]; then
      out+=$lead${(M)core##[0-9]##([.,:/][0-9]##)#}$tail
    else
      out+=$lead${core[1]}$tail
    fi
  done
  REPLY=$out
}

# What a password has: its kinds of characters → reply=(lower upper digits symbols: 0|1 each), REPLY=how many kinds
pw_kinds_of() {   # <password>
  local p=$1
  reply=(0 0 0 0)
  [[ $p == *[[:lower:]]* ]] && reply[1]=1
  [[ $p == *[[:upper:]]* ]] && reply[2]=1
  [[ $p == *[0-9]* ]] && reply[3]=1
  [[ $p == *[^[:alnum:]]* ]] && reply[4]=1
  REPLY=$(( reply[1] + reply[2] + reply[3] + reply[4] ))
}

# A password made of a sentence has no bits to show – how likely a sentence is cannot be counted – so it is rated by what
# it has: its length and its kinds of characters (the advice for the method: 12 characters or more, every kind).
# → reply=(rating 0–5, cells of 10); 0 is an empty password
pw_rate_text() {   # <password>
  local -i len=${#1} score r c
  (( len )) || { reply=(0 0); return }
  pw_kinds_of "$1"
  (( score = REPLY + (len >= 10) + (len >= 12) + (len >= 16) + (len >= 20) ))
  if   (( len < 8 ));    then r=1
  elif (( score <= 3 )); then r=2
  elif (( score <= 5 )); then r=3
  elif (( score <= 7 )); then r=4
  else r=5; fi
  (( c = (score * 10 + 4) / 8, c = c > 10 ? 10 : c, c = c < 1 ? 1 : c ))
  (( len < 8 && c > 2 )) && c=2
  reply=($r $c)
}

# The one tip that helps most right now (empty when there is none) → REPLY
pw_tip() {   # <password>
  local p=$1
  REPLY=
  pw_kinds_of "$p"
  if   (( ${#p} < 12 )); then REPLY=$LOTUS_L[pw_tip_short]
  elif (( ! reply[3] )); then REPLY=$LOTUS_L[pw_tip_digit]
  elif (( ! reply[4] )); then REPLY=$LOTUS_L[pw_tip_symbol]
  elif (( ! reply[2] )); then REPLY=$LOTUS_L[pw_tip_upper]
  elif (( ! reply[1] )); then REPLY=$LOTUS_L[pw_tip_lower]
  elif [[ $p == *[^\ -~]* ]]; then REPLY=$LOTUS_L[pw_tip_ascii]
  else REPLY=$LOTUS_L[pw_tip_good]; fi
}

# ── Drawing ───────────────────────────────────────────────────

# A block of lines, drawn again where it was the last time: the lines, then the keys on a line of its own (the cursor
# stays there, so that a message can take its place). PW_ROWS counts the rows of the screen, a line that wraps too.
pw_block() {   # <keys> <line…>
  setopt localoptions extendedglob
  (( PW_ROWS )) && print -n "\e[${PW_ROWS}A"
  print -n $'\r\e[J'
  local l
  local -i rows=0
  for l in "${@[2,-1]}" "$1"; do pw_rows "$l"; (( rows += REPLY )); done
  for l in "${@[2,-1]}"; do print -r -- "$l"; done
  print -rn -- "$1"
  PW_ROWS=$(( rows - 1 ))
}

# How many rows of the screen a line takes, its colors left out and wide characters counted twice → REPLY
pw_rows() {   # <line>
  setopt localoptions extendedglob
  local plain=${1//$'\e'\[[0-9;?]#[a-zA-Z]/}
  local -i cols=${COLUMNS:-80}
  (( cols > 0 )) || cols=80
  REPLY=$(( (${(m)#plain} - 1) / cols + 1 ))
}

# The block is done: the line of the keys goes (a message may follow there)
pw_block_end() { print -rn -- $'\r\e[K'; PW_ROWS=0 }

# A password in colors – digits and special characters each in their own, so that l and 1, O and 0 are told apart –
# cut into pieces of <width> characters → reply
pw_colored() {   # <password> <width>
  local p=$1 c kind last= piece=
  local -i w=$2 n=0
  (( w > 0 )) || w=80
  local dg=$'\e[0;1;'"$LOTUS_C[accent]m" sy=$'\e[0;1;'"$LOTUS_C[key2]m" le=$'\e[0;1m'
  reply=()
  for c in "${(@s::)p}"; do
    if [[ $c == [0-9] ]]; then kind=$dg
    elif [[ $c == [[:alpha:]] ]]; then kind=$le
    else kind=$sy; fi
    [[ $kind != $last ]] && { piece+=$kind; last=$kind }
    piece+=$c
    if (( ++n % w == 0 )); then reply+=("$piece$_UI_R"); piece= last=; fi
  done
  [[ -n $piece ]] && reply+=("$piece$_UI_R")
}

# The bar of a rating:  ■■■■■■■··· strong  (very weak in red, weak in the theme's warning color) → REPLY
pw_meter() {   # <rating 0–5> <cells>
  local -i r=$1 c=$2
  local col
  case $r in
    0|1) col=$'\e[38;5;203m' ;;
    2)   col=$'\e['"$LOTUS_C[key2]m" ;;
    *)   col=$'\e['"$LOTUS_C[key]m" ;;
  esac
  local d=$'\e['"$LOTUS_C[dim]m"
  REPLY="$col${${(l:c::x:)}//x/■}$d${${(l:10-c::x:)}//x/·}$_UI_R"
  (( r )) && REPLY+=" $col${LOTUS_L[pw_r$r]}$_UI_R"
}

# The kinds of a random password's characters, as a line:  a–z · A–Z · 0–9 · !#$%&()… · without 0 O o 1 l I |
pw_sets_line() {   # <leave out look-alikes 0|1>
  local k
  local -a parts=()
  for k in $PW_ORDER; do
    case $k in
      lower)   parts+=('a–z') ;;
      upper)   parts+=('A–Z') ;;
      digits)  parts+=('0–9') ;;
      symbols) local sy=$PW_SETS[symbols]
               (( ${#sy} > 10 )) && sy="${sy[1,8]}…"
               parts+=($sy) ;;
    esac
  done
  (( $1 )) && parts+=("${LOTUS_L[pw_without]//\%s/${(j: :)${(@s::)PW_SIMILAR}}}")
  REPLY=${(j: · :)parts}
}

# The kinds a password from a sentence has:  ✓ a–z  ✓ A–Z  ✗ 0–9  ✓ !#$
pw_checks_line() {   # <password>
  pw_kinds_of "$1"
  local k=$'\e['"$LOTUS_C[key]m" d=$'\e['"$LOTUS_C[dim]m" out=
  local -a names=('a–z' 'A–Z' '0–9' '!#$')
  local -i i
  for (( i = 1; i <= 4; i++ )); do
    if (( reply[i] )); then out+="${k}✓${_UI_R} ${names[i]}   "
    else out+="${d}✗ ${names[i]}${_UI_R}   "; fi
  done
  REPLY=${out%   }
}

# ── /password random ──────────────────────────────────────────

pw_random_cmd() {
  pw_settings
  local len=$PW_S[length] count=1 a syms=$PW_KIND[symbols] w
  local -i copy=0 plain=0 avoid=$PW_S[avoid] i
  local -a on=($PW_S[lower] $PW_S[upper] $PW_S[digits] $PW_S[symbols])
  [[ -t 1 ]] || plain=1
  while (( $# )); do
    a=$1
    if [[ $a == --symbols=* ]]; then syms=${a#*=}; on[4]=1; shift; continue; fi
    [[ $a == --*=* ]] && { shift; set -- "${a%%=*}" "${a#*=}" "$@"; a=$1 }
    if [[ $a == (-l|--length|--len|-n|--count|--only) ]] && (( $# < 2 )); then
      ui_error "${LOTUS_L[pw_no_value]//\%s/$a}" "" "/password help"
      return 2
    fi
    case $a in
      <->)                        len=$a ;;
      -l|--length|--len)          len=$2; shift ;;
      -n|--count)                 count=$2; shift ;;
      --lower)                    on[1]=1 ;;
      --upper)                    on[2]=1 ;;
      --letters)                  on[1]=1 on[2]=1 ;;
      --digits|--numbers)         on[3]=1 ;;
      --symbols|--special)
        on[4]=1
        # --symbols '!?#': these special characters (a word that is no option and no number)
        if (( $# >= 2 )) && [[ -n $2 && $2 != <-> && $2 != -(-|)[[:alpha:]]* ]]; then syms=$2; shift; fi ;;
      --no-lower)                 on[1]=0 ;;
      --no-upper)                 on[2]=0 ;;
      --no-letters)               on[1]=0 on[2]=0 ;;
      --no-digits|--no-numbers)   on[3]=0 ;;
      --no-symbols|--no-special)  on[4]=0 ;;
      --only)
        on=(0 0 0 0)
        for w in ${(s:,:)${2// /,}}; do
          case ${(L)w} in
            lower|small)              on[1]=1 ;;
            upper|capitals|caps)      on[2]=1 ;;
            letters|alpha)            on[1]=1 on[2]=1 ;;
            digits|numbers)           on[3]=1 ;;
            symbols|special)          on[4]=1 ;;
            *) ui_error "${LOTUS_L[pw_bad_kind]//\%s/$w}" "" "--only lower · upper · letters · digits · symbols"; return 2 ;;
          esac
        done
        shift ;;
      --no-similar|--avoid|--easy) avoid=1 ;;
      --similar)                  avoid=0 ;;
      -c|--copy)                  copy=1 ;;
      -p|--plain)                 plain=1 ;;
      -?*)                        ui_error "${LOTUS_L[pw_bad_opt]//\%s/$a}" "" "/password help"; return 2 ;;
      *)                          ui_error "${LOTUS_L[pw_bad_value]//\%s/$a}" "" "/password random [length] [options] · /password help"; return 2 ;;
    esac
    shift
  done
  [[ $len == <4-256> ]] || { ui_error "${LOTUS_L[pw_bad_value]//\%s/$len}" "" "--length 4 … 256"; return 2 }
  [[ $count == <1-100> ]] || { ui_error "${LOTUS_L[pw_bad_value]//\%s/$count}" "" "--count 1 … 100"; return 2 }
  pw_sets $on "$syms" $avoid
  if (( ! ${#PW_ORDER} )); then
    ui_error "$LOTUS_L[pw_no_kinds]" "" "/password random --only digits · /password help"
    return 2
  fi
  if (( len < ${#PW_ORDER} )); then
    ui_error "${${LOTUS_L[pw_too_short]//\%n/$len}//\%k/${#PW_ORDER}}" "" "--length ${#PW_ORDER}"
    return 2
  fi
  lotus_log INFO password "Random: $count of $len characters, ${#PW_ORDER} kinds${${avoid:#0}:+, no look-alikes}"

  if (( plain || count > 1 )); then
    local -a made=()
    for (( i = 1; i <= count; i++ )); do
      pw_make $len || { ui_error "$LOTUS_L[pw_no_random]"; return 1 }
      made+=($REPLY)
    done
    if (( plain )); then
      print -rl -- $made
      (( copy )) && pw_copy "${(F)made}" quiet
      return 0
    fi
    pw_list $len $avoid $made
    (( copy )) && pw_copy "${(F)made}" ${#made}
    return 0
  fi
  pw_random_screen $len $avoid $copy
}

# Several passwords at once: numbered, their rating once under them
pw_list() {   # <length> <avoid> <password…>
  local -i len=$1 avoid=$2 i=0 width
  shift 2
  pw_bits $len
  local bits=$REPLY d=$'\e['"$LOTUS_C[dim]m" p piece
  pw_sets_line $avoid
  ui_hero "$LOTUS_L[pw_title]" "${LOTUS_L[pw_sub_random]//\%k/$REPLY}"
  (( width = ${COLUMNS:-80} - 12, width = width < 20 ? 68 : width ))
  for p in "$@"; do
    (( ++i ))
    pw_colored "$p" $width
    print -r -- "    $d${(l:3:)i}$_UI_R  $reply[1]"
    for piece in "${(@)reply[2,-1]}"; do print -r -- "         $piece"; done
  done
  print
  pw_rate_bits $bits
  pw_meter $reply
  print -r -- "         $REPLY$d · ${LOTUS_L[pw_chars]//\%s/$len} · ${LOTUS_L[pw_bits]//\%s/$bits} ${LOTUS_L[pw_each]}$_UI_R"
  print
}

# One random password on the screen: c copies it, n draws a new one, ← → make it shorter or longer, ⏎ is done
pw_random_screen() {   # <length> <avoid> <copy right away 0|1>
  local -i len=$1 avoid=$2 min=${#PW_ORDER} width
  local d=$'\e['"$LOTUS_C[dim]m" pw bits
  local -a lines
  pw_sets_line $avoid
  ui_hero "$LOTUS_L[pw_title]" "${LOTUS_L[pw_sub_random]//\%k/$REPLY}"
  (( min < 4 )) && min=4
  PW_ROWS=0
  while :; do
    pw_make $len || { pw_block_end; ui_error "$LOTUS_L[pw_no_random]"; return 1 }
    pw=$REPLY
    pw_bits $len; bits=$REPLY
    (( width = ${COLUMNS:-80} - 8, width = width < 20 ? 72 : width ))
    pw_colored "$pw" $width
    lines=("${(@)reply/#/      }" "")
    pw_rate_bits $bits
    pw_meter $reply
    lines+=("      $REPLY$d · ${LOTUS_L[pw_chars]//\%s/$len} · ${LOTUS_L[pw_bits]//\%s/$bits}$_UI_R" "")
    if (( $3 )); then
      pw_block "" "${lines[@]}"
      pw_block_end
      pw_copy "$pw"
      return
    fi
    pw_block "    $d$LOTUS_L[pw_keys_random]$_UI_R" "${lines[@]}"
    ui_keyx
    case $REPLY in
      n|N|r|R|space)  ;;
      right|+|=|up)   (( len < 256 )) && (( len++ )) ;;
      left|-|_|down)  (( len > min )) && (( len-- )) ;;
      c|C)            pw_block_end; pw_copy "$pw"; return ;;
      *)              pw_block_end; return 0 ;;
    esac
  done
}

# ── /password fls ─────────────────────────────────────────────

pw_fls_cmd() {
  pw_settings
  local -i replace=$PW_S[replace] copy=0 plain=0 given=0
  local -a words=()
  local text=
  [[ -t 1 ]] || plain=1
  while (( $# )); do
    case $1 in
      --)                       shift; words+=("$@"); break ;;
      -r|--replace)             replace=1 ;;
      --no-replace)             replace=0 ;;
      -c|--copy)                copy=1 ;;
      -p|--plain)               plain=1 ;;
      -?*)                      ui_error "${LOTUS_L[pw_bad_opt]//\%s/$1}" "" "/password help"; return 2 ;;
      *)                        words+=("$1") ;;
    esac
    shift
  done
  if (( ${#words} )); then
    text=${(j: :)words}
    given=1
  elif [[ ! -t 0 ]]; then
    IFS= read -r text           # a sentence from a pipe
  fi
  if [[ -z ${text//[[:space:]]/} ]]; then
    if (( plain )) || ! ui_has_tty; then
      ui_error "$LOTUS_L[pw_need_sentence]" "" "/password fls 'My dog Bello is 7 years old!' · print -r -- '…' | lotus password fls"
      return 2
    fi
    lotus_log INFO password "From a sentence, typed"
    pw_fls_live $replace $copy
    return
  fi
  pw_fls "$text" $replace
  local pw=$REPLY
  lotus_log INFO password "From a sentence of ${#${=text}} words"
  if (( plain )); then
    print -r -- "$pw"
    (( copy )) && pw_copy "$pw" quiet
    return 0
  fi
  ui_hero "$LOTUS_L[pw_title]" "$LOTUS_L[pw_fls_sub]"
  PW_ROWS=0
  pw_fls_lines "$text" $replace 0
  local d=$'\e['"$LOTUS_C[dim]m"
  if (( copy )); then
    pw_block "" "${reply[@]}"
    pw_block_end
    pw_copy "$pw"
  else
    pw_block "    $d$LOTUS_L[pw_keys_done]$_UI_R" "${reply[@]}"
    ui_keyx
    pw_block_end
    [[ $REPLY == (c|C) ]] && pw_copy "$pw"
  fi
  # the sentence is the secret, and it is in the history of the shell now
  (( given )) && ui_dim "$LOTUS_L[pw_history]"
  return 0
}

# The lines of the screen of a sentence → reply: the sentence (with a cursor while it is typed), the password, the
# rating, the kinds it has and the tip that helps most
pw_fls_lines() {   # <sentence> <replace 0|1> <typing 0|1>
  local text=$1 d=$'\e['"$LOTUS_C[dim]m" a=$'\e['"$LOTUS_C[accent]m" cur= piece
  local -i cols=${COLUMNS:-80} w room
  (( cols >= 40 )) || cols=80
  local ls=$LOTUS_L[pw_sentence] lp=$LOTUS_L[pw_password]
  (( w = (${#ls} > ${#lp} ? ${#ls} : ${#lp}) + 2, room = cols - w - 8 ))
  local pad="    ${(l:w:)}  "
  pw_fls "$text" $2
  local pw=$REPLY shown=$text
  (( $3 )) && cur="$a▏$_UI_R"
  (( ${#shown} > room )) && shown="…${shown[-(room - 1),-1]}"
  local -a out=("    $d${(r:w:)ls}$_UI_R$a›$_UI_R $shown$cur")
  if [[ -z $pw ]]; then
    local tip=${LOTUS_L[pw_tip_empty]//\%s/$LOTUS_L[pw_example]}
    (( ${#tip} > cols - ${#pad} - 2 )) && tip="${tip[1,cols-${#pad}-3]}…"
    out+=("    $d${(r:w:)lp}$_UI_R$a›$_UI_R" "" "$pad$d$tip$_UI_R" "")
    reply=("${out[@]}")
    return
  fi
  pw_colored "$pw" $room
  out+=("    $d${(r:w:)lp}$_UI_R$a›$_UI_R $reply[1]")
  for piece in "${(@)reply[2,-1]}"; do out+=("$pad$piece"); done
  pw_rate_text "$pw"
  pw_meter $reply
  out+=("" "$pad$REPLY$d · ${LOTUS_L[pw_chars]//\%s/${#pw}}$_UI_R")
  pw_checks_line "$pw"
  out+=("$pad$REPLY")
  pw_tip "$pw"
  local tip=$REPLY
  (( ${#tip} > cols - ${#pad} - 2 )) && tip="${tip[1,cols-${#pad}-3]}…"
  out+=("$pad$d$tip$_UI_R" "")
  reply=("${out[@]}")
}

# Typing the sentence: the password grows with every key. Tab turns replacing words on and off, ⏎ is done (then c
# copies), Esc goes back. Backspace takes a character, ctrl-w a word, ctrl-u the whole line.
pw_fls_live() {   # <replace 0|1> <copy 0|1>
  setopt localoptions extendedglob
  local -i replace=$1 copy=$2
  local text= d=$'\e['"$LOTUS_C[dim]m" state
  ui_hero "$LOTUS_L[pw_title]" "$LOTUS_L[pw_fls_sub]"
  PW_ROWS=0
  print -n $'\e[?25l'
  while :; do
    pw_fls_lines "$text" $replace 1
    state=${(L)LOTUS_L[off]}
    (( replace )) && state=$LOTUS_L[on]
    pw_block "    $d${LOTUS_L[pw_keys_live]//\%s/$state}$_UI_R" "${reply[@]}"
    ui_keyx
    case $REPLY in
      enter)          [[ -n ${text//[[:space:]]/} ]] && break ;;
      esc|interrupt)  pw_block_end; print -n $'\e[?25h'; return 1 ;;
      back)           text=${text[1,-2]} ;;
      tab)            (( replace = ! replace )) ;;
      space)          text+=' ' ;;
      $'\x15')        text= ;;                                                      # ctrl-u
      $'\x17')        text=${text%%[[:space:]]#}; text=${text%%[^[:space:]]#} ;;    # ctrl-w
      up|down|left|right|home|end|pgup|pgdn|timeout|ignore) ;;
      *)              [[ $REPLY == [[:print:]] ]] && (( ${#text} < 500 )) && text+=$REPLY ;;
    esac
  done
  pw_fls "$text" $replace
  local pw=$REPLY
  pw_fls_lines "$text" $replace 0
  print -n $'\e[?25h'
  if (( copy )); then
    pw_block "" "${reply[@]}"
    pw_block_end
    pw_copy "$pw"
    return 0
  fi
  pw_block "    $d$LOTUS_L[pw_keys_done]$_UI_R" "${reply[@]}"
  ui_keyx
  pw_block_end
  [[ $REPLY == (c|C) ]] && pw_copy "$pw"
  return 0
}

# ── Choosing, copying ─────────────────────────────────────────

# /password alone: random or from a sentence (without a keyboard: a random one, as /password random does)
pw_choose() {
  if ! { ui_has_tty && [[ -t 1 ]] }; then pw_random_cmd; return; fi
  ui_hero "$LOTUS_L[pw_title]" "$LOTUS_L[pw_sub]"
  ui_select 1 "$LOTUS_L[pw_random]|$LOTUS_L[pw_random_d]" "$LOTUS_L[pw_fls]|$LOTUS_L[pw_fls_d]" || return 0
  local -i pick=$REPLY
  # the page title and the list go: the screen of the choice has its own
  pw_rows "    $LOTUS_L[pw_sub]"
  print -n "\e[$(( 8 + REPLY ))A\e[J"
  (( pick == 2 )) && { pw_fls_cmd; return }
  pw_random_cmd
}

# Into the clipboard – and out of it again after the time of the settings, unless something else was copied since
pw_copy() {   # <text> [quiet | <how many passwords>]
  print -rn -- "$1" | lotus_os_clip_copy
  local -i rc=$?
  if (( rc )); then
    [[ $2 == quiet ]] && return 1
    (( rc == 2 )) && ui_warn "$LOTUS_L[pw_nocopy]" || ui_warn "$LOTUS_L[pw_copy_failed]"
    return 1
  fi
  local -i s=$PW_S[clear]
  (( s )) && pw_clear_later $s "$1"
  [[ $2 == quiet ]] && return 0
  local what=$LOTUS_L[pw_copied]
  [[ $2 == <2-> ]] && what=${LOTUS_L[pw_copied_n]//\%s/$2}
  if (( s )); then
    local t="$s s"
    (( s % 60 )) || t="$(( s / 60 )) min"
    ui_success "$what – ${LOTUS_L[pw_clear_in]//\%s/$t}"
  else
    ui_success "$what"
  fi
  return 0
}

# A small process of its own empties the clipboard after <seconds> – if it still holds this text. The text goes in
# through a pipe and stays in its memory: no program gets it as an argument (ps would show it). It is a new program
# (exec), so it holds none of this shell's files, not even the terminal: a closing window or an ssh logout never waits
# for it, and a closed one does not stop it.
pw_clear_later() {   # <seconds> <text>
  local -i s=$1
  local job="$(functions lotus_os_clip_copy lotus_os_clip_paste)"'
    IFS= read -r -d "" text
    exec </dev/null
    sleep $LOTUS_PW_WAIT
    [[ "$(lotus_os_clip_paste 2>/dev/null)" == "$text" ]] && print -rn -- "" | lotus_os_clip_copy'
  # hang-up and ctrl-c ignored before it starts (a program keeps that): Lotus ends right after, and with it maybe the window
  ( trap '' HUP INT; print -rn -- "$2" | LOTUS_PW_WAIT=$s LOTUS_WSL=${LOTUS_WSL:-0} exec zsh -fc "$job" ) </dev/null >/dev/null 2>&1 &!
}

# ── Help ──────────────────────────────────────────────────────

pw_help() {
  ui_hero "$LOTUS_L[pw_title]" "$LOTUS_L[pw_sub]"
  local k=$'\e['"$LOTUS_C[key]m" r
  local -a rows=(
    "/password|$LOTUS_L[pw_h_choose]"
    "/password random|$LOTUS_L[pw_h_random]"
    "/password random 32|$LOTUS_L[pw_h_length]"
    "/password fls|$LOTUS_L[pw_h_fls]"
    "/password fls '<sentence>'|$LOTUS_L[pw_h_fls_arg]"
    "/password settings|$LOTUS_L[pw_h_settings]")
  for r in $rows; do print -r -- "    ${k}${(r:28:)${r%%|*}}${_UI_R}${r#*|}"; done
  ui_blank
  ui_section "$LOTUS_L[pw_h_opt_random]"; ui_blank
  rows=(
    "-l, --length <n>|$LOTUS_L[pw_h_l]"
    "--no-upper, --no-lower|$LOTUS_L[pw_h_no]"
    "--no-digits, --no-symbols|$LOTUS_L[pw_h_no2]"
    "--only <kinds>|$LOTUS_L[pw_h_only]"
    "--symbols '<characters>'|$LOTUS_L[pw_h_symbols]"
    "--no-similar|$LOTUS_L[pw_h_similar]"
    "-n, --count <n>|$LOTUS_L[pw_h_count]"
    "-c, --copy|$LOTUS_L[pw_h_copy]"
    "--plain|$LOTUS_L[pw_h_plain]")
  for r in $rows; do print -r -- "    ${k}${(r:28:)${r%%|*}}${_UI_R}${r#*|}"; done
  ui_blank
  ui_section "$LOTUS_L[pw_h_opt_fls]"; ui_blank
  rows=(
    "-r, --replace|$LOTUS_L[pw_h_replace]"
    "-c, --copy · --plain|$LOTUS_L[pw_h_copy_plain]")
  for r in $rows; do print -r -- "    ${k}${(r:28:)${r%%|*}}${_UI_R}${r#*|}"; done
  ui_blank
  ui_section "$LOTUS_L[pw_h_examples]"; ui_blank
  ui_dim "  /password random 24 --no-similar --copy"
  ui_dim "  /password random --only digits --length 6"
  ui_dim "  /password random --symbols '!?#' -n 5"
  ui_dim "  /password fls -r"
  ui_blank
  ui_dim "$LOTUS_L[pw_h_local1]"
  ui_dim "$LOTUS_L[pw_h_local2]"
  ui_blank
}
