#!/bin/bash
# Installs and removes on a made-up phone: what was there stays as it was
set -euo pipefail; cd "$(dirname "$0")"; T=$(mktemp -d "${TMPDIR:-/tmp}/webtest.XXXXXX"); trap 'rm -rf "${T:?}"' EXIT; export R=$T/r; A=$R/Applications/DoubleSixWeb.app; F=$R/System/Library/Fonts
run() { bash scripts.sh "$@"; }; list() { (cd "$R" && find . ! -path './Applications*' | sort; find "$R" -type f ! -path '*/Applications/*' -exec cksum {} + | sort); }
mkdir -p "$A" "$F/Cache" "$F/Core" "$R/usr/lib" "$R/private/var/mobile/Library/Caches" "$R/private/var/mobile/Library/Logs"; cp fonts.txt srgb.icc "$A/"
first=$(sed -n 1p fonts.txt); while read -r to from; do echo "$from" > "$F/Cache/$from"; done < fonts.txt; echo mine > "$F/Core/Mine.ttf"; c=$(grep -m1 '^Core/' fonts.txt); echo theirs > "$F/${c% *}"
if run configure > /dev/null; then echo "installed without dyld64"; exit 1; fi
: > "$R/usr/lib/dyld64"; before=$(list)
run configure; [ "$(cat "$F/${first% *}")" = "${first#* }" ]; [ "$(cat "$F/${c% *}")" = theirs ]; cmp srgb.icc "$R/System/Library/ColorSync/Profiles/sRGB Profile.icc"
[ "$(find "$F" -type l | wc -l)" -eq $(($(wc -l < fonts.txt) - 1)) ]; once=$(list); run configure 0.1; [ "$(list)" = "$once" ]; run upgrade 0.2; [ "$(list)" = "$once" ]
echo log > "$R/private/var/mobile/Library/Logs/doublesix_web.log"; run remove; [ "$(list)" = "$before" ] || { diff <(echo "$before") <(list); exit 1; }; echo "install and remove: all right"
