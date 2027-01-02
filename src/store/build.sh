#!/bin/bash
# build.sh: makes out/com.doublesix.appstorefix_*.deb on a Mac with Xcode: AppStoreFix by Victor Lobe (MIT), changed by apple-only.patch to use Apple's servers only.
set -euo pipefail; cd "$(dirname "$0")"; W=$PWD/work; D=$W/deb; T=$D/Library/MobileSubstrate/DynamicLibraries; rm -rf ./work ./out; mkdir -p "$W/o" "$W/src" "$W/logos" "$W/stubs" "$W/inc" "$T" "$D/DEBIAN" "$D/Library/PreferenceLoader/Preferences" out
# git checks what it gets against the commit's own number
get() { git -C "$W/$1" init -q; git -C "$W/$1" fetch -q --depth 1 "https://github.com/$2" "$3"; git -C "$W/$1" checkout -q FETCH_HEAD; }
get src victorlobe/AppStoreFix-Tweak d9f485f483990927d581f7c2893f932a12be97df
get logos theos/logos 3cd67a7b7decac9466181dc195ec3c2212855f15
git -C "$W/src" apply "$PWD/apple-only.patch"; S=$W/src
# DigiCert's roots, checked against the fingerprints DigiCert publishes
echo "cb3ccbb76031e5e0138f8dd39a23f9de47ffc35e43c1144cea27d46a5ab1cb5f  roots/g2.der
31ad6648f8104138c738f39ea4320133393e3a18cc02296ef97c2ac9ef6731d0  roots/g3.der" | shasum -a 256 -c --quiet; (cd roots; xxd -i g2.der; xxd -i g3.der) | sed 's/^unsigned/static const unsigned/' > "$S/roots.h"
# the parts that decide whom to trust, tried on this Mac
xcrun clang -fobjc-arc -w -I"$S" -framework Foundation -o "$W/test" test_bag.m "$S/ASFXStoreCompatibility.m"; "$W/test"
mkdir "$W/job"; bash test_storejob.sh "$W/job"
printf '#include <objc/runtime.h>\n#include <objc/message.h>\nvoid MSHookFunction(void *, void *, void **);\nvoid MSHookMessageEx(Class, SEL, IMP, IMP *);\n' > "$W/inc/substrate.h"
perl "$W/logos/bin/logos.pl" "$S/Tweak.x" > "$S/Tweak.m"
SDK=$(xcrun --sdk iphoneos --show-sdk-path); O=()
for f in Tweak ASFXBootstrapBridge ASFXLoginRelay ASFXStoreCompatibility ASFXLog ASFXReport; do
    xcrun clang -target armv7s-apple-ios6.0 -marm -isysroot "$SDK" -Wno-incompatible-sysroot -Os -fobjc-arc -fblocks -fno-stack-protector -ffile-prefix-map="$W"=. -w -I"$W/inc" -I"$S" -DASFX_VERSION="\"$(sed -n 's/^Version: //p' control)\"" -c "$S/$f.m" -o "$W/o/$f.o"; O+=("$W/o/$f.o"); done
NM="xcrun nm" python3 -I ../web/stub.py armv7s "$(IFS=,; echo "${O[*]}")" "$W/stubs"
xcrun ld -dylib -arch armv7s -platform_version ios 6.0 6.0 -bind_at_load -install_name /Library/MobileSubstrate/DynamicLibraries/DoubleSixStore.dylib -o "$T/DoubleSixStore.dylib" "${O[@]}" "$W"/stubs/*.tbd
# where iOS 6.1.4 has these, looked up in its own libraries; with one in the wrong place iOS does not load the tweak
for x in "Foundation _OBJC_CLASS_\$_NSCharacterSet" "Foundation _OBJC_CLASS_\$_NSError" "Foundation _OBJC_CLASS_\$_NSNumber" "Foundation _OBJC_CLASS_\$_NSURLConnection" "libobjc ___objc_personality_v0"; do
    if grep -lF "'${x#* }'" "$W"/stubs/*.tbd | grep -v "${x% *}\|objc.tbd"; then echo "wrong library: $x"; exit 1; fi; done
codesign -f -s - "$T/DoubleSixStore.dylib"; cp filter.plist "$T/DoubleSixStore.plist"; cp settings.plist "$D/Library/PreferenceLoader/Preferences/DoubleSixStore.plist"
# the helper that sets up the Store's service
mkdir -p "$W/jobstubs" "$D/usr/libexec"; xcrun clang -target armv7s-apple-ios6.0 -marm -isysroot "$SDK" -Wno-incompatible-sysroot -Os -fno-stack-protector -D_FORTIFY_SOURCE=0 -Wall -c storejob.c -o "$W/o/storejob.o"
NM="xcrun nm" python3 -I ../web/stub.py armv7s "$W/o/storejob.o" "$W/jobstubs"; xcrun ld -arch armv7s -platform_version ios 6.0 6.0 -bind_at_load -e _main -o "$D/usr/libexec/doublesix_storejob" "$W/o/storejob.o" "$W"/jobstubs/*.tbd
codesign -f -s - "$D/usr/libexec/doublesix_storejob"
cp control postinst prerm "$D/DEBIAN/"; mkdir -p "$D/usr/share/doc/com.doublesix.appstorefix"; cp licence.txt "$D/usr/share/doc/com.doublesix.appstorefix/"
find "$D" -type d -exec chmod 755 {} +; find "$D" -type f -exec chmod 644 {} +; chmod 755 "$D/DEBIAN/postinst" "$D/DEBIAN/prerm" "$D/usr/libexec/doublesix_storejob" "$T/DoubleSixStore.dylib"
if grep -rlF "$W" "$D"; then echo "names the builder's folder"; exit 1; fi
# (the debug log reads /etc/hosts, to tell of other tweaks' redirects; nothing may write it)
if grep -rlaF '160.251.' "$D" || grep -rl hosts "$D/DEBIAN"; then echo "still uses the other server"; exit 1; fi
python3 -I ../web/deb.py "$D" "out/com.doublesix.appstorefix_$(sed -n 's/^Version: //p' control | tr '~' -)_iphoneos-arm.deb"
