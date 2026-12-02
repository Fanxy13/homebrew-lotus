#!/usr/bin/env zsh
# lotus – runs one Minecraft server in the background for the control center (lib/mc/control.zsh).
#   zsh run.zsh <server folder>
# The server reads its console from the pipe .lotus/console, which is opened here for reading and
# writing: the server never sees its end, and the control center can write commands into it at any
# time, also after it was closed and opened again. Everything the server prints goes to
# .lotus/console.log. Started with nohup, so closing the terminal window does not stop the server;
# caffeinate keeps the Mac awake while it runs (the display may still sleep).
# A Paper server first gets the Lotus plugin (LotusBridge: ping and TPS for the control center; the map, the
# leaderboard, titles and the server list for the web panel), built here with the JDK's javac.
emulate -L zsh
setopt extendedglob
zmodload zsh/datetime
dir=${1:A} s=${1:A}/.lotus root=${0:A:h:h:h}
# the platform layer for the keep-awake call below (this script runs on its own, detached from Lotus)
LOTUS_ROOT=$root LOTUS_CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/lotus
source $root/lib/platform.zsh 2>/dev/null
cd -- $dir 2>/dev/null || exit 1
[[ -p $s/console ]] || exit 1
exec 3<>$s/console || exit 1
print -r -- $$ >| $s/wrapper
print -r -- $EPOCHSECONDS >| $s/started
rm -f $s/exit $s/pid

note() { print -r -- "[Lotus] $*" >> $s/console.log }

# The java of start.command: exec "/…/bin/java" -Xms4G -Xmx4G -jar server.jar nogui
java_bin() {
  local line
  for line in "${(@f)$(<$dir/start.command)}"; do
    [[ $line == (#b)exec\ \"([^\"]##)\"* ]] && { REPLY=$match[1]; return 0 }
  done
  REPLY=java
}

# LotusBridge: built once per source and server version, kept in plugins/LotusBridge.jar. All of lib/mc/bridge
# first (with Lotus' placeholders when PlaceholderAPI is on the server); a server whose API is too old for the web
# panel's part gets LotusBridge.java alone.
bridge() {
  local src=$root/lib/mc/bridge stamp=$s/bridge
  local -a srcs=($src/*.java(N)) papi=($dir/plugins/PlaceholderAPI*.jar(N[1]))
  local want="$(cat $srcs $src/papi/*.java(N) $src/plugin.yml | cksum) ${$(cksum < $dir/server.jar)[1]} ${papi:t}"
  [[ -f $dir/plugins/LotusBridge.jar && -r $stamp && $(<$stamp) == $want ]] && return 0
  # it failed for this source and server before: not again on every start
  [[ -r $stamp && $(<$stamp) == "failed $want" ]] && return 1
  print -r -- "failed $want" >| $stamp
  java_bin; local java=$REPLY
  local jdk=${java:h} javac
  [[ $java == java ]] && jdk=${commands[java]:A:h}
  javac=$jdk/javac
  if [[ ! -x $javac ]]; then note "Ping and TPS need a JDK (javac) – skipped"; rm -f $stamp; return 1; fi
  # Paper keeps its API in libraries/ and versions/ once it has been unpacked – the first time, unpack it now
  if [[ -z $dir/libraries/**/*.jar(#qN[1]) && -z $dir/cache/*.jar(#qN[1]) ]]; then
    note "Preparing Paper for its first start …"
    $java -Dpaperclip.patchonly=true -jar server.jar >> $s/console.log 2>&1 < /dev/null
  fi
  local -a cp=($dir/libraries/**/*.jar(N) $dir/versions/**/*.jar(N) $dir/cache/*.jar(N))
  (( ${#cp} )) || { note "Ping and TPS: Paper's libraries are missing – skipped"; rm -f $stamp; return 1 }
  local tmp=$s/bridge-build what="ping and TPS show in the control center, the map, the leaderboard and titles in the web panel"
  rm -rf -- $tmp; mkdir -p $tmp/classes
  # with PlaceholderAPI: its expansion too – and without it when that does not build
  local main=lotus.bridge.LotusPlugin
  if (( ${#papi} )) && $javac -nowarn -proc:none -encoding UTF-8 -d $tmp/classes -cp ${(j.:.)cp}:$papi[1] $srcs $src/papi/*.java(N) > $tmp/javac.log 2>&1; then
    :
  elif ! { rm -rf -- $tmp/classes; mkdir -p $tmp/classes; $javac -nowarn -proc:none -encoding UTF-8 -d $tmp/classes -cp ${(j.:.)cp} $srcs > $tmp/javac.log 2>&1; }; then
    main=lotus.bridge.LotusBridge
    rm -rf -- $tmp/classes; mkdir -p $tmp/classes
    mv -f $tmp/javac.log $tmp/javac-panel.log
    if ! $javac -nowarn -proc:none -encoding UTF-8 -d $tmp/classes -cp ${(j.:.)cp} $src/LotusBridge.java > $tmp/javac.log 2>&1; then
      note "Ping and TPS: the bridge plugin could not be built (see .lotus/bridge-build/javac.log)"
      return 1
    fi
    what="ping and TPS show in the control center (the web panel's map, leaderboard and titles need a newer Paper)"
  fi
  # the whole plugin starts as LotusPlugin (with the world generator), the part for old servers as LotusBridge
  sed "s/^main: .*/main: $main/" $src/plugin.yml > $tmp/classes/plugin.yml
  mkdir -p $dir/plugins
  if [[ -x $jdk/jar ]]; then ( cd $tmp/classes && $jdk/jar cf ../LotusBridge.jar . ) >/dev/null 2>&1
  else ( cd $tmp/classes && zip -qr ../LotusBridge.jar . ) >/dev/null 2>&1; fi
  [[ -s $tmp/LotusBridge.jar ]] || { note "Ping and TPS: packing the bridge plugin failed"; return 1 }
  mv -f $tmp/LotusBridge.jar $dir/plugins/LotusBridge.jar
  print -r -- $want >| $stamp
  [[ -r $tmp/javac-panel.log ]] && { mkdir -p $s/bridge-log; mv -f $tmp/javac-panel.log $s/bridge-log/javac-panel.log }
  rm -rf -- $tmp
  note "LotusBridge ready – $what"
}

[[ $(<$s/server.conf 2>/dev/null) == *type=paper* ]] && bridge

"$dir/start.command" <&3 >> $s/console.log 2>&1 &
pid=$!
print -r -- $pid >| $s/pid
lotus_os_awake_while $pid
wait $pid
code=$?
print -r -- $code >| $s/exit
rm -f $s/pid $s/wrapper
note "The server stopped (exit code $code)"
