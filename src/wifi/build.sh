#!/bin/bash
# build.sh: makes the two packages in out/, one for iOS 6 and one for iOS 7, on a Mac with Xcode. Same code; each holds only what its iOS runs
set -euo pipefail; cd "$(dirname "$0")"; W=$PWD/work; rm -rf ./work ./out; mkdir -p "$W/t" out
# tried on this Mac first, loaded into a program that stands for wifid
M="-target x86_64-apple-macos10.13 -Wall -Werror"; xcrun clang $M -framework CoreFoundation -o "$W/t/wifid" test_tweak.c
xcrun clang $M -DNAME='"wifid"' -DMARK="\"$W/t/mark\"" -dynamiclib -framework CoreFoundation -o "$W/t/tweak.dylib" tweak.c; cp "$W/t/wifid" "$W/t/other"
"$W/t/wifid" plain; DYLD_INSERT_LIBRARIES=$W/t/tweak.dylib "$W/t/wifid"; test -s "$W/t/mark"; rm "$W/t/mark"; DYLD_INSERT_LIBRARIES=$W/t/tweak.dylib "$W/t/other" plain; test ! -e "$W/t/mark"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
part() {   # part FOLDER KIND IOS: the tweak and its helper for one kind of processor
    local O=$1/$2 C; mkdir -p "$O/s1" "$O/s2"; C=(xcrun clang -target "$2-apple-ios$3" -isysroot "$SDK" -Wno-incompatible-sysroot -Os -fno-stack-protector -D_FORTIFY_SOURCE=0 -Wall -Werror -ffile-prefix-map="$W"=.)
    "${C[@]}" -DNAME='"wifid"' -c tweak.c -o "$O/tweak.o"; "${C[@]}" -c helper.c -o "$O/helper.o"
    NM="xcrun nm" python3 -I ../web/stub.py "$2" "$O/tweak.o" "$O/s1"; NM="xcrun nm" python3 -I ../web/stub.py "$2" "$O/helper.o" "$O/s2"
    xcrun ld -dylib -arch "$2" -platform_version ios "$3" "$3" -bind_at_load -install_name /Library/MobileSubstrate/DynamicLibraries/WiFiFix.dylib -o "$O/WiFiFix.dylib" "$O/tweak.o" "$O"/s1/*.tbd
    xcrun ld -arch "$2" -platform_version ios "$3" "$3" -bind_at_load -e _main -o "$O/wififix" "$O/helper.o" "$O"/s2/*.tbd; }
package() {   # package IOS KIND...
    local V=$1 X=$W/ios$1 D=$W/ios$1/deb T P; shift; T=$D/Library/MobileSubstrate/DynamicLibraries; P=$(sed -n 's/^Package: //p' "control-ios$V")
    mkdir -p "$T" "$D/DEBIAN" "$D/usr/bin" "$D/Library/LaunchDaemons" "$D/usr/share/doc/$P"; for k; do part "$X" "$k" "$V.0"; done
    if [ $# = 1 ]; then cp "$X/$1/WiFiFix.dylib" "$T/"; cp "$X/$1/wififix" "$D/usr/bin/"; else xcrun lipo -create "$X"/*/WiFiFix.dylib -output "$T/WiFiFix.dylib"; xcrun lipo -create "$X"/*/wififix -output "$D/usr/bin/wififix"; fi
    codesign -f -s - "$T/WiFiFix.dylib"; codesign -f -s - "$D/usr/bin/wififix"
    cp filter.plist "$T/WiFiFix.plist"; cp job.plist "$D/Library/LaunchDaemons/com.doublesix.wififix.plist"; cp "control-ios$V" "$D/DEBIAN/control"; cp postinst prerm postrm "$D/DEBIAN/"; cp ../../LICENSE "$D/usr/share/doc/$P/"
    find "$D" -type d -exec chmod 755 {} +; find "$D" -type f -exec chmod 644 {} +; chmod 755 "$D"/DEBIAN/p* "$D/usr/bin/wififix" "$T/WiFiFix.dylib"; if grep -rlF "$W" "$D"; then echo "names the builder's folder"; exit 1; fi
    python3 -I ../web/deb.py "$D" "out/${P}_$(sed -n 's/^Version: //p' "control-ios$V")_iphoneos-arm.deb"; }
for s in postinst prerm postrm; do sh -n $s; done; plutil -lint job.plist filter.plist
package 6 armv7         # every iPhone, iPad and iPod touch with iOS 6 runs this
package 7 armv7 arm64   # with iOS 7 came the first 64-bit ones
