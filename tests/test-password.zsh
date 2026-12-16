# /password: the random numbers (no bias, the bytes as the system gives them), random passwords (the kinds, the
# look-alikes, a set of special characters of your own, the bits counted against Python's big integers), the first letter
# sentence (words, numbers, punctuation, number words), the ratings, the command with and without a terminal, the
# settings, the clipboard that is emptied again, that no password reaches the log – and the texts in every language
source $LOTUS_ROOT/lib/core.zsh
source $LOTUS_ROOT/lib/ui.zsh
lotus_load
source $LOTUS_ROOT/lib/cmd/password.zsh
lotus_lang_group password
plain() { sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g' }
typeset -gi rc
run() { out=$("$@" < /dev/null 2>&1); rc=$?; out=$(print -r -- "$out" | plain) }
L=$LOTUS_ROOT/bin/lotus

# --- the random numbers: four bytes each, a number of the last, incomplete round thrown away ---
# 7, 4294967295 (≥ 4294967290, the last full round of 10: thrown away), 13 – as the system's byte order writes them
python3 -c 'import struct, sys; sys.stdout.buffer.write(struct.pack("=III", 7, 4294967295, 13) * 8)' >| $HOME/bytes
PW_SOURCE=$HOME/bytes
pw_draw 2 10
check_eq "the numbers of the bytes, below the maximum" "$reply" "7 3"
pw_draw 5 10
check_eq "a number from the incomplete last round is never used" "$reply" "7 3 7 3 7"
python3 -c 'import sys; sys.stdout.buffer.write(b"\xff" * 64)' >| $HOME/bytes
check "nothing usable in the bytes: it gives up instead of hanging" eval '! pw_draw 3 10'
PW_SOURCE=/dev/null
check "no bytes at all: status 1" eval '! pw_draw 3 10'
PW_SOURCE=/dev/urandom

# every character as likely as every other: 26 000 draws of 26, each letter 1000 times give or take
pw_draw 26000 26
local -A seen=()
local x
for x in $reply; do (( seen[$x]++ )); done
local -i lo=99999 hi=0 v
for v in ${(v)seen}; do (( v < lo )) && lo=v; (( v > hi )) && hi=v; done
check_eq "26 000 draws of 26: every one of them" ${#seen} 26
check "… each about 1000 times (850 … 1150)" eval '(( lo > 850 && hi < 1150 ))'

# --- random passwords ---
pw_sets 1 1 1 1 "$PW_KIND[symbols]" 0
check_eq "all four kinds: 26 + 26 + 10 + 28 characters" ${#PW_ALPHA} 90
check_eq "… in their order" "$PW_ORDER" "lower upper digits symbols"
check "no quote, backslash, backtick or space among the special characters" eval '[[ $PW_ALPHA != *[\"\'\''\\\`\ ]* ]]'
local -i bad=0 i
for (( i = 0; i < 300; i++ )); do
  pw_make 4
  [[ $REPLY == *[a-z]* && $REPLY == *[A-Z]* && $REPLY == *[0-9]* && $REPLY == *[^a-zA-Z0-9]* && ${#REPLY} == 4 ]] || (( bad++ ))
done
check_eq "300 passwords of 4 characters: each has every kind" $bad 0
pw_sets 1 1 1 1 "$PW_KIND[symbols]" 1
check_eq "look-alikes left out: 0 O o 1 l I | (90 − 7)" ${#PW_ALPHA} 83
pw_make 256
check "… none in 256 characters" eval '[[ $REPLY != *[0Oo1Il\|]* ]]'
pw_sets 1 0 0 1 '!?a!' 0
check_eq "special characters of your own: each once, a letter only once" "$PW_SETS[symbols]" "!?"
pw_sets 0 0 1 0 x 0
check_eq "only digits" "$PW_ALPHA" "0123456789"
pw_sets 0 0 0 1 '0Oo' 1
check_eq "nothing left after the look-alikes: no kind" "${#PW_ORDER}" 0

# the bits: log2 of how many passwords there are, against Python's exact big integers (inclusion–exclusion)
local exact=$(python3 - <<'EOF'
from itertools import combinations
from math import log2
def bits(sizes, n):
    m = sum(sizes)
    total = 0
    for k in range(len(sizes) + 1):
        for c in combinations(sizes, k):
            total += (-1) ** k * (m - sum(c)) ** n
    return round(log2(total))
print(bits([26, 26, 10, 28], 20), bits([26, 26, 10, 28], 4), bits([26], 10), bits([10], 6), bits([24, 24, 8, 27], 64), bits([26, 26, 10, 28], 256))
EOF
)
local -a mine=()
pw_sets 1 1 1 1 "$PW_KIND[symbols]" 0; pw_bits 20; mine+=($REPLY); pw_bits 4; mine+=($REPLY)
pw_sets 1 0 0 0 x 0; pw_bits 10; mine+=($REPLY)
pw_sets 0 0 1 0 x 0; pw_bits 6; mine+=($REPLY)
pw_sets 1 1 1 1 "$PW_KIND[symbols]" 1; pw_bits 64; mine+=($REPLY)
pw_sets 1 1 1 1 "$PW_KIND[symbols]" 0; pw_bits 256; mine+=($REPLY)
check_eq "bits: the same as the exact count (20, 4, letters, a PIN, no look-alikes, 256)" "$mine" "$exact"

pw_rate_bits 20;  check_eq "20 bits: very weak" "$reply" "1 2"
pw_rate_bits 52;  check_eq "52 bits: weak" "$reply" "2 4"
pw_rate_bits 78;  check_eq "78 bits: fair" "$reply" "3 7"
pw_rate_bits 104; check_eq "104 bits: strong" "$reply" "4 9"
pw_rate_bits 130; check_eq "130 bits: very strong, the bar full" "$reply" "5 10"

# --- the first letter sentence ---
fls() { pw_fls "$1" ${2:-0}; print -r -- "$REPLY" }
check_eq "first letters, as they are written" "$(fls 'Mein Hund heisst Bello und ist 7 Jahre alt!')" 'MHhBui7Ja!'
check_eq "numbers whole, with their point" "$(fls 'Ich bin am 1. Januar 1990 in Berlin geboren!')" 'Iba1.J1990iBg!'
check_eq "3,5 and 12:30 stay numbers" "$(fls 'Um 12:30 trinke ich 3,5 Liter')" 'U12:30ti3,5L'
check_eq "punctuation before and after a word, and on its own" "$(fls '„Hallo“, sagte sie – leise.')" '„H“,ss–l.'
check_eq "umlauts and capitals as typed" "$(fls 'Über älteren Äpfeln')" 'ÜäÄ'
check_eq "words with a hyphen or an apostrophe: their first letter" "$(fls "e-mail don't z.B. l'homme")" 'edz.l'
check_eq "spaces, tabs and lines between words do not count" "$(fls $'  viel   Platz\tund\nZeilen ')" 'vPuZ'
check_eq "an empty sentence: no password" "$(fls '   ')" ''
check_eq "number words and \"and\" replaced (the BSI example)" "$(fls 'Morgens stehe ich auf und putze mir meine Zähne drei Minuten lang.' 1)" 'Msia&pmmZ3Ml.'
check_eq "… in any case, with their punctuation" "$(fls 'Drei, VIER und fünf!' 1)" '3,4&5!'
check_eq "… English, French, Spanish" "$(fls 'two cats and trois chiens y cuatro gatos' 1)" '2c&3cy4g'
check_eq "… not without -r" "$(fls 'drei und vier')" 'duv'
check_eq "… words that are also something else stay: one, ein, neuf" "$(fls 'one ein neuf' 1)" 'oen'

pw_rate_text 'MHhB&i7Ja!';    check_eq "10 characters, every kind: fair" "$reply" "3 6"
pw_rate_text 'Iba1.J1990iBg!'; check_eq "14 characters, every kind: strong" "$reply" "4 8"
pw_rate_text 'abcdefghijklmnopqrstuv'; check_eq "22 small letters: fair" "$reply" "3 6"
pw_rate_text 'Ab1!xY2?zW3#qR4$tU5%'; check_eq "20 characters, every kind: very strong" "$reply" "5 10"
pw_rate_text 'Ab1!';           check_eq "4 characters: very weak, whatever they have" "$reply" "1 2"
pw_tip 'MHhB';                 check_eq "tip: short first" "$REPLY" "$LOTUS_L[pw_tip_short]"
pw_tip 'MHhBuiJaufgWk!';       check_eq "tip: then a digit" "$REPLY" "$LOTUS_L[pw_tip_digit]"
pw_tip 'MHhBuiJaufgW7k';       check_eq "tip: then a special character" "$REPLY" "$LOTUS_L[pw_tip_symbol]"
pw_tip 'ÜbermorgenIst7!x';     check_eq "tip: ä, é … are not everywhere" "$REPLY" "$LOTUS_L[pw_tip_ascii]"
pw_tip 'MHhB&i7Ja,sM!';        check_eq "tip: good" "$REPLY" "$LOTUS_L[pw_tip_good]"

# --- the command, without a terminal: just the password ---
out=$($L password random --plain < /dev/null)
check "random: 20 characters by default" eval '[[ ${#out} == 20 ]]'
out=$($L password random 32 < /dev/null)
check "random 32: 32 of them (a pipe gets the password alone)" eval '[[ ${#out} == 32 ]]'
out=$($L password random --length=12 --only digits < /dev/null)
check "--length=12 --only digits: a number of 12 digits" eval '[[ $out == [0-9](#c12) ]]'
out=$($L password random -l 40 --no-symbols --no-digits < /dev/null)
check "--no-symbols --no-digits: letters" eval '[[ $out == [a-zA-Z](#c40) ]]'
out=$($L password random 30 --only letters --symbols '_-' < /dev/null)
check "--only letters --symbols '_-': letters and those two" eval '[[ $out == [a-zA-Z_-](#c30) && $out == *[_-]* ]]'
out=$($L password 24 --no-similar < /dev/null)
check "/password 24 --no-similar: random, without look-alikes" eval '[[ ${#out} == 24 && $out != *[0Oo1Il\|]* ]]'
local -a many=(${(f)"$($L password random -n 5 -l 10 < /dev/null)"})
local -a once=(${(u)many})
check_eq "-n 5: five passwords, one a line" "${#many} ${#once}" "5 5"
out=$($L password < /dev/null)
check "/password without a terminal: a random one" eval '[[ ${#out} == 20 ]]'

run $L password random 3;            check_eq "3 characters: status 2" $rc 2
check_has "… and what is possible" "$out" "4 … 256"
run $L password random 300;          check_eq "300 characters: status 2" $rc 2
run $L password random --only digits,symbols -l 1; check_eq "1 character for 2 kinds: status 2" $rc 2
run $L password random --frobnicate; check_eq "an unknown option: status 2" $rc 2
check_has "… and it says which" "$out" "--frobnicate"
run $L password random -l;           check_eq "-l without a value: status 2" $rc 2
check "… no shell error" eval '[[ $out != *shift* ]]'
run $L password random --only vowels; check_eq "--only with an unknown kind: status 2" $rc 2
run $L password random --only digits --no-digits; check_eq "no kind left: status 2" $rc 2
run $L password random -n 0;         check_eq "-n 0: status 2" $rc 2
run $L password random twelve;       check_eq "a word that is no length: status 2" $rc 2
run $L password frobnicate;          check_eq "/password frobnicate: status 2" $rc 2

check_eq "fls: the sentence's password" "$($L password fls 'Mein Hund heisst Bello und ist 7 Jahre alt!' < /dev/null)" 'MHhBui7Ja!'
check_eq "fls -r" "$($L password fls -r drei Hunde und eine Katze < /dev/null)" '3H&eK'
check_eq "fls from a pipe – the sentence stays out of the history" "$(print -r -- 'Ich bin am 1. Januar 1990 in Berlin geboren!' | $L password fls)" 'Iba1.J1990iBg!'
check_eq "fls -- : a word with a dash is part of the sentence" "$($L password fls -- -x Ab < /dev/null)" '-xA'
run $L password fls;                 check_eq "fls without a sentence or a terminal: status 2" $rc 2
check_has "… and how to give one" "$out" "lotus password fls"
run $L password fls --frobnicate x;  check_eq "fls with an unknown option: status 2" $rc 2
out=$($L password help < /dev/null | plain)
check_has "/password help: the options" "$out" "--no-similar"
check_has "… and the sentence" "$out" "/password fls"

# --- the settings ---
LOTUS_PW_LENGTH=2 LOTUS_PW_LOWER=yes LOTUS_PW_UPPER=0 LOTUS_PW_DIGITS=0 LOTUS_PW_SYMBOLS=0 LOTUS_PW_AVOID=7 LOTUS_PW_CLEAR=-5 LOTUS_PW_REPLACE=x
pw_settings
check_eq "settings that are not possible: the defaults (a kind that is no 0 or 1 stays on)" \
  "$PW_S[length] $PW_S[lower] $PW_S[upper] $PW_S[avoid] $PW_S[clear] $PW_S[replace]" "20 1 0 0 60 0"
LOTUS_PW_LOWER=0
pw_settings
check_eq "every kind turned off: all of them again" "$PW_S[lower]$PW_S[upper]$PW_S[digits]$PW_S[symbols]" "1111"
lotus_defaults
check_eq "the defaults" "$LOTUS_PW_LENGTH $LOTUS_PW_LOWER $LOTUS_PW_UPPER $LOTUS_PW_DIGITS $LOTUS_PW_SYMBOLS $LOTUS_PW_AVOID $LOTUS_PW_REPLACE $LOTUS_PW_CLEAR" \
  "20 1 1 1 1 0 0 60"
check "the password settings are saved" eval '(( ${LOTUS_KEYS[(Ie)LOTUS_PW_LENGTH]} && ${LOTUS_KEYS[(Ie)LOTUS_PW_CLEAR]} && ${LOTUS_KEYS[(Ie)LOTUS_PW_REPLACE]} ))'
mkdir -p $HOME/.config/lotus
print -r -- "LOTUS_CONFIGURED=1
LOTUS_CONFIG_VERSION=3
LOTUS_PW_LENGTH=12
LOTUS_PW_SYMBOLS=0
LOTUS_PW_AVOID=1
LOTUS_PW_REPLACE=1" >| $HOME/.config/lotus/settings.zsh
out=$($L password random < /dev/null)
check "from the settings: 12 characters, no special ones, no look-alikes" eval '[[ $out == [a-zA-Z0-9](#c12) && $out != *[0Oo1Il]* ]]'
check_eq "… and number words replaced in a sentence" "$($L password fls drei und vier < /dev/null)" '3&4'
check_eq "… unless --no-replace" "$($L password fls --no-replace drei und vier < /dev/null)" 'duv'
rm -f $HOME/.config/lotus/settings.zsh

# --- the clipboard: copied, and emptied again after the time – unless something else was copied since ---
(
  lotus_os_clip_copy()  { cat >| $HOME/clip }
  lotus_os_clip_paste() { cat $HOME/clip 2>/dev/null }
  pw_settings
  PW_S[clear]=1
  out=$(pw_copy 'S3cret!pw' | plain)
  check_eq "copied" "$(<$HOME/clip)" 'S3cret!pw'
  check_has "… and it says when it goes" "$out" "1 s"
  sleep 2.5
  check_eq "after the time: the clipboard is empty" "$(<$HOME/clip)" ''
  pw_copy 'An0ther!pw' >/dev/null
  print -rn -- 'something else' >| $HOME/clip
  sleep 2.5
  check_eq "something else copied since: it stays" "$(<$HOME/clip)" 'something else'
  PW_S[clear]=0
  out=$(pw_copy 'Kept!pw1' | plain)
  sleep 1.5
  check_eq "never emptied when the setting is off" "$(<$HOME/clip)" 'Kept!pw1'
  check "… and it does not say it would be" eval '[[ $out != *" s"* ]]'
  lotus_os_clip_copy() { cat >/dev/null; return 2 }
  out=$(pw_copy x | plain)
  check_has "no clipboard here: it says so" "$out" "$LOTUS_L[pw_nocopy]"
)

# --- in a terminal: the sentence typed, the password growing; random with its keys (Linux: xclip played by a file) ---
answer() { (sleep 1.5; print -rn -- $1; sleep 1) | tpty zsh -fc "$2" 2>&1 | plain }
if onlyon linux "the clipboard is played by a stand-in for xclip"; then
  mkdir -p $HOME/bin
  print -r -- '#!/bin/sh
case "$*" in *-in*) cat > "$HOME/clip" ;; *-out*) cat "$HOME/clip" 2>/dev/null ;; esac' >| $HOME/bin/xclip
  chmod +x $HOME/bin/xclip
  rm -f $HOME/clip
  local env="export DISPLAY=:0 WAYLAND_DISPLAY= PATH=$HOME/bin:\$PATH COLUMNS=100 LINES=30;"
  out=$(answer $'Mein Hund heisst Bello und ist sieben Jahre alt!\rc' "$env $L password fls")
  check_has "fls in a terminal: the password while typing" "$out" "MHhBui"
  check_has "… the whole of it" "$out" "MHhBuisJa!"
  check_has "… rated" "$out" "$LOTUS_L[pw_r3]"
  check_eq "… c copies it" "$(<$HOME/clip)" 'MHhBuisJa!'
  out=$(answer $'drei Hunde\t und\x7f\x7f\x7fsowie vier!\r\r' "$env $L password fls")
  check_has "tab: number words become digits, backspace takes a character" "$out" "3Hs4!"
  out=$(answer $'erst falsch\x17\x17richtig\r\r' "$env $L password fls")
  check_has "ctrl-w takes a word" "$out" "› r"
  rm -f $HOME/clip
  out=$(answer $'\e[C\e[Cc' "$env $L password random 16")
  check_has "random in a terminal: the password and its bits" "$out" "18 characters"
  check "… → made it longer, c copied it" eval '[[ $(<$HOME/clip) == ?(#c18) ]]'
  check_has "… and it says when the clipboard is emptied" "$out" "1 min"
  out=$(answer $'\e[B\rABC 7!\r\r' "$env $L password")
  check_has "/password: the choice, then the sentence" "$out" "A7!"
  out=$(answer $'\e' "$env $L password fls")
  check "esc goes back without a password" eval '[[ $out != *Error* ]]'
fi

# --- no password in the log, nothing written down ---
local log=(${LOTUS_STATE:-$HOME/.local/state/lotus}/**/*.log(N))
local secret=$($L password random 40 < /dev/null)
$L password fls 'Geheimer Satz mit 9 Wörtern!' < /dev/null >/dev/null
log=($HOME/.local/state/lotus/**/*(.N) $HOME/.cache/lotus/**/*(.N))
check "the log has the commands, not the passwords or the sentence" eval '! grep -rqF -e "$secret" -e "Geheimer" -e "GSm9W" $log /dev/null'

# --- the texts in every language, the table of commands, Windows ---
LOTUS_L=(); source $LOTUS_ROOT/lib/lang/password.en.zsh; local -a want=(${(k)LOTUS_L})
local lang k
for lang in de fr es; do
  LOTUS_L=(); source $LOTUS_ROOT/lib/lang/password.$lang.zsh
  local -a have=(${(k)LOTUS_L})
  local -a missing=(${want:|have}) extra=(${have:|want}) nopct=()
  check_eq "$lang: every password text" "${(oj: :)missing}" ""
  check_eq "$lang: no password text that English does not have" "${(oj: :)extra}" ""
  for k in $want; do
    LOTUS_L=(); source $LOTUS_ROOT/lib/lang/password.en.zsh; local en=$LOTUS_L[$k]
    LOTUS_L=(); source $LOTUS_ROOT/lib/lang/password.$lang.zsh
    [[ ${(M)en//[^%]/} == ${(M)LOTUS_L[$k]//[^%]/} ]] || nopct+=($k)
  done
  check_eq "$lang: the same % places as English" "$nopct" ""
done
local -a long=()
for lang in en de fr es; do
  LOTUS_L=(); source $LOTUS_ROOT/lib/lang/password.$lang.zsh
  for k in head_pw ${(M)${(k)LOTUS_L}:#pw_s_*}; do (( ${#LOTUS_L[$k]} <= 31 )) || long+=($lang:$k); done
done
check_eq "the settings' texts fit their column (31)" "$long" ""
lotus_lang; lotus_lang_group password

check "/password is in the table of commands (category Passwords)" eval 'grep -q "^Passwords	/password	password	" $LOTUS_ROOT/data/commands.tsv'
check "password belongs to the core feature" eval 'grep -q "^core	.* password " $LOTUS_ROOT/data/features.tsv'
check "bin/lotus knows the module" eval 'grep -q " password password" $LOTUS_ROOT/bin/lotus'
check "Windows knows the command" eval 'grep -q "'\''password password'\''" $LOTUS_ROOT/win/Public/lotus.ps1'
check "… and says it is not there yet" eval 'grep -q "password  *= @('\''Passwords (/password) are for macOS and Linux" $LOTUS_ROOT/win/Public/lotus.ps1'
check "… without a module of its own" test ! -e $LOTUS_ROOT/win/Public/password.ps1
local -a words=(${(f)"$(grep -v '^#' $LOTUS_ROOT/data/password-words.tsv | cut -f1)"})
local -a once=(${(u)words})
check_eq "data/password-words.tsv: each word once" "${#words}" "${#once}"
check "… and none that is also something else" eval '(( ! ${words[(Ie)one]} && ! ${words[(Ie)ein]} && ! ${words[(Ie)neuf]} && ! ${words[(Ie)y]} ))'
