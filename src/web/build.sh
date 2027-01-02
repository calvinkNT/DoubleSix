#!/bin/bash
# build.sh: makes out/com.doublesix.web_*.deb on a Mac with Xcode and Python 3 with Pillow. Nothing of Apple's goes in.
set -euo pipefail; cd "$(dirname "$0")"; W=$PWD/work; D=$W/deb; A=$D/Applications/DoubleSixWeb.app; rm -rf ./work/deb ./work/o ./out; mkdir -p "$A" "$W/o" "$D/DEBIAN" out
get() { [ -f "$W/$1" ] || curl -sSL --fail --retry 3 -o "$W/$1" "$2"; echo "$3  $W/$1" | shasum -a 256 -c --quiet; }
get curl.tar.gz https://github.com/curl/curl/releases/download/curl-8_11_1/curl-8.11.1.tar.gz a889ac9dbba3644271bd9d1302b5c22a088893719b72be3487bc3d401e5c4e80
get mbedtls.tar.bz2 https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.2/mbedtls-3.6.2.tar.bz2 8b54fb9bcf4d5a7078028e0520acddefb7900b3e66fec7f7175bb5b7d85ccdca
get icu.tgz https://github.com/unicode-org/icu/releases/download/release-57-1/icu4c-57_1-src.tgz ff8c67cb65949b1e7808f2359f2b80f722697048e90e7cfc382ec1fe229e9581
get certifi.whl https://files.pythonhosted.org/packages/6d/39/5eec3296860b94ac20bb8ed807725b88f6adfab3f343df592afd975f5f86/certifi-2026.11.20-py3-none-any.whl 7422df25243767b9877031a2248cb14d09ddac9beee846f4cef3d5c9191d488f
get libwebp.tar.gz https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.5.0.tar.gz 7d6fab70cf844bf6769077bd5d7a74893f8ffd4dfb42861745750c63c2a5c92c
tar -xf "$W/libwebp.tar.gz" -C "$W"; tar -xf "$W/curl.tar.gz" -C "$W"; tar -xf "$W/mbedtls.tar.bz2" -C "$W"; tar -xf "$W/icu.tgz" -C "$W" icu/LICENSE icu/source/data/in/icudt57l.dat; unzip -qo "$W/certifi.whl" -d "$W/certifi"
M=$W/mbedtls-3.6.2; K=$W/curl-8.11.1; B=$W/libwebp-1.5.0; SDK=$(xcrun --sdk iphoneos --show-sdk-path); U="-DMBEDTLS_USER_CONFIG_FILE=\"$PWD/mbedtls_user.h\""
cc64() { xcrun clang -target arm64-apple-ios10.0 -isysroot "$SDK" -Wno-incompatible-sysroot -fno-stack-protector -D_FORTIFY_SOURCE=0 -ffile-prefix-map="$W"=. "$U" -DCURL_STATICLIB -I"$M/include" -I"$K/include" -I"$B/src" "$@"; }
# the network library: curl and mbedTLS
one() { case $1 in
    */libwebp-*) cc64 -O2 -w -I"$B" -c "$1" -o "$W/o/w_$(basename "$1" .c).o";;
    */library/*) cc64 -O2 -w -march=armv8-a+crypto -c "$1" -o "$W/o/m_$(basename "$1" .c).o";;
    *) cc64 -O2 -w -DHAVE_CONFIG_H -DBUILDING_LIBCURL -I. -I"$K/lib" -c "$1" -o "$W/o/c_$(tr / _ <<<"${1#"$K"/lib/}").o";; esac; }
export -f one cc64; export M K B W SDK U
find "$M/library" "$K/lib" "$B/src/dec" "$B/src/demux" "$B/src/dsp" "$B/src/utils" -name '*.c' -print0 | xargs -0 -P4 -n1 bash -c 'one "$1"' -
xcrun ar rcs "$W/o/libnet.a" "$W"/o/*.o
# the engine's side, 64-bit
O=(); for f in engine.m net.m shims.m guard.c webp.c css.c; do cc64 -O2 -fblocks -fno-objc-msgsend-selector-stubs -Wall -Wno-objc-method-access -Wno-deprecated-declarations -c $f -o "$W/o/$f.obj"; O+=("$W/o/$f.obj"); done
stubs() { mkdir "$W/o/$1"; NM="xcrun nm" python3 -I stub.py "$1" "$2" "$W/o/$1"; }
stubs arm64 "$(IFS=,; echo "${O[*]}"),$W/o/libnet.a"; xcrun ld -arch arm64 -platform_version ios 10.0 10.0 -bind_at_load -dead_strip -e _main -o "$A/doublesix_web" "${O[@]}" "$W/o/libnet.a" "$W"/o/arm64/*.tbd; python3 -I dyld64.py "$A/doublesix_web"
# the app, 32-bit
xcrun clang -target armv7s-apple-ios6.0 -marm -isysroot "$SDK" -Wno-incompatible-sysroot -O1 -fno-stack-protector -fblocks -Wall -Wno-objc-method-access -c app.m -o "$W/o/app.obj"
stubs armv7s "$W/o/app.obj"; xcrun ld -arch armv7s -platform_version ios 6.0 6.0 -bind_at_load -e _main -o "$A/DoubleSixWeb" "$W/o/app.obj" "$W"/o/armv7s/*.tbd
for f in doublesix_web DoubleSixWeb; do codesign -f -s - "$A/$f"; done
cp Info.plist fonts.txt srgb.icc "$W/icu/source/data/in/icudt57l.dat" "$W/certifi/certifi/cacert.pem" "$A/"; python3 art.py "$A"
{ echo "DoubleSix Web is free software: GPL-2.0-or-later. Its source is in src/web of the DoubleSix repository. It contains:"; printf '\n== curl\n'; cat "$K/COPYING"; printf '\n== libwebp\n'; cat "$B/COPYING"; printf '\n== mbedTLS, used under GPL-2.0-or-later\n'; cat "$M/LICENSE"; printf '\n== Mozilla'"'"'s list of certificate authorities, by certifi (MPL-2.0, https://mozilla.org/MPL/2.0/)\n\n== data of ICU\n'; cat "$W/icu/LICENSE"; } > "$A/licences.txt"
cp control "$D/DEBIAN/"; echo "Installed-Size: $(du -sk "$A" | cut -f1)" >> "$D/DEBIAN/control"; cp scripts.sh "$D/DEBIAN/postinst"; cp scripts.sh "$D/DEBIAN/prerm"
find "$D" -type d -exec chmod 755 {} +; find "$D" -type f -exec chmod 644 {} +; chmod 755 "$D/DEBIAN/postinst" "$D/DEBIAN/prerm" "$A/DoubleSixWeb" "$A/doublesix_web"
bash test_scripts.sh; python3 -I test_newer.py; xcrun clang -g -fsanitize=address,undefined -Wno-parentheses -o "$W/o/test_css" css.c test_css.c; "$W/o/test_css"; if grep -rlF "$W" "$D"; then echo "names the builder's folder"; exit 1; fi
python3 -I deb.py "$D" "out/com.doublesix.web_$(sed -n 's/^Version: //p' control | tr '~' -)_iphoneos-arm.deb"
