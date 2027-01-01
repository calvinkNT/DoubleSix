#!/bin/bash


set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${DOUBLESIX_WORK:-$DIR/work}"
REL="$DIR/release"            # overlay.tar + kernel.delta (+ files/ boot deltas), shipped with this script
FILES="$DIR/files"            # boot.json + iBSS/iBEC/kernel deltas (shipped)
DL="$WORK/download"           # Apple firmware
STAGE="$WORK/mnt_stage/root"  # the built iOS 6 root filesystem
IMG="$WORK/image"             # root.tar + data.tar + boot img4s
TOOLS_DIR="${DOUBLESIX_BIN:-$DIR/bin}" # gaster/img4/iBoot64Patcher/irecovery/sshpass + SSHRD_Script
RD="$TOOLS_DIR/SSHRD_Script"
PYTHON="${PYTHON:-python3}"

# Apple firmware. iOS 6 userland = iPhone5,1; kernel/boot = iPhone7,2 10.2.1.
IOS6_URL="https://secure-appldnld.apple.com/iOS6.1/091-3403.20130502.Xerz1/iPhone5,1_6.1.4_10B350_Restore.ipsw"
IOS6_DMG="048-2939-001.dmg"
IOS6_ROOTFS_KEY="1ab23a9c9e6c04f64cb817f3340e34bfba08f1d600c95cf568c8af0d97e9f8d25dabd066"
IOS10_URL="http://appldnld.apple.com/ios10.2.1/031-96803-20170112-6151BFBE-D81D-11E6-8553-F701D55B5B9D/iPhone_4.7_10.2.1_14D27_Restore.ipsw"
IOS12_URL="https://updates.cdn-apple.com/2026WinterFCS/fullrestores/047-28352/B80B4A86-C206-4C4F-8D35-65579694AEE9/iPhone_4.7_12.5.8_16H88_Restore.ipsw"   # modem software only

say()  { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die()  { printf '\033[31merror: %s\033[0m\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }
N()    { "$PYTHON" -I "$DIR/tools/n61.py" "$@"; }

[ "$(uname)" = Darwin ] || die "This installer needs macOS."

idev() {   # a libimobiledevice tool + its arguments
    local t=$1 p; shift
    for p in "$RD/Darwin/$t" "$(command -v "$t")" "$HOME/Legacy-iOS-Kit/bin/macos/$t"; do [ ! -x "$p" ] || { "$p" "$@"; return; }; done
    return 127
}

# ---------------------------------------------------------------- deps
fetch_file() {   # address, where it goes, sha256
    [ ! -f "$2" ] || return 0
    mkdir -p "${2%/*}"
    curl -fsSL --retry 3 --connect-timeout 20 -o "$2.part" "$1" && echo "$3  $2.part" | shasum -a 256 -c --status || { rm -f "$2.part"; die "could not download ${2##*/}. Check the internet connection and try again later"; }
    mv "$2.part" "$2"
}
# Other people's programs are not in DoubleSix: every Mac gets them where they come from.
mac_tools() {
    local sum url arch f said=""
    while read -r sum url arch; do
        [ "${arch:-$(uname -m)}" = "$(uname -m)" ] || continue
        f="$RD/Darwin/${url##*/}"; case "$url" in *.dylib) f="$RD/Darwin/lib/${url##*/}";; esac
        [ ! -f "$f" ] || continue
        [ -n "$said" ] || { echo "Fetching the Mac tools"; said=1; }
        fetch_file "$url" "$f" "$sum"; chmod 755 "$f"
    done < "$FILES/mactools.txt"
}
cydia_packages() {
    local sum url missing=""
    [ -f "$DL/packages/all" ] || missing=1
    while read -r sum url; do [ -f "$DL/packages/${url##*/}" ] || missing=1; done < "$FILES/packages.txt"   # also what a newer DoubleSix added to the list
    [ -n "$missing" ] || return 0
    echo "Fetching Cydia and its packages"
    while read -r sum url; do fetch_file "$url" "$DL/packages/${url##*/}" "$sum"; done < "$FILES/packages.txt"
    touch "$DL/packages/all"
}
deps() {
    say "Checking tools"
    mkdir -p "$TOOLS_DIR"
    need "$PYTHON"
    "$PYTHON" - <<'PY' || die "Python packages missing. Run: $PYTHON -m pip install pyimg4 pycryptodome numpy pillow zstandard"
import pyimg4, Crypto, numpy, PIL, zstandard  # noqa
PY
    if [ ! -d "$RD" ]; then
        say "Fetching the SSH-ramdisk toolkit (gaster, img4, irecovery, sshpass ...)"
        need git
        git clone --recursive https://github.com/verygenericname/SSHRD_Script "$RD"
    fi
    # the Mac app brings the toolkit without these two files, which are partly Apple's
    local G=https://raw.githubusercontent.com/verygenericname
    fetch_file $G/SSHRD_Script/d99ec4a19172b87d80fd9dea25eabf39291425a0/other/shsh/0x7000.shsh "$RD/other/shsh/0x7000.shsh" 74413bc293ff6991f2b3fae26a7be903f8265ba2412def299882a9bee1e54a92
    fetch_file $G/sshtars/6c05c8a74095c63e1d130ecbf309d77efa6d17d5/ssh.tar.gz "$RD/sshtars/ssh.tar.gz" ddfa230acd2789c7e61ddb0d2ec3df9a6c741f2ddcab58fc1a826d278be1d74d
    mac_tools
    # gaster is not in that repository; the toolkit downloads it itself when it runs ("clean" does nothing else on a new copy)
    [ -x "$RD/Darwin/gaster" ] || ( cd "$RD" && ./sshrd.sh clean ) || die "could not download gaster (nightly.link). Check the internet connection and try again later"
    for t in gaster img4 iBoot64Patcher irecovery sshpass; do
        [ -x "$RD/Darwin/$t" ] || die "missing $RD/Darwin/$t (re-clone SSHRD_Script)"
    done
    for t in idevicepair ideviceinfo; do idev $t --version >/dev/null 2>&1 || die "missing $t, which the safety check needs. Run:  brew install libimobiledevice"; done
    # a generic IM4M (any A9/A8 APnonce-free manifest works on a gaster-pwned device)
    [ -f "$TOOLS_DIR/IM4M" ] || "$RD/Darwin/img4tool" -e -s "$RD/other/shsh/0x7000.shsh" -m "$TOOLS_DIR/IM4M" >/dev/null
    echo "tools ok"
}

GASTER() { "$RD/Darwin/gaster" "$@"; }
IRECOVERY() { "$RD/Darwin/irecovery" "$@"; }
VIA=$(printf '%q -I %q' "$(command -v "$PYTHON")" "$DIR/tools/usb.py"); VIA=${VIA//%/%%}   # + port: ssh over USB
SSH() { "$RD/Darwin/sshpass" -p alpine ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20 -o ProxyCommand="$VIA 22" root@localhost "$@"; }
dev_info() { "$RD/Darwin/irecovery" -q 2>/dev/null; }

# ---------------------------------------------------------------- download
fetch10() {   # parts of Apple's iOS 10.2.1, by their names in its manifest
    local m
    m=$(N manifest "$IOS10_URL" n61ap 10)
    "$PYTHON" - "$m" "$IOS10_URL" "$DL" "$DIR" "$@" <<'PY'
import json, subprocess, sys
m, url, dl, d, *keys = sys.argv[1:]
paths = json.loads(m)
dst = {"iBSS": "ios10_iBSS.im4p", "iBEC": "ios10_iBEC.im4p", "DeviceTree": "ios10_DeviceTree.im4p", "KernelCache": "ios10_kernelcache.im4p", "OS": "ios10_rootfs.dmg"}
# fetch checks the zip CRC; boot files are checked again after patching (boot.json)
for key in keys:
    print("Fetching: ", paths[key])
    subprocess.run([sys.executable, "-I", f"{d}/tools/n61.py", "fetch", url, paths[key], f"{dl}/{dst[key]}", "-"], check=True)
PY
}
room() {   # GB
    mkdir -p "$WORK"; local free; free=$(df -g "$WORK" | awk 'NR == 2 {print $4}')
    [ "$free" -ge "$1" ] || die "Not enough space on this Mac: $free GB is free, about $1 GB is needed. Free up some space. Run ./doublesix.sh and choose $2"
}
downloaded() { [ -f "$DL/packages/all" ] && [ -f "$DL/ios6_rootfs.dmg.enc" ] && [ -f "$DL/ios10_rootfs.dmg" ]; }
built() { [ -f "$IMG/kernelcache.img4" ] && [ -f "$IMG/data.tar" ] && [ -f "$IMG/root.tar" ]; }
download() {
    downloaded || room 11 1
    deps
    cydia_packages   # first: small, and from servers that may be down
    say "Downloading Apple firmware"
    mkdir -p "$DL"
    N fetch "$IOS6_URL" "$IOS6_DMG" "$DL/ios6_rootfs.dmg.enc" - || \
        die "iOS 6 rootfs download failed. Check the internet connection"
    fetch10 iBSS iBEC DeviceTree KernelCache OS
    echo "Downloads completed"
}

# ---------------------------------------------------------------- build (no phone)
attach_ro() {   # dmg mountpoint [owners]  -> echoes the mountpoint
    local dmg="$1" mnt="$2" own="${3:-off}"
    mkdir -p "$mnt"
    [ -f "$mnt/System/Library/CoreServices/SystemVersion.plist" ] || \
        hdiutil attach -readonly -nobrowse -owners "$own" -mountpoint "$mnt" "$dmg" >/dev/null
    echo "$mnt"
}
detach() { hdiutil detach -quiet "$1" 2>/dev/null || true; }

decrypt6() {
    [ -f "$DL/ios6_rootfs.dmg" ] && return
    say "Decrypting Apple's iOS 6 root filesystem"
    "$PYTHON" -I "$DIR/tools/vfdecrypt.py" "$DL/ios6_rootfs.dmg.enc" "$DL/ios6_rootfs.dmg.part" "$IOS6_ROOTFS_KEY"
    mv "$DL/ios6_rootfs.dmg.part" "$DL/ios6_rootfs.dmg"   # whole or not there
}

boot_files() {   # also on its own, when only these are missing: about 13 MB from Apple
    say "Building boot chain"
    local FW="$WORK/fw" p; mkdir -p "$FW" "$DL" "$IMG"
    for p in iBSS iBEC DeviceTree kernelcache; do
        if [ ! -f "$DL/ios10_$p.im4p" ]; then fetch10 iBSS iBEC DeviceTree KernelCache; fi
        ln -sf "$DL/ios10_$p.im4p" "$FW/$p.im4p"
    done
    N boot "$FW" "$FILES" "$TOOLS_DIR/IM4M" "$IMG"
}
build() {
    [ -f "$REL/overlay.tar" ] || die "release/overlay.tar is missing"
    downloaded || die "firmware not downloaded yet. Run ./doublesix.sh and choose 1"
    room 7 2
    deps
    cydia_packages
    decrypt6
    local M6 M10
    M6=$(attach_ro "$DL/ios6_rootfs.dmg" "$WORK/mnt_ios6" off)   # off: some files are readable by their owner only
    M10=$(attach_ro "$DL/ios10_rootfs.dmg" "$WORK/mnt_ios10" off)
    trap 'detach "$WORK/mnt_ios6"; detach "$WORK/mnt_ios10"; detach "$WORK/mnt_stage"; rm -f "$WORK/stage.sparseimage"' EXIT
    [ -d "$M6/System" ] || { rm -f "$DL/ios6_rootfs.dmg"; die "iOS 6 rootfs did not mount. If this happens again, delete $DL first. Run ./doublesix.sh and choose 1"; }
    [ -d "$M10/System" ] || die "iOS 10 rootfs did not mount. If this happens again, delete $DL first. Run ./doublesix.sh and choose 1"

    say "Rebuilding the iOS 6 system"
    detach "$WORK/mnt_stage"; rm -f "$WORK/stage.sparseimage"; mkdir -p "$WORK/mnt_stage" "$IMG"
    # the phone tells "a" from "A", a Mac's own disk does not
    hdiutil create -quiet -size 8g -type SPARSE -fs "Case-sensitive APFS" -volname DoubleSixStage "$WORK/stage.sparseimage"
    hdiutil attach -quiet -nobrowse -owners off -mountpoint "$WORK/mnt_stage" "$WORK/stage.sparseimage"
    "$PYTHON" -I "$DIR/tools/overlay.py" apply --overlay "$REL/overlay.tar" --ios6 "$M6" --ios10 "$M10" --packages "$DL/packages" \
        --stage "$STAGE" --owners "$WORK/owners.json"
    N linen "$M6" "$STAGE" "$WORK/owners.json"
    say "Packing root.tar + data.tar"
    "$PYTHON" -I "$DIR/tools/build_flash_image.py" --staging "$STAGE" --owners "$WORK/owners.json" \
        --stock-mount "$M6" --no-jb --out "$IMG"

    boot_files
    detach "$WORK/mnt_ios6"; detach "$WORK/mnt_ios10"; detach "$WORK/mnt_stage"; rm -f "$WORK/stage.sparseimage"; trap - EXIT
    echo; echo "Built: $IMG/{root.tar,data.tar,iBSS.img4,iBEC.img4,DeviceTree.img4,kernelcache.img4}"
}

# ---------------------------------------------------------------- where the phone is
CHECK="$WORK/flash_gpt/checked"   # UDID + chip ID of the phone that passed the safety check
STALE="$WORK/flash_gpt/stale"     # the ramdisk that runs now may still use the old partitions: start it again first
usb_serial() {   # an iPhone's UDID, or "SSHRD_Script ..." in the ramdisk; fails unless there is exactly one
    ioreg -p IOUSB -l -w0 -a | "$PYTHON" -I -c 'import plistlib, sys
def walk(o):
    if o.get("USB Product Name") == "iPhone" and o.get("USB Serial Number"): yield o["USB Serial Number"]
    for c in o.get("IORegistryEntryChildren", []): yield from walk(c)
u = set(walk(plistlib.loads(sys.stdin.buffer.read())))
len(u) == 1 or sys.exit(1); print(*u)'
}
phone_at() {   # on, ramdisk, dfu, recovery or off (none, or more than one)
    case "$(usb_serial || true)" in
        SSHRD*) echo ramdisk;;
        "") case "$(stage)" in dfu|ibss) echo dfu;; recovery) echo recovery;; *) echo off;; esac;;
        *) echo on;;
    esac
}
ios_version() { idev ideviceinfo -s -k ProductVersion 2>/dev/null || true; }   # -s: also before the phone trusts this Mac
ssh_on() { [ "$(perl -e 'alarm 5; exec @ARGV' "$PYTHON" -I "$DIR/tools/usb.py" "$1" 2>/dev/null < <(sleep 3) | head -c 4)" = SSH- ]; }   # does an SSH server answer on this port?
model() { case "$1" in iPhone7,2) echo "iPhone 6";; *) echo "${1:-iPhone}";; esac; }
needs_jailbreak() {   # a normal iOS runs, without checkra1n's SSH (44) or OpenSSH (22)
    [ "$(phone_at)" = on ] || return 1
    case "$(ios_version)" in ""|6.*) return 1;; esac
    ! ssh_on 44 && ! ssh_on 22
}
# a check is only good for a phone that has not run its normal iOS since
checked() { [ -f "$CHECK" ] && [ -n "$(find "$CHECK" -mmin -1440)" ] && [ "$(phone_at)" != on ]; }

# ---------------------------------------------------------------- ramdisk
wait_dfu() {
    dev_info | grep -q 'MODE: DFU' || say "Please put the iPhone in DFU mode."
    until dev_info | grep -q 'MODE: DFU'; do sleep 1; done
    dev_info | grep -qi 'MODEL: n61ap' || die "The device in DFU mode is not an iPhone 6 (N61AP). DoubleSix only works with the iPhone 6"
}

stage() {   # what the phone runs now: dfu, ibss, recovery or nothing. iBSS also calls itself DFU, but has no SRTG (boot ROM version)
    local q; q=$(dev_info || true)
    case "$q" in *"MODE: Recovery"*) echo recovery;; *"MODE: DFU"*"SRTG: N/A"*|*"SRTG: N/A"*"MODE: DFU"*) echo ibss;; *"MODE: DFU"*) echo dfu;; esac
}
wait_stage() { local i; for i in $(seq 1 "$2"); do [ "$(stage)" != "$1" ] || return 0; sleep 1; done; echo "the phone did not get to $1"; return 1; }
# The exploit ends with a reset: the phone leaves USB for a moment. irecovery only waits 6 seconds for it, which is too short for some Macs, ports and cables.
back_in_dfu() {
    local i
    for i in 1 2 3 4 5 6 7 8; do   # about a minute when it stays away
        [ "$(stage)" != dfu ] || return 0
        [ "$i" != 2 ] || echo "The phone is not back on USB yet. Unplug the cable and plug it in again. Do not press any buttons."
        sleep 1
    done
    echo "The phone did not come back on USB after the exploit"; return 1
}
send() { echo "-> $1"; IRECOVERY -f "$2"; }   # label, file
# Sends iBSS + iBEC from a folder. A phone that already runs iBSS goes on from there: gaster would wait forever for it.
# These are called from an "if", where set -e is off, so every step passes its own failure on.
load_iboot() {
    if [ "$(stage)" != ibss ]; then
        echo "-> exploit"
        { perl -e 'alarm 60; exec @ARGV' "$RD/Darwin/gaster" pwn && GASTER reset; } > "$WORK/gaster.log" 2>&1 || { tail -3 "$WORK/gaster.log"; return 1; }
        back_in_dfu || return 1
        send "iBSS" "$1/iBSS.img4" && wait_stage ibss 30 || return 1
    fi
    send "iBEC" "$1/iBEC.img4" && wait_stage recovery 90
}

boot_ramdisk() {
    local R="$RD/sshramdisk"
    load_iboot "$R" || return 1
    send "logo" "$R/logo.img4" && IRECOVERY -c "setpicture 0x1" && send "ramdisk" "$R/ramdisk.img4" && IRECOVERY -c ramdisk \
        && send "device tree" "$R/devicetree.img4" && IRECOVERY -c devicetree && send "trust cache" "$R/trustcache.img4" && IRECOVERY -c firmware \
        && send "kernel" "$R/kernelcache.img4" || return 1
    IRECOVERY -c bootx || true   # the phone leaves while this is being answered
}
ramdisk_ssh() {
    local t
    for t in $(seq 1 "$1"); do
        SSH 'test -c /dev/rdisk0 && echo RDISK0_OK' 2>/dev/null | grep -q RDISK0_OK && { echo "Ramdisk ready"; return; }
        sleep 1
    done
    return 1
}
ramdisk() {
    deps
    if [ "$(phone_at)" = ramdisk ]; then
        if [ ! -f "$STALE" ] && ramdisk_ssh 10; then return; fi
        echo "The ramdisk has to start again. The phone restarts now and has to go into DFU mode once more."
        SSH /sbin/reboot 2>/dev/null || true; sleep 5
    fi
    [ -f "$RD/sshramdisk/iBSS.img4" ] || { say "Creating iOS 12.4 SSH ramdisk"; wait_dfu; ( cd "$RD" && ./sshrd.sh 12.4 ); }
    local n want have
    for n in 1 2 3 4 5; do
        wait_dfu
        want=$(sed -n 2p "$CHECK" 2>/dev/null || true); have=$(dev_info | sed -n 's/^ECID: *//p')
        if [ -n "$want" ] && [ -n "$have" ] && [ $((want)) != $((have)) ]; then rm -f "$CHECK"; echo "This is not the phone that went through the safety check."; fi
        say "Booting the SSH ramdisk (try $n/5)"
        if boot_ramdisk && ramdisk_ssh 40; then rm -f "$STALE"; return; fi
        [ "$n" = 5 ] || { echo "The ramdisk did not come up. Trying again in 5 seconds..."; sleep 5; }
    done
    die "The ramdisk did not come up after 5 tries. Try another USB port or cable. Run ./doublesix.sh and choose 4"
}

# ---------------------------------------------------------------- flash (ERASES the phone)
GPT() { "$PYTHON" -I "$DIR/tools/skeuse_gpt.py" "$@"; }

preflight() {
    # Anti-theft / safety gate, run while the phone is still on its normal OS (before any DFU).
    [ "$(phone_at)" != ramdisk ] || die "The phone is in the ramdisk, and the safety check needs its normal iOS. Hold Power+Home until the Apple logo shows, jailbreak it again with checkra1n and unlock it. Run ./doublesix.sh and choose 3"
    say "Safety check:"
    idev idevicepair pair >/dev/null 2>&1 || true
    idev idevicepair validate >/dev/null 2>&1 || die "The phone is not paired/trusted. Unlock it and tap Trust. Run ./doublesix.sh and choose 3"
    local act; act=$(idev ideviceinfo -k ActivationState 2>/dev/null || echo "")
    [ "$act" = Activated ] || die "The phone is not activated (ActivationState: ${act:-unknown}). Set it up in iOS first. Run ./doublesix.sh and choose 3"
    echo "paired/trusted: yes    ActivationState: Activated"
    echo
    echo "Activation Lock (Find My iPhone) cannot be read locally. If it is ON, you will be locked out after the erase."
    read -r -p "Type 'I OWN THIS' to confirm this is your phone and Find My is OFF: " a
    [ "$a" = "I OWN THIS" ] || die "Stopped: the safety check was not confirmed. Run ./doublesix.sh and choose 3"
}

# ---------------------------------------------------------------- this phone's own Apple files (kept on this Mac, never shipped)
MINE() { "$PYTHON" -I "$DIR/tools/own.py" "$@"; }
own_dir() {   # sets UDID and OWN, the folder for the one iPhone that is plugged in and running an iOS, or for the UDID given
    UDID=${1:-$(usb_serial || true)}
    [[ "$UDID" =~ ^[0-9A-Fa-f-]{25,40}$ ]] || die "Plug in exactly one iPhone, started normally (not DFU, recovery or the ramdisk)"
    OWN="$WORK/modem_backup/$(printf %s "$UDID" | shasum -a 256 | cut -c1-12)"
}
PHONE() { "$RD/Darwin/sshpass" -p "${SSHPW:-alpine}" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=8 \
          -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedKeyTypes=+ssh-rsa -o ProxyCommand="$VIA $PORT" root@localhost "$@"; }
PORT=22
reach() { PORT=$1; PHONE true </dev/null 2>/dev/null; }   # does the phone let us in as root on this port?

# The key push notifications need can only be read while iOS 12 runs and is jailbroken. The rest is read again from the ramdisk (save_modem).
save_ios12() {
    own_dir; mkdir -p "$OWN"; chmod 700 "$WORK/modem_backup" "$OWN"; rm -f "$OWN/done"
    local saved=""   # an iTunes restore makes new files, so a copy from an earlier install does not count as saved
    say "Saving files (for Siri, push notifs and GPS)"
    if reach 44 || reach 22; then   # checkra1n's own SSH, or OpenSSH
        if PHONE '[ -f /usr/lib/libgpsbridge.dylib ]' </dev/null; then return; fi   # DoubleSix already: nothing of iOS 12 is left to save
        if PHONE 'cat > /var/root/saveact && chmod 700 /var/root/saveact' < "$DIR/tools/phone/saveact" \
            && ( umask 077; PHONE '/var/root/saveact; r=$?; rm -f /var/root/saveact; exit $r' </dev/null > "$OWN/ios12.new" ) \
            && plutil -lint -s "$OWN/ios12.new"; then mv "$OWN/ios12.new" "$OWN/ios12.plist"; saved=1; fi
        rm -f "$OWN/ios12.new"
    fi
    if [ -n "$saved" ]; then MINE check "$OWN" "$UDID" || true; return; fi
    [ ! -s "$OWN/ios12.plist" ] || echo "Push notifications: their key could not be read now. The copy from $(stat -f %Sm "$OWN/ios12.plist") will be used, which may be out of date if you restored with iTunes since."
    [ -s "$OWN/ios12.plist" ] || echo "Push notifications: NOT saved, so they will not work on iOS 6. Their key can only be read from a jailbroken iOS 12, and the erase destroys it. To try again, stop here and jailbreak the phone again with checkra1n."
    echo "Siri and GPS: saved later, right before the erase. If that fails, you are asked before anything is erased."
    local a; read -r -p "Press return to go on, or Control-C to stop: " a
}

# The modem loads its own calibration from the phone's storage at every start. Stock iOS keeps it on a small volume of its
# own, mounted over an empty folder in /var, so both places are read. Leaves nothing mounted.
check_phone() {
    rm -f "$CHECK"; deps
    [ "$(phone_at)" != off ] || die "No iPhone is plugged in, or more than one. Plug it in and unlock it. Run ./doublesix.sh and choose 3"
    ! needs_jailbreak || die "Your phone isn't jailbroken. Jailbreak with checkra1n first."
    preflight; save_ios12
    mkdir -p "${CHECK%/*}"
    ( umask 077; printf '%s\n%s\n' "$UDID" "$(idev ideviceinfo -k UniqueChipID 2>/dev/null || true)" > "$CHECK" )
}
save_modem() {
    say "Saving the modem's files and Siri's papers before the erase"
    local F; F="$OWN/modem_$(date +%Y%m%d-%H%M%S).tar"
    SSH /bin/sh -s > "$F" 2>/dev/null <<'EOF' || true
exec 3>&1 1>/dev/null
mount_filesystems </dev/null
L=""
for p in /mnt2/wireless/baseband_data /mnt2/mobile/Library/FairPlay /mnt2/containers/Data/System/*/Library/activation_records; do [ -d $p ] && L="$L $p"; done
for n in 3 4 5 6 7; do
    d=/dev/disk0s1s$n; m=/mnt$n   # the ramdisk is read-only: only the folders it has
    [ -e $d ] || continue
    case "$(/System/Library/Filesystems/apfs.fs/apfs.util -p $d)" in Preboot|xART) continue;; esac
    if /sbin/mount_apfs -o ro $d $m || /sbin/mount_apfs $d $m || /sbin/mount_hfs -o ro $d $m; then L="$L $m"; fi
done
f=/mnt1/System/Library/Caches/com.apple.factorydata   # Apple's factory data, calibration too. Last: the others matter more
[ -d $f ] && L="$L $f"
[ -n "$L" ] && tar -cf - $L >&3
for m in /mnt3 /mnt4 /mnt5 /mnt6 /mnt7 /mnt2 /mnt1; do /sbin/umount $m || /sbin/umount -f $m; done
EOF
    # an empty folder makes a tar too, and tar writes zeros for what it cannot read: own.py counts neither
    chmod 600 "$F"
    local new; new=$(mktemp -d); cp "$F" "$new/"   # the new copy alone: an older one must not hide that this one failed
    MINE check "$new" "$UDID" >/dev/null 2>&1 || echo "Not everything could be read this time; looking for a copy from an earlier install."
    rm -rf "${new:?}"
    if MINE check "$OWN" "$UDID"; then echo "saved in $OWN (private to this phone: keep it, do not share it)"; return; fi
    echo "Not everything could be saved from this phone. After the erase only a full restore with Finder/iTunes can bring it back."
    local a; read -r -p "Type 'NO BACKUP' to erase anyway: " a; [ "$a" = "NO BACKUP" ] || die "Stopped, nothing was erased. Run ./doublesix.sh and choose 4"
}

TYPED=""
flash() {
    [ -f "$IMG/root.tar" ] && [ -f "$IMG/data.tar" ] || die "No built image. Run ./doublesix.sh and choose 2"
    SSH 'test -c /dev/rdisk0' 2>/dev/null || die "The phone is not in the SSH ramdisk. Run ./doublesix.sh and choose 4"

    local W="$WORK/flash_gpt"; mkdir -p "$W"
    read_gpt() {
        SSH "/bin/dd if=/dev/rdisk0 bs=4096 count=6 2>/dev/null" > "$W/head.bin"
        ALT=$("$PYTHON" -c 'import struct,sys;print(struct.unpack_from("<Q",open(sys.argv[1],"rb").read(),4096+32)[0])' "$W/head.bin")
        SSH "/bin/dd if=/dev/rdisk0 bs=4096 skip=$((ALT - 4)) count=5 2>/dev/null" > "$W/tail.bin"
    }
    read_gpt
    local STATE; STATE=$(GPT state "$W/head.bin" "$W/tail.bin")
    GPT show "$W/head.bin"; echo "GPT state: $STATE"
    # the phone itself says if DoubleSix has erased it (clean): only then it is written without the safety check
    if [ "$STATE" != clean ]; then
        checked || die "This phone has not been through the safety check. Hold Power+Home until the Apple logo shows, jailbreak it again with checkra1n and unlock it. Run ./doublesix.sh and choose 3"
        own_dir "$(sed -n 1p "$CHECK")"
    fi
    [ "$TYPED" = ERASE ] || { echo; echo "This ERASES THE WHOLE PHONE."; }
    until [ "$TYPED" = ERASE ]; do
        read -r -p "Type 'ERASE' to go on, or press return to exit: " TYPED
        [ -n "$TYPED" ] || die "Stopped, nothing was erased. Run ./doublesix.sh and choose 4"
    done

    case "$STATE" in
      stock|dualboot|replaced)
        save_modem
        SSH /sbin/mount | grep -qE 'disk0s|disk1s' && { touch "$STALE"; die "A phone volume is still in use in the ramdisk. Nothing was erased. The next try restarts the ramdisk. Run ./doublesix.sh and choose 4"; }
        local TS; TS=$(date +%Y%m%d-%H%M%S)
        cp "$W/head.bin" "$W/gpt_${STATE}_${TS}_head.bin"; cp "$W/tail.bin" "$W/gpt_${STATE}_${TS}_tail.bin"
        say "Writing new partitions"
        GPT build "$W/head.bin" clean "$W/new" --root-mib 3072
        touch "$STALE"
        SSH "/bin/dd of=/dev/rdisk0 ibs=4096 obs=4096 seek=1 conv=notrunc 2>/dev/null" < "$W/new/primary.bin"
        SSH "/bin/dd of=/dev/rdisk0 ibs=4096 obs=4096 seek=$((ALT - 4)) conv=notrunc 2>/dev/null" < "$W/new/backup.bin"
        SSH /bin/sync; read_gpt
        cmp -s <(tail -c +4097 "$W/head.bin" | head -c 20480) "$W/new/primary.bin" && cmp -s "$W/tail.bin" "$W/new/backup.bin" \
            || die "GPT read-back mismatch; old GPT saved in $W. Please restore the iPhone via iTunes/Finder and jailbreak it again. Run ./doublesix.sh and choose 3"
        echo "New partitions written."
        ramdisk; flash; return;;   # STALE makes it restart the ramdisk
      clean) ;;
      *) die "Unknown GPT layout. Please restore the iPhone via iTunes/Finder and jailbreak it again. Run ./doublesix.sh and choose 3";;
    esac

    say "Writing iOS 6"
    rm -f "$WORK"/modem_backup/*/done   # the ramdisk does not say which phone this is; step 6 is quick when nothing is left to do
    touch "$STALE"   # if this stops halfway, the next try begins with a new ramdisk
    local NROOT NDATA
    NROOT=$(awk '/^root.tar/{sub("entries=","",$2); print $2}' "$IMG/manifest.txt")
    NDATA=$(awk '/^data.tar/{sub("entries=","",$2); print $2}' "$IMG/manifest.txt")
    SSH /bin/sh -s <<'EOF'
set -e
[ -c /dev/rdisk0s1 ] && [ -c /dev/rdisk0s2 ] || { echo "disk0s1/disk0s2 missing: reboot the ramdisk"; exit 1; }
for m in /mnt1 /mnt2; do /sbin/umount $m 2>/dev/null || true; [ -d $m ] || /bin/mkdir $m; done
/bin/dd if=/dev/zero of=/dev/rdisk0s2 bs=1048576 count=8 2>/dev/null
/bin/dd if=/dev/zero of=/dev/rdisk0s1 bs=1048576 count=8 2>/dev/null
/sbin/newfs_hfs -s -v SkeuSE_Root /dev/rdisk0s2
/sbin/newfs_hfs -s -J -v Data /dev/rdisk0s1
/sbin/mount_hfs /dev/disk0s2 /mnt1
/sbin/mount_hfs /dev/disk0s1 /mnt2
EOF
    echo "writing root.tar (this will take a few minutes)"; N read "$IMG/root.tar" "writing root.tar" | gzip -1 | SSH "cd /mnt1 && /usr/bin/gunzip -c | /usr/bin/tar --numeric-owner -xpf -"
    echo "writing data.tar"; N read "$IMG/data.tar" "writing data.tar" | gzip -1 | SSH "cd /mnt2 && /usr/bin/gunzip -c | /usr/bin/tar --numeric-owner -xpf -"
    SSH /bin/sh -s "$NROOT" "$NDATA" <<'EOF'
set -e
X='^\./(\.journal|\.journal_info_block|\.fseventsd|\.Trashes)(/|$)'
a=$(cd /mnt1 && /usr/bin/find . | /usr/bin/grep -vE "$X" | /usr/bin/wc -l)
b=$(cd /mnt2 && /usr/bin/find . | /usr/bin/grep -vE "$X" | /usr/bin/wc -l)
echo "root entries $a (tar $1), data entries $b (tar $2)"
[ "$a" -eq "$1" ] && [ "$b" -eq "$2" ] || { echo "ENTRY COUNT MISMATCH"; exit 1; }
/usr/bin/grep -q '^/dev/disk0s1 /private/var hfs' /mnt1/private/etc/fstab || { echo "fstab is not the clean layout"; exit 1; }
/bin/sync; /sbin/umount /mnt2 && /sbin/umount /mnt1 && echo unmounted || { echo "umount failed; do NOT reboot"; exit 1; }
/bin/sync
for dev in /dev/rdisk0s2 /dev/rdisk0s1; do /sbin/fsck_hfs -n "$dev" || { echo "FSCK VERIFY FAILED on $dev"; exit 1; }; done
EOF
    rm -f "$STALE" "$CHECK"
    echo "iOS 6 is written. Put the phone in DFU to boot it"
    SSH /sbin/reboot || true
}

# ---------------------------------------------------------------- boot (tethered)
boot_once() {
    load_iboot "$IMG" || return 1
    send "device tree" "$IMG/DeviceTree.img4" && IRECOVERY -c devicetree && send "kernel" "$IMG/kernelcache.img4" || return 1
    IRECOVERY -c bootx || true
}
boot() {
    local f n
    for f in iBSS iBEC DeviceTree kernelcache; do
        if [ ! -f "$IMG/$f.img4" ]; then echo "The boot files are missing. Making them now."; deps; boot_files; break; fi
    done
    for n in 1 2 3 4 5; do   # some phones only take it the second time
        wait_dfu
        say "Tethered boot of iOS 6 (try $n/5)"
        if boot_once; then echo "bootx sent"; return; fi
        [ "$n" = 5 ] || { echo "An error occurred, trying again in 5 seconds."; sleep 5; }
    done
    die "iOS 6 did not start after 5 tries. Try another USB port or cable. Run ./doublesix.sh and choose 0"
}

# ---------------------------------------------------------------- Siri, push, GPS (iOS 6 running, OpenSSH installed)
L=/usr/libexec/skeuse_sahara
gps() {
    local FW=/usr/local/standalone/firmware/Baseband/Mav10 J=/System/Library/LaunchDaemons LOG=/private/var/mobile/Library/Logs/doublesix_modem.log Q=/private/var/root/bb_manifest_query.bin
    local i T="$DIR/tools/phone" ecid
    if PHONE "[ -f $J/com.doublesix.modem.plist ] && $L --sim" </dev/null | grep -q 'card [01]'; then echo "GPS is already set up"; return; fi
    say "Setting up GPS"
    echo "The modem only runs software that Apple signed for it: Apple gets the phone's chip ID and the modem's serial number, as in every iTunes restore. The cellular radio stays off."
    mkdir -p "$DL"
    N fetch "$IOS12_URL" BuildManifest.plist "$DL/ios12_BuildManifest.plist" && N fetch "$IOS12_URL" Firmware/Mav10-13.00.00.Release.bbfw "$DL/ios12_modem.bbfw" || return 1
    PHONE "cat > $L.new && chown 0:0 $L.new && chmod 755 $L.new && mv $L.new $L" < "$T/skeuse_sahara" || return 1
    echo "Asking Apple to sign the modem software"
    # everything the loader prints can hold the modem's numbers: it goes to a private file
    PHONE "rm -f $Q /private/var/root/bb_ids.bin; $L --id" </dev/null > "$OWN/modem.log" 2>&1 || return 1
    PHONE 'cat /private/var/root/bb_ids.bin; rm -f /private/var/root/bb_ids.bin' </dev/null > "$OWN/bb_ids.bin" && ecid=$(PHONE "$L --ecid" </dev/null) || return 1
    MINE modem "$OWN" "$DL" "$ecid" || return 1
    # ssh hangs up when a piece of the copy goes missing, so nothing damaged is kept
    for i in 1 2 3 4 5; do
        echo "Copying the modem software to the phone (try $i/5)"
        COPYFILE_DISABLE=1 tar --no-xattrs --no-mac-metadata -C "$OWN/Mav10" -cf - . | PHONE "mkdir -p $FW && cd $FW && tar -xf - && chown -R 0:0 /usr/local/standalone && chmod 755 . && chmod 644 *.mbn && chmod 600 bbticket.der" && break
        [ "$i" != 5 ] || return 1
        sleep 2
    done
    # The first start needs a signature over a code the modem makes up now: it waits a minute for it. Later starts do not.
    PHONE "rm -f $Q; $L --restore 2>&1" </dev/null >> "$OWN/modem.log" & local W=$!
    for i in $(seq 1 30); do sleep .5; PHONE "cat $Q 2>/dev/null" </dev/null > "$OWN/query.bin" || true; [ "$(stat -f %z "$OWN/query.bin")" != 72 ] || break; done
    MINE modem "$OWN" "$DL" "$ecid" "$OWN/query.bin" && PHONE "cat > $FW/t.new && chmod 600 $FW/t.new && mv $FW/t.new $FW/bbticket.der" < "$OWN/Mav10/bbticket.der" || { kill $W 2>/dev/null; return 1; }
    wait $W || true
    grep -q MAVERICK_END "$OWN/modem.log" || { echo "The modem did not accept the signature"; return 1; }
    for i in modem sim; do PHONE "cat > $J/p.new && chown 0:0 $J/p.new && chmod 644 $J/p.new && mv $J/p.new $J/com.doublesix.$i.plist" < "$T/com.doublesix.$i.plist" || return 1; done
    PHONE "mkdir -p /private/var/mobile/Library/Logs; rm -f $LOG $Q; launchctl load $J/com.doublesix.modem.plist; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do sleep 2; grep -q 'ALL IMAGES COMPLETE' $LOG && break; done
        grep -q 'ALL IMAGES COMPLETE' $LOG && launchctl load $J/com.doublesix.sim.plist && sync && exit
        launchctl unload $J/com.doublesix.modem.plist; rm -f $J/com.doublesix.modem.plist $J/com.doublesix.sim.plist; exit 1" </dev/null || { echo "the modem did not start"; return 1; }
    echo "GPS: set up. Turn on Settings > Privacy > Location Services; the first fix outside can take 15 minutes"
}
# The OpenSSH in the image is only for this setup and only answers over USB. One from Cydia is the owner's: it stays.
remove_ssh() {
    PHONE 'grep -q 127.0.0.1 /Library/LaunchDaemons/com.openssh.sshd.plist' </dev/null || return 0
    # removing it ends this connection, so the phone finishes on its own
    PHONE '( dpkg -r openssh && dpkg -r openssl; rm -f /etc/ssh/ssh_host_*; rmdir /etc/ssh ) </dev/null >/dev/null 2>&1 &' </dev/null || true
    local i
    for i in 1 2 3 4 5; do sleep 3; if ! reach 22; then echo "OpenSSH is removed from the phone again"; return; fi; done
    echo "OpenSSH could not be removed. Remove it in Cydia"
}
# Once iOS 6 runs, only a new install needs these. What stays: the boot files + tools for Just Boot, and the phone's own files.
clean_up() {
    [ -n "${DOUBLESIX_BIN:-}" ] || return 0   # only the app sets it: in Terminal these are the user's to delete
    echo "Deleting the downloads and the image"
    rm -rf "$DL" "$IMG/root.tar" "$IMG/data.tar" "$RD/sshramdisk" || true
}
services() {
    deps
    local a i again="" R=/private/var/root/doublesix_putid
    for i in $(seq 1 30); do [ "$(phone_at)" != on ] || break; [ "$i" != 1 ] || echo "Waiting for the phone"; sleep 2; done
    [ "$(phone_at)" = on ] || die "iOS 6 is not running on the phone. Run ./doublesix.sh and choose 0"
    own_dir
    [ -d "$OWN" ] || die "No files were saved from this phone before it was erased. Only the phone's own files work, and only a full iTunes/Finder restore to iOS 12 brings them back. After that, jailbreak it and install again. Run ./doublesix.sh and choose 1"
    say "Setting up Siri, push and GPS"
    MINE check "$OWN" "$UDID" || true
    for i in $(seq 1 12); do   # iOS 6 may still be starting, and the first connection makes the phone's keys
        ! reach 22 || break
        [ "$i" != 1 ] || echo "Waiting for the phone"
        sleep 5
    done
    until reach 22; do
        echo "On the phone: join WiFi and install OpenSSH from Cydia"
        read -r -p "Press return when it is installed, or type 'later': " a
        [ "$a" != later ] || die "Stopped, Siri, push and GPS are not set up. Run ./doublesix.sh and choose 6"
    done
    PHONE '[ -f /usr/lib/libgpsbridge.dylib ] && [ -f /usr/lib/skeuse_tweaks.dylib ]' </dev/null || die "This phone is not running DoubleSix"
    local have; have=$(MINE files "$OWN" "$UDID" 2>/dev/null | tar -tf - 2>/dev/null || true)
    if [ -n "$have" ]; then
        MINE files "$OWN" "$UDID" > "$OWN/files.tar"
        PHONE 'cd /private/var && for d in mobile/Library/FairPlay mobile/Library/FairPlay/iTunes_Control mobile/Library/FairPlay/iTunes_Control/iTunes mobile/Media/iTunes_Control mobile/Media/iTunes_Control/iTunes; do [ -d $d ] || { mkdir $d && chown 501:501 $d; } || exit 1; done
            mkdir -p wireless/baseband_data/bbfs && chown 25:25 wireless/baseband_data wireless/baseband_data/bbfs && chmod 700 wireless/baseband_data && tar --numeric-owner -xpf -' < "$OWN/files.tar" || die "could not copy the files to the phone. Run ./doublesix.sh and choose 6"
    fi
    case "$have" in
        *IC-Info*) echo "Siri is set up. It needs newer root certificates (see README.md), then turn it on in Settings > General > Siri";;
        *) echo "Siri: will not work, its files could not be saved before the erase";;
    esac
    rm -f "$OWN/files.tar"
    if MINE identity "$OWN" "$UDID" >/dev/null 2>&1; then
        PHONE "cat > $R && chmod 700 $R" < "$DIR/tools/phone/putid" || die "could not copy the push key to the phone. Run ./doublesix.sh and choose 6"
        if PHONE "$R show" </dev/null >/dev/null; then echo "Push: already set up"
        elif MINE identity "$OWN" "$UDID" | PHONE "$R add"; then PHONE 'killall lockdownd apsd' </dev/null || true; echo "Push is set up"
        else echo "Push: could not be set up"; again=1; fi
        PHONE "rm -f $R" </dev/null || true
    else echo "Push: will not work, its key could not be saved before the erase"; fi
    case "$have" in
        *baseband_data*) gps || { again=1; echo "GPS: could not be set up (details in $OWN/modem.log: private)"; };;
        *) echo "GPS: will not work, its files could not be saved before the erase";;
    esac
    if [ -z "$again" ]; then remove_ssh; touch "$OWN/done"; else echo "Run ./doublesix.sh and choose 6 to try again"; fi
    clean_up
    echo
}

# ---------------------------------------------------------------- snapshot (maintainer only)
snapshot() {
    deps; cydia_packages
    [ -f "$DL/ios6_rootfs.dmg.enc" ] && [ -f "$DL/ios10_rootfs.dmg" ] || die "Apple's firmware is missing. Run ./doublesix.sh and choose 1 first"
    decrypt6
    detach "$WORK/mnt_ios6"   # it has to be attached with owners
    local M6 M10; M6=$(attach_ro "$DL/ios6_rootfs.dmg" "$WORK/mnt_ios6" on); M10=$(attach_ro "$DL/ios10_rootfs.dmg" "$WORK/mnt_ios10" off)
    trap 'rm -f "$WORK/snap/root.tar"; detach "$WORK/mnt_ios6"; detach "$WORK/mnt_ios10"' EXIT
    mkdir -p "$WORK/snap" "$REL"
    say "Reading the system of the running DoubleSix phone"
    # overlay.py decides what is kept; the owner's data is not even copied
    "$RD/Darwin/sshpass" -p "${SSHPW:-alpine}" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=20 \
        -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedKeyTypes=+ssh-rsa -o ProxyCommand="$VIA 22" root@localhost "cd / && tar --numeric-owner --one-file-system -cf - \
        --exclude='./private/var/*' --exclude=./.skeuse_backup --exclude=./.fseventsd --exclude=./dev --exclude='./private/etc/ssh/ssh_host_*' --exclude=./usr/local/standalone --exclude='*/dyld_shared_cache_arm64' . \
        && tar --numeric-owner -cf - --exclude='./private/var/lib/apt/lists/*' ./private/var/lib ./private/var/cache ./private/var/log/apt" > "$WORK/snap/root.tar"
    say "Making release/overlay.tar (only DoubleSix's own files + differences from Apple's firmware)"
    "$PYTHON" -I "$DIR/tools/overlay.py" make --root-tar "$WORK/snap/root.tar" --ios6 "$M6" --ios10 "$M10" --packages "$DL/packages" --out "$REL/overlay.tar" | tee "$WORK/snap/overlay.log"
    echo "wrote $REL/overlay.tar. Check the lists above, then ship it with files/ and tools/."
}

# ---------------------------------------------------------------- orchestrate
erase_and_write() { case "$(phone_at)" in dfu|recovery|ramdisk) ;; *) check_phone;; esac; ramdisk; flash; }   # without a running iOS, flash looks at the phone itself
from() {   # step number: does it and everything after it. No "||" here: it would switch off set -e inside the steps
    if [ "$1" -le 1 ]; then download; fi
    if [ "$1" -le 2 ]; then build; fi
    if [ "$1" -le 4 ]; then erase_and_write; fi
    if [ "$1" -le 5 ]; then
        boot; echo
        echo "Next: Siri, push and GPS. For GPS, Apple gets the phone's chip ID and the modem's serial number, as in every iTunes restore."
        local a; read -r -p "When iOS 6 has started, press return to set up Siri, push and GPS, or type 'no': " a
        if [ -n "$a" ]; then case "$(ios_version)" in 6.*) clean_up;; esac; echo "Run ./doublesix.sh and choose 6 when you want them."; return; fi
    fi
    services
}
set_up() {   # step 6 is done, and iOS 6 was not installed again since: a new one still has the image's own OpenSSH
    [ -f "$OWN/done" ] && ! PHONE 'grep -q 127.0.0.1 /Library/LaunchDaemons/com.openssh.sshd.plist' </dev/null 2>/dev/null
}
suggest() {   # sets DEVICE, WHY, NEXT and CAN, the steps that make sense now. None: WHY says what to do first
    local at v p="" n out; at=$(phone_at) CAN="" NEXT=""
    n=1; ! downloaded || n=2; ! built || n=3   # how far this Mac is
    case "$at" in
        off) DEVICE="none found" WHY="Plug in your iPhone 6 and unlock it. Only one iPhone can be plugged in."; return;;
        on) v=$(ios_version); p=$(idev ideviceinfo -s -k ProductType 2>/dev/null || true); DEVICE="$(model "$p"), on, iOS ${v:-version unknown}";;
        ramdisk) DEVICE="iPhone, in the ramdisk";;
        *) p=$(dev_info | sed -n 's/^PRODUCT: *//p'); DEVICE="$(model "$p"), in $(echo "$at" | sed 's/dfu/DFU/') mode";;
    esac
    case "$p" in ""|iPhone7,2) ;; *) WHY="DoubleSix only works with the iPhone 6."; return;; esac
    if [ "$at" = on ]; then
        if [ -z "$v" ]; then
            WHY="Unlock the phone, and tap Trust if it asks."; idev ideviceinfo --version >/dev/null 2>&1 || WHY="ideviceinfo is missing. Run:  brew install libimobiledevice"
            return
        fi
        if needs_jailbreak; then DEVICE="$DEVICE, not jailbroken" WHY="Your phone isn't jailbroken. Jailbreak with checkra1n first."; return; fi
        DEVICE="$DEVICE, jailbroken"
        case "$v" in 6.*)
            own_dir
            if set_up; then WHY="iOS 6 is running and set up. There is nothing left to do."
            elif [ -d "$OWN" ]; then NEXT=6 CAN=6 WHY="iOS 6 is running, but Siri, push and GPS are not set up yet."
            else WHY="iOS 6 is running. Siri, push and GPS can only be set up from the Mac that installed it: it has this phone's files."; fi
            return;;
        esac
        NEXT=$n
        case $n in 1) CAN="1" WHY="No images were built yet.";; 2) CAN="1 2" WHY="Apple's files are downloaded, but no images were built yet.";; 3) CAN="1 2 3 4" WHY="Image is ready.";; esac
        return
    fi
    # nothing on the phone can be read now, and it may have been restored since the last time: say what fits when, and guess nothing
    out="hold Power+Home until the Apple logo shows, then jailbreak it with checkra1n. If iOS doesn't start, restore it with Finder or iTunes first."
    if [ "$at" = ramdisk ]; then
        if built; then NEXT=4 CAN=4 WHY="The SSH ramdisk is running."; else WHY="The SSH ramdisk is running, but no images were built yet. To start over, $out"; fi
        return
    fi
    NEXT=0 CAN=0 WHY="DoubleSix can't see what is on the phone in this mode.
If iOS 6 is installed, press Just Boot."
    if built; then CAN="4 0" WHY="$WHY
If an install stopped halfway, continue from step 4."; fi
    WHY="$WHY
Otherwise, $out"
}
STEPS=("Just Boot" "Start from the beginning: download Apple's files" "Build iOS 6 on this Mac" "Safety check, and save this phone's own files" "Erase the phone and write iOS 6" "Start iOS 6 (after every power-off)" "Set up Siri, push and GPS")
menu() {
    local DEVICE WHY NEXT CAN a n
    [ ! -d "$RD" ] || mac_tools   # the app: these also say which phone this is
    suggest
    [ -n "$CAN" ] || { echo "Device: $DEVICE"; echo "$WHY"; exit 1; }
    printf '\nDoubleSix\n\n'
    for n in 1 2 3 4 5 6; do case " $CAN " in *" $n "*) echo "  $n) ${STEPS[$n]}";; esac; done
    case " $CAN " in *" 0 "*) printf '\n  0) %s\n' "${STEPS[0]}";; esac
    printf '\nDevice: %s\n%s\n' "$DEVICE" "$WHY"
    while :; do
        read -r -p "Start at which step? Return = $NEXT, q = stop: " a; a=${a:-$NEXT}
        case "$a" in q|Q) return;; esac
        case " $CAN " in *" $a "*) if [ "$a" = 0 ]; then boot; else from "$a"; fi; return;; *) echo "Type one of the numbers above, or q.";; esac
    done
}

[ "${BASH_SOURCE[0]}" = "$0" ] || return 0   # tools/test_steps.sh reads the functions only
menu; exit   # on one line: bash reads nothing more if this file is edited while it runs
