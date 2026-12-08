# /ipa and /ios mac: an iPhone app (an IPA) becomes a Mac app. A tiny iPhone app is built here – a Mac Catalyst build
# marked as an iPhone build, with a framework, a widget, a Watch app and a provisioning profile, as Xcode would pack it –
# and goes through Lotus: converted, signed, run. An encrypted app (looked up in the App Store, played here), a
# Simulator build and what is no IPA are refused;
# then resign (a tweak added), list (a broken signature renewed by itself), the crash explanation and remove.
onlyon macos "iPhone apps run only on Macs" || return 0
if [[ $(sysctl -n hw.optional.arm64 2>/dev/null) != 1 ]]; then print -r -- "  · skipped: iPhone apps need Apple silicon"; return 0; fi
if ! xcrun --find clang >/dev/null 2>&1; then print -r -- "  · skipped: no Command Line Tools to build the test app"; return 0; fi
export HOME=${HOME:a}                  # (the test home may come with a //)
source $LOTUS_ROOT/lib/core.zsh
source $LOTUS_ROOT/lib/ui.zsh
source $LOTUS_ROOT/lib/fuzzy.zsh
lotus_load
source $LOTUS_ROOT/lib/cmd/ios.zsh
source $LOTUS_ROOT/lib/ios/mac.zsh
ui_has_tty() { false }                 # never ask (the tests may run in a terminal)
export LOTUS_IOS_NOREGISTER=1          # Launchpad and Spotlight never hear of the test apps
IOSM_ROOTS=($HOME/Applications)        # and the real /Applications is never looked at
plain() { sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g' }
macho=$LOTUS_ROOT/lib/ios/macho.pl

# ── the iPhone app ──
# a Mac Catalyst build → an iPhone build (platform 2) or a Simulator build (7)
setplat() {   # <file> <platform>
  perl -e 'my ($f, $plat) = @ARGV; open(my $fh, "+<:raw", $f) or die "$f: $!"; read($fh, my $h, 32);
    my (undef, undef, undef, undef, $n, $size) = unpack("V6", $h); read($fh, my $c, $size); my $p = 0;
    for (1 .. $n) { my ($cmd, $cs) = unpack("V2", substr($c, $p, 8)); substr($c, $p + 8, 4) = pack("V", $plat) if $cmd == 0x32; $p += $cs }
    seek($fh, 32, 0); print {$fh} $c; close $fh' $1 $2
}
plist() {   # <file> <key=value>… – a property list of strings
  local kv
  { print -r -- '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>'
    for kv in "${@[2,-1]}"; do print -r -- "<key>${kv%%=*}</key><string>${kv#*=}</string>"; done
    print -r -- '</dict></plist>' } >| $1
}
b=$HOME/build
app=$b/Payload/Tiny.app
zf_mkdir -p $app/Frameworks/Kit.framework $app/PlugIns/Widget.appex $app/Watch/TinyWatch.app
print -r -- 'int kit(void) { return 42; }' >| $b/kit.c
print -r -- $'#include <stdio.h>\nint kit(void);\nint main(void) { printf("tiny %d\\n", kit()); return 0; }' >| $b/main.c
print -r -- 'int main(void) { return 0; }' >| $b/widget.c
print -r -- 'int tweak(void) { return 7; }' >| $b/tweak.c
cc=(xcrun clang -target arm64-apple-ios14.0-macabi)
# (an iPhone build has room after its load commands: the linker starts its code a page further – a Mac Catalyst build
# of a small program has none, unless asked for)
$cc -dynamiclib -o $app/Frameworks/Kit.framework/Kit $b/kit.c -install_name @rpath/Kit.framework/Kit
$cc -o $b/Tiny $b/main.c $app/Frameworks/Kit.framework/Kit -Wl,-rpath,@executable_path/Frameworks -Wl,-headerpad,0x1000
$cc -o $b/TinyTight $b/main.c $app/Frameworks/Kit.framework/Kit -Wl,-rpath,@executable_path/Frameworks
$cc -dynamiclib -o $b/KitRoomy $b/kit.c -install_name @rpath/Kit.framework/Kit -Wl,-headerpad,0x400
$cc -o $app/PlugIns/Widget.appex/Widget $b/widget.c
$cc -dynamiclib -o $b/tweak.dylib $b/tweak.c -install_name @executable_path/Frameworks/tweak.dylib
for f in $b/Tiny $b/TinyTight $b/KitRoomy $app/Frameworks/Kit.framework/Kit $app/PlugIns/Widget.appex/Widget $b/tweak.dylib; do
  setplat $f 2
done
# signed by a team, as a developer's IPA is (the team stays known to the app, the entitlements do not)
plist $b/ent.plist application-identifier=ABCDE12345.com.lotus.test.tiny com.apple.developer.team-identifier=ABCDE12345
codesign -f -s - --entitlements $b/ent.plist $b/Tiny >/dev/null 2>&1
zf_mv $b/Tiny $app/Tiny
plist $app/Info.plist CFBundleExecutable=Tiny CFBundleIdentifier=com.lotus.test.tiny CFBundleDisplayName='Tiny Test' \
  CFBundleName=Tiny CFBundleShortVersionString=1.2 CFBundleVersion=5 MinimumOSVersion=99.0 NSCameraUsageDescription=x
plutil -insert UIDeviceFamily -json '[1,2]' $app/Info.plist
plutil -insert UIRequiredDeviceCapabilities -json '["arm64","telephony"]' $app/Info.plist
plist $app/Frameworks/Kit.framework/Info.plist CFBundleExecutable=Kit CFBundleIdentifier=com.lotus.test.kit
plist $app/PlugIns/Widget.appex/Info.plist CFBundleExecutable=Widget CFBundleIdentifier=com.lotus.test.tiny.widget
plist $app/Watch/TinyWatch.app/Info.plist CFBundleIdentifier=com.lotus.test.tiny.watch
print -r -- profile >| $app/embedded.mobileprovision
print -r -- data >| $app/data.txt
( cd $b && zip -qry $b/Tiny.ipa Payload )
check "the test app is an iPhone app" eval '[[ $(perl $macho scan $app) == *$'"'"'Tiny\texecute\tarm64\tios\t0'"'"'* ]]'

# ── converted ──
out=$( { ios_mac_convert $b/Tiny.ipa --to $HOME/Apps; print -r -- "status=$?" } 2>&1 | plain)
a="$HOME/Apps/Tiny Test.app"
check_has "converted" "$out" "status=0"
check_has "its name, version and devices first" "$out" "Tiny Test 1.2 (5) · com.lotus.test.tiny · iPhone & iPad"
check_has "its programs looked at" "$out" "3 programs for iPhone and iPad, none encrypted"
check_has "what a Mac cannot run is taken out" "$out" "Taken out, a Mac cannot run it: the Watch app, 1 extension (widgets, share sheet …), the provisioning profile"
check_has "the programs switched" "$out" "2 programs switched from iOS to Mac Catalyst"
check_has "the support library" "$out" "Keychain and App Groups: kept in the app's own container"
check_has "signed here" "$out" "Signed ad hoc on this Mac – no Apple ID, nothing runs out"
check_has "where its data is" "$out" "~/Library/Containers/com.lotus.test.tiny"
check "the app is there, named as on the iPhone" test -d $a
scan=$(perl $macho scan $a)
check_has "its program is a Mac Catalyst program" "$scan" $'Tiny\texecute\tarm64\tmaccatalyst\t0'
check_has "its framework too" "$scan" $'Frameworks/Kit.framework/Kit\tdylib\tarm64\tmaccatalyst\t0'
check_has "Lotus' support library is in it" "$scan" $'Frameworks/LotusSupport.dylib\tdylib\tarm64\tmaccatalyst\t0'
check_has "and linked into the program" "$(otool -L $a/Tiny 2>&1)" "@executable_path/Frameworks/LotusSupport.dylib"
check "the signature checks out" codesign --verify --deep --strict $a
ent=$(codesign -d --entitlements - --xml $a 2>/dev/null)
check_has "the App Sandbox" "$ent" "com.apple.security.app-sandbox"
check_has "the camera, which its Info.plist asks for" "$ent" "com.apple.security.device.camera"
check "no entitlement an Apple ID would have to allow" eval '[[ $ent != *application-identifier* && $ent != *team-identifier* ]]'
check "no widget, Watch app or profile" eval '[[ ! -e $a/PlugIns && ! -e $a/Watch && ! -e $a/embedded.mobileprovision ]]'
_iosm_catalyst
check_eq "MinimumOSVersion: what this macOS runs" "$(_iosm_pl $a/Info.plist MinimumOSVersion)" $REPLY
check_eq "no device requirements" "$(_iosm_pl $a/Info.plist UIRequiredDeviceCapabilities)" ""
check_eq "the sandbox is noted (for resign)" "$(_iosm_pl $a/Info.plist LotusIPA:Sandbox)" true
check_eq "the team is kept for the Keychain" "$(_iosm_pl $a/Info.plist LotusTeamIdentifier)" ABCDE12345
check_has "an app outside the Applications folders is noted" "$(<$IOSM_REG)" "$a"$'\t'"com.lotus.test.tiny"
check "the work folder is gone" eval '[[ -z $(print -l $LOTUS_CACHE/ios-mac/work-*(N)) ]]'

# no room in the program for one more library: Lotus' library goes in through the app's own framework
t=$HOME/tight/Payload/Tiny.app
zf_mkdir -p ${t:h}; ditto $app $t
cp $b/TinyTight $t/Tiny; cp $b/KitRoomy $t/Frameworks/Kit.framework/Kit
out=$(ios_mac_convert $t --to $HOME/Tight 2>&1 | plain)
check_has "no room in the program: still with the support library" "$out" "Keychain and App Groups: kept in the app's own container"
check_has "no room in the program: linked through its framework" "$(otool -L "$HOME/Tight/Tiny Test.app/Frameworks/Kit.framework/Kit" 2>&1)" "@executable_path/Frameworks/LotusSupport.dylib"
check "no room in the program: signed" codesign --verify --deep --strict "$HOME/Tight/Tiny Test.app"
# no room anywhere: without it, and said so – the app is converted all the same
cp $app/Frameworks/Kit.framework/Kit $t/Frameworks/Kit.framework/Kit
out=$( { ios_mac_convert $t --to $HOME/NoRoom; print -r -- "status=$?" } 2>&1 | plain)
check_has "no room anywhere: converted all the same" "$out" "status=0"
check_has "no room anywhere: said so" "$out" "the app's programs have no room for one more library"
check "no room anywhere: no library left in the app" test ! -e "$HOME/NoRoom/Tiny Test.app/Frameworks/LotusSupport.dylib"
check "no room anywhere: signed" codesign --verify --deep --strict "$HOME/NoRoom/Tiny Test.app"
check "no room anywhere: resign works too" eval 'ios_mac_resign "$HOME/NoRoom/Tiny Test.app" >/dev/null 2>&1'

# without the sandbox it runs right here: the frameworks load from the app, as on the iPhone
ios_mac_convert $b/Tiny.ipa --to $HOME/Plain --no-sandbox >/dev/null 2>&1
check_eq "it runs on this Mac" "$("$HOME/Plain/Tiny Test.app/Tiny" 2>&1)" "tiny 42"
check "without the sandbox: no sandbox entitlement" eval '[[ $(codesign -d --entitlements - --xml "$HOME/Plain/Tiny Test.app" 2>/dev/null) != *app-sandbox* ]]'

# an IPA that keeps no file modes (as ESign makes them): its programs become executable, as iOS makes them – macOS
# starts no program that is not ("Launchd job spawn failed") – and a name with a space at its end loses it
m=$HOME/esign/Payload/Tiny.app
zf_mkdir -p ${m:h}; ditto $app $m
chmod 644 $m/Tiny $m/Frameworks/Kit.framework/Kit
plutil -replace CFBundleDisplayName -string 'Tiny Modes ' $m/Info.plist
( cd $HOME/esign && zip -qry $HOME/esign/Modes.ipa Payload )
check "the IPA keeps no execute bit" eval '[[ $(unzip -Z $HOME/esign/Modes.ipa Payload/Tiny.app/Tiny) == -rw-r--r--* ]]'
out=$( { ios_mac_convert $HOME/esign/Modes.ipa --to $HOME/Modes --no-sandbox; print -r -- "status=$?" } 2>&1 | plain)
check_has "no file modes: converted" "$out" "status=0"
check "no space at the end of its name" test -d "$HOME/Modes/Tiny Modes.app"
check "its program is executable" test -x "$HOME/Modes/Tiny Modes.app/Tiny"
check "its framework's program too" test -x "$HOME/Modes/Tiny Modes.app/Frameworks/Kit.framework/Kit"
check_eq "and it runs" "$("$HOME/Modes/Tiny Modes.app/Tiny" 2>&1)" "tiny 42"
# the copy Lotus 3.6.0 made under the name with the space is replaced, not kept next to the new one
zf_mv "$HOME/Modes/Tiny Modes.app" "$HOME/Modes/Tiny Modes .app"
chmod 644 "$HOME/Modes/Tiny Modes .app/Tiny"
out=$( { ios_mac_convert $HOME/esign/Modes.ipa --to $HOME/Modes --no-sandbox; print -r -- "status=$?" } 2>&1 | plain)
check_has "the older copy under another name: asked first" "$out" "is in ~/Modes already. Replace it with 1.2? Its data stays."
check_has "… and replaced" "$out" "status=0"
check "only the new one is left" eval '[[ -d "$HOME/Modes/Tiny Modes.app" && ! -e "$HOME/Modes/Tiny Modes .app" && $(print -l $HOME/Modes/*(N) | wc -l) -eq 1 ]]'
# an app converted by 3.6.0 without the execute bit: resign makes it executable too
zf_mv "$HOME/Modes/Tiny Modes.app" "$HOME/Modes/Old.app"
chmod 644 "$HOME/Modes/Old.app/Tiny"
ios_mac_resign "$HOME/Modes/Old.app" >/dev/null 2>&1
check "resign: its program executable again" test -x "$HOME/Modes/Old.app/Tiny"
check "resign: signed" codesign --verify --deep --strict "$HOME/Modes/Old.app"

# a program that loads one of iOS' own Swift libraries by @rpath (libswiftUIKit – Swift code that uses UIKit, like the
# tweak in a game that closed at once): a Mac has it in /System/iOSSupport/usr/lib/swift, where no iOS program looks
s=$HOME/swifty/Payload/Swifty.app
zf_mkdir -p $s
print -r -- 'int uikit_stub(void) { return 0; }' >| $b/uikitstub.c
print -r -- $'#include <stdio.h>\nint main(void) { puts("swifty"); return 0; }' >| $b/swifty.c
$cc -dynamiclib -o $b/libswiftUIKit.dylib $b/uikitstub.c -install_name @rpath/libswiftUIKit.dylib
$cc -o $s/Swifty $b/swifty.c $b/libswiftUIKit.dylib -Wl,-rpath,/usr/lib/swift -Wl,-headerpad,0x1000
# (started unchanged as a Mac Catalyst program it ends with "Library not loaded: @rpath/libswiftUIKit.dylib" – not
# tried here: that would leave a crash report on the Mac each time)
check "unchanged it looks only where iOS has them" eval '[[ $(perl $macho deps $s/Swifty) == *$'"'"'rpath\t/usr/lib/swift'"'"'* && $(perl $macho deps $s/Swifty) != *iOSSupport* ]]'
setplat $s/Swifty 2
plist $s/Info.plist CFBundleExecutable=Swifty CFBundleIdentifier=com.lotus.test.swifty CFBundleName=Swifty CFBundleShortVersionString=1.0
( cd $HOME/swifty && zip -qry $HOME/swifty/Swifty.ipa Payload )
ios_mac_convert $HOME/swifty/Swifty.ipa --to $HOME/Swifty --no-sandbox >/dev/null 2>&1
check_has "converted: it looks where a Mac has iOS' Swift libraries" "$(perl $macho deps $HOME/Swifty/Swifty.app/Swifty)" $'rpath\t/System/iOSSupport/usr/lib/swift'
check_eq "converted: it starts" "$($HOME/Swifty/Swifty.app/Swifty 2>&1)" "swifty"
ios_mac_resign $HOME/Swifty/Swifty.app >/dev/null 2>&1
check_eq "resign: that path once, not twice" "$(perl $macho deps $HOME/Swifty/Swifty.app/Swifty | grep -c iOSSupport)" 1
check_eq "resign: it still starts" "$($HOME/Swifty/Swifty.app/Swifty 2>&1)" "swifty"

# again: the older version is replaced (no keyboard: the answer is yes), its name stays
out=$( { ios_mac_convert $b/Tiny.ipa --to $HOME/Apps; print -r -- "status=$?" } 2>&1 | plain)
check_has "again: replaced" "$out" "status=0"
check_has "again: asked first" "$out" "Tiny Test 1.2 is in ~/Apps already. Replace it with 1.2? Its data stays."
check_eq "again: still one app" "$(print -l $HOME/Apps/*(N) | wc -l | tr -d ' ')" 1
# a name another app has: "(iOS)" is added; --name gives another one
zf_mkdir -p "$HOME/Taken/Tiny Test.app/Contents"
plist "$HOME/Taken/Tiny Test.app/Contents/Info.plist" CFBundleIdentifier=com.example.mac
ios_mac_convert $b/Tiny.ipa --to $HOME/Taken >/dev/null 2>&1
check "a name that is taken: (iOS) added" test -d "$HOME/Taken/Tiny Test (iOS).app"
check "the other app is left alone" eval '[[ $(_iosm_pl "$HOME/Taken/Tiny Test.app/Contents/Info.plist" CFBundleIdentifier) == com.example.mac ]]'
plutil -replace CFBundleIdentifier -string com.lotus.test.other "$HOME/Taken/Tiny Test (iOS).app/Info.plist"
out=$( { ios_mac_convert $b/Tiny.ipa --to $HOME/Taken -y; print -r -- "status=$?" } 2>&1 | plain)
check_has "both names taken by other apps: refused" "$out" "Tiny Test.app and Tiny Test (iOS).app are taken"
check_eq "both names taken: another app of Lotus is not replaced either" \
  "$(_iosm_pl "$HOME/Taken/Tiny Test (iOS).app/Info.plist" CFBundleIdentifier)" com.lotus.test.other
ios_mac_convert $b/Tiny.ipa --to $HOME/Named --name 'My Tiny' >/dev/null 2>&1
check "--name" test -d "$HOME/Named/My Tiny.app"

# an app Sideloadly installed (Wrapper/Tiny.app): converted from there, the original stays as it was
zf_mkdir -p $HOME/Applications/Tiny.app/Wrapper
ditto $app $HOME/Applications/Tiny.app/Wrapper/Tiny.app
out=$(ios_mac_convert $HOME/Applications/Tiny.app --to $HOME/FromWrapper 2>&1 | plain)
check "from Sideloadly's copy" test -d "$HOME/FromWrapper/Tiny Test.app"
check_has "the original stays an iPhone app" "$(perl $macho scan $HOME/Applications/Tiny.app/Wrapper/Tiny.app)" $'Tiny\texecute\tarm64\tios\t0'
check_has "and its 7 days are pointed out" "$out" "is the copy from Sideloadly: its Apple ID signature runs out every 7 days"

# ── refused ──
# encrypted, as the App Store delivers apps: a header with LC_BUILD_VERSION (iOS) and LC_ENCRYPTION_INFO_64 (cryptid 1)
e=$HOME/enc/Payload/Locked.app
zf_mkdir -p $e
perl -e 'print pack("V8", 0xfeedfacf, 0x0100000c, 0, 2, 2, 48, 0, 0), pack("V6", 0x32, 24, 2, 0xe0000, 0xe0000, 0),
  pack("V6", 0x2c, 24, 0x4000, 0x1000, 1, 0), "\0" x 4096' >| $e/Locked
plist $e/Info.plist CFBundleExecutable=Locked CFBundleIdentifier=com.lotus.test.locked CFBundleName=Locked
( cd $HOME/enc && zip -qry $HOME/enc/Locked.ipa Payload )
# for an encrypted app Lotus looks in the App Store of the Mac's region (en_US@rg=chzzzz: English, region Switzerland)
defaults() { if [[ $* == 'read -g AppleLocale' ]]; then print -r -- $region; else command defaults "$@"; fi }
for region want in en_US@rg=chzzzz ch de_CH ch de_DE@currency=EUR de en us; do
  _iosm_country; check_eq "the App Store's country for $region: $want" "$REPLY" $want
done
region=de_CH
# Apple's lookup and the App Store are played here: nothing goes out, nothing opens
_iosm_lookup() { print -r -- "$1 $2" >>| $HOME/asked; [[ -r $HOME/answer ]] && print -r -- "$(<$HOME/answer)" }
lotus_os_open() { print -r -- $1 >>| $HOME/opened }
print -r -- '{"resultCount":1,"results":[{"trackId":123456789,"trackName":"Locked Game","sellerName":"Lotus Test",
  "bundleId":"com.lotus.test.locked"}]}' >| $HOME/answer
out=$( { ios_mac_convert $HOME/enc/Locked.ipa --to $HOME/Refused; print -r -- "status=$?" } 2>&1 | plain)
check_has "encrypted: refused" "$out" "status=1"
check_has "encrypted: says why" "$out" "Locked is encrypted"
check_has "encrypted: Lotus does not decrypt" "$out" "Lotus does not decrypt apps"
check "encrypted: nothing is left behind" eval '[[ -z $(print -l $HOME/Refused/*(N)) ]]'
check_eq "encrypted: Apple is asked for its bundle ID, in the Mac's country" "$(<$HOME/asked)" "com.lotus.test.locked ch"
check_has "encrypted: found in the App Store" "$out" "Locked Game by Lotus Test is in the App Store"
check_has "encrypted: a Mac installs many iPhone apps from there" "$out" "installs many iPhone and iPad apps from there"
check_has "encrypted: its page" "$out" "https://apps.apple.com/ch/app/id123456789"
check "encrypted: without a keyboard nothing opens" test ! -e $HOME/opened
# with a keyboard: asked, and its page opens in the App Store – not with -y
asking() { _iosm_can_ask() { (( ! IOSM_OPT[yes] )) }; ui_confirm() { print -r -- "asked: $1"; return 0 }; ios_mac_convert "$@" }
out=$(asking $HOME/enc/Locked.ipa --to $HOME/Refused 2>&1 | plain)
check_has "encrypted: asked whether to open its page" "$out" "asked: Open its page in the App Store?"
check_eq "encrypted: the page opens in the App Store" "$(<$HOME/opened)" "macappstore://apps.apple.com/ch/app/id123456789"
rm -f $HOME/opened
( asking $HOME/enc/Locked.ipa --to $HOME/Refused -y ) >/dev/null 2>&1
check "encrypted: with -y nothing opens" test ! -e $HOME/opened
# Apple does not know the app – or is not reached
print -r -- '{"resultCount":0,"results":[]}' >| $HOME/answer
out=$(ios_mac_convert $HOME/enc/Locked.ipa --to $HOME/Refused 2>&1 | plain)
check_has "encrypted, not in the App Store: said so" "$out" "The App Store (CH) does not have it"
rm -f $HOME/answer
out=$(ios_mac_convert $HOME/enc/Locked.ipa --to $HOME/Refused 2>&1 | plain)
check_has "encrypted, Apple not reached: where to look" "$out" "has it under iPhone & iPad Apps"
unfunction defaults
# a Simulator build
s=$HOME/sim/Payload/Tiny.app
zf_mkdir -p ${s:h}; ditto $app $s; setplat $s/Tiny 7
out=$( { ios_mac_convert $s --to $HOME/Refused; print -r -- "status=$?" } 2>&1 | plain)
check_has "a Simulator build: refused" "$out" "built for the iOS Simulator"
# what is no IPA
print -r -- "no zip" >| $HOME/fake.ipa
check_has "a file that is no zip" "$(ios_mac_convert $HOME/fake.ipa --to $HOME/Refused 2>&1 | plain)" "It is not an IPA (an IPA is a zip file)."
check_has "a path that is not there" "$(ios_mac_convert $HOME/nothing.ipa 2>&1 | plain)" "Not found"
check_has "a Mac app" "$(ios_mac_convert "$HOME/Taken/Tiny Test.app" 2>&1 | plain)" "It is a Mac app already"
check_has "an app Lotus converted" "$(ios_mac_convert $a 2>&1 | plain)" "Lotus converted it already – /ipa resign signs it again"
check_has "an option it does not know" "$(ios_mac_convert --fast $b/Tiny.ipa 2>&1 | plain)" "Unknown option: --fast"

# ── resign: a tweak added to the app is converted and signed with it ──
cp $b/tweak.dylib $a/Frameworks/tweak.dylib
check "a file added: the signature is broken" eval '! codesign --verify --deep --strict $a 2>/dev/null'
out=$( { ios_mac_resign $a; print -r -- "status=$?" } 2>&1 | plain)
check_has "resign" "$out" "status=0"
check_has "resign: the tweak is a Mac Catalyst program now" "$(perl $macho scan $a)" $'Frameworks/tweak.dylib\tdylib\tarm64\tmaccatalyst\t0'
check "resign: the signature checks out" codesign --verify --deep --strict $a
check_has "resign: the sandbox stays" "$(codesign -d --entitlements - --xml $a 2>/dev/null)" "com.apple.security.app-sandbox"

# ── list: a broken signature is renewed on the spot ──
print -rn -- x >> $a/data.txt
out=$(ios_mac_list 2>&1 | plain)
check_has "list: the app" "$out" "Tiny Test"
check_has "list: signed again by itself" "$out" "signed again just now"
check "list: the signature checks out again" codesign --verify --deep --strict $a
check_has "list: the next time it is just signed" "$(ios_mac_list 2>&1 | plain)" "✓ signed"

# ── a crash at the start, explained from the crash report ──
r=$HOME/Library/Logs/DiagnosticReports
zf_mkdir -p $r
report() {   # <file> <reason>
  print -r -- '{"app_name":"Tiny","bug_type":"309","name":"Tiny"}' >| $1
  print -r -- '{"procName":"Tiny","exception":{"type":"EXC_CRASH"},"termination":{"namespace":"DYLD","indicator":"Library missing",
"details":["(terminated at launch; ignore backtrace)"],"reasons":["'$2'","Referenced from: <X> /Applications/Tiny Test.app/Tiny"]}}' >> $1
}
report $r/Tiny-2026-12-07-120000.ips "Library not loaded: /System/Library/Frameworks/ARKit.framework/ARKit"
_iosm_crash Tiny $(( EPOCHSECONDS - 5 )) "Tiny Test"
check_eq "a crash: the reason" "$IOSM_CRASH" "Library not loaded: /System/Library/Frameworks/ARKit.framework/ARKit"
check_has "a crash: a part of iOS a Mac does not have" "$IOSM_HINT" "It needs ARKit.framework, a part of iOS that macOS does not have"
report $r/Tiny-2026-12-07-120001.ips "Library not loaded: @rpath/Kit.framework/Kit"
_iosm_crash Tiny $(( EPOCHSECONDS - 5 )) "Tiny Test"
check_has "a crash: a part of the app missing" "$IOSM_HINT" "A part of the app is missing: Kit.framework"
touch -t 202001010000 $r/Tiny-*.ips
check "a crash report from before is not this start" eval '! _iosm_crash Tiny $(( EPOCHSECONDS - 5 )) "Tiny Test"'

# ── which Mac Catalyst a macOS runs ──
for mac want in 11.0 14.0 15.4 18.4 26.1 26.1 27.2 27.2; do
  IOSM_MACOS=$mac _iosm_catalyst
  check_eq "macOS $mac runs iPhone apps up to iOS $want" $REPLY $want
done

# ── remove: to the Trash (here: deleted), the note goes too ──
ui_confirm() { true }
lotus_os_trash() { rm -rf -- "$@" }
out=$(ios_mac_remove "$HOME/Named/My Tiny.app" 2>&1 | plain)
check_has "remove" "$out" "My Tiny is in the Trash"
check "remove: gone" test ! -e "$HOME/Named/My Tiny.app"
check "remove: the note too" eval '[[ $(<$IOSM_REG) != *"My Tiny.app"* ]]'
check_has "remove: only apps Lotus converted" "$(ios_mac_remove "$HOME/Taken/Tiny Test.app" 2>&1 | plain)" "Lotus did not convert Tiny Test.app"

# ── the command: /ipa and /ios mac reach it ──
check_has "lotus ipa help" "$($LOTUS_ROOT/bin/lotus ipa help 2>&1 | plain)" "/ipa resign [app|all]"
check_has "lotus ios mac help" "$($LOTUS_ROOT/bin/lotus ios mac help 2>&1 | plain)" "iPhone app → Mac app"
# /ipa alone in a terminal: the drop window – a path typed (or dropped) there is converted, with the progress bar
out=$(print -r -- "$b/Tiny.ipa --to $HOME/Dropped -y" | tpty $LOTUS_ROOT/bin/lotus ipa 2>&1 | plain)
check_has "/ipa alone: the drop window" "$out" "Drop an IPA here"
check_has "/ipa alone: unpacked with a progress bar" "$out" "Unpacking [■■■■■■■■■■■■■■■■■■■■■■■■] 100%"
check "/ipa alone: what was dropped is converted" test -d "$HOME/Dropped/Tiny Test.app"
# /convert with an IPA goes straight to it
$LOTUS_ROOT/bin/lotus convert $b/Tiny.ipa --to $HOME/ViaConvert -y >/dev/null 2>&1
check "/convert <file.ipa>: converted" test -d "$HOME/ViaConvert/Tiny Test.app"
