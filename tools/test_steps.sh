#!/bin/bash
# doublesix.sh's menu, resume and safety gates with a made-up phone: nothing is downloaded, built or sent to a device
D="$(cd "$(dirname "$0")/.." && pwd)"; T=$(mktemp -d); export DOUBLESIX_WORK="$T/w"; mkdir -p "$T/w/image" "$T/w/flash_gpt"; F="$T/w/flash_gpt"
U=$(printf 'a%.0s' {1..40}); LOG="$T/log"; bad=0
. "$D/doublesix.sh"; set +e
usb_serial() { case "$(cat "$T/at")" in on) echo "$U";; ramdisk) echo "SSHRD_Script Sep 22 2022";; *) return 1;; esac; }
dev_info() { [ "$(cat "$T/at")" != dfu ] || printf 'ECID: %s\nMODEL: n61ap\nMODE: DFU\nSRTG: iBoot-1992\n' "$(cat "$T/ecid")"; }
# the real safety check, before it is replaced below: paired?, activation state, what is typed, let through?
gate() { local got=no; ( phone_at() { echo on; }; idev() { case "$*" in *validate) [ $1 = idevicepair ] && [ "$P" = yes ];; *ActivationState) echo "$A";; esac; }; P=$1 A=$2; set -e; preflight ) >/dev/null 2>&1 <<<"$3" && got=yes
    [ $got = "$4" ] && echo "ok   safety check: paired=$1 state=$2 typed='$3' -> $got" || { bad=1; echo "FAIL safety check: paired=$1 state=$2 typed='$3' -> $got"; }; }
gate yes Activated "I OWN THIS" yes; gate no Activated "I OWN THIS" no; gate yes Unactivated "I OWN THIS" no; gate yes "" "I OWN THIS" no; gate yes Activated "yes" no
( RD=$T/none HOME=$T PATH=/usr/bin:/bin; phone_at() { echo on; }; set -e; preflight ) >/dev/null 2>&1 <<<"I OWN THIS" && { bad=1; echo "FAIL safety check without its tools"; } || echo "ok   safety check refuses without its tools"
# the real boot step: missing boot files are made first, once
got=$( deps() { :; }; say() { :; }; wait_dfu() { :; }; boot_files() { echo made; touch "$IMG/"{iBSS,iBEC,DeviceTree,kernelcache}.img4; }; boot_once() { [ -f "$IMG/kernelcache.img4" ]; }; set -e; boot; boot ) 2>&1; rm -f "$T/w/image/"*
[ "$(echo $got)" = "The boot files are missing. Making them now. made bootx sent bootx sent" ] && echo "ok   makes missing boot files" || { bad=1; echo "FAIL makes missing boot files: $got"; }
# after the exploit: sends nothing before the phone is back on USB, and nothing at all if it stays away
back() { ( A=$1; echo 0 > "$T/n"; RD="$T/g"; mkdir -p "$RD/Darwin"; printf '#!/bin/sh\n' > "$RD/Darwin/gaster"; chmod 755 "$RD/Darwin/gaster"; sleep() { :; }; wait_stage() { :; }; IRECOVERY() { echo "sent after $(cat "$T/n")"; }
    stage() { local n=$(($(cat "$T/n") + 1)); echo $n > "$T/n"; if [ $n = 1 ] || [ $n -gt "$A" ]; then echo dfu; fi; }; load_iboot "$IMG" ) 2>&1; }
now=$(back 1) late=$(back 4) never=$(back 99)
[ "$(echo $now)" = "-> exploit -> iBSS sent after 2 -> iBEC sent after 2" ] && case "$late" in *"plug it in again"*"sent after 5"*) ! case "$never" in *sent*) true;; *) false;; esac;; *) false;; esac && echo "ok   waits for the phone after the exploit" || { bad=1; echo "FAIL waits for the phone after the exploit: $now; $late; $never"; }
# after the install, "Later" pressed: only the big files go, only with the app, and only if iOS 6 runs
tidy() { ( DL="$T/c/download" IMG="$T/c/image" RD="$T/c/rd" DOUBLESIX_BIN=$1; mkdir -p "$DL" "$IMG" "$RD/"{sshramdisk,Darwin} "$T/c/modem_backup"; touch "$DL/a" "$IMG/"{root.tar,data.tar,iBSS.img4,iBEC.img4,DeviceTree.img4,kernelcache.img4} "$RD/sshramdisk/a" "$RD/Darwin/gaster" "$T/c/modem_backup/a"
    ios_version() { echo "$V"; }; boot() { :; }; V=$2; set -e; from 5 <<<no ) >/dev/null 2>&1; (cd "$T/c" && find . -type f | sort | tr '\n' ' '); }
keep="./image/DeviceTree.img4 ./image/iBEC.img4 ./image/iBSS.img4 ./image/kernelcache.img4 ./modem_backup/a ./rd/Darwin/gaster "
[ "$(tidy x 6.1.4)" = "$keep" ] && [ "$(tidy x "" | wc -w)" -eq 10 ] && [ "$(tidy "" 6.1.4 | wc -w)" -eq 10 ] && echo "ok   cleans up after the install" || { bad=1; echo "FAIL cleans up after the install: $(tidy x 6.1.4)"; }
# the toolkit files the app fetches: a good one is kept, a damaged or missing one stops it and leaves nothing
tf() { ( curl() { while [ $# -gt 1 ]; do [ "$1" != -o ] || printf "$S" > "$2"; shift; done; [ "$S" != "" ]; }; S=$1; fetch_file http://a/f "$T/tf/$2" "$(printf good | shasum -a 256 | cut -c1-64)" ) >/dev/null 2>&1; echo "$? $(ls "$T/tf" | tr '\n' ' ')"; }
[ "$(tf bad a; tf "" b; tf good c; tf bad c)" = "$(printf '1 \n1 \n0 c \n0 c ')" ] && echo "ok   toolkit files" || { bad=1; echo "FAIL toolkit files: $(tf bad a; tf "" b; tf good c; tf bad c)"; }
# the tools and packages that are not ours: each goes where it belongs, only this Mac's kind, once; one that fails leaves the set unfinished
got=$( FILES="$T/lists" RD="$T/m" DL="$T/p"; mkdir -p "$FILES"; H1=$(printf good | shasum -a 256 | cut -c1-64); curl() { while [ $# -gt 1 ]; do [ "$1" != -o ] || printf good > "$2"; shift; done; [ "$1" != http://a/down ]; }
    printf "$H1 http://a/t\n$H1 http://a/l.dylib\n$H1 http://a/x $(uname -m)\n$H1 http://a/no other\n" > "$FILES/mactools.txt"; printf "$H1 http://a/a.deb\n$H1 http://a/down\n" > "$FILES/packages.txt"
    mac_tools; mac_tools; ( cydia_packages ) 2>/dev/null; [ ! -f "$DL/packages/all" ] || echo BAD; sed -i '' 's/down/b.deb/' "$FILES/packages.txt"; cydia_packages; cydia_packages; [ -x "$RD/Darwin/t" ] && cd "$T" && find m p -type f | sort )
[ "$(echo $got)" = "Fetching the Mac tools Fetching Cydia and its packages Fetching Cydia and its packages m/Darwin/lib/l.dylib m/Darwin/t m/Darwin/x p/packages/a.deb p/packages/all p/packages/b.deb" ] && echo "ok   tools and packages" || { bad=1; echo "FAIL tools and packages: $got"; }
mac_tools() { :; }
PHONE() { [ -f "$T/new_ssh" ]; }   # does the phone still have the OpenSSH of a new image?
log() { echo "$1" >> "$LOG"; }; sleep() { :; }; pkill() { :; }; say() { :; }
deps() { :; }; download() { log download; }; build() { log build; [ "$(cat "$T/at")" != off ] || echo on > "$T/at"; }; boot() { log boot; }; services() { log services; }; save_modem() { log "save:${OWN##*/}"; }
preflight() { [ "$(phone_at)" = on ] || die "not on"; log check; }; save_ios12() { own_dir; }
ssh_on() { local n; n=$(cat "$T/nojb"); [ "$n" -le 0 ] || { echo $((n - 1)) > "$T/nojb"; return 1; }; }   # nojb: how many tries fail, two for each check
wait_dfu() { log DFU; echo dfu > "$T/at"; }; boot_ramdisk() { log ramdisk; echo ramdisk > "$T/at"; }
ramdisk_ssh() { [ "$(cat "$T/at")" = ramdisk ]; }
GPT() { [ "$1" != state ] || cat "$T/gpt"; }
SSH() { case "$*" in *mount) [ ! -f "$T/mounted" ] || echo disk0s1;; */sbin/reboot) log restart; echo off > "$T/at";; */bin/sh\ -s*) cat >/dev/null; [ ! -f "$T/fail" ] || return 1; log write;; *tar*) cat >/dev/null;; *seek=1*) log partition; echo clean > "$T/gpt"; cat >/dev/null;; *dd\ of*) cat >/dev/null;; esac; }
cmp() { :; }
t() {   # name, phone, GPT, answers, expected steps; runs the menu in its own shell with set -e, as the script does
    echo "$2" > "$T/at"; echo "$3" > "$T/gpt"; echo 0x10 > "$T/ecid"; : > "$LOG"
    ( set -e; menu ) > "$T/out" 2>&1 < <(printf "$4"); local got; got=$(tr '\n' ' ' < "$LOG")
    [ "$got" = "$5" ] && echo "ok   $1" || { bad=1; echo "FAIL $1"; echo "  want: $5"; echo "  got:  $got"; tail -4 "$T/out"; }
}
chk() { printf '%s\n%s\n' "$U" "${1:-16}" > "$F/checked"; }; clean() { rm -rf "${F:?}"/* "$T/fail" "$T/mounted"; printf x > "$F/head.bin"; printf x > "$F/tail.bin"; mkdir "$F/new"; touch "$F/new/"{primary,backup}.bin; }
H=$(printf %s "$U" | shasum -a 256 | cut -c1-12)
RD="$T/rd"; mkdir -p "$RD/sshramdisk" "$RD/Darwin"
printf '#!/bin/sh\ncase "$2" in UniqueChipID) echo 16;; -k) case "$3" in ProductType) echo iPhone7,2;; *) cat "%s";; esac;; esac\n' "$T/ios" > "$RD/Darwin/ideviceinfo"; chmod 755 "$RD/Darwin/ideviceinfo"   # never the real phone
echo 12.5.8 > "$T/ios"; echo 0 > "$T/nojb"
touch "$RD/sshramdisk/iBSS.img4"; clean
touch "$T/w/image/"{root.tar,data.tar,kernelcache.img4}; printf 'root.tar entries=1\ndata.tar entries=1\n' > "$T/w/image/manifest.txt"
PYTHON="$T/py"; printf '#!/bin/sh\necho 100\n' > "$PYTHON"; chmod 755 "$PYTHON"
REST="write write restart boot services "
t "from the beginning"                 on      stock "1\nERASE\n\n" "download build check DFU ramdisk save:$H partition restart DFU ramdisk $REST"
clean; chk; t "ERASE not typed: stops"      ramdisk stock "\n\n"         ""
t "then goes on without DFU or unlock" ramdisk stock "\nerase\nERASE\n\n" "save:$H partition restart DFU ramdisk $REST"
clean; chk; t "checked, now in DFU"         dfu     stock "4\nERASE\n\n"  "DFU ramdisk save:$H partition restart DFU ramdisk $REST"
clean; chk 99; t "another phone in DFU"     dfu     stock "4\nERASE\n"   "DFU ramdisk "
clean; t "ramdisk, never checked"           ramdisk stock "4\nERASE\n"   ""
clean; chk; t "checked, but iOS ran since"  on      stock "4\nERASE\n\n" "check DFU ramdisk save:$H partition restart DFU ramdisk $REST"
clean; chk; touch -t 202001010000 "$F/checked"; t "check too old" ramdisk stock "4\nERASE\n" ""
clean; chk; touch "$T/fail"; t "writing fails" ramdisk clean "\nERASE\n" ""
rm "$T/fail"; t "goes on with a new ramdisk" ramdisk clean "\nERASE\n\n" "restart DFU ramdisk $REST"
clean; t "stopped halfway: the phone's own partitions say so" dfu clean "4\nERASE\n\n" "DFU ramdisk $REST"
clean; t "restored since, in DFU: refused"  dfu     stock "4\nERASE\n" "DFU ramdisk "; grep -q "not been through the safety check" "$T/out" || { bad=1; echo "FAIL must say why"; }
clean; t "iOS 6 installed, step 4 by mistake" dfu   clean "4\n\n"      "DFU ramdisk "
clean; t "erased, then restored with iTunes" on stock "4\nERASE\n\n" "check DFU ramdisk save:$H partition restart DFU ramdisk $REST"
clean; chk; touch "$T/mounted"; t "disk in use" ramdisk stock "\nERASE\n" "save:$H "
[ -f "$F/stale" ] || { bad=1; echo "FAIL a disk in use must restart the ramdisk"; }
clean; t "just boot: nothing else"         dfu     clean "0\n"          "boot "
clean; t "wrong number, then q"             on      stock "9\n5\nq\n"    ""
FULL="check DFU ramdisk save:$H partition restart DFU ramdisk $REST"
echo 99 > "$T/nojb"; clean; t "not jailbroken: stops" on stock "3\n" ""
[ "$(cat "$T/out")" = "Device: iPhone 6, on, iOS 12.5.8, not jailbroken
Your phone isn't jailbroken. Jailbreak with checkra1n first." ] || { bad=1; echo "FAIL the menu must say it, and nothing else"; cat "$T/out"; }
echo 99 > "$T/nojb"; clean; t "no phone: nothing starts" off stock "1\n" ""
grep -q "^Device: none found$" "$T/out" && ! grep -q "Start at" "$T/out" || { bad=1; echo "FAIL no phone, no menu"; }
echo 0 > "$T/nojb"; clean; t "jailbroken" on stock "\nERASE\n\n" "$FULL"
grep -q "^Device: iPhone 6, on, iOS 12.5.8, jailbroken$" "$T/out" || { bad=1; echo "FAIL device line"; }
echo 99 > "$T/nojb"; echo 6.1.4 > "$T/ios"; clean; t "iOS 6 from another Mac: nothing to do" on clean "6\n" ""
mkdir -p "$T/w/modem_backup/$H"; t "iOS 6 without OpenSSH is not asked to jailbreak" on clean "\n" "services "
touch "$T/w/modem_backup/$H/done"; t "iOS 6, all set up: nothing to do" on clean "6\n" ""
touch "$T/new_ssh"; t "iOS 6 installed again since: step 6" on clean "\n" "services "; rm "$T/new_ssh"
echo 0 > "$T/nojb"; echo 12.5.8 > "$T/ios"; is() { [ "$(suggest; echo "$NEXT")" = "$2" ] && [ "$(grep -c '^  [0-6])' "$T/out")" = "$3" ] || { bad=1; echo "FAIL $1: want step $2 of $3"; cat "$T/out"; }; }
clean; t "DFU: Just Boot or step 4" dfu stock "\n" "boot "; is DFU 0 2; cp "$T/out" "$T/dfu"
for g in stock clean; do for c in none this other; do clean; case $c in this) chk;; other) chk 99;; esac; echo dfu > "$T/at"; echo $g > "$T/gpt"; ( set -e; menu ) > "$T/out" 2>&1 <<<q
    command cmp -s "$T/out" "$T/dfu" || { bad=1; echo "FAIL DFU must look the same for every phone: $g $c"; }; done; done
rm "$T/w/image/data.tar"; clean; t "no images yet" on stock "2\nq\n" ""; is "no images" 1 1
mkdir -p "$DL/packages"; touch "$DL/"{ios6_rootfs.dmg.enc,ios10_rootfs.dmg,packages/all}; t "downloaded, not built" on stock "3\nq\n" ""; is downloaded 2 2
clean; t "DFU, no images: only Just Boot" dfu clean "4\nq\n" ""; is "DFU, no images" 0 1
clean; t "ramdisk, no images: nothing to choose" ramdisk clean "4\n" ""
touch "$T/w/image/data.tar"; model_was=$(declare -f idev); idev() { case "$*" in *ProductType) echo iPhone5,1;; *) echo 12.5.8;; esac; }; t "another model: stops" on stock "1\n" ""; grep -q "only works with the iPhone 6" "$T/out" || { bad=1; echo "FAIL model"; }; eval "$model_was"
( room 1 1 ) && ! ( room 999999 1 ) 2>/dev/null && echo "ok   room on the disk" || { bad=1; echo "FAIL room"; }
# every way to stop names the step to start again from, or the app adds the one it was at: "choose N" is always the end of the message
grep -oE '(die|echo) "[^"]*choose [0-9][^"]*"' "$D/doublesix.sh" | grep -vE 'choose [0-6]( to try again|( first)|( when you want them\.))?"$' && { bad=1; echo "FAIL a step in the middle of a message"; }
rm -rf "$T"; [ $bad = 0 ] && echo "steps tests ok"; exit $bad
