#!/usr/bin/perl
# lotus – Mach-O tool for /ios mac: finds the programs in an iOS app and turns them into Mac Catalyst programs.
# Perl, because it comes with macOS: no Command Line Tools needed. Only the load commands change, in place.
#
#   macho.pl scan  <app folder>     one line per Mach-O file:  path ⇥ type ⇥ archs ⇥ platforms ⇥ encrypted (0|1)
#   macho.pl patch <app folder> <max minos>
#                                   every iOS slice becomes Mac Catalyst (platform 6), its versions clamped to
#                                   [13.1, max minos]; prints  patched|kept|failed ⇥ path ⇥ why – and a program that
#                                   loads Swift libraries by @rpath looks in /System/iOSSupport/usr/lib/swift too:
#                                   swift|noswift ⇥ path ⇥ why. Every program is made executable.
#   macho.pl insert <file> <dylib path>
#                                   links one more library, weakly, after all others (their numbers stay the same);
#                                   prints  inserted|present ⇥ file – exit status 2 when its header has no room
#   macho.pl deps  <file>           what it loads at its start (dylib ⇥ name) and where it looks (rpath ⇥ path)
#   macho.pl info  <file>           platform and versions of each slice, for tests
#
# Exit status: 0 fine · 1 usage or a file that could not be read · 2 some file could not be patched
use strict;
use warnings;
use File::Find ();

use constant {
  MH_MAGIC => 0xfeedface, MH_MAGIC_64 => 0xfeedfacf,
  FAT_MAGIC => 0xcafebabe, FAT_MAGIC_64 => 0xcafebabf,
  LC_SEGMENT => 0x1, LC_SEGMENT_64 => 0x19,
  LC_ENCRYPTION_INFO => 0x21, LC_ENCRYPTION_INFO_64 => 0x2c,
  LC_VERSION_MIN_MACOSX => 0x24, LC_VERSION_MIN_IPHONEOS => 0x25,
  LC_VERSION_MIN_TVOS => 0x2f, LC_VERSION_MIN_WATCHOS => 0x30,
  LC_BUILD_VERSION => 0x32, LC_RPATH => 0x8000001c,
  PLATFORM_IOS => 2, PLATFORM_MACCATALYST => 6,
  # iOS' own Swift libraries (UIKit's and the like) on a Mac – the path a Mac Catalyst build looks in
  SWIFT_SUPPORT => '/System/iOSSupport/usr/lib/swift',
};
my %TYPE = (1 => 'object', 2 => 'execute', 6 => 'dylib', 8 => 'bundle', 7 => 'dylinker', 0xa => 'dsym');
my %CPU = (7 => 'i386', 12 => 'arm', 0x1000007 => 'x86_64', 0x100000c => 'arm64', 0x200000c => 'arm64_32');
my %PLAT = (1 => 'macos', 2 => 'ios', 3 => 'tvos', 4 => 'watchos', 6 => 'maccatalyst', 7 => 'iossim',
            8 => 'tvossim', 9 => 'watchossim', 11 => 'visionos', 12 => 'visionossim');

my $cmd = shift // '';
if ($cmd eq 'scan' && @ARGV == 1) { exit scan($ARGV[0]) }
if ($cmd eq 'patch' && @ARGV == 2) { exit patch_all(@ARGV) }
if ($cmd eq 'insert' && @ARGV == 2) { exit insert(@ARGV) }
if ($cmd eq 'deps' && @ARGV == 1) { exit deps($ARGV[0]) }
if ($cmd eq 'info' && @ARGV == 1) { exit info($ARGV[0]) }
print STDERR "usage: macho.pl scan <dir> | patch <dir> <max minos> | insert <file> <dylib> | deps <file> | info <file>\n";
exit 1;

# "17.0" → 0x00110000 · "13.1.2" → 0x000d0102
sub ver { my @p = (split(/\./, shift // ''), 0, 0); return (($p[0] & 0xffff) << 16) | (($p[1] & 0xff) << 8) | ($p[2] & 0xff) }
sub vstr { my $v = shift; my $s = ($v >> 16) . '.' . (($v >> 8) & 0xff); $s .= '.' . ($v & 0xff) if $v & 0xff; return $s }

# The slices of a file: list of [offset, size], or () when it is no Mach-O
sub slices {
  my ($fh, $size) = @_;
  return () if $size < 28;
  my $head = readat($fh, 0, 8) // return ();
  my $be = unpack('N', $head);
  if ($be == FAT_MAGIC || $be == FAT_MAGIC_64) {
    my $n = unpack('N', substr($head, 4, 4));
    return () if $n == 0 || $n > 30;          # Java class files share the magic, with big counts
    my $w = $be == FAT_MAGIC_64 ? 32 : 20;
    my $tab = readat($fh, 8, $n * $w) // return ();
    my @s;
    for my $i (0 .. $n - 1) {
      my ($off, $len);
      if ($w == 20) { (undef, undef, $off, $len) = unpack('N4', substr($tab, $i * 20, 16)) }
      else { my @q = unpack('N2 N2 N2', substr($tab, $i * 32, 24)); $off = $q[2] * 2**32 + $q[3]; $len = $q[4] * 2**32 + $q[5] }
      return () if $off + $len > $size;
      push @s, [$off, $len];
    }
    return @s;
  }
  my $le = unpack('V', $head);
  return ([0, $size]) if $le == MH_MAGIC || $le == MH_MAGIC_64;
  return ();
}

sub readat {
  my ($fh, $off, $len) = @_;
  seek($fh, $off, 0) or return undef;
  my $got = read($fh, my $buf, $len);
  return (defined $got && $got == $len) ? $buf : undef;
}

# One slice → { cpu, type, ncmds, sizeofcmds, hdr, cmds (bytes), room, platforms[], encrypted }
sub slice_info {
  my ($fh, $off) = @_;
  my $h = readat($fh, $off, 32) // return undef;
  my ($magic, $cpu, undef, $type, $ncmds, $sizeofcmds) = unpack('V6', $h);
  return undef unless $magic == MH_MAGIC || $magic == MH_MAGIC_64;
  my $hdr = $magic == MH_MAGIC_64 ? 32 : 28;
  return undef if $sizeofcmds > 16 * 1024 * 1024;
  my $cmds = readat($fh, $off + $hdr, $sizeofcmds) // return undef;
  my $sub = unpack('V', substr($h, 8, 4)) & 0xff;
  my %s = (cpu => $cpu, sub => $sub, type => $type, ncmds => $ncmds, sizeofcmds => $sizeofcmds, hdr => $hdr, cmds => $cmds,
           platforms => [], encrypted => 0, is64 => $magic == MH_MAGIC_64);
  my $first = undef;      # file offset of the first section's data: the load commands may grow up to there
  my $p = 0;
  for (1 .. $ncmds) {
    last if $p + 8 > $sizeofcmds;
    my ($c, $size) = unpack('V2', substr($cmds, $p, 8));
    last if $size < 8 || $p + $size > $sizeofcmds;
    if ($c == LC_BUILD_VERSION) {
      my ($plat, $minos, $sdk) = unpack('V3', substr($cmds, $p + 8, 12));
      push @{$s{platforms}}, [$plat, $minos, $sdk, $p, 'build'];
    } elsif ($c == LC_VERSION_MIN_IPHONEOS || $c == LC_VERSION_MIN_MACOSX || $c == LC_VERSION_MIN_TVOS || $c == LC_VERSION_MIN_WATCHOS) {
      my ($v, $sdk) = unpack('V2', substr($cmds, $p + 8, 8));
      my $plat = { LC_VERSION_MIN_MACOSX() => 1, LC_VERSION_MIN_IPHONEOS() => 2, LC_VERSION_MIN_TVOS() => 3, LC_VERSION_MIN_WATCHOS() => 4 }->{$c};
      push @{$s{platforms}}, [$plat, $v, $sdk, $p, 'min'];
    } elsif ($c == LC_ENCRYPTION_INFO || $c == LC_ENCRYPTION_INFO_64) {
      my (undef, undef, $id) = unpack('V3', substr($cmds, $p + 8, 12));
      $s{encrypted} = 1 if $id;
    } elsif ($c == LC_SEGMENT_64 || $c == LC_SEGMENT) {
      my $is64 = $c == LC_SEGMENT_64;
      my $nsects = unpack('V', substr($cmds, $p + ($is64 ? 64 : 48), 4));
      my $sp = $p + ($is64 ? 72 : 56);
      for (1 .. $nsects) {
        last if $sp + ($is64 ? 80 : 68) > $p + $size;
        my $flags = unpack('V', substr($cmds, $sp + ($is64 ? 64 : 56), 4));
        my $soff = unpack('V', substr($cmds, $sp + ($is64 ? 48 : 40), 4));
        my $stype = $flags & 0xff;
        # zero-fill sections have no bytes in the file
        if ($soff && $stype != 0x1 && $stype != 0xc && $stype != 0x12) { $first = $soff if !defined $first || $soff < $first }
        $sp += $is64 ? 80 : 68;
      }
    }
    $p += $size;
  }
  $s{room} = defined $first ? $first - $hdr - $sizeofcmds : 0;
  return \%s;
}

sub machos {
  my $dir = shift;
  my @files;
  File::Find::find({ no_chdir => 1, wanted => sub {
    return if -l $_ || !-f _;
    return if (-s _) < 28;
    push @files, $_;
  } }, $dir);
  return sort @files;
}

sub scan {
  my $dir = shift;
  -d $dir or do { print STDERR "not a folder: $dir\n"; return 1 };
  for my $f (machos($dir)) {
    open(my $fh, '<:raw', $f) or next;
    my @sl = slices($fh, -s $f);
    next unless @sl;
    my (@archs, %plats, $type, $enc);
    $enc = 0;
    for my $s (@sl) {
      my $i = slice_info($fh, $s->[0]) // next;
      push @archs, arch($i);
      $type //= $TYPE{$i->{type}} // "type$i->{type}";
      $plats{$PLAT{$_->[0]} // "p$_->[0]"} = 1 for @{$i->{platforms}};
      $enc = 1 if $i->{encrypted};
    }
    close $fh;
    next unless $type;
    my $rel = substr($f, length($dir) + 1);
    print join("\t", $rel, $type, join(',', @archs), join(',', sort keys %plats) || '-', $enc), "\n";
  }
  return 0;
}

sub patch_all {
  my ($dir, $max) = @_;
  my ($min_floor, $maxv) = (ver('13.1'), ver($max));
  my $bad = 0;
  for my $f (machos($dir)) {
    my $rel = substr($f, length($dir) + 1);
    my $fh;
    open($fh, '+<:raw', $f) or do {
      # a file without write permission (read-only in the IPA): make it writable for us
      chmod(((stat $f)[2] & 07777) | 0200, $f);
      open($fh, '+<:raw', $f) or do { print "failed\t$rel\tcannot open: $!\n"; $bad = 1; next };
    };
    my @sl = slices($fh, -s $f);
    unless (@sl) { close $fh; next }
    # every program executable, as iOS installs it: some IPAs keep no file modes (ESign, zip tools on Windows), and
    # macOS starts no program that is not ("Launchd job spawn failed", 111: invalid or missing program)
    my $mode = (stat $f)[2] & 07777;
    chmod($mode | 0755, $f) if ($mode & 0755) != 0755;
    my ($changed, $why, $plat, $swift, $swiftwhy) = (0, '', 0, 0, '');
    for my $s (@sl) {
      my $i = slice_info($fh, $s->[0]);
      unless ($i) { $why = 'unreadable slice'; next }
      for my $pl (@{$i->{platforms}}) {
        my ($plat_id, $minos, $sdk, $p, $kind) = @$pl;
        next unless $plat_id == PLATFORM_IOS;
        $plat = 1;
        $minos = $min_floor if $minos < $min_floor;
        $minos = $maxv if $minos > $maxv;
        $sdk = $min_floor if $sdk < $min_floor;
        $sdk = $minos if $sdk < $minos;
        if ($kind eq 'build') {
          substr($i->{cmds}, $p + 8, 12) = pack('V3', PLATFORM_MACCATALYST, $minos, $sdk);
        } else {
          # LC_VERSION_MIN_IPHONEOS (16 bytes) → LC_BUILD_VERSION (24 bytes): needs 8 free bytes after the commands
          if ($i->{room} < 8) { $why = 'no room for the new load command'; next }
          my $new = pack('V6', LC_BUILD_VERSION, 24, PLATFORM_MACCATALYST, $minos, $sdk, 0);
          substr($i->{cmds}, $p, 16) = $new;
          $i->{sizeofcmds} += 8;
          $i->{room} -= 8;
        }
        $i->{dirty} = 1;
      }
      # Swift libraries by @rpath: iOS has them all in /usr/lib/swift, a Mac those of iOS' own frameworks (UIKit …)
      # in /System/iOSSupport/usr/lib/swift – a fixed path dyld finds there by itself, @rpath only with that run path.
      # It comes after the program's own run paths, so nothing it brings along is passed over.
      if (swift_by_rpath($i)) {
        my $rp = rpath_cmd(SWIFT_SUPPORT, $i->{is64});
        my $at = $s->[0] + $i->{hdr} + $i->{sizeofcmds};
        my $free = $i->{room} >= length($rp) ? readat($fh, $at, length $rp) : undef;
        if (defined $free && $free !~ /[^\0]/) {
          $i->{cmds} .= $rp;
          $i->{ncmds}++;
          $i->{sizeofcmds} += length $rp;
          $i->{room} -= length $rp;
          $i->{dirty} = $swift = 1;
        } elsif (arch($i) =~ /^arm64e?$/) {
          $swiftwhy = 'no room for one more run path';
        }
      }
      next unless $i->{dirty};
      # header: ncmds and sizeofcmds, then the commands
      seek($fh, $s->[0] + 16, 0) or do { $why = "seek: $!"; next };
      print {$fh} pack('V2', $i->{ncmds}, $i->{sizeofcmds});
      seek($fh, $s->[0] + $i->{hdr}, 0) or do { $why = "seek: $!"; next };
      print {$fh} $i->{cmds};
      $changed = 1;
    }
    close($fh) or do { $why ||= "write: $!" };
    if ($why) { print "failed\t$rel\t$why\n"; $bad = 1 }
    elsif ($changed && $plat) { print "patched\t$rel\t\n" }
    else { print "kept\t$rel\t\n" }
    print "swift\t$rel\t\n" if $swift && !$why;
    print "noswift\t$rel\t$swiftwhy\n" if $swiftwhy && !$swift;
  }
  return $bad ? 2 : 0;
}

# LC_RPATH <path>, padded as the slice's load commands are
sub rpath_cmd {
  my ($path, $is64) = @_;
  my $align = $is64 ? 8 : 4;
  my $size = 12 + length($path) + 1;
  $size += $align - $size % $align if $size % $align;
  return pack('V3', LC_RPATH, $size, 12) . $path . ("\0" x ($size - 12 - length $path));
}

# The run paths of a slice, in order
sub rpaths {
  my $i = shift;
  my ($p, @paths) = (0);
  for (1 .. $i->{ncmds}) {
    last if $p + 8 > $i->{sizeofcmds};
    my ($c, $size) = unpack('V2', substr($i->{cmds}, $p, 8));
    last if $size < 8 || $p + $size > $i->{sizeofcmds};
    if ($c == LC_RPATH) {
      my $off = unpack('V', substr($i->{cmds}, $p + 8, 4));
      push @paths, unpack('Z*', substr($i->{cmds}, $p + $off, $size - $off)) if $off < $size;
    }
    $p += $size;
  }
  return @paths;
}

# Does it load a Swift library by @rpath, without looking in iOSSupport yet?
sub swift_by_rpath {
  my $i = shift;
  return 0 unless grep { $_->[1] =~ m{^\@rpath/libswift[^/]*\.dylib$} } dylibs($i);
  return !grep { $_ eq SWIFT_SUPPORT } rpaths($i);
}

sub arch {
  my $i = shift;
  my $n = $CPU{$i->{cpu}} // sprintf('cpu%x', $i->{cpu});
  $n .= 'e' if $n eq 'arm64' && $i->{sub} == 2;
  return $n;
}

# LC_LOAD_WEAK_DYLIB <lib> at the end of the load commands of every slice: the libraries before it keep their
# numbers (binds refer to them by number), and the app still starts when the file is missing. Nothing is written
# unless every slice a Mac with Apple silicon runs (arm64, arm64e) has the room; other slices without it are left out.
sub insert {
  my ($f, $lib) = @_;
  open(my $fh, '+<:raw', $f) or do { print STDERR "cannot open $f: $!\n"; return 1 };
  my @sl = slices($fh, -s $f);
  @sl or do { print STDERR "not a Mach-O file: $f\n"; return 1 };
  my @todo;
  for my $s (@sl) {
    my $i = slice_info($fh, $s->[0]) // do { print STDERR "unreadable slice in $f\n"; return 2 };
    next if grep { $_->[1] eq $lib } dylibs($i);
    my $align = $i->{is64} ? 8 : 4;
    my $size = 24 + length($lib) + 1;
    $size += $align - $size % $align if $size % $align;
    my $at = $s->[0] + $i->{hdr} + $i->{sizeofcmds};
    my $free = $i->{room} >= $size ? readat($fh, $at, $size) : undef;
    if (!defined $free || $free =~ /[^\0]/) {
      next unless arch($i) =~ /^arm64e?$/;
      print STDERR defined $free ? "the space after the load commands is in use in $f\n" : "no room for one more load command in $f\n";
      return 2;
    }
    push @todo, [$s->[0], $i, $at, $size];
  }
  for my $t (@todo) {
    my ($off, $i, $at, $size) = @$t;
    seek($fh, $at, 0) or return 2;
    print {$fh} pack('V6', 0x80000018, $size, 24, 2, 0x10000, 0x10000), $lib, "\0" x ($size - 24 - length($lib));
    seek($fh, $off + 16, 0) or return 2;
    print {$fh} pack('V2', $i->{ncmds} + 1, $i->{sizeofcmds} + $size);
  }
  close($fh) or do { print STDERR "cannot write $f: $!\n"; return 2 };
  print((@todo ? 'inserted' : 'present'), "\t$f\n");
  return 0;
}

# The libraries a slice links: [load command, name] – LC_LOAD_DYLIB, weak, reexported, lazy, upward
sub dylibs {
  my $i = shift;
  my ($p, @names) = (0);
  for (1 .. $i->{ncmds}) {
    last if $p + 8 > $i->{sizeofcmds};
    my ($c, $size) = unpack('V2', substr($i->{cmds}, $p, 8));
    last if $size < 8 || $p + $size > $i->{sizeofcmds};
    if ($c == 0xc || $c == 0x80000018 || $c == 0x8000001f || $c == 0x80000023 || $c == 0x20) {
      my $off = unpack('V', substr($i->{cmds}, $p + 8, 4));
      push @names, [$c, unpack('Z*', substr($i->{cmds}, $p + $off, $size - $off))] if $off < $size;
    }
    $p += $size;
  }
  return @names;
}

# What the arm64 slice (or the first one) loads at its start – not the weak ones – and its run paths
sub deps {
  my $f = shift;
  open(my $fh, '<:raw', $f) or do { print STDERR "cannot open $f: $!\n"; return 1 };
  my @sl = slices($fh, -s $f);
  @sl or do { print STDERR "not a Mach-O file: $f\n"; return 1 };
  my @info = grep { defined } map { slice_info($fh, $_->[0]) } @sl;
  my ($i) = (grep({ arch($_) eq 'arm64' } @info), @info);
  $i or return 1;
  for my $d (dylibs($i)) { print "dylib\t$d->[1]\n" if $d->[0] != 0x80000018 }
  print "rpath\t$_\n" for rpaths($i);
  return 0;
}

sub info {
  my $f = shift;
  open(my $fh, '<:raw', $f) or do { print STDERR "cannot open $f: $!\n"; return 1 };
  my @sl = slices($fh, -s $f);
  @sl or do { print STDERR "not a Mach-O file: $f\n"; return 1 };
  for my $s (@sl) {
    my $i = slice_info($fh, $s->[0]) // next;
    for my $pl (@{$i->{platforms}}) {
      print join("\t", arch($i), $PLAT{$pl->[0]} // $pl->[0], vstr($pl->[1]), vstr($pl->[2]), $pl->[4], $i->{room}), "\n";
    }
  }
  return 0;
}
