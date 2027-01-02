#!/bin/bash
# DoubleSix Web. GPL-2.0-or-later. Both the postinst and the prerm: dpkg says which in $1. R is only for the test.
# Everything that is removed here is named with :? so that an empty name stops the script.
R=${R:-}; A=$R/Applications/DoubleSixWeb.app; S=$R/System/Library; F=$S/Fonts; P="$S/ColorSync/Profiles/sRGB Profile.icc"; M=$R/private/var/mobile/Library
# iOS 10's engine looks for fonts in folders that iOS 6 does not have: links to iOS 6's own fonts, only where nothing is
case "$1" in
configure|abort-remove|abort-upgrade)
    if [ ! -e "$R/usr/lib/dyld64" ]; then echo "DoubleSix Web: this phone has no 64-bit part (/usr/lib/dyld64). It only works on DoubleSix."; exit 1; fi
    while read -r to from; do
        if [ -e "$F/Cache/$from" ] && [ ! -e "$F/$to" ] && [ ! -L "$F/$to" ]; then mkdir -p "$F/${to%/*}"; ln -s "../Cache/$from" "$F/$to"; fi
    done < "$A/fonts.txt"
    if [ ! -e "$P" ]; then mkdir -p "${P%/*}"; cp "$A/srgb.icc" "$P"; chmod 644 "$P"; fi;;
remove)
    while read -r to from; do
        if [ -L "$F/$to" ] && [ "$(readlink "$F/$to")" = "../Cache/$from" ]; then unlink "${F:?}/${to:?}"; fi
    done < "$A/fonts.txt"
    if cmp -s "$A/srgb.icc" "$P"; then unlink "${P:?}"; fi
    rmdir "$F/Core" "$F/CoreAddition" "$F/CoreUI" "$F/AppFonts" "$S/ColorSync/Profiles" "$S/ColorSync" 2>/dev/null   # only when empty
    rm -f "${M:?}/Caches/doublesix_web.fb" "${M:?}/Logs/doublesix_web.log" "${M:?}/Logs/doublesix_web.log.old";;
*) exit 0;;
esac
if [ -z "$R" ] && [ -x /usr/bin/uicache ]; then su -c /usr/bin/uicache mobile 2>/dev/null || /usr/bin/uicache 2>/dev/null; fi
exit 0
