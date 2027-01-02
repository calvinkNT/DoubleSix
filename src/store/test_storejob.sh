#!/bin/bash
# test_storejob.sh FOLDER: storejob on this Mac, on a made-up service file
set -euo pipefail; R=$1/root; mkdir -p "$R/System/Library/LaunchDaemons" "$R/Library"; J=$R/System/Library/LaunchDaemons/com.apple.itunesstored.plist; K="$R/Library/DoubleSix"
xcrun clang -Wall -DROOT="\"$R\"" -framework CoreFoundation -o "$1/storejob" "$(dirname "$0")/storejob.c"
python3 -I -c "import plistlib,sys; plistlib.dump({'Label':'com.apple.itunesstored','UserName':'mobile','MachServices':{'a':True},'JetsamProperties':{'JetsamPriority':-49}},open(sys.argv[1],'wb'),fmt=plistlib.FMT_BINARY)" "$J"; cp "$J" "$1/before"
"$1/storejob" on; cp "$J" "$1/on"; "$1/storejob" on; cmp "$J" "$1/on"; cmp "$K/com.apple.itunesstored.plist" "$1/before"
python3 -I -c "import plistlib,sys; a,b=[plistlib.load(open(x,'rb')) for x in sys.argv[1:]]; assert b.pop('EnvironmentVariables')=={'DYLD_INSERT_LIBRARIES':'/usr/lib/libgmalloc.dylib'} and a==b" "$1/before" "$J"; [ "$(stat -f %Lp "$J")" = 644 ]
"$1/storejob" off; cmp "$J" "$1/before"; [ ! -e "$K" ]; "$1/storejob" off; cmp "$J" "$1/before"
echo junk > "$J"; if "$1/storejob" on 2>/dev/null; then exit 1; fi; [ "$(cat "$J")" = junk ]; echo "the service's file: all right"
