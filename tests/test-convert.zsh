# /yt convert (it was /convert): when yt-dlp cannot read a link, Lotus says why (in yt-dlp's words), tries once more by
# itself and offers a newer yt-dlp when the site changed – a fake yt-dlp plays the failures
source $LOTUS_ROOT/lib/core.zsh
source $LOTUS_ROOT/lib/ui.zsh
lotus_load
source $LOTUS_ROOT/lib/cmd/convert.zsh
ui_has_tty() { false }      # never ask (the tests may run in a terminal)
LOTUS_CONVERT_PAUSE=0
zf_mkdir -p $HOME/bin $LOTUS_CACHE
# The fake: FAILS = how many calls fail, with the message in WHY; then it prints the file name
cat > $HOME/bin/yt-dlp <<'FAKE'
#!/bin/zsh
[[ $1 == --version ]] && { print 2026.08.19; exit 0 }
n=$(( $(cat $HOME/calls 2>/dev/null || print 0) + 1 )); print $n > $HOME/calls
if (( n <= ${FAILS:-0} )); then print -u2 -- "WARNING: [youtube] something"; print -u2 -- "ERROR: $WHY"; exit 1; fi
print -- "$HOME/Downloads/Song.webm"
FAKE
chmod +x $HOME/bin/yt-dlp
path=($HOME/bin $path); rehash
errs=$LOTUS_CACHE/convert-errors.txt
probe() {   # <fails> <message> → REPLY, out (what the user sees), status
  print 0 >| $HOME/calls
  FAILS=$1 WHY=$2
  export FAILS WHY
  out=$(lotus_convert_probe $errs https://youtu.be/abc '%(title)s.%(ext)s' -x 2>&1; print "status=$? file=$REPLY")
  calls=$(<$HOME/calls)
}

probe 0 ""
check_has "it works: the file name" "$out" "status=0 file=$HOME/Downloads/Song.webm"
check_eq "it works: one look" $calls 1

probe 1 "[youtube] abc: Unable to download webpage: <urlopen error [Errno 8] nodename nor servname provided>"
check_has "fails once: tried again by itself" "$out" "status=0 file=$HOME/Downloads/Song.webm"
check_eq "fails once: two looks" $calls 2
check_has "fails once: yt-dlp's reason on screen" "$out" "nodename nor servname provided"
check_has "fails once: the reason in the log" "$(<$LOTUS_STATE/lotus.log)" "yt-dlp failed (check, try 1, other): [youtube] abc: Unable to download webpage"

probe 5 "something new went wrong"
check_has "fails twice: stops" "$out" "status=1"
check_eq "fails twice: no third look" $calls 2
check_has "fails twice: says so" "$out" "yt-dlp cannot read this link"
check_has "fails twice: in yt-dlp's words, not a guess" "$out" "something new went wrong"

probe 5 "[youtube] abc: Private video. Sign in if you've been granted access to this video"
check_has "a private video: stops at once" "$out" "status=1"
check_eq "a private video: no second look" $calls 1
check_has "a private video: says what it is" "$out" "private, removed, age-restricted or not available here"

probe 5 "[youtube] abc: This video is unavailable"
check_eq "a video that is gone: no second look" $calls 1

probe 5 "[youtube] abc: Sign in to confirm you're not a bot"
check_has "YouTube refuses: a newer yt-dlp is suggested" "$out" "yt-dlp needs updates to keep up"
check_has "YouTube refuses: with its version and age" "$out" "Your yt-dlp: 2026.08.19"
check_eq "YouTube refuses: still tried once more" $calls 2

probe 5 "Unsupported URL: https://example.com/x"
check_has "a site yt-dlp does not know" "$out" "yt-dlp does not know this site"

# a download that fails is explained the same way (yt-dlp's messages are on screen already)
print -r -- "ERROR: [youtube] abc: HTTP Error 429: Too Many Requests" >| $errs
out=$(lotus_convert_failed $errs 2 download 2>&1; print "status=$?")
check_has "download: stops after the second try" "$out" "status=1"
check_has "download: the right title" "$out" "The download did not finish"
check_has "download: in yt-dlp's words" "$out" "HTTP Error 429: Too Many Requests"

# ── Keeping yt-dlp up to date: asked only when a newer one is a month ahead, not again for a week ──
print -r -- 2026.10.21 >| $LOTUS_CACHE/ytdlp-latest          # the newest, as if from GitHub today
lotus_ytdlp_behind
check_eq "behind: days to the newest" "$REPLY" 63
check_eq "behind: yours and the newest" "$reply[1] $reply[2]" "2026.08.19 2026.10.21"
rm -f $LOTUS_STATE/ytdlp-asked
out=$(lotus_ytdlp_check 2>&1)
check_has "two months behind: a newer one is offered" "$out" "A newer yt-dlp is out: 2026.10.21"
out=$(ui_has_tty() { true }; ui_confirm() { false }; lotus_ytdlp_check 2>&1)
check_has "a no: it says when it asks again" "$out" "asks again in 7 days"
check "and keeps a week of quiet" test -s $LOTUS_STATE/ytdlp-asked
out=$(ui_has_tty() { true }; lotus_ytdlp_check 2>&1)
check_eq "the next /yt convert: no question again" "$out" ""
rm -f $LOTUS_STATE/ytdlp-asked
print -r -- 2026.08.19 >| $LOTUS_CACHE/ytdlp-latest
out=$(lotus_ytdlp_check 2>&1)
check_eq "the newest, however old: nothing to offer" "$out" ""
print -r -- 2026.09.01 >| $LOTUS_CACHE/ytdlp-latest
out=$(lotus_ytdlp_check 2>&1)
check_eq "less than a month behind: not asked" "$out" ""

# another macOS user's yt-dlp (their Homebrew): Lotus says so and offers its own, never sudo
chmod 555 $HOME/bin
lotus_ytdlp_info
if (( EUID == 0 )); then
  print -r -- "  - root can change every folder: the checks of a folder that belongs to someone else are skipped"
else
  [[ $LOTUS_OS == macos ]] && who="macOS user" build="macOS" || who="user" build="Linux"
  check_eq "a folder this user cannot change: whose it is" "$reply[3]" "$USER"
  out=$(lotus_ytdlp_update 2>&1; print "status=$?")
  check_has "cannot update it: says why" "$out" "is in a folder of the $who $USER"
  check_has "and what Lotus can do instead" "$out" "the official $build build from github.com/yt-dlp"
  check_has "without a keyboard: nothing done" "$out" "status=1"
fi
chmod 755 $HOME/bin
# Lotus' own copy wins once it is there
zf_mkdir -p ${LOTUS_YTDLP_OWN:h}
print -l '#!/bin/zsh' 'print 2026.10.21' >| $LOTUS_YTDLP_OWN; chmod 755 $LOTUS_YTDLP_OWN
lotus_ytdlp_info
check_eq "Lotus' own yt-dlp is the one used" "$reply[1] $reply[2]" "2026.10.21 lotus"
rm -f $LOTUS_YTDLP_OWN

# ── The download while the lotus blooms: yt-dlp's progress drives it, its other lines explain failures ──
cat > $HOME/bin/yt-dlp <<'FAKE'
#!/bin/zsh
[[ $1 == --version ]] && { print 2026.10.21; exit 0 }
print "LOTUS 1024 4096 2048.5 2 avc1.4d401e"
print "LOTUS 4096 4096 2048.5 0 avc1.4d401e"
print "LOTUS 2048 2048 1024 0 none"
print "LOTUS-PP started Merger"
print "LOTUS-PP finished Merger"
print -u2 "WARNING: [youtube] a warning yt-dlp gave"
print "$HOME/Downloads/Lotus/Clip.mp4"
exit ${FAKE_RC:-0}
FAKE
chmod 755 $HOME/bin/yt-dlp; rehash
zf_mkdir -p $HOME/Downloads/Lotus; : >| $HOME/Downloads/Lotus/Clip.mp4
source $LOTUS_ROOT/lib/bg/progress.zsh
lotus_lang_group bg
bg_ui_begin Convert "video|Downloading the video|Video" "audio|Downloading the sound|Sound" "merge|Putting it together|MP4" 2>/dev/null
out=$(lotus_convert_live $errs https://youtu.be/abc '%(title)s.%(ext)s' mp4 2>&1; print "status=$? file=$LOTUS_CONVERT_FILE")
check_has "the steps follow yt-dlp: the video" "$out" "Downloading the video"
check_has "then the sound" "$out" "Downloading the sound"
check_has "then putting it together" "$out" "Putting it together"
check_has "where the file ended up" "$out" "status=0 file=$HOME/Downloads/Lotus/Clip.mp4"
check_has "yt-dlp's other lines are kept for an explanation" "$(<$errs)" "a warning yt-dlp gave"
out=$(FAKE_RC=1 lotus_convert_live $errs https://youtu.be/abc '%(title)s.%(ext)s' mp4 2>&1; print "status=$?")
check_has "yt-dlp fails: so does the download" "$out" "status=1"
bg_ui_end

# ── /yt (3.4.1): /convert is /yt convert, and a video can be saved one chapter at a time ──
# The fake answers the first look with five chapters (CHAPTERS=0: none), and a chapter's download with ffmpeg's progress
cat > $HOME/bin/yt-dlp <<'FAKE'
#!/bin/zsh
[[ $1 == --version ]] && { print 2026.10.21; exit 0 }
print -r -- "${(j:|:)@}" >> $HOME/ytdlp-calls
if (( ${@[(Ie)--skip-download]} )); then
  print "A Tutorial"
  print "2:12"
  if [[ ${CHAPTERS:-1} == 1 ]]; then
    print "LOTUS-STARTS 0, 10, 20, 89.5, 113"
    print "LOTUS-ENDS 10, 20, 89.5, 113, 132"
    print -r -- "LOTUS-NAMES Intro 'Tutorial Start' 'Don'\"'\"'t: a/b?' 'Material Color' Outro"
  else
    print "LOTUS-STARTS "; print "LOTUS-ENDS "; print "LOTUS-NAMES "
  fi
  print -r -- "$HOME/Downloads/Lotus/A Tutorial.webm"
  exit 0
fi
tpl=${@[${@[(i)-o]}+1]}
ext=mp4; (( ${@[(Ie)-x]} )) && ext=mp3
if (( ${@[(Ie)--download-sections]} )); then
  print "out_time_us=0"; print "total_size=48"; print "progress=continue"
  print "frame=812"; print "fps=59.9"; print "bitrate=1200.1kbits/s"
  print "out_time_us=34500000"; print "out_time=00:00:34.500000"; print "total_size=500000"; print "speed=2.1x"; print "progress=continue"
  print "progress=end"; sleep 0.4
  print "LOTUS 1000000 1000000 450000.5 NA none"
else
  print "LOTUS 2048 2048 1024 0 none"
fi
if [[ $ext == mp3 ]]; then print "LOTUS-PP started ExtractAudio"; print "LOTUS-PP finished ExtractAudio"
else print "LOTUS-PP started VideoRemuxer"; fi
final="${${${tpl%.\%\(ext\)s}//\%\(title\).150B/A Tutorial}//\%\%/%}.$ext"
: >| "$final"
print -r -- "$final"
FAKE
chmod 755 $HOME/bin/yt-dlp; cp $HOME/bin/yt-dlp $HOME/bin/yt-dlp.chapters; rehash
zf_mkdir -p $HOME/Downloads/Lotus
rm -f $HOME/Downloads/Lotus/*(N)

# the first look: the chapters, and the title, length and file name as before
: >| $HOME/ytdlp-calls
lotus_convert_probe $errs https://youtu.be/abc "$HOME/Downloads/Lotus/%(title).150B.%(ext)s" -x >| $HOME/probe.txt 2>&1
check_eq "the first look: title, length and file as before" "$LOTUS_CONVERT_TITLE|$LOTUS_CONVERT_LEN|$REPLY" "A Tutorial|2:12|$HOME/Downloads/Lotus/A Tutorial.webm"
check_has "the first look asks for the chapters' titles, quoted" "$(<$HOME/ytdlp-calls)" "LOTUS-NAMES %(chapters.:.title)#q"
check_eq "five chapters" ${#LOTUS_CONVERT_CH_START} 5
check_eq "where they start" "$LOTUS_CONVERT_CH_START" "0 10 20 89.5 113"
check_eq "where they end" "$LOTUS_CONVERT_CH_END" "10 20 89.5 113 132"
check_eq "a title with quotes, a colon, a slash and a question mark" "$LOTUS_CONVERT_CH_NAME[3]" "Don't: a/b?"
CHAPTERS=0 lotus_convert_probe $errs https://youtu.be/abc "$HOME/Downloads/Lotus/%(title).150B.%(ext)s" -x >| $HOME/probe.txt 2>&1
check_eq "a video without chapters: none" "${#LOTUS_CONVERT_CH_START}|$REPLY" "0|$HOME/Downloads/Lotus/A Tutorial.webm"

# chapters that do not add up
_yt_chapters "0, 10" "10, 20" "Only"
check_eq "titles that cannot be read: numbers instead" "${(j:|:)LOTUS_CONVERT_CH_NAME}" "Chapter 1|Chapter 2"
check "one chapter is no choice" eval '! _yt_chapters "0" "10" "One"'
check "a time that is no number: no chapters" eval '! _yt_chapters "0, x" "10, 20" "a b"'
check "more ends than starts: no chapters" eval '! _yt_chapters "0, 10" "10, 20, 30" "a b"'
_yt_time 69;     check_eq "69 s are 1:09" "$REPLY" "1:09"
_yt_time 3723.9; check_eq "3723.9 s are 1:02:03" "$REPLY" "1:02:03"
_yt_time 0;      check_eq "0 s are 0:00" "$REPLY" "0:00"
_yt_file_part "Don't: a/b?"
check_eq "a chapter in a file name: what a file system may not have, the way yt-dlp writes it" "$REPLY" "Don't： a⧸b？"
_yt_file_part " ${(l:120::ä:)} "
_yt_bytes "$REPLY"
check "a long chapter title: at most 80 bytes in the file name" eval '(( REPLY <= 80 && REPLY >= 78 ))'

# The whole command, its questions answered in turn: <answers…> -- <command…> → out (the screen), calls (yt-dlp's arguments)
flow() {
  local -a answers=()
  while [[ $1 != -- ]]; do answers+=($1); shift; done
  shift
  : >| $HOME/ytdlp-calls
  out=$(
    ui_choose() { print -r -- "  ? $1: ${(j: | :)@[2,-1]}"; REPLY=$answers[1]; answers=(${answers[2,-1]}); [[ $REPLY == <-> ]] }
    ui_confirm() { print -r -- "  ? $1"; [[ $2 == y ]] }
    lotus_convert_deps() { true }; lotus_ytdlp_check() { true }; lotus_os_reveal() { true }; lotus_pet_react() { true }
    "$@" 2>&1; print "status=$?"
    print -r -- "screen: $LOTUS_CONVERT_PART · $LOTUS_CONVERT_LEN"
  )
  calls=$(<$HOME/ytdlp-calls)
}
flow 1 2 3 -- lotus_cmd_convert yt convert https://youtu.be/abc
check_has "/yt convert: all of it or one chapter?" "$out" "? The video has 5 chapters: All of it (2:12) | One chapter"
check_has "the chapters with start, end and length" "$out" "| Don't: a/b?        0:20 – 1:29     1:09 |"
check_has "a long title is not cut where the window is wide enough" "$out" "| Material Color     1:29 – 1:53     0:23 |"
check_has "only that part, cut exactly, with ffmpeg's progress" "$calls" "--download-sections|*20-89.5|--force-keyframes-at-cuts|--downloader-args|ffmpeg:-progress pipe:1 -nostats"
check_has "the file is named after the chapter" "$calls" "-o|$HOME/Downloads/Lotus/A Tutorial – Don't： a⧸b？.%(ext)s"
check_has "the screen: downloading the chapter" "$out" "Downloading the chapter"
check_has "the screen: which chapter, and its length" "$out" "screen: chapter 3 of 5: Don't: a/b? · 1:09"
check_has "done" "$out" "Done: ~/Downloads/Lotus/A Tutorial – Don't： a⧸b？.mp3"
check "the chapter's MP3 is there" test -e "$HOME/Downloads/Lotus/A Tutorial – Don't： a⧸b？.mp3"
check "ffmpeg's progress lines are not taken for yt-dlp's messages" eval '! grep -q "out_time\|bitrate=\|progress=" $errs'

# ffmpeg's progress moves the bar: how far into the chapter, the bytes written and where they are heading
LOTUS_CONVERT_SECS=69.5 LOTUS_CONVERT_LEN=1:09
bg_ui_begin Convert "part|Downloading the chapter|Chapter" "mp3|Making the MP3|MP3" 2>/dev/null
(( ${+functions[_bg_cancel]} )) || _bg_cancel() { LOTUS_CONVERT_STOP=1 }
print -l '#!/bin/zsh' 'print out_time_us=34750000; print total_size=500000; print progress=continue; print -r -- "$HOME/Downloads/Lotus/x.mp3"' >| $HOME/bin/yt-dlp
: >| $HOME/Downloads/Lotus/x.mp3; rehash
lotus_convert_live $errs https://youtu.be/abc "$HOME/Downloads/Lotus/x.%(ext)s" mp3 --download-sections '*20-89.5' >/dev/null 2>&1
check_eq "the step: downloading the chapter" "$BGU_CUR" "part"
check_eq "how far into the chapter" "$BGU_NOTE" "0:34 of 1:09"
check_eq "the bytes, and where they are heading at this pace" "$BGU_DONE $BGU_TOTAL" "500000 1000000"
bg_ui_end 2>/dev/null
LOTUS_CONVERT_SECS=0 LOTUS_CONVERT_LEN=
rm -f $HOME/Downloads/Lotus/x.mp3
cp $HOME/bin/yt-dlp.chapters $HOME/bin/yt-dlp 2>/dev/null; rehash

flow 1 1 -- lotus_cmd_convert yt convert https://youtu.be/abc
check "all of it: no part asked for" eval '[[ $calls != *--download-sections* && $out == *"Done: ~/Downloads/Lotus/A Tutorial.mp3"* ]]'

flow 2 3 1 5 -- lotus_cmd_convert yt chapter https://youtu.be/abc
check_has "/yt chapter: straight to the list" "$out" "? Which chapter?"
check "/yt chapter: not asked whether all of it" eval '[[ $out != *"The video has 5 chapters"* ]]'
check_has "MP4: the last chapter, to its end" "$calls" "--download-sections|*113-132|"
check_has "MP4: the picture is made again – it says so" "$out" "its picture is made again"
check_has "MP4: then put together" "$out" "Putting it together"
check_has "MP4: done" "$out" "Done: ~/Downloads/Lotus/A Tutorial – Outro.mp4"

export CHAPTERS=0
flow 1 -- lotus_cmd_convert yt chapter https://youtu.be/abc
check_has "/yt chapter without chapters: says so" "$out" "This video has no chapters."
check_has "… and offers all of it" "$out" "? Save all of it?"
check "… which it then saves" eval '[[ $calls != *--download-sections* && $out == *"status=0"* ]]'
unset CHAPTERS

# ── /convert (3.4.2): every converter and editor of Lotus in one list ──
flow 1 1 -- lotus_cmd_convert convert https://youtu.be/abc
check_has "/convert <link>: straight to /yt convert" "$out" "? The video has 5 chapters"
check "… without the list" eval '[[ $out != *"What do you want to convert or edit?"* ]]'

[[ $LOTUS_OS == macos ]] && bg="|bg remove" || bg=        # Remove BG is the Mac's
[[ $LOTUS_OS-$LOTUS_ARCH == macos-arm64 ]] && ipa="|ios mac" || ipa=   # iPhone app → Mac app: Apple silicon (3.6.0)
_convert_tools
check_eq "the list: every converter of Lotus, in its order" "${(j:|:)${(@)reply%%\|*}}" "yt convert|yt chapter|img convert|img edit$bg|html$ipa"
LOTUS_FEATURES_OFF="media live" _convert_tools
check_eq "a feature that is off: its tools are not in the list" "${(j:|:)${(@)reply%%\|*}}" "img convert|img edit$bg$ipa"
LOTUS_FEATURES_OFF="media live ios" _convert_tools
check_eq "iOS tools off: no iPhone app → Mac app either" "${(j:|:)${(@)reply%%\|*}}" "img convert|img edit$bg"
LOTUS_ARCH=x86_64 _convert_tools
check_eq "an Intel processor: no iPhone app → Mac app" "${(j:|:)${(@)reply%%\|*}}" "yt convert|yt chapter|img convert|img edit$bg|html"
_convert_tools path
check_eq "for a folder: what takes a folder" "${(j:|:)${(@)reply%%\|*}}" "img convert$bg"
_convert_tools file
check_eq "for a file: what takes a file" "${(j:|:)${(@)reply%%\|*}}" "img convert|img edit$bg|html"

# the list on the screen, a pick, and what is handed to the tool – a stand-in for bin/lotus says what it was asked to run
zf_mkdir -p $HOME/fakeroot/bin $HOME/pics
print -l '#!/bin/sh' 'echo "ran: lotus $*"' >| $HOME/fakeroot/bin/lotus; chmod 755 $HOME/fakeroot/bin/lotus
: >| $HOME/pics/a.jpg
pick() {   # <number> [arguments…] → out
  local n=$1; shift
  out=$(ui_has_tty() { true }; ui_choose() { print -r -- "  ? $1: ${(j: | :)@[2,-1]}"; REPLY=$n; [[ $n == <-> ]] }
        LOTUS_ROOT=$HOME/fakeroot; lotus_convert_menu "$@" 2>&1; print "status=$?")
}
pick 3
check_has "/convert: the list, each with its command" "$out" "? What do you want to convert or edit?: Video → MP3 or MP4"
check_has "… what it does" "$out" "Pictures → JPEG, PNG, HEIC …  /img convert  one picture, many, or a whole folder"
check_has "a pick runs that tool, with its own questions" "$out" "ran: lotus img convert"
pick 2 $HOME/pics/a.jpg
check_has "/convert <file>: the file goes to the tool picked" "$out" "ran: lotus img edit $HOME/pics/a.jpg"
check "… and no video is offered for it" eval '[[ $out != *"Video → MP3"* ]]'
pick 1 $HOME/pics
check_has "/convert <folder>: the folder goes to the tool picked" "$out" "ran: lotus img convert $HOME/pics"
cd $HOME/pics; pick 2 a.jpg; cd $HOME
check_has "a picture in this folder is a file, not a web address (a.jpg)" "$out" "ran: lotus img edit a.jpg"
pick x
check_has "cancelled: nothing runs" "$out" "status=0"
check "… really nothing" eval '[[ $out != *"ran: lotus"* ]]'
out=$(lotus_convert_menu nothing-here 2>&1; print "status=$?")
check_has "/convert <what is none of them>: says so" "$out" "Not a link, file or folder"
check_has "… and fails" "$out" "status=1"
out=$(lotus_convert_menu 2>&1)
check_has "no keyboard: the list as commands to type" "$out" "/img convert"
check_has "… with what each does" "$out" "Video → MP3 or MP4 – from YouTube and other sites"
check "a picture tool needs no Video Downloads: /convert is core" eval '[[ $(lotus_features; print $LOTUS_FEATURE_OF[convert]) == core ]]'

out=$(lotus_cmd_convert yt help 2>&1)
check_has "/yt help" "$out" "/yt chapter <link>"
out=$(lotus_cmd_convert yt 2>&1)
check_has "/yt alone: the help" "$out" "/yt convert <link>"
out=$(lotus_cmd_convert yt lofi 2>&1; print "status=$?")
check_has "/yt with a word it does not know" "$out" "Unknown: /yt lofi"
check_has "… fails" "$out" "status=1"

# A shortcut called yt – the README's example before 3.4.1 – keeps working for the words /yt does not know
print -l '#!/bin/sh' 'printf "%s\n" "$*" >> "$HOME/opened"' >| $HOME/bin/open
cp $HOME/bin/open $HOME/bin/xdg-open; chmod 755 $HOME/bin/open $HOME/bin/xdg-open; rehash
LOTUS_SHORTCUTS[yt]='url|https://www.youtube.com/results?search_query={q}|on'
lotus_save
out=$(lotus_cmd_convert yt lofi beats 2>&1)
check_has "your own /yt: /yt lofi beats searches as before" "$(cat $HOME/opened 2>/dev/null)$out" "https://www.youtube.com/results?search_query=lofi+beats"
out=$(lotus_cmd_convert yt help 2>&1)
check_has "… while /yt help is still Lotus' own" "$out" "/yt chapter <link>"
unset "LOTUS_SHORTCUTS[yt]"; lotus_save

check "/yt is in the table of commands" grep -q $'^Media\t/yt\tyt\t/yt convert <link>\t' $LOTUS_ROOT/data/commands.tsv
check "/convert is there too, hidden: its alias stays" grep -q $'^Media\t/convert\tconvert\t.*\t1$' $LOTUS_ROOT/data/commands.tsv
check "a shortcut cannot be called yt any more" eval 'source $LOTUS_ROOT/lib/cmd/shortcuts.zsh; lotus_registry_triggers; (( ${reply[(Ie)/yt]} ))'

# A chapter that was stopped: ffmpeg cannot go on with it, so what it wrote goes – and nothing else
zf_mkdir -p $HOME/parts
for f in "Clip [1] – 50%.mp4.part" "Clip [1] – 50%.webm.part" "Clip [1] – 50%.mp3" "Clip [1] – Other.mp4.part" "Clip 1 – 50%.mp4.part"; do : >| "$HOME/parts/$f"; done
_yt_drop_parts "$HOME/parts/Clip [1] – 50%%.%(ext)s"
check "a stopped chapter: its unfinished files go" eval '[[ ! -e "$HOME/parts/Clip [1] – 50%.mp4.part" && ! -e "$HOME/parts/Clip [1] – 50%.webm.part" ]]'
check "… and nothing else: a finished file, another chapter, a name that only looks alike" eval \
  '[[ -e "$HOME/parts/Clip [1] – 50%.mp3" && -e "$HOME/parts/Clip [1] – Other.mp4.part" && -e "$HOME/parts/Clip 1 – 50%.mp4.part" ]]'
